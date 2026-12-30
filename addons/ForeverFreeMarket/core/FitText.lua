local _, FM = ...

-- Texts that stay inside their window (FRV-793). A font string without a width is as wide as its text, so a long one runs
-- past its window and over the screen. Every one-line text of the marketplace and the sniper whose words change is filled
-- by FM.FitText: never wider than the room it has, cut by the client with "..." when it is longer, and its whole text
-- wrapped in a tooltip (FM.FitTip, FM.AddCutText). FM.LayoutCheck finds the texts past a window's edge: in the tests
-- (tests/foreverfreemarket/textfit_test.lua) and in the game by /ffm debug layout.

local type = type
local ipairs = ipairs
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format

local EDGE = 4 -- px of a window's border: a text ends before it
local LARGER = 1 -- points FM.LargerText adds to a line's font

local whole = setmetatable({}, { __mode = "k" }) -- what each font string was given: { its whole text, what it shows }

local function Number(value)
    if FM.IsSecret(value) or type(value) ~= "number" then return nil end
    return value
end

-- How wide a font string's text is without any limit; nil where the client cannot tell
local function TextWidth(fs)
    local width = fs.GetUnboundedStringWidth and Number(fs:GetUnboundedStringWidth())
    return width and width > 0 and width or nil
end

-- Fills a font string with one line that ends inside maxWidth: as wide as the text, at most maxWidth. Without maxWidth the
-- string has its own width or an anchor on both sides. short (a text or a function): shown when the whole text does not
-- fit. Returns the width it gave the string (nil without maxWidth)
function FM.FitText(fs, text, maxWidth, short)
    text = text or ""
    fs:SetWordWrap(false)
    fs:SetText(text)
    local width = TextWidth(fs)
    local shown = text
    if short and width and width > (maxWidth or Number(fs:GetWidth()) or width) then
        shown = type(short) == "function" and short() or short
        fs:SetText(shown)
        width = TextWidth(fs)
    end
    whole[fs] = { text, shown }
    if not maxWidth then return nil end
    local given = text == "" and 1 or width and math_min(math_ceil(width) + 2, maxWidth) or maxWidth
    fs:SetWidth(given)
    return given
end

-- A text in one color to its end: the colors inside it (a price's g, s and c) end it, so it starts again after each
function FM.InColor(color, text)
    return color .. text:gsub("|r", "|r" .. color) .. "|r"
end

local fonts = setmetatable({}, { __mode = "k" }) -- what FM.LargerText found on a font string: { file, size, flags, now }

-- Fills the one line under a page's list (Selling, Buying, Cancelling; FRV-1257): LARGER points above its own font, but in
-- its own size when only that shows the whole text in room px. A text too long for both is large, and cut
function FM.LargerText(fs, text, room)
    fs:SetText(text)
    local font = fonts[fs]
    if not font then
        local file, size, flags = fs:GetFont()
        font = { file = file, size = Number(size), flags = flags }
        fonts[fs] = font
    end
    if not (font.file and font.size) then return end
    local function Size(size)
        if font.now ~= size then fs:SetFont(font.file, size, font.flags) end
        font.now = size
    end
    Size(font.size + LARGER)
    if (TextWidth(fs) or 0) + 2 <= room then return end
    Size(font.size)
    if (TextWidth(fs) or 0) > room then Size(font.size + LARGER) end
end

-- The whole text of a font string that shows less of it (cut with "...", or its short form), nil when all of it is shown
function FM.CutText(fs)
    local text = fs:GetText()
    if FM.IsSecret(text) or type(text) ~= "string" or text == "" then return nil end
    local given = whole[fs]
    if given and given[2] == text and given[1] ~= text then return given[1] end
    local cut = fs.IsTruncated and fs:IsTruncated()
    if FM.IsSecret(cut) or not cut then return nil end
    return text
end

-- A tooltip gets the whole text of each of these font strings that is shown and cut, wrapped, under its own lines; returns
-- whether it got any
function FM.AddCutText(tooltip, ...)
    local added = false
    for _, fs in ipairs({ ... }) do
        local text = fs:IsShown() and FM.CutText(fs)
        if text then
            if not added and tooltip:NumLines() > 0 then tooltip:AddLine(" ") end
            tooltip:AddLine(text, 1, 1, 1, true)
            added = true
        end
    end
    return added
end

-- A frame without a tooltip of its own shows the whole text of its font string, wrapped, on hover while that is cut
function FM.CutTip(frame, fs)
    FM.TableTip(frame, function(self) -- guide: tip.cut
        local text = fs:IsVisible() and FM.CutText(fs)
        if not text then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end, "hover") -- (on hover also with the tooltips waiting for Shift, FRV-937: nothing else says that there is more)
end

-- The same for a text that lies on no frame of its own; clicks go through to what is under it. Returns its zone
function FM.FitTip(fs)
    local zone = CreateFrame("Frame", nil, fs:GetParent())
    zone:SetPoint("TOPLEFT", fs, "TOPLEFT", 0, 2)
    zone:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 0, -2)
    zone:EnableMouse(true)
    zone:SetMouseClickEnabled(false)
    FM.CutTip(zone, fs)
    return zone
end

---------------------------------------------------------------- the check

local windows = {} -- the AddOn's windows in the order they were made

-- A window whose texts the check looks at (ui/Layers.lua registers each one it layers)
function FM.LayoutWindow(window)
    windows[#windows + 1] = window
end

-- The windows made so far
function FM.LayoutWindows()
    return windows
end

-- The shown texts of a window that reach past its left or right edge: { { name, text, side, over, width }, ... }, over =
-- px past the edge
function FM.LayoutCheck(window)
    local out = {}
    local function Scale(region)
        return region.GetEffectiveScale and Number(region:GetEffectiveScale()) or 1
    end
    local left, right = Number(window:GetLeft()), Number(window:GetRight())
    if not (left and right) then return out end
    local own = Scale(window)
    left, right = left + EDGE, right - EDGE
    local function Look(fs, parent)
        local text = fs:GetText()
        if not fs:IsShown() or FM.IsSecret(text) or type(text) ~= "string" or text == "" then return end
        local from, to = Number(fs:GetLeft()), Number(fs:GetRight())
        if not (from and to) then return end
        local scale = Scale(parent) / own
        from, to = from * scale, to * scale
        local over = math_max(left - from, to - right)
        if over < 0.5 then return end
        out[#out + 1] = { name = fs.GetDebugName and fs:GetDebugName() or "?", text = text,
            side = to - right >= left - from and "right" or "left", over = over, width = to - from }
    end
    local function Walk(frame)
        for _, region in ipairs({ frame:GetRegions() }) do
            if not FM.IsSecret(region) and region:GetObjectType() == "FontString" then Look(region, frame) end
        end
        for _, child in ipairs({ frame:GetChildren() }) do
            if not FM.IsSecret(child) and child:IsShown() then Walk(child) end
        end
    end
    Walk(window)
    return out
end

-- /ffm debug layout: the texts past the edge of the windows that are open now, in the chat
function FM.PrintLayout()
    local open, found = 0, 0
    for _, window in ipairs(windows) do
        if window:IsShown() then
            open = open + 1
            for _, e in ipairs(FM.LayoutCheck(window)) do
                found = found + 1
                FM.Print(string_format("%s:", e.name), string_format("%d px past the %s edge, %d px wide: %s",
                    math_floor(e.over + 0.5), e.side, math_floor(e.width + 0.5), e.text))
            end
        end
    end
    if open == 0 then
        FM.Print("Layout check:", "no window is open. Open the Marketplace or the sniper first.")
    elseif found == 0 then
        FM.Print("Layout check:", string_format("no text past its window's edge (%d window%s open).", open, open == 1 and "" or "s"))
    end
end
