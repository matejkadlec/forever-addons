local _, FM = ...

-- Small buttons on the Auction House title bar, right to left: "FFM: snipe" opens the snipe window (sniping runs
-- while it is open), "FFM: scan" starts a deep scan (FRV-84; disabled while one runs or the server's 15 minutes are
-- not over, the tooltip says why), "FFM: table" opens the market table. A part that is off has no button, and
-- "Show the FFM: buttons on the Auction House window" off hides all three (FRV-596, FM.AHButtonShown). On our own pages
-- the window's title stands left of them (FRV-1145, FM.AHTitlePlace).
-- The marketplace's search in Blizzard's own Auction House window (FM.SearchAtAH), where a click on a row goes while the
-- Buying tab is hidden (FRV-738; the search of every click until FRV-503): the query Enter in its search box sends (FRV-762).

---------------------------------------------------------------- the search in Blizzard's window

-- The sorts of Blizzard's Buy list (its saved g_auctionHouseSortsBySearchContext of the browse), copied; price, then
-- name like Blizzard's browse default without them
local function BrowseSorts()
    local order = Enum and Enum.AuctionHouseSortOrder
    if not order then return {} end
    local sorts = {}
    local saved = _G.g_auctionHouseSortsBySearchContext
    local context = AuctionHouseSearchContext and AuctionHouseSearchContext.BrowseAll
    local list = type(saved) == "table" and context ~= nil and saved[context]
    if type(list) == "table" then
        for _, s in ipairs(list) do
            if type(s) == "table" and type(s.sortOrder) == "number" then
                sorts[#sorts + 1] = { sortOrder = s.sortOrder, reverseSort = s.reverseSort == true }
            end
        end
    end
    if #sorts == 0 then
        sorts = { { sortOrder = order.Price, reverseSort = false }, { sortOrder = order.Name, reverseSort = false } }
    end
    return sorts
end

-- An entry of a search: an item key, or { key, name, ... } (FM.ShoppingList has both)
local function EntryKey(entry)
    if type(entry) == "table" then return entry.key end
    return entry
end

-- An entry's name as Blizzard's search box takes it: the row's own of its variant ("Engraved Pauldrons of Power",
-- FRV-271), else the item's; nil while it is not known (FM.GetName gives "item:...")
local function EntryName(entry)
    local name = type(entry) == "table" and entry.name or nil
    if type(name) ~= "string" or FM.IsSecret(name) or name == "" then
        local key = EntryKey(entry)
        name = key and FM.GetName(key)
    end
    if type(name) ~= "string" or name:find("^item:") then return nil end
    return name
end

-- Blizzard's Buy list shown with this text in its search box. The box empties when the search bar shows, so the text goes
-- in after the page. SetDisplayMode runs from AddOn code here, so only from another page (docs/forever-api-notes.md,
-- Auction House: taint)
local function ShowBrowse(text)
    local frame, modes = _G.AuctionHouseFrame, _G.AuctionHouseFrameDisplayMode
    if not (frame and modes and modes.Buy) then return end
    if frame.GetDisplayMode and frame.SetDisplayMode and frame:GetDisplayMode() ~= modes.Buy then
        pcall(frame.SetDisplayMode, frame, modes.Buy)
    end
    if frame.SetSearchText then pcall(frame.SetSearchText, frame, text) end
end

-- The search of the last click until Blizzard's list has its answer (FRV-762): { call (sends it), key, form ("name" or
-- "keys", for the log), tries, at (since when it waits to go out), sentAt, answeredAt, mark }. It goes out at once, or
-- as soon as the AH's message throttle is free: in the maintainer's log the marketplace's own checks right after the
-- opening of the AH kept it busy for seconds. One that gets no answer, or an answer without a single row, goes out once
-- more. Until it is over the marketplace's other searches wait (FM.AHSearchWaits; scan/SearchQueue.lua)
local SEARCHES = 2    -- how often it goes out at most
local READY_WAIT = 3  -- it waits this long at most for the throttle, then goes out all the same
local ANSWER_WAIT = 3 -- no answer after this long: it is lost
local asked
local sending = false -- our own browse search is on the stack (the hooks below tell ours from anyone else's)

function FM.AHSearchWaits()
    return asked ~= nil
end

local function Throttled()
    local ready = C_AuctionHouse.IsThrottledMessageSystemReady
    if not ready then return false end
    local ok, is = pcall(ready)
    return ok and not FM.IsSecret(is) and is == false
end

local function Send(search)
    search.tries, search.sentAt, search.answeredAt = search.tries + 1, FM.SearchGoes(search.key), nil
    search.mark = FM.AHTrafficMark and FM.AHTrafficMark() or nil
    sending = true
    local ok, err = pcall(search.call)
    sending = false
    return ok, err
end

-- One search of it is over: "rows" and how many, "empty", "no answer", "dropped" (by the AH's throttle) or "refused", a
-- line of R.searchLog each (asker "click"); without a row it goes out once more
local function Ended(search, how, rows, full)
    if FM.SearchLog then
        FM.SearchLog({ key = search.key, who = "click", call = "b", form = search.form, sentAt = search.sentAt,
            answeredAt = search.answeredAt, mark = search.mark }, how, rows, full)
    end
    search.sentAt, search.at = nil, GetTime()
    if how == "rows" or search.tries >= SEARCHES then asked = nil end
end

local function Step()
    local search = asked
    if not search then return end
    if not FM.ahOpen then
        asked = nil
        return
    end
    local now = GetTime()
    if search.sentAt then
        if now - search.sentAt < ANSWER_WAIT then return end
        Ended(search, "no answer")
        if not asked then return end
    end
    if Throttled() and now - search.at < READY_WAIT then return end
    if not Send(search) then Ended(search, "refused") end
end

local ticker
local function Watch()
    if ticker or not (C_Timer and C_Timer.NewTicker) then return end
    ticker = C_Timer.NewTicker(0.2, function()
        Step()
        if not asked and ticker then
            ticker:Cancel()
            ticker = nil
        end
    end)
end

-- The answer of a browse search: Blizzard's list reads it by itself, this only whether there was one
local function Answered()
    local search = asked
    if not (search and search.sentAt) then return end
    local ah = C_AuctionHouse
    local ok, rows = pcall(ah.GetBrowseResults)
    if not ok or type(rows) ~= "table" then return end
    local okFull, full = pcall(ah.HasFullBrowseResults)
    full = okFull and not FM.IsSecret(full) and full == true
    if not rows[1] and not full then return end -- its rows are still to come
    search.answeredAt = GetTime()
    Ended(search, rows[1] and "rows" or "empty", #rows, full)
    Step()
end

-- Another browse search (Blizzard's search box, its favorites, another AddOn): the list is that one's now
local hooked = false
local function HookBrowse()
    local ah = C_AuctionHouse
    if hooked or not (ah and hooksecurefunc) then return end
    hooked = true
    for _, name in ipairs({ "SendBrowseQuery", "SearchForFavorites", "SearchForItemKeys" }) do
        if ah[name] then
            hooksecurefunc(ah, name, function()
                if not sending then asked = nil end
            end)
        end
    end
end

FM.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", Answered)
FM.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", Step)
FM.On("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
    if asked and asked.sentAt then Ended(asked, "dropped") end
end)

-- Searches these entries (EntryKey) in Blizzard's own Auction House window and shows its Buy list.
-- One item: the search of its name, as typed into the search box, which shows it (none of the player's filters, which
-- could hide it). Several, or one without a known name: one search by item ID for all of them (C_AuctionHouse.
-- SearchForItemKeys), the box empty. Both answers arrive as any browse's, so Blizzard's list shows them. Returns how many
-- items it searched, or nil and why not
function FM.SearchAH(entries)
    local api = C_AuctionHouse
    local ids, seen = {}, {}
    for _, entry in ipairs(entries) do
        local key = EntryKey(entry)
        local id = key and FM.ItemIDFromKey(key)
        if id and not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    if not ids[1] then return 0 end
    local name = not entries[2] and EntryName(entries[1]) or nil
    local search = { key = tostring(ids[1]), tries = 0, at = GetTime() }
    if name and api and api.SendBrowseQuery then
        search.form = "name"
        search.call = function() api.SendBrowseQuery(FM.BrowseQuery(name, BrowseSorts())) end
    elseif api and api.SearchForItemKeys and api.MakeItemKey then
        local itemKeys = {}
        for _, id in ipairs(ids) do
            for _, itemKey in ipairs(FM.BrowseKeys(id)) do itemKeys[#itemKeys + 1] = itemKey end
        end
        if not itemKeys[1] then return 0 end
        search.form = "keys"
        search.call = function() api.SearchForItemKeys(itemKeys, BrowseSorts()) end
        name = nil
    else
        return nil, "this client has no such search"
    end
    HookBrowse()
    if not Throttled() then
        local ok, err = Send(search)
        if not ok then return nil, tostring(err) end
    end
    asked = search
    Watch()
    ShowBrowse(name or "")
    return #ids
end

-- "Use Auctionator tabs on the auction house" (FRV-807): the entries' names searched on Auctionator's Shopping tab through
-- its public API, which selects that tab itself. Returns how many, nil when it cannot (Blizzard's list then searches)
local function SearchAuctionator(entries)
    local api = type(_G.Auctionator) == "table" and _G.Auctionator.API
    local search = type(api) == "table" and type(api.v1) == "table" and api.v1.MultiSearchExact
    if type(search) ~= "function" then return nil end
    local names, seen = {}, {}
    for _, entry in ipairs(entries) do
        local name = EntryName(entry)
        if name and not seen[name] then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    if not (names[1] and pcall(search, "ForeverFreeMarket", names)) then return nil end
    return #names
end

-- What the clicks and buttons that lead to the Buying tab do without it (FRV-738): the entries searched by Auctionator while
-- its tabs are used, else in Blizzard's list of the Auction House window, the chat saying why when that cannot be. Returns
-- how many items it searched, nil for none
function FM.SearchAtAH(entries)
    if not FM.ahOpen then
        FM.Print("Open the Auction House to search it.")
        return nil
    end
    local shopping = FM.UseAuctionatorTabs() and SearchAuctionator(entries)
    if shopping then return shopping end
    local n, err = FM.SearchAH(entries)
    if not n then
        FM.PrintError("Failed to search the AH: " .. tostring(err))
        return nil
    end
    return n > 0 and n or nil
end

---------------------------------------------------------------- the buttons

local button
local scanButton
local tableButton

-- "FFM: scan" is enabled only when a click would start a deep scan
local function UpdateScanButton()
    if not scanButton then return end
    scanButton:SetEnabled(FM.DeepScanRefusal() == nil)
end

-- The window's title (FRV-1145): on a page of ours, whose name is long, centered between the portrait and the leftmost of
-- the buttons, which cover the window's middle; on every other page, and with no button shown, where Blizzard has it.
-- Blizzard's own SetTitleOffsets (PortraitFrame.lua; nil: its default) moves the title's two anchors and writes no field.
-- Called when a page of ours shows or hides (ui/ah/Host.lua) and when the buttons change
local TITLE_GAP = 6
local leftmost  -- the leftmost button that shows
local titleAt   -- the right offset set here, nil: Blizzard's
function FM.AHTitlePlace()
    local frame = _G.AuctionHouseFrame
    if not (frame and frame.SetTitleOffsets) then return end
    local edge, right
    if leftmost and FM.AHPageShown() then edge, right = leftmost:GetLeft(), frame:GetRight() end
    local at = edge and right and edge - right - TITLE_GAP or nil
    if at == titleAt then return end
    titleAt = at
    frame:SetTitleOffsets(nil, at)
end

-- The buttons that show (FM.AHButtonShown), side by side from the AH's X to the left without a gap for a hidden one;
-- laid out again only when that changed (the scan's progress calls FM.UpdateAHButton every frame)
local laidOut
local function LayoutButtons()
    local frame = _G.AuctionHouseFrame
    if not (button and tableButton and frame) then return end
    local list, sign = { { "snipe", button }, { "scan", scanButton }, { "table", tableButton } }, ""
    for _, b in ipairs(list) do
        b.on = FM.AHButtonShown(b[1])
        sign = sign .. (b.on and "1" or "0")
    end
    if sign == laidOut then return end
    laidOut = sign
    local last
    for _, b in ipairs(list) do
        b[2]:SetShown(b.on)
        if b.on then
            b[2]:ClearAllPoints()
            if last or frame.CloseButton then
                b[2]:SetPoint("RIGHT", last or frame.CloseButton, "LEFT", -4, 0)
            else
                b[2]:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -30, -2)
            end
            last = b[2]
        end
    end
    leftmost = last
    FM.AHTitlePlace()
end

function FM.UpdateAHButton()
    UpdateScanButton()
    LayoutButtons()
    if not button then return end
    button:SetText(FM.SnipeIsActive and FM.SnipeIsActive() and "FFM: sniping" or "FFM: snipe")
end

local function ShowTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine(FM.COLOR.ORANGE .. "Forever|r Free Market Sniper")
    local key = GetBindingKey("FOREVERMARKET_SNIPE")
    GameTooltip:AddLine("Opens the sniper window. While it is open here, your sniped items are searched and every mouse wheel step anywhere on screen buys the newest offer at or under their price; hold Shift to scroll a window instead (Shift + wheel never buys). Also /ffm snipe"
        .. (key and (" or the key " .. GetBindingText(key)) or "") .. ".", 1, 1, 1, true)
    GameTooltip:Show()
end

-- Where the latest snapshot (r.last) came from: a feed import writes it too, so it is not always a deep scan
local SNAPSHOT_SOURCE = { fm = "deep scan", aucr = "Auctionator's full scan", api = "Battle.net feed",
    rep = "another AddOn's full scan", pack = "Market Data" }

-- What a deep scan is, how old the latest snapshot is and what made it, and why the button is disabled now
local function ShowScanTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine(FM.COLOR.ORANGE .. "Forever|r Free Market deep scan")
    GameTooltip:AddLine(FM.GuideWord("deepScan").text, 1, 1, 1, true) -- the word of the help page (core/Guide.lua, FRV-449)
    local r = FM.HouseR()
    local last = r and r.last
    local source = last and SNAPSHOT_SOURCE[last.source]
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Latest snapshot: " .. (last and last.t and (FM.FormatAge(FM.Now() - last.t) .. " ago"
        .. (source and (" (" .. source .. ")") or "")) or "none yet"), 0.6, 0.8, 1)
    local refusal = FM.DeepScanRefusal()
    if refusal then GameTooltip:AddLine(refusal, 1, 0.5, 0.2, true) end
    GameTooltip:Show()
end

local function CreateButton()
    local frame = _G.AuctionHouseFrame
    if button or not frame then return end
    button = CreateFrame("Button", "ForeverMarketAHButton", frame, "UIPanelButtonTemplate")
    button:SetSize(94, 20)
    local anchor = frame.CloseButton -- (the buttons' places: LayoutButtons)
    button:SetFrameLevel((anchor and anchor:GetFrameLevel() or frame:GetFrameLevel()) + 2)
    button:SetScript("OnClick", function() FM.ToggleSnipe() end) -- guide: ah.buttons
    button:SetScript("OnEnter", ShowTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- deep scan, left of the snipe button: the same deep scan as the automatic one (FM.StartDeepScan)
    scanButton = CreateFrame("Button", "ForeverMarketAHScanButton", frame, "UIPanelButtonTemplate")
    scanButton:SetSize(84, 20)
    scanButton:SetFrameLevel(button:GetFrameLevel())
    scanButton:SetText("FFM: scan")
    scanButton:SetMotionScriptsWhileDisabled(true) -- the tooltip says why it is disabled
    scanButton:SetScript("OnClick", function() -- guide: ah.buttons
        FM.StartDeepScan(true)
        UpdateScanButton()
    end)
    scanButton:SetScript("OnEnter", ShowScanTooltip)
    scanButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- the 15 minutes end and the scan's progress move on by themselves: look twice a second while the AH is open
    scanButton:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = (self.elapsed or 0) + elapsed
        if self.elapsed < 0.5 then return end
        self.elapsed = 0
        UpdateScanButton()
        if GameTooltip:IsOwned(self) then ShowScanTooltip(self) end
    end)

    -- the marketplace, left of the scan button
    tableButton = CreateFrame("Button", "ForeverMarketAHTableButton", frame, "UIPanelButtonTemplate")
    tableButton:SetSize(84, 20)
    tableButton:SetFrameLevel(button:GetFrameLevel())
    tableButton:SetText("FFM: table")
    tableButton:SetScript("OnClick", function() FM.ToggleTable() end) -- guide: ah.buttons
    tableButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:AddLine(FM.COLOR.ORANGE .. "Forever|r Free Market")
        local key = GetBindingKey("FOREVERMARKET_TABLE")
        -- its tabs as they are since 1.88 (FRV-427: Materials, Favorites and Vendor are no tabs any more)
        GameTooltip:AddLine("The plan, crafts and flips; recipes to learn, mobs to farm and gear upgrades; your profit and every item's prices. Also /ffm"
            .. (key and (" or the key " .. GetBindingText(key)) or "") .. ".", 1, 1, 1, true)
        GameTooltip:AddLine(FM.BuyTabOn() and "Click a row (AH open): what it buys at the AH opens on the Buying tab of this window, with live prices and a Buy button."
            or FM.UseAuctionatorTabs() and "Click a row (AH open): what it buys is searched on Auctionator's Shopping tab."
            or "Click a row (AH open): what it buys is searched here, in the Auction House's own window.", 0.6, 0.8, 1, true)
        GameTooltip:AddLine((FM.GuideKeys("row.snipe") and (FM.GuideKeys("row.snipe") .. " on a row: snipe") or "Snipe") .. " what it buys at the AH at the row's prices (a pick: what is still to buy of every AH purchase of its plan). Its right-click menu: Snipe materials... (how many items, what is still missing) or, on Picks, Add plan to sniper.", 0.6, 0.8, 1, true)
        GameTooltip:Show()
    end)
    tableButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- the guided tour's Auction House steps (core/Tour.lua, FRV-162, FRV-167) point at the three buttons and keep their
    -- bubbles beside the AH window: the tour only reads its rectangle, it writes nothing onto Blizzard's frame
    FM.TourAnchor("ah.table", tableButton)
    FM.TourAnchor("ah.scan", scanButton)
    FM.TourAnchor("ah.snipe", button)
    FM.TourAnchor("ah.window", frame)
    if FM.LayerGuest then
        for _, b in ipairs({ button, scanButton, tableButton }) do FM.LayerGuest(b) end
    end
    FM.UpdateAHButton()
end

FM.On("AUCTION_HOUSE_SHOW", function()
    CreateButton()
    FM.UpdateAHButton()
end)
