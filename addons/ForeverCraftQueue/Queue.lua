local _, ns = ...

-- The queue: what the game says of items, recipes and the profession window, the status line of the panel, every change
-- of the queue, and the crafts that leave it (cut from ForeverCraftQueue.lua, FRV-1078).

local L = ns.L
local P = ns.Parts
local ADDON_DISPLAY_NAME, SLASH_COMMAND = ns.ADDON_DISPLAY_NAME, ns.SLASH_COMMAND
local IsSecret = ns.IsSecret
local Trace = P.Trace

local ipairs = ipairs
local pcall = pcall
local type = type
local tostring = tostring
local select = select
local string_format = string.format
local table_remove = table.remove

-- Successful casts kept for /fcq debug
local DEBUG_CASTS = 5
-- Seconds a count of casts left may stand without any cast before it is taken as stale (a batch that ended early)
local RECAST_GRACE = 3

-- The crafts made since the queue was last empty (the "done" line); done: the last row was crafted, the line only waits
-- for the end of a batch that goes on beyond it (FRV-1001)
local run = ns.NewRun()

--------------------------------------------------------------------------------
-- Items and the profession window
--------------------------------------------------------------------------------

-- How many units of an item crafting can use now: Blizzard's own count for the Create buttons (your bags, and the
-- bank only where the game lets crafting take from it), else your bags
local function CountOf(itemID)
    if ItemUtil and ItemUtil.GetCraftingReagentCount then
        local ok, count = pcall(ItemUtil.GetCraftingReagentCount, itemID, false)
        if ok and type(count) == "number" and not IsSecret(count) then
            return count
        end
    end
    local count = C_Item and C_Item.GetItemCount and C_Item.GetItemCount(itemID)
    if type(count) ~= "number" or IsSecret(count) then
        return 0
    end
    return count
end
ns.CountOf = CountOf

-- An item's name from the client (nil until it has the item's data)
local function NameOf(itemID)
    local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
    if type(name) ~= "string" or IsSecret(name) then
        return nil
    end
    return name
end
ns.NameOf = NameOf

-- The game told us a profession window opened (TRADE_SKILL_SHOW) and has not closed it since
P.tradeSkillOpen = false
-- The last thing Process queue asked of the game (P.lastCall), and the last successful casts (/fcq debug)
local recentCasts = {}
-- GetTime() of your last cast event or craft cast seen
P.castAt = 0
-- P.closedAt: GetTime() of the profession window's closing while it has not opened again, else nil

-- The skill line ID of the profession open for your own crafting, or nil: none open, still loading, or a window of
-- someone else's (a linked or guild list) or an NPC's crafting
function ns.OpenSkillLine()
    local api = C_TradeSkillUI
    if not (P.tradeSkillOpen and api and api.GetBaseProfessionInfo) then
        return nil
    end
    if (api.IsDataSourceChanging and api.IsDataSourceChanging() == true)
        or (api.IsNPCCrafting and api.IsNPCCrafting() == true)
        or (api.IsTradeSkillLinked and api.IsTradeSkillLinked() == true)
        or (api.IsTradeSkillGuild and api.IsTradeSkillGuild() == true) then
        return nil
    end
    local info = api.GetBaseProfessionInfo()
    local skillLine = type(info) == "table" and info.professionID
    if IsSecret(skillLine) or not ns.IsPositiveInteger(skillLine) then
        return nil
    end
    return skillLine
end

-- True while a craft of yours runs: a trade skill cast (isTradeskill is never secret), or casts left of a batch.
-- Between two casts of a batch no cast shows for a moment, so the count of casts left holds it; a count that
-- stands without any cast for RECAST_GRACE seconds is stale (a batch that ended early) and no longer counts.
function ns.IsCrafting()
    local isTradeskill = select(6, UnitCastingInfo("player"))
    if isTradeskill == true then
        P.castAt = GetTime()
        return true
    end
    local api = C_TradeSkillUI
    local remaining = api and api.GetRemainingRecasts and api.GetRemainingRecasts()
    if type(remaining) == "number" and not IsSecret(remaining) and remaining > 0 then
        return GetTime() - P.castAt < RECAST_GRACE
    end
    return false
end

-- The count of casts left of a batch as text for the trace ("?" when the game gives none or a secret one): what it
-- reads after a batch that ended early is what the trace answers (FRV-238)
local function CastsLeft()
    local api = C_TradeSkillUI
    local remaining = api and api.GetRemainingRecasts and api.GetRemainingRecasts()
    if type(remaining) ~= "number" or IsSecret(remaining) then
        return "?"
    end
    return tostring(remaining)
end

-- True while you cast or channel something that is no craft (the cast's name can be secret, so it is only asked
-- whether there is one)
local function IsBusy()
    local name, _, _, _, _, isTradeskill = UnitCastingInfo("player")
    if (IsSecret(name) or name ~= nil) and isTradeskill ~= true then
        return true
    end
    if not UnitChannelInfo then
        return false
    end
    local channel = UnitChannelInfo("player")
    return IsSecret(channel) or channel ~= nil
end

-- Whether the game says you know a recipe (asked while its profession is open): true, false, or nil without an answer
local function LearnedOf(recipeID)
    local api = C_TradeSkillUI
    if not (api and api.GetRecipeInfo) then
        return nil
    end
    local ok, info = pcall(api.GetRecipeInfo, recipeID)
    if not ok or type(info) ~= "table" or IsSecret(info.learned) or type(info.learned) ~= "boolean" then
        return nil
    end
    return info.learned
end
ns.LearnedOf = LearnedOf

-- True when the game says you do not know a recipe
function ns.IsUnlearned(recipeID)
    return LearnedOf(recipeID) == false
end

-- True while a row waits for its recipe to be learned (FRV-1306): who added it said so, and neither its open profession
-- nor the recipes you are known to have learned say otherwise
local function NotLearned(row)
    if not row.unlearned then
        return false
    end
    local learned
    if row.skillLine == ns.OpenSkillLine() then
        learned = LearnedOf(row.recipeID)
    end
    if learned == nil then
        local profession = ns.KnownRecipes()[row.skillLine]
        learned = profession ~= nil and profession.recipes[row.recipeID] == true
    end
    return not learned
end
ns.NotLearned = NotLearned

-- The first requirement of a recipe that is not met now ("Cooking Fire", "Anvil", ...), or nil
local function UnmetRequirement(recipeID)
    local api = C_TradeSkillUI
    if not (api and api.GetRecipeRequirements) then
        return nil
    end
    local ok, requirements = pcall(api.GetRecipeRequirements, recipeID)
    if not ok or type(requirements) ~= "table" then
        return nil
    end
    for _, requirement in ipairs(requirements) do
        if type(requirement) == "table" and not IsSecret(requirement.met) and requirement.met == false
            and type(requirement.name) == "string" and not IsSecret(requirement.name) then
            return requirement.name
        end
    end
    return nil
end

-- The game's answer: seconds left of a recipe's cooldown while it cannot be crafted (no charges left), else nil, and
-- its charges left (0: none, or a recipe without charges); what Blizzard's Create checks (Professions.IsRecipeOnCooldown;
-- GetRecipeCooldown is used by Blizzard's Lua without generated documentation and returns cooldown, isDayCooldown,
-- charges, maxCharges)
local function LiveCooldown(recipeID)
    local api = C_TradeSkillUI
    if not (api and api.GetRecipeCooldown) then
        return nil, 0
    end
    local ok, cooldown, _, charges = pcall(api.GetRecipeCooldown, recipeID)
    if not ok or type(charges) ~= "number" or IsSecret(charges) or charges < 0 then
        charges = 0
    end
    if not ok or type(cooldown) ~= "number" or IsSecret(cooldown) or cooldown <= 0 or charges > 0 then
        return nil, charges
    end
    return cooldown, charges
end

-- When each cooldown seen ends (recipeID -> GetTime()): Blizzard asks GetRecipeCooldown only for the open
-- profession's recipes, so a closed profession's answer cannot be trusted to show a cooldown
local cooldownEnds = {}

-- The least time left, in seconds, by which a recipe is remembered as one with a cooldown: its own are 10 minutes and
-- longer, a moment's wait after a cast is none
local LEAST_COOLDOWN = 60

-- The crafts a recipe allows before its cooldown runs: 1, or its charges left, for one seen on cooldown before (a
-- transmute; saved per character, a cooldown outlasts the session), nil for every other recipe (FRV-1002)
function ns.CastsOf(recipeID)
    local seen = type(ForeverCraftQueueDB) == "table" and ForeverCraftQueueDB.cooldowns
    if not (seen and seen[recipeID]) then
        return nil
    end
    local _, charges = LiveCooldown(recipeID)
    return charges >= 1 and charges or 1
end

-- Seconds left of a row's cooldown, or nil when it can be crafted: the game's answer, else, while the recipe's own
-- profession (skillLine) is not open, the end of the cooldown seen last (so Process queue does not open that
-- profession only to pass the row over and switch back)
local function CooldownOf(recipeID, skillLine)
    local live = LiveCooldown(recipeID)
    if live then
        cooldownEnds[recipeID] = GetTime() + live
        local seen = type(ForeverCraftQueueDB) == "table" and ForeverCraftQueueDB.cooldowns
        if seen and live >= LEAST_COOLDOWN then
            seen[recipeID] = true
        end
        return live
    end
    if skillLine ~= nil and skillLine == ns.OpenSkillLine() then
        -- its own profession is open and says it is ready
        cooldownEnds[recipeID] = nil
        return nil
    end
    local ends = cooldownEnds[recipeID]
    if ends then
        local left = ends - GetTime()
        if left > 0 then
            return left
        end
        cooldownEnds[recipeID] = nil
    end
    return nil
end
ns.CooldownOf = CooldownOf

-- The next step of Process queue (Core.lua: ns.NextStep), with the open profession, the cooldowns and the recipes of now
function ns.Step()
    return ns.NextStep(P.queue, CountOf, ns.OpenSkillLine(), CooldownOf, ns.CastsOf, NotLearned)
end

-- True while a row's own cooldown runs, so a batch of it that made fewer has made what it could
local function IsOnOwnCooldown(row)
    return CooldownOf(row.recipeID, row.skillLine) ~= nil and ns.CastsOf(row.recipeID) ~= nil
end

-- The crafts the game still makes of the run's own batch although its row wants fewer of them, or nil (Core.lua:
-- ns.CastsBeyond, while the batch runs). Nothing starts until they are made, so neither a fight nor a closed window
-- ends the run before: it would lose count of them.
local function CraftsBeyond()
    local beyond = ns.CastsBeyond(P.runner, P.queue)
    return beyond and (not P.runner.batch.started or ns.IsCrafting()) and beyond or nil
end

local function IsQueued(recipeID)
    return ns.FindRow(P.queue, recipeID) ~= nil
end

-- What the run is told about the game right now (Core.lua: ns.RunnerStep); hardware: asked from a press
local function World(hardware)
    return {
        now = GetTime(),
        hardware = hardware == true,
        combat = InCombatLockdown() and not CraftsBeyond(),
        crafting = ns.IsCrafting(),
        casting = select(6, UnitCastingInfo("player")) == true,
        moving = IsPlayerMoving ~= nil and IsPlayerMoving() == true,
        busy = IsBusy(),
        openSkillLine = ns.OpenSkillLine(),
        step = ns.Step,
        onCooldown = IsOnOwnCooldown,
        queued = IsQueued
    }
end

--------------------------------------------------------------------------------
-- Panel refresh
--------------------------------------------------------------------------------

local refreshQueued = false

-- Redraw the panel and the Add button soon (many events come in bursts)
function ns.RequestRefresh()
    if refreshQueued then
        return
    end
    refreshQueued = true
    C_Timer.After(0.1, function()
        refreshQueued = false
        if ns.UpdatePanel then
            ns.UpdatePanel()
        end
    end)
end

-- Redraw now (after the player's own change)
function ns.Refresh()
    if ns.UpdatePanel then
        ns.UpdatePanel()
    end
    if ns.UpdateAddButton then
        ns.UpdateAddButton()
    end
end

-- "10 Dusky Boots" of a row
local function RowText(row)
    return string_format("%d %s", row.count, row.name)
end

-- The status line of a going run's batch: "Crafting 31 Cured Light Hide (row 1 of 2), next: 10 Dusky Boots"
local function CraftingStatus()
    local batch = P.runner.batch
    if not batch.own then
        return L.RUN_OUTSIDE
    end
    local left = batch.asked - batch.made
    if left < 1 or #P.queue == 0 then
        return string_format(L.RUN_FINISHING, batch.name)
    end
    -- rows finished in this run count before the ones still queued; until a cast shows the batch only starts
    local index = ns.FindRow(P.queue, batch.recipeID) or 1
    local text = string_format(batch.started and L.RUN_CRAFTING or L.RUN_STARTING, left, batch.name,
        run.finished + index, run.finished + #P.queue)
    -- what follows: the next step of the queue without this row
    local others = {}
    for _, row in ipairs(P.queue) do
        if row.recipeID ~= batch.recipeID then
            others[#others + 1] = row
        end
    end
    local step = ns.NextStep(others, CountOf, ns.OpenSkillLine(), CooldownOf, ns.CastsOf, NotLearned)
    if step and step.action ~= "short" then
        text = text .. string_format(L.RUN_NEXT, RowText(step.row))
    end
    return text
end

-- The status line of a run that waits for a key press: what the press does
local function PressStatus()
    -- a closed profession window has given the wheel back (UpdateCatcher)
    local how = ns.GetDB().wheel and not P.closedAt and L.RUN_PRESS_WHEEL or L.RUN_PRESS_KEY
    local step = ns.Step()
    if step and step.action == "craft" then
        return string_format(L.RUN_PRESS_CRAFT, how, step.casts, step.row.name)
    elseif step and step.action == "open" then
        return string_format(L.RUN_PRESS_OPEN, how, step.row.profession, RowText(step.row))
    end
    return string_format(L.RUN_PRESS, how)
end

-- The Process button's text, the status line under the list and whether the button works now
function ns.ProcessState()
    if not ns.IsEnabled() then
        return L.PROCESS, L.STATUS_DISABLED, false
    end
    if P.runner.active then
        if P.runner.phase == "press" then
            return L.CONTINUE, PressStatus(), true
        end
        local beyond = CraftsBeyond()
        if beyond or #P.queue == 0 then
            -- with an empty queue there is nothing to stop or to go on with, and a press does nothing in a fight
            return (P.runner.stopping or #P.queue == 0) and L.PROCESS or L.STOP,
                beyond and string_format(L.RUN_BEYOND, beyond, P.runner.batch.name) or CraftingStatus(),
                #P.queue > 0 and not InCombatLockdown()
        end
        if P.runner.stopping then
            return L.PROCESS, L.RUN_STOPPING, true
        end
        if P.runner.phase == "open" then
            local opening = P.runner.opening
            return L.STOP, string_format(L.RUN_OPENING, opening.profession, RowText(opening.row)), true
        end
        return L.STOP, CraftingStatus(), true
    end
    if #P.queue == 0 then
        return L.PROCESS, P.note or L.STATUS_EMPTY, false
    end
    if InCombatLockdown() then
        return L.IN_COMBAT, L.STATUS_COMBAT, false
    end
    if ns.IsCrafting() then
        return L.PROCESS, L.STATUS_CRAFTING, true
    end
    if P.note then
        return L.PROCESS, P.note, true
    end
    local step = ns.Step()
    local row = step.row
    if step.action == "craft" then
        if step.perCooldown then
            return L.PROCESS, string_format(L.STATUS_CRAFT_COOLDOWN, row.name, step.casts, row.count), true
        end
        if step.casts < row.count then
            return L.PROCESS, string_format(L.STATUS_CRAFT_PART, row.name, step.casts, row.count, step.casts), true
        end
        return L.PROCESS, string_format(L.STATUS_CRAFT, row.name, step.casts), true
    end
    if step.action == "open" then
        return L.PROCESS, string_format(L.STATUS_OPEN, row.name, row.profession), true
    end
    return L.PROCESS, step.unlearned and string_format(L.STATUS_LEARN, row.name) or L.STATUS_SHORT, true
end

--------------------------------------------------------------------------------
-- The queue
--------------------------------------------------------------------------------

-- Say in the chat that the game goes on with crafts an edit has just taken out of the queue (recipeID: the edited row's,
-- nil: the whole queue), and how many (FRV-1001). Returns true when it does.
local function TellBeyond(recipeID)
    local beyond = CraftsBeyond()
    if not beyond or (recipeID and recipeID ~= P.runner.batch.recipeID) then
        return false
    end
    local crafts = string_format(L.CHAT_BEYOND_CRAFTS, beyond, P.runner.batch.name)
    Trace("the queue wants fewer, the game's batch goes on: " .. crafts)
    ns.Print(L.CHAT_BEYOND, crafts)
    return true
end

-- You emptied the queue: the run ends without a word, at once or, while the game goes on with its batch, after it
local function QueueEmptied()
    if TellBeyond() then
        P.runner.stopping = true
        ns.Refresh()
        return
    end
    run = ns.NewRun()
    ns.EndRun()
end

-- Queue count crafts of a recipe without a chat line (the add buttons and Api.lua); beforeID: its row goes right before
-- that recipe's. Returns the row and its count before (nil for a new row); nil when the data or the count is not valid
function ns.PutRecipe(info, count, beforeID)
    local wasEmpty = #P.queue == 0
    local row, _, before = ns.QueueRecipe(P.queue, info, count)
    if not row then
        return nil
    end
    if wasEmpty and not P.runner.active then
        -- a new run of the queue starts
        run = ns.NewRun()
    end
    -- a run that still finishes its batch counts on, the new row is part of its done line
    run.done = nil
    if beforeID then
        ns.PlaceBefore(P.queue, row.recipeID, beforeID)
    end
    P.note = nil
    if ns.GetDB().openOnAdd and ns.ShowPanel then
        ns.ShowPanel()
    end
    ns.Refresh()
    return row, before
end

-- Queue count crafts of a recipe read from the profession window (ProfessionButton.lua) or offered for a row
-- (ns.QueueOffers; beforeID: that row's recipe, its material goes right before it); a queued recipe's row is set to count
function ns.AddRecipe(info, count, beforeID)
    if not ns.IsEnabled() then
        ns.PrintError(string_format(L.ERROR_ADD_DISABLED, ADDON_DISPLAY_NAME, SLASH_COMMAND))
        return
    end
    local row, before = ns.PutRecipe(info, count, beforeID)
    if not row then
        ns.PrintError(L.ERROR_ADD)
        return
    end
    local queued = string_format("%s x%d", row.name, row.count)
    if before then
        ns.Print(L.UPDATED, queued .. string_format(L.UPDATED_BEFORE, before))
    else
        ns.Print(L.ADDED, queued)
    end
    if before and row.count < before then
        TellBeyond(row.recipeID)
    end
end

-- A click on a row: queue what it lacks and you can craft from your bags, right above it (nothing when there is none)
function ns.QueueOffers(recipeID)
    local material = ns.Materials(true).rows[recipeID]
    for _, offer in ipairs(material and material.offers or {}) do
        ns.AddRecipe(offer.maker, ns.OfferCount(P.queue, offer, recipeID), recipeID)
    end
end

-- Move a row up (-1) or down (1)
function ns.MoveQueueRow(index, delta)
    if ns.MoveRow(P.queue, index, delta) then
        P.note = nil
        ns.Refresh()
    end
end

-- Move a recipe's row right above another recipe's, or right below it (a dragged row's drop); true when it moved
function ns.MoveQueueRecipe(recipeID, otherID, below)
    if not ns.DropRow(P.queue, recipeID, otherID, below) then
        return false
    end
    P.note = nil
    ns.Refresh()
    return true
end

-- Remove one row
function ns.RemoveQueueRow(index)
    local row = P.queue[index]
    if ns.RemoveRow(P.queue, index) then
        P.note = nil
        if #P.queue == 0 then
            QueueEmptied()
            return
        end
        TellBeyond(row.recipeID)
    end
    ns.Refresh()
end

-- Set a row's count; an invalid number keeps the old one (the panel shows it again)
function ns.SetQueueCount(index, value)
    local row = P.queue[index]
    local before = row and row.count
    if ns.SetCount(P.queue, index, value) then
        P.note = nil
        if row.count < before then
            TellBeyond(row.recipeID)
        end
    end
    ns.Refresh()
end

-- Empty the queue. Unless confirmed, the panel asks first while the confirmation option is on.
function ns.ClearQueue(confirmed)
    if #P.queue == 0 then
        ns.Print(L.QUEUE_EMPTY)
        return
    end
    if ns.GetDB().confirmClear and not confirmed and ns.AskClear then
        ns.AskClear()
        return
    end
    local removed = ns.QueueText(P.queue)
    for index = #P.queue, 1, -1 do
        P.queue[index] = nil
    end
    P.note = nil
    ns.Print(L.CLEARED, removed)
    QueueEmptied()
end

-- Call you: the option's sound (a SOUNDKIT key) and, with that option on, the taskbar icon, which the client flashes only
-- while the game is not the window in front
local function CallPlayer(option, sound)
    local db = ns.GetDB()
    local kit = type(SOUNDKIT) == "table" and SOUNDKIT[sound]
    if db[option] and type(kit) == "number" and PlaySound then
        PlaySound(kit)
    end
    if db.flash and FlashClientIcon then
        pcall(FlashClientIcon)
    end
end

-- The queue is done: the sound of a completed quest
local function CallDone()
    CallPlayer("doneSound", "IG_QUEST_LIST_COMPLETE")
end

-- The queue needs you, since the run stopped by itself or waits for a key press: a minimap ping, short and not the ready
-- check, which in a group sounded like a real one after every row (FRV-582)
local function CallAlert()
    CallPlayer("alertSound", "MAP_PING")
end

-- A chat line on the way of a run; its end, errors and answers to what you change in the queue are printed anyway
local function PrintStep(msg, value)
    if ns.GetDB().stepChat then
        ns.Print(msg, value)
    end
end

-- Nothing is queued and no batch goes on: say what was made when the queue was worked off (not when you emptied it)
local function FinishRun()
    local made = run.done and ns.RunText(run)
    run = ns.NewRun()
    if not made then
        return
    end
    ns.Print(L.DONE, made)
    CallDone()
    Trace("queue done: " .. made)
    P.note = string_format(L.STATUS_DONE, made)
end

-- A successful cast of yours: a queued recipe's craft leaves the queue; the last one ends the run, or the last one of a
-- batch that goes on beyond the queue
local function OnSpellSucceeded(spellID)
    if IsSecret(spellID) or type(spellID) ~= "number" then
        return
    end
    recentCasts[#recentCasts + 1] = spellID
    if #recentCasts > DEBUG_CASTS then
        table_remove(recentCasts, 1)
    end
    -- the run's own batch counts its casts (a batch that makes fewer than asked for ended early)
    local ofBatch = ns.RunnerCast(P.runner, "success", spellID, GetTime())
    local row, _, done = ns.OnCrafted(P.queue, run, spellID, ofBatch)
    if not row and not ofBatch then
        return
    end
    if row then
        ns.SpaceCrafted()
    end
    if done then
        run.done = true
    end
    if #P.queue == 0 then
        if ns.CastsBeyond(P.runner, P.queue) then
            -- the game goes on with the batch: the run ends after it
            P.runner.stopping = true
        else
            FinishRun()
            ns.EndRun()
        end
    end
    ns.RequestRefresh()
end

-- Handed on to the files after this one
P.recentCasts = recentCasts
P.CastsLeft = CastsLeft
P.UnmetRequirement = UnmetRequirement
P.CraftsBeyond = CraftsBeyond
P.World = World
P.RowText = RowText
P.CallAlert = CallAlert
P.PrintStep = PrintStep
P.FinishRun = FinishRun
P.OnSpellSucceeded = OnSpellSucceeded
