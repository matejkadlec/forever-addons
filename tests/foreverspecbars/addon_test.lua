local H = require("harness")

-- ForeverSpecBars against a fake client (ForeverSpecBars.lua, FRV-931): a swap takes the macros of the other talent
-- spec's spells off the bars and the way back returns them; what is never touched (macros of spells known now,
-- without a spell, of spells no spec has learned, anything that is no macro, slots outside the whitelist); the
-- waits (combat, a full cursor, spells not told yet); the put-back's cases (slot in use, macro deleted, macro
-- indices shifted, two macros of one name); /fsb off, undo, status and debug.

local FOLDER = "addons/ForeverSpecBars"

local SPELLS = {
    [635] = "Holy Light", [19750] = "Flash of Light", [20066] = "Repentance", [20473] = "Holy Shock",
    [20216] = "Divine Favor", [853] = "Hammer of Justice", [24275] = "Hammer of Wrath"
}

local function Plain(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The chat lines that contain a text
local function Printed(env, text)
    local found = {}
    for _, line in ipairs(env.printed) do
        if Plain(line):find(text, 1, true) then
            found[#found + 1] = Plain(line)
        end
    end
    return found
end

-- A fake client: two talent specs, spec 1 (Retribution) knows Repentance, spec 2 (Holy) knows Holy Shock and
-- Divine Favor, both know the trained spells; nobody has learned Hammer of Wrath.
--   c.slots[slot]: { macro = index } or { spell = id }; c.macros[index]: { name, body }; c.cursor: what it holds
--   c.calls: every PickupAction / PlaceAction / PickupMacro, which fail the test in combat or outside the whitelist
local function Client(env)
    local c = {
        group = 1, groups = 2, combat = false, book = true, text = true, calls = {},
        knows = {
            [1] = { [635] = true, [19750] = true, [853] = true, [20066] = true },
            [2] = { [635] = true, [19750] = true, [853] = true, [20473] = true, [20216] = true }
        },
        -- the talents bought per spec (their spells); nil: the client tells no talents
        talents = nil,
        macros = {
            [1] = { "Heal", "#showtooltip\n/cast [mod] Flash of Light; Holy Light" },
            [2] = { "Hi", "/say Hello" },
            [121] = { "Repent", "#showtooltip Repentance\n/cast Repentance" },
            [122] = { "Shock", "/cast [@mouseover,help][] Holy Shock" },
            [123] = { "Wrath", "/cast Hammer of Wrath" }
        },
        slots = {
            [1] = { spell = 635 },
            [2] = { macro = 1 },
            [3] = { macro = 2 },
            [37] = { macro = 121 },
            [40] = { macro = 122 },
            [61] = { macro = 123 },
            [180] = { macro = 121 }
        }
    }
    local function Guard(name, slot)
        c.calls[#c.calls + 1] = name .. " " .. tostring(slot)
        assert(not c.combat, name .. " in combat")
        if name ~= "PickupMacro" then
            assert(type(slot) == "number" and slot >= 1 and slot <= 180, name .. " outside the whitelist: " .. tostring(slot))
        end
    end
    local function SlotGuard(slot)
        assert(type(slot) == "number" and slot >= 1 and slot <= 180, "slot outside the whitelist read: " .. tostring(slot))
    end
    env.GetTimePreciseSec = function() return env.clock end
    env.InCombatLockdown = function() return c.combat end
    env.UnitClass = function() return "Paladin", "PALADIN" end
    env.GetNumSpecGroups = function() return c.groups end
    env.C_SpecializationInfo = {
        GetActiveSpecGroup = function() return c.group end,
        GetCombatConfigIDForSpecGroup = function(group) return c.talents and c.talents[group] and 1000 + group or nil end
    }
    -- one tree; a node per spell ID, bought when the spec's talent list names it
    env.C_Traits = {
        GetConfigInfo = function(configID) return { treeIDs = { 7 }, usesSharedActionBars = false, id = configID } end,
        GetTreeNodes = function() return { 20066, 20473, 20216 } end,
        GetNodeInfo = function(configID, nodeID)
            local bought = false
            for _, id in ipairs(c.talents[configID - 1000]) do
                bought = bought or id == nodeID
            end
            return { ranksPurchased = bought and 1 or 0, activeRank = 0, entryIDs = { nodeID } }
        end,
        GetEntryInfo = function(_, entryID) return { definitionID = entryID } end,
        GetDefinitionInfo = function(definitionID) return { spellID = definitionID } end
    }
    env.C_SpellBook = {
        GetNumSpellBookSkillLines = function() return c.book and 2 or 0 end,
        GetSpellBookSkillLineInfo = function(index) return { numSpellBookItems = index == 2 and 6 or 0 } end,
        IsSpellKnown = function(id) return c.book and c.knows[c.group][id] == true end,
        FindBaseSpellByID = function(id) return id end
    }
    env.C_Spell = {
        -- a name resolves only for a spell the player knows, as in the client
        GetSpellIDForSpellIdentifier = function(text)
            for id, name in pairs(SPELLS) do
                if c.book and name:lower() == tostring(text):lower() and c.knows[c.group][id] then
                    return id
                end
            end
        end,
        GetSpellName = function(id) return SPELLS[id] end,
        GetOverrideSpell = function(id) return id end
    }
    env.GetNumMacros = function()
        local account, character = 0, 0
        for index in pairs(c.macros) do
            if index <= 120 then account = account + 1 else character = character + 1 end
        end
        return account, character
    end
    env.GetMacroInfo = function(index)
        local macro = c.macros[index]
        if macro then
            return macro[1], 134400, macro[2]
        end
    end
    env.C_ActionBar = {
        HasAction = function(slot)
            SlotGuard(slot)
            return c.slots[slot] ~= nil and not (c.hidden and c.hidden[slot])
        end,
        GetActionText = function(slot)
            SlotGuard(slot)
            local held = c.slots[slot]
            if c.text and held and held.macro and c.macros[held.macro] then
                return c.macros[held.macro][1]
            end
        end,
        GetActionTexture = function() return 134400 end
    }
    env.GetActionInfo = function(slot)
        SlotGuard(slot)
        local held = c.slots[slot]
        if not held or (c.hidden and c.hidden[slot]) then
            return nil
        end
        if held.macro then
            return "macro", held.macro, nil
        end
        return "spell", held.spell, "spell"
    end
    env.GetCursorInfo = function()
        if not c.cursor then
            return nil
        end
        if c.cursor.macro then
            return "macro", c.cursor.macro
        end
        return c.cursor.kind or "spell", c.cursor.spell
    end
    env.ClearCursor = function() c.cursor = nil end
    env.PickupAction = function(slot)
        Guard("PickupAction", slot)
        c.cursor, c.slots[slot] = c.slots[slot], c.cursor
    end
    env.PlaceAction = function(slot)
        Guard("PlaceAction", slot)
        c.cursor, c.slots[slot] = c.slots[slot], c.cursor
    end
    env.PickupMacro = function(index)
        Guard("PickupMacro", index)
        if c.macros[index] then
            c.cursor = { macro = index }
        end
    end
    return c
end

-- The AddOn loaded over the fake client, logged in, the login's run done. setup(c, env) changes the client and
-- the saved data first
local function Load(setup)
    local c
    local ns, env = H.LoadAddon(FOLDER, { "Locale.lua", "Core.lua", "ForeverSpecBarsClient.lua", "ForeverSpecBars.lua",
        "SettingsPanel.lua" },
        function(e)
            c = Client(e)
            if setup then
                setup(c, e)
            end
        end)
    env.FireEvent("ADDON_LOADED", "ForeverSpecBars")
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    return ns, env, c
end

-- Let the bars settle: the quiet time passes and the frame's OnUpdate runs the waiting run
local function Settle(ns, env, seconds)
    env.clock = env.clock + (seconds or 2)
    local onUpdate = ns.engine.scripts.OnUpdate
    if onUpdate then
        onUpdate(ns.engine, 0)
    end
end

-- Swap the talent spec the way the client reports it
local function Swap(ns, env, c, group)
    local before = c.group
    c.group = group
    env.FireEvent("ACTIVE_TALENT_GROUP_CHANGED", group, before)
    env.FireEvent("SPELLS_CHANGED")
    Settle(ns, env)
end

-- What a slot holds, as text
local function Slot(c, slot)
    local held = c.slots[slot]
    if not held then
        return "empty"
    end
    return held.macro and ("macro " .. c.macros[held.macro][1]) or ("spell " .. held.spell)
end

H.test("a swap takes the macros of the other spec's spells off, the way back returns them", function()
    local ns, env, c = Load()
    Settle(ns, env)
    -- the login in spec 1: Holy Shock is known in no spec the AddOn has seen yet, so nothing goes
    H.eq(Slot(c, 40), "macro Shock")
    H.eq(#Printed(env, "Took"), 0)
    Swap(ns, env, c, 2)
    H.eq(Slot(c, 37), "empty", "Repentance's macro is off the bar")
    H.eq(Slot(c, 180), "empty", "also on the last slot of the whitelist")
    H.eq(Slot(c, 40), "macro Shock", "the active spec's own macro stays")
    H.eq(Slot(c, 2), "macro Heal", "a macro of trained spells stays")
    H.eq(Slot(c, 3), "macro Hi", "a macro without a spell stays")
    H.eq(Slot(c, 61), "macro Wrath", "a macro of a spell no spec has learned stays")
    H.eq(Slot(c, 1), "spell 635", "a spell is never touched")
    H.eq(c.cursor, nil)
    H.same(env.ForeverSpecBarsDB.held, { [1] = {
        { slot = 37, name = "Repent", body = "#showtooltip Repentance\n/cast Repentance" },
        { slot = 180, name = "Repent", body = "#showtooltip Repentance\n/cast Repentance" } } })
    H.eq(#Printed(env, "[FSB] Took 2 macros off (Repent, Repent)"), 1)
    -- back in spec 1: Repent returns, and now Holy Shock's macro goes (seen known in spec 2)
    Swap(ns, env, c, 1)
    H.eq(Slot(c, 37), "macro Repent")
    H.eq(Slot(c, 180), "macro Repent")
    H.eq(Slot(c, 40), "empty")
    H.eq(#Printed(env, "[FSB] Took 1 macro off (Shock), put 2 back (Repent, Repent)"), 1)
    H.same(env.ForeverSpecBarsDB.held, { [2] = { { slot = 40, name = "Shock",
        body = "/cast [@mouseover,help][] Holy Shock" } } })
    -- and once more: everything is where it was
    Swap(ns, env, c, 2)
    H.eq(Slot(c, 40), "macro Shock")
    H.eq(Slot(c, 37), "empty")
    H.eq(c.cursor, nil)
end)

H.test("the other spec's talents count from the first login on", function()
    local ns, env, c = Load(function(client)
        client.talents = { [1] = { 20066 }, [2] = { 20473, 20216 } }
    end)
    Settle(ns, env)
    H.eq(Slot(c, 40), "empty", "Holy Shock is a talent bought in spec 2")
    H.eq(Slot(c, 37), "macro Repent")
    H.eq(#Printed(env, "Took 1 macro off (Shock)"), 1)
    H.eq(env.ForeverSpecBarsDB.held[2][1].slot, 40)
end)

H.test("a talent bought in both specs is known now, whatever the spell book says", function()
    local ns, env, c = Load(function(client)
        client.talents = { [1] = { 20066, 20473 }, [2] = { 20473, 20216 } }
    end)
    Settle(ns, env)
    H.eq(Slot(c, 40), "macro Shock", "spec 1 has bought Holy Shock too")
    H.eq(#env.printed, 0)
end)

H.test("nothing changes in combat; the run happens when the fight ends", function()
    local ns, env, c = Load()
    Settle(ns, env)
    c.combat = true
    env.FireEvent("PLAYER_REGEN_DISABLED")
    Swap(ns, env, c, 2)
    H.eq(Slot(c, 37), "macro Repent", "untouched in combat")
    H.same(c.calls, {}, "no action bar call in combat")
    c.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(Slot(c, 37), "macro Repent", "not before the bars were quiet")
    Settle(ns, env)
    H.eq(Slot(c, 37), "empty")
    H.eq(#Printed(env, "Took 2 macros off"), 1)
end)

H.test("a run waits while the cursor holds something", function()
    local ns, env, c = Load()
    Settle(ns, env)
    c.cursor = { kind = "item", spell = 5512 }
    Swap(ns, env, c, 2)
    H.eq(Slot(c, 37), "macro Repent")
    H.eq(c.cursor.kind, "item", "the cursor's item is left alone")
    H.same(c.calls, {})
    c.cursor = nil
    Settle(ns, env)
    H.eq(Slot(c, 37), "empty", "tried again once the cursor is free")
end)

H.test("before the game has told the spells nothing is taken and nothing remembered", function()
    local ns, env, c = Load(function(client)
        client.book = false
        client.group = 2
        client.talents = { [1] = { 20066 }, [2] = { 20473, 20216 } }
    end)
    Settle(ns, env)
    H.eq(Slot(c, 40), "macro Shock", "Holy Shock only looks unknown: the spell book is empty")
    H.eq(Slot(c, 37), "macro Repent")
    H.same(env.ForeverSpecBarsDB.known, {})
    H.same(c.calls, {})
    -- the spell book arrives
    c.book = true
    env.FireEvent("SPELLS_CHANGED")
    Settle(ns, env)
    H.eq(Slot(c, 37), "empty", "Repentance is spec 1's")
    H.eq(Slot(c, 40), "macro Shock")
    H.eq(env.ForeverSpecBarsDB.known[2]["holy shock"], true)
    H.eq(env.ForeverSpecBarsDB.known[2].repentance, nil)
end)

H.test("a character without a second talent spec is left alone", function()
    local ns, env, c = Load(function(client)
        client.groups = 1
    end)
    Settle(ns, env)
    env.SlashCmdList.FSB("run")
    H.same(c.calls, {})
    H.same(env.ForeverSpecBarsDB.held, {})
    H.eq(#Printed(env, "no second talent spec"), 1)
end)

H.test("a record whose slot is in use, or whose macro is gone, is given up with a chat line", function()
    local ns, env, c = Load()
    Settle(ns, env)
    Swap(ns, env, c, 2)
    -- in spec 2 the player puts a spell into slot 37 and deletes nothing yet
    c.slots[37] = { spell = 19750 }
    Swap(ns, env, c, 1)
    H.eq(Slot(c, 37), "spell 19750", "what the player put there stays")
    H.eq(Slot(c, 180), "macro Repent")
    H.eq(#Printed(env, "No longer holding Repent (its slot 37 is in use)"), 1)
    H.eq(env.ForeverSpecBarsDB.held[1], nil)
    -- Shock went off in spec 1; its macro is deleted before spec 2 returns
    H.eq(Slot(c, 40), "empty")
    c.macros[122] = nil
    Swap(ns, env, c, 2)
    H.eq(Slot(c, 40), "empty")
    H.eq(#Printed(env, "No longer holding Shock (the macro is gone)"), 1)
    H.same(env.ForeverSpecBarsDB.held, { [1] = { { slot = 180, name = "Repent",
        body = "#showtooltip Repentance\n/cast Repentance" } } })
end)

H.test("a slot that turns out to be in use keeps what it holds", function()
    local ns, env, c = Load()
    Settle(ns, env)
    Swap(ns, env, c, 2)
    -- the client reports slot 37 as empty although a spell sits there
    c.slots[37] = { spell = 19750 }
    c.hidden = { [37] = true }
    Swap(ns, env, c, 1)
    H.eq(Slot(c, 37), "spell 19750", "swapped back: the spell is where it was")
    H.eq(c.cursor, nil, "nothing left on the cursor")
    H.eq(env.ForeverSpecBarsDB.held[1][1].slot, 37, "the record waits")
    H.eq(Slot(c, 180), "macro Repent", "the other record went back")
end)

H.test("while the macros are not loaded nothing is given up or forgotten", function()
    local ns, env, c = Load()
    Settle(ns, env)
    Swap(ns, env, c, 2)
    local macros = c.macros
    c.macros = {}
    c.slots[40], c.slots[2], c.slots[3], c.slots[61] = nil, nil, nil, nil
    Swap(ns, env, c, 1)
    H.eq(#env.ForeverSpecBarsDB.held[1], 2, "the records are kept: their macros only look deleted")
    H.eq(env.ForeverSpecBarsDB.known[1].repentance, true, "what spec 1 knows is kept")
    H.eq(#Printed(env, "No longer holding"), 0)
    -- the macros arrive
    c.macros = macros
    env.FireEvent("UPDATE_MACROS")
    Settle(ns, env)
    H.eq(Slot(c, 37), "macro Repent")
end)

H.test("a macro that came off is held even when its slot cannot be read afterwards", function()
    local ns, env, c = Load()
    Settle(ns, env)
    -- the client refuses slot 37 once the macro is off it
    local hasAction = env.C_ActionBar.HasAction
    env.C_ActionBar.HasAction = function(slot)
        if slot == 37 and not c.slots[37] then
            error("not a valid action slot")
        end
        return hasAction(slot)
    end
    Swap(ns, env, c, 2)
    H.eq(Slot(c, 37), "empty")
    H.eq(env.ForeverSpecBarsDB.held[1][1].slot, 37, "held: it would be lost otherwise")
    -- an unreadable slot gets nothing placed into it; readable again, the macro returns
    Swap(ns, env, c, 1)
    H.eq(Slot(c, 37), "empty")
    H.eq(env.ForeverSpecBarsDB.held[1][1].slot, 37)
    env.C_ActionBar.HasAction = hasAction
    env.SlashCmdList.FSB("run")
    H.eq(Slot(c, 37), "macro Repent")
end)

H.test("an empty macro list does not wipe what the specs know", function()
    local ns, env, c = Load()
    Settle(ns, env)
    H.eq(env.ForeverSpecBarsDB.known[1].repentance, true, "seen known at the login")
    c.macros = {}
    c.slots = {}
    env.SlashCmdList.FSB("run")
    H.eq(env.ForeverSpecBarsDB.known[1].repentance, true)
end)

H.test("a macro goes back by its name, also after the macro indices shifted", function()
    local ns, env, c = Load()
    Settle(ns, env)
    Swap(ns, env, c, 2)
    -- a new character macro before it: Repent is macro 122 now, 121 is another
    c.macros[124] = c.macros[123]
    c.macros[123] = c.macros[122]
    c.macros[122] = c.macros[121]
    c.macros[121] = { "Bandage", "/use Heavy Runecloth Bandage" }
    c.slots[40] = { macro = 123 }
    c.slots[61] = { macro = 124 }
    Swap(ns, env, c, 1)
    H.eq(c.slots[37].macro, 122, "the macro named Repent, not the old index")
    H.eq(Slot(c, 37), "macro Repent")
end)

H.test("of two macros with one name the record's own text goes back", function()
    local ns, env, c = Load(function(client)
        client.macros[124] = { "Repent", "/cast Hammer of Justice" }
    end)
    Settle(ns, env)
    Swap(ns, env, c, 2)
    -- the name is shared with a macro the active spec can cast, so the name alone does not let the slot go
    H.eq(Slot(c, 37), "macro Repent")
    H.same(c.calls, {})
    -- with both of the other spec the slot goes, and the cursor tells which of the two it was
    c.macros[124] = { "Repent", "/cast [mod] Repentance" }
    env.SlashCmdList.FSB("run")
    H.eq(Slot(c, 37), "empty")
    H.eq(env.ForeverSpecBarsDB.held[1][1].body, "#showtooltip Repentance\n/cast Repentance")
    Swap(ns, env, c, 1)
    H.eq(c.slots[37].macro, 121)
end)

H.test("without a name from the slot the cursor has to confirm the macro", function()
    local ns, env, c = Load(function(client)
        client.text = false
    end)
    Settle(ns, env)
    Swap(ns, env, c, 2)
    H.eq(Slot(c, 37), "empty", "the slot's index named the macro and the cursor agreed")
    H.eq(env.ForeverSpecBarsDB.held[1][1].name, "Repent")
    Swap(ns, env, c, 1)
    H.eq(Slot(c, 37), "macro Repent")
end)

H.test("with 'Put macros back' off the macros stay held", function()
    local ns, env, c = Load(function(_, e)
        e.ForeverSpecBarsSettings = { restore = false }
    end)
    Settle(ns, env)
    Swap(ns, env, c, 2)
    Swap(ns, env, c, 1)
    H.eq(Slot(c, 37), "empty", "not put back")
    H.eq(#env.ForeverSpecBarsDB.held[1], 2, "still held")
    -- switched on, the next run returns them
    ns.SetRestore(true)
    env.SlashCmdList.FSB("run")
    H.eq(Slot(c, 37), "macro Repent")
end)

H.test("a held macro whose spell the active spec has learned since goes back", function()
    local ns, env, c = Load()
    Settle(ns, env)
    Swap(ns, env, c, 2)
    H.eq(Slot(c, 37), "empty")
    -- spec 2 learns Repentance
    c.knows[2][20066] = true
    env.SlashCmdList.FSB("run")
    H.eq(Slot(c, 37), "macro Repent")
    H.eq(env.ForeverSpecBarsDB.held[1], nil)
end)

H.test("/fsb off puts back every macro it holds, /fsb on runs the rule again", function()
    local ns, env, c = Load()
    Settle(ns, env)
    Swap(ns, env, c, 2)
    H.eq(Slot(c, 37), "empty")
    env.SlashCmdList.FSB("off")
    H.eq(Slot(c, 37), "macro Repent", "as the bars were without the AddOn")
    H.eq(Slot(c, 180), "macro Repent")
    H.same(env.ForeverSpecBarsDB.held, {})
    H.eq(env.ForeverSpecBarsSettings.enabled, false)
    H.eq(#Printed(env, "Forever Spec Bars disabled"), 1)
    -- off: a swap changes nothing
    Swap(ns, env, c, 1)
    Swap(ns, env, c, 2)
    H.eq(Slot(c, 37), "macro Repent")
    env.SlashCmdList.FSB("off")
    H.eq(#Printed(env, "Forever Spec Bars is already disabled"), 1)
    env.SlashCmdList.FSB("on")
    H.eq(Slot(c, 37), "empty")
end)

H.test("/fsb undo puts back what the last run took off", function()
    local ns, env, c = Load()
    Settle(ns, env)
    env.SlashCmdList.FSB("undo")
    H.eq(#Printed(env, "Nothing to undo"), 1)
    Swap(ns, env, c, 2)
    env.SlashCmdList.FSB("undo")
    H.eq(Slot(c, 37), "macro Repent")
    H.eq(Slot(c, 180), "macro Repent")
    H.same(env.ForeverSpecBarsDB.held, {})
    H.eq(#Printed(env, "Put 2 back (Repent, Repent)"), 1)
    H.eq(#Printed(env, "They go off again at the next swap or login"), 1)
    env.SlashCmdList.FSB("undo")
    H.eq(#Printed(env, "Nothing to undo"), 2)
    -- in combat it changes nothing
    env.SlashCmdList.FSB("run")
    H.eq(Slot(c, 37), "empty")
    c.combat = true
    local calls = #c.calls
    env.SlashCmdList.FSB("undo")
    H.eq(#c.calls, calls)
    H.eq(#Printed(env, "cannot change in combat: try again after the fight"), 1)
end)

H.test("the chat level decides what a run says", function()
    local ns, env, c = Load(function(_, e)
        e.ForeverSpecBarsSettings = { chat = "off" }
    end)
    Settle(ns, env)
    Swap(ns, env, c, 2)
    H.eq(Slot(c, 37), "empty")
    H.eq(#env.printed, 0, "off: a run says nothing")
    ns.SetChatLevel("all")
    Swap(ns, env, c, 2)
    H.eq(#Printed(env, "Nothing to change on the action bars"), 1, "all: also a run that changed nothing")
    ns.SetChatLevel("loud")
    H.eq(env.ForeverSpecBarsSettings.chat, "all", "an unknown level changes nothing")
end)

H.test("/fsb shows help, /fsb status what is held, an unknown command an error", function()
    local ns, env, c = Load()
    Settle(ns, env)
    Swap(ns, env, c, 2)
    env.printed = {}
    env.SlashCmdList.FSB("")
    H.eq(#Printed(env, "[FSB] Commands:"), 1)
    for _, command in ipairs({ "on", "off", "status", "run", "undo", "options", "debug", "help" }) do
        H.eq(#Printed(env, "/fsb " .. command .. " - "), 1, command)
    end
    env.printed = {}
    env.SlashCmdList.FSB("status")
    H.eq(#Printed(env, "Forever Spec Bars v0.0.0-test: on"), 1)
    H.eq(#Printed(env, "Talent spec 2 of 2 is active"), 1)
    H.eq(#Printed(env, "Talent spec 1 holds: Repent (slot 37), Repent (slot 180)"), 1)
    H.eq(#Printed(env, "Talent spec 2 (active) holds no macro"), 1)
    env.SlashCmdList.FSB("dance")
    H.eq(#Printed(env, "Failed to find subcommand 'dance'. Use /fsb help to see available commands"), 1)
    env.SlashCmdList.FSB("run now")
    H.eq(#Printed(env, "Failed to execute command. Wrong number of arguments for 'run' (expected 0)"), 1)
end)

H.test("/fsb debug logs the events, the slots that changed and the AddOn's own steps", function()
    local ns, env, c = Load()
    Settle(ns, env)
    env.SlashCmdList.FSB("debug")
    local log = env.ForeverSpecBarsDB.log
    H.eq(env.ForeverSpecBarsDB.debug, true)
    H.eq(log[1]:find("START ForeverSpecBars v0.0.0-test", 1, true) ~= nil, true, log[1])
    H.eq(log[1]:find("class PALADIN, talent specs 2, active 1, spell book loaded", 1, true) ~= nil, true, log[1])
    local function Logged(text)
        local count = 0
        for _, line in ipairs(log) do
            if line:find(text, 1, true) then
                count = count + 1
            end
        end
        return count
    end
    H.eq(Logged("MACRO 121 'Repent': repentance (now yes, other no)"), 1)
    H.eq(Logged("MACROS: 5, 4 of them name a spell"), 1)
    H.eq(Logged("MACRO 2 'Hi'"), 0, "a macro without a spell is not listed")
    H.eq(Logged("SLOT 37 = macro:121:nil 'Repent' texture 134400"), 1)
    Swap(ns, env, c, 2)
    H.eq(Logged("EVENT ACTIVE_TALENT_GROUP_CHANGED(2, 1)"), 1)
    H.eq(Logged("EVENT SPELLS_CHANGED()"), 1)
    H.eq(Logged("CHECK slot 37 'Repent': take 1"), 1)
    H.eq(Logged("CHECK slot 61 'Wrath': keep unknown"), 1)
    H.eq(Logged("TAKE slot 37 'Repent' (macro 121): empty"), 1)
    H.eq(Logged("RUN swap done: took 2 off, put 0 back, gave up 0"), 1)
    -- a slot the game changes is written down with what it held before
    c.slots[5] = { spell = 853 }
    env.FireEvent("ACTIONBAR_SLOT_CHANGED", 5)
    H.eq(Logged("SLOT 5: empty -> spell:853:spell '' texture 134400"), 1)
    -- slot events that change nothing are counted into one line, written before the next line
    env.FireEvent("ACTIONBAR_SLOT_CHANGED", 5)
    env.FireEvent("ACTIONBAR_SLOT_CHANGED", 6)
    H.eq(Logged("SLOT EVENTS without a change"), 0)
    env.FireEvent("UPDATE_MACROS")
    H.eq(Logged("SLOT EVENTS without a change: 2"), 1)
    -- the log goes on over a /reload and stops with /fsb debug
    env.SlashCmdList.FSB("debug")
    H.eq(env.ForeverSpecBarsDB.debug, false)
    H.eq(#Printed(env, "Debug log off"), 1)
    local lines = #log
    env.FireEvent("ACTIONBAR_SLOT_CHANGED", 5)
    H.eq(#log, lines, "off: nothing more is written")
end)

H.test("saved records are cleaned at load and survive a reload", function()
    local ns, env, c = Load(function(client, e)
        client.group = 2
        client.slots[37] = nil
        e.ForeverSpecBarsDB = {
            held = { [1] = { { slot = 37, name = "Repent", body = "#showtooltip Repentance\n/cast Repentance" },
                { slot = 999, name = "Outside", body = "x" } } },
            known = { [1] = { repentance = true } }
        }
    end)
    Settle(ns, env)
    H.eq(#env.ForeverSpecBarsDB.held[1], 2, "slot 37 from the saved data, slot 180 taken now; slot 999 dropped")
    H.eq(Slot(c, 180), "empty")
    Swap(ns, env, c, 1)
    H.eq(Slot(c, 37), "macro Repent", "the saved record went back")
end)
