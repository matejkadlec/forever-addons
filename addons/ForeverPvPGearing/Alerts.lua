local _, ns = ...

-- The alerts (FRV-682): the aim can be bought (a chat line, a short text on the screen, a sound), Honor, the Tarnished
-- Undermine Reals or a mark nearly full, the week's cap of Rank Points reached, an open Field of Honor week at login, and
-- what is left for the aim after a battleground. Which are due is decided in Advice.lua (ns.DueAlerts). In a
-- battleground and in a fight there is only the chat line: the text and the sound come after it.

local L = ns.L
local COLOR = ns.COLOR

local ipairs = ipairs
local pairs = pairs
local type = type
local pcall = pcall
local string_format = string.format
local CreateFrame = CreateFrame

-- The text on the screen: how long it stays and fades, seconds, and its place above the middle, of the screen's height
local TEXT_SHOW, TEXT_FADE = 6, 1.5
local TEXT_PLACE = 0.2
local TEXT_WIDTH = 700

-- What this login was told already (ns.DueAlerts)
local session = {}
-- The aim whose text and sound wait for the end of a fight or battleground (ns.StepKey)
local waiting

local function IsBusy()
    return InCombatLockdown() or ns.InBattleground()
end

--------------------------------------------------------------------------------
-- The text on the screen and the sound
--------------------------------------------------------------------------------

local box

local function CreateBox()
    box = CreateFrame("Frame", "ForeverPvPGearingAlert", UIParent)
    box:SetSize(TEXT_WIDTH, 60)
    box:SetPoint("CENTER", UIParent, "CENTER", 0, UIParent:GetHeight() * TEXT_PLACE)
    box:SetFrameStrata("HIGH")
    box:EnableMouse(false)
    box.text = box:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    box.text:SetPoint("CENTER")
    box.text:SetWidth(TEXT_WIDTH)
    box:SetScript("OnUpdate", function(self, elapsed)
        self.left = self.left - elapsed
        if self.left <= 0 then
            self:Hide()
        elseif self.left < TEXT_FADE then
            self:SetAlpha(self.left / TEXT_FADE)
        end
    end)
end

local function ShowText(text)
    if not box then
        CreateBox()
    end
    box.text:SetText(text)
    box.left = TEXT_SHOW + TEXT_FADE
    box:SetAlpha(1)
    box:Show()
end

-- Play a sound of SOUNDKIT by its key, the default when the client lacks it; returns its handle
local function PlayKit(key)
    local sounds = type(SOUNDKIT) == "table" and SOUNDKIT or {}
    local id = sounds[key] or sounds[ns.DEFAULTS.alertSoundKit]
    if PlaySound and id then
        local _, handle = PlaySound(id, "Master")
        return handle
    end
    return nil
end

-- The handle of the last sound tried, stopped by the next one so they never pile up
local tried

-- Play a sound to hear it (the settings page)
function ns.TrySound(key)
    if tried and StopSound then
        pcall(StopSound, tried)
    end
    tried = PlayKit(key)
end

-- The text and the sound, as these settings have them
local function Announce(text, settings, Play)
    if settings.alertText then
        ShowText(text)
    end
    if settings.alertSound then
        Play(settings.alertSoundKit)
    end
end

-- The settings page's Test: the alert as these settings have it
function ns.TestAlert(settings)
    Announce(L.ALERT_TEST, settings, ns.TrySound)
end

-- Whether a name an alert of this plan can need is still to come: of the aim, the purchase now and the pick for Reals,
-- with the blue piece and the seal of an epic one
local function NamesLoading(plan)
    local pick = ns.RealPick(plan.picks)
    local loading = pick ~= nil and ns.IsNameLoading(pick.id)
    for _, step in pairs({ aim = plan.aim, now = ns.StepToDo(plan), first = plan.steps[1] }) do
        for _, id in ipairs(step.items) do
            local blue = ns.BLUE_OF[id]
            loading = ns.IsNameLoading(id) or loading
            if blue then
                loading = ns.IsNameLoading(blue) or ns.IsNameLoading(ns.SEALS[ns.ITEMS[id].slot].item) or loading
            end
        end
    end
    return loading
end

-- Show what waited once nothing holds it back, if it is still true
local function AnnounceWaiting(plan)
    if not waiting or IsBusy() or plan and NamesLoading(plan) then
        return
    end
    local aim, key = plan and ns.StepToDo(plan), waiting
    waiting = nil
    if aim and aim.now and ns.StepKey(aim) == key and ns.GetDB().enabled and ns.GetDB().alertAim then
        Announce(ns.UseSealText(aim, ns.ItemName) or string_format(L.ALERT_AIM_SCREEN, ns.ItemsText(aim, ns.ItemName)),
            ns.GetDB(), PlayKit)
    end
end

--------------------------------------------------------------------------------
-- The alerts
--------------------------------------------------------------------------------

-- An item's name inside a chat line's white value
local function Item(id)
    return ns.ItemText(id) .. COLOR.WHITE
end

-- "[Premier Chainmail Pauldrons], Captain Dirgehammer, Champion's Hall, Stormwind (75.9, 66.9)"
local function WhatAndWhere(step, faction)
    local vendor = ns.StepVendor(step, faction)
    return ns.ItemsText(step, Item) .. (vendor and ", " .. ns.VendorPlace(vendor) or "")
end

local TELL = {
    aim = function(due, plan, state)
        local use = ns.UseSealText(due.step, Item)
        ns.Print(use and L.ALERT_SEAL or L.ALERT_AIM, use or WhatAndWhere(due.step, state.faction))
        waiting = ns.StepKey(due.step)
        AnnounceWaiting(plan)
    end,
    honor = function(due, plan, state)
        local text = L.ALERT_HONOR_NOTHING
        if due.step then
            text = ns.UseSealText(due.step, Item)
                or string_format(L.ALERT_HONOR_BUY, WhatAndWhere(due.step, state.faction))
        elseif plan.aim then
            text = string_format(L.ALERT_HONOR_SAVE, ns.ItemsText(plan.aim, Item))
        end
        ns.Print(string_format(L.ALERT_HONOR, ns.Thousands(state.honor), ns.Thousands(state.honorCap)), text)
    end,
    real = function(due)
        local real = ns.StatusOf(ns.GetCharacter(), ns.GetDB()).real
        ns.Print(string_format(L.ALERT_REAL, real.amount, real.cap), ns.PickLine(due.pick, Item, ns.ToDo))
    end,
    marks = function(due, _, _, offers)
        ns.Print(string_format(L.ALERT_MARKS, L.BATTLEGROUNDS[due.mark.battleground]),
            string_format(L.ALERT_MARKS_VALUE, due.mark.held, ns.MAX_MARKS,
                ns.FullMarkText(due.mark, offers, ns.GetCharacter())))
    end,
    rank = function(_, _, state)
        ns.Print(L.ALERT_RANK, string_format(L.ALERT_RANK_VALUE, state.rank.level))
    end,
    weekly = function(due)
        local quest = due.week.quest
        ns.Print(L.WEEKLY_NAME, ns.WeekText(due.week, ns.ToDo, ns.QuestProgress(quest), ns.QuestGoal(quest)))
    end
}

-- The plan and info whose alerts wait for a name: a chat line stays as it was printed
local held

-- A new plan: tell what is due. Not while the values of items are still missing: the aim may be another then
local function TellDue(plan, info, loading)
    held = nil
    local char = ns.GetCharacter()
    -- no Honor yet: nothing of this character has been read
    if not (plan and char and char.honor) or loading or not ns.GetDB().enabled then
        return
    elseif NamesLoading(plan) then
        held = { plan = plan, info = info }
        return
    end
    char.told = type(char.told) == "table" and char.told or {}
    local status = ns.StatusOf(char, ns.GetDB())
    -- right after a login a finished week can still look open (Character.lua)
    status.week = ns.QuestsKnown() and info.week or nil
    local offers = ns.MarkOffers(plan, status, char, ns.GetStore().rewards, ns.IsQuestDone)
    for _, due in ipairs(ns.DueAlerts(status, plan, ns.GetDB(), char.told, session)) do
        TELL[due.kind](due, plan, info.state, offers)
    end
    AnnounceWaiting(plan)
end
ns.OnPlanChanged(TellDue)

ns.OnNames(function()
    if held then
        TellDue(held.plan, held.info)
    elseif waiting then
        AnnounceWaiting((ns.GetPlan()))
    end
end)

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function()
    if waiting then
        AnnounceWaiting((ns.GetPlan()))
    end
end)

-- What is left for the aim, for the line after a battleground; nil without an aim or while its items still load
function ns.AimLeftText()
    local plan, info = ns.GetPlan(true)
    if not (plan and plan.aim) or info.loading > 0 then
        return nil
    end
    return ns.ToGoText(ns.StepToDo(plan), ns.LineContext(info, Item))
end
