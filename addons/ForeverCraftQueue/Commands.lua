local _, ns = ...

-- The slash commands: /fcq and its forms (cut from ForeverCraftQueue.lua, FRV-1078).

local L = ns.L
local P = ns.Parts
local COLOR, ADDON_DISPLAY_NAME, SLASH_COMMAND = ns.COLOR, ns.ADDON_DISPLAY_NAME, ns.SLASH_COMMAND
local GetVersion, CooldownOf = ns.GetVersion, ns.CooldownOf
local ShowValue, recentCasts = P.ShowValue, P.recentCasts

local print = print
local ipairs = ipairs
local pcall = pcall
local type = type
local tostring = tostring
local select = select
local string_format = string.format
local string_lower = string.lower
local strsplit = strsplit
local strtrim = strtrim
local math_max = math.max

-- Lines of the runs' trace that /fcq debug prints
local DEBUG_TRACE = 12

--------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------

-- Show or hide the queue panel (the bare command)
local function TogglePanel()
    if not ns.IsEnabled() then
        ns.Print(string_format(L.DISABLED_HINT, ADDON_DISPLAY_NAME, SLASH_COMMAND))
        return
    end
    if ns.TogglePanel then
        ns.TogglePanel()
    end
end

-- Print the help text
local function PrintHelp()
    ns.Print(L.HELP_HEADER)
    local lines = {
        { "", L.HELP_TOGGLE },
        { " on", L.HELP_ON },
        { " off", L.HELP_OFF },
        { " clear", L.HELP_CLEAR },
        { " options", L.HELP_OPTIONS },
        { " debug", L.HELP_DEBUG },
        { " help", L.HELP_HELP }
    }
    for _, line in ipairs(lines) do
        print(string_format("  %s%s%s %s- %s|r", COLOR.ORANGE, SLASH_COMMAND, line[1], COLOR.YELLOW, line[2]))
    end
end

-- "works", "not taken" or "not tried" for what the game allowed without a key press
local function ShowAuto(value)
    if value == nil then
        return "not tried"
    end
    return value and "works" or "not taken"
end

-- Print the profession window's state, the run, the next step, the queue and the end of the trace (for the
-- in-game test)
local function PrintDebug()
    ns.Print(string_format(L.DEBUG_HEADER, ADDON_DISPLAY_NAME, GetVersion()), ns.IsEnabled() and L.ON or L.OFF)
    local api = C_TradeSkillUI or {}
    local info = api.GetBaseProfessionInfo and api.GetBaseProfessionInfo()
    local function Call(name)
        local fn = api[name]
        if not fn then
            return "missing"
        end
        local ok, value = pcall(fn)
        return ok and ShowValue(value) or "error"
    end
    local lines = {
        string_format("window: shown %s, open profession %s (%s, id %s), usable skill line %s",
            tostring(ProfessionsFrame ~= nil and ProfessionsFrame:IsShown()), tostring(P.tradeSkillOpen),
            type(info) == "table" and ShowValue(info.professionName) or "-",
            type(info) == "table" and ShowValue(info.professionID) or "-", tostring(ns.OpenSkillLine())),
        string_format("state: data changing %s, NPC %s, linked %s, guild %s, crafting %s, recasts %s, combat %s",
            Call("IsDataSourceChanging"), Call("IsNPCCrafting"), Call("IsTradeSkillLinked"), Call("IsTradeSkillGuild"),
            tostring(ns.IsCrafting()), Call("GetRemainingRecasts"), tostring(InCombatLockdown())),
        "last call: " .. (P.lastCall or "none"),
        "bags: " .. ns.SpaceDebug(),
        "last casts: " .. (#recentCasts > 0 and table.concat(recentCasts, ", ") or "none"),
        string_format("run: %s%s%s", P.runner.active and (P.runner.phase or "going") or "not going",
            P.runner.stopping and ", stopping" or "", P.runner.contrast and (", last refused try: " .. P.runner.contrast) or ""),
        string_format("without a key press: craft %s (%d refused), open %s (%d refused), build %s%s",
            ShowAuto(P.runner.auto.craft), P.runner.auto.craftStrikes or 0, ShowAuto(P.runner.auto.open),
            P.runner.auto.openStrikes or 0, tostring(P.runner.auto.build),
            P.runner.auto.blocked and (", blocked " .. P.runner.auto.blocked) or ""),
        string_format(L.DEBUG_RETRY, SLASH_COMMAND)
    }
    local step = #P.queue > 0 and ns.Step()
    if step then
        lines[#lines + 1] = string_format("next step: %s row %d (%s)%s", step.action, step.index, step.row.name,
            step.casts and (" x" .. step.casts) or "")
    end
    local materials = ns.Materials(true)
    local stations = ns.Stations()
    for index, row in ipairs(P.queue) do
        local cooldown = CooldownOf(row.recipeID, row.skillLine)
        local material = materials.rows[row.recipeID]
        lines[#lines + 1] = string_format("%d. %s x%d (recipe %d, %s %d), materials for %d (%s)%s", index, row.name,
            row.count, row.recipeID, row.profession, row.skillLine, material.craftable, material.status,
            (row.unlearned and (ns.NotLearned(row) and ", not learned" or ", learned since") or "")
                .. (cooldown and (", cooldown " .. ns.FormatDuration(cooldown)) or ""))
        local station = stations.rows[row.recipeID]
        if station then
            lines[#lines + 1] = string_format("   station %s: %s (near %s, skill %s of %d, bags %d, bank %d, cooldown %s)",
                station.name, station.state, tostring(station.near), tostring(station.rank), station.skill, station.bags,
                station.bank, station.cooldown and ns.FormatDuration(station.cooldown) or "none")
        end
    end
    -- the end of the runs' trace (while it is saved, the whole of it is in the saved file)
    lines[#lines + 1] = string_format(L.DEBUG_TRACE, SLASH_COMMAND, P.saved.debugTrace and L.ON or L.OFF)
    for index = math_max(1, #P.trace - DEBUG_TRACE + 1), #P.trace do
        lines[#lines + 1] = "trace: " .. P.trace[index]
    end
    for _, line in ipairs(lines) do
        print("  " .. COLOR.YELLOW .. line .. "|r")
    end
end

-- Save the runs' trace from now on, with what the session has of it, or end that and drop it from the saved data
local function ToggleTrace()
    P.saved.debugTrace = not P.saved.debugTrace or nil
    ForeverCraftQueueDB.trace = P.saved.debugTrace and P.trace or nil
    ns.Print(P.saved.debugTrace and string_format(L.TRACE_ON, SLASH_COMMAND) or L.TRACE_OFF)
end

-- /fcq debug and its forms, which its own lines name
local function DebugCommand(form)
    if form == "retry" then
        ns.ResetAuto()
    elseif form == "trace" then
        ToggleTrace()
    elseif form == "" then
        PrintDebug()
    else
        ns.PrintError(string_format(L.ERROR_ARGUMENT_VALUE, form, "debug", "retry or trace"))
    end
end

local function EnableAddon()
    ns.SetAddonEnabled(true)
end

local function DisableAddon()
    ns.SetAddonEnabled(false)
end

local function ClearCommand()
    if not ns.IsEnabled() then
        ns.Print(string_format(L.DISABLED_HINT, ADDON_DISPLAY_NAME, SLASH_COMMAND))
        return
    end
    -- the confirmation lives in the panel
    if ns.GetDB().confirmClear and #P.queue > 0 and ns.ShowPanel then
        ns.ShowPanel()
    end
    ns.ClearQueue(false)
end

local function OpenOptions()
    if ns.OpenSettings then
        ns.OpenSettings()
    end
end

local SUBCOMMANDS = {
    ["on"] = { handler = EnableAddon, args = 0 },
    ["off"] = { handler = DisableAddon, args = 0 },
    ["clear"] = { handler = ClearCommand, args = 0 },
    ["options"] = { handler = OpenOptions, args = 0 },
    ["debug"] = { handler = DebugCommand, args = 0, maxArgs = 1 },
    ["help"] = { handler = PrintHelp, args = 0 }
}

-- /fcq: without a subcommand it shows or hides the queue panel (FRV-131)
SLASH_FCQ1 = SLASH_COMMAND
SlashCmdList["FCQ"] = function(msg)
    if not P.saved then
        return
    end
    local normalizedMsg = string_lower(strtrim(msg or ""))
    if normalizedMsg == "" then
        TogglePanel()
        return
    end

    local subcommand, rawArgs = strsplit(" ", normalizedMsg, 2)
    local command = SUBCOMMANDS[subcommand]
    rawArgs = strtrim(rawArgs or "")

    if not command then
        ns.PrintError(string_format(L.ERROR_UNKNOWN_COMMAND, subcommand, SLASH_COMMAND))
        return
    end

    local argCount = rawArgs == "" and 0 or select("#", strsplit(" ", rawArgs))
    local maxArgs = command.maxArgs or command.args
    if argCount < command.args or argCount > maxArgs then
        ns.PrintError(string_format(L.ERROR_ARGUMENT_COUNT, subcommand,
            maxArgs > command.args and command.args .. " to " .. maxArgs or tostring(command.args)))
        return
    end

    command.handler(rawArgs)
end
