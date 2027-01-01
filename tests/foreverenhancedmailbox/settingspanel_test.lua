local H = require("harness")
local P = require("settings_page")

-- ForeverEnhancedMailbox's settings (FRV-659) on the shared settings code (FRV-583): what the declaration holds against
-- the settings of before, a saved table of an earlier version, a character's own set that changes only that character,
-- and the page: every setting on one of the tabs General, Inbox and Send Mail with a tooltip, shown and saved, greyed
-- with the reason while it does not count, the sliders and their boxes in step, Defaults with a question and an Undo.
-- How the page looks is the in-game test's job.

local ME, ALT = "Elfiehu Ntress", "Shapri Estess"

local function Login(db, name)
    return P.Login({ addon = "ForeverEnhancedMailbox", saved = "ForeverEnhancedMailboxSettings", db = db, name = name,
        -- a letter box holds the text it is given, and what is typed counts once the cursor leaves it
        Setup = function(env)
            env.UnitLevel = function() return 60 end
            env.UnitFactionGroup = function() return "Alliance", "Alliance" end
            local create = env.CreateFrame
            env.CreateFrame = function(kind, frameName, parent, template)
                local frame = create(kind, frameName, parent, template)
                if kind == "EditBox" then
                    function frame:HasFocus() return self.focus == true end
                    function frame:ClearFocus()
                        if not self.focus then return end
                        self.focus = false
                        for _, fn in ipairs(self.hooks.OnEditFocusLost) do fn(self) end
                    end
                    function frame:Focus()
                        self.focus = true
                        for _, fn in ipairs(self.hooks.OnEditFocusGained) do fn(self) end
                    end
                    function frame:Type(text, script)
                        self:Focus()
                        self:SetText(text)
                        self.scripts[script or "OnEnterPressed"](self)
                    end
                elseif kind == "DropdownButton" then
                    function frame:SetupMenu(fn) self.menu = fn end
                    function frame:OverrideText(text) self.text = text end
                    -- { name = Pick } of its entries
                    function frame:Open()
                        local picks, selected = {}, nil
                        self.menu(self, { CreateRadio = function(_, text, IsSelected, Pick, value)
                            picks[text] = function() Pick(value) end
                            if IsSelected(value) then selected = text end
                        end })
                        return picks, selected
                    end
                end
                return frame
            end
        end })
end

local function Has(text, part)
    H.eq(tostring(text):find(part, 1, true) ~= nil, true, "\"" .. part .. "\" in: " .. tostring(text))
end

-- The defaults of 1.5, and the three settings of FRV-593 whose defaults change nothing
local DEFAULTS = { enabled = true, keepFree = 5, stacks = true, refresh = true, autoItems = true, autoGold = true,
    hint = true, rowColors = true, rowColorsExpiring = false, expireDays = 3, recipients = true, recipientsAlts = true,
    recentCount = 5, goldSubject = true, kinds = { sold = true, won = true, expired = true, cancelled = true,
        outbid = true, other = true }, rightClick = "none", endSound = false, selectBoxes = true, deleteLetters = false,
    pickButton = true }

-- A set as saved, without the characters' own ones
local function Saved(set)
    local copy = P.Copy(set)
    copy.characters = nil
    return copy
end

H.test("the declared defaults are those of before, the new settings change nothing (FRV-583, FRV-593)", function()
    local ns, env = Login(nil)
    H.same(ns.GetDB(), DEFAULTS, "a new player")
    H.same(env.ForeverEnhancedMailboxSettings, DEFAULTS, "saved")
end)

H.test("the settings of an earlier version load unchanged (FRV-583)", function()
    local saved = P.Copy(DEFAULTS)
    saved.keepFree, saved.stacks, saved.expireDays, saved.recentCount, saved.kinds.won = 0, false, 12, 9, false
    saved.rightClick, saved.endSound, saved.selectBoxes, saved.deleteLetters, saved.pickButton = nil, nil, nil, nil, nil
    local ns = Login(P.Copy(saved))
    saved.rightClick, saved.endSound, saved.selectBoxes, saved.deleteLetters, saved.pickButton = "none", false, true, false, true
    H.same(ns.GetDB(), saved, "as saved, the new settings at their defaults")
end)

H.test("a character's own set changes only that character (FRV-583)", function()
    local saved = P.Copy(DEFAULTS)
    saved.keepFree = 0
    local ns, env, Control = Login(saved, ME)
    ns.settings:CreateSet(ME)
    Control("keepFreeInput"):Type("4")
    P.Click(Control("goldSubject"))
    ns.SetOption("rightClick", "gold")
    ns.SetKind("won", false)
    H.same({ ns.GetDB().keepFree, ns.GetDB().goldSubject, ns.GetDB().rightClick, ns.GetDB().kinds.won },
        { 4, false, "gold", false }, "mine")
    local account = P.Copy(DEFAULTS)
    account.keepFree = 0
    H.same(Saved(env.ForeverEnhancedMailboxSettings), account, "All characters as before")
    -- the next login, as each of the two
    local after = env.ForeverEnhancedMailboxSettings
    ns = Login(P.Copy(after), ALT)
    H.same({ ns.GetDB().keepFree, ns.GetDB().rightClick, ns.GetDB().kinds.won }, { 0, "none", true }, "the alt")
    ns = Login(P.Copy(after), ME)
    H.same({ ns.GetDB().keepFree, ns.GetDB().rightClick, ns.GetDB().kinds.won }, { 4, "gold", false }, "still mine")
    -- the slash command sets what the playing character uses
    ns, env = Login(P.Copy(after), ME)
    env.SlashCmdList.FEM("keep 7")
    H.same({ ns.GetDB().keepFree, env.ForeverEnhancedMailboxSettings.keepFree }, { 7, 0 }, "/fem keep")
end)

H.test("a number typed for one set stays with it when another one is picked before the cursor leaves (FRV-583)",
    function()
    local ns, env, Control = Login(nil, ME)
    ns.settings:CreateSet(ALT)
    local box = Control("keepFreeInput")
    box:Focus()
    box:SetText("9")
    ns.settings:Pick(ALT)
    box:ClearFocus()
    H.same({ env.ForeverEnhancedMailboxSettings.keepFree, ns.settings:GetSet(ALT).keepFree, box:GetText() },
        { 9, 5, "5" }, "All characters gets it, the box shows the alt's")
    -- the page shows the alt's set: what is changed there is only saved
    P.Click(Control("hint"))
    H.same({ ns.settings:GetSet(ALT).hint, ns.GetDB().hint }, { false, true }, "the alt's only")
end)

H.test("every setting is on the page, shows its value, has a tooltip and saves what is changed", function()
    local ns, env, Control = Login(nil)
    for _, entry in ipairs(ns.settings.def.list) do
        local path = entry.path
        H.eq(type(entry.label) == "string" and type(entry.tip) == "string", true, path .. " has its texts")
        if entry.kind == "boolean" then
            local checkbox = Control(path)
            H.same({ checkbox.checked, checkbox.Text:GetText() }, { entry.default, entry.label }, path)
            Has(P.Tip(env, checkbox), entry.tip)
            Has(P.Tip(env, checkbox), "Default: " .. (entry.default and "on" or "off"))
            P.Click(checkbox)
            H.eq(ns.settings:Get(path), not entry.default, path .. " saved")
            P.Click(checkbox)
        elseif entry.kind == "number" then
            H.same({ Control(path .. "Input"):GetText(), Control(path .. "Slider").value },
                { tostring(entry.default), entry.default }, path)
            Has(P.Tip(env, Control(path .. "Input")), entry.tip)
        else
            H.eq(Control(path).text, "Nothing", path)
            Has(P.Tip(env, Control(path)), entry.tip)
        end
    end
    local picks, selected = Control("rightClick"):Open()
    H.eq(selected, "Nothing", "the default")
    picks["Collect gold and items"]()
    H.same({ ns.GetDB().rightClick, Control("rightClick").text }, { "all", "Collect gold and items" }, "picked")
end)

H.test("the wording of the page (FRV-583, FRV-593)", function()
    local ns, env, Control = Login(nil)
    for path, label in pairs({
        refresh = "Wait for the next mails when the inbox holds more than it shows",
        hint = "Show the click hints in mail tooltips",
        selectBoxes = "Show the selection boxes on the mail rows",
        endSound = "Play a sound when a collection ends",
        deleteLetters = "Automatically delete empty letters",
        pickButton = "Show the pick button"
    }) do
        H.eq(Control(path).Text:GetText(), label, path)
    end
    Has(P.Tip(env, Control("enabled")), "no automatic subject")
    Has(P.Tip(env, Control("deleteLetters")), "Never mail from players, a GM or the Auction House.")
    Has(P.Tip(env, Control("endSound")), "also the one that starts by itself when the mailbox opens")
    for key, text in pairs(ns.L) do
        H.eq(tostring(text):lower():find("kinds? of mail") or tostring(text):find("ForeverEnhancedMailbox"), nil, key)
    end
end)

H.test("a slider and its box follow each other; a typed number outside the range becomes the nearest end", function()
    local ns, _, Control = Login(nil)
    local function Try(path, typed, expected)
        Control(path .. "Input"):Type(typed)
        H.eq(ns.GetDB()[path], expected, path .. " typed " .. typed)
        H.eq(Control(path .. "Input"):GetText(), tostring(expected), path .. "'s box after " .. typed)
        H.eq(Control(path .. "Slider").value, expected, path .. "'s slider after " .. typed)
    end
    Try("expireDays", "0", 1)
    Try("expireDays", "30", 29)
    Try("expireDays", "7", 7)
    Try("recentCount", "0", 1)
    Try("recentCount", "999", 20)
    Try("keepFree", "25", 20)
    Try("keepFree", "0", 0)
    Try("keepFree", "", 0)
    Control("keepFreeSlider"):SetValue(12)
    H.eq(ns.GetDB().keepFree, 12, "the slider saves")
    H.eq(Control("keepFreeInput"):GetText(), "12", "the box follows")
    Control("keepFreeInput"):Type("3", "OnEscapePressed")
    H.eq(ns.GetDB().keepFree, 12, "Esc keeps the saved value")
    H.eq(Control("keepFreeInput"):GetText(), "12", "and shows it")
end)

H.test("a setting that does not count now is greyed and its tooltip says why", function()
    local ns, env, Control = Login(nil)
    local all = { "stacks", "keepFreeInput", "keepFreeSlider", "deleteLetters", "rightClick", "endSound", "kinds.sold", "selectBoxes",
        "rowColors", "rowColorsExpiring", "expireDaysInput", "expireDaysSlider", "hint", "recipients", "recipientsAlts",
        "recentCountInput", "recentCountSlider" }
    local function Greyed()
        local result = {}
        for _, name in ipairs(all) do result[#result + 1] = Control(name).enabled == false and name or nil end
        return table.concat(result, " ")
    end
    H.eq(Greyed(), "", "all usable")
    P.Click(Control("rowColors"))
    H.eq(Greyed(), "rowColorsExpiring expireDaysInput expireDaysSlider", "without the row colors")
    Has(P.Tip(env, Control("rowColorsExpiring")), "Needs \"Use custom background colors\".")
    P.Click(Control("rowColors"))
    P.Click(Control("recipients"))
    H.eq(Greyed(), "recipientsAlts recentCountInput recentCountSlider", "without the dropdown")
    ns.SetAddonEnabled(false)
    H.eq(Greyed(), table.concat(all, " "), "the AddOn off")
    Has(P.Tip(env, Control("recipientsAlts")), "Needs \"Enable Forever Enhanced Mailbox\".")
    H.eq(Control("enabled").enabled, true, "Enable stays usable")
end)

H.test("the tabs show one at a time; Defaults asks first, leaves the switch alone and can be undone", function()
    local saved = P.Copy(DEFAULTS)
    saved.enabled, saved.keepFree, saved.hint, saved.recentCount = false, 0, false, 8
    local ns, env, Control = Login(saved)
    local function Shown()
        local shown = {}
        for i = 1, 3 do shown[i] = Control("Scroll" .. i):IsShown() and "x" or "-" end
        return table.concat(shown)
    end
    H.eq(Shown(), "x--", "General first")
    H.eq(Control("Tab2"):GetText() .. ", " .. Control("Tab3"):GetText(), "Inbox, Send Mail", "the others")
    P.Click(Control("Tab3"))
    H.eq(Shown(), "--x", "Send Mail")
    H.eq(Control("recentCountInput"):GetText(), "8", "its saved value")
    P.Click(Control("Defaults"))
    H.eq(ns.GetDB().recentCount, 8, "it asks first")
    env.Accept()
    local expected = P.Copy(DEFAULTS)
    expected.enabled = false
    H.same(ns.GetDB(), expected, "every setting on all tabs")
    H.same({ Control("recentCountInput"):GetText(), Control("keepFreeInput"):GetText(), Control("hint").checked },
        { "5", "5", true }, "shown")
    ns.settings:Undo(1)
    H.same({ ns.GetDB().recentCount, ns.GetDB().hint }, { 8, false }, "back")
end)
