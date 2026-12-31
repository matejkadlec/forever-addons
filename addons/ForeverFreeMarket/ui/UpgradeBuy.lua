local _, FM = ...

-- The buy window of the Upgrades tab (FRV-204, Epic FRV-190). Shift+click on an Upgrades row at the Auction House (or
-- its menu's "Buy this listing") looks the row's listing up live and offers it; the purchase happens on your click on
-- Buy, one auction per click. Not the sniper (it buys commodities only) and not Blizzard's Buy page (calls into
-- AuctionHouseFrame run tainted, docs/forever-api-notes.md).
--   * The lookup: a request of the search queue somebody waits for (scan/SearchQueue.lua, asker "upgrade"; FRV-759, until
--     1.200 a search of its own by the bare item ID, which the AH leaves unanswered), of the row's "of the ..." variant by
--     the variant's own key. Of its answer the cheapest auction with the row's bonus IDs (FM.GearBonusKey), with a buyout,
--     not yours. An auction whose variant is not told is never bought; when one, or a row without bonus IDs among other
--     variants (a deep scan stores "" for a link it could not read), leaves the listing unclear, the window offers the
--     plain search instead of calling it gone
--   * Buy calls C_AuctionHouse.PlaceBid(auctionID, buyout) from its OnClick (HasRestrictions: a click, never in combat),
--     once, through the step the Buy tab shares (FM.PurchaseAuction, trade/Purchase.lua, FRV-496); it stays off until
--     AUCTION_HOUSE_PURCHASE_COMPLETED for that auction. After an error, or 10 s without an answer, the listing is looked up
--     again by itself (LookAgain, FRV-1034) and Buy comes on once a list newer than the click, or your gold, told what
--     happened: still listed, the same auction can be bought; one the server did not find twice is not offered again. A
--     click the AH dropped leaves Buy on. The same while a purchase of another variant of the item, from here or from the
--     Buying tab, has no clear answer: that variant is asked for first, since only its own answer tells, then the row's
--   * The client sells an auction only from its last item search (FRV-1123, scan/ItemList.lua): while the window shows a
--     listing no background search goes out and the sniper rests until a minute after your last click here; another item
--     searched since, the listing is looked up again before Buy is on (after that minute the button reads "Check" and does
--     it). A click the game ignored although it knows the auction leaves Buy on; one on an auction it does not know is not sent,
--     the listing is looked up again (FRV-1265). After two in a row that this did not help the window opens the item in the
--     AH's own window instead (FM.PurchaseDeaf)
--   * The listing's item is kept loaded, as on the Buying tab (FRV-1269): while the client has not loaded it, Buy waits for it,
--     LOAD_WAIT seconds at most ("Loading the item..."), looked at every half second and as the mouse comes to Buy
--   * The game blocking PlaceBid (ADDON_ACTION_BLOCKED naming ForeverFreeMarket) turns Buy off until /reload and offers the
--     item on the Buying tab (its Selection list, FM.BuyShowSelection, FRV-503; with that tab hidden in the AH's own search,
--     FRV-738), as a listing that cannot be told apart does
--   * No log line of its own: the "Auction won" mail books the purchase (scan/Ledger.lua), equipping it marks it as
--     your gear (scan/Worth.lua FM.CheckGear)
-- Calling PlaceBid from ForeverFreeMarket is verified in game (FRV-204, docs/forever-api-notes.md).

local type = type
local ipairs = ipairs
local pcall = pcall
local tostring = tostring

local NAME = "ForeverMarketUpgradeBuy"
local W, H = 380, 205

local HINT = FM.COLOR.HINT
local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"
local GREEN = "|cFF33FF66"
local WHITE = "|cFFFFFFFF"
local LOOK_AGAIN = 10 -- seconds between two lookups while it is not clear what the last click did
local LOAD_WAIT = 3   -- seconds Buy waits for an item the client has not loaded, then it is on all the same
local LOAD_ASK = 0.5  -- seconds between two requests to load it
local LIST_AGAIN = 2  -- seconds between two lookups that only bring the client's list back, and after a click it did not take

-- The window's state: the row, what it shows (state), the auction found, the search waiting for its answer (asked: the
-- variant it asks for); load = the wait for the client to load the listing's item ({ since, asked }), loadPast = it was in vain
local B = { token = 0 }
local window

local STATE_TEXT = {
    searching = "Looking for this listing at the Auction House...",
    noanswer = "No answer from the Auction House: try again in a moment.",
    gone = "This listing is gone (sold, cancelled or expired).",
    buying = "Buying...",
    bought = GREEN .. "Bought. It arrives by mail.|r",
    unsure = ORANGE .. "The last click has no clear answer yet: the listing is looked up again first.|r",
    blocked = RED .. "The game did not let the AddOn buy: the Buying tab opens it at the Auction House.|r",
    blockedNoBuy = RED .. "The game did not let the AddOn buy: search it and buy it in the Auction House's own window.|r",
    combat = ORANGE .. "Not in combat: buy it once the fight is over.|r",
    other = ORANGE .. "Buy waits: another purchase waits for its answer|r", -- (the Buying tab's words)
    deaf = ORANGE .. "The Auction House did not take two clicks in a row for this item: buy it in its own window.|r",
    failed = RED .. "The Auction House could not be asked for this listing.|r",
    unknown = ORANGE .. "This listing cannot be told apart from the item's other suffixes: look for it on the Buying tab.|r",
    unknownNoBuy = ORANGE .. "This listing cannot be told apart from the item's other suffixes: search for it at the Auction House.|r",
}

-- What the last click on Buy did when it did not buy (trade/Purchase.lua's results): the second line until the next click
local NOTE = {
    unknown = function() return "Buy waits: the list is checked." end,
    noanswer = function() return "No answer from the Auction House yet." end,
    gone = function() return "The Auction House did not find this listing." end,
    refused = function() return "The Auction House answered with an error." end,
    again = function(p)
        local _, ghost = FM.AuctionTried(p.auctionID)
        if p.first == "unknown" then return nil end -- (nothing was asked: Buy is on again)
        if p.first == "nottaken" and not (ghost or p.unseen) then return "Checked again: click Buy." end
        return ghost and "The Auction House lists the last one but does not find it: it is left out."
            or p.unseen and "The last click did not buy it: your gold is still there."
            or "The last click did not buy it, and it is still listed: Buy tries it again."
    end,
    lost = function(p)
        if p.first == "unknown" then return nil end
        return p.sure and "Not bought: that listing is gone, and your gold is still there."
            or "That listing is gone without an answer: check your mail before you buy another one."
    end,
    dropped = function() return "The AH dropped it, click again." end,
    nottaken = function(p)
        return p.known and "The game ignored the click: click Buy again." or "The AH did not take the click. Checking the listing..."
    end,
}

local PlayerMoney = FM.PlayerGold

local function InCombat()
    local yes = InCombatLockdown and InCombatLockdown()
    return yes and not FM.IsSecret(yes) and true or false
end

-- The listing found is of a list the client does not hold any more: another item was searched since
local function Lost()
    if B.state ~= "found" or not B.found or not FM.ListShows then return false end
    return not FM.ListShows(B.row.key, B.row.bonus or "")
end

-- Whether Buy waits for the client to load the listing's item: asked for while it has not
local function Loading()
    local row = B.row
    if FM.AuctionReady(row.key, B.found.auctionID, row.bonus or "") then
        B.load, B.loadPast = nil, nil
        return false
    end
    local now = GetTime()
    local load = B.load or { since = now }
    B.load = load
    if not load.asked or now - load.asked >= LOAD_ASK then
        load.asked = now
        FM.SearchLoadItem(row.key)
    end
    -- (waited for in vain once: the item's next listing does not wait again)
    if now - load.since >= LOAD_WAIT then B.loadPast = true end
    return not B.loadPast
end

-- Buy can be clicked: an auction found you can pay, no purchase on its way, not blocked, not in combat, at the AH, its item
-- loaded; second value whether only that is missing
local function CanBuy()
    local found = B.found
    if B.state ~= "found" or not found or FM.PurchasePending() or FM.PurchaseBlocked() or InCombat() or not FM.ahOpen
        or FM.PurchaseUndecided(B.row.key) or Lost() then
        return false
    end
    local money = PlayerMoney()
    if money == nil or found.buyout > money then return false end
    local loading = Loading()
    return not loading, loading
end

-- Whether Buy may need a second click: the deep scan's list still loads
local function ScanLoads()
    return B.state == "found" and FM.ScanListLoads()
end

-- The two lines under the item: the buyout (orange when dearer than at the scan, red above your gold) and a note
local function FoundLines()
    local found, row = B.found, B.row
    local money = PlayerMoney()
    local tooDear = money ~= nil and found.buyout > money
    local dearer = type(row.price) == "number" and found.buyout > row.price
    local color = tooDear and RED or (dearer and ORANGE or nil)
    local notes = {}
    if B.note then notes[1] = ORANGE .. B.note:gsub("%.$", "") .. "|r" end
    if dearer then notes[#notes + 1] = "was " .. FM.MoneyFull(row.price) .. HINT .. " when scanned" end
    if tooDear then notes[#notes + 1] = "You have " .. FM.MoneyFull(money) end
    if FM.PurchasePending() then notes[#notes + 1] = STATE_TEXT.other end
    if InCombat() then notes[#notes + 1] = STATE_TEXT.combat end
    if B.loading then notes[#notes + 1] = WHITE .. "Loading the item...|r" end
    if B.buyEnabled and B.scan and not B.note then notes[#notes + 1] = WHITE .. FM.SCAN_LIST_LOADS .. "|r" end
    return "Buyout: " .. FM.MoneyFull(found.buyout, color), HINT .. table.concat(notes, HINT .. ". ") .. "|r"
end

-- The window shows the state now: its lines, Buy on or off, the search button after a blocked purchase
local function Render()
    if not window then return end
    local line1, line2 = "", ""
    B.buyEnabled, B.loading = CanBuy()
    B.waits, B.scan = FM.PurchasePending() ~= nil, ScanLoads()
    if B.state == "found" then
        line1, line2 = FoundLines()
    elseif B.state == "searching" then
        -- (what the request waits for: a deep scan, the sniper's turn, the item's data, ...)
        line1, line2 = STATE_TEXT.searching, HINT .. (FM.SearchRequestText(B.row.key, "upgrade", B.asked) or "") .. "|r"
    else
        -- the two that send you to the Buy tab have a text for that tab hidden (FRV-738)
        line1 = not FM.BuyTabOn() and STATE_TEXT[tostring(B.state) .. "NoBuy"] or STATE_TEXT[B.state] or ""
        -- (a click on an auction the game does not know was not sent: nothing is unclear about it)
        local undecided = B.state == "unsure" and FM.PurchaseUndecided(B.row.key)
        if undecided and undecided.how == "unknown" then line1 = STATE_TEXT.searching end
    end
    if B.state == "gone" or B.state == "bought" then line2 = HINT .. "The row is grey in the Upgrades tab until the next scan's listings.|r" end
    if B.note and B.state ~= "found" and B.state ~= "bought" then line2 = ORANGE .. B.note .. "|r" end
    window.line1:SetText(line1)
    window.line2:SetText(line2)
    local check = Lost() and FM.ListHeldBy() ~= "upgrade" and not InCombat()
    window.buy:SetText(check and "Check" or "Buy")
    window.buy:SetEnabled(B.buyEnabled or check)
    window.search:SetText(B.state == "deaf" and "Open in the AH" or FM.BuyTabOn() and "Show on Buying tab" or "Search at the AH")
    window.search:SetShown(FM.PurchaseBlocked() or B.state == "unknown" or B.state == "deaf")
end

local function SetState(state)
    B.state = state
    Render()
end

local Search

-- The row is looked up again in so many seconds, unless the window is closed or on another row by then: until it is clear
-- what the last click did
local function LookAgain(token, wait)
    C_Timer.After(wait, function()
        if B.token ~= token or B.state ~= "unsure" or B.search or not (window:IsShown() and FM.ahOpen) then return end
        if InCombat() then return LookAgain(token, 2) end
        Search(B.row)
    end)
end

-- While a purchase of the item has no clear answer: the window says so and looks it up from the moment a list can tell
local function Unsure()
    local undecided = FM.PurchaseUndecided(B.row.key)
    if not undecided then return end
    SetState("unsure")
    LookAgain(B.token, math.max(0, undecided.at - GetTime()))
end

-- Another item was searched while the window shows a listing: looked up again at once while the window keeps the list, else
-- the button reads "Check"
local function KeepList()
    if not Lost() then return end
    if FM.ListHeldBy() == "upgrade" and not (FM.PurchasePending() or InCombat())
        and not (B.lookAt and GetTime() - B.lookAt < LIST_AGAIN) then
        return Search(B.row, true)
    end
    Render()
end

-- A listing is shown and Buy, or why it is off, is not what the window drew: a purchase of another listing, from here or from
-- the Buying tab, began or ended since (FRV-1045), the item loaded or is not loaded any more, or the deep scan's list did
local function Outdated()
    if B.state ~= "found" then return false end
    local can, loading = CanBuy()
    return can ~= B.buyEnabled or loading ~= B.loading or (FM.PurchasePending() ~= nil) ~= B.waits or ScanLoads() ~= B.scan
end

---------------------------------------------------------------- the window

local function ShowItem(row)
    local icon
    if C_Item and C_Item.GetItemIconByID then
        local ok, value = pcall(C_Item.GetItemIconByID, row.itemID)
        if ok and not FM.IsSecret(value) then icon = value end
    end
    window.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    local name = row.name or (FM.GetName and FM.GetName(row.key)) or tostring(row.key)
    local hex = "|cFFFFFFFF"
    -- the variant's quality, else the item's (the client's or the saved one, FRV-275)
    local quality = row.quality or (FM.ItemQuality and FM.ItemQuality(row.key))
    if quality and C_Item and C_Item.GetItemQualityColor then
        local ok, _, _, _, value = pcall(C_Item.GetItemQualityColor, quality)
        if ok and type(value) == "string" and not FM.IsSecret(value) then hex = "|c" .. value end
    end
    window.name:SetText(hex .. name .. "|r")
end

local function Build()
    local ok, f = pcall(CreateFrame, "Frame", NAME, UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then f = CreateFrame("Frame", NAME, UIParent) end
    window = f
    f:SetSize(W, H)
    -- it follows the Marketplace window's layer and stays above it (FM.LayerRegister at the end, ui/Layers.lua,
    -- FRV-219; always DIALOG until 1.59)
    local function Place(self) FM.WindowPlace(self, "CENTER", "CENTER", 0, 120) end
    Place(f)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    tinsert(UISpecialFrames, NAME) -- Esc closes it; guide: window.esc
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", f, "TOP", 0, -6)
    title:SetText("Buy this listing")
    -- the item: its icon and name with the suffix, its own tooltip on hover
    local item = CreateFrame("Button", nil, f)
    f.item = item
    item:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -34)
    item:SetSize(W - 32, 36)
    f.icon = item:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(32, 32)
    f.icon:SetPoint("LEFT", item, "LEFT", 0, 0)
    f.name = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    f.name:SetPoint("LEFT", f.icon, "RIGHT", 8, 0)
    f.name:SetPoint("RIGHT", item, "RIGHT", 0, 0)
    f.name:SetJustifyH("LEFT")
    f.name:SetWordWrap(false)
    item:SetScript("OnEnter", function(self)
        local row = B.row
        if not (row and type(row.link) == "string") then return end
        FM.ItemTooltip(function()
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            return self
        end, row.link, function() end) -- no lines of ours, but Pawn's stay (FRV-961)
    end)
    item:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.line1 = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.line1:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -80)
    f.line1:SetPoint("RIGHT", f, "RIGHT", -18, 0)
    f.line1:SetJustifyH("LEFT")
    f.line2 = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.line2:SetPoint("TOPLEFT", f.line1, "BOTTOMLEFT", 0, -6)
    f.line2:SetPoint("RIGHT", f, "RIGHT", -18, 0)
    f.line2:SetJustifyH("LEFT")
    -- Buy calls PlaceBid in its own OnClick (a click, as HasRestrictions asks)
    f.buy = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.buy:SetSize(100, 24)
    f.buy:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 14)
    f.buy:SetText("Buy")
    f.buy:SetScript("OnClick", function() FM.UpgradeBuyClick() end)
    f.buy:HookScript("OnEnter", function()
        if Outdated() then Render() end
    end)
    f.cancel = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.cancel:SetSize(100, 24)
    f.cancel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 14)
    f.cancel:SetText("Cancel")
    f.cancel:SetScript("OnClick", function() f:Hide() end)
    -- after a blocked purchase, or for a listing that cannot be told apart: the item on the Buy tab, or in the AH's own
    -- search with that tab hidden (its text: Render)
    f.search = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.search:SetSize(150, 24)
    f.search:SetPoint("BOTTOM", f, "BOTTOM", 0, 14)
    f.search:SetScript("OnClick", function()
        local row = B.row
        if row and B.state == "deaf" then
            if FM.BuyOpenInAH(row.key) then
                FM.Print("Searched it at the Auction House: its own Buy tab lists it.")
                f:Hide()
            else
                FM.PrintError("Failed to search the Auction House.")
            end
            return
        end
        if not (row and FM.BuyShowSelection) then return end
        -- every variant of the item: which one the listing is could not be told, or the player looks for it themselves
        local entries = { { key = row.key } }
        local ok
        if FM.BuyTabOn() then
            ok = FM.BuyShowSelection(row.name or FM.GetName(row.key), entries)
        else
            ok = FM.SearchAtAH(entries)
        end
        if ok then f:Hide() end
    end)
    f.search:Hide()
    -- closed: nobody waits for the lookup any more (a purchase on its way still is listened to)
    f:SetScript("OnHide", function()
        B.search = nil
        FM.SearchRequestDrop("upgrade")
    end)
    -- what the lookup waits for, as long as it waits; a purchase of another listing of the item ended without a clear answer
    local elapsed = 0
    f:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.5 then return end
        elapsed = 0
        if B.state == "searching" then Render() end
        if B.state == "found" then Unsure() end
        KeepList()
        if Outdated() then Render() end
    end)
    f:Hide()
    if FM.LayerRegister then FM.LayerRegister(f, "market", false, Place) end
end

---------------------------------------------------------------- the lookup

-- The cheapest auction of an answer (scan/Search.lua: entry.list, cheapest first) that is the row's variant, has a buyout
-- and is not yours, before it one you clicked whose late answer can still come (FM.PurchaseAgain): { auctionID, buyout, listed }; second, whether the row's listing cannot be told: an auction whose
-- variant is not known was left out, the answer is only the cheapest part of a longer one, or the row itself has no bonus
-- IDs while other variants are listed (a deep scan stores "" for an auction whose link it could not read, FRV-200; review
-- round 2)
local function Cheapest(live, row)
    local bonus = row.bonus or ""
    local unsure, first = live.partial == true, nil
    for _, e in ipairs(live.list or {}) do
        local _, ghost = FM.AuctionTried(e.auctionID)
        if not e.own and not ghost then -- (one the server does not find may stay listed)
            if e.bonus == bonus and e.auctionID then
                local again = FM.PurchaseAgain(e.auctionID)
                if again or not first then first = e end
                if again then break end
            elseif e.bonus == nil or bonus == "" then
                unsure = true -- never bought: which variant it is is not known
            end
        end
    end
    if first then return { auctionID = first.auctionID, buyout = first.unit, listed = first.qty }, false end
    return nil, unsure
end

-- The lookup's request ended (scan/SearchQueue.lua): the listing found, else it is gone (or, when it cannot be told apart
-- from the item's other variants, the plain search is offered and the row stays as it is)
function FM.UpgradeCheckEnded(key, bonus)
    local at, row = B.search, B.row
    if not at or row.key ~= key or (B.asked or "") ~= (bonus or "") then return end
    local ended = FM.SearchRequestEnded(key, "upgrade", bonus)
    if not ended then return end
    if bonus == "s0" then bonus = "" end -- (its listings without a suffix, FM.ListBonus)
    B.search = nil
    local undecided = FM.PurchaseUndecided(key) -- (no answer, or one to a search older than the click)
    if undecided or (bonus or "") ~= (row.bonus or "") then -- (or it told of another variant: now the row's own)
        SetState("unsure")
        return LookAgain(B.token, undecided and ((undecided.how == "nottaken" or undecided.how == "unknown") and LIST_AGAIN or LOOK_AGAIN) or 0)
    end
    local live, t = FM.LiveAnswer(key, bonus, at, true)
    -- only the first part of a longer answer that does not list the variant: it may be further on (FRV-777, Cheapest)
    if not live or t < at then live, t = FM.LiveAnswer(key, bonus, at) end
    if FM.SearchUnanswered(ended.how) or not live or t < at then return SetState("noanswer") end
    local found, unsure = Cheapest(live, row)
    if found then
        B.found = found
        SetState("found")
        -- (a check of all the item's variants ended with another one's list: now the listing's own)
        local token = B.token
        if Lost() then
            C_Timer.After(0, function()
                if B.token == token and window:IsShown() then KeepList() end
            end)
        end
        return
    end
    if unsure then return SetState("unknown") end -- maybe still listed: not marked gone
    FM.UpgradeMarkGone(row)
    SetState("gone")
    if FM.RefreshTable then FM.RefreshTable() end -- the row turns grey
end

-- The row is looked up; the variant of a purchase without a clear answer goes before it (none known: the whole item).
-- list: only the list its listing stands in, which the client has to hold (scan/ItemList.lua)
Search = function(row, list)
    local undecided = FM.PurchaseUndecided(row.key)
    local bonus = row.bonus ~= "" and row.bonus or nil
    if undecided then
        bonus = undecided.bonus or (undecided.how == "nottaken" or undecided.how == "unknown") and FM.ListBonus(row.key, undecided.p.variant) or nil
    elseif list then
        bonus = FM.ListBonus(row.key, row.bonus or "")
    end
    local kind, told = FM.SearchKind(row.key, nil, bonus ~= nil)
    B.search, B.asked, B.lookAt = FM.Now(), bonus, GetTime()
    B.state = "searching"
    if not FM.SearchRequest(row.key, kind, "upgrade", true, told, true, bonus) then
        B.search = nil
        return SetState("failed")
    end
    Render()
end

-- Shift+click on an Upgrades row at the AH, or its menu's "Buy this listing": the window on the row, the listing
-- looked up (not in combat, not after a blocked purchase). Gear you own (a set bundle's piece:
-- the tab lists no such row since FRV-605, and a bundle offers only its listings) buys nothing: one chat line says where
-- it is
function FM.UpgradeBuyOpen(row)
    if type(row) ~= "table" or type(row.itemID) ~= "number" then return end
    if row.owned then
        local name = row.name or (FM.GetName and FM.GetName(row.key)) or tostring(row.key)
        FM.Print(name .. " is yours already: it is in your " .. (FM.UpgradePlaceText and FM.UpgradePlaceText(row) or "bags") .. ".")
        return
    end
    if not FM.ahOpen then
        FM.Print("Open the Auction House to buy this listing.")
        return
    end
    if not window then Build() end
    B.token = B.token + 1
    B.row, B.found, B.search, B.note, B.load, B.loadPast = row, nil, nil, nil, nil, nil
    if FM.ListTouch then FM.ListTouch("upgrade") end
    FM.PurchaseHear(row.key)
    ShowItem(row)
    window:Show()
    if FM.PurchaseBlocked() then return SetState("blocked") end
    if InCombat() then return SetState("combat") end
    Search(row)
end

---------------------------------------------------------------- the purchase

-- The purchase moved on (p.result nil: the call went out) or ended; p.token: the window may be on another row by now
-- (a click the AH dropped: the same listing again)
local RESULT_STATE = { bought = "bought", noanswer = "unsure", gone = "unsure", refused = "unsure", blocked = "blocked",
    dropped = "found", nottaken = "unsure", unknown = "unsure" }

local function OnPurchase(p)
    -- bought: a set bundle counts it as yours until the next snapshot (FRV-289)
    if p.result == "bought" then FM.UpgradeMarkGone(p.row, true) end
    if B.token == p.token or p.result == "blocked" then
        B.note = p.result and NOTE[p.result] and NOTE[p.result](p) or nil
        if p.result == "bought" and B.search then -- (its late answer: the lookup has nothing left to tell)
            B.search = nil
            FM.SearchRequestDrop("upgrade")
        end
        if p.result == "nottaken" and p.known then
            SetState("found") -- (the same listing again)
        elseif (p.result == "nottaken" or p.result == "unknown") and FM.PurchaseDeaf(p.key) then
            B.note = nil
            SetState("deaf") -- (no lookup: another click would do as little)
        elseif p.result == "again" or p.result == "lost" then
            Render() -- (the answer that told it ends the lookup next)
        else
            SetState(not p.result and "buying" or RESULT_STATE[p.result] or "failed")
        end
        if B.state == "unsure" then Unsure() end
    end
    if p.result == "bought" and FM.RefreshTable then FM.RefreshTable() end -- the row turns grey
end

-- Buy's click: PlaceBid with the buyout as the amount, once. Returns true when the call went out
function FM.UpgradeBuyClick()
    if FM.ListTouch then FM.ListTouch("upgrade") end
    if not CanBuy() then
        KeepList() -- (the button read "Check", or another item was searched a moment ago)
        return false
    end
    if FM.AHClickWaits and FM.AHClickWaits() then
        B.note = FM.AH_LAST_CLICK
        Render()
        return false
    end
    local found = B.found
    B.note = nil
    return FM.PurchaseAuction({ owner = "upgrade", on = OnPurchase, key = B.row.key, row = B.row, token = B.token, units = 1,
        auctionID = found.auctionID, buyout = found.buyout, listed = found.listed, variant = B.row.bonus })
end

-- The window keeps the client's list while it shows a listing, or looks for it (scan/ItemList.lua)
local KEEPS = { found = true, searching = true, unsure = true, buying = true }
if FM.ListHolder then
    FM.ListHolder("upgrade", function()
        return window ~= nil and window:IsShown() and KEEPS[B.state] == true and not FM.PurchaseBlocked()
    end)
    FM.OnListTaken(function()
        if window and window:IsShown() then KeepList() end
    end)
end

-- Closing the AH closes the window; a fight, a change of your gold or its end shows on Buy at once
FM.On("AUCTION_HOUSE_CLOSED", function()
    if window then window:Hide() end
end)
for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_MONEY" }) do
    FM.On(event, function()
        if window and window:IsShown() then Render() end
    end)
end

-- What the window shows, for the tests: { state, found, buy (Buy enabled), line1, line2, blocked }
function FM.UpgradeBuyState()
    return { state = B.state, found = B.found, buy = B.buyEnabled and true or false, blocked = FM.PurchaseBlocked(),
        line1 = window and window.line1:GetText() or nil, line2 = window and window.line2:GetText() or nil,
        shown = window ~= nil and window:IsShown() or false }
end
