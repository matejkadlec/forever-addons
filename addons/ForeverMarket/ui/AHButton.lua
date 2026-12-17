local _, FM = ...

-- Small buttons on the Auction House title bar, right to left: "FM: snipe" opens the snipe window (sniping runs
-- while it is open), "FM: scan" starts a deep scan (FRV-84; disabled while one runs or the server's 15 minutes are
-- not over, the tooltip says why), "FM: table" opens the market table. A part that is off has no button, and
-- "Show the FM: buttons on the Auction House window" off hides all three (FRV-596, FM.AHButtonShown).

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
        GameTooltip:AddLine("Click a row (AH open): what it buys at the AH opens on the Buy tab, with live prices and a Buy button.", 0.6, 0.8, 1, true)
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
