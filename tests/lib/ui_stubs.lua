-- Richer stub frames and the Blizzard templates and functions ForeverFreeMarket's windows build on, for the tests that
-- build a whole window (the sniper window, sniperpanel_test.lua; the windows the guided tour points into,
-- touranchors_test.lua). On top of tests/lib/wow_stubs.lua, installed into one test environment by UI.Install.
-- A frame:
--   * keeps its text, focus, hooks (HookScript), checked and enabled state, sizes, alpha, frame level, justify, color
--     and the wheel; Show runs OnShow when it was hidden, Hide runs OnHide when it was shown
--   * is shown when it is made, as in the client; IsVisible: it and every parent shown
--   * has a rectangle once it has a point (SetPoint, SetAllPoints): GetLeft, GetRight, GetTop, GetBottom are numbers
--     (its width and height from 0, 0), nil before, as in the client; its effective scale is 1
--   * answers a method it does not keep (a name that starts with a verb: SetMovable, RegisterForDrag, ...) with a
--     no-op; any other capitalized field (CloseButton, TitleText, Tabs) is nil unless its template stand-in sets it
-- A font string measures charWidth px per letter (env.charWidth, 0 when unset), color codes not counted.
-- With UI.Install(env, { geometry = true }) the frames get real places instead (tests/lib/geometry.lua, FRV-793).
-- What the frames look like, where they sit on the screen and what the client does with these calls stays in-game QA.

local UI = {}

-- The verbs WoW's frame methods start with: such a name is a method (a no-op unless the frame keeps it)
local VERBS = {}
for verb in ("Add Can Cancel Clear Click Copy Create Disable Enable For Generate Get Has Hide Highlight Hook Init Is "
    .. "Lock Lower Play Raise Register Release Scroll Set Setup Show Start Stop Unlock Unregister"):gmatch("%a+") do
    VERBS[verb] = true
end

local function NoOp() end
local frameMeta = { __index = function(_, key)
    if type(key) == "string" and VERBS[key:match("^%u%l*") or ""] then return NoOp end
    return nil
end }

-- Run a script and the hooks on it, as the client does
function UI.Fire(frame, script, ...)
    if frame.scripts[script] then frame.scripts[script](frame, ...) end
    for _, fn in ipairs(frame.hooks[script] or {}) do fn(frame, ...) end
end

-- Type into an edit box (user input)
function UI.Type(box, text)
    box.text = text
    UI.Fire(box, "OnTextChanged", true)
end

-- The game's stack split window (Blizzard_FrameXML's StackSplitFrame): strata HIGH, it keeps every key it gets in keys and
-- passes none on. Shift+click on a stack in the bags calls OpenStackSplitFrame
function UI.StackSplit(env)
    local split = env.CreateFrame("Frame", "StackSplitFrame", env.UIParent)
    split:Hide()
    split:SetFrameStrata("HIGH")
    split.keys = {}
    function split:OpenStackSplitFrame(maxStack)
        if maxStack < 1 then return self:Hide() end
        self:Show()
    end
    return split
end

-- Press a key, a digit or BACKSPACE. It goes to the highest strata first and stops at the first frame that takes it: the
-- split window while it shows, an edit box while it has the cursor. That is the order in which a box under the split window
-- gets no key (FRV-963); which order the live client uses is in-game QA. Returns the frame that took it
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
function UI.Key(env, key)
    local split = env.StackSplitFrame
    for i = #STRATA, 1, -1 do
        if split and split:IsShown() and split:GetFrameStrata() == STRATA[i] then
            split.keys[#split.keys + 1] = key
            return split
        end
        for _, box in ipairs(env.focusable) do
            if box:HasFocus() and box:GetFrameStrata() == STRATA[i] then
                if not box:IsEnabled() then return box end
                local text = box.highlighted and "" or box:GetText()
                if key == "BACKSPACE" then text = box.highlighted and "" or text:sub(1, -2) else text = text .. key end
                box.highlighted = false
                UI.Type(box, text)
                return box
            end
        end
    end
    return nil
end

-- The richer frames and the templates' children
local function Frames(env, place)
    local create = env.CreateFrame
    local function Make(kind, name, parent, template)
        local f = create(kind, name, parent, template)
        setmetatable(f, frameMeta)
        f.kind, f.template = kind, template
        f.shown = true
        f.hooks = {}
        function f:SetText(text) self.text = text ~= nil and tostring(text) or "" end
        function f:GetText() return self.text or "" end
        function f:HasFocus() return self.focus == true end
        function f:SetFocus()
            for _, other in ipairs(env.focusable) do
                if other ~= self and other.focus then other:ClearFocus() end
            end
            self.focus, self.highlighted = true, true -- (InputBoxTemplate highlights the text)
            for _, fn in ipairs(self.hooks.OnEditFocusGained or {}) do fn(self) end
        end
        function f:ClearFocus()
            if not self.focus then return end
            self.focus, self.highlighted = false, false
            for _, fn in ipairs(self.hooks.OnEditFocusLost or {}) do fn(self) end
        end
        function f:HookScript(script, fn)
            self.hooks[script] = self.hooks[script] or {}
            table.insert(self.hooks[script], fn)
        end
        function f:Show()
            local was = self.shown
            self.shown = true
            if not was then UI.Fire(self, "OnShow") end
        end
        local hide = f.Hide -- (runs its OnHide)
        function f:Hide()
            local was = self.shown
            hide(self)
            if was then for _, fn in ipairs(self.hooks.OnHide or {}) do fn(self) end end
        end
        function f:SetShown(on) if on then self:Show() else self:Hide() end end
        -- shown, and every parent shown
        function f:IsVisible()
            local frame = self
            while frame do
                if not frame:IsShown() then return false end
                frame = frame:GetParent()
            end
            return true
        end
        function f:SetEnabled(on) self.enabled = on and true or false end
        function f:IsEnabled() return self.enabled ~= false end
        function f:GetScript(script) return self.scripts[script] end
        function f:SetChecked(on) self.checked = on and true or false end
        function f:GetChecked() return self.checked == true end
        function f:GetFrameLevel() return self.level or 1 end
        function f:SetFrameLevel(level) self.level = level end
        function f:SetNormalTexture(texture) self.normalTexture = texture end
        function f:SetAlpha(alpha) self.alpha = alpha end
        -- sizes, alignment, color and the wheel are kept; a font string measures env.charWidth px per letter
        function f:SetSize(w, h) self.width, self.height = w, h end
        function f:SetWidth(w) self.width = w end
        function f:SetHeight(h) self.height = h end
        function f:SetJustifyH(justify) self.justifyH = justify end
        function f:SetTextColor(r, g, b) self.color = { r, g, b } end
        function f:EnableMouseWheel(on) self.mouseWheel = on and true or false end
        -- the last point set is kept (where a button sits); any point gives the frame its rectangle
        function f:SetPoint(...)
            self.anchor = { ... }
            self.placed = true
        end
        function f:SetAllPoints() self.placed = true end
        function f:GetPoint() if self.anchor then return unpack(self.anchor) end end
        function f:IsObjectType(objectType) return objectType == self.kind or objectType == "Frame" and kind ~= "Texture" and kind ~= "FontString" end
        function f:ClearAllPoints() self.placed = false end
        function f:GetLeft() if self.placed then return 0 end end
        function f:GetBottom() if self.placed then return 0 end end
        function f:GetRight() if self.placed then return self.width or 0 end end
        function f:GetTop() if self.placed then return self.height or 0 end end
        function f:GetEffectiveScale() return 1 end
        function f:GetUnboundedStringWidth()
            local plain = (self.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            return #plain * (env.charWidth or 0)
        end
        -- its textures and font strings are its children
        function f:CreateTexture() return Make("Texture", nil, self) end
        function f:CreateFontString(_, _, font)
            local fs = Make("FontString", nil, self)
            fs.font = font
            return fs
        end
        function f:CreateAnimationGroup()
            return { CreateAnimation = function() return Make() end, Play = function() end, Stop = function() end,
                IsPlaying = function() return false end, SetLooping = function() end }
        end
        if place then place(f, parent) end -- real places (tests/lib/geometry.lua)
        if kind == "EditBox" then env.focusable[#env.focusable + 1] = f end
        -- the templates' children the AddOn reads (Blizzard_UIPanelTemplates, Blizzard_SharedXML)
        if template == "BasicFrameTemplateWithInset" or template == "PortraitFrameTemplate" then
            f.CloseButton = Make("Button", nil, f, "UIPanelCloseButton")
            f.CloseButton:SetPoint("TOPRIGHT", f, "TOPRIGHT")
        end
        if template == "BasicFrameTemplateWithInset" then f.TitleText = Make("FontString", nil, f) end
        if template == "PanelTabButtonTemplate" and parent then
            parent.Tabs = parent.Tabs or {} -- its parentArray
            parent.Tabs[#parent.Tabs + 1] = f
        end
        if template == "SearchBoxTemplate" then f.Instructions = Make() end
        -- Blizzard's multi-line input box (Blizzard_SharedXML, InputBoxTemplates.xml)
        if template == "InputScrollFrameTemplate" then f.EditBox, f.CharCount = Make("EditBox", nil, f), Make("FontString", nil, f) end
        -- a dropdown keeps what fills its menu
        if template == "WowStyle1DropdownTemplate" then function f:SetupMenu(fill) self.fillMenu = fill end end
        if template == "MoneyInputFrameTemplate" then
            f.gold, f.silver, f.copper = Make("EditBox", nil, f), Make("EditBox", nil, f), Make("EditBox", nil, f)
            if place then
                f.gold:SetPoint("LEFT", f, "LEFT", 0, 0)
                f.silver:SetPoint("LEFT", f.gold, "RIGHT", 10, 0)
                f.copper:SetPoint("LEFT", f.silver, "RIGHT", 10, 0)
                f.gold:SetWidth(70)
                f.silver:SetWidth(35)
                f.copper:SetWidth(35)
            end
        end
        if template == "WowScrollBoxList" then
            -- a row frame per element, each placed in the list and knowing its element; scrolled by offset (px),
            -- every element in view unless the list has a height
            f.rows, f.offset = {}, 0
            function f:SetDataProvider(data)
                self.providers = (self.providers or 0) + 1 -- how often the list was made
                self.rows, self.extent = {}, 0
                for i, element in ipairs(data) do
                    local row = Make("Button", nil, self)
                    row.elementData = element
                    function row:GetElementData() return self.elementData end
                    row:SetPoint("TOPLEFT", self, "TOPLEFT", 0, -self.extent)
                    if place then row:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, -self.extent) end -- as wide as its list
                    self.extent = self.extent + (self.view.extentOf and self.view.extentOf(nil, element) or 0)
                    self.view.initializer(row, element)
                    self.rows[i] = row
                end
            end
            function f:ForEachFrame(fn)
                for _, row in ipairs(self.rows) do fn(row, nil) end
            end
            function f:GetVisibleExtent() return self.height or math.huge end
            function f:GetDerivedScrollRange() return math.max(0, (self.extent or 0) - self:GetVisibleExtent()) end
            function f:GetDerivedScrollOffset() return self.offset end
            function f:ScrollToOffset(offset) self.offset = offset end
        end
        return f
    end
    env.strmatch = string.match -- WoW's global alias (LibStub)
    env.focusable = {}
    env.CreateFrame = Make
    env.UIParent = Make()
    env.UIParent.isScreen = true
end

-- Blizzard's functions for the templates above, modeled on what the AddOn calls
local function Templates(env, place)
    -- MoneyInputFrameTemplate's functions, as Blizzard_MoneyFrame/Mainline/MoneyInputFrame.lua has them
    env.MoneyInputFrame_GetCopper = function(m)
        return (tonumber(m.gold:GetText()) or 0) * 10000 + (tonumber(m.silver:GetText()) or 0) * 100 + (tonumber(m.copper:GetText()) or 0)
    end
    env.MoneyInputFrame_SetCopper = function(m, c)
        m.gold.text, m.silver.text, m.copper.text = tostring(math.floor(c / 10000)), tostring(math.floor(c / 100) % 100), tostring(c % 100)
    end
    env.MoneyInputFrame_ResetMoney = function(m) m.gold.text, m.silver.text, m.copper.text = "", "", "" end
    env.MoneyInputFrame_ClearFocus = function(m) m.gold:ClearFocus() m.silver:ClearFocus() m.copper:ClearFocus() end
    env.MoneyInputFrame_SetOnValueChangedFunc = function() end
    env.MoneyInputFrame_SetPreviousFocus = function() end
    env.MoneyInputFrame_SetNextFocus = function() end
    -- the scroll list: a linear view whose initializer fills a row frame per element
    env.CreateScrollBoxListLinearView = function()
        local view = {}
        -- one height for all counts only without a calculator, as in Blizzard's ScrollBoxListLinearView
        function view.SetElementExtent(_, extent)
            if not view.calculated then view.extentOf = function() return extent end end
        end
        function view.SetElementExtentCalculator(_, fn) view.extentOf, view.calculated = fn, fn ~= nil end
        function view.SetElementInitializer(_, _, fn) view.initializer = fn end
        function view.SetElementResetter() end
        function view.SetPanExtent() end
        return view
    end
    env.BaseScrollBoxEvents = { OnScroll = "OnScroll" }
    -- the managed scroll bar: the anchors of the list without its bar are the ones it starts with
    env.CreateAnchor = function(point, relativeTo, relativePoint, x, y)
        return { point = point, relativeTo = relativeTo, relativePoint = relativePoint, x = x, y = y }
    end
    env.ScrollUtil = {
        InitScrollBoxListWithScrollBar = function(box, _, view) box.view = view end,
        AddManagedScrollBarVisibilityBehavior = function(box, _, withBar, withoutBar)
            box.anchorsWithBar, box.anchors = withBar, withoutBar
            for _, a in ipairs(place and withoutBar or {}) do box:SetPoint(a.point, a.relativeTo, a.relativePoint, a.x, a.y) end
        end,
    }
    env.CreateDataProvider = function(data) return data end
    env.ScrollBoxConstants = { RetainScrollPosition = true }
    -- the tabs of PanelTabButtonTemplate (Blizzard_SharedXML's SharedUIPanelTemplates.lua): a tab as wide as its text
    -- and the padding, the number of tabs and the selected one kept on the frame
    env.PanelTemplates_TabResize = function(tab, padding)
        tab:SetWidth(tab:GetUnboundedStringWidth() + (padding or 0))
    end
    env.PanelTemplates_SetNumTabs = function(frame, n) frame.numTabs = n end
    env.PanelTemplates_SetTab = function(frame, id) frame.selectedTab = id end
    env.PanelTemplates_SelectTab = function(tab) tab.lit = true end
    env.PanelTemplates_DeselectTab = function(tab) tab.lit = false end
    -- a tooltip that shows nothing
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    -- C_Timer.NewTicker keeps nothing: no ticker runs in the tests
    env.C_Timer.NewTicker = function() return { Cancel = function() end } end
    -- the override bindings the sniper window puts the mouse wheel on
    env.SetOverrideBindingClick = function() end
    env.ClearOverrideBindings = function() end
end

-- The richer frames, the templates and their functions in env (a test's environment from H.LoadAddon); options.geometry:
-- with real places (tests/lib/geometry.lua)
function UI.Install(env, options)
    local place = options and options.geometry and require("geometry").Install(env) or nil
    Frames(env, place)
    Templates(env, place)
end

return UI
