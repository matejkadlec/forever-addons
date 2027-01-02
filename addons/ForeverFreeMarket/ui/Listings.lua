local _, FM = ...

-- The listings panel of the Buy and the Sell tab (FRV-734; until 1.192 the Buy tab's own, FRV-97, FRV-730): the selected
-- row's icon and name with Refresh, a line that says where its listings are from, and the listings, cheapest first, whose
-- lines react to a click or tell in their tooltip why they do not. What a line is and what its click does is each tab's
-- (ui/buy/Bar.lua: FM.BuyListingLines; ui/buy/Frames.lua: FM.BuyLineClick; ui/sell/Clicks.lua: FM.SellLineClick). Loaded before both.

local type = type
local ipairs = ipairs
local pcall = pcall
local tostring = tostring

local GREY = "|cFF9D9D9D"
local BLUE = "|cFF66CCFF"
local ORANGE = "|cFFFF9933"
local LINE_H = 18 -- a listing line

local function Money(copper)
    return FM.FormatMoney(copper)
end

local function Count(n)
    return FM.FormatCount(n)
end

local function Text(parent, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- What the last click on an auction did (line.tried, FM.AuctionTried; FRV-1034), before its name
local LOADING = GREY .. "loading|r " -- its link has no name yet: which "of the ..." it is is not known (FM.ListingLoads)
local TRIED = { noanswer = GREY .. "no answer|r ", gone = GREY .. "not found|r ", refused = GREY .. "refused|r ", again = ORANGE .. "failed|r " }

-- A line's frame, made once (the frames of a list are used again for other lines)
local function MakeLine(frame, spec)
    frame.tint = frame:CreateTexture(nil, "BACKGROUND")
    frame.tint:SetAllPoints()
    frame.cells = {}
    for i, x in ipairs(spec.cols) do
        local fs = Text(frame)
        fs:SetPoint("LEFT", frame, "LEFT", x, 0)
        frame.cells[i] = fs
    end
    -- lit under the pointer: a click does something
    frame.hover = frame:CreateTexture(nil, "HIGHLIGHT")
    frame.hover:SetAllPoints()
    frame.hover:SetColorTexture(1, 1, 1, 0.12)
    FM.TableTip(frame, function(self)
        local l = self.line
        if not l then return end
        -- the auction's own item, else the one whose listings these are (none for the line of other variants); what a click
        -- does only with Shift, as on a row of the list (FRV-938)
        local item = type(l.link) == "string" and l.link or l.state ~= "others" and spec.Item() or nil
        FM.AHItemTooltip(self, item, function(above)
            local text = spec.Tip(l, above and not FM.TableTipWanted("shift"))
            if text then GameTooltip:AddLine(text, 0.4, 0.75, 1, true) end
            FM.AddCutText(GameTooltip, unpack(self.cells))
        end)
    end, "both")
    if spec.rightClick then frame:RegisterForClicks("LeftButtonUp", "RightButtonUp") end -- guide: buy.unselect, buy.unselectAll
    frame:SetScript("OnClick", function(self, button) -- guide: buy.auction, buy.level, sell.listing
        if FM.RecordLine then FM.RecordLine(self.line, button) end
        spec.Click(self.line, button)
    end)
end

-- An auction's line has columns of its own where the tab gives them (spec.itemCols, with the bid; FRV-735)
local function Columns(spec, item)
    return item and spec.itemCols or spec.cols
end

-- An auction's name where it does not fit its column (FRV-806): what tells it from the others, its "of the ...", in its own
-- colors; the whole name is in its tooltip
local function ShortName(text)
    return (text:gsub("%[.* (of .-)%]", "[%1]"))
end

-- One line (FM.BuyListingLines) in its frame. line.next: the auction the next click buys; line.mark: units of it are
-- bought; line.best: your cheapest
local function FillLine(frame, line, spec)
    if not frame.cells then MakeLine(frame, spec) end
    local item = type(line.link) == "string" or line.bidOnly == true
    local cells, cols = frame.cells, Columns(spec, item)
    frame.line = line
    if frame.cols ~= cols then
        frame.cols = cols
        for i, cell in ipairs(cells) do cell:SetPoint("LEFT", frame, "LEFT", cols[i], 0) end
        -- each up to the next column, the last one to the line's end (FRV-793)
        for i = 2, #cells do
            local room = (cols[i + 1] or spec.lineW) - cols[i] - 4
            cells[i]:SetWidth(room)
        end
    end
    local state = line.state
    frame.tint:SetShown(line.mark ~= nil or line.next == true or line.best == true)
    if line.best then
        frame.tint:SetColorTexture(0.4, 0.8, 1, 0.22)
    else
        frame.tint:SetColorTexture(0.2, 0.9, 0.4, line.next and 0.32 or 0.14)
    end
    frame.hover:SetShown(spec.takes[state] == true)
    frame:SetAlpha((line.pale or state == "unsure" or state == "old") and 0.5 or 1)
    cells[1]:SetWidth(state == "others" and spec.othersW or cols[2] - cols[1] - 6)
    local before = state == "own" and (BLUE .. "yours|r ") or line.myBid and (BLUE .. "your bid|r ") or TRIED[line.tried]
        or line.loading and LOADING or ""
    local texts = {}
    if state == "others" then
        texts[1] = GREY .. "+ " .. Count(line.n) .. (line.n == 1 and " auction" or " auctions") .. " of other variants|r"
    elseif item then
        -- an item's auction: its name with "of the ...", its next bid, its buyout, its time left
        local left = line.left
        texts[1] = before .. (FM.LinkNameless(line.link) and line.name or line.link or line.name) .. (line.qty > 1 and (GREY .. " x" .. Count(line.qty) .. "|r") or "")
        if spec.itemCols then texts[2] = line.minBid and Money(line.minBid) or (GREY .. "-|r") end
        texts[#texts + 1] = line.unit and Money(line.unit) or (GREY .. "-|r")
        texts[#texts + 1] = GREY .. (type(left) == "number" and left > 0 and FM.FormatAge(left) or "-") .. "|r"
    else
        local counted = state ~= "own" and line.qty > 0
        texts[1] = before .. Money(line.unit)
        texts[2] = line.qty > 0 and ("x" .. Count(line.qty)) or ""
        texts[3] = counted and (GREY .. Count(line.sum) .. "|r") or ""
        texts[4] = counted and (GREY .. Money(line.cost) .. "|r") or ""
    end
    FM.FitText(cells[1], texts[1], nil, item and state ~= "others" and ShortName(texts[1]) or nil)
    for i = 2, #cells do cells[i]:SetText(texts[i] or "") end
end

-- The panel in the table window's frame f. geo: x, top, bottom, w in it. spec: cols = the lines' and headings' x; othersW =
-- the width of the line of other variants; itemCols = those of an auction's line, whose second column is its bid (nil: cols,
-- no bid column); takes = { [line.state] = true } of the lines whose click does something;
-- Click(line, button), Tip(line, short) = what a click does and what the line is, short: only the latter; Item() = the item whose listings show, as FM.AHItemTooltip takes it; rightClick = a right-click does something too; Refresh() its button's click, refreshTip the button's tooltip; foot = the height left under the
-- list for panel.foot, a text of the tab
function FM.ListingsPanel(f, geo, spec)
    local panel = CreateFrame("Frame", nil, f)
    panel.spec = spec
    spec.lineW = geo.w - 12 -- the scroll bar right of the lines
    panel:SetPoint("TOPLEFT", f, "TOPLEFT", geo.x, geo.top)
    panel:SetPoint("BOTTOMRIGHT", f, "TOPLEFT", geo.x + geo.w, geo.bottom)
    local edge = panel:CreateTexture(nil, "ARTWORK")
    edge:SetColorTexture(1, 1, 1, 0.15)
    edge:SetPoint("TOPLEFT", panel, "TOPLEFT", -8, 0)
    edge:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", -8, 0)
    edge:SetWidth(1)

    panel.icon = panel:CreateTexture(nil, "ARTWORK")
    panel.icon:SetSize(18, 18)
    panel.icon:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -2)
    panel.title = Text(panel, "GameFontHighlight")
    panel.title:SetPoint("LEFT", panel.icon, "RIGHT", 6, 0)
    panel.title:SetPoint("RIGHT", panel, "TOPRIGHT", -84, -11)

    local refresh = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    refresh:SetSize(76, 20)
    refresh:SetText("Refresh")
    refresh:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, -1)
    refresh:SetScript("OnClick", function() spec.Refresh() end) -- guide: buy.refresh, sell.refresh
    refresh:SetMotionScriptsWhileDisabled(true)
    FM.TableTipHook(refresh, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Refresh")
        GameTooltip:AddLine(spec.refreshTip, 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift")
    panel.refresh = refresh

    panel.info = Text(panel)
    panel.info:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -28)
    panel.info:SetPoint("RIGHT", panel, "TOPRIGHT", -2, -34)
    FM.FitTip(panel.title)
    FM.FitTip(panel.info)

    panel.heads = {}
    for i, x in ipairs(spec.cols) do
        local fs = Text(panel, "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", panel, "TOPLEFT", x, -48)
        FM.FitText(fs, "", 1)
        panel.heads[i] = fs
    end
    local line = panel:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.15)
    line:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -62)
    line:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, -62)
    line:SetHeight(1)

    local foot = spec.foot or 0
    if foot > 0 then
        panel.foot = Text(panel)
        panel.foot:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 4, 4)
        panel.foot:SetPoint("RIGHT", panel, "RIGHT", -4, 0)
        FM.FitTip(panel.foot)
    end

    local box = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -64)
    box:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -12, 2 + foot)
    local bar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 4, 0)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 4, 0)
    bar:SetHideIfUnscrollable(true)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(LINE_H)
    view:SetElementInitializer("Button", function(frame, l) FillLine(frame, l, spec) end)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    panel.box = box

    panel.empty = Text(panel)
    panel.empty:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -72)
    panel.empty:SetPoint("RIGHT", panel, "RIGHT", -4, 0)
    panel.empty:SetWordWrap(true)
    panel:Hide()
    return panel
end

-- When a list was asked for, on the line under the item's name; old: what you did to the item since (FM.ListingsOld)
function FM.CheckedText(at, old)
    if old then return "Listings " .. FM.OLD_LIST_TEXT[old] end
    return "Checked " .. FM.FormatAge(FM.Now() - at) .. " ago"
end

-- What the panel shows. d: key and name (colored) of the row, nil without one; info = the line under the name; heads = the
-- headings, item = they are an auction's; lines; sig = what the lines were made of (the list is filled again when it changes,
-- at the place it was scrolled to); old = the lines are from before what you did to the item, all drawn pale; empty = the text in place of the lines
function FM.ListingsShow(panel, d)
    panel.icon:SetShown(d.key ~= nil)
    if d.key then
        panel.icon:SetTexture(FM.TableItemIcon and FM.TableItemIcon(d.key) or "Interface\\Icons\\INV_Misc_QuestionMark")
    end
    panel.title:SetText(d.name or (GREY .. "Listings|r"))
    panel.refresh:SetEnabled(d.key ~= nil and FM.ahOpen == true) -- also while a check waits (FRV-728)
    local cols = Columns(panel.spec, d.item)
    for i, fs in ipairs(panel.heads) do
        fs:SetPoint("TOPLEFT", panel, "TOPLEFT", cols[i], -48)
        FM.FitText(fs, d.heads[i] or "", (cols[i + 1] or panel.spec.lineW + 12) - cols[i] - 4)
    end
    panel.info:SetText(GREY .. tostring(d.info or "") .. "|r")
    local sig = d.old and tostring(d.sig) .. ":" .. d.old or d.sig
    if panel.sig ~= sig then
        panel.sig = sig
        for _, line in ipairs(d.lines) do line.pale = d.old ~= nil or nil end
        if CreateDataProvider then
            panel.box:SetDataProvider(CreateDataProvider(d.lines), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
        end
    end
    panel.empty:SetText(d.empty and (GREY .. d.empty .. "|r") or "")
    panel.empty:SetShown(d.empty ~= nil)
end
