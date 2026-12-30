local _, ns = ...

-- Settings panel: Esc -> Options -> AddOns -> Jim's Forever AddOns -> Spell Timers. Built like Forever Free Market's
-- page (FRV-834): the header of the shared settings code (JimsForeverSettings.lua, FRV-575), the tab General and one
-- per class with bars or reminders, and on each tab titled cards whose settings explain themselves in their tooltips. The page
-- shows and changes the set picked in "Settings for"; what each setting is stands in SettingsList.lua. A class's tab
-- can be set on every character, but the Unsealed Wrath card is greyed where the talent of the player is missing. The cards
-- and their rows are made in SettingsCards.lua; this file says which there are.

local CreateFrame = CreateFrame
local ipairs = ipairs
local type = type
local math_ceil = math.ceil
local math_max = math.max
local string_format = string.format
local table_concat = table.concat

local PARENT_CATEGORY_NAME = "Jim's Forever AddOns"
local PARENT_PANEL_NAME = "JimsForeverAddOnsSettingsPanel"
local CHILD_CATEGORY_NAME = "Spell Timers"
local CHILD_DESCRIPTION = "Countdown bars for your class's timed spells (Paladin seals, Summon Hawk, Weakened Soul) "
    .. "and reminders"

-- From SettingsCards.lua
local Cards = ns.SettingsCards
local NAME = Cards.NAME
local FONT = Cards.FONT
local FONT_OFF = Cards.FONT_OFF
local CARD_GAP = Cards.CARD_GAP
local CHECK_ROW = Cards.CHECK_ROW
local CHECK_SIZE = Cards.CHECK_SIZE
local VALUE_ROW = Cards.VALUE_ROW
local LINE_ROW = Cards.LINE_ROW
local INDENT = Cards.INDENT
local controls = Cards.controls
local Shown = Cards.Shown
local WhyOff = Cards.WhyOff
local Card = Cards.Card
local EndCard = Cards.EndCard
local AddControl = Cards.AddControl
local RowLabel = Cards.RowLabel
local Check = Cards.Check
local NumberRow = Cards.NumberRow
local DropdownRow = Cards.DropdownRow
local ColorRow = Cards.ColorRow
local RowButton = Cards.RowButton
local Ask = Cards.Ask
local BuildTextGroup = Cards.BuildTextGroup
local BuildConditions = Cards.BuildConditions
local PurposeLine = Cards.PurposeLine
local UnlearnedLine = Cards.UnlearnedLine

-- The page's geometry: the canvas is about 665 x 600 px (Blizzard_SettingsPanel.xml)
local TABS_TOP = 6         -- the tabs' buttons under the header
local CONTENT_TOP = 40     -- the tabs' scroll frames under the header
-- A tab's least width. By itself the template takes that of its two side textures, about 72, and ten tabs would not fit
-- into the page's 665
local MIN_TAB_WIDTH = 58
local UNLEARNED_X = 160    -- a spell card's line on a spell not learned yet, right of its checkbox
local UNLEARNED_GAP = 8    -- a reminder's, from the end of its checkbox's label

local page
local category
-- Per tab: { button, scroll, content, y }; the tab shown, for the session
local tabs = {}
local currentTab = 1

-- Return the numeric ID of a settings category
local function GetCategoryID(category)
    if not category then
        return nil
    end
    return (category.GetID and category:GetID()) or category.ID
end

-- Open a settings category (not possible in combat)
local function OpenCategory(category)
    if InCombatLockdown() then
        print(ns.FormatErrorMessage(ns.ADDON_PREFIX, "open settings. Not available in combat"))
        return
    end
    if Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(GetCategoryID(category))
    end
end

-- Open this AddOn's page (/fst options)
function ns.OpenSettings()
    if category then
        OpenCategory(category)
    end
end

-- Create (once, shared by all of Jim's Forever AddOns) the "Jim's Forever AddOns" parent category
-- with an overview page that lists a button for every installed Forever AddOn
local function EnsureForeverAddOnsCategory()
    local parentPanel = _G[PARENT_PANEL_NAME]
    if parentPanel and parentPanel.foreverCategory then
        return parentPanel
    end

    parentPanel = CreateFrame("Frame", PARENT_PANEL_NAME)
    parentPanel.foreverEntries = {}

    local title = parentPanel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", parentPanel, "TOPLEFT", 16, -16)
    title:SetText(PARENT_CATEGORY_NAME)

    local subtitle = parentPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", parentPanel, "TOPLEFT", 18, -40)
    subtitle:SetText("Settings of the installed AddOns:")

    parentPanel.foreverCategory = Settings.RegisterCanvasLayoutCategory(parentPanel, PARENT_CATEGORY_NAME)
    Settings.RegisterAddOnCategory(parentPanel.foreverCategory)
    return parentPanel
end

-- Add this AddOn's button to the shared overview page
local function AddOverviewEntry(parentPanel, category)
    local index = #parentPanel.foreverEntries + 1
    local y = -64 - (index - 1) * 30

    local button = CreateFrame("Button", nil, parentPanel, "UIPanelButtonTemplate")
    button:SetSize(140, 22)
    button:SetPoint("TOPLEFT", parentPanel, "TOPLEFT", 16, y)
    button:SetText(CHILD_CATEGORY_NAME)
    button:SetScript("OnClick", function()
        OpenCategory(category)
    end)

    local description = parentPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    description:SetPoint("LEFT", button, "RIGHT", 12, 0)
    description:SetText(CHILD_DESCRIPTION)

    parentPanel.foreverEntries[index] = { name = CHILD_CATEGORY_NAME, button = button }
end

--------------------------------------------------------------------------------
-- The Reminders cards
--------------------------------------------------------------------------------

-- Why the player's class has no reminders; for other characters' settings nobody knows
local function GetReminderProblem()
    return ns.settings:IsUsedShown() and ns.GetReminderProblem() or nil
end

-- Why the switch of the reminders is greyed, nil where it does something
local function WhyRemindersCardOff(db)
    return WhyOff(db) or GetReminderProblem()
end

-- Why the reminders' settings are greyed, nil while they count
local function WhyRemindersOff(db)
    return WhyRemindersCardOff(db) or not db.reminders.enabled and "Needs \"Enable reminders\"." or nil
end

local REMINDERS = {
    path = "reminders.", names = "Reminders", Why = WhyRemindersOff,
    Get = function(db) return db.reminders end,
    Sample = function(db, kind)
        local line = ns.GetSampleLine((select(2, UnitClass("player"))), kind)
        return ns.DescribeReminder(line, ns.GetSpellName), db.reminders.showIcon
            and { texture = ns.GetSpellIcon(line.spellID), size = ns.ReminderIconSize(db.reminders[kind].size) } or nil
    end,
    sizeTip = "The spell's icon is a little higher than the text.",
    conditions = {
        always = "The reminders show all the time, in and out of combat. The conditions below are not used then.",
        inCombat = "The reminders show while you are in combat.",
        afterCombat = "The reminders stay for some seconds after combat ends, so they do not come and go while you move "
            .. "from one enemy to the next.",
        afterCombatSeconds = "How long the reminders stay after combat ends: 5 to 120 seconds.",
        inDungeon = "The reminders show inside a dungeon or raid, also between pulls.",
        inBattleground = "The reminders show inside a battleground, also out of combat."
    },
    noCondition = "No condition is checked: the reminders never show."
}

-- The settings that all reminders share
local function BuildReminders(tab)
    local card = Card(tab, "Reminders")
    PurposeLine(card, "A line under the bars for a buff that is missing, wrong or about to run out.", GetReminderProblem)
    Check(card, {
        name = "RemindersEnabled", path = "reminders.enabled", why = WhyRemindersCardOff,
        tip = "Switches all reminders on or off, like /fst reminders. Which ones your class has is on its tab."
    })
    BuildConditions(card, REMINDERS)
    NumberRow(card, {
        name = "RemindersWarnBefore", path = "reminders.warnBefore", why = WhyRemindersOff,
        tip = "How long before its end a buff gets a line: 10 to 600 seconds. For a short buff never earlier than a tenth of "
            .. "its length: 18 seconds for one of 3 minutes."
    })
    Check(card, {
        name = "RemindersShowIcon", path = "reminders.showIcon", why = WhyRemindersOff,
        tip = "The icon of the spell at the left of each line."
    })
    Check(card, {
        name = "RemindersWithBars", path = "reminders.withBars", why = WhyRemindersOff,
        tip = "The lines stand under the timer bars and move with them in Edit Mode. Switched off, they have a place and "
            .. "a highlight of their own there."
    })
    RowButton(card, 16, {
        name = "ResetRemindersPosition", label = "Reset position", width = 130,
        OnClick = function()
            Ask("Move the reminders back under the timer bars?", ns.ResetRemindersPosition)
        end,
        why = function(db)
            return WhyRemindersOff(db)
                or db.reminders.withBars and "Not used while \"Move with the timer bars\" is checked." or nil
        end,
        tip = "Moves the reminders back under the timer bars, after you confirm it. For lines that do not move with the "
            .. "bars. The place is one for all characters."
    })
    card.y = card.y - VALUE_ROW
    for _, kind in ipairs(ns.REMINDER_KINDS) do
        BuildTextGroup(card, REMINDERS, kind.key, kind.name)
    end
    RowButton(card, 16, {
        name = "ResetReminders", label = "Reset to default", width = 150, why = WhyRemindersCardOff,
        OnClick = function()
            ns.settings:AskReset(ns.REMINDERS_PART)
        end,
        tip = "Resets the settings of this card only, after you confirm it."
    })
    card.y = card.y - VALUE_ROW
    EndCard(card)
end

-- The control of each kind of option
local OPTION_ROWS = { boolean = Check, choice = DropdownRow, number = NumberRow }

-- Which reminders of a class show, each with its options under it and those they share above them, for a class that has
-- some
local function BuildClassReminders(tab, class)
    local entries = ns.RemindersOfClass(class)
    if #entries == 0 then
        return
    end
    local card = Card(tab, "Reminders")
    local function WhyNoReminders(db)
        return WhyOff(db) or not db.reminders.enabled and "Needs \"Enable reminders\" on the General tab." or nil
    end
    local function OptionRow(option, indent, Why)
        OPTION_ROWS[option.kind](card, {
            name = "ReminderOption" .. option.key, path = "reminders.options." .. option.key, tip = option.note,
            indent = indent, why = Why
        })
    end
    -- the options several of the reminders go by
    for _, option in ipairs(ns.ClassReminderOptions(class)) do
        OptionRow(option, nil, function(db)
            local names = {}
            for _, entry in ipairs(entries) do
                if ns.UsesReminderOption(entry, option.key) then
                    if db.reminders.show[entry.key] then
                        return WhyNoReminders(db)
                    end
                    names[#names + 1] = "\"" .. entry.name .. "\""
                end
            end
            return WhyNoReminders(db)
                or (#names > 1 and "Needs one of these: " or "Needs ") .. table_concat(names, ", ") .. "."
        end)
    end
    for _, entry in ipairs(entries) do
        local middle = card.y - CHECK_SIZE / 2
        -- a spell not learned yet greys nothing: the tab is for the other characters of the class too
        local checkbox = Check(card, {
            name = "Reminder" .. entry.key, path = "reminders.show." .. entry.key, tip = entry.note,
            why = function(db)
                return WhyNoReminders(db) or ns.WhyReminderUnused(entry, db.reminders.options)
            end,
            GetNote = function()
                return ns.settings:IsUsedShown() and ns.GetUnlearnedReminder(entry) or nil
            end
        })
        UnlearnedLine(card, CHECK_SIZE + checkbox.Text:GetStringWidth() + UNLEARNED_GAP, middle, function()
            return ns.GetUnlearnedReminder(entry)
        end)
        for _, option in ipairs(entry.options or {}) do
            OptionRow(option, INDENT, function(db)
                return WhyNoReminders(db)
                    or not db.reminders.show[entry.key] and string_format("Needs \"%s\".", entry.name)
                    or option.WhyUnused and option.WhyUnused(db.reminders.options) or nil
            end)
        end
    end
    EndCard(card)
end

--------------------------------------------------------------------------------
-- The tab General
--------------------------------------------------------------------------------

-- True if a spell of the player's class has its bar on
local function HasBar(db)
    for _, entry in ipairs(ns.classSpells) do
        if db.spells[entry.key].enabled then
            return true
        end
    end
    return false
end

local function BuildGeneral(tab)
    local bars = Card(tab, "Bars")
    Check(bars, {
        name = "Enabled", path = "enabled", tip = "Switches the whole AddOn on or off, like /fst on and /fst off.",
        why = function() return nil end
    })
    NumberRow(bars, { name = "Width", path = "width", tip = "The width of a bar in pixels." })
    NumberRow(bars, { name = "Height", path = "height", tip = "The height of a bar in pixels. A low bar has no texts." })
    Check(bars, { name = "ShowIcon", path = "showIcon", tip = "The spell's icon at the left end of its bar." })
    NumberRow(bars, { name = "WarnUnder", path = "warnUnder", tip = "A bar with less time left than this shows in the "
        .. "warning color, on every class: 1 to 30 seconds, 0 for never." })
    ColorRow(bars, {
        name = "WarnColor", path = "warnColor", opacityPath = "warnOpacity",
        tip = "The color of a bar that is about to end, and its opacity: at 0% only its texts and icon are left.",
        why = function(db)
            return WhyOff(db) or db.warnUnder == 0 and "Not used while \"Warning color under\" is 0." or nil
        end
    })
    EndCard(bars)

    local position = Card(tab, "Position")
    local line = RowLabel(position, "Open Edit Mode (Esc -> Edit Mode) and drag the highlighted bars.",
        position.y - LINE_ROW / 2)
    AddControl({ Show = function() end, Enable = function(on) line:SetFontObject(on and FONT or FONT_OFF) end })
    position.y = position.y - LINE_ROW
    RowButton(position, 16, {
        name = "ResetPosition", label = "Reset position", width = 130,
        OnClick = function()
            Ask("Move the bars back to their first place?", ns.ResetPosition)
        end,
        tip = "Moves the bars back to their first place, below the middle of the screen, after you confirm it. The "
            .. "Unsealed Wrath text and the reminders go with them while they move with the bars. The place is one for "
            .. "all characters."
    })
    RowButton(position, 156, {
        name = "Test", label = "Test", width = 130, OnClick = ns.StartTest,
        tip = "Shows sample bars of your class's spells and a sample line of each kind of reminder, like /fst test.",
        why = function(db)
            return ns.GetUntrackedClassLine()
                or not ns.settings:IsUsedShown() and "Only for the settings your character uses now."
                or WhyOff(db) or not HasBar(db) and not ns.AreRemindersOn(db)
                    and "Every bar and reminder of your class is switched off." or nil
        end
    })
    position.y = position.y - VALUE_ROW
    EndCard(position)
    BuildReminders(tab)
end

--------------------------------------------------------------------------------
-- The Unsealed Wrath card
--------------------------------------------------------------------------------

-- The text of a sample with this many swings left; target: how many stacks the helper collects
local function SampleSwing(target, swings, secondsLeft)
    local stacks = math_max(0, target - swings)
    local text, _, timeLeft = ns.DescribeSealStep({ action = "stack", stacks = stacks, target = target, swings = swings,
        secondsLeft = stacks > 0 and secondsLeft or nil })
    return text .. timeLeft
end

-- What the samples of the three kinds of text say, and the seal of their icon
local SAMPLES = {
    cast = { Text = function() return "Cast Seal of Command" end, seal = "command" },
    swing = { Text = function(target) return SampleSwing(target, 2, 12) end, seal = "righteousness" },
    last = { Text = function(target) return SampleSwing(target, 1, 9) end, seal = "righteousness" }
}

-- Why the player's character cannot use the helper; for other characters' settings nobody knows
local function GetProblem()
    return ns.settings:IsUsedShown() and ns.GetSealHelperProblem() or nil
end

-- Why the card's switch is greyed, nil where the card does something
local function WhyCardOff(db)
    return WhyOff(db) or GetProblem()
end

-- Why the card's settings are greyed, nil while the helper is on
local function WhyHelperOff(db)
    return WhyCardOff(db) or not db.unsealedWrath and "Needs \"Enable Unsealed Wrath swing timer\"." or nil
end

local HELPER = {
    path = "wrathHelper.", names = "", Why = WhyHelperOff,
    Get = function(db) return db.wrathHelper end,
    Sample = function(db, kind)
        local seal = ns.CYCLE_SEALS[SAMPLES[kind].seal]
        return SAMPLES[kind].Text(ns.SwitchAt(db.wrathHelper)), db.wrathHelper.showIcon
            and { texture = ns.GetSpellIcon(seal.spellIDs[1], seal), isCast = kind == "cast",
                size = ns.SealIconSize(db.height, db.wrathHelper[kind].size) } or nil
    end,
    sizeTip = "The seal's icon is never smaller than the text.",
    conditions = {
        always = "The text shows all the time, in and out of combat. The conditions below are not used then.",
        inCombat = "The text shows while you are in combat.",
        afterCombat = "The text stays for some seconds after combat ends, so it does not come and go while you move from "
            .. "one enemy to the next.",
        afterCombatSeconds = "How long the text stays after combat ends: 5 to 120 seconds.",
        stacksLeft = "After a fight, while Echo stacks are left: the next step for them and how long they still last, "
            .. "until they run out.",
        inGroup = "The text shows while you are in a party or raid, also out of combat. A battleground's team does not "
            .. "count.",
        inGroupSeconds = "A group counts only after you have been in it this long, so a layer swap or another group of a "
            .. "few seconds does not switch the text on. 0: at once.",
        inDungeon = "The text shows inside a dungeon or raid, also between pulls.",
        inBattleground = "The text shows inside a battleground, also out of combat.",
        enemyTargeted = "The text shows while your target is a living enemy you can attack, also out of combat.",
        hideMounted = "Out of combat the text is hidden while you are mounted.",
        hideResting = "Out of combat the text is hidden while you rest in a city or an inn."
    },
    noCondition = "No condition is checked: the text never shows."
}

-- Why a setting of the fixed mode is greyed; used: what the dynamic mode does in its place
local function WhyFixedOff(db, used)
    return WhyHelperOff(db) or db.wrathHelper.dynamic
        and "Not used while \"Enable dynamic seal switching\" is checked: " .. used or nil
end

-- Why "Prefer Seal of Wisdom when out of mana" is greyed; for other characters' settings nobody knows
local function WhyWisdomOff(db)
    return WhyHelperOff(db) or ns.settings:IsUsedShown() and ns.GetSealOfWisdomProblem() or nil
end

-- Why its two limits are
local function WhyManaOff(db)
    return WhyWisdomOff(db)
        or not db.wrathHelper.wisdom and "Needs \"Prefer Seal of Wisdom when out of mana\"." or nil
end

-- The same for "Prefer Seal of Light at low health" and its limits
local function WhyLightOff(db)
    return WhyHelperOff(db) or ns.settings:IsUsedShown() and ns.GetSealOfLightProblem() or nil
end

local function WhyHealthOff(db)
    return WhyLightOff(db)
        or not db.wrathHelper.light and "Needs \"Prefer Seal of Light at low health\"." or nil
end

-- What a limit is in the player's own mana
local function ManaNote(isBack)
    return function()
        return ns.settings:IsUsedShown() and ns.DescribeManaLimit(isBack) or nil
    end
end

local function BuildSealHelper(tab)
    local card = Card(tab, "Unsealed Wrath")
    PurposeLine(card, "Your next step in the seal cycle, above the place of the seal bar.", GetProblem)
    Check(card, {
        name = "UnsealedWrath", path = "unsealedWrath", why = WhyCardOff,
        tip = "In a fight: which seal to cast, and when to keep hitting. It uses only seals you have learned. Which two is "
            .. "up to \"Enable dynamic seal switching\" below."
    })
    Check(card, {
        name = "Dynamic", path = "wrathHelper.dynamic", why = WhyHelperOff,
        tip = "Checked: of Seal of Righteousness and Seal of Command you stack the one that did more damage with your "
            .. "weapon, always to 3 stacks, and release with the other. The seal meter compares them in the fights you "
            .. "fight alone, so \"Seal meter\" has to be checked. Until it has seen enough hits of both, your weapon's speed "
            .. "chooses. The chat tells you when the choice changes.\n\nUnchecked: your weapon's speed always chooses, and "
            .. "the two settings below count."
    })
    DropdownRow(card, {
        name = "SwitchAt", path = "wrathHelper.switchAt",
        why = function(db)
            return WhyFixedOff(db, "it always collects 3 stacks.")
        end,
        tip = "How many Echo stacks to collect before the text tells you to cast the other seal, with every weapon."
    })
    DropdownRow(card, {
        name = "WrongSeal", path = "wrathHelper.wrongSeal",
        tip = "When you have Echo stacks and another seal than the one you stack is up. Release: the text says \"Hit to "
            .. "release\", and your next hit uses the stacks. Cast the stacking seal again: the text sends you back to "
            .. "stacking; the stacks are kept only if the cast comes before your next hit.",
        why = function(db)
            return WhyFixedOff(db, "with another seal up, your next hit releases from 1 stack on.")
                or db.wrathHelper.switchAt == 1
                and "Not used with \"Switch seals at\" on 1 stack: every landed hit is a release there." or nil
        end,
        Get = function() return ns.WrongSealChoice(Shown().wrathHelper) end,
        Choices = function() return ns.WrongSealChoices(Shown().wrathHelper.switchAt) end
    })
    Check(card, {
        name = "Wisdom", path = "wrathHelper.wisdom", why = WhyWisdomOff,
        tip = "In a fight, while your mana is low: where the text would name the next damage seal it says \"Cast Seal of "
            .. "Wisdom\", and while that is up \"Keep hitting for mana\". A seal you have already cast is finished first, "
            .. "and stacks that are left are released. Without enough mana for Seal of Wisdom the text goes on as usual."
    })
    NumberRow(card, {
        name = "WisdomUnder", path = "wrathHelper.wisdomUnder", why = WhyManaOff, GetNote = ManaNote(false), indent = 20,
        tip = "Your mana is low below this part of your maximum. It counts a little earlier where your mana would not be "
            .. "enough for one more damage seal and Seal of Wisdom after it."
    })
    NumberRow(card, {
        name = "WisdomBack", path = "wrathHelper.wisdomBack", why = WhyManaOff, GetNote = ManaNote(true), indent = 20,
        tip = "Once your mana was low, the text names damage seals again from this part of your maximum on. It is always "
            .. "above \"Below this much mana\", so the text does not jump back and forth.",
        Get = function() return ns.ManaBack(Shown().wrathHelper) end
    })
    Check(card, {
        name = "ConsumeWisdom", path = "wrathHelper.consumeWisdom", why = WhyManaOff, indent = 20,
        tip = "With 3 Echo stacks of Seal of Wisdom the text tells you to cast another seal, whose first hit releases them, "
            .. "also while your mana is still low. After that seal's stacks it is Seal of Wisdom's turn again. Without "
            .. "enough mana for the other seal it stays at \"Keep hitting for mana\".\n\nUnchecked: you keep Seal of Wisdom "
            .. "until your mana is back."
    })
    Check(card, {
        name = "Light", path = "wrathHelper.light", why = WhyLightOff,
        tip = "In a fight, while your health is low: where the text would name the next damage seal it says \"Cast Seal of "
            .. "Light\", and while that is up \"Keep hitting for health\". A seal you have already cast is finished first, "
            .. "and stacks that are left are released. With little mana too it comes before Seal of Wisdom. Without enough "
            .. "mana for Seal of Light the text goes on as usual."
    })
    NumberRow(card, {
        name = "LightUnder", path = "wrathHelper.lightUnder", why = WhyHealthOff, indent = 20,
        tip = "Your health is low below this part of your maximum. Seal of Light heals you little by little as you hit, so "
            .. "leave it some time to work."
    })
    NumberRow(card, {
        name = "LightBack", path = "wrathHelper.lightBack", why = WhyHealthOff, indent = 20,
        tip = "While Seal of Light is up, the text names damage seals again from this part of your maximum on. It is always "
            .. "above \"Below this much health\", so the text does not jump back and forth.",
        Get = function() return ns.HealthBack(Shown().wrathHelper) end
    })
    Check(card, {
        name = "ConsumeLight", path = "wrathHelper.consumeLight", why = WhyHealthOff, indent = 20,
        tip = "With 3 Echo stacks of Seal of Light the text tells you to cast another seal, whose first hit releases them, "
            .. "also while your health is still low. After that seal's stacks it is Seal of Light's turn again. Without "
            .. "enough mana for the other seal it stays at \"Keep hitting for health\".\n\nUnchecked: you keep Seal of Light "
            .. "until your health is back."
    })
    BuildConditions(card, HELPER)
    Check(card, {
        name = "SealIcon", path = "wrathHelper.showIcon", why = WhyHelperOff,
        tip = "The icon of the seal at the left of the text. Its edge is green when it is time to cast."
    })
    Check(card, {
        name = "WithBar", path = "wrathHelper.withBar", why = WhyHelperOff,
        tip = "The text stands above the seal bar and moves with it in Edit Mode. Switched off, it has a place and a "
            .. "highlight of its own there."
    })
    RowButton(card, 16, {
        name = "ResetTextPosition", label = "Reset position", width = 130,
        OnClick = function()
            Ask("Move the Unsealed Wrath text back above the seal bar?", ns.ResetSealHelperPosition)
        end,
        why = function(db)
            return WhyHelperOff(db)
                or db.wrathHelper.withBar and "Not used while \"Move with the seal bar\" is checked." or nil
        end,
        tip = "Moves the text back above the seal bar, after you confirm it. For a text that does not move with the bar. "
            .. "The place is one for all characters."
    })
    card.y = card.y - VALUE_ROW
    Check(card, {
        name = "SealMeter", path = "wrathHelper.meter", why = WhyHelperOff,
        tip = "Records each fight on this character: your swings with each seal, the copies they released, and after the "
            .. "fight the game's damage total of each spell. /fst seals prints what each seal does with your weapon. "
            .. "Dynamic seal switching needs it."
    })
    for _, kind in ipairs(ns.TEXT_KINDS) do
        BuildTextGroup(card, HELPER, kind.key, kind.name)
    end
    RowButton(card, 16, {
        name = "ResetUnsealedWrath", label = "Reset to default", width = 150, why = WhyCardOff,
        OnClick = function()
            ns.settings:AskReset(ns.SEAL_HELPER_PART)
        end,
        tip = "Resets the settings of this card only, after you confirm it."
    })
    card.y = card.y - VALUE_ROW
    EndCard(card)
end

--------------------------------------------------------------------------------
-- The classes' tabs
--------------------------------------------------------------------------------

-- What the Shaman's four totem bars share, under their cards
local function BuildTotems(tab)
    local card = Card(tab, "Totems")
    Check(card, {
        name = "ShortTotems", path = "shortTotems",
        tip = "Only Searing, Magma, Earthbind, Stoneclaw, Mana Tide and Grounding Totem have a bar. Switched off, every "
            .. "totem has one, also those that stand for 5 minutes.",
        why = function(db)
            if WhyOff(db) then
                return WhyOff(db)
            end
            for _, entry in ipairs(ns.SPELLS) do
                if entry.track == "totem" and db.spells[entry.key].enabled then
                    return nil
                end
            end
            return "Needs the bar of a totem."
        end
    })
    EndCard(card)
end

-- The card between a class's bars and its reminders, for what several of its bars share
local BAR_CARDS = { SHAMAN = BuildTotems }
-- The card under a class's bars and reminders
local CLASS_CARDS = { PALADIN = BuildSealHelper }

-- A class: a card per spell of Spells.lua, what they share, its reminders, then the class's own card
local function BuildClass(tab, class)
    for _, entry in ipairs(ns.SpellsOfClass(ns.SPELLS, class)) do
        local path = "spells." .. entry.key
        local card = Card(tab, entry.name)
        -- right of the checkbox, so a character that knows the spell sees no empty row
        UnlearnedLine(card, UNLEARNED_X, card.y - CHECK_ROW / 2, function()
            return ns.GetUnlearnedLine(entry)
        end)
        Check(card, { name = entry.key, path = path .. ".enabled", tip = entry.note })
        ColorRow(card, {
            name = entry.key .. "Color", path = path .. ".color", opacityPath = path .. ".opacity",
            tip = "The color of the bar and its opacity: at 0% only its texts and icon are left.",
            why = function(db)
                return WhyOff(db) or not db.spells[entry.key].enabled
                    and string_format("Needs \"%s\".", ns.settings:GetEntry(path .. ".enabled").label) or nil
            end
        })
        EndCard(card)
    end
    if BAR_CARDS[class] then
        BAR_CARDS[class](tab)
    end
    BuildClassReminders(tab, class)
    if CLASS_CARDS[class] then
        CLASS_CARDS[class](tab)
    end
end

-- The tabs: General, then every class of Spells.lua in its order, then those that have only reminders
local function ListTabs()
    local list = { { name = "General", build = BuildGeneral } }
    for _, class in ipairs(ns.TrackedClasses(ns.SPELLS, ns.REMINDERS)) do
        list[#list + 1] = {
            name = ns.ClassLabel(class),
            build = function(tab) BuildClass(tab, class) end
        }
    end
    return list
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------

-- Put the shown settings into every control and grey those that do not count now
local function Refresh()
    if Cards.refreshing then
        return
    end
    local db = Shown()
    Cards.refreshing = true
    for _, control in ipairs(controls) do
        control.Show()
        control.Enable((control.why or WhyOff)(db) == nil)
    end
    Cards.refreshing = false
end

-- Once more a frame after the page or a tab shows: a box filled before it has its size may show nothing
local function RefreshLater()
    Refresh()
    C_Timer.After(0, Refresh)
end

-- A spell learned or lost while the page is open, read again once the client's answer has settled
local function OnSpellsChanged()
    if page:IsVisible() then
        Refresh()
        C_Timer.After(ns.SPELLS_AGAIN, Refresh)
    end
end

local function ShowTab(index)
    currentTab = index
    for i, tab in ipairs(tabs) do
        tab.scroll:SetShown(i == index)
    end
    if PanelTemplates_SetTab then
        PanelTemplates_SetTab(page, index)
    end
    RefreshLater()
end

-- A tab: its button (Blizzard's top tabs, the macro window's) and its own scroll frame under the header
local function CreateTab(header, index, def)
    local button = CreateFrame("Button", NAME .. "Tab" .. index, page, "PanelTopTabButtonTemplate")
    -- the template puts the button into page.Tabs itself (parentArray)
    if type(page.Tabs) ~= "table" then
        page.Tabs = {}
    end
    if page.Tabs[#page.Tabs] ~= button then
        page.Tabs[#page.Tabs + 1] = button
    end
    button:SetID(index)
    button:SetText(def.name)
    button:SetScript("OnClick", function()
        if PlaySound and SOUNDKIT then
            PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
        end
        ShowTab(index)
    end)
    if index == 1 then
        button:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 14, -TABS_TOP)
    end

    local scroll, content = ns.settings:CreateBody(page, NAME .. "Scroll" .. index, CONTENT_TOP)
    local tab = { button = button, scroll = scroll, content = content, y = -12 }
    tabs[index] = tab
    def.build(tab)
    -- up to the last card: the gap under it would bring a scroll bar that is not needed
    content:SetHeight(math_ceil(-tab.y - CARD_GAP))
end

-- Fill the page; called at login, when the saved settings are loaded and the player's class is known
function ns.BuildSettingsPanel()
    if not page or #tabs > 0 then
        return
    end
    -- the controls get their values while they are made, which must not change settings
    Cards.refreshing = true
    local header = ns.settings:BuildHeader(page, NAME)
    local list = ListTabs()
    for index, def in ipairs(list) do
        CreateTab(header, index, def)
    end
    if PanelTemplates_SetNumTabs then
        PanelTemplates_SetNumTabs(page, #list)
    end
    -- a thin line under the tabs, where the selected one joins the page
    local line = page:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.4, 0.4, 0.4, 0.8)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 12, 2 - CONTENT_TOP)
    line:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", -12, 2 - CONTENT_TOP)
    Cards.refreshing = false
    ShowTab(currentTab)
end

-- Create the page and register it under "Jim's Forever AddOns"
local function RegisterSettingsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end

    page = CreateFrame("Frame", "ForeverSpellTimersSettingsPanel")
    -- read by the tabs' template (PanelTabButtonMixin:OnShow)
    page.minTabWidth = MIN_TAB_WIDTH

    -- optional Settings callbacks: refresh when shown, the game's own "Defaults" of all settings
    page.OnRefresh = Refresh
    page.OnDefault = function() ns.settings:OnGameDefaults() end
    page:SetScript("OnShow", RefreshLater)
    page:RegisterEvent("SPELLS_CHANGED")
    page:SetScript("OnEvent", OnSpellsChanged)

    local parentPanel = EnsureForeverAddOnsCategory()
    category = Settings.RegisterCanvasLayoutSubcategory(parentPanel.foreverCategory, page, CHILD_CATEGORY_NAME)
    AddOverviewEntry(parentPanel, category)

    ns.RefreshSettingsPanel = Refresh
end

RegisterSettingsPanel()
