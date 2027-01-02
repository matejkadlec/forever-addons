local _, FM = ...

-- The help page (FRV-449; the analysis FRV-307, docs/foreverfreemarket-introduction.md, section 3): one window with First
-- steps, Tabs, Clicks and keys, Sniper, Commands, Words, Settings and Shared data, every line read from the help source (core/Guide.lua,
-- FM.GUIDE). This file holds only the headings and the button labels: FM.HelpLines builds a section's lines as plain
-- data (tests/foreverfreemarket/help_test.lua), the window only draws them.
-- Ways in: the ? left of the gear in the marketplace's title bar (ui/table/Frame.lua), a click on the sniper window's
-- ? (ui/sniper/Frame.lua), /ffm help (core/SlashCommands.lua), Open help on the settings page's About tab
-- (FM.HelpFromSettings), and FM.HelpToggle / FM.HelpOpen for the tour's last step (FRV-161). First steps has the
-- tutorial's buttons under its lines (FRV-1283; what they say and do: ui/Tour.lua).
-- It calls nothing protected and reads no secret value: it opens in combat and with either part switched off. Moved
-- by its title bar (not in combat, like the AddOn's other windows), its place saved in helpPos, Esc closes it
-- (UISpecialFrames), and it follows the Marketplace window's layer (FM.LayerRegister, ui/Layers.lua), lifted above
-- the settings when Open help opened it (FM.LayerLift, FRV-459). While sniping runs, each section starts with a note
-- that the wheel buys over the page too (FRV-459).

local ipairs = ipairs
local type = type
local math_max = math.max

local FRAME_NAME = "ForeverMarketHelp"
local W, H = 620, 560
local NAV_W = 128       -- the section buttons on the left
local TOP = 32          -- under the title bar
local PAD = 12
local BAR_W = 22        -- room for the scroll bar right of the list
local GAP = 6           -- between two lines of a section
local FOOT = 32         -- First steps: the tutorial's buttons under the lines
local LIST_X = PAD + NAV_W + PAD
local LIST_W = W - LIST_X - PAD - BAR_W

local C = FM.COLOR
local GOLD, GREY, GREEN = "|cFFFFD100", C.GREY, C.GREEN
local DONE_ICON = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"

-- The sections in their order: id, the button's label
local SECTIONS = {
    { id = "steps", name = "First steps" },
    { id = "tabs", name = "Tabs" },
    { id = "clicks", name = "Clicks and keys" },
    { id = "sniper", name = "Sniper" },
    { id = "commands", name = "Commands" },
    { id = "words", name = "Words" },
    { id = "settings", name = "Settings" },
    { id = "shared", name = "Shared data" },
}
FM.HELP_SECTIONS = SECTIONS

-- The headings of Commands' three levels (FM.GUIDE.commands' level)
local LEVELS = {
    { id = "first", name = "To start with" },
    { id = "more", name = "More" },
    { id = "debug", name = "What is stored and why" },
}

---------------------------------------------------------------- the lines

local BoundKey = FM.BoundKey

-- "Press U" for a bound key, else the command that does the same (the source's key entry): "Type /ffm"
local function Press(binding)
    local key = BoundKey(binding)
    if key then return "Press " .. key end
    local entry = FM.GUIDE.keys[binding]
    local word = entry and entry.command or ""
    return "Type " .. FM.SLASH_COMMAND .. (word ~= "" and (" " .. word) or "")
end

-- A sentence ends with a full stop on the page (a word's sentence in a column's tooltip may not)
local function Sentence(text)
    if text:find("[%.!?]$") then return text end
    return text .. "."
end

-- The saved facts First steps reads: recipes read on this character, a snapshot saved, a plan with a pick, the tutorial
-- finished
local MARKS = {}
function MARKS.recipes()
    return FM.RecipesMissing ~= nil and FM.RecipesMissing() == nil
end
function MARKS.snapshot()
    local last = FM.R and FM.OwnLast(FM.R())
    return last ~= nil and type(last.t) == "number"
end
function MARKS.plan()
    -- the plan shown now (FM.trade, trade/picks/), else the plan log of the last 14 days (R.plans: one line per
    -- pick, its 10th field "x..." for a pick outside the plan)
    local trade = FM.trade
    if type(trade) == "table" and type(trade.picks) == "table" then
        for _, pick in ipairs(trade.picks) do
            if type(pick) == "table" and not pick.extra then return true end
        end
    end
    local r = FM.R and FM.R()
    if type(r) ~= "table" or type(r.plans) ~= "table" then return false end
    for _, line in ipairs(r.plans) do
        if type(line) == "string" then
            local fields = {}
            for field in (line .. ","):gmatch("([^,]*),") do fields[#fields + 1] = field end
            if #fields >= 10 and fields[10]:sub(1, 1) ~= "x" then return true end
        end
    end
    return false
end

function MARKS.tutorial()
    return FM.TourFinished ~= nil and FM.TourFinished(FM.Tour())
end

-- One line of the page: kind "head" (a heading inside the section, in color = { r, g, b } when it has one), "line"
-- (term in gold, then text) or "note" (grey, or in color). mark: true = done, false = not yet, nil = none (First steps)
local function Head(lines, text, color)
    lines[#lines + 1] = { kind = "head", text = text, color = color }
end
local function Line(lines, term, text, mark)
    lines[#lines + 1] = { kind = "line", term = term, text = text, mark = mark }
end
local function Note(lines, text, color)
    lines[#lines + 1] = { kind = "note", text = text, color = color }
end

local ORANGE_RGB = { 1, 0.5, 0.2 } -- the note while sniping runs

local BUILD = {}

function BUILD.steps(lines)
    for i, step in ipairs(FM.GUIDE.steps) do
        local text = step.text:gsub("{key:([%w_]+)}", Press)
        local mark
        if step.mark and MARKS[step.mark] then mark = MARKS[step.mark]() and true or false end
        Line(lines, i .. ".", text, mark)
    end
end

-- The groups of tabs in their colors (the Auction House window's too), one line per tab in their order with what it needs, its details under it, then the lists of Items
function BUILD.tabs(lines)
    local tabs = FM.GUIDE.tabs
    for _, group in ipairs(FM.TableTabGroups and FM.TableTabGroups(true) or {}) do
        Head(lines, group.name, group.color)
        local about = FM.GUIDE.groups[group.id]
        if about then Note(lines, about.text) end
        for _, tab in ipairs(FM.TableGroupTabs(group.id)) do
            local entry = tabs[tab.id] or {}
            local text = entry.text or ""
            if entry.needs then text = text .. " Needs " .. Sentence(entry.needs) end
            if FM.TableTabChecked and not FM.TableTabChecked(tab.id) then text = text .. " (hidden in the settings)" end
            Line(lines, tab.label, text)
            -- its details (Farm's), a line each: "Farm: Kills/h"
            for _, more in ipairs(entry.more or {}) do Line(lines, tab.label .. ": " .. more.name, more.text) end
            -- the tab's own lists (Learn's Level up, FRV-539): "Learn > Level up"
            local byId = FM.TableUI and FM.TableUI.TAB_BY_ID or {}
            for _, id in ipairs(FM.GUIDE.tabLists and FM.GUIDE.tabLists[tab.id] or {}) do
                local list = tabs[id] or {}
                Line(lines, tab.label .. " > " .. (byId[id] and byId[id].label or id),
                    (list.text or "") .. (list.needs and (" Needs " .. Sentence(list.needs)) or ""))
            end
        end
    end
    local byId = FM.TableUI and FM.TableUI.TAB_BY_ID or {}
    local items = byId.database and byId.database.label or "Items"
    Head(lines, "The lists of " .. items)
    for _, id in ipairs(FM.GUIDE.lists) do
        local tab = byId[id]
        Line(lines, tab and tab.label or id, tabs[id] and tabs[id].text or "")
    end
end

-- A row click's tabs by their labels: "On Picks, Craft and Upgrades."
local function TabNames(ids)
    local byId = FM.TableUI and FM.TableUI.TAB_BY_ID or {}
    local names = {}
    for _, id in ipairs(ids) do names[#names + 1] = byId[id] and byId[id].label or id end
    if #names == 1 then return "On " .. names[1] .. "." end
    return "On " .. table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names] .. "."
end

-- FM.GUIDE.clicks under their sections; a key binding and a row's click (FRV-709) as they are bound now, "not bound"
-- for one without
function BUILD.clicks(lines)
    for _, section in ipairs(FM.GUIDE.clickSections) do
        Head(lines, section.name)
        for _, click in ipairs(FM.GUIDE.clicks) do
            if click.section == section.id then
                local keys = FM.GuideKeys(click) or "not bound"
                if click.binding then keys = BoundKey(click.binding) or "not bound" end
                local text = GREY .. click.where .. ":|r " .. FM.GuideWordText(click)
                if click.tabs then text = text .. " " .. GREY .. TabNames(click.tabs) .. "|r" end
                Line(lines, keys, text)
            end
        end
    end
end

function BUILD.sniper(lines)
    for i, text in ipairs(FM.GUIDE.sniper) do Line(lines, i .. ".", text) end
end

-- Every command but the aliases, by level: the first ones, then the rest, the diagnosis last
function BUILD.commands(lines)
    for _, level in ipairs(LEVELS) do
        Head(lines, level.name)
        for _, entry in ipairs(FM.GUIDE.commands) do
            if not entry.alias and entry.level == level.id then
                local usage = FM.GuideCommandLine(entry)
                Line(lines, FM.SLASH_COMMAND .. (usage ~= "" and (" " .. usage) or ""), Sentence(entry.text))
            end
        end
    end
end

function BUILD.words(lines)
    for _, entry in ipairs(FM.GUIDE.words) do Line(lines, entry.word, Sentence(FM.GuideWordText(entry))) end
end

-- What the settings page's and the filters' short tooltips leave out (FRV-585), under the name of the control
function BUILD.settings(lines)
    Note(lines, FM.GUIDE.settingsNote)
    for _, entry in ipairs(FM.GUIDE.settings) do Line(lines, entry.name, entry.text) end
end

-- What the AddOn sends to its other players and what never (FRV-819)
function BUILD.shared(lines)
    for _, entry in ipairs(FM.GUIDE.shared) do Line(lines, entry.name, entry.text) end
end

-- A section's lines as plain data (see Head, Line, Note); an unknown section has none
function FM.HelpLines(section)
    local lines = {}
    if BUILD[section] then
        -- while sniping runs the wheel buys over the page too (FRV-459): the section's first line says how it scrolls
        if FM.SnipeIsActive and FM.SnipeIsActive() then Note(lines, FM.GUIDE.helpWheel, ORANGE_RGB) end
        BUILD[section](lines)
    end
    return lines
end

---------------------------------------------------------------- the window

local window

local function Settings()
    return FM.GetSettings()
end

-- The font string of line i, made the first time it is needed
local function FontAt(f, i)
    local fs = f.fonts[i]
    if not fs then
        fs = f.child:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        fs:SetWordWrap(true)
        f.fonts[i] = fs
    end
    return fs
end

-- The text one line draws
local function LineText(line)
    if line.kind == "line" then
        local mark = ""
        if line.mark == true then
            mark = "  " .. DONE_ICON .. GREEN .. " done|r"
        elseif line.mark == false then
            mark = "  " .. GREY .. "not yet|r"
        end
        return GOLD .. line.term .. "|r  " .. line.text .. mark
    end
    return line.text
end

local FONT = { head = "GameFontNormal", line = "GameFontHighlight", note = "GameFontDisableSmall" }

-- The section's lines into the scroll list, from its top
local function Draw(f)
    local lines = FM.HelpLines(f.section)
    f.wheelNote = lines[1] ~= nil and lines[1].text == FM.GUIDE.helpWheel -- drawn with the note while sniping runs
    local width = LIST_W
    local y = 0
    for i, line in ipairs(lines) do
        local fs = FontAt(f, i)
        fs:SetFontObject(FONT[line.kind] or "GameFontHighlight")
        fs:SetText(LineText(line))
        if line.kind == "head" then
            local c = line.color or { 1, 0.82, 0 }
            fs:SetTextColor(c[1], c[2], c[3])
            if i > 1 then y = y + 8 end -- a heading starts a block
        elseif line.kind == "note" then
            local c = line.color or { 0.62, 0.62, 0.62 }
            fs:SetTextColor(c[1], c[2], c[3])
        else
            fs:SetTextColor(1, 1, 1)
        end
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", f.child, "TOPLEFT", 0, -y)
        fs:SetWidth(width)
        fs:Show()
        local height = fs:GetStringHeight()
        if type(height) ~= "number" or FM.IsSecret and FM.IsSecret(height) then height = 14 end
        y = y + height + GAP
    end
    for i = #lines + 1, #f.fonts do f.fonts[i]:Hide() end
    f.child:SetSize(width, math_max(1, y))
    f.scroll:SetVerticalScroll(0)
end

-- A section to the front: its button marked, its lines drawn
local function Select(f, section)
    if not FM.HelpLines(section)[1] then section = SECTIONS[1].id end
    f.section = section
    for _, button in ipairs(f.buttons) do
        if button.section == section then button:LockHighlight() else button:UnlockHighlight() end
    end
    f.heading:SetText(f.names[section] or "")
    -- the tutorial's buttons stand under First steps alone: its lines end above them
    local foot = f.foot ~= nil and section == SECTIONS[1].id
    if f.foot then f.foot:SetShown(foot) end
    f.scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD - BAR_W, PAD + (foot and FOOT or 0))
    f.finished = MARKS.tutorial()
    Draw(f)
end

-- The tutorial's buttons at the bottom right (ui/Tour.lua fills them): the right one hidden, the left one takes its place;
-- left of them what Continue tutorial lacks. A click closes the page
local function CreateFoot(f)
    if not FM.TourBindButtons then return end
    local foot = CreateFrame("Frame", nil, f)
    foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", LIST_X, PAD)
    foot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, PAD)
    foot:SetHeight(FOOT - 8)
    local start = CreateFrame("Button", nil, foot, "UIPanelButtonTemplate")
    start:SetSize(130, 22)
    local go = CreateFrame("Button", nil, foot, "UIPanelButtonTemplate")
    go:SetSize(140, 22)
    go:SetPoint("RIGHT", foot, "RIGHT", 0, 0)
    local note = foot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    note:SetPoint("LEFT", foot, "LEFT", 0, 0)
    note:SetPoint("RIGHT", start, "LEFT", -8, 0)
    note:SetJustifyH("RIGHT")
    note:SetWordWrap(true)
    f.foot, foot.start, foot.go, foot.note = foot, start, go, note
    FM.TourBindButtons({ start = start, go = go, note = note,
        done = function() f:Hide() end,
        follow = function(now)
            start:ClearAllPoints()
            if now.go then
                start:SetPoint("RIGHT", go, "LEFT", -8, 0)
            else
                start:SetPoint("RIGHT", foot, "RIGHT", 0, 0)
            end
            -- finished while the page is open: the last step's "done"
            if f:IsShown() and f.section == SECTIONS[1].id and f.finished ~= MARKS.tutorial() then
                f.finished = MARKS.tutorial()
                Draw(f)
            end
        end })
end

local function CreateWindow()
    local ok, f = pcall(CreateFrame, "Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then
        f = CreateFrame("Frame", FRAME_NAME, UIParent)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 1)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
    end
    f:Hide()
    f:SetSize(W, H)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end) -- guide: window.drag
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        Settings().helpPos = FM.WindowPoint(self)
    end)
    local function Place(self) FM.WindowRestore(self, Settings().helpPos, 0, 20) end
    Place(f)
    tinsert(UISpecialFrames, FRAME_NAME) -- guide: window.esc

    if type(f.TitleText) == "table" and f.TitleText.SetText then f.TitleText:SetText("") end
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", f, "TOP", 0, -6)
    FM.FitText(title, C.ORANGE .. "Forever|r Free Market Help", W - 80)

    -- left: one button per section
    f.buttons, f.names = {}, {}
    for i, section in ipairs(SECTIONS) do
        local button = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        button:SetSize(NAV_W, 24)
        button:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -TOP - (i - 1) * 28)
        button:SetText(section.name)
        button.section = section.id
        button:SetScript("OnClick", function() Select(f, section.id) end)
        f.buttons[i] = button
        f.names[section.id] = section.name
    end

    -- right: the section's heading and its lines in a scroll frame (Blizzard's template with its MinimalScrollBar,
    -- hidden while nothing scrolls, as the sticky row tooltips have it)
    f.heading = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.heading:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_X, -TOP - 2)
    f.scroll = CreateFrame("ScrollFrame", nil, f, "ScrollFrameTemplate")
    local bar = f.scroll.ScrollBar
    if type(bar) == "table" and bar.SetHideIfUnscrollable then bar:SetHideIfUnscrollable(true) end
    f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_X, -TOP - 28)
    f.scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD - BAR_W, PAD)
    f.child = CreateFrame("Frame", nil, f.scroll)
    f.child:SetSize(1, 1)
    f.scroll:SetScrollChild(f.child)
    f.fonts = {}
    CreateFoot(f)

    -- First steps' marks and Tabs' hidden tabs follow the saved data: drawn again each time the page opens
    f:SetScript("OnShow", function(self) Select(self, self.section or SECTIONS[1].id) end)
    if FM.LayerRegister then FM.LayerRegister(f, "market", false, Place) end
    return f
end

-- The page open on a section ("steps", "tabs", "clicks", "sniper", "commands", "words", "settings", "shared"; the one shown
-- last, or First steps, without one)
function FM.HelpOpen(section)
    if not window then
        local ok, f = pcall(CreateWindow)
        if not ok then
            FM.PrintError("Failed to create the help page: " .. tostring(f))
            return
        end
        window = f
    end
    if section then window.section = section end
    if window:IsShown() then
        Select(window, window.section or SECTIONS[1].id)
        if FM.LayerShown then FM.LayerShown(window) else window:Raise() end
        return
    end
    window:Show()
end

-- The page open, or closed when it is open
function FM.HelpToggle(section)
    if window and window:IsShown() then
        window:Hide()
        return
    end
    FM.HelpOpen(section)
end

-- Open help on the settings page's About tab (FRV-459): Blizzard's settings panel covers the Marketplace's layer under
-- Standard and Above the game's windows, so the page opened from there is lifted above it until it closes (FM.LayerLift). A
-- click closes the page only while it shows above the settings: lifted, or under Above all windows, whose layer is above
-- them however the page was opened (FRV-472); a page they cover comes up instead
function FM.HelpFromSettings()
    local above = window and window:IsShown() and ((FM.LayerLifted and FM.LayerLifted(window))
        or (FM.WindowPriority and FM.WindowPriority("market") == "anything"))
    if above then
        window:Hide()
        return
    end
    FM.HelpOpen()
    if window and window:IsShown() and FM.LayerLift then FM.LayerLift(window) end
end

-- Whether the page is open (the tests)
function FM.HelpShown()
    return window ~= nil and window:IsShown() and true or false
end

-- The note while sniping runs follows sniping while the page is open: drawn again only when sniping started or stopped
-- since it was drawn (FRV-459)
local function SnipingChanged()
    if not (window and window:IsShown()) then return end
    local active = FM.SnipeIsActive and FM.SnipeIsActive() and true or false
    if active ~= (window.wheelNote == true) then Select(window, window.section or SECTIONS[1].id) end
end
if FM.SnipeStart then hooksecurefunc(FM, "SnipeStart", SnipingChanged) end
if FM.SnipeStop then hooksecurefunc(FM, "SnipeStop", SnipingChanged) end
