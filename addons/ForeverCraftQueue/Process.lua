--------------------------------------------------------------------------------
-- Process queue (FRV-220): one press starts a run, every next row starts by itself where the game allows it
--------------------------------------------------------------------------------

local FCQ = CreateFrame("Frame", "ForeverCraftQueueEventFrame")
-- An invisible full-screen frame that takes the mouse wheel while a run waits for a key press (made on first use)
local catcher

-- Ask the game to open a row's profession (C_TradeSkillUI.OpenTradeSkill, as Blizzard's own "open the profession
-- to this recipe" does). Returns the action that follows a refusal (nil when the game took the call) and whether
-- it took it.
local function OpenProfession(row, auto)
    local api = C_TradeSkillUI
    local ok, opened = false, nil
    if api and api.OpenTradeSkill then
        calling = "open"
        ok, opened = pcall(api.OpenTradeSkill, row.skillLine)
        calling = nil
    end
    lastCall = string_format("OpenTradeSkill(%d) %s, returned %s%s", row.skillLine, ok and "ran" or "failed",
        ShowValue(opened), auto and ", without a press" or ", from a press")
    Trace(lastCall)
    local blocked = runner.opening and runner.opening.blocked
    if not ok or blocked or (not IsSecret(opened) and opened == false) then
        return ns.RunnerRefuse(runner, "open"), false
    end
    return nil, true
end

-- Craft a row's batch: C_TradeSkillUI.CraftRecipe(recipeID, casts), what Create does with its count. Returns the
-- action that follows when the batch cannot start (a recipe you do not know, an unmet requirement, a call the
-- game refuses at once); nil when the call went out (whether a cast follows shows in the next seconds).
local function CraftRow(row, casts, auto)
    if IsUnlearned(row.recipeID) then
        lastCall = string_format("CraftRecipe(%d) not called: not learned", row.recipeID)
        return ns.RunnerHalt(runner, "unknown", { row = row })
    end
    local unmet = UnmetRequirement(row.recipeID)
    if unmet then
        lastCall = string_format("CraftRecipe(%d) not called: requires %s", row.recipeID, unmet)
        return ns.RunnerHalt(runner, "requires", { row = row, text = unmet })
    end
    calling = "craft"
    local ok, err = pcall(C_TradeSkillUI.CraftRecipe, row.recipeID, casts)
    calling = nil
    lastCall = string_format("CraftRecipe(%d, %d) %s%s", row.recipeID, casts,
        ok and "ran" or ("failed: " .. tostring(err)), auto and ", without a press" or ", from a press")
    -- the room in your bags goes with it: what the game does with full bags is read from the saved trace (FRV-653)
    Trace(lastCall .. ", " .. ns.SpaceDebug())
    if not ok or (runner.batch and runner.batch.blocked) then
        return ns.RunnerRefuse(runner, "craft")
    end
    return nil
end

-- Why a run ended, as text ("missing 3 Salt for Cured Light Hide")
local function HaltText(action)
    local reason, row, text = action.reason, action.row, action.text
    local name = row and row.name or "?"
    -- the game's own words for it, when it gave any
    local said = text and string_format(" (%s)", text) or ""
    if reason == "missing" then
        local material = ns.Materials(true).rows[row.recipeID]
        local short = ns.ShortText(row, material and material.unitsOf or CountOf, NameOf)
        if material and material.status == "craft" then
            return string_format(L.WHY_CRAFT_FIRST, name, short)
        end
        return string_format(L.WHY_MISSING, short, name)
    elseif reason == "cooldown" then
        return string_format(L.WHY_COOLDOWN, name, ns.FormatDuration(action.cooldown))
    elseif reason == "early" then
        return string_format(L.WHY_EARLY, name, action.made, action.asked) .. said
    elseif reason == "refused" then
        return string_format(L.WHY_REFUSED, name) .. said
    elseif reason == "noopen" then
        return string_format(L.WHY_NOOPEN, row and row.profession or "?") .. said
    elseif reason == "requires" then
        return string_format(L.WHY_REQUIRES, name, text or "?")
    elseif reason == "unknown" then
        return string_format(L.WHY_UNKNOWN, name)
    elseif reason == "blocked" then
        return string_format(L.WHY_BLOCKED, action.what == "open" and (row and row.profession or "?") or name)
    end
    return L["WHY_" .. string.upper(reason)] or reason
end

-- A run ended: the status line keeps why, the chat says it, a sound calls you (not for your own Stop)
local function OnHalt(action)
    local reason = action.reason
    Trace("run ended: " .. reason .. (action.text and (" (" .. action.text .. ")") or "")
        .. (reason == "early" and (", casts left " .. CastsLeft()) or ""))
    if reason == "off" then
        return
    end
    if #queue == 0 then
        FinishRun()
        return
    end
    if reason == "stopped" then
        note = L.STATUS_STOPPED_PLAIN
        ns.Print(L.CHAT_STOPPED)
        return
    end
    local why = HaltText(action)
    note = string_format(L.STATUS_STOPPED, why)
    ns.Print(L.CHAT_STOPPED_WHY, why)
    CallAlert()
end

-- A run waits for a key press: the chat says what the press does (the next step of now), a sound calls you
local function OnWait(action)
    local step = ns.Step()
    local what
    if step and step.action == "open" then
        what = string_format(L.CHAT_WAIT_OPEN, step.row.profession, RowText(step.row))
    elseif step and step.action == "craft" then
        what = string_format(L.CHAT_WAIT_CRAFT, step.casts, step.row.name)
    else
        what = L.CHAT_WAIT_ON
    end
    Trace("waits for a press: " .. action.what .. (action.known and " (known)" or " (the try was not taken)"))
    PrintStep(L.CHAT_WAIT, what)
    CallAlert()
end

-- Say in the chat (once per change) what the game turned out to allow without a key press
local function TellAuto()
    for _, what in ipairs({ "craft", "open" }) do
        local now = runner.auto[what]
        if now ~= autoSeen[what] then
            autoSeen[what] = now
            if now ~= nil then
                local text = L[string.upper("AUTO_" .. what .. "_" .. (now and "yes" or "no"))]
                Trace("without a press, " .. what .. ": " .. (now and "works" or "not taken"))
                PrintStep(text)
            end
        end
    end
end

-- Show the mouse wheel catcher only while a run waits for a key press, its profession window was not closed under it
-- (FRV-1000) and the option is on. A plain frame above everything that takes the wheel and nothing else (clicks and
-- hover pass through), as ForeverFreeMarket's sniper uses: a wheel step on it is a key press for the game.
local function UpdateCatcher()
    local want = runner.active and runner.phase == "press" and not closedAt and ns.GetDB().wheel
        and not InCombatLockdown()
    if want and not catcher then
        catcher = CreateFrame("Frame", "ForeverCraftQueueWheelCatcher", UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("TOOLTIP")
        catcher:SetFrameLevel(10000)
        catcher:EnableMouseWheel(true)
        catcher:SetMouseClickEnabled(false)
        catcher:SetMouseMotionEnabled(false)
        catcher:SetScript("OnMouseWheel", function()
            ns.Process("wheel")
        end)
    end
    if catcher then
        catcher:SetShown(want and true or false)
    end
end

local sinceTick = 0

-- A going run looks at the game a few times a second
local function OnUpdate(_, elapsed)
    sinceTick = sinceTick + elapsed
    if sinceTick < TICK then
        return
    end
    sinceTick = 0
    ns.Tick()
end

-- After a change of the run: its clock, the wheel catcher, the chat line of what the game allows, the panel
local function UpdateRun()
    FCQ:SetScript("OnUpdate", runner.active and OnUpdate or nil)
    UpdateCatcher()
    TellAuto()
    ns.Refresh()
end

-- Carry out what the run decided (hardware: inside a press)
local function Perform(action, hardware)
    -- at most: open a profession, craft with the same press, end
    for _ = 1, 4 do
        if not action then
            break
        end
        local kind, following = action.kind, nil
        if kind == "craft" then
            following = CraftRow(action.row, action.casts, action.auto)
        elseif kind == "open" then
            local opened
            following, opened = OpenProfession(action.row, action.auto)
            if opened and hardware then
                -- the window can be open at once (its events ran inside the call): the same press crafts
                following = ns.RunnerStep(runner, World(true))
            end
        elseif kind == "press" then
            OnWait(action)
        elseif kind == "halt" then
            OnHalt(action)
        elseif kind == "join" then
            Trace("press during a craft: the run goes on when it ends")
            PrintStep(L.CHAT_JOIN)
        elseif kind == "stopping" then
            Trace("stop asked for")
            PrintStep(L.CHAT_STOPPING)
        elseif kind == "resume" then
            Trace("stop taken back")
            PrintStep(L.CHAT_RESUME)
        end
        action = following
    end
    UpdateRun()
end

-- One look of a going run at the game: a batch that ended, a profession that opened, a start the game did not take
function ns.Tick()
    if not runner.active then
        return
    end
    local phase = runner.phase
    -- you closed the window under a batch or a waiting run: nothing starts while it is closed (it is not opened
    -- again under you), and a window that stays closed ends the run. While the run itself opens another profession,
    -- a closing is its own; while the game goes on with crafts the queue no longer wants, the run counts them first.
    if closedAt and phase ~= "open" and not CraftsBeyond() then
        if GetTime() - closedAt >= CLOSE_GRACE then
            closedAt = nil
            Perform(ns.RunnerHalt(runner, "closed"), false)
        end
        return
    end
    local started = runner.batch and runner.batch.started
    local action = ns.RunnerStep(runner, World(false))
    if action then
        Perform(action, false)
    elseif runner.phase ~= phase or (runner.batch and runner.batch.started) ~= started then
        UpdateRun()
    end
end

-- End a going run without a word (the queue emptied, the AddOn turned off) and redraw
function ns.EndRun()
    local action = ns.RunnerHalt(runner, "empty")
    if action then
        OnHalt(action)
    end
    UpdateRun()
end

-- A press of Process queue (source: "button" for the panel's button, "key" for the key binding, "wheel" for a mouse
-- wheel step while a run waits; the trace names it): starts the run, does what a waiting run waits for, or asks a
-- going run to stop after its batch
function ns.Process(source)
    if not saved then
        return
    end
    if source == "wheel" and closedAt then
        -- the window was closed under the waiting run: a wheel step does not open it again (FRV-1000)
        return
    end
    if not ns.IsEnabled() then
        ns.PrintError(string_format(L.ERROR_PROCESS_DISABLED, ADDON_DISPLAY_NAME, SLASH_COMMAND))
        return
    end
    if InCombatLockdown() then
        ns.PrintError(L.ERROR_PROCESS_COMBAT)
        return
    end
    if #queue == 0 then
        ns.Print(L.QUEUE_EMPTY)
        return
    end
    note = nil
    if not runner.active then
        -- only a window closed during the run ends it
        closedAt = nil
    end
    Trace(string_format("press (%s)%s", runner.active and (runner.phase or "run") or "idle",
        type(source) == "string" and (" by " .. source) or ""))
    Perform(ns.RunnerPress(runner, World(true)), true)
end

-- The game blocked a call of this AddOn (ADDON_ACTION_BLOCKED / FORBIDDEN: the AddOn, the function): for a craft
-- or an opening without a press that is the answer to "does it work without one"
local function OnBlocked(event, blockedAddon, functionName)
    if IsSecret(blockedAddon) or blockedAddon ~= addonName then
        return
    end
    local name = (type(functionName) == "string" and not IsSecret(functionName)) and functionName or "?"
    local what = calling
    if not what then
        if name:find("CraftRecipe", 1, true) then
            what = "craft"
        elseif name:find("OpenTradeSkill", 1, true) then
            what = "open"
        end
    end
    Trace(string_format("%s: %s", event, name))
    if not what then
        return
    end
    saved.auto.blocked = string_format("%s: %s", event, name)
    ns.RunnerBlocked(runner, what)
end

-- Forget what the game allowed without a key press: the next run tries again (/fcq debug retry)
function ns.ResetAuto()
    local auto = saved.auto
    for key in pairs(auto) do
        if key ~= "build" then
            auto[key] = nil
        end
    end
    auto.craftStrikes, auto.openStrikes = 0, 0
    autoSeen = {}
    Trace("what the game allowed was forgotten")
    ns.Print(L.AUTO_RESET)
end

