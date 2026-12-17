local _, FM = ...

-- Small buttons on the Auction House title bar, right to left: "FM: snipe" opens the snipe window (sniping runs
-- while it is open), "FM: scan" starts a deep scan (FRV-84; disabled while one runs or the server's 15 minutes are
-- not over, the tooltip says why), "FM: table" opens the market table. A part that is off has no button, and
-- "Show the FM: buttons on the Auction House window" off hides all three (FRV-596, FM.AHButtonShown).
-- The marketplace's search in Blizzard's own Auction House window (FM.SearchAtAH), where a click on a row goes while the
-- Buy tab is hidden (FRV-738; the search of every click until FRV-503).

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
    local ok, err
    if name and api and api.SendBrowseQuery then
        ok, err = pcall(api.SendBrowseQuery, { searchString = name, sorts = BrowseSorts() })
    elseif api and api.SearchForItemKeys and api.MakeItemKey then
        local itemKeys = {}
        for _, id in ipairs(ids) do
            local made, itemKey = pcall(api.MakeItemKey, id)
            if made and type(itemKey) == "table" then itemKeys[#itemKeys + 1] = itemKey end
        end
        if not itemKeys[1] then return 0 end
        ok, err = pcall(api.SearchForItemKeys, itemKeys, BrowseSorts())
        name = nil
    else
        return nil, "this client has no such search"
    end
    if not ok then return nil, tostring(err) end
    ShowBrowse(name or "")
    return #ids
end

-- What the clicks and buttons that lead to the Buy tab do while it is hidden (FRV-738): the entries searched in Blizzard's
-- Auction House window, the chat saying why when that cannot be. Returns how many items it searched, nil for none
function FM.SearchAtAH(entries)
    if not FM.ahOpen then
        FM.Print("Open the Auction House to search it.")
        return nil
    end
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

-- "FM: scan" is enabled only when a click would start a deep scan
local function UpdateScanButton()
    if not scanButton then return end
    scanButton:SetEnabled(FM.DeepScanRefusal() == nil)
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
end

function FM.UpdateAHButton()
    UpdateScanButton()
    LayoutButtons()
    if not button then return end
    button:SetText(FM.SnipeIsActive and FM.SnipeIsActive() and "FM: sniping" or "FM: snipe")
end

local function ShowTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine(FM.COLOR.ORANGE .. "Forever|r Marketplace Sniper")
    local key = GetBindingKey("FOREVERMARKET_SNIPE")
    GameTooltip:AddLine("Opens the snipe window. While it is open here, your sniped items are searched and every mouse wheel step anywhere on screen buys the newest offer at or under their price; hold Shift to scroll a window instead (Shift + wheel never buys). Also /fm snipe"
        .. (key and (" or the key " .. GetBindingText(key)) or "") .. ".", 1, 1, 1, true)
    GameTooltip:Show()
end

-- Where the latest snapshot (r.last) came from: a feed import writes it too, so it is not always a deep scan
local SNAPSHOT_SOURCE = { fm = "deep scan", aucr = "Auctionator's full scan", api = "Battle.net feed",
    rep = "another AddOn's full scan" }

-- What a deep scan is, how old the latest snapshot is and what made it, and why the button is disabled now
local function ShowScanTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine(FM.COLOR.ORANGE .. "Forever|r Marketplace deep scan")
    GameTooltip:AddLine(FM.GuideWord("deepScan").text, 1, 1, 1, true) -- the word of the help page (core/Guide.lua, FRV-449)
    local r = FM.R()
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
    button:SetSize(86, 20)
    local anchor = frame.CloseButton -- (the buttons' places: LayoutButtons)
    button:SetFrameLevel((anchor and anchor:GetFrameLevel() or frame:GetFrameLevel()) + 2)
    button:SetScript("OnClick", function() FM.ToggleSnipe() end) -- guide: ah.buttons
    button:SetScript("OnEnter", ShowTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- deep scan, left of the snipe button: the same deep scan as the automatic one (FM.StartDeepScan)
    scanButton = CreateFrame("Button", "ForeverMarketAHScanButton", frame, "UIPanelButtonTemplate")
    scanButton:SetSize(76, 20)
    scanButton:SetFrameLevel(button:GetFrameLevel())
    scanButton:SetText("FM: scan")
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
    tableButton:SetSize(76, 20)
    tableButton:SetFrameLevel(button:GetFrameLevel())
    tableButton:SetText("FM: table")
    tableButton:SetScript("OnClick", function() FM.ToggleTable() end) -- guide: ah.buttons
    tableButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:AddLine(FM.COLOR.ORANGE .. "Forever|r Marketplace")
        local key = GetBindingKey("FOREVERMARKET_TABLE")
        -- its tabs as they are since 1.88 (FRV-427: Materials, Favorites and Vendor are no tabs any more)
        GameTooltip:AddLine("The plan, crafts and flips; what to sell and your auctions; recipes to learn, mobs to farm and gear upgrades; your profit and every item's prices. Also /fm"
            .. (key and (" or the key " .. GetBindingText(key)) or "") .. ".", 1, 1, 1, true)
        GameTooltip:AddLine(FM.BuyTabOn() and "Click a row (AH open): what it buys at the AH opens on the Buy tab, with live prices and a Buy button."
            or "Click a row (AH open): what it buys is searched here, in the Auction House's own window.", 0.6, 0.8, 1, true)
        GameTooltip:AddLine((FM.GuideKeys("row.snipe") and (FM.GuideKeys("row.snipe") .. " a row: snipe") or "Snipe") .. " what it buys at the AH at the table's prices (a pick: what is still to buy of every AH purchase of its plan). Its right-click menu: Snipe materials... (how many items, what is still missing) or, on Picks, Add plan to sniper.", 0.6, 0.8, 1, true)
        GameTooltip:Show()
    end)
    tableButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- the guided tour's Auction House steps (core/Tour.lua, FRV-162, FRV-167) point at the three buttons and keep their
    -- bubbles beside the AH window: the tour only reads its rectangle, it writes nothing onto Blizzard's frame
    FM.TourAnchor("ah.table", tableButton)
    FM.TourAnchor("ah.scan", scanButton)
    FM.TourAnchor("ah.snipe", button)
    FM.TourAnchor("ah.window", frame)
    FM.UpdateAHButton()
end

FM.On("AUCTION_HOUSE_SHOW", function()
    CreateButton()
    FM.UpdateAHButton()
end)
