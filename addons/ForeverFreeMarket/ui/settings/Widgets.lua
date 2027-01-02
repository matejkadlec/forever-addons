local _, FM = ...

-- What the settings page's tabs are built from: a setting's value read, saved and shown again (Refresh), the tooltips,
-- the groups and the rows of each kind
-- (what the files of ui/settings/ share: its first one, Texts.lua)

local CreateFrame = CreateFrame
local string_format = string.format
local math_floor = math.floor
local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber

local SP = FM.SettingsParts
local AUTHOR_LINE, CONTENT_W, GROUP_X, GROUP_HEAD = SP.AUTHOR_LINE, SP.CONTENT_W, SP.GROUP_X, SP.GROUP_HEAD
local GROUP_GAP, PAD, CHECK_ROW, VALUE_ROW = SP.GROUP_GAP, SP.PAD, SP.CHECK_ROW, SP.VALUE_ROW
local CHILD_INDENT, COL2_X, CONTROL_X, SLIDER_W = SP.CHILD_INDENT, SP.COL2_X, SP.CONTROL_X, SP.SLIDER_W
local SLIDER_SAVE_DELAY, GROUP_BACKDROP, checkboxes = SP.SLIDER_SAVE_DELAY, SP.GROUP_BACKDROP, SP.checkboxes
local inputs, dropdowns, keyTexts, soundPickers = SP.inputs, SP.dropdowns, SP.keyTexts, SP.soundPickers
local dependents, pageKeys, tabChecks, bindRows = SP.dependents, SP.pageKeys, SP.tabChecks, SP.bindRows
local ahKey, sectionChecks, COIN, COIN_COPPER = SP.ahKey, SP.sectionChecks, SP.COIN, SP.COIN_COPPER
local INPUT_TIPS, LOGIC_CHOICES, PairChoices, MIN_TIP = SP.INPUT_TIPS, SP.LOGIC_CHOICES, SP.PairChoices, SP.MIN_TIP
local THR_TIP, THR_GLOBAL_TIP, THR_DYNAMIC_TIP = SP.THR_TIP, SP.THR_GLOBAL_TIP, SP.THR_DYNAMIC_TIP
local THR_PCT_TIP, THR_AMOUNT_TIP, THR_NAMES = SP.THR_PCT_TIP, SP.THR_AMOUNT_TIP, SP.THR_NAMES
local CHANNEL_TIP, LOGIC_TIPS, PRIORITY_TIPS = SP.CHANNEL_TIP, SP.LOGIC_TIPS, SP.PRIORITY_TIPS
local PRIORITY_CHOICES_TIP, PRIORITY_NOTE = SP.PRIORITY_CHOICES_TIP, SP.PRIORITY_NOTE
local NO_PLAN_CHOICES, NO_PLAN_TIP, NO_PLAN_LOCKED = SP.NO_PLAN_CHOICES, SP.NO_PLAN_TIP, SP.NO_PLAN_LOCKED
local NO_PLAN_KEPT, NoPlanKept, WATCH_KEY = SP.NO_PLAN_KEPT, SP.NoPlanKept, SP.WATCH_KEY
local ListFilterChanged, TAB_PAGE_NOTE, GROUP_PAGE_NOTE = SP.ListFilterChanged, SP.TAB_PAGE_NOTE, SP.GROUP_PAGE_NOTE
local TAB_AUCTIONATOR_NOTE, TAB_LAST_NOTE = SP.TAB_AUCTIONATOR_NOTE, SP.TAB_LAST_NOTE
local GROUP_LAST_NOTE, TAB_COL_W, SOUND_MENU_HEIGHT = SP.GROUP_LAST_NOTE, SP.TAB_COL_W, SP.SOUND_MENU_HEIGHT
local HOVER_PREVIEW_DELAY = SP.HOVER_PREVIEW_DELAY
local Index, greyed = SP.Index, SP.greyed

---------------------------------------------------------------- values

-- A box's text with its cursor at the start (FRV-251): a box filled while its page has no size yet (the first refresh
-- at load, before Settings gives the canvas a parent) stays scrolled and shows nothing until you type in it
-- (docs/forever-api-notes.md, input boxes on canvas pages)
local function ShowText(box, text)
    box:SetText(text)
    box:SetCursorPosition(0)
end

-- A setting's value in use: the saved one, else the default
local function ValueOf(settingKey)
    return tonumber(FM.GetSettings()[settingKey]) or tonumber(FM.DEFAULTS[settingKey]) or 0
end

-- After a change of the settings the plan or the windows read: the item tooltips (FM.dataVersion), the price watches, and
-- the market table, whose rows and plan have the new value with the next pass (Refresh glows until then, FRV-673, or the
-- trigger "Filters changed" starts it, FRV-721)
local function Changed(settingKey)
    -- a window's scale: the windows alone (FRV-597)
    if settingKey == "scaleMarket" or settingKey == "scaleSniper" then
        if FM.LayersApply then FM.LayersApply() end
        return
    end
    FM.ViewChanged() -- the item tooltips' material cost follows the buy or craft rate too
    if WATCH_KEY[settingKey] then
        if FM.WatchChanged then FM.WatchChanged() end
        if settingKey == "watchLiveCheck" and FM.RefreshSnipe then FM.RefreshSnipe() end -- the sniper's banner
        return
    end
    ListFilterChanged(settingKey)
    if FM.RefreshTable then FM.RefreshTable() end
end

-- A changed value of an input, a slider or a dropdown
local function SaveSetting(settingKey, value)
    local settings = FM.GetSettings()
    if value == nil or settings[settingKey] == value then return end
    settings[settingKey] = value
    Changed(settingKey)
end

-- A control greyed or not: its part of the AddOn on (FRV-253; part2: a second part it needs) and the checkbox it depends
-- on checked (FRV-251). Only a checkbox's label gets the grey font (UICheckButtonTemplate has no disabled font); a button,
-- a dropdown and a slider grey their own text when disabled
local function ShowEnabled(d, settings)
    local on = (not d.part or FM.PartEnabled(d.part)) and (not d.part2 or FM.PartEnabled(d.part2))
        and (not d.parent or settings[d.parent] == true) and (not d.needs or d.needs())
    local font = on and "GameFontHighlight" or "GameFontDisable"
    for _, control in ipairs(d.controls) do
        greyed[control] = not on -- (the search's results show it too, FRV-1354)
        if control.SetEnabled then control:SetEnabled(on) end
        if d.checkbox and control.Text and control.Text.SetFontObject then control.Text:SetFontObject(font) end
        if d.fade then control:SetAlpha(on and 1 or 0.45) end
    end
    if d.label then d.label:SetFontObject(font) end
    for _, text in ipairs(d.texts or {}) do text:SetAlpha(on and 1 or 0.45) end
end

-- A checkbox of the Tabs tab (FRV-330): checked as the marketplace shows its tabs, greyed while it is the last tab (or
-- holds the last tabs) on outside the Auction House group, while the marketplace is off, and in the Auction House group
-- while Auctionator's tabs are used (its choice stays saved)
local function ShowTabCheck(c)
    local checked, locked
    if c.tab then
        checked, locked = FM.TableTabChecked(c.tab), FM.TableTabLocked(c.tab)
    else
        checked, locked = FM.TableGroupChecked(c.group), FM.TableGroupLocked(c.group)
    end
    local on = FM.PartEnabled("market") and not locked and not (c.ah and FM.UseAuctionatorTabs())
    greyed[c.checkbox] = not on
    c.checkbox:SetChecked(checked)
    if c.checkbox.SetEnabled then c.checkbox:SetEnabled(on) end
    if c.checkbox.Text and c.checkbox.Text.SetFontObject then
        c.checkbox.Text:SetFontObject(on and "GameFontHighlight" or "GameFontDisable")
    end
end

-- The saved values into every control, except an input you are typing in
local function ShowInputs()
    for _, input in ipairs(inputs) do
        local typing = false
        for _, box in ipairs(input.boxes) do typing = typing or box:HasFocus() end
        if not typing then input.Show() end
    end
end

-- The clicks in use on the Keybinds group's buttons; the one that listens asks for its click
local function ShowBindings()
    for _, row in ipairs(bindRows) do
        row.button:SetText(row == SP.listening and "Click now..." or FM.ClickText(row.id))
        if row.note then
            -- what else the click does on an item (FRV-711), as the game and your AddOns have it now
            local notes = FM.ItemClickNotes and FM.ItemClickNotes(row.id) or {}
            row.note:SetText(notes[1] and FM.COLOR.ORANGE .. "Also: " .. table.concat(notes, "; ") .. "|r" or "")
        end
    end
end

-- The Saved data card of About: how full the file is (core/SavedLimit.lua) and its size by part (FRV-879, core/SavedSize.lua),
-- which is measured only once the tab is seen
local function ShowSavedSize()
    if not (SP.sizeText and FM.SavedSizeTexts) then return end
    local function Show(size)
        local text, most, help = FM.SavedSizeTexts()
        local lines = { help and (FM.COLOR.ORANGE .. text .. "|r") or text }
        for _, line in ipairs({ size and "Size: " .. FM.SavedBytesText(size) or "", most or "", help or "", FM.SavedRoomText() }) do
            if line ~= "" then lines[#lines + 1] = line .. "." end
        end
        SP.sizeText:SetText(table.concat(lines, "\n"))
    end
    Show()
    if FM.SavedBytes and FM.SettingsTab() == "About" and SP.page:IsVisible() then FM.SavedBytes(Show) end
end

local function Refresh()
    if not SP.page then return end
    if ahKey.Show then ahKey.Show() end
    local settings = FM.GetSettings()
    for _, checkbox in ipairs(checkboxes) do
        if checkbox.settingKey then
            local on = settings[checkbox.settingKey]
            if checkbox.inverted then on = on == false end -- Auto-refresh's key is the old lock's (FM.AutoRefresh)
            checkbox:SetChecked(on and true or false)
        end
        if checkbox.part then checkbox:SetChecked(FM.PartEnabled(checkbox.part)) end
        if checkbox.answer then checkbox:SetChecked(checkbox.answer.Get()) end
    end
    ShowInputs()
    -- the dropdowns show the saved choice's text
    for _, dd in ipairs(dropdowns) do
        if dd.GenerateMenu then dd:GenerateMenu() end
    end
    -- the sound lists show the saved choice (FRV-147, FRV-560; not generated again: each holds every sound of the game)
    for _, picker in ipairs(soundPickers) do
        if picker.dd.OverrideText and FM.SoundName then
            picker.dd:OverrideText(FM.SoundName(FM.SoundKit(settings[picker.key], picker.default)))
        end
    end
    for _, d in ipairs(dependents) do ShowEnabled(d, settings) end
    if FM.VendorListText then FM.VendorListText() end
    ShowBindings()
    for _, c in ipairs(tabChecks) do ShowTabCheck(c) end
    for _, c in ipairs(sectionChecks) do c:SetChecked(FM.RowTipSectionOn(c.tipTab, c.tipSection)) end
    for _, k in ipairs(keyTexts) do
        local key = FM.BoundKey(k.binding)
        k.text:SetText(key and ("key: " .. FM.COLOR.ORANGE .. key .. "|r") or "no key")
    end
    if SP.tourButton and FM.TourButtonLabel then SP.tourButton:SetText(FM.TourButtonLabel()) end
    ShowSavedSize()
    if SP.packText and FM.PackStatus then SP.packText:SetText(SP.PACK_SOURCE .. "\n" .. FM.PackStatus():gsub("^%l", string.upper) .. ".") end
    if SP.infoText and FM.realm then
        local r = FM.realm
        local items = 0
        for _ in pairs(r.items) do items = items + 1 end
        local own = FM.OwnLast(r)
        local last = own and own.t and (FM.FormatAge(FM.Now() - own.t) .. " ago") or "never"
        SP.infoText:SetText(string_format("%s\nVersion %s\nRealm: %s\nItems tracked: %s  ·  Last deep scan: %s", AUTHOR_LINE,
            FM.GetVersion and FM.GetVersion() or "?", FM.RealmLabel(), FM.FormatCount(items), last))
    end
    if SP.ResultsFollow then SP.ResultsFollow() end -- the search's list: what is greyed (Search.lua)
end
FM.RefreshSettingsPanel = Refresh

-- The tour's button label after the tour started or stopped (ui/Tour.lua)
function FM.RefreshTourButton()
    if SP.tourButton and FM.TourButtonLabel then SP.tourButton:SetText(FM.TourButtonLabel()) end
end

-- The inputs once more a frame after the page or a tab is shown, now that it has its size (FRV-251: the fallback of
-- docs/forever-api-notes.md for a box that still shows nothing)
local function RefreshInputsLater()
    if not (C_Timer and C_Timer.After) then return end
    C_Timer.After(0, function()
        if SP.page and SP.page:IsVisible() then ShowInputs() end
    end)
end

---------------------------------------------------------------- tooltips

local function ShowTip(owner, anchor, title, text, note)
    if type(text) == "function" then text = text() end -- a text that depends on what is installed (FRV-432)
    if type(note) == "function" then note = note() end
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    GameTooltip:AddLine(title)
    if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
    if note then GameTooltip:AddLine(note, 0.6, 0.6, 0.6, true) end
    GameTooltip:Show()
end

local function HideTip() GameTooltip:Hide() end

-- A tooltip on a frame whose template has its own OnEnter / OnLeave (a dropdown, a slider): hooked, not replaced
local function HookTip(frame, title, text, note, anchor)
    if type(frame) ~= "table" or not frame.HookScript then return end
    frame:HookScript("OnEnter", function(self) ShowTip(self, anchor, title, text, note) end)
    frame:HookScript("OnLeave", HideTip)
end

-- A tooltip on a checkbox: its label and its text (also while it is greyed, so it can say why)
local function CheckTip(checkbox, label, tip)
    if not tip then return end
    checkbox:SetScript("OnEnter", function(self) ShowTip(self, nil, label, tip) end)
    checkbox:SetScript("OnLeave", HideTip)
    if checkbox.SetMotionScriptsWhileDisabled then checkbox:SetMotionScriptsWhileDisabled(true) end
end

local INPUT_NOTE = "Enter or click elsewhere to apply, Esc keeps the saved value."

local function InputTip(box, label, settingKey)
    box:SetScript("OnEnter", function(self) ShowTip(self, nil, label, INPUT_TIPS[settingKey], INPUT_NOTE) end)
    box:SetScript("OnLeave", HideTip)
end

---------------------------------------------------------------- groups and rows

-- A group of a tab: its gold header and a thin bordered box under it whose height follows its rows (EndGroup); g.y is
-- where the box's next row starts, g.top where the box is in the tab's content. Every builder of a row below notes its
-- control for the page's search (Index, FRV-1354); g.sub: the part of the group the next rows belong to, in their path
local function Group(tab, title)
    local header = tab.content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    header:SetPoint("TOPLEFT", tab.content, "TOPLEFT", GROUP_X + 4, tab.y)
    header:SetText(title)
    local box = CreateFrame("Frame", nil, tab.content, "BackdropTemplate")
    box:SetPoint("TOPLEFT", tab.content, "TOPLEFT", GROUP_X, tab.y - GROUP_HEAD)
    box:SetPoint("TOPRIGHT", tab.content, "TOPRIGHT", -GROUP_X, tab.y - GROUP_HEAD)
    if box.SetBackdrop then
        box:SetBackdrop(GROUP_BACKDROP)
        box:SetBackdropColor(0.1, 0.1, 0.1, 0.5)
        box:SetBackdropBorderColor(0.4, 0.4, 0.4)
    end
    return { tab = tab, box = box, header = header, title = title, y = -PAD, top = tab.y - GROUP_HEAD }
end

local function EndGroup(g)
    local height = -g.y + PAD
    g.box:SetHeight(height)
    g.tab.y = g.tab.y - GROUP_HEAD - height - GROUP_GAP
end

local function Keep(g, settingKey)
    pageKeys[settingKey] = g.tab.name .. " > " .. g.title
end

-- A checkbox on the group's next row, or (col 2) right of the one before it. def: key (a setting) or part (a part's
-- switch, FRV-253), label, tip (a text, or a function that returns it when it shows); part / part2: greyed while that
-- part is off; answer (with name): a switch that is no setting, { Get, Set }: saved elsewhere, Defaults leaves it alone
-- (keep: a setting another window sets too, by its own rule, FRV-1341: Defaults knows it);
-- parent: indented under that checkbox and greyed while it is off; needs: greyed while it returns false
-- (another AddOn the option works with is not there, FRV-432); replan: an input of the picks plan; indent: its x
-- under the box's edge (else CHILD_INDENT under a parent); title: its tooltip's title when the label is not one;
-- unlisted: its row notes itself for the search (PairRow)
local function Check(g, def, col)
    local checkbox = CreateFrame("CheckButton", "ForeverMarketSettings_" .. (def.key or def.name or def.part), g.box, "UICheckButtonTemplate")
    checkbox:SetSize(26, 26)
    if col == 2 then
        checkbox:SetPoint("TOPLEFT", g.box, "TOPLEFT", COL2_X, g.lastY)
    else
        checkbox:SetPoint("TOPLEFT", g.box, "TOPLEFT", 10 + (def.indent or (def.parent and CHILD_INDENT or 0)), g.y)
        g.lastY = g.y
        g.y = g.y - CHECK_ROW
    end
    checkbox.Text:SetFontObject("GameFontHighlight")
    checkbox.Text:SetText(def.label)
    if def.answer then
        checkbox.answer = def.answer
        checkbox:SetScript("OnClick", function(self)
            self.answer.Set(self:GetChecked() and true or false)
            Refresh()
        end)
        if def.keep then Keep(g, def.keep) end
        if def.part then dependents[#dependents + 1] = { controls = { checkbox }, part = def.part, checkbox = true } end
    elseif def.part and not def.key then
        -- a part's switch (FRV-253): on or off at once, the page follows
        checkbox.part = def.part
        checkbox:SetScript("OnClick", function(self)
            FM.SetPartEnabled(self.part, self:GetChecked())
            Refresh()
        end)
        Keep(g, FM.PART_KEYS[def.part])
    else
        checkbox.settingKey = def.key
        checkbox.replan, checkbox.inverted = def.replan, def.inverted
        checkbox:SetScript("OnClick", function(self)
            local key = self.settingKey
            local settings = FM.GetSettings()
            settings[key] = (self:GetChecked() and true or false) ~= (self.inverted == true)
            FM.ViewChanged() -- refresh tooltip lines
            if self.replan then
                -- the budget option off again: the % goes back within 1 to 100 (FRV-95, FRV-250)
                local most = FM.PicksPctMax and FM.PicksPctMax(settings)
                if most and (tonumber(settings.tableInvestPct) or 0) > most then settings.tableInvestPct = most end
            end
            if WATCH_KEY[key] then
                if FM.WatchChanged then FM.WatchChanged() end
                if key == "watchLiveCheck" and FM.RefreshSnipe then FM.RefreshSnipe() end -- the sniper's banner
            end
            ListFilterChanged(key)
            if key == "ahButtons" and FM.UpdateAHButton then FM.UpdateAHButton() end -- at once (FRV-596)
            -- the items without max units stop or start sniping at once (FRV-506)
            if key == "snipeRequireUnits" and FM.SnipeUnitsRuleChanged then FM.SnipeUnitsRuleChanged() end
            if FM.RefreshTable then FM.RefreshTable() end
            Refresh() -- an option that depends on this one follows (FRV-251)
        end)
        if def.part or def.part2 or def.parent or def.needs then
            dependents[#dependents + 1] = { controls = { checkbox }, part = def.part, part2 = def.part2,
                parent = def.parent, needs = def.needs, checkbox = true }
        end
        Keep(g, def.key)
    end
    CheckTip(checkbox, def.title or def.label, def.tip)
    if not def.unlisted then
        checkbox.found = Index(g, { label = def.label, title = def.title, tip = def.tip, controls = { checkbox },
            y = g.lastY, x = col == 2 and COL2_X or nil })
    end
    checkboxes[#checkboxes + 1] = checkbox
    return checkbox
end

-- A checkbox of the Tabs tab (FRV-330), def: tab (a tab's id) or group (a group's id), label, tip, ah (the Auction House
-- group's note in the tooltip); col: the tab's place in its group's row under the group's checkbox (nil: a row of its
-- own). A click turns it on or off at once, the marketplace's tab strip follows; a refused change (the last tab on)
-- shows the saved state again
local function TabCheck(g, def, col)
    local name = "ForeverMarketSettings_Tab_" .. (def.tab or ("group_" .. def.group))
    local checkbox = CreateFrame("CheckButton", name, g.box, "UICheckButtonTemplate")
    checkbox:SetSize(26, 26)
    -- the tooltip, also while greyed: why it cannot be turned off
    local tip = def.tip .. (def.ah and " " .. (def.group and GROUP_PAGE_NOTE or TAB_PAGE_NOTE) or "")
    local function Note()
        if def.ah and FM.UseAuctionatorTabs() then return TAB_AUCTIONATOR_NOTE end
        if def.tab then return FM.TableTabLocked(def.tab) and TAB_LAST_NOTE or nil end
        return FM.TableGroupLocked(def.group) and GROUP_LAST_NOTE or nil
    end
    local x = col and 10 + CHILD_INDENT + (col - 1) * TAB_COL_W or nil
    Index(g, { label = def.label, tip = tip, note = Note, controls = { checkbox }, x = x })
    if col then
        checkbox:SetPoint("TOPLEFT", g.box, "TOPLEFT", x, g.y)
    else
        checkbox:SetPoint("TOPLEFT", g.box, "TOPLEFT", 10, g.y)
        g.y = g.y - CHECK_ROW
    end
    checkbox.Text:SetFontObject("GameFontHighlight")
    checkbox.Text:SetText(def.label)
    checkbox.tabId, checkbox.groupId = def.tab, def.group
    checkbox:SetScript("OnClick", function(self)
        local on = self:GetChecked() and true or false
        if self.tabId then FM.SetTableTabChecked(self.tabId, on) else FM.SetTableGroupChecked(self.groupId, on) end
        if FM.RefreshTable then FM.RefreshTable() end
        Refresh()
    end)
    checkbox:SetScript("OnEnter", function(self) ShowTip(self, nil, def.label, tip, Note) end)
    checkbox:SetScript("OnLeave", HideTip)
    if checkbox.SetMotionScriptsWhileDisabled then checkbox:SetMotionScriptsWhileDisabled(true) end
    tabChecks[#tabChecks + 1] = { checkbox = checkbox, tab = def.tab, group = def.group, ah = def.ah }
    return checkbox
end

-- The label of a value row; the row's control sits at CONTROL_X on its middle
local function RowLabel(g, text, indent)
    local label = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", g.box, "TOPLEFT", 16 + (indent or 0), g.y - VALUE_ROW / 2)
    label:SetText(text)
    return label
end

-- x: a row whose sentence runs on after its box starts its control further left (FRV-585)
local function AtControl(g, control, x)
    control:SetPoint("LEFT", g.box, "TOPLEFT", x or CONTROL_X, g.y - VALUE_ROW / 2)
end

-- An input's boxes apply on Enter or when they lose focus (out of range clamped, nothing typed keeps the saved
-- value); Esc shows the saved value again
local function WireInput(input, Parse)
    for _, box in ipairs(input.boxes) do
        box:HookScript("OnEditFocusLost", function()
            if input.restore then
                input.restore = nil
            else
                SaveSetting(input.settingKey, Parse())
            end
            input.Show()
        end)
        box:SetScript("OnEscapePressed", function(self)
            input.restore = true
            self:ClearFocus()
        end)
    end
    inputs[#inputs + 1] = input
    return input
end

-- Greyed with its part (FRV-253) and while def.needs returns false (FRV-558 to FRV-560): the label grey, the boxes and
-- their texts faded
local function PartOf(def, input, label)
    if def.part or def.needs then
        dependents[#dependents + 1] = { controls = input.controls or input.boxes, label = label, texts = input.texts,
            part = def.part, needs = def.needs, fade = true }
    end
end

-- Gold, silver and copper boxes, like the AH's price inputs: one value in copper (input.settingKey); Place anchors the
-- first box; title: the boxes' tooltip title. Returns the last box
local function MoneyBoxes(g, input, Place, title)
    local prev
    for i = 1, 3 do
        local box = FM.NumberBox(g.box, i == 1 and 3 or 2)
        if prev then
            box:SetPoint("LEFT", prev.coin, "RIGHT", 10, 0)
        else
            Place(box)
        end
        box.coin = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        box.coin:SetPoint("LEFT", box, "RIGHT", 2, 0)
        box.coin:SetText(COIN[i])
        InputTip(box, title, input.settingKey)
        input.boxes[i] = box
        input.texts[i] = box.coin
        prev = box
    end
    function input.Show()
        local value = ValueOf(input.settingKey)
        ShowText(input.boxes[1], tostring(math_floor(value / 10000)))
        ShowText(input.boxes[2], tostring(math_floor(value / 100) % 100))
        ShowText(input.boxes[3], tostring(value % 100))
    end
    -- an empty box counts 0; all three empty is no value
    WireInput(input, function()
        local total, any = 0, false
        for i, box in ipairs(input.boxes) do
            local n = tonumber(box:GetText() or "")
            if n then
                any = true
                total = total + n * COIN_COPPER[i]
            end
        end
        return any and FM.SettingClamp(input.settingKey, total) or nil
    end)
    return prev
end

-- A checkbox with its input on the same row (FRV-558, FRV-559): "[ ] Add [1] % to snipes", "[x] [10] % of what one item
-- costs", "[ ] Add [g] [s] [c] to snipes". def: key (the checkbox's setting), valueKey (the input's), money (gold,
-- silver and copper boxes) or a % box with decimals (one decimal place: the box takes a point), label (the text before
-- the input, "" for none), suffix (after it), title (the tooltips' title), tip (the checkbox's), indent, part,
-- checkNeeds / inputNeeds (greyed while they return false: FM.SettingPairLive, FM.SnipeThrLive)
local function PairRow(g, def)
    local checkbox = Check(g, { key = def.key, part = def.part, needs = def.checkNeeds, label = def.label,
        title = def.title, tip = def.tip, indent = def.indent, unlisted = true })
    local function Place(box)
        if def.label ~= "" then
            box:SetPoint("LEFT", checkbox.Text, "RIGHT", 8, 0)
        else
            box:SetPoint("LEFT", checkbox, "RIGHT", 4, 0)
        end
    end
    local input = { settingKey = def.valueKey, boxes = {}, texts = {} }
    local last
    if def.money then
        last = MoneyBoxes(g, input, Place, def.title)
        last = last.coin
    else
        local box = FM.NumberBox(g.box, def.decimals and 5 or 3)
        if def.decimals then box:SetNumeric(false) end -- "1.5": a point too
        Place(box)
        InputTip(box, def.title, def.valueKey)
        input.boxes[1] = box
        function input.Show() ShowText(box, tostring(ValueOf(def.valueKey))) end
        WireInput(input, function() return FM.SettingClamp(def.valueKey, box:GetText()) end)
        last = box
    end
    local suffix = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    suffix:SetPoint("LEFT", last, "RIGHT", 4, 0)
    suffix:SetText(def.suffix or "")
    -- the suffix reads with its checkbox's state, the boxes with the input's
    dependents[#dependents + 1] = { controls = {}, texts = { suffix }, part = def.part, needs = def.checkNeeds }
    PartOf({ part = def.part, needs = def.inputNeeds }, input)
    local controls = { checkbox }
    for _, box in ipairs(input.boxes) do controls[#controls + 1] = box end
    Index(g, { label = def.title, also = def.label .. " " .. (def.suffix or ""), controls = controls, y = g.lastY,
        tip = def.tip .. "\n\n" .. INPUT_TIPS[def.valueKey] })
    Keep(g, def.valueKey)
    return input
end

-- One box of whole numbers and the text after it (suffix); indent: the label's, under a checkbox; title: its name where the
-- label is not one by itself
local function BoxRow(g, def)
    local label = RowLabel(g, def.label, def.indent)
    local box = FM.NumberBox(g.box, 3)
    AtControl(g, box)
    local suffix = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    suffix:SetPoint("LEFT", box, "RIGHT", 4, 0)
    suffix:SetText(def.suffix or "")
    InputTip(box, def.title or def.label, def.key)
    Index(g, { label = def.title or def.label, also = def.label .. " " .. (def.suffix or ""), tip = INPUT_TIPS[def.key],
        note = INPUT_NOTE, controls = { box }, high = VALUE_ROW })
    local input = { settingKey = def.key, boxes = { box }, texts = { suffix } }
    function input.Show() ShowText(box, tostring(ValueOf(def.key))) end
    WireInput(input, function() return FM.SettingClamp(def.key, box:GetText()) end)
    PartOf(def, input, label)
    Keep(g, def.key)
    g.y = g.y - VALUE_ROW
    return input
end

-- "Scale [100] %" right of the window priority on the row before it (FRV-597)
local function ScaleBox(g, dd, def)
    local label = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", dd, "RIGHT", 14, 0)
    label:SetText("Scale")
    local box = FM.NumberBox(g.box, 3)
    box:SetPoint("LEFT", label, "RIGHT", 10, 0)
    local suffix = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    suffix:SetPoint("LEFT", box, "RIGHT", 4, 0)
    suffix:SetText("%")
    InputTip(box, def.title, def.key)
    Index(g, { label = def.title, tip = INPUT_TIPS[def.key], note = INPUT_NOTE, controls = { box }, y = g.y + VALUE_ROW,
        high = VALUE_ROW, x = CONTROL_X + 200 + 6 }) -- (right of the dropdown)
    local input = { settingKey = def.key, boxes = { box }, texts = { suffix } }
    function input.Show() ShowText(box, tostring(ValueOf(def.key))) end
    WireInput(input, function() return FM.SettingClamp(def.key, box:GetText()) end)
    PartOf(def, input, label)
    Keep(g, def.key)
    return input
end

-- A percentage or hours (FRV-255): Blizzard's slider with steppers (MinimalSliderWithSteppersTemplate, the one of the
-- Settings window's own sliders) and a box with the value after it, which you can type into; each follows the other.
-- A value from the slider is saved once it rests (SLIDER_SAVE_DELAY), so a drag plans the picks once
local function SliderRow(g, def)
    local label = RowLabel(g, def.label)
    local range = FM.SETTING_RANGE[def.key]
    local slider = CreateFrame("Frame", nil, g.box, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(SLIDER_W, 20)
    AtControl(g, slider, def.x)
    local box = FM.NumberBox(g.box, 3)
    box:SetPoint("LEFT", slider, "RIGHT", 8, 0)
    local suffix = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    suffix:SetPoint("LEFT", box, "RIGHT", 4, 0)
    suffix:SetText(def.suffix or "%")
    InputTip(box, def.label, def.key)
    HookTip(slider.Slider, def.label, INPUT_TIPS[def.key])
    Index(g, { label = def.label, also = def.suffix or "%", tip = INPUT_TIPS[def.key], note = INPUT_NOTE,
        controls = { slider, box }, high = VALUE_ROW })
    local input = { settingKey = def.key, boxes = { box }, slider = slider, texts = { suffix }, controls = { slider, box } }
    local setting = false -- true while Show puts the saved value into the slider
    local timer
    -- the slider moved: the box follows at once, the value is saved once the slider rests
    function input.OnSlider(value)
        value = math_floor((tonumber(value) or 0) + 0.5)
        if not box:HasFocus() then ShowText(box, tostring(value)) end
        if setting then return end
        if timer then timer:Cancel() end
        local function Save()
            timer = nil
            SaveSetting(def.key, FM.SettingClamp(def.key, value))
        end
        if C_Timer and C_Timer.NewTimer then
            timer = C_Timer.NewTimer(SLIDER_SAVE_DELAY, Save)
        else
            Save()
        end
    end
    function input.Show()
        local value = ValueOf(def.key)
        setting = true
        if slider.SetValue then slider:SetValue(value) end
        setting = false
        ShowText(box, tostring(value))
    end
    if slider.Init and range then
        slider:Init(ValueOf(def.key), range[1], range[2], range[2] - range[1]) -- a step per whole number
        if slider.RegisterCallback and MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Event then
            slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
                input.OnSlider(value)
            end, input)
        end
    end
    WireInput(input, function() return FM.SettingClamp(def.key, box:GetText()) end)
    PartOf(def, input, label)
    Keep(g, def.key)
    g.y = g.y - VALUE_ROW
    return input
end

-- What a dropdown of the page offers ({ value, text } each), by its kind (DropdownRow)
local function ChoicesOf(def)
    if def.kind == "priority" then return FM.WINDOW_PRIORITIES or {} end
    if def.kind == "pair" then return PairChoices(def.verb) end
    if def.kind == "channel" then return FM.SOUND_CHANNELS end
    if def.kind == "hide" then
        local choices = {}
        for i, m in ipairs(FM.HIDE_PICK_MINUTES or {}) do choices[i] = { value = m, text = FM.HideTimeText(m) } end
        return choices
    end
    return def.choices or LOGIC_CHOICES[def.key]
end

-- The texts of a list of choices, for the search; field: where an entry has its text
local function TextsOf(choices, field)
    local texts = {}
    for i, choice in ipairs(choices or {}) do texts[i] = choice[field or "text"] end
    return texts
end

-- Blizzard's dropdown (WowStyle1DropdownTemplate, as the market table's) at CONTROL_X. kind "logic": LOGIC_CHOICES,
-- saved for the next plan (FRV-126, FRV-673); kind "priority": a window's layer, applied
-- at once (FRV-219, FM.LayersApply); kind "pair": a pair's "When both are checked:" (FRV-558, FRV-559) with def.verb
-- ("Add", "Min."); kind "channel": a sound's channel (FRV-560, FM.SOUND_CHANNELS); def.choices: its own choices
-- (FRV-599, FRV-600). def.tip: the tooltip of all but "logic" and "priority"; def.needs: greyed while it returns false;
-- def.blocked(value): why a choice is greyed, its tooltip then, nil for one that can be picked (FRV-809);
-- def.width: for longer choices (FRV-1239)
local function DropdownRow(g, def)
    local label = RowLabel(g, def.label, def.indent)
    local dd = CreateFrame("DropdownButton", nil, g.box, "WowStyle1DropdownTemplate")
    dd:SetWidth(def.width or def.kind == "priority" and 200 or 150) -- "Above the game's windows"
    AtControl(g, dd)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(value) return FM.GetSettings()[def.key] == value end
            local function SetSelected(value)
                if def.kind == "priority" then
                    FM.GetSettings()[def.key] = value
                    if FM.LayersApply then FM.LayersApply() end
                elseif def.Set then
                    def.Set(value) -- a setting another window sets too, by its own rule (FRV-1341)
                else
                    SaveSetting(def.key, value)
                end
            end
            for _, choice in ipairs(ChoicesOf(def)) do
                local radio = root:CreateRadio(choice.text, IsSelected, SetSelected, choice.value)
                local why = def.blocked and def.blocked(choice.value)
                if why and radio then
                    if radio.SetEnabled then radio:SetEnabled(false) end
                    if radio.SetTooltip then radio:SetTooltip(function(tooltip) GameTooltip_SetTitle(tooltip, why) end) end
                end
            end
        end)
    end
    local tip, note = def.tip or LOGIC_TIPS[def.key], nil
    if def.kind == "priority" then tip, note = PRIORITY_TIPS[def.key] .. "\n\n" .. PRIORITY_CHOICES_TIP, PRIORITY_NOTE end
    HookTip(dd, def.title or def.label, tip, note)
    Index(g, { label = def.label, title = def.title, tip = tip, note = note, controls = { dd }, high = VALUE_ROW,
        choices = function() return TextsOf(ChoicesOf(def)) end })
    -- a greyed dropdown keeps its tooltip, so it can say why
    if dd.SetMotionScriptsWhileDisabled then dd:SetMotionScriptsWhileDisabled(true) end
    dd.settingKey = def.key
    dropdowns[#dropdowns + 1] = dd
    if def.part or def.needs then
        dependents[#dependents + 1] = { controls = { dd }, label = label, part = def.part, needs = def.needs }
    end
    Keep(g, def.key)
    g.y = g.y - VALUE_ROW
    return dd
end

-- Tab size and Font size of the marketplace's tab buttons (FRV-332, ui/table/Tabs.lua): Blizzard's dropdown with the five
-- steps; the one in use is selected, a step that does not fit is greyed with its reason as its tooltip (the menu's
-- buttons keep their motion scripts while disabled). A pick applies at once; a smaller tab size steps the font down
local function TabSizeRow(g, def)
    local label = RowLabel(g, def.label)
    local dd = CreateFrame("DropdownButton", nil, g.box, "WowStyle1DropdownTemplate")
    dd:SetWidth(150)
    AtControl(g, dd)
    local font = def.key == "tableTabFont"
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            if not FM.TableTabSizes then return end -- ui/table/ not loaded (the tests)
            local function IsSelected(id) return (font and FM.TableTabFont() or FM.TableTabSize()) == id end
            local function SetSelected(id)
                local changed
                if font then changed = FM.SetTableTabFont(id) else changed = FM.SetTableTabSize(id) end
                if changed and FM.RefreshTable then FM.RefreshTable() end
                Refresh() -- the other dropdown: a stepped-down font, the fonts the new size holds
            end
            for _, size in ipairs(FM.TableTabSizes()) do
                local radio = root:CreateRadio(size.name, IsSelected, SetSelected, size.id)
                local why
                if font then why = FM.TableTabFontBlocked(size.id) else why = FM.TableTabSizeBlocked(size.id) end
                if why and radio then
                    if radio.SetEnabled then radio:SetEnabled(false) end
                    if radio.SetTooltip then
                        radio:SetTooltip(function(tooltip) GameTooltip_SetTitle(tooltip, why) end)
                    end
                end
            end
        end)
    end
    HookTip(dd, def.label, def.tip)
    Index(g, { label = def.label, tip = def.tip, controls = { dd }, high = VALUE_ROW,
        choices = function() return TextsOf(FM.TableTabSizes and FM.TableTabSizes(), "name") end })
    dd.settingKey = def.key
    dropdowns[#dropdowns + 1] = dd
    dependents[#dependents + 1] = { controls = { dd }, label = label, part = "market" }
    Keep(g, def.key)
    g.y = g.y - VALUE_ROW
    return dd
end

-- "After adding an item without a plan to the sniper" (FRV-506): Blizzard's dropdown of NO_PLAN_CHOICES, the one in use
-- selected (FM.SnipeNoPlanMode: "Add it without max units" reads as the dialog while max units are required), that
-- choice greyed then with its reason as its tooltip; a pick saves at once. A saved "Add it without max units" is kept
-- through the requirement (FRV-586, the tooltips say so). Its long label takes two lines left of it
local NO_PLAN_X = 270 -- its choices are long
local function NoPlanRow(g, def)
    local label = RowLabel(g, def.label)
    label:SetWidth(NO_PLAN_X - 16 - 8)
    label:SetJustifyH("LEFT")
    local dd = CreateFrame("DropdownButton", nil, g.box, "WowStyle1DropdownTemplate")
    dd:SetWidth(340)
    AtControl(g, dd, NO_PLAN_X)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(value) return FM.SnipeNoPlanMode() == value end
            local function SetSelected(value) FM.GetSettings()[def.key] = value end
            for _, choice in ipairs(NO_PLAN_CHOICES) do
                local radio = root:CreateRadio(choice.text, IsSelected, SetSelected, choice.value)
                if choice.value == "none" and FM.SnipeUnitsRequired() and radio then
                    if radio.SetEnabled then radio:SetEnabled(false) end
                    if radio.SetTooltip then
                        radio:SetTooltip(function(tooltip)
                            GameTooltip_SetTitle(tooltip, NO_PLAN_LOCKED .. (NoPlanKept() and " Your choice of it is kept." or ""))
                        end)
                    end
                end
            end
        end)
    end
    local function Tip() return NO_PLAN_TIP .. (NoPlanKept() and ("\n\n" .. NO_PLAN_KEPT) or "") end
    HookTip(dd, def.label, Tip)
    Index(g, { label = def.label, tip = Tip, controls = { dd }, high = VALUE_ROW, choices = TextsOf(NO_PLAN_CHOICES) })
    dd.settingKey = def.key
    dropdowns[#dropdowns + 1] = dd
    dependents[#dependents + 1] = { controls = { dd }, label = label, part = def.part }
    Keep(g, def.key)
    g.y = g.y - VALUE_ROW
    return dd
end

-- A button on the group's next row (x: after the button before it)
local function Button(g, text, width, onClick, x, part, tip)
    local button = CreateFrame("Button", nil, g.box, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetPoint("TOPLEFT", g.box, "TOPLEFT", x or 14, g.y - 4)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    if tip then
        button:SetScript("OnEnter", function(self) ShowTip(self, nil, text, tip) end)
        button:SetScript("OnLeave", HideTip)
    end
    if part then dependents[#dependents + 1] = { controls = { button }, part = part } end
    Index(g, { label = text, tip = tip, controls = { button }, high = 30, x = x and x - 4 })
    return button
end

-- A text of the group, as wide as its box; the row grows with its lines
local function Text(g, text, font, x)
    local fs = g.box:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", g.box, "TOPLEFT", x or 16, g.y - 2)
    fs:SetWidth(CONTENT_W - 2 * GROUP_X - (x or 16) - 14)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    local height = fs.GetStringHeight and fs:GetStringHeight()
    if type(height) ~= "number" or height <= 0 then height = 12 end
    g.y = g.y - height - 4
    return fs
end

-- A sound picker (FRV-147: a met price watch's; FRV-560: the sniper's offer and purchase sounds): Blizzard's dropdown of
-- every SOUNDKIT sound A-Z (ui/WatchAlert.lua FM.SoundList, as ForeverCampFeatures' list), scrolling, centered on y;
-- picking one saves and plays it, resting the mouse on one plays it after a moment; the play button plays the one
-- chosen. Each plays on the picker's sound channel. def: key (its SOUNDKIT key setting), default (the key a missing one
-- plays), channelKey (the channel's setting, nil: the client's default), part, parent (greyed while that switch is
-- off), row (the search's entry of the switch on the same row, which the picker belongs to). Its text is the saved choice
-- (a key the client no longer has shows and plays the default)
local function SoundPicker(g, def, y)
    local dd = CreateFrame("DropdownButton", nil, g.box, "WowStyle1DropdownTemplate")
    dd:SetWidth(220)
    dd:SetPoint("LEFT", g.box, "TOPLEFT", CONTROL_X, y)
    local function Preview(key)
        if FM.PreviewSound then FM.PreviewSound(key, def.default, def.channelKey and FM.GetSettings()[def.channelKey]) end
    end
    if dd.SetupMenu and FM.SoundList then
        local hoverTimer
        local function CancelHover()
            if hoverTimer then
                hoverTimer:Cancel()
                hoverTimer = nil
            end
        end
        local function IsSelected(key) return FM.SoundKit(FM.GetSettings()[def.key], def.default) == key end
        local function SetSelected(key)
            CancelHover()
            FM.GetSettings()[def.key] = key
            Preview(key)
            if dd.OverrideText then dd:OverrideText(FM.SoundName(key)) end
        end
        local function OnEnter(_, description)
            CancelHover()
            local key = description:GetData()
            if C_Timer and C_Timer.NewTimer then
                hoverTimer = C_Timer.NewTimer(HOVER_PREVIEW_DELAY, function()
                    hoverTimer = nil
                    Preview(key)
                end)
            end
        end
        dd:SetupMenu(function(_, root)
            for _, sound in ipairs(FM.SoundList()) do
                local radio = root:CreateRadio(sound.name, IsSelected, SetSelected, sound.key)
                radio:SetOnEnter(OnEnter)
                radio:SetOnLeave(CancelHover)
            end
            root:SetScrollMode(SOUND_MENU_HEIGHT)
        end)
    end
    -- the play button: the spellbook's next page arrow, as Camp Features' and the sniper's resume button
    local play = CreateFrame("Button", nil, g.box)
    play:SetSize(24, 24)
    play:SetPoint("LEFT", dd, "RIGHT", 6, 0)
    play:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    play:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down")
    play:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Disabled")
    play:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    play:SetScript("OnClick", function() Preview(FM.GetSettings()[def.key]) end)
    play:SetScript("OnEnter", function(self) ShowTip(self, nil, "Play the sound") end)
    play:SetScript("OnLeave", HideTip)
    dependents[#dependents + 1] = { controls = { dd, play }, part = def.part, parent = def.parent }
    soundPickers[#soundPickers + 1] = { dd = dd, key = def.key, default = def.default }
    local function Sounds() return TextsOf(FM.SoundList and FM.SoundList(), "name") end
    if def.row then
        def.row.choices = Sounds
        def.row.controls[2], def.row.controls[3] = dd, play
    else
        Index(g, { label = "Sound", controls = { dd, play }, choices = Sounds, high = VALUE_ROW })
    end
    Keep(g, def.key)
    return dd
end

-- The sniper's offer or purchase sound (FRV-560, Settings > Sniper > Purchases): "Enable <kind> sound", and indented
-- under it Sound (the picker), Sound channel and Time between sounds for the same item, greyed while it is off
local function SniperSoundRows(g, kind, label, tip, default)
    local prefix = "snipe" .. kind
    Check(g, { key = prefix .. "Sound", part = "sniper", label = label, tip = tip })
    g.sub = kind .. " sound"
    local soundLabel = RowLabel(g, "Sound", CHILD_INDENT)
    dependents[#dependents + 1] = { controls = {}, label = soundLabel, part = "sniper", parent = prefix .. "Sound" }
    SoundPicker(g, { key = prefix .. "SoundKit", default = default, channelKey = prefix .. "Channel", part = "sniper",
        parent = prefix .. "Sound" }, g.y - VALUE_ROW / 2)
    g.y = g.y - VALUE_ROW
    local on = function() return FM.GetSettings()[prefix .. "Sound"] == true end
    DropdownRow(g, { key = prefix .. "Channel", kind = "channel", label = "Sound channel", indent = CHILD_INDENT,
        part = "sniper", needs = on, tip = CHANNEL_TIP })
    BoxRow(g, { key = prefix .. "Gap", label = "Time between sounds for the same item", suffix = "seconds",
        indent = CHILD_INDENT, part = "sniper", needs = on })
    g.sub = nil
end

-- A pair of Min. Craft profit / Min. Flip profit (FRV-559, Settings > Marketplace > Rows): its heading, "[x] [10] % of
-- what one item costs", "[ ] [g] [s] [c] per item" and "When both are checked:", each input greyed while its box is
-- unchecked, the dropdown while not both are (FM.SettingPairLive)
local function MinProfitRows(g, prefix, heading, what)
    local caption = Text(g, heading, "GameFontHighlight")
    g.sub = what
    dependents[#dependents + 1] = { controls = {}, label = caption, part = "market" }
    local function Live(control) return function() return FM.SettingPairLive(FM.GetSettings(), prefix, control) end end
    PairRow(g, { key = prefix .. "PctOn", valueKey = prefix .. "Pct", label = "", suffix = "% of what one item costs",
        title = what .. ": % of what one item costs", indent = CHILD_INDENT, part = "market", inputNeeds = Live("pct"),
        tip = "Checked: the % of what one item costs is a minimum. With neither box checked there is no minimum." })
    PairRow(g, { key = prefix .. "AmountOn", valueKey = prefix .. "Amount", money = true, label = "", suffix = "per item",
        title = what .. ": amount per item", indent = CHILD_INDENT, part = "market", inputNeeds = Live("amount"),
        tip = "Checked: the amount per item is a minimum. With neither box checked there is no minimum." })
    DropdownRow(g, { key = prefix .. "Logic", kind = "pair", verb = "Min.", label = "When both are checked:",
        title = what, indent = CHILD_INDENT, part = "market", needs = Live("logic"), tip = MIN_TIP })
    g.sub = nil
end

-- One section of Price thresholds (FRV-558, Settings > Sniper): its name, "Use global threshold settings" (all but
-- Global), "Use dynamic snipe thresholds" (Picks), "[ ] Add [1] % to snipes", "[ ] Add [g] [s] [c] to snipes" and "When
-- both are checked:", greyed as FM.SnipeThrLive says
local function ThresholdRows(g, section)
    local id, prefix = section.id, "snipeThr" .. section.id
    local name = Text(g, THR_NAMES[id] or id, "GameFontNormal")
    g.sub = THR_NAMES[id] or id
    dependents[#dependents + 1] = { controls = {}, texts = { name }, part = "sniper" }
    local function Live(control) return function() return FM.SnipeThrLive and FM.SnipeThrLive(id, control) end end
    if section.global then
        Check(g, { key = prefix .. "Global", part = "sniper", label = "Use global threshold settings",
            indent = CHILD_INDENT, needs = Live("global"), tip = THR_GLOBAL_TIP })
    end
    if section.dynamic then
        Check(g, { key = prefix .. "Dynamic", part = "sniper", label = "Use dynamic snipe thresholds",
            indent = CHILD_INDENT, needs = Live("dynamic"), tip = THR_DYNAMIC_TIP })
    end
    local title = (THR_NAMES[id] or id) .. ": "
    PairRow(g, { key = prefix .. "PctOn", valueKey = prefix .. "Pct", decimals = true, label = "Add", suffix = "% to snipes",
        title = title .. "% added to snipes", indent = CHILD_INDENT, part = "sniper", checkNeeds = Live("pctOn"),
        inputNeeds = Live("pct"), tip = THR_PCT_TIP })
    PairRow(g, { key = prefix .. "AmountOn", valueKey = prefix .. "Amount", money = true, label = "Add",
        suffix = "to snipes", title = title .. "amount added to snipes", indent = CHILD_INDENT, part = "sniper",
        checkNeeds = Live("amountOn"), inputNeeds = Live("amount"), tip = THR_AMOUNT_TIP })
    DropdownRow(g, { key = prefix .. "Logic", kind = "pair", verb = "Add", label = "When both are checked:",
        title = title .. "both checked", indent = CHILD_INDENT, part = "sniper", needs = Live("logic"), tip = THR_TIP })
    g.sub = nil
end

-- Vendor items (FRV-1319, FRV-1320, Settings > Sniper; trade/VendorSnipe.lua): the switch, what the sniper may pay above the
-- vendor's price (a pair as Price thresholds') and the list of the only ones sent, in its dialog (ui/ItemListDialog.lua)
local function VendorRows(g)
    local s = FM.GetSettings
    local function On() return s().snipeVendor == true end
    local function Live(control) return function() return On() and FM.SettingPairLive(s(), "snipeVendor", control) end end
    Check(g, { key = "snipeVendor", part = "sniper", label = "Add vendor items to sniper", tip = SP.VENDOR_TIP })
    local caption = Text(g, "Max. price above vendor's:", "GameFontHighlight", 16 + CHILD_INDENT)
    dependents[#dependents + 1] = { controls = {}, label = caption, part = "sniper", needs = On }
    g.sub = "Max. price above vendor's"
    PairRow(g, { key = "snipeVendorPctOn", valueKey = "snipeVendorPct", decimals = true, label = "", suffix = "%",
        title = "Max. price above vendor's: %", indent = CHILD_INDENT, part = "sniper", checkNeeds = On,
        inputNeeds = Live("pct"), tip = SP.VENDOR_PCT_TIP })
    PairRow(g, { key = "snipeVendorAmountOn", valueKey = "snipeVendorAmount", money = true, label = "",
        title = "Max. price above vendor's: amount", indent = CHILD_INDENT, part = "sniper", checkNeeds = On,
        inputNeeds = Live("amount"), tip = SP.VENDOR_AMOUNT_TIP })
    DropdownRow(g, { key = "snipeVendorLogic", kind = "pair", verb = "Add", label = "When both are checked:",
        title = "Max. price above vendor's", indent = CHILD_INDENT, part = "sniper", needs = Live("logic"), tip = SP.VENDOR_LOGIC_TIP })
    g.sub = nil
    Check(g, { key = "snipeVendorOnly", part = "sniper", label = "Only snipe selected vendor items", parent = "snipeVendor",
        tip = SP.VENDOR_ONLY_TIP })
    local show = Button(g, "Show list", 130, function() FM.ItemListOpen("vendor", true) end, 16 + CHILD_INDENT, "sniper",
        "Opens the list of vendor items the sniper may buy, also while the checkbox above is off.")
    local note = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    note:SetPoint("LEFT", show, "RIGHT", 10, 0)
    g.y = g.y - 30
    -- the button's count, and that an empty list sends nothing
    function FM.VendorListText()
        local n = FM.ItemListCount("vendor")
        show:SetText("Show list (" .. FM.FormatCount(n) .. ")")
        note:SetText(On() and s().snipeVendorOnly == true and n == 0
            and FM.COLOR.ORANGE .. "The list is empty: no vendor item is sniped|r" or "")
    end
end

-- Handed on to the files after this one
SP.ShowBindings, SP.Refresh, SP.RefreshInputsLater, SP.ShowTip = ShowBindings, Refresh, RefreshInputsLater, ShowTip
SP.HideTip, SP.HookTip, SP.CheckTip, SP.Group, SP.EndGroup = HideTip, HookTip, CheckTip, Group, EndGroup
SP.Keep, SP.Check, SP.TabCheck, SP.BoxRow, SP.ScaleBox = Keep, Check, TabCheck, BoxRow, ScaleBox
SP.SliderRow, SP.DropdownRow, SP.TabSizeRow, SP.NoPlanRow = SliderRow, DropdownRow, TabSizeRow, NoPlanRow
SP.ShowSavedSize = ShowSavedSize
SP.Button, SP.Text, SP.SoundPicker, SP.SniperSoundRows = Button, Text, SoundPicker, SniperSoundRows
SP.MinProfitRows, SP.ThresholdRows, SP.VendorRows = MinProfitRows, ThresholdRows, VendorRows
