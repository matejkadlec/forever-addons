local _, ns = ...

-- What a fight lets an AddOn read (FRV-840), for a release of the Unsealed Wrath helper that would follow the target's
-- health: the block of /fst debug that says "plain" or "secret" for each value, and /fst debug health <number>, a pair
-- of texts that the client itself switches by the target's health, which AddOn code can never compare.
-- Nothing here runs or is created before one of the two is typed

local print = print
local ipairs = ipairs
local pcall = pcall
local tonumber = tonumber
local tostring = tostring
local type = type
local math_floor = math.floor
local select = select
local string_format = string.format
local table_concat = table.concat
local CreateFrame = CreateFrame
local UnitClass = UnitClass

local IsSecret = ns.IsSecret

--------------------------------------------------------------------------------
-- Plain or secret (/fst debug)
--------------------------------------------------------------------------------

local JUDGEMENT = 20271
-- The Paladin's Holy Strike, the highest rank first (client tables, build 1.60.1.71427)
local HOLY_STRIKE_RANKS = { 10333, 10332, 5569, 2495, 680, 1866, 678, 679 }
local HOLY_SCHOOL = 2 -- of GetSpellBonusDamage
local RESTRICTIONS = { "Combat", "Encounter", "Map" }

-- "plain" or "secret" for the first value a call gives, and the value itself only while it is plain
local function Ask(read, ...)
    if not read then
        return "not in this client"
    end
    local ok, value = pcall(read, ...)
    if not ok then
        return "refused"
    elseif IsSecret(value) then
        return "secret"
    elseif value == nil then
        return "no answer"
    end
    return "plain", value
end

-- "yes" or "no" for a call that answers a question
local function AskYesNo(read, ...)
    local state, value = Ask(read, ...)
    if state ~= "plain" then
        return state
    end
    return value and "yes" or "no"
end

-- Whether a spell's cooldown can be seen: what the client says about it, and the field that is never secret by its
-- documentation
local function DescribeCooldown(spellID)
    local state, info = Ask(C_Spell and C_Spell.GetSpellCooldown, spellID)
    if state == "plain" then
        state = Ask(function() return info.isActive end)
    end
    return string_format("isActive %s; the client calls the cooldown secret: %s", state,
        AskYesNo(C_Secrets and C_Secrets.ShouldSpellCooldownBeSecret, spellID))
end

-- The highest rank of Holy Strike that the player knows, nil without one
local function GetHolyStrike()
    for _, spellID in ipairs(HOLY_STRIKE_RANKS) do
        if AskYesNo(C_SpellBook and C_SpellBook.IsSpellKnown, spellID) == "yes" then
            return spellID
        end
    end
    return nil
end

-- The restriction states that are active now
local function DescribeRestrictions()
    local active = {}
    for _, name in ipairs(RESTRICTIONS) do
        local restriction = Enum and Enum.AddOnRestrictionType and Enum.AddOnRestrictionType[name]
        if restriction and AskYesNo(C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive, restriction)
            == "yes" then
            active[#active + 1] = name
        end
    end
    return #active > 0 and table_concat(active, ", ") or "none"
end

-- Print what the client lets the helper read right now, a Paladin's part of /fst debug
function ns.PrintFightReads()
    if select(2, UnitClass("player")) ~= "PALADIN" then
        return
    end
    local function Print(label, value)
        print(ns.FormatMessage(ns.ADDON_PREFIX, label, value))
    end
    Print("Restrictions active now:", DescribeRestrictions())
    if AskYesNo(UnitExists, "target") == "yes" then
        local state, maximum = Ask(UnitHealthMax, "target")
        Print("Target:", string_format("health %s; maximum health %s%s; the client calls the maximum secret: %s",
            (Ask(UnitHealth, "target")), state, maximum and " (" .. tostring(maximum) .. ")" or "",
            AskYesNo(C_Secrets and C_Secrets.ShouldUnitHealthMaxBeSecret, "target")))
    else
        Print("Target:", "none, target a mob to see what its health tells")
    end
    Print("Your stats:", string_format(
        "attack power %s; weapon damage %s; Holy spell power %s; crit chance %s; the client calls them secret: %s",
        (Ask(UnitAttackPower, "player")), (Ask(UnitDamage, "player")), (Ask(GetSpellBonusDamage, HOLY_SCHOOL)),
        (Ask(GetCritChance)), AskYesNo(C_Secrets and C_Secrets.ShouldUnitStatsBeSecret)))
    Print(string_format("Judgement (%d):", JUDGEMENT), DescribeCooldown(JUDGEMENT))
    local holyStrike = GetHolyStrike()
    Print(holyStrike and string_format("Holy Strike (%d):", holyStrike) or "Holy Strike:",
        holyStrike and DescribeCooldown(holyStrike) or "no rank known")
end

--------------------------------------------------------------------------------
-- Two texts that the client switches by the target's health (/fst debug health <number>)
--------------------------------------------------------------------------------

local GAP = 4 -- between the helper's place and the texts
local ROW_HEIGHT = 20
local LABEL_WIDTH = 80
local PAIR_WIDTH = 180
local MAX_NUMBER = 1e9
local UNIT_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH" }
local EVENTS = { "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_ENABLED" }

local panel = nil -- the texts' frame, created by the first test
-- The running test, nil without one: { number, maximum (the target's maximum health, the last one that was plain),
-- curveMaximum (the one its curves were made for), under and over (the curves), failed = { [row] = true } }
local test = nil

-- One of the two texts: "under" in red, "over" in white
local function CreateText(parent, anchor, isUnder)
    local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("LEFT", anchor, "LEFT", 4, 0)
    if isUnder then
        text:SetTextColor(1, 0.3, 0.3)
    end
    return text
end

-- One row: its label and what stands there instead of the pair when the pair cannot be shown
local function CreateRow(index, label, pair)
    local y = -(index - 1) * ROW_HEIGHT
    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y)
    title:SetHeight(ROW_HEIGHT)
    title:SetText(label)
    pair:SetSize(PAIR_WIDTH, ROW_HEIGHT)
    pair:SetPoint("TOPLEFT", panel, "TOPLEFT", LABEL_WIDTH, y)
    local note = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    note:SetPoint("LEFT", pair, "LEFT", 4, 0)
    return { label = label, pair = pair, note = note }
end

-- A text that only shows where its clip frame is: the text keeps its place on the bar while the clip frame moves
local function CreateClippedText(bar, isUnder)
    local clip = CreateFrame("Frame", nil, bar)
    clip:SetClipsChildren(true)
    local holder = CreateFrame("Frame", nil, clip)
    holder:SetAllPoints(bar)
    return clip, CreateText(holder, bar, isUnder)
end

-- Show a row's pair, or a note in its place
local function SetNote(row, note)
    row.note:SetText(note or "")
    row.pair:SetShown(note == nil)
end

-- Two step curves over the share of the target's health: the alpha of "under" below the number, of "over" from it up
local function CreateCurves(share)
    local function Step(below, above)
        local curve = C_CurveUtil.CreateColorCurve()
        curve:SetType(Enum.LuaCurveType.Step)
        curve:AddPoint(0, CreateColor(1, 1, 1, below))
        curve:AddPoint(share, CreateColor(1, 1, 1, above))
        return curve
    end
    return Step(1, 0), Step(0, 1)
end

-- By share: the client looks the target's health up in the curves and the texts take the alpha it finds, unread
local function UpdateByShare(row)
    local state, maximum = Ask(UnitHealthMax, "target")
    if type(maximum) == "number" and maximum > 0 then
        test.maximum = maximum
    end
    if not test.maximum then
        SetNote(row, "maximum health is " .. (state == "plain" and "0" or state))
        return
    end
    if test.curveMaximum ~= test.maximum then
        test.under, test.over = CreateCurves(test.number / test.maximum)
        test.curveMaximum = test.maximum
    end
    local _, _, _, underAlpha = UnitHealthPercent("target", true, test.under):GetRGBA()
    local _, _, _, overAlpha = UnitHealthPercent("target", true, test.over):GetRGBA()
    row.under:SetAlpha(underAlpha)
    row.over:SetAlpha(overAlpha)
    SetNote(row, nil)
end

-- By number: a bar that is full from the number up and empty below it; its fill uncovers one text, the rest the other
local function UpdateByNumber(row)
    row.pair:SetMinMaxValues(test.number - 1, test.number)
    row.pair:SetValue(UnitHealth("target"))
    SetNote(row, nil)
end

-- Create the two rows
local function CreatePanel()
    panel = CreateFrame("Frame", "ForeverSpellTimersHealthTest", UIParent)
    panel:SetFrameStrata("MEDIUM")
    panel:SetSize(LABEL_WIDTH + PAIR_WIDTH, ROW_HEIGHT * 2)
    panel:SetClampedToScreen(true)
    panel:Hide()

    local share = CreateRow(1, "By share:", CreateFrame("Frame", nil, panel))
    share.under, share.over = CreateText(share.pair, share.pair, true), CreateText(share.pair, share.pair, false)
    share.Update = UpdateByShare

    local bar = CreateFrame("StatusBar", nil, panel)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    -- the faint fill shows whether the bar itself switches, also when the texts do not
    bar:SetStatusBarColor(1, 1, 1, 0.2)
    local number = CreateRow(2, "By number:", bar)
    local fill = bar:GetStatusBarTexture()
    local overClip, underClip
    overClip, number.over = CreateClippedText(bar, false)
    overClip:SetPoint("TOPLEFT", fill, "TOPLEFT")
    overClip:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
    underClip, number.under = CreateClippedText(bar, true)
    underClip:SetPoint("TOPLEFT", fill, "TOPRIGHT")
    underClip:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT")
    number.Update = UpdateByNumber

    panel.rows = { share, number }
end

-- Let the client draw both pairs again; a way that it refuses says so and is not tried again in this test
local function UpdateTest()
    for _, row in ipairs(panel.rows) do
        if not test.failed[row] then
            local ok, problem = pcall(row.Update, row)
            if not ok then
                test.failed[row] = true
                SetNote(row, "refused, see the chat")
                print(ns.FormatErrorMessage(ns.ADDON_PREFIX, string_format("switch the texts (%s %s)", row.label,
                    tostring(problem))))
            end
        end
    end
end

-- Keep the texts above the helper, which comes and goes, or at its place while it is hidden
local function PlacePanel()
    local offset = GAP + ns.GetSealHelperHeight()
    if panel.offset ~= offset then
        panel.offset = offset
        panel:ClearAllPoints()
        panel:SetPoint("BOTTOM", ns.container, "TOP", 0, offset)
    end
end

-- End the test and say why
local function StopTest(reason)
    test = nil
    panel:UnregisterAllEvents()
    panel:Hide()
    print(ns.FormatMessage(ns.ADDON_PREFIX, "Health test off:", reason))
end

local function OnEvent(_, event)
    if event == "PLAYER_REGEN_ENABLED" then
        StopTest("the fight is over")
    elseif event == "PLAYER_TARGET_CHANGED" then
        if not UnitExists("target") then
            StopTest("you have no target")
            return
        end
        -- another target, another maximum health
        test.maximum = nil
        UpdateTest()
    else
        UpdateTest()
    end
end

-- Show the pair for a health number, or end it (/fst debug health <number> or off)
function ns.SetHealthTest(text)
    if text == "off" then
        if test then
            StopTest("switched off")
        else
            print(ns.FormatMessage(ns.ADDON_PREFIX, "No health test is running."))
        end
        return
    end
    local number = tonumber(text)
    if not number or not (number >= 1 and number <= MAX_NUMBER) then
        print(ns.FormatErrorMessage(ns.ADDON_PREFIX, string_format(
            "execute command. Invalid value '%s' for 'debug health' (expected a number from 1 or off)", text)))
        return
    end
    if not UnitExists("target") then
        print(ns.FormatErrorMessage(ns.ADDON_PREFIX, "start the health test. Target a mob first"))
        return
    end
    number = math_floor(number)
    if not panel then
        CreatePanel()
        panel:SetScript("OnEvent", OnEvent)
        panel:SetScript("OnUpdate", PlacePanel)
    end
    -- a new number for the same target keeps the maximum health that was read before the pull
    test = { number = number, maximum = test and test.maximum, failed = {} }
    for _, row in ipairs(panel.rows) do
        row.under:SetText("under " .. number)
        row.over:SetText("over " .. number)
    end
    for _, event in ipairs(UNIT_EVENTS) do
        panel:RegisterUnitEvent(event, "target")
    end
    for _, event in ipairs(EVENTS) do
        panel:RegisterEvent(event)
    end
    PlacePanel()
    panel:Show()
    print(ns.FormatMessage(ns.ADDON_PREFIX, "Health test on:", string_format(
        "\"under %d\" or \"over %d\" by the target's health, until the fight ends, the target is gone or /fst debug health off",
        number, number)))
    UpdateTest()
end
