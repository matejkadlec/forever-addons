-- Real places for the stub frames of tests/lib/ui_stubs.lua (FRV-793): UI.Install(env, { geometry = true }) gives every
-- frame, texture and font string the rectangle its anchors, sizes and texts make, so a test can ask what sits past a
-- window's edge (textfit_test.lua). The screen is 1920 x 1080, every scale 1.
--   * every point is kept (SetPoint in all its forms, SetAllPoints, ClearAllPoints); two points on different sides set
--     the size, else the size set, else a font string's own text (its letters by its font, no word wrap: the way a
--     FontString without a width grows)
--   * GetRegions and GetChildren list a frame's parts as the client does; a button's label is a font string of it
--   * GetFont tells a font's size by its name (Small 10, Large 16, else 12; a money box's numbers 14), SetFont sets another
--   * IsTruncated: a font string on one line whose text is wider than it is
-- The letters are a little wider than the client's, so what fits here fits there; the game's own sizes stay in-game QA.

local Geometry = {}

local SCREEN_W, SCREEN_H = 1920, 1080

-- px per letter of a font string: of the size SetFont gave it, else by its font's name; an unknown one as GameFontNormal's
local function LetterWidth(fs)
    if fs.fontSize then return fs.fontSize * 0.56 end
    local font = tostring(fs.font or "")
    if font:find("Large") or font:find("Huge") then return 8.5 end
    if font:find("Small") then return 5.6 end
    return 6.6
end

-- A text as it is drawn: without color codes and link markup, an inline icon as three letters, "·" as one
local function Plain(text)
    text = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "###"):gsub("|A.-|a", "###")
    text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("[\194-\244][\128-\191]*", ".")
    return text
end
Geometry.Plain = Plain

-- The widest line of a text
local function TextWidth(fs)
    local widest = 0
    for line in (Plain(fs.text):gsub("|n", "\n") .. "\n"):gmatch("(.-)\n") do widest = math.max(widest, #line) end
    return widest * LetterWidth(fs)
end

-- Where a point sits on a frame: 0, 0.5 or 1 of its width and of its height (from the bottom)
local function Factors(point)
    local x = point:find("LEFT") and 0 or point:find("RIGHT") and 1 or 0.5
    local y = point:find("BOTTOM") and 0 or point:find("TOP") and 1 or 0.5
    return x, y
end

-- The sizes the client's templates bring, where the AddOn sets none
local TEMPLATE_SIZE = { UICheckButtonTemplate = { 32, 32 }, MoneyInputFrameTemplate = { 176, 18 }, UIPanelCloseButton = { 24, 24 },
    WowStyle1DropdownTemplate = { 144, 25 }, MinimalScrollBar = { 8, 100 } }

function Geometry.Install(env)
    local version = 0 -- of every place: a rectangle is kept until any anchor, size or text changes
    local function Changed() version = version + 1 end

    -- one axis: the places its points fix, else its size around the one point
    local function Axis(points, size)
        local first = points[1]
        if not first then return nil end
        for i = 2, #points do
            local other = points[i]
            if other.factor ~= first.factor then
                local length = (other.at - first.at) / (other.factor - first.factor)
                local from = first.at - first.factor * length
                return from, from + length
            end
        end
        return first.at - first.factor * size, first.at + (1 - first.factor) * size
    end

    local Rect
    Rect = function(f)
        if f.isScreen then return 0, SCREEN_W, 0, SCREEN_H end
        if f.rectAt == version then return unpack(f.rect) end
        assert(not f.solving, "a frame is anchored to itself")
        f.solving = true
        local xs, ys = {}, {}
        local placed = true
        for _, p in ipairs(f.points) do
            local left, right, bottom, top = Rect(p.relative)
            if not left then
                placed = false
                break
            end
            local fx, fy = Factors(p.point)
            local rx, ry = Factors(p.relPoint)
            xs[#xs + 1] = { factor = fx, at = left + (right - left) * rx + p.x }
            ys[#ys + 1] = { factor = fy, at = bottom + (top - bottom) * ry + p.y }
        end
        f.solving = nil
        f.rectAt, f.rect = version, {}
        if not placed or not xs[1] then return nil end
        local w, h = f.width or 0, f.height or 0
        if f.kind == "FontString" then
            if w == 0 then w = math.ceil(TextWidth(f)) end
            if h == 0 then h = 12 end
        end
        local left, right = Axis(xs, w)
        local bottom, top = Axis(ys, h)
        f.rect = { left, right, bottom, top }
        return left, right, bottom, top
    end
    Geometry.Rect = Rect

    -- Whether a font string cannot grow with its text: a width, or two points that hold its left and its right
    function Geometry.Bounded(fs)
        if (fs.width or 0) > 0 then return true end
        local factor
        for _, p in ipairs(fs.points) do
            local fx = Factors(p.point)
            if factor and fx ~= factor then return true end
            factor = fx
        end
        return false
    end

    -- Gives a stub frame its place (ui_stubs' Make calls it for every frame, texture and font string)
    return function(f, parent)
        f.points, f.parts = {}, {}
        if f.kind == "FontString" then
            -- the AddOn's lines that made it, for a failing test's message
            local lines = {}
            for file, line in debug.traceback("", 2):gmatch("([%w_]+%.lua):(%d+): in") do
                if not file:find("stubs") and file ~= "geometry.lua" and #lines < 3 then lines[#lines + 1] = file .. ":" .. line end
            end
            f.madeAt = table.concat(lines, " < ")
        end
        if parent and parent.parts then parent.parts[#parent.parts + 1] = f end
        local size = TEMPLATE_SIZE[f.template]
        if size then f.width, f.height = size[1], size[2] end
        function f:SetPoint(point, a, b, c, d)
            local relative, relPoint, x, y
            if type(a) == "number" then
                x, y = a, b
            else
                relative = a
                if type(b) == "number" then x, y = b, c else relPoint, x, y = b, c, d end
            end
            if type(relative) == "string" then relative = env[relative] end
            relative = relative or self:GetParent() or env.UIParent
            local new = { point = point, relative = relative, relPoint = relPoint or point, x = x or 0, y = y or 0 }
            for i, p in ipairs(self.points) do
                if p.point == point then
                    self.points[i] = new -- a point set again replaces its place
                    new = nil
                    break
                end
            end
            if new then self.points[#self.points + 1] = new end
            self.anchor = { point, a, b, c, d }
            self.placed = true
            Changed()
        end
        function f:SetAllPoints(relative)
            self.points = {}
            self:SetPoint("TOPLEFT", relative or self:GetParent(), "TOPLEFT", 0, 0)
            self:SetPoint("BOTTOMRIGHT", relative or self:GetParent(), "BOTTOMRIGHT", 0, 0)
        end
        function f:ClearAllPoints()
            self.points, self.placed = {}, false
            Changed()
        end
        function f:SetSize(w, h)
            self.width, self.height = w, h
            Changed()
        end
        function f:SetWidth(w)
            self.width = w
            Changed()
        end
        function f:SetHeight(h)
            self.height = h
            Changed()
        end
        function f:GetWidth()
            local left, right = Rect(self)
            return left and right - left or self.width or 0
        end
        function f:GetHeight()
            local _, _, bottom, top = Rect(self)
            return bottom and top - bottom or self.height or 0
        end
        function f:GetLeft() return (Rect(self)) end
        function f:GetRight() return (select(2, Rect(self))) end
        function f:GetBottom() return (select(3, Rect(self))) end
        function f:GetTop() return (select(4, Rect(self))) end
        function f:GetObjectType() return self.kind or "Frame" end
        function f:SetFontObject(font)
            self.font = font
            Changed()
        end
        function f:GetFont()
            local font = tostring(self.font or "")
            local size = self.fontSize or (self.kind == "EditBox" and 14 or font:find("Small") and 10 or font:find("Large") and 16 or 12)
            return self.fontFile or "Fonts\\FRIZQT__.TTF", size, self.fontFlags or ""
        end
        function f:SetFont(file, size, flags)
            self.fontFile, self.fontSize, self.fontFlags = file, size, flags
            Changed()
        end
        function f:SetWordWrap(on) self.wrap = on and true or false end
        function f:CanWordWrap() return self.wrap ~= false end
        function f:SetText(text)
            self.text = text ~= nil and tostring(text) or ""
            if self.kind ~= "FontString" and self.label2 == nil and self.kind == "Button" then
                -- the button's own font string, centered on it
                self.label2 = self:CreateFontString(nil, "ARTWORK", "GameFontNormal")
                self.label2:SetPoint("CENTER")
                self.label2.ofButton = true
            end
            if self.label2 then self.label2.text = self.text end
            Changed()
        end
        function f:GetUnboundedStringWidth() return self.kind == "Button" and self.label2 and TextWidth(self.label2) or TextWidth(self) end
        f.GetStringWidth = f.GetUnboundedStringWidth
        function f:IsTruncated()
            if self.wrap ~= false then return false end
            local left, right = Rect(self)
            return left ~= nil and right - left < TextWidth(self) - 0.5
        end
        function f:GetRegions()
            local out = {}
            for _, part in ipairs(self.parts) do
                if part.kind == "FontString" or part.kind == "Texture" then out[#out + 1] = part end
            end
            return unpack(out)
        end
        function f:GetChildren()
            local out = {}
            for _, part in ipairs(self.parts) do
                if part.kind ~= "FontString" and part.kind ~= "Texture" then out[#out + 1] = part end
            end
            return unpack(out)
        end
    end
end

return Geometry
