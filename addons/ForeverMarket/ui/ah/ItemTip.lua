local _, FM = ...

-- The item tooltips of the three pages in the Auction House window, of a row of the list and of a listing (FRV-938): the item's
-- own tooltip at the window's right edge, where Blizzard's rows show theirs, with our lines under it; the worn item right of it
-- when the client compares (Shift held, or its option "always").
--   * The tooltip belongs to a frame of ours on that edge at the row's height, not to the row: where the worn item has no room
--     the client moves a tooltip along from its owner (Blizzard_SharedXMLGame, TooltipComparisonManager), which would bring it
--     back over the list
--   * The client redraws an item's tooltip once more when the item's data arrives, with its own lines alone: ours come again after
--     it (GameTooltip:RefreshData, hooked)
--   * "Equipped With": with a two-hander worn the client pairs a one-hander with one from your bags and shows that one too, so
--     an item you hold stood there twice. It is hidden for every tooltip of this window, Blizzard's pages included, and the
--     worn item takes its place; elsewhere in the game nothing changes. Only frames are moved and hidden, after Blizzard's own
--     code ran (hooksecurefunc); nothing is written onto them

local type = type
local pcall = pcall
local ipairs = ipairs

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v)
end

---------------------------------------------------------------- where it stands

local edge -- the frame the tooltips belong to

local function OwnAtEdge(row)
    local window = _G.AuctionHouseFrame
    local top, windowTop = row:GetTop(), window and window:GetTop()
    if not (IsNumber(top) and IsNumber(windowTop)) then return GameTooltip:SetOwner(row, "ANCHOR_RIGHT") end
    if not edge then
        edge = CreateFrame("Frame", nil, window)
        edge:SetSize(1, 1)
    end
    local scale = row:GetEffectiveScale() / window:GetEffectiveScale()
    edge:ClearAllPoints()
    edge:SetPoint("TOPRIGHT", window, "TOPRIGHT", 0, top * scale - windowTop)
    GameTooltip:SetOwner(edge, "ANCHOR_RIGHT")
end

---------------------------------------------------------------- what it shows

-- The item of a row of these pages as FM.AHItemTooltip takes it: its link, for a variant an item string of it or the AH's key
-- of it, else the item's ID as an item string; nil for none
function FM.AHRowItem(row)
    if type(row) ~= "table" then return nil end
    if type(row.link) == "string" then return row.link end
    local id = FM.ItemIDFromKey(row.key)
    if not id or id < 1 then return nil end
    if type(row.bonus) == "string" and row.bonus ~= "" then
        local item, entry = FM.VariantLink(row.key, row.bonus), FM.VariantKeyOf(id, row.bonus)
        if item then return item end
        if entry then return entry.itemKey end
    end
    return "item:" .. id
end

local OurLines -- adds our lines under the item the tooltip shows now; nil without an item over them

-- Our lines under the item's own, and the worn item beside it
local function Finish(Lines, above)
    Lines(above)
    GameTooltip:Show()
    -- once more now that it has its width: the client chose the worn item's side before our lines came
    if above and FM.TipCompares() and GameTooltip_ShowCompareItem then pcall(GameTooltip_ShowCompareItem, GameTooltip) end
end

-- A row's or a listing's tooltip. item: a link, an item string, an item key of the AH or nil; Lines(above) adds our lines,
-- above: the item's own tooltip stands over them
function FM.AHItemTooltip(row, item, Lines)
    OurLines = nil
    OwnAtEdge(row)
    local ok, shown = false, nil
    if type(item) == "string" then
        ok, shown = pcall(GameTooltip.SetHyperlink, GameTooltip, item)
    elseif type(item) == "table" then
        ok, shown = pcall(function()
            return GameTooltip:SetItemKey(item.itemID, item.itemLevel, item.itemSuffix, C_AuctionHouse.GetItemKeyRequiredLevel(item))
        end)
    end
    if ok and shown == false then -- the client knows nothing of the item and hid the tooltip
        ok = false
        OwnAtEdge(row)
    end
    if ok then OurLines = Lines end
    Finish(Lines, ok)
end

-- After the client redrew a tooltip whose item's data arrived (GameTooltip:RefreshData): ours has lost our lines
local function AfterRefresh(tooltip)
    if not (OurLines and edge) then return end
    local owned, shown = tooltip:IsOwned(edge), tooltip:IsShown()
    if FM.IsSecret(owned) or FM.IsSecret(shown) or not (owned and shown) then return end
    Finish(OurLines, true)
end

---------------------------------------------------------------- the paired item

-- Whether a frame is Blizzard's Auction House window or in it
local function InWindow(frame)
    local window = _G.AuctionHouseFrame
    if type(window) ~= "table" then return false end
    for _ = 1, 20 do
        if FM.IsSecret(frame) or type(frame) ~= "table" then return false end
        if frame == window then return true end
        local forbidden = frame.IsForbidden and frame:IsForbidden()
        if FM.IsSecret(forbidden) or forbidden then return false end
        frame = frame.GetParent and frame:GetParent()
    end
    return false
end

-- After TooltipComparisonManager placed the compared items: the worn one alone, on the side Blizzard's rule gives it then
local function HidePaired(manager, _, pairedShown)
    if FM.IsSecret(pairedShown) or not pairedShown or not FM.ahOpen then return end
    local tooltip, info = manager.tooltip, manager.compareInfo
    local methods = Enum and Enum.TooltipComparisonMethod
    local method = type(info) == "table" and info.method
    if not methods or FM.IsSecret(method)
        or method ~= methods.WithBagMainHandItem and method ~= methods.WithBagOffHandItem then
        return
    end
    if not InWindow(tooltip:GetOwner()) then return end
    local worn, paired = tooltip.shoppingTooltips[1], tooltip.shoppingTooltips[2]
    paired:Hide()
    if manager.anchorFrame ~= nil and manager.anchorFrame ~= tooltip then return end
    -- (it may have been moved left to make room for two: the rows of this window have no offset of their own)
    local anchor = tooltip:GetAnchorType()
    if FM.IsSecret(anchor) then return end
    local slides = anchor == "ANCHOR_RIGHT"
    if slides then tooltip:SetAnchorType(anchor, 0, 0) end
    local left, right, width, screen = tooltip:GetLeft(), tooltip:GetRight(), worn:GetWidth(), GetScreenWidth()
    for _, v in ipairs({ left or false, right or false, width or false, screen or false }) do
        if not IsNumber(v) then return end
    end
    local free = screen - right
    worn:ClearAllPoints()
    if width >= free and free < left then
        worn:SetPoint("TOPRIGHT", tooltip, "TOPLEFT", 0, 0)
        return
    end
    worn:SetPoint("TOPLEFT", tooltip, "TOPRIGHT", 0, 0)
    if slides and width > free then tooltip:SetAnchorType(anchor, free - width, 0) end
end
FM.AHHidePaired = HidePaired -- for the tests

FM.On("PLAYER_LOGIN", function()
    if hooksecurefunc and type(TooltipComparisonManager) == "table" and TooltipComparisonManager.AnchorShoppingTooltips then
        hooksecurefunc(TooltipComparisonManager, "AnchorShoppingTooltips", HidePaired)
    end
    if hooksecurefunc and GameTooltip and GameTooltip.RefreshData then hooksecurefunc(GameTooltip, "RefreshData", AfterRefresh) end
end)
