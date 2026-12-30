local H = require("harness")

-- ForeverSpecBars' pure logic (Core.lua, FRV-931): the spells a macro's text names, whether a macro on the bars
-- goes (none of its spells known now, one known in another talent spec), which macro a slot or a record means (by
-- name, by body when several share a name), what happens to a record when its talent spec returns (the slot empty,
-- filled since, the macro deleted), when a waiting run is due, the chat lines and the cleanup of the saved data.

local ns = H.LoadAddon("addons/ForeverSpecBars", { "Locale.lua", "Core.lua" })

local function Plain(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The names a macro's text gives, in order
local function Names(body)
    local names = {}
    for i, spell in ipairs(ns.ParseMacro(body)) do
        names[i] = spell.name
    end
    return names
end

H.test("a macro's spells come from its #showtooltip, /cast and /use lines", function()
    H.same(Names("#showtooltip Repentance\n/cast Repentance"), { "repentance" }, "named twice, listed once")
    H.same(Names("#show Divine Favor\n/cast Holy Light"), { "divine favor", "holy light" })
    H.same(Names("/use Holy Shock"), { "holy shock" })
    H.same(Names("/CAST Holy Shock\r\n/Cast Flash of Light\r\n"), { "holy shock", "flash of light" },
        "commands in any case, Windows line ends")
    H.same(Names("/spell Seal of Command"), { "seal of command" })
    H.same(Names("/cast !Auto Shot"), { "auto shot" }, "a toggled spell kept on")
end)

H.test("conditions and alternatives are resolved to each spell", function()
    H.same(Names("/cast [mod:shift,@focus] Holy Shock; [help][@player] Flash of Light; Holy Light"),
        { "holy shock", "flash of light", "holy light" })
    H.same(Names("#showtooltip [mod] Repentance; Hammer of Justice"), { "repentance", "hammer of justice" })
    H.same(Names("/cast [nomod]"), {}, "a condition without a spell")
    H.same(Names("/cast [mod"), {}, "an unclosed condition names nothing")
end)

H.test("a rank goes from a spell's name, a part of the name stays", function()
    local spells = ns.ParseMacro("/cast Holy Light(Rank 3)\n/cast Faerie Fire (Feral)()\n/cast Flash of Light()")
    H.eq(spells[1].name, "holy light")
    H.eq(spells[1].token, "Holy Light(Rank 3)", "the text as written, for the game")
    H.eq(spells[2].name, "faerie fire (feral)")
    H.eq(spells[3].name, "flash of light")
    H.same(Names("/cast Faerie Fire (Feral)"), { "faerie fire (feral)" })
end)

H.test("sequences and random casts list every spell, without the reset rule", function()
    H.same(Names("/castsequence reset=target/5 Judgement, Holy Shock, null"), { "judgement", "holy shock" })
    H.same(Names("/castsequence [combat] reset=10 Seal of Command, Judgement"), { "seal of command", "judgement" })
    H.same(Names("/castrandom Frostbolt, Fireball"), { "frostbolt", "fireball" })
    H.same(Names("/userandom Brown Horse, Pinto"), { "brown horse", "pinto" })
end)

H.test("lines without a spell give none", function()
    H.same(Names("/say Hello there\n/script DoEmote('wave')"), {})
    H.same(Names("/use 13\n/use 0 1\n/use item:5512\n#showtooltip"), {}, "slots, bag slots and item IDs")
    H.same(Names("/equip Arcanite Reaper\n/target Hogger\n/stopcasting"), {})
    H.same(Names(""), {})
    H.same(Names(nil), {}, "no text at all")
    H.same(Names("/castsequence reset=5 null"), {})
end)

H.test("a macro goes only when no spell is known now and one is known in another talent spec", function()
    local others = { { group = 1, known = { repentance = true, ["holy shock"] = true } } }
    local verdict, detail = ns.Decide({ "repentance" }, {}, others)
    H.eq(verdict, "take")
    H.eq(detail, 1, "the talent spec it belongs to")
    verdict, detail = ns.Decide({ "repentance" }, { repentance = true }, others)
    H.eq(verdict, "keep")
    H.eq(detail, "known")
    verdict, detail = ns.Decide({ "hammer of wrath" }, {}, others)
    H.eq(verdict, "keep", "a spell not learned yet is never touched")
    H.eq(detail, "unknown")
    verdict, detail = ns.Decide({}, {}, others)
    H.eq(verdict, "keep")
    H.eq(detail, "nospell", "/say, /script, equipment")
    -- one spell the active spec knows keeps the whole macro
    verdict = ns.Decide({ "holy shock", "flash of light" }, { ["flash of light"] = true }, others)
    H.eq(verdict, "keep")
    -- one of several known in the other spec is enough, the rest may be unknown everywhere
    verdict, detail = ns.Decide({ "healing potion", "holy shock" }, {}, others)
    H.eq(verdict, "take")
    H.eq(detail, 1)
    H.eq(ns.Decide({ "repentance" }, {}, {}), "keep", "no other talent spec")
end)

-- A knownNow function over a set of lower case names
local function Knows(set)
    return function(spell)
        return set[spell.name] == true
    end
end

H.test("every macro of a slot's name must go for the slot's macro to go", function()
    local others = { { group = 2, known = { repentance = true } } }
    local repent = { index = 1, name = "CC", body = "/cast Repentance" }
    local stun = { index = 2, name = "CC", body = "/cast Hammer of Justice" }
    local verdict, detail = ns.Verdict({ repent }, nil, Knows({}), others)
    H.eq(verdict, "take")
    H.eq(detail, 2)
    verdict = ns.Verdict({ repent, stun }, nil, Knows({ ["hammer of justice"] = true }), others)
    H.eq(verdict, "keep", "the name does not tell which of the two the slot holds")
    verdict, detail = ns.Verdict({}, nil, Knows({}), others)
    H.eq(verdict, "keep")
    H.eq(detail, "nomacro")
    -- the spell the client says the slot shows counts with the text's
    verdict, detail = ns.Verdict({ repent }, { name = "repentance", token = "Repentance", id = 20066 },
        function(spell) return spell.id == 20066 end, others)
    H.eq(verdict, "keep", "known by the slot's own spell ID")
    H.eq(detail, "known")
    verdict = ns.Verdict({ { index = 3, name = "Hi", body = "/say hi" } },
        { name = "holy light", token = "Holy Light" }, Knows({ ["holy light"] = true }), others)
    H.eq(verdict, "keep")
end)

H.test("the macro on the cursor is the one at its index, else the only one the slot can mean", function()
    local a = { index = 121, name = "CC", body = "/cast Repentance" }
    local b = { index = 122, name = "CC", body = "/cast Hammer of Justice" }
    local twin = { index = 123, name = "CC", body = "/cast Repentance" }
    local other = { index = 5, name = "Heal", body = "/cast Holy Light" }
    local macros = { other, a, b, twin }
    H.eq(ns.PickedMacro(macros, { a, b }, 122), b)
    H.eq(ns.PickedMacro(macros, { a, b }, 5), other, "the cursor decides, also against the slot's name")
    H.eq(ns.PickedMacro(macros, { a, b }, nil), nil, "two texts, no index: not told")
    H.eq(ns.PickedMacro(macros, { a, twin }, nil), a, "one text: the same to a record")
    H.eq(ns.PickedMacro(macros, { a }, 999), a)
    H.eq(ns.PickedMacro(macros, {}, nil), nil)
end)

H.test("a record finds its macro by name, and by body when several share the name", function()
    local macros = {
        { index = 1, name = "Repent", body = "/cast Repentance" },
        { index = 2, name = "CC", body = "/cast Hammer of Justice" },
        { index = 121, name = "CC", body = "/cast Repentance" }
    }
    H.eq(ns.FindMacro(macros, "Repent", "/cast Repentance").index, 1)
    H.eq(ns.FindMacro(macros, "Repent", "an older text").index, 1, "one of the name: found, also after an edit")
    H.eq(ns.FindMacro(macros, "CC", "/cast Repentance").index, 121)
    H.eq(ns.FindMacro(macros, "CC", "another text"), nil, "two of the name, neither with the text")
    H.eq(ns.FindMacro(macros, "Gone", "/cast Repentance"), nil)
end)

H.test("a record goes back into its empty slot, waits for one in use, and is given up when its macro is gone", function()
    local macros = {
        { index = 1, name = "Repent", body = "/cast Repentance" },
        { index = 2, name = "CC", body = "/cast Hammer of Justice" },
        { index = 3, name = "CC", body = "/cast Repentance" }
    }
    local record = { slot = 37, name = "Repent", body = "/cast Repentance" }
    local action, detail = ns.PutBack(record, nil, macros)
    H.eq(action, "place")
    H.eq(detail.index, 1)
    -- the slot filled since
    action, detail = ns.PutBack(record, { type = "spell", id = 635 }, macros)
    H.eq(action, "wait")
    H.eq(detail, "filled")
    action, detail = ns.PutBack(record, { type = "macro", id = 9, text = "Heal" }, macros)
    H.eq(action, "wait", "another macro")
    H.eq(detail, "filled")
    action, detail = ns.PutBack({ slot = 37, name = "Old", body = "x" }, { type = "spell", id = 635 }, macros)
    H.eq(action, "drop", "a macro that is gone does not wait for its slot")
    H.eq(detail, "gone")
    -- filled by the swap's push: as good as empty
    action, detail = ns.PutBack(record, { type = "spell", id = 635 }, macros, true)
    H.eq(action, "place")
    H.eq(detail.index, 1)
    action, detail = ns.PutBack({ slot = 37, name = "Old", body = "x" }, { type = "spell", id = 635 }, macros, true)
    H.eq(action, "drop")
    H.eq(detail, "gone")
    -- the macro is there already (the game or the player put it back)
    H.eq(ns.PutBack(record, { type = "macro", id = 1, text = "Repent" }, macros), "there")
    -- the macro deleted
    action, detail = ns.PutBack({ slot = 37, name = "Old", body = "/cast Repentance" }, nil, macros)
    H.eq(action, "drop")
    H.eq(detail, "gone")
    -- two macros with one name: the one with the record's text
    action, detail = ns.PutBack({ slot = 4, name = "CC", body = "/cast Repentance" }, nil, macros)
    H.eq(action, "place")
    H.eq(detail.index, 3)
    -- the client does not tell what the slot holds: nothing happens yet
    action, detail = ns.PutBack(record, false, macros)
    H.eq(action, "wait")
    H.eq(detail, "unreadable")
end)

H.test("the pushes of a swap: those since it and shortly before it, the newest of a slot, only the same spell", function()
    local function NameOf(id)
        return ({ [1] = "bestial wrath", [2] = "intimidation", [3] = "bestial wrath" })[id]
    end
    local function Spell(id)
        return { type = "spell", id = id }
    end
    local pushes = {}
    ns.NotePush(pushes, { slot = 5, spell = 1, name = "bestial wrath", at = 100 }, false)
    H.eq(ns.SwapPush(pushes, 5, Spell(1), NameOf), nil, "no swap yet")
    ns.NotePush(pushes, { slot = 6, spell = 2, name = "intimidation", at = 100 + ns.PUSH_LEAD_SECONDS + 1 }, false)
    H.eq(#pushes, 1, "one too old for the next swap is forgotten")
    ns.StartSwap(pushes, 100 + ns.PUSH_LEAD_SECONDS + 2)
    H.eq(ns.SwapPush(pushes, 5, Spell(1), NameOf), nil)
    H.eq(ns.SwapPush(pushes, 6, Spell(2), NameOf), pushes[1], "shortly before the swap")
    ns.NotePush(pushes, { slot = 7, spell = 1, name = "bestial wrath", at = 500 }, true)
    H.eq(#pushes, 2, "the swap's own are kept until its run is over")
    H.eq(ns.SwapPush(pushes, 7, Spell(1), NameOf), pushes[2])
    H.eq(ns.SwapPush(pushes, 7, Spell(3), NameOf), pushes[2], "another rank of it")
    H.eq(ns.SwapPush(pushes, 7, Spell(2), NameOf), nil, "another spell")
    H.eq(ns.SwapPush(pushes, 7, Spell(9), NameOf), nil, "a spell without a name")
    H.eq(ns.SwapPush(pushes, 7, { type = "macro", id = 1 }, NameOf), nil)
    H.eq(ns.SwapPush(pushes, 7, nil, NameOf), nil)
    H.eq(ns.SwapPush(pushes, 7, false, NameOf), nil)
    H.eq(ns.SwapPush(pushes, 8, Spell(1), NameOf), nil, "another slot")
    ns.NotePush(pushes, { slot = 7, spell = 2, name = "intimidation", at = 501 }, true)
    H.eq(ns.SwapPush(pushes, 7, Spell(1), NameOf), nil, "the slot's newest push counts")
end)

H.test("pushed spells need a moment to land in their slots", function()
    local pushes = {}
    H.eq(ns.PushesLanded(pushes, 100), true)
    ns.NotePush(pushes, { slot = 7, spell = 1, at = 100 }, true)
    ns.NotePush(pushes, { slot = 8, spell = 2, at = 101 }, true)
    H.eq(ns.PushesLanded(pushes, 100 + ns.PUSH_LAND_SECONDS), false, "the last one is still on its way")
    H.eq(ns.PushesLanded(pushes, 101 + ns.PUSH_LAND_SECONDS), true)
end)

H.test("a macro casts the spells of its commands, not one it only shows", function()
    H.eq(ns.CastsSpell("#showtooltip\n/cast [@pet] Bestial Wrath(Rank 1); Intimidation", "bestial wrath"), true)
    H.eq(ns.CastsSpell("#showtooltip Bestial Wrath\n/cast Intimidation", "bestial wrath"), false)
    H.eq(ns.CastsSpell("/say Bestial Wrath", "bestial wrath"), false)
    H.eq(ns.CastsSpell("/cast Bestial Wrath", nil), false)
end)

H.test("a talent spec holds one record per slot and macro name", function()
    local held = {}
    H.eq(ns.AddHeld(held, 1, { slot = 37, name = "Repent", body = "a" }), nil)
    ns.AddHeld(held, 1, { slot = 4, name = "Shock", body = "b" })
    local replaced = ns.AddHeld(held, 1, { slot = 37, name = "Repent", body = "c" })
    H.eq(replaced.body, "a", "the older record of the same macro comes out")
    H.eq(#held[1], 2)
    H.eq(ns.AddHeld(held, 1, { slot = 37, name = "Favor", body = "e" }), nil, "another macro's record stays")
    H.eq(#held[1], 3)
    ns.AddHeld(held, 2, { slot = 37, name = "Bear", body = "d" })
    H.eq(ns.RemoveHeld(held, 1, 37, "Favor").name, "Favor")
    H.eq(ns.RemoveHeld(held, 1, 37, "Favor"), nil)
    H.eq(ns.RemoveHeld(held, 1, 37, "Repent").body, "c")
    H.eq(ns.RemoveHeld(held, 1, 4, "Shock").name, "Shock")
    H.eq(held[1], nil, "a talent spec without a record is gone")
    H.eq(held[2][1].name, "Bear")
    H.eq(ns.RemoveHeld(held, 3, 1, "Bear"), nil)
end)

H.test("a run waits until the bars were quiet, and no longer than the limit", function()
    -- asked at 100, quiet 1 second, at most 10
    H.eq(ns.SettleDue(100.5, 100, nil, 1, 10), false)
    H.eq(ns.SettleDue(101, 100, nil, 1, 10), true)
    H.eq(ns.SettleDue(101, 100, 100.6, 1, 10), false, "a slot changed 0.4 seconds ago")
    H.eq(ns.SettleDue(101.6, 100, 100.6, 1, 10), true)
    H.eq(ns.SettleDue(101, 100, 90, 1, 10), true, "a change before the request does not count")
    H.eq(ns.SettleDue(109.9, 100, 109.5, 1, 10), false)
    H.eq(ns.SettleDue(110, 100, 109.5, 1, 10), true, "the limit")
end)

H.test("the chat line names what a run took off and put back", function()
    H.eq(Plain(ns.Summary({ "Repent" }, {})), "Took 1 macro off (Repent)")
    H.eq(Plain(ns.Summary({ "Repent", "Favor" }, { "Bear" })), "Took 2 macros off (Repent, Favor), put 1 back (Bear)")
    H.eq(Plain(ns.Summary({}, { "Shock", "Favor" })), "Put 2 back (Shock, Favor)")
    H.eq(ns.Summary({}, {}), nil)
    H.eq(Plain(ns.DroppedText({ "Repent", "Old" })),
        "No longer holding Repent (the macro is gone), Old (the macro is gone)")
    H.eq(ns.DroppedText({}), nil)
    H.eq(Plain(ns.WaitingText({ { name = "Repent", slot = 37 }, { name = "Shock", slot = 4 } })),
        "Repent waits: its slot 37 is in use, Shock waits: its slot 4 is in use")
    H.eq(ns.WaitingText({}), nil)
end)

H.test("only the whitelisted action slots and talent specs are valid", function()
    H.eq(ns.ValidSlot(1), true)
    H.eq(ns.ValidSlot(180), true)
    H.eq(ns.ValidSlot(0), false)
    H.eq(ns.ValidSlot(181), false)
    H.eq(ns.ValidSlot(12.5), false)
    H.eq(ns.ValidSlot("12"), false)
    H.eq(ns.ValidSlot(nil), false)
    H.eq(ns.ValidGroup(2), true)
    H.eq(ns.ValidGroup(0), false)
    H.eq(ns.ValidGroup(1.5), false)
end)

H.test("the settings are filled in and cleaned up", function()
    H.same(ns.CleanSettings({}), { enabled = true, restore = true, chat = "changes" })
    H.same(ns.CleanSettings({ enabled = false, restore = "yes", chat = "loud" }),
        { enabled = false, restore = true, chat = "changes" })
    H.same(ns.CleanSettings({ enabled = true, restore = false, chat = "all" }),
        { enabled = true, restore = false, chat = "all" })
    H.eq(ns.CleanSettings({ chat = 3 }).chat, "changes")
end)

H.test("the character's saved data is cleaned: records, remembered spells, the last run, the log", function()
    H.same(ns.CleanCharacter(nil), { version = 1, held = {}, known = {}, last = {}, debug = false, log = {} })
    H.same(ns.CleanCharacter("broken"), { version = 1, held = {}, known = {}, last = {}, debug = false, log = {} })
    local db = ns.CleanCharacter({
        held = {
            [1] = {
                { slot = 40, name = "Favor", body = "/cast Divine Favor", index = 121, told = "yes" },
                { slot = 37, name = "Repent", body = "/cast Repentance", told = true },
                { slot = 181, name = "Outside", body = "x" },
                { slot = 0, name = "Zero", body = "x" },
                { slot = 2.5, name = "Half", body = "x" },
                { slot = 5, name = "", body = "x" },
                { slot = 6, name = "No body" },
                "broken",
                { slot = 37, name = "Later", body = "/cast Holy Shock" }
            },
            [0] = { { slot = 1, name = "Group zero", body = "x" } },
            two = { { slot = 1, name = "Text key", body = "x" } },
            [2] = "broken"
        },
        known = { [1] = { repentance = true, [5] = true, wrong = "yes", [""] = true }, [9] = { x = true }, [2] = 4 },
        last = { { slot = 37, name = "Repent", body = "b", group = 1 }, { slot = 4, name = "No group", body = "b" },
            { slot = 400, name = "Outside", body = "b", group = 1 } },
        debug = true,
        log = { "one", 2, "three" }
    })
    H.same(db.held, { [1] = { { slot = 37, name = "Repent", body = "/cast Repentance", told = true },
        { slot = 37, name = "Later", body = "/cast Holy Shock" },
        { slot = 40, name = "Favor", body = "/cast Divine Favor" } } },
        "valid records only, one per slot and name, by slot, the older one of a slot first, without a macro index")
    H.same(db.known, { [1] = { repentance = true } })
    H.same(db.last, { { slot = 37, name = "Repent", body = "b", group = 1 } })
    H.eq(db.debug, true)
    H.same(db.log, { "one", "three" }, "only the lines that are text")
    -- a log longer than the limit is cut
    local long = {}
    for i = 1, ns.LOG_LIMIT + 50 do
        long[i] = "line " .. i
    end
    H.eq(#ns.CleanCharacter({ log = long }).log, ns.LOG_LIMIT)
end)

H.test("remembered spells that no macro names any more are forgotten", function()
    local known = { [1] = { repentance = true, ["holy shock"] = true }, [2] = { ["old spell"] = true } }
    H.eq(ns.PruneKnown(known, { repentance = true }), 2)
    H.same(known, { [1] = { repentance = true } })
end)

H.test("the debug log stops at its limit and says so", function()
    local log = {}
    for i = 1, ns.LOG_LIMIT - 1 do
        H.eq(ns.AppendLog(log, "line " .. i), true)
    end
    H.eq(ns.AppendLog(log, "one too many"), false)
    H.eq(#log, ns.LOG_LIMIT)
    H.eq(log[ns.LOG_LIMIT]:match("^LOG FULL") ~= nil, true)
    H.eq(ns.AppendLog(log, "later"), false)
    H.eq(#log, ns.LOG_LIMIT)
end)

H.test("a slot's content reads as one text in the log", function()
    H.eq(ns.SlotText(nil), "empty")
    H.eq(ns.SlotText(false), "unreadable")
    H.eq(ns.SlotText({ type = "macro", id = 121, text = "Repent", texture = 134400 }),
        "macro:121:nil 'Repent' texture 134400")
    H.eq(ns.SlotText({ type = "spell", id = 635, subType = "spell" }), "spell:635:spell '' texture nil")
end)
