local _, ns = ...

-- Texts with a font, a size, a color and an effect of their own, and a spell's icon at their left: the Unsealed Wrath
-- helper, the reminders and the samples on their settings cards. A look is one kind's settings (ns.DefaultTextStyle of
-- SealTexts.lua: font, size, color, effect, repeatMode, ...).

local CreateFrame = CreateFrame
local ipairs = ipairs
local pcall = pcall
local string_lower = string.lower
local string_match = string.match
local table_sort = table.sort
local type = type

local GLOW_TEXTURE = "Interface\\Cooldown\\star4"

-- What an effect does, as the animations of one round at Medium speed; the steps of one order play together.
--   kind        "Scale" (from, to), "Alpha" (from, to), "Move" (x, y in font sizes)
--   duration    seconds; wait: seconds before it, hold: seconds after it
--   onGlow      the effect's animations play on the glow behind the text
local EFFECTS = {
    pulse = {
        { kind = "Scale", order = 1, duration = 0.4, from = 1, to = 1.18, smoothing = "IN_OUT" },
        { kind = "Scale", order = 2, duration = 0.4, from = 1.18, to = 1, smoothing = "IN_OUT" }
    },
    fade = {
        { kind = "Alpha", order = 1, duration = 0.6, from = 1, to = 0.25, smoothing = "IN_OUT" },
        { kind = "Alpha", order = 2, duration = 0.6, from = 0.25, to = 1, smoothing = "IN_OUT" }
    },
    blink = {
        { kind = "Alpha", order = 1, duration = 0.05, from = 1, to = 0, wait = 0.5 },
        { kind = "Alpha", order = 2, duration = 0.05, from = 0, to = 1, wait = 0.3 }
    },
    glow = {
        onGlow = true,
        { kind = "Alpha", order = 1, duration = 0.6, from = 0, to = 0.8, smoothing = "IN_OUT" },
        { kind = "Alpha", order = 2, duration = 0.6, from = 0.8, to = 0, smoothing = "IN_OUT" }
    },
    bounce = {
        { kind = "Move", order = 1, duration = 0.25, x = 0, y = 0.4, smoothing = "OUT" },
        { kind = "Move", order = 2, duration = 0.25, x = 0, y = -0.4, smoothing = "IN", hold = 0.2 }
    },
    shake = {
        { kind = "Move", order = 1, duration = 0.05, x = -0.15, y = 0 },
        { kind = "Move", order = 2, duration = 0.1, x = 0.3, y = 0 },
        { kind = "Move", order = 3, duration = 0.1, x = -0.3, y = 0 },
        { kind = "Move", order = 4, duration = 0.1, x = 0.3, y = 0 },
        { kind = "Move", order = 5, duration = 0.05, x = -0.15, y = 0, hold = 0.6 }
    },
    zoom = {
        { kind = "Scale", order = 1, duration = 0.3, from = 1.8, to = 1, smoothing = "OUT", hold = 0.9 },
        { kind = "Alpha", order = 1, duration = 0.2, from = 0, to = 1 }
    }
}
ns.EFFECTS = EFFECTS

--------------------------------------------------------------------------------
-- Fonts
--------------------------------------------------------------------------------

-- The game's fonts to pick from (the files Blizzard's own font definitions name), as in ForeverCampFeatures
local GAME_FONTS = {
    { name = "Arial Narrow", path = "Fonts\\ARIALN.TTF" },
    { name = "Friz Quadrata", path = "Fonts\\FRIZQT__.TTF" },
    { name = "Skurri", path = "Fonts\\skurri.ttf" },
    { name = "Morpheus", path = "Fonts\\MORPHEUS.TTF" },
    { name = "2002", path = "Fonts\\2002.TTF" },
    { name = "2002 Bold", path = "Fonts\\2002B.TTF" }
}

-- A font path in one spelling (Blizzard's files and LibSharedMedia differ in case and slashes)
local function FontKey(path)
    return string_lower((path:gsub("/", "\\")))
end

-- Arial Narrow has no Korean or Chinese letters, and a seal's name comes in the client's language. Blizzard's number
-- font is Arial Narrow too, but for these languages it names a font that has them (Blizzard_Fonts_Shared, Fonts.xml)
local function UseClientFont()
    local path = NumberFontNormal and NumberFontNormal.GetFont and NumberFontNormal:GetFont()
    if type(path) ~= "string" or path == "" or FontKey(path) == FontKey(ns.DEFAULT_FONT) then
        return
    end
    ns.DEFAULT_FONT = path
    for _, font in ipairs(GAME_FONTS) do
        if FontKey(font.path) == FontKey(path) then
            -- in the list's spelling, so the dropdown marks it
            ns.DEFAULT_FONT = font.path
            return
        end
    end
    GAME_FONTS[#GAME_FONTS + 1] = { name = "The game's font", path = path }
end
UseClientFont()

-- LibSharedMedia's fonts when another AddOn has loaded it (optional, no dependency)
local function SharedFonts()
    if not LibStub then
        return nil
    end
    local ok, media = pcall(LibStub, "LibSharedMedia-3.0", true)
    if not ok or type(media) ~= "table" or type(media.HashTable) ~= "function" then
        return nil
    end
    local hasFonts, fonts = pcall(media.HashTable, media, "font")
    return hasFonts and type(fonts) == "table" and fonts or nil
end

-- The fonts to pick from: the game's, then LibSharedMedia's that are not among them, A-Z (shared = true)
function ns.FontChoices()
    local choices, seen = {}, {}
    for _, font in ipairs(GAME_FONTS) do
        choices[#choices + 1] = font
        seen[FontKey(font.path)] = true
    end
    local shared = {}
    for name, path in pairs(SharedFonts() or {}) do
        if type(name) == "string" and type(path) == "string" and path ~= "" and not seen[FontKey(path)] then
            seen[FontKey(path)] = true
            shared[#shared + 1] = { name = name, path = path, shared = true }
        end
    end
    table_sort(shared, function(a, b)
        return string_lower(a.name) < string_lower(b.name)
    end)
    for _, font in ipairs(shared) do
        choices[#choices + 1] = font
    end
    return choices
end

-- The name of a font for the settings: its entry in the list, else its file's name
function ns.FontName(path)
    for _, font in ipairs(ns.FontChoices()) do
        if FontKey(font.path) == FontKey(path) then
            return font.name
        end
    end
    return string_match(path, "([^\\/]+)$") or path
end

-- Set a font on a text; one the client cannot load (of an AddOn that is gone) becomes the default font
local function SetFont(line, path, size)
    local ok, success = pcall(line.SetFont, line, path, size, "OUTLINE")
    if not (ok and success) then
        line:SetFont(ns.DEFAULT_FONT, size, "OUTLINE")
    end
end

--------------------------------------------------------------------------------
-- A text with its look
--------------------------------------------------------------------------------

-- The animation group of an effect on this text, made when it is first needed
local function GetGroup(styled, effect)
    local group = styled.groups[effect]
    if group then
        return group
    end
    group = (EFFECTS[effect].onGlow and styled.glow or styled.line):CreateAnimationGroup()
    group.steps = {}
    for index, step in ipairs(EFFECTS[effect]) do
        local animation = group:CreateAnimation(step.kind == "Move" and "Translation" or step.kind)
        animation:SetOrder(step.order)
        if step.smoothing then
            animation:SetSmoothing(step.smoothing)
        end
        if step.kind == "Scale" then
            animation:SetScaleFrom(step.from, step.from)
            animation:SetScaleTo(step.to, step.to)
            -- away from the icon, never over it
            animation:SetOrigin("LEFT", 0, 0)
        elseif step.kind == "Alpha" then
            animation:SetFromAlpha(step.from)
            animation:SetToAlpha(step.to)
        end
        group.steps[index] = animation
    end
    -- the rounds of "Once" and "Custom" play one after another
    group:SetScript("OnFinished", function(self)
        self.played = self.played + 1
        if self.plays and self.played < self.plays then
            self:Play()
        end
    end)
    styled.groups[effect] = group
    return group
end

local Styled = {}

-- Stop the effect; the text stands still as it is
function Styled:Stop()
    if self.playing then
        self.playing:Stop()
        self.playing = nil
    end
end

-- Play the effect of the look from its start
function Styled:Play()
    self:Stop()
    local style = self.style
    local steps = EFFECTS[style.effect]
    if not steps then
        return
    end
    local group = GetGroup(self, style.effect)
    local speed = ns.EffectSpeed(style)
    for index, step in ipairs(steps) do
        local animation = group.steps[index]
        animation:SetDuration(step.duration * speed)
        animation:SetStartDelay((step.wait or 0) * speed)
        animation:SetEndDelay((step.hold or 0) * speed)
        if step.kind == "Move" then
            animation:SetOffset(step.x * style.size, step.y * style.size)
        end
    end
    if steps.onGlow then
        self.glow:SetSize(self.line:GetStringWidth() * 1.3 + style.size, style.size * 3)
        self.glow:SetVertexColor(style.color.r, style.color.g, style.color.b)
    end
    group.plays, group.played = ns.EffectPlays(style), 0
    group:SetLooping(group.plays and "NONE" or "REPEAT")
    self.playing = group
    group:Play()
end

-- Show a text in a look, with an icon at its left or without (nil): { texture, size, isCast (a green edge) }. The
-- effect starts again, so call it only when something changed
function Styled:Show(text, style, icon)
    self.style = style
    self.icon:SetShown(icon ~= nil)
    self.edge:SetShown(icon ~= nil)
    self.line:ClearAllPoints()
    if icon then
        self.icon:SetSize(icon.size, icon.size)
        self.icon:SetTexture(icon.texture)
        if icon.isCast then
            self.edge:SetColorTexture(0.2, 1, 0.2, 1)
        else
            self.edge:SetColorTexture(0, 0, 0, 1)
        end
        self.line:SetPoint("LEFT", self.icon, "RIGHT", 8, 0)
    else
        self.line:SetPoint("LEFT", self.frame, "LEFT", 2, 0)
    end
    SetFont(self.line, style.font, style.size)
    self.line:SetTextColor(style.color.r, style.color.g, style.color.b)
    self.line:SetText(text)
    self:Play()
end

-- Change only the words of the text that is shown; its effect plays on
function Styled:SetText(text)
    self.line:SetText(text)
end

-- A text at the left end of a frame: :Show(text, look, icon), :SetText(text), :Stop(); .line is its font string, .icon
-- the icon
function ns.CreateStyledText(frame)
    local styled = { frame = frame, groups = {} }
    for name, method in pairs(Styled) do
        styled[name] = method
    end
    local glow = frame:CreateTexture(nil, "BACKGROUND")
    glow:SetTexture(GLOW_TEXTURE)
    glow:SetBlendMode("ADD")
    -- seen only while its effect plays
    glow:SetAlpha(0)
    styled.glow = glow

    local icon = frame:CreateTexture(nil, "ARTWORK")
    -- cut off the icon border like on the bars
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetPoint("LEFT", frame, "LEFT", 2, 0)
    styled.icon = icon
    local edge = frame:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPLEFT", icon, "TOPLEFT", -2, 2)
    edge:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 2, -2)
    styled.edge = edge

    local line = frame:CreateFontString(nil, "OVERLAY")
    line:SetFont(ns.DEFAULT_FONT, ns.TEXT_SIZE.min, "OUTLINE")
    -- no right end: a long seal name goes on past a narrow bar and is never cut
    line:SetJustifyH("LEFT")
    line:SetWordWrap(false)
    -- smooth, without jumps from one font height to the next
    if line.SetScaleAnimationMode and Enum and Enum.FontStringScaleAnimationMode then
        line:SetScaleAnimationMode(Enum.FontStringScaleAnimationMode.Vertex)
    end
    glow:SetPoint("CENTER", line, "CENTER", 0, 0)
    styled.line = line
    return styled
end
