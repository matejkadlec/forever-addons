local addonName, ns = ...

-- The settings' way into every part, the events of the AddOn's one event frame and the key bindings (cut from
-- ForeverCraftQueue.lua, FRV-1078).

local L = ns.L
local P = ns.Parts
local ADDON_DISPLAY_NAME = ns.ADDON_DISPLAY_NAME
local IsSecret = ns.IsSecret
local CleanPosition, Trace, InitializeSavedData = P.CleanPosition, P.Trace, P.InitializeSavedData
local CastsLeft, CraftsBeyond, OnSpellSucceeded = P.CastsLeft, P.CraftsBeyond, P.OnSpellSucceeded
local FCQ, OnHalt, UpdateCatcher, UpdateRun = P.FCQ, P.OnHalt, P.UpdateCatcher, P.UpdateRun
local Perform, OnBlocked = P.Perform, P.OnBlocked

local type = type
local select = select
local string_format = string.format

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

-- Bring every part in step with the settings in use: a run ends while the AddOn is off, the Add button, the mouse
-- wheel of a waiting run, the panel and its place
function ns.ApplySettings()
    if not ns.IsEnabled() then
        P.note = nil
        local action = ns.RunnerHalt(P.runner, "off")
        if action then
            OnHalt(action)
            UpdateRun()
        end
    end
    if ns.UpdateAddButton then
        ns.UpdateAddButton()
    end
    UpdateCatcher()
    if ns.ApplyPanelSettings then
        ns.ApplyPanelSettings()
    end
end

-- Change a setting (SettingsList.lua): of the set in use, or of the one the settings page shows (set)
function ns.SetOption(key, value, set)
    local settings = ns.settings
    if settings:Change(set or settings:GetUsedKey(), key, value) then
        ns.ApplySettings()
        if key == "enabled" then
            ns.Print(string_format(value and L.ENABLED or L.DISABLED, ADDON_DISPLAY_NAME))
        end
    end
    settings:Refresh()
end

-- Turn the AddOn on or off without a reload (off: no Add button, no panel, Process queue and crafts ignored; the
-- queue stays saved)
function ns.SetAddonEnabled(enabled)
    if ns.GetDB().enabled == enabled then
        ns.Print(string_format(enabled and L.ALREADY_ENABLED or L.ALREADY_DISABLED, ADDON_DISPLAY_NAME))
        return
    end
    ns.SetOption("enabled", enabled)
end

-- Save the panel's free position (nil: the default place)
function ns.SetPanelPosition(position)
    P.saved.panelPos = CleanPosition(position)
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

FCQ:RegisterEvent("ADDON_LOADED")
FCQ:RegisterEvent("PLAYER_LOGIN")
FCQ:RegisterEvent("TRADE_SKILL_SHOW")
FCQ:RegisterEvent("TRADE_SKILL_CLOSE")
FCQ:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED")
FCQ:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
FCQ:RegisterEvent("NEW_RECIPE_LEARNED")
FCQ:RegisterEvent("UPDATE_TRADESKILL_CAST_STOPPED")
FCQ:RegisterEvent("BAG_UPDATE_DELAYED")
FCQ:RegisterEvent("SKILL_LINES_CHANGED")
FCQ:RegisterEvent("ITEM_DATA_LOAD_RESULT")
FCQ:RegisterEvent("PLAYER_REGEN_DISABLED")
FCQ:RegisterEvent("PLAYER_REGEN_ENABLED")
FCQ:RegisterEvent("UI_ERROR_MESSAGE")
FCQ:RegisterEvent("ADDON_ACTION_BLOCKED")
FCQ:RegisterEvent("ADDON_ACTION_FORBIDDEN")
FCQ:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
FCQ:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
FCQ:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
FCQ:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
FCQ:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")

-- A cast event's spell ID as a plain number, or nil (secret or missing)
local function CastSpell(...)
    local spellID = select(3, ...)
    if IsSecret(spellID) or type(spellID) ~= "number" then
        return nil
    end
    return spellID
end

FCQ:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local loaded = ...
        if loaded == addonName then
            InitializeSavedData()
        elseif loaded == "Blizzard_Professions" and P.saved and ns.HookProfessions then
            ns.HookProfessions()
        end
        return
    end
    if not P.saved then
        return
    end
    if event == "PLAYER_LOGIN" then
        if ns.BuildSettingsPanel then
            ns.BuildSettingsPanel()
        end
        -- the profession window may have loaded before this AddOn
        local isLoaded = C_AddOns and C_AddOns.IsAddOnLoaded
        if isLoaded and isLoaded("Blizzard_Professions") and ns.HookProfessions then
            ns.HookProfessions()
        end
    elseif event == "TRADE_SKILL_SHOW" then
        P.tradeSkillOpen = true
        P.closedAt = nil
        UpdateCatcher()
        ns.WindowRecipesSoon()
        if P.runner.active then
            Trace("TRADE_SKILL_SHOW")
        end
        ns.RequestRefresh()
    elseif event == "TRADE_SKILL_CLOSE" then
        P.tradeSkillOpen = false
        -- a going run ends when the window stays closed (ns.Tick)
        P.closedAt = GetTime()
        -- and gives the mouse wheel back at once
        UpdateCatcher()
        if P.runner.active then
            Trace("TRADE_SKILL_CLOSE")
        end
        ns.RequestRefresh()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        P.castAt = GetTime()
        -- also while the AddOn is off: the cooldown runs on
        ns.StationCast((select(3, ...)))
        if ns.IsEnabled() then
            OnSpellSucceeded(select(3, ...))
        end
    elseif event == "UNIT_SPELLCAST_START" then
        P.castAt = GetTime()
        local spellID = CastSpell(...)
        if spellID then
            ns.RunnerCast(P.runner, "start", spellID, P.castAt)
        end
        ns.RequestRefresh()
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_FAILED" then
        -- only noted: a batch that makes fewer crafts than asked for is what ends a run early
        local batch = P.runner.active and P.runner.batch
        if batch and batch.own and CastSpell(...) == batch.recipeID then
            Trace(string_format("%s of %s after %d of %d", event, batch.name, batch.made, batch.asked))
        end
        ns.RequestRefresh()
    elseif event == "UPDATE_TRADESKILL_CAST_STOPPED" then
        -- only noted for the trace: a saved log of the game shows it when a batch ends, also early
        -- (docs/forever-api-notes.md); the run tells a batch's end from the casts themselves
        if P.runner.active then
            Trace("UPDATE_TRADESKILL_CAST_STOPPED, casts left " .. CastsLeft())
        end
        ns.RequestRefresh()
    elseif event == "UI_ERROR_MESSAGE" then
        -- the game's own words while a run goes: why a start was refused or a batch ended early
        local _, message = ...
        if P.runner.active and type(message) == "string" and not IsSecret(message) then
            ns.RunnerError(P.runner, message, GetTime())
            Trace("game error: " .. message)
        end
    elseif event == "NEW_RECIPE_LEARNED" then
        if ns.RecipeLearned((...)) and not P.runner.active then
            -- a run that ended for it no longer says so
            P.note = nil
        end
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        -- many come for other AddOns' items: only one the bag space check waits for redraws the panel
        if ns.SpaceItemLoaded(...) then
            ns.RequestRefresh()
        end
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        OnBlocked(event, ...)
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- a fight ends a run at once (after the crafts the game still makes beyond the queue); the combat lockdown
        -- itself begins only after this event, so the button's "In combat" comes with the delayed redraw
        if not CraftsBeyond() then
            Perform(ns.RunnerHalt(P.runner, "combat"), false)
        end
        ns.RequestRefresh()
    else
        if event == "UNIT_SPELLCAST_STOP" then
            P.castAt = GetTime()
        elseif event == "BAG_UPDATE_DELAYED" then
            ns.SpaceBagsChanged()
        elseif event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
            ns.WindowRecipesSoon()
        end
        -- the recipe list, your bags, your skill, a fight or a cast changed what the next step or a row's line is
        ns.RequestRefresh()
    end
end)

--------------------------------------------------------------------------------
-- Key bindings (Bindings.xml)
--------------------------------------------------------------------------------

BINDING_NAME_FOREVERCRAFTQUEUE_PROCESS = L.BINDING_PROCESS
BINDING_NAME_FOREVERCRAFTQUEUE_TOGGLE = L.BINDING_TOGGLE

-- The Process queue key: starts the run, continues a waiting one, stops a going one after its batch
function ForeverCraftQueue_Process()
    ns.Process("key")
end

-- The show/hide key of the queue panel
function ForeverCraftQueue_TogglePanel()
    if ns.TogglePanel then
        ns.TogglePanel()
    end
end
