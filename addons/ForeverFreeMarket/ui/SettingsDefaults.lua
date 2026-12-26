local _, FM = ...

-- Defaults of the settings page (FRV-601): the question the page's Defaults button opens, the reset, and its Undo.
--   * the question (FM.AskSettingsDefaults), a box on the page: "This tab (<name>)" or "All tabs", each with how many
--     settings differ from their defaults; the box "Also what is set in the windows", off every time it opens: the Picks
--     row, every tab's filters and the sniper's budget (WINDOW_KEYS and FM.CHAR_FILTERS), whichever choice; how many of
--     the settings to reset all characters share; Reset and Cancel
--   * FM.ResetSettings(tabName, windows): those settings back to FM.DEFAULTS, only the ones that differ. Never "Enable
--     marketplace" and "Enable sniper" (FM.PART_KEYS), "Share market data" (share/Consent.lua), saved data or the place of a window
--   * the game's own Defaults (the page's OnDefault): every tab, nothing of the windows, no question
--   * what a reset changed is kept as it was until the next /reload (resets); its chat line's "[Undo]" brings it back,
--     each value where it came from: the account's table, the character's own or its filters (FM.SettingHome)

local ipairs = ipairs
local next = next
local pairs = pairs
local string_format = string.format
local tostring = tostring
local type = type

-- What is set outside the settings page, besides the tabs' filters (FM.CHAR_FILTERS): the Picks row (Auto-refresh
-- is on the page), Buy's "Only what is left to buy" and the sniper window's budget
local WINDOW_KEYS = {
    "tableInvestPicks", "tableInvestPct", "tableInvestPctOn", "tableInvestManual", "tableInvestAmount",
    "tableProfitPct", "tableProfitPctOn", "tableProfitAmount", "tableProfitManual", "tablePicksFormula",
    "buyLeftOnly",
    "snipeUniversalPct", "snipeAutoRefresh", "snipeManual", "snipeManualAmount",
}

-- The filters that are no settings: Items' and Upgrades' Level range (the session's) and Upgrades' Spec (the character's
-- record). nil is the default of each
local WINDOW_VALUES = {
    { read = function() return FM.DatabaseTypedRange and FM.DatabaseTypedRange() end,
        write = function(range) FM.DatabaseSetLevelRange(range and range[1], range and range[2]) end },
    { read = function() return FM.UpgradesTypedRange and FM.UpgradesTypedRange() end,
        write = function(value) FM.UpgradesSetTypedRange(value) end },
    { read = function() return FM.UpgradeScaleChoice and FM.UpgradeScaleChoice() end,
        write = function(value) FM.UpgradeSetScale(value) end },
}

local LINK = "addon:ForeverFreeMarket:undo:" -- a reset's link, with its id (LinkTypes.AddOn, as ui/Watch.lua's)
local resets = {}                        -- id -> what that reset changed: { { home, key, old } or { write, old }, ... }

-- The default of a setting, a table as a copy (the saved one is changed in place later); nil where nothing chosen is it
local function Default(key)
    if key == "tableFilters" then return FM.DefaultFilterSets() end
    return FM.CopySetting(FM.DEFAULTS[key])
end

-- How many values two settings differ in: one, or for tables each of their entries (a hidden tab, a tooltip section)
local function CountDiff(a, b)
    if type(a) ~= "table" and type(b) ~= "table" then return a == b and 0 or 1 end
    a, b = type(a) == "table" and a or {}, type(b) == "table" and b or {}
    local n = 0
    for k, v in pairs(a) do n = n + CountDiff(v, b[k]) end
    for k, v in pairs(b) do
        if a[k] == nil then n = n + CountDiff(nil, v) end
    end
    return n
end

-- How many values of a setting differ from its default; the tabs' filters only those a tab has (a set holds them all)
local function Differs(key)
    if key ~= "tableFilters" then
        local value, default = FM.GetSettings()[key], FM.DEFAULTS[key]
        if value == false and default == nil then value = nil end
        return CountDiff(value, default)
    end
    local n = 0
    for _, tab in ipairs(FM.FILTER_SETS) do
        local set = FM.FilterSet(tab)
        for filter, tabs in pairs(FM.FILTER_TABS) do
            local default = FM.FILTER_DEFAULTS[filter]
            if tabs[tab] and default ~= nil and set[filter] ~= default then n = n + 1 end
        end
    end
    return n
end

-- The settings a reset is about: those of a tab of the page (nil: of every tab) and with windows those of the windows;
-- never the switches of the two parts
local function Keys(tabName, windows)
    local keys, parts = {}, {}
    for _, key in pairs(FM.PART_KEYS) do parts[key] = true end
    for key, place in pairs(FM.SettingsPageKeys()) do
        if not parts[key] and (tabName == nil or place == tabName or place:match("^(.-) > ") == tabName) then keys[key] = true end
    end
    if windows then
        for _, key in ipairs(WINDOW_KEYS) do keys[key] = true end
        for key in pairs(FM.CHAR_FILTERS) do keys[key] = true end
    end
    return keys
end
FM.SettingsResetKeys = Keys -- for the tests

-- Whether a tab of the page has settings of its own (About has none)
local function HasSettings(tabName)
    return next(Keys(tabName, false)) ~= nil
end

-- How many settings a reset would change, and how many of them every character shares
function FM.SettingsResetCount(tabName, windows)
    local n, shared = 0, 0
    for key in pairs(Keys(tabName, windows)) do
        local diff = Differs(key)
        if diff > 0 then
            n = n + diff
            local _, account = FM.SettingHome(key)
            if account then shared = shared + diff end
        end
    end
    for _, v in ipairs(windows and WINDOW_VALUES or {}) do
        if v.read() ~= nil then n = n + 1 end
    end
    return n, shared
end

-- What reads the settings follows: the windows, their rows from the first one, the price watches, the sniper, the page
local function Apply()
    if FM.LayersApply then FM.LayersApply() end
    if FM.UpdateAHButton then FM.UpdateAHButton() end -- the buttons on the AH window (FRV-596)
    if FM.ItemClicksListen then FM.ItemClicksListen() end -- the clicks may be other ones (FRV-711)
    FM.ViewChanged()
    if FM.TableFromTop then
        FM.TableFromTop("picks", "latest", "flips", "learn", "levelup", "farm", "upgrades", "database", "buy")
    end
    if FM.RefreshTable then FM.RefreshTable() end
    if FM.WatchChanged then FM.WatchChanged() end
    if FM.SnipeUnitsRuleChanged then FM.SnipeUnitsRuleChanged() end -- max units required again (FRV-506)
    if FM.RefreshSnipe then FM.RefreshSnipe() end -- the sniper window's budget
    if FM.RefreshSettingsPanel then FM.RefreshSettingsPanel() end
end

-- The settings of a tab (nil: of every tab), and with windows those of the windows, back to their defaults; the chat
-- line says how many, with its Undo. Returns how many changed and the reset's id (nil: nothing to change)
function FM.ResetSettings(tabName, windows)
    local settings = FM.GetSettings()
    local count = FM.SettingsResetCount(tabName, windows)
    local keys, changed = Keys(tabName, windows), {}
    local function Set(key, value)
        local home = FM.SettingHome(key)
        changed[#changed + 1] = { home = home, key = key, old = settings[key] }
        home[key] = value
    end
    for key in pairs(keys) do
        if Differs(key) > 0 then Set(key, Default(key)) end
    end
    -- the budget option off again: the Picks row's % back within 1 to 100 (FRV-250)
    local most = keys.tablePicksOverGold and FM.PicksPctMax and FM.PicksPctMax(settings)
    if most and (tonumber(settings.tableInvestPct) or 0) > most then Set("tableInvestPct", most) end
    for _, v in ipairs(windows and WINDOW_VALUES or {}) do
        local old = v.read()
        if old ~= nil then
            changed[#changed + 1] = { write = v.write, old = old }
            v.write(nil)
        end
    end
    local what = (tabName and "the " .. tabName .. " tab" or "all tabs") .. (windows and " and the windows" or "")
    if #changed == 0 then
        FM.Print("Free Market settings: " .. what .. " " .. ((tabName == nil or windows) and "are" or "is") .. " at the defaults already.")
        return 0
    end
    Apply()
    -- (with the time: a link of before a /reload is never one of this session's)
    local id = string_format("%d-%d", FM.Now(), #resets + 1)
    resets[#resets + 1] = id
    resets[id] = changed
    FM.Print(string_format("Free Market settings: %s back to the defaults, %d %s changed.", what, count,
        count == 1 and "setting" or "settings"), "|H" .. LINK .. id .. "|h[Undo]|h")
    return count, id
end

-- A reset taken back: every value it changed as it was. Once; true when it did
function FM.UndoSettingsReset(id)
    local changed = resets[id]
    if not changed then
        FM.Print("This reset of the settings cannot be undone: it was undone already, or it is from before a /reload.")
        return false
    end
    resets[id] = nil
    for _, c in ipairs(changed) do
        if c.write then c.write(c.old) else c.home[c.key] = c.old end
    end
    Apply()
    FM.Print("Free Market settings: the reset is undone, every setting it changed is back.")
    return true
end

if EventRegistry and EventRegistry.RegisterCallback then
    -- every owner's callback sees every addon: link (docs/forever-api-notes.md); this table is ours
    EventRegistry:RegisterCallback("SetItemRef", function(_, link) -- guide: chat.undo
        if type(link) ~= "string" or FM.IsSecret(link) then return end
        local id = link:match("^" .. LINK:gsub("%p", "%%%0") .. "(.+)$")
        if id then FM.UndoSettingsReset(id) end
    end, {})
end

---------------------------------------------------------------- the question

local BOX_W, BOX_H = 440, 222
local ask -- the frame over the page: its controls (tabRadio, allRadio, windows, shared, reset, cancel), tabName, hasTab, all

-- A choice: a radio button whose label is part of it
local function Radio(parent, y, onClick)
    local radio = CreateFrame("CheckButton", nil, parent, "UIRadioButtonTemplate")
    radio:SetPoint("TOPLEFT", parent, "TOPLEFT", 20, y)
    radio.label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    radio.label:SetPoint("LEFT", radio, "RIGHT", 6, 0)
    if radio.SetHitRectInsets then radio:SetHitRectInsets(0, -(BOX_W - 60), -2, -2) end
    radio:SetScript("OnClick", onClick)
    return radio
end

local function Differing(n)
    if n == 0 then return "nothing differs from the defaults" end
    return string_format("%d %s from the default%s", n, n == 1 and "setting differs" or "settings differ", n == 1 and "" or "s")
end

-- The numbers and the choice as they are now
local function Show()
    local windows = ask.windows:GetChecked() and true or false
    local own = ask.hasTab
    if not own then ask.all = true end
    ask.tabRadio:SetChecked(not ask.all)
    ask.allRadio:SetChecked(ask.all)
    ask.tabRadio:SetEnabled(own)
    ask.tabRadio.label:SetFontObject(own and "GameFontHighlight" or "GameFontDisable")
    ask.tabRadio.label:SetText(string_format("This tab (%s): %s", ask.tabName,
        own and Differing((FM.SettingsResetCount(ask.tabName, false))) or "no settings"))
    ask.allRadio.label:SetText("All tabs: " .. Differing((FM.SettingsResetCount(nil, false))))
    local tabName = not ask.all and ask.tabName or nil
    local n, shared = FM.SettingsResetCount(tabName, windows)
    ask.shared:SetText(shared == 0 and "" or string_format("%d of these %s shared by all characters.", shared, shared == 1 and "is" or "are"))
    ask.reset:SetEnabled(n > 0)
end

local function Create(page)
    local f = CreateFrame("Frame", nil, page)
    f:Hide()
    f:SetAllPoints(page)
    f:SetFrameLevel(page:GetFrameLevel() + 100) -- over every control of the page, which waits under it
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function() end) -- guide: none, the page under the question does not scroll
    f:SetScript("OnHide", function(self) self:Hide() end) -- the settings closed: gone when they open again
    local shade = f:CreateTexture(nil, "BACKGROUND")
    shade:SetAllPoints(f)
    shade:SetColorTexture(0, 0, 0, 0.6)

    local box = CreateFrame("Frame", nil, f, "TooltipBackdropTemplate")
    box:SetSize(BOX_W, BOX_H)
    box:SetPoint("TOP", f, "TOP", 0, -130)
    if FM.OpaqueBack then FM.OpaqueBack(box) end
    local title = box:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOPLEFT", box, "TOPLEFT", 18, -16)
    title:SetText("Reset to the defaults")
    f.tabRadio = Radio(box, -42, function()
        f.all = false
        Show()
    end)
    f.allRadio = Radio(box, -64, function()
        f.all = true
        Show()
    end)
    local windows = CreateFrame("CheckButton", nil, box, "UICheckButtonTemplate")
    windows:SetSize(24, 24)
    windows:SetPoint("TOPLEFT", box, "TOPLEFT", 16, -90)
    windows:SetScript("OnClick", Show)
    if windows.SetHitRectInsets then windows:SetHitRectInsets(0, -(BOX_W - 60), 0, -10) end
    f.windows = windows
    local label = box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("TOPLEFT", windows, "TOPRIGHT", 2, -6)
    label:SetWidth(BOX_W - 62)
    label:SetJustifyH("LEFT")
    label:SetText("Also what is set in the windows (the Picks row, every tab's filters, the sniper's budget)")
    f.shared = box:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    f.shared:SetPoint("TOPLEFT", box, "TOPLEFT", 20, -134)
    local note = box:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", box, "TOPLEFT", 20, -152)
    note:SetWidth(BOX_W - 40)
    note:SetJustifyH("LEFT")
    note:SetText("Enable marketplace, Enable sniper and Share market data stay as they are. A chat line offers Undo until the next /reload.")
    f.reset = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
    f.reset:SetSize(100, 22)
    f.reset:SetPoint("BOTTOMRIGHT", box, "BOTTOM", -6, 14)
    f.reset:SetText("Reset")
    f.reset:SetScript("OnClick", function()
        local tabName, also = not f.all and f.tabName or nil, f.windows:GetChecked() and true or false
        f:Hide()
        FM.ResetSettings(tabName, also)
    end)
    local cancel = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
    cancel:SetSize(100, 22)
    cancel:SetPoint("BOTTOMLEFT", box, "BOTTOM", 6, 14)
    cancel:SetText("Cancel")
    cancel:SetScript("OnClick", function() f:Hide() end)
    f.cancel = cancel
    return f
end

-- The Defaults button: asks what to reset, "This tab" chosen (All tabs on a tab without settings)
function FM.AskSettingsDefaults(page, tabName)
    ask = ask or Create(page)
    -- a box still being typed in gives its value up first, as a click elsewhere does
    local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    if focus and focus.ClearFocus then focus:ClearFocus() end
    ask.tabName = tostring(tabName)
    ask.hasTab = HasSettings(ask.tabName)
    ask.all = not ask.hasTab
    ask.windows:SetChecked(false)
    Show()
    ask:Show()
end

-- The question's frame, nil until it was asked (the tests)
function FM.SettingsQuestion()
    return ask
end
