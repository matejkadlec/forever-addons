local _, ns = ...

-- The prices at the PvP vendors (FRV-677): while a merchant is open, every reward and seal it offers is read with its
-- price and saved for all characters (ForeverPvPGearingDB.prices), and /fpg prices lists what is known. The aim's
-- offers are highlighted there and the way to a vendor is shown (FRV-682). It only reads: nothing here buys. The
-- merchant calls are in docs/forever-api-notes.md, Merchants.

local L = ns.L
local COLOR = ns.COLOR
local IsSecret = ns.IsSecret

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local print = print
local select = select
local tonumber = tonumber
local type = type
local string_format = string.format
local CreateFrame = CreateFrame
local C_Timer = C_Timer

-- An offer the client has not loaded yet is read again this often, this many times (seconds between)
local READ_AGAIN = 5
local READ_AGAIN_AFTER = 1

--------------------------------------------------------------------------------
-- Reading the open merchant
--------------------------------------------------------------------------------

-- The item an offer sells, nil while the client does not tell
local function OfferItem(index)
    return ns.Number(ns.Ask(GetMerchantItemID, index)) or ns.LinkItem(ns.Ask(GetMerchantItemLink, index))
end

-- Whether a currency's name is Honor's (a cost entry without a link)
local function IsHonorName(name)
    local info = ns.Ask(C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo, ns.CURRENCIES.honor)
    return type(info) == "table" and not IsSecret(info.name) and info.name == name
end

-- An offer's cost entries for ns.PriceFromCost, nil while one is missing, hidden or not loaded
local function ReadCost(index)
    local count = ns.Number(ns.Ask(GetMerchantItemCostInfo, index))
    if not count or count < 1 then
        return nil
    end
    local entries = {}
    for i = 1, count do
        local ok, _, value, link, currencyName = pcall(GetMerchantItemCostItem, index, i)
        value = ok and ns.Number(value)
        if not value or IsSecret(link) or IsSecret(currencyName) then
            return nil
        end
        local entry = { value = value }
        if type(link) ~= "string" then
            if type(currencyName) ~= "string" or not IsHonorName(currencyName) then
                return nil
            end
            entry.currency = ns.CURRENCIES.honor
        elseif link:find("currency:", 1, true) then
            entry.currency = ns.Number(ns.Ask(C_CurrencyInfo and C_CurrencyInfo.GetCurrencyIDFromLink, link))
                or tonumber(link:match("currency:(%d+)"))
        else
            entry.item = ns.LinkItem(link)
        end
        entries[i] = entry
    end
    return entries
end

-- The texts of an offer's tooltip, nil while it cannot be read or the item is not loaded (its tooltip then lacks lines)
local function OfferTexts(index, id)
    if ns.Ask(C_Item and C_Item.IsItemDataCachedByID, id) ~= true then
        ns.Ask(C_Item and C_Item.RequestLoadItemDataByID, id)
        return nil
    end
    local data = ns.Ask(C_TooltipInfo and C_TooltipInfo.GetMerchantItem, index)
    if type(data) ~= "table" or IsSecret(data.lines) or type(data.lines) ~= "table" then
        return nil
    end
    local texts = {}
    for _, line in ipairs(data.lines) do
        local text = not IsSecret(line) and type(line) == "table" and line.leftText
        if not IsSecret(text) and type(text) == "string" then
            texts[#texts + 1] = text
        end
    end
    return texts
end

-- The rank an offer's tooltip asks for ("Requires Knight-Captain / Legionnaire (Rank 8)"): its number, 0 without such a
-- line, nil while it is not told (OfferTexts). Whether the line goes once the rank is reached is not known yet
local function RankLine(index, id)
    local texts = OfferTexts(index, id)
    for _, text in ipairs(texts or {}) do
        local rank = tonumber(text:match("%(%D+(%d+)%)%s*$"))
        if rank and rank >= 1 and rank <= 14 then
            return rank
        end
    end
    return texts and 0
end

-- The standing an offer's tooltip asks for ("Requires Stormpike Guard - Exalted"): 5 (Friendly) to 8, false without such
-- a line, nil while it is not told
local function StandingLine(index, id)
    local texts, format = OfferTexts(index, id), _G.ITEM_REQ_REPUTATION
    if type(format) ~= "string" then
        return texts and false
    end
    -- the client's own text as a pattern, its two names captured
    local pattern = "^" .. format:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%%s", "(.+)") .. "$"
    for _, text in ipairs(texts or {}) do
        local _, name = text:match(pattern)
        for standing in pairs(name and ns.STANDING_STARTS or {}) do
            if name == _G["FACTION_STANDING_LABEL" .. standing]
                or name == _G["FACTION_STANDING_LABEL" .. standing .. "_FEMALE"] then
                return standing
            end
        end
    end
    return texts and false
end

-- The NPC ID of the open merchant or quest giver, nil when it cannot be read
local function OpenNPC()
    local guid = ns.Ask(UnitGUID, "npc")
    return type(guid) == "string" and tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")) or nil
end

-- An offer's price, nil when it is not told whole
local function ReadPrice(index)
    local info = ns.Ask(C_MerchantFrame and C_MerchantFrame.GetItemInfo, index)
    if type(info) ~= "table" then
        return nil
    end
    local gold, extended, purchasable = ns.Number(info.price), info.hasExtendedCost, info.isPurchasable
    if not gold or IsSecret(extended) then
        return nil
    end
    local entries = {}
    if extended then
        entries = ReadCost(index)
        if not entries then
            return nil
        end
    end
    local price = ns.PriceFromCost(gold, entries)
    if price and not IsSecret(purchasable) then
        price.purchasable = purchasable
    end
    return price
end

-- A pick sold for a standing with a battleground's faction (FRV-1256): its price at Neutral and the standing its tooltip asks
-- for are saved in the account's picks and win over the list. Returns whether all of it was told
local function ReadPick(index, id, char)
    local store, reputation = ns.GetStore(), ns.REPUTATIONS[ns.PICKS[id].reputation][char.faction or ""]
    local mine = reputation and (char.standings or {})[reputation.id]
    local price = mine and ReadPrice(index)
    if not price or price.honor ~= 0 or price.marks then
        -- without the player's standing the price at Neutral is not known, and one in another currency is no such offer
        return mine == nil or price ~= nil
    end
    store.picks = type(store.picks) == "table" and store.picks or {}
    local old, standing = store.picks[id] or {}, StandingLine(index, id)
    local new = { gold = ns.NeutralGold(price.gold, mine), standing = standing or old.standing, time = ns.Now() }
    store.picks[id] = new
    if new.gold ~= old.gold or new.standing ~= old.standing then
        ns.PlanChanged()
    end
    return standing ~= nil
end

-- Read every offer that is a reward or a seal and save its price, and those of the picks for a standing. Returns how many prices were read and how many
-- offers could not be read yet, or not their rank line
function ns.ReadMerchant()
    local store, char = ns.GetStore(), ns.GetCharacter()
    local count = ns.Number(ns.Ask(GetMerchantNumItems)) or 0
    if not store then
        return 0, 0
    end
    local npc, now = OpenNPC(), ns.Now()
    local read, unread, told = 0, 0, {}
    for index = 1, count do
        local id = OfferItem(index)
        local kind, slot = ns.KindOf(id or 0)
        if not id then
            unread = unread + 1
        elseif kind then
            local price = ReadPrice(index)
            if price then
                price.vendor, price.time = npc, now
                price.rankLine, price.myRank = RankLine(index, id), char and char.rank and char.rank.level
                local old = ns.RecordPrice(store.prices, id, price)
                read = read + 1
                ns.PlanChanged()
                if not price.rankLine then
                    unread = unread + 1
                end
                if old then
                    local text = string_format(L.PRICE_CHANGED_TO, L.KINDS[kind], L.SLOTS[slot],
                        ns.PriceText(price), ns.PriceText(old))
                    -- a slot's pieces change together: one line for them
                    if not told[text] then
                        told[text] = true
                        ns.Print(L.PRICE_CHANGED, text)
                    end
                end
            else
                unread = unread + 1
            end
        elseif char and ns.PICKS[id] and ns.PICKS[id].source == "reputation" and not ReadPick(index, id, char) then
            unread = unread + 1
        end
    end
    return read, unread
end

--------------------------------------------------------------------------------
-- The aim's offers in the merchant window (FRV-682)
--------------------------------------------------------------------------------

-- [offer's frame] = our own frame over it, made when one is needed: nothing is written on Blizzard's. It is the offer
-- frame's child, so it goes when that one is hidden
local highlights = {}
-- [offer's frame] = the offer's index, of an AddOn that lays out the vendor's offers itself
local otherSlots = {}

local function Highlight(slot)
    if not highlights[slot] then
        local frame = CreateFrame("Frame", nil, slot)
        frame:SetPoint("TOPLEFT", slot, "TOPLEFT", -3, 3)
        frame:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", 3, -3)
        frame:SetFrameLevel(slot:GetFrameLevel() + 10)
        frame:EnableMouse(false)
        local glow = frame:CreateTexture(nil, "BACKGROUND")
        glow:SetAllPoints()
        glow:SetColorTexture(1, 0.5, 0, 0.18)
        for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" },
            { "TOPRIGHT", "BOTTOMRIGHT" } }) do
            local line = frame:CreateTexture(nil, "OVERLAY")
            line:SetColorTexture(1, 0.5, 0, 0.9)
            line:SetPoint(side[1])
            line:SetPoint(side[2])
            line:SetSize(2, 2)
        end
        highlights[slot] = frame
    end
    return highlights[slot]
end

-- [item] = true: what the vendor sells for the aim, empty without one or with the highlight off
local function AimOffers()
    local offers, settings = {}, ns.GetDB()
    local char = settings.enabled and settings.highlightAim and ns.GetCharacter()
    local plan = char and ns.GetPlan()
    if plan and plan.aim then
        for _, id in ipairs(ns.OffersOf(ns.StepToDo(plan), ns.HeldItems(char, not settings.countBank))) do
            offers[id] = true
        end
    end
    return offers
end

-- Lay the highlight over the aim's offers on the page shown, as MerchantFrame_Update counts them
function ns.UpdateHighlights()
    if not (MerchantFrame and MerchantFrame:IsShown()) then
        return
    end
    local offers = MerchantFrame.selectedTab == 1 and AimOffers() or {}
    local page, size = ns.Number(MerchantFrame.page) or 1, ns.Number(MERCHANT_ITEMS_PER_PAGE) or 10
    local count = ns.Number(ns.Ask(GetMerchantNumItems)) or 0
    local function Mark(slot, index)
        local shown = index ~= nil and index <= count and offers[OfferItem(index) or 0] == true
        local frame = shown and Highlight(slot) or highlights[slot]
        if frame then
            frame:SetShown(shown)
        end
    end
    for i = 1, size do
        local slot = _G["MerchantItem" .. i]
        if slot then
            Mark(slot, (page - 1) * size + i)
        end
    end
    for slot, index in pairs(otherSlots) do
        Mark(slot, index or nil)
    end
end

-- The merchant window calls this function at every page and every change of its list
if hooksecurefunc and type(MerchantFrame_Update) == "function" then
    hooksecurefunc("MerchantFrame_Update", function()
        ns.UpdateHighlights()
    end)
end

-- Extended Vendor UI (Krowi) hides Blizzard's offers and draws its own, with its own pages and filters: its plugin calls
-- (Api/PluginsApi.lua there) say which offer each of its slots shows (nil: an empty one)
local krowi = type(KrowiEVU) == "table" and KrowiEVU.PluginsApi
if type(krowi) == "table" and type(krowi.RegisterPlugin) == "function" then
    krowi:RegisterPlugin("ForeverPvPGearing", {
        OnItemSlotUpdated = function(_, slot, index)
            otherSlots[slot] = index or false
        end,
        OnItemSlotsUpdated = function()
            ns.UpdateHighlights()
        end
    })
end

--------------------------------------------------------------------------------
-- The way to a vendor (FRV-682)
--------------------------------------------------------------------------------

-- The TomTom waypoint and the map pin this AddOn has set: { npc, uid } and { npc, map, x, y }
local waypoint, pin

-- Take back the waypoint or pin this AddOn has set (with npc: only the one to that vendor), never one of the player's
local function ClearWay(npc)
    if waypoint and (not npc or waypoint.npc == npc) then
        local old = waypoint.uid
        waypoint = nil
        if TomTom and ns.Ask(TomTom.IsValidWaypoint, TomTom, old) then
            pcall(TomTom.RemoveWaypoint, TomTom, old)
        end
    end
    if pin and (not npc or pin.npc == npc) then
        local mine, point = pin, ns.Ask(C_Map.GetUserWaypoint)
        pin = nil
        if type(point) == "table" and point.uiMapID == mine.map and point.position
            and math.abs(point.position.x - mine.x) < 0.0005 and math.abs(point.position.y - mine.y) < 0.0005 then
            pcall(C_Map.ClearUserWaypoint)
        end
    end
end

-- Whether TomTom has taken a waypoint to the vendor
local function SetTomTom(npc, vendor, x, y)
    if not (TomTom and TomTom.AddWaypoint) then
        return false
    elseif ns.Ask(TomTom.WaypointExists, TomTom, vendor.map, x, y, vendor.name) then
        -- the player has set the same one: it stays theirs
        return true
    end
    local uid = ns.Ask(TomTom.AddWaypoint, TomTom, vendor.map, x, y, { title = vendor.name, persistent = false,
        minimap = true, world = true, crazy = true, from = "Forever PvP Gearing" })
    waypoint = type(uid) == "table" and { npc = npc, uid = uid } or nil
    return waypoint ~= nil
end

-- Whether the game's map has taken a pin at the vendor, which the game then points to
local function SetPin(npc, vendor, x, y)
    if not (C_Map and UiMapPoint and ns.Ask(C_Map.CanSetUserWaypointOnMap, vendor.map)) then
        return false
    end
    local point = ns.Ask(UiMapPoint.CreateFromCoordinates, vendor.map, x, y)
    if not point or ns.Ask(C_Map.SetUserWaypoint, point) ~= true then
        return false
    end
    pin = { npc = npc, map = vendor.map, x = x, y = y }
    pcall(C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    return true
end

-- The player talks to someone: the way to them is done (TurnIns.lua; a merchant's ends below)
function ns.EndWayHere()
    local npc = OpenNPC()
    if npc then
        ClearWay(npc)
    end
end

-- Show the way to a vendor or quest giver: TomTom, else the map's pin, else the place in the chat. A pin of the player's
-- own stays
function ns.ShowWay(npc)
    local vendor = ns.VENDORS[npc] or ns.QUEST_GIVERS[npc]
    local who = ns.VENDORS[npc] and L.WAY_VENDOR or L.WAY_GIVER
    local x, y, text = vendor.x / 100, vendor.y / 100, ns.VendorPlace(vendor)
    ClearWay()
    if SetTomTom(npc, vendor, x, y) then
        ns.Print(L.WAY_TOMTOM, text)
    elseif C_Map and ns.Ask(C_Map.HasUserWaypoint) then
        ns.Print(L.WAY_OWN_PIN .. " " .. who, text)
    elseif SetPin(npc, vendor, x, y) then
        ns.Print(L.WAY_PIN, text)
    else
        ns.Print(who, text)
    end
end

-- /fpg way: to the vendor of the aim
function ns.ShowAimWay()
    local plan, info = ns.GetPlan()
    local npc
    if plan and plan.aim then
        npc = select(2, ns.StepVendor(ns.StepToDo(plan), info.state.faction))
    end
    if npc then
        ns.ShowWay(npc)
    else
        ns.Print(L.WAY_NONE)
    end
end

--------------------------------------------------------------------------------
-- When it reads
--------------------------------------------------------------------------------

local open = false
local pending = false
local visit = 0

local function Scan(again)
    if not (open and ns.GetDB().enabled) then
        return
    end
    local _, unread = ns.ReadMerchant()
    if unread > 0 and again > 0 then
        local thisVisit = visit
        C_Timer.After(READ_AGAIN_AFTER, function()
            if visit == thisVisit then
                Scan(again - 1)
            end
        end)
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_UPDATE")
events:RegisterEvent("MERCHANT_CLOSED")
events:SetScript("OnEvent", function(_, event)
    if event == "MERCHANT_SHOW" then
        open, visit = true, visit + 1
        -- arrived: the way there is done
        ns.EndWayHere()
        Scan(READ_AGAIN)
    elseif event == "MERCHANT_CLOSED" then
        open = false
    elseif open and not pending then
        -- a burst of updates is one reading
        pending = true
        C_Timer.After(0.3, function()
            pending = false
            Scan(0)
        end)
    end
end)

--------------------------------------------------------------------------------
-- /fpg prices
--------------------------------------------------------------------------------

-- "Captain Dirgehammer, Stormwind City 75.9, 66.9"
local function VendorText(vendor)
    local info = ns.Ask(C_Map and C_Map.GetMapInfo, vendor.map)
    local map = type(info) == "table" and not IsSecret(info.name) and info.name or "?"
    return string_format(vendor.unverified and L.VENDOR_UNVERIFIED or L.VENDOR, vendor.name, map, vendor.x, vendor.y)
end

-- Print what every reward of the player's class costs, by kind and slot, and who sells it
function ns.PrintPrices()
    local store = ns.GetStore()
    local class, faction = ns.ClassAndFaction()
    if not (store and class and faction) then
        ns.PrintError(L.ERROR_PRICES)
        return
    end
    ns.Print(L.PRICES_HEADER)
    local kind
    for _, line in ipairs(ns.PriceList(store.prices, class, faction)) do
        if line.kind ~= kind then
            kind = line.kind
            local vendor = ns.VendorOf(kind, faction)
            print(string_format("  %s%s%s%s|r", COLOR.YELLOW, L.KINDS[kind], COLOR.WHITE,
                vendor and " - " .. VendorText(vendor) or ""))
        end
        ns.PrintLine(L.SLOTS[line.slot] .. ": " .. ns.PriceText(line.price), "    ")
    end
end

-- What the vendors have shown so far, for /fpg debug: it tells how an offer above the rank looks to an AddOn
function ns.PricesDebugText()
    local all, withLine, withLineNo, without, withoutNo = 0, 0, 0, 0, 0
    for _, price in pairs(ns.GetStore().prices) do
        if type(price) == "table" then
            all = all + 1
            local no = price.purchasable == false and 1 or 0
            if price.rankLine and price.rankLine > 0 then
                withLine, withLineNo = withLine + 1, withLineNo + no
            elseif price.rankLine then
                without, withoutNo = without + 1, withoutNo + no
            end
        end
    end
    return string_format("prices read at vendors: %d; with a rank line %d (%d of them not purchasable), without %d "
        .. "(%d not purchasable)", all, withLine, withLineNo, without, withoutNo)
end
