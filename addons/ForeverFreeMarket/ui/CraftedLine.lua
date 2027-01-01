local _, FM = ...

-- Who of your characters can craft or learn the item of an Upgrades row (FRV-1334; the Gear views' rows too): "Crafted ·
-- Elfiehu (+1) can craft it, Shapri can learn it", with Shift every name. Who and the words: trade/Crafters.lua.
-- Some crafted items have the client's own line "Crafted" under the name: the text goes on in it where it fits without making
-- the tooltip wider (that line cannot wrap). Else, and on an item without it, it is a line of our own, which wraps.

local type = type
local math_abs = math.abs
local math_max = math.max

local CRAFTED = "Crafted"
local DOT = " · "
local PADDING = 24 -- the tooltip's two borders around its text (10 px each), and a little room

-- The color of that line, the same in every language: the client's table ItemNameDescription, entry 14527 "Crafted", color
-- 8845040 = 0x86F6F0 (wago.tools, product wowf, 1.60.1)
local RED, GREEN, BLUE = 0x86 / 255, 0xF6 / 255, 0xF0 / 255

local function IsCraftedColor(color)
    if FM.IsSecret(color) or type(color) ~= "table" then return false end
    local r, g, b = color.r, color.g, color.b
    if FM.IsSecret(r) or FM.IsSecret(g) or FM.IsSecret(b) then return false end
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return false end
    return math_abs(r - RED) < 0.01 and math_abs(g - GREEN) < 0.01 and math_abs(b - BLUE) < 0.01
end

-- The font string of the client's "Crafted" line and its text: right under the name (and the quality's line of the color blind
-- mode), without a type of its own, in its color. nil without one
local function ClientLine(tip)
    local types = Enum and Enum.TooltipDataLineType
    local data = types and tip.GetPrimaryTooltipData and tip:GetPrimaryTooltipData()
    local lines = not FM.IsSecret(data) and type(data) == "table" and data.lines
    if FM.IsSecret(lines) or type(lines) ~= "table" then return nil end
    for i = 2, 3 do
        local line = lines[i]
        if FM.IsSecret(line) or type(line) ~= "table" or FM.IsSecret(line.type) then return nil end
        if line.type ~= types.ItemQuality then
            local text = line.leftText
            if line.type ~= types.None or FM.IsSecret(text) or type(text) ~= "string" or not IsCraftedColor(line.leftColor) then return nil end
            local name = tip.GetName and tip:GetName()
            local fontString = name and _G[name .. "TextLeft" .. i]
            local shown = fontString and fontString:GetText()
            -- another AddOn may have changed the lines
            if FM.IsSecret(shown) or shown ~= text then return nil end
            return fontString, text
        end
    end
    return nil
end

-- Writes the text behind the client's line; false when there is none or no room
local function IntoClientLine(tip, text)
    local fontString, crafted = ClientLine(tip)
    if not fontString then return false end
    local width = tip:GetWidth()
    if FM.IsSecret(width) or type(width) ~= "number" then return false end
    local whole = crafted .. DOT .. text
    local needs = FM.TipTextWidth(whole)
    -- (every row tooltip is at least FM.ROW_TIP_WIDTH wide: FM.RowTipWidth)
    if needs <= 0 or needs > math_max(width, FM.ROW_TIP_WIDTH) - PADDING then return false end
    fontString:SetText(whole)
    return true
end

-- The head of our part of an Upgrades row's tooltip: a blank line, then who can craft or learn the item, unless the client's
-- line says it. withTitle: the item's own tooltip does not stand above. A sticky window names everybody: no Shift there
function FM.UpgradeLinesHead(tip, row, withTitle)
    local hover = tip == GameTooltip
    local full = not hover or IsShiftKeyDown ~= nil and IsShiftKeyDown() and true or false -- guide: upgrade.compare
    local text = FM.WhoCrafts and FM.WhoCraftsText(FM.WhoCrafts(row.key), full)
    local written = text and hover and not withTitle and IntoClientLine(tip, text)
    tip:AddLine(" ")
    if text and not written then tip:AddLine(CRAFTED .. DOT .. text, 1, 1, 1, true) end
end
