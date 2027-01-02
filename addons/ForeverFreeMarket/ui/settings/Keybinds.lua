local _, FM = ...

-- The Keybinds group of the settings page (which click does what, core/Clicks.lua) and the row "Action key at the AH"
-- (what the files of ui/settings/ share: its first one, Texts.lua)

local CreateFrame = CreateFrame
local ipairs = ipairs

local SP = FM.SettingsParts
local CONTENT_W, GROUP_X, CHECK_ROW, CHILD_INDENT = SP.CONTENT_W, SP.GROUP_X, SP.CHECK_ROW, SP.CHILD_INDENT
local COL2_X, dependents, pageKeys, bindRows, ahKey = SP.COL2_X, SP.dependents, SP.pageKeys, SP.bindRows, SP.ahKey
local ShowBindings, Refresh, ShowTip, HideTip, Group = SP.ShowBindings, SP.Refresh, SP.ShowTip, SP.HideTip, SP.Group
local EndGroup, Keep, Check, Index = SP.EndGroup, SP.Keep, SP.Check, SP.Index

-- The Keybinds group's message line and the frame that catches Esc while a button listens (SP.listening)
local bindMessage
local bindKeys

-- Keybinds (FRV-710): which click does what on a row of the marketplace and on an item anywhere (core/Clicks.lua). A button shows its action's
-- click; clicked, it listens, and the next mouse click on it, with the modifiers held, is the new one. One listens at a
-- time; Esc, a click elsewhere or leaving the page keeps what it was. A right-click on a button that does not listen
-- leaves the action without a click. Keyboard keys are Options > Keybindings' job
-- The button holds the longest click ("Ctrl+Alt+Shift+MMB", 116 px in the game's font, FRV-764), the name the longest
-- name ("Add pick to craft queue", 133 px)
local BIND_NAME_W, BIND_BUTTON_W = 142, 146
local ITEM_NAME_W = 200 -- the Inventory actions' names; right of their buttons the orange notes
local BIND_HOW = "Click, then click here again with the mouse button and the modifiers you want.\nRight-click: not bound.\nLMB, RMB, MMB: the left, right and middle mouse button."

-- The button stops listening. Its other mouse buttons are no clicks then, as on any button
local function StopListening()
    local row = SP.listening
    if not row then return end
    SP.listening = nil
    row.button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    if row.button.UnlockHighlight then row.button:UnlockHighlight() end
    bindKeys:Hide()
    ShowBindings()
end

local function StartListening(row)
    StopListening()
    SP.listening = row
    bindMessage:SetText("")
    row.button:RegisterForClicks("AnyUp")
    if row.button.LockHighlight then row.button:LockHighlight() end
    if not InCombatLockdown() then -- (restricted in combat: without it the frame would keep every key)
        bindKeys:SetPropagateKeyboardInput(true)
        bindKeys:Show()
    end
    ShowBindings()
end

-- A click for an action, and what the line under the group says of it
local function Bind(row, binding)
    local ok, result = FM.SetClickBinding(row.id, binding)
    local text = ""
    if not ok then
        text = FM.COLOR.RED .. FM.ClickBindingText(binding) .. " cannot be used: " .. result .. ".|r"
    elseif result[1] then
        local names = {}
        for _, action in ipairs(result) do names[#names + 1] = action.name end
        local last = table.remove(names)
        text = FM.ClickBindingText(binding) .. " was " .. (names[1] and (table.concat(names, "'s, ") .. "'s and ") or "") .. last
            .. "'s, which " .. (names[1] and "are" or "is") .. " not bound now."
    end
    bindMessage:SetText(text)
    Refresh() -- an action without a click greys its options (FRV-711)
    if FM.RefreshTable and ok then FM.RefreshTable() end -- a completed pick's line names its click
end

-- A button's tooltip: what the action does, how the button works, and who shares its click
local function BindTip(row)
    local action = FM.ClickAction(row.id)
    local text = action.tip .. "\n\n" .. BIND_HOW
    for _, other in ipairs(FM.ClickSharedWith(row.id)) do
        local first = action.tabs and other.over ~= action.id and action or other -- the tab's own goes first on its tab
        text = text .. "\n\n" .. (first == action and ("Elsewhere this click " .. other.does .. ".")
            or ("On " .. first.on .. " this click " .. first.does .. " instead."))
    end
    return text
end

-- One action's row: its name and its button, in the column given (2: right of the one before it). nameW: an Inventory
-- action's, in one column with room for its note; part: what greys it (nil: the marketplace; false: nothing)
local function BindRow(g, action, col, nameW, part)
    if col ~= 2 then
        g.lastY = g.y
        g.y = g.y - CHECK_ROW
    end
    local x = col == 2 and COL2_X or 14
    local name = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    name:SetPoint("TOPLEFT", g.box, "TOPLEFT", x, g.lastY - 6)
    name:SetWidth(nameW or BIND_NAME_W)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    name:SetText(action.name)
    local button = CreateFrame("Button", nil, g.box, "UIPanelButtonTemplate")
    button:SetSize(BIND_BUTTON_W, 22)
    button:SetPoint("TOPLEFT", g.box, "TOPLEFT", x + (nameW or BIND_NAME_W) + 4, g.lastY - 1)
    local row = { button = button, id = action.id }
    button.bindId = action.id -- (the tests find it by this)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetScript("OnClick", function(_, mouseButton)
        if SP.listening == row then
            local binding = FM.ClickOf(mouseButton, IsAltKeyDown(), IsControlKeyDown(), IsShiftKeyDown()) -- guide: settings.bind
            StopListening()
            if binding then Bind(row, binding) end
        elseif mouseButton == "RightButton" then -- guide: settings.bind
            StopListening()
            Bind(row, FM.CLICK_NONE)
        else
            StartListening(row)
        end
    end)
    button:SetScript("OnEnter", function(self) ShowTip(self, nil, action.name, BindTip(row)) end)
    button:SetScript("OnLeave", HideTip)
    if nameW then
        row.note = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        row.note:SetPoint("LEFT", button, "RIGHT", 8, 0)
        row.note:SetPoint("RIGHT", g.box, "RIGHT", -8, 0)
        row.note:SetJustifyH("LEFT")
    end
    bindRows[#bindRows + 1] = row
    Index(g, { label = action.name, tip = function() return BindTip(row) end, controls = { button }, y = g.lastY,
        x = col == 2 and COL2_X - 6 or nil })
    if part == false then return end
    dependents[#dependents + 1] = { controls = { button }, label = name, texts = { row.note }, part = part or "market" }
end

-- A sub-heading in a group's box
local function SubHead(g, text)
    local head = g.box:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    head:SetPoint("TOPLEFT", g.box, "TOPLEFT", 14, g.y - 2)
    head:SetText(text)
    g.sub = text -- in the path of its rows (the search)
    g.y = g.y - 18
end

-- The actions of a group (FM.CLICK_ACTIONS) in their order, two columns
local function BindRows(g, groupId)
    local col = 1
    for _, action in ipairs(FM.CLICK_ACTIONS) do
        if action.group == groupId then
            BindRow(g, action, col)
            col = col == 1 and 2 or 1
        end
    end
end

local function Bound(id)
    return function() return FM.ClickBinding(id) ~= FM.CLICK_NONE end
end

-- The Inventory actions (FRV-711, FRV-712): a row each, an action's options under it, greyed while it has no click. The
-- price history's window opens with the marketplace off too, as from a chat link
local function InventoryRows(g)
    SubHead(g, "Inventory actions")
    local function Row(id, part) BindRow(g, FM.ClickAction(id), 1, ITEM_NAME_W, part) end
    Row("item.find", "market")
    Check(g, { key = "clickFindGear", label = "Also apply for gear items", part = "market", indent = CHILD_INDENT,
        needs = Bound("item.find"),
        tip = "Matters while the click above is the game's Dressing Room click (Ctrl+LMB). On (the default): on gear too the marketplace opens, and the Dressing Room the click opened closes again (in combat it stays open). Off: on gear the click only opens the Dressing Room." })
    Row("item.snipe", "sniper")
    Check(g, { key = "clickSnipeMaterials", label = "Add craft materials to sniper instead", part = "sniper",
        indent = CHILD_INDENT, needs = Bound("item.snipe"),
        tip = "On (the default): for an item with a recipe, Snipe materials... opens: how many to craft, and the materials you miss go to the sniper. Any other item opens in the sniper window's add row. Off: every item does." })
    Check(g, { key = "clickSnipeCraftable", label = "Only switch to materials if craftable", part = "sniper",
        parent = "clickSnipeMaterials", indent = 2 * CHILD_INDENT, needs = Bound("item.snipe"),
        tip = "On (the default): the materials only when this character knows the recipe and, for one made at a crafting station, has the station or the skill to place a bought one. Off: also for a recipe not learned yet or known by another character." })
    Row("item.history", false)
    Row("item.watch", "market")
end

-- The button that listens now, its action's id (the tests)
function FM.SettingsBindListening()
    return SP.listening and SP.listening.id or nil
end

local function Keybinds(tab)
    local g = Group(tab, "Keybinds")
    pageKeys.clicks = tab.name .. " > " .. g.title -- Defaults clears what you changed
    SubHead(g, "Marketplace actions")
    BindRows(g, "market")
    g.y = g.y - 6
    InventoryRows(g)
    bindMessage = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    bindMessage:SetPoint("TOPLEFT", g.box, "TOPLEFT", 14, g.y - 4)
    bindMessage:SetWidth(CONTENT_W - 2 * GROUP_X - 28)
    bindMessage:SetJustifyH("LEFT")
    bindMessage:SetText("")
    g.y = g.y - 20
    EndGroup(g)
    -- shown only while a button listens, so it takes the keyboard only then: Esc keeps the old click and goes no
    -- further (the settings stay open), every other key is the game's
    bindKeys = CreateFrame("Frame", nil, g.box)
    bindKeys:Hide()
    bindKeys:EnableKeyboard(true)
    bindKeys:SetScript("OnKeyDown", function(self, key) -- guide: settings.bind
        if key ~= "ESCAPE" then return end
        -- (restricted in combat: there Esc goes on and closes the settings too)
        if not InCombatLockdown() then self:SetPropagateKeyboardInput(false) end
        StopListening()
    end)
    -- a click elsewhere, the tab or the page left
    g.box:SetScript("OnHide", StopListening)
    bindKeys:RegisterEvent("GLOBAL_MOUSE_DOWN")
    bindKeys:SetScript("OnEvent", function()
        if SP.listening and not SP.listening.button:IsMouseOver() then StopListening() end
    end)
end

-- "Action key at the AH" (FRV-505): its button shows the key; clicked, it takes the next key pressed, with the modifiers
-- held. Esc, a click elsewhere, a fight or leaving the page keeps the old one, a right-click leaves none
local AH_KEY_TIP = "Presses the main button of the tab of Forever Free Market shown in the Auction House window, once per press: Buy on Buying, Post on Selling, Cancel undercut on Cancelling. A second press answers where a click asks for a second click.\n\n"
    .. "While one of these three tabs is open the key does nothing else: with Space you do not jump. In a fight and everywhere else it keeps its own action, and in a text box it types.\n\n"
    .. "Click, then press the key, with Alt, Ctrl or Shift held if you want.\nRight-click: none, the key is off."

function ahKey.Show()
    ahKey.button:SetText(ahKey.listening and "Press a key..." or FM.AHKeyText() or "None")
end

function ahKey.Stop()
    if not ahKey.listening then return end
    ahKey.listening = nil
    if ahKey.button.UnlockHighlight then ahKey.button:UnlockHighlight() end
    ahKey.catch:Hide()
    ahKey.Show()
end

function ahKey.Set(key)
    ahKey.Stop()
    FM.SetAHKey(key)
    Refresh()
end

function ahKey.Start()
    if InCombatLockdown() then -- (restricted in combat: the frame could not keep the key from the game)
        ahKey.note:SetText(FM.COLOR.RED .. "Not in combat.|r")
        return
    end
    ahKey.note:SetText("")
    ahKey.listening = true
    if ahKey.button.LockHighlight then ahKey.button:LockHighlight() end
    ahKey.catch:SetPropagateKeyboardInput(true)
    ahKey.catch:Show()
    ahKey.Show()
end

local function AHKeyRow(g)
    local label = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("TOPLEFT", g.box, "TOPLEFT", 14, g.y - 6)
    label:SetText("Action key at the AH")
    local button = CreateFrame("Button", nil, g.box, "UIPanelButtonTemplate")
    button:SetSize(BIND_BUTTON_W, 22)
    button:SetPoint("TOPLEFT", g.box, "TOPLEFT", 14 + BIND_NAME_W + 4, g.y - 1)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then -- guide: settings.ahKey
            ahKey.Set(nil)
        elseif ahKey.listening then
            ahKey.Stop()
        else
            ahKey.Start()
        end
    end)
    button:SetScript("OnEnter", function(self) ShowTip(self, nil, "Action key at the AH", AH_KEY_TIP) end)
    button:SetScript("OnLeave", HideTip)
    local note = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    note:SetPoint("LEFT", button, "RIGHT", 8, 0)
    ahKey.button, ahKey.note = button, note
    Index(g, { label = "Action key at the AH", tip = AH_KEY_TIP, controls = { button } })
    -- shown only while the button listens, so it takes the keyboard only then
    local catch = CreateFrame("Frame", nil, g.box)
    ahKey.catch = catch
    catch:Hide()
    catch:EnableKeyboard(true)
    catch:SetScript("OnKeyDown", function(self, key) -- guide: settings.ahKey
        if InCombatLockdown() then return ahKey.Stop() end
        local binding = FM.AHKeyOf(key, IsAltKeyDown(), IsControlKeyDown(), IsShiftKeyDown()) -- guide: settings.ahKey
        if not binding then return end -- a modifier alone: the key comes with it
        self:SetPropagateKeyboardInput(false) -- this press is the setting's, not the game's
        if key == "ESCAPE" then return ahKey.Stop() end
        ahKey.Set(binding)
    end)
    catch:RegisterEvent("GLOBAL_MOUSE_DOWN")
    catch:RegisterEvent("PLAYER_REGEN_DISABLED")
    catch:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" or not button:IsMouseOver() then ahKey.Stop() end
    end)
    catch:SetScript("OnHide", ahKey.Stop) -- the tab or the page left
    g.y = g.y - CHECK_ROW
    dependents[#dependents + 1] = { controls = { button }, label = label, texts = { note }, part = "market" }
    Keep(g, "ahKey")
end

-- Handed on to the files after this one
SP.Keybinds, SP.AHKeyRow = Keybinds, AHKeyRow
