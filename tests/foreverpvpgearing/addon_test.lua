local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing loaded whole on stubs, its files in the .toc's order (FRV-675): the saved settings' defaults and
-- cleanup, the table per character, /fpg and /fpg debug with values the client hides; and the shipped reward data
-- (FRV-676). What the live client answers is the in-game test's job.


local Load, Has, SECRET = P.Load, P.Has, P.SECRET

-- What /fpg <text> prints, one string without the color codes
local function Type(env, text)
    env.printed = {}
    env.SlashCmdList.FPG(text)
    return P.Plain(env)
end

H.test("a first login: the defaults, the version and the character's table", function()
    local ns, env = Load()
    H.same(env.ForeverPvPGearingSettings, P.Settings(ns), "settings")
    for _, alert in ipairs(ns.ALERTS) do H.eq(ns.DEFAULTS[alert.key], true, alert.name .. " is on") end
    H.same(env.ForeverPvPGearingDB, { version = 1, characters = { ["6842-Elfiehu Ntress"] = { guid = "Player-6842-0B57A1" } },
        prices = {} }, "data")
    H.eq(#env.printed, 0, "no loaded line of its own")
    H.eq(env.SLASH_FPG1, "/fpg", "slash command")
    H.eq(env.pageName, "PvP Gearing", "settings page")
    H.eq(ns.GetCharacter(), env.ForeverPvPGearingDB.characters["6842-Elfiehu Ntress"], "this character's table")
end)

H.test("the saved settings: a wrong value back to its default, an unknown one left alone, off stays off", function()
    local ns, env = Load({ enabled = "yes", old = 5 })
    H.same(env.ForeverPvPGearingSettings, P.Settings(ns, { old = 5 }), "cleaned")
    _, env = Load({ enabled = false, trinketFirst = false, alertSound = false })
    H.same(env.ForeverPvPGearingSettings, P.Settings(ns, { enabled = false, trinketFirst = false, alertSound = false }),
        "kept")
    _, env = Load("broken", "broken")
    H.same(env.ForeverPvPGearingSettings, P.Settings(ns), "no table")
    H.same(env.ForeverPvPGearingDB.version, 1, "no table of data")
end)

H.test("the saved data: a character's table is created once and kept, a newer build's data too", function()
    local mine, other = { note = 1 }, { note = 2 }
    local ns, env = Load(nil, { version = 7, characters = { ["6842-Elfiehu Ntress"] = mine, ["1-Bank"] = other },
        later = true })
    H.eq(ns.GetCharacter(), mine, "kept")
    H.same(mine, { note = 1, guid = "Player-6842-0B57A1" }, "tied to the character")
    H.same(other, { note = 2 }, "another character's is left alone")
    H.same(env.ForeverPvPGearingDB, { version = 7, characters = { ["6842-Elfiehu Ntress"] = mine, ["1-Bank"] = other },
        prices = {}, later = true }, "nothing lost")
end)

H.test("no table for a character the client does not name", function()
    for _, read in ipairs({ function() return SECRET end, function() return "Unknown" end, function() end,
        function() return "Elfiehu", SECRET end }) do
        local ns, env = Load(nil, nil, function(env)
            env.UNKNOWNOBJECT = "Unknown"
            env.UnitNameUnmodified = read
        end)
        H.eq(ns.GetCharacter(), nil, "no character")
        H.same(env.ForeverPvPGearingDB.characters, {}, "nothing saved")
        -- created as soon as the client names it
        env.UnitNameUnmodified = function() return "Elfiehu" end
        H.eq(ns.GetCharacter(), env.ForeverPvPGearingDB.characters["6842-Elfiehu"], "then created")
        H.eq(ns.GetCharacter() ~= nil, true, "and there")
    end
    local ns = Load(nil, nil, function(env) env.UnitGUID = function() return SECRET end end)
    H.eq(ns.GetCharacter(), nil, "a hidden GUID")
    H.eq(ns.CharacterKey("Player-12-00AB", "Kavi"), "12-Kavi", "a name without a surname")
end)

H.test("/fpg on and off, help and the errors", function()
    local _, env = Load()
    Has(Type(env, "on"), "[FPG] Forever PvP Gearing is already enabled")
    Has(Type(env, " OFF "), "[FPG] Forever PvP Gearing disabled")
    H.eq(env.ForeverPvPGearingSettings.enabled, false, "off")
    Has(Type(env, "off"), "already disabled")
    Has(Type(env, "on"), "[FPG] Forever PvP Gearing enabled")
    H.eq(env.ForeverPvPGearingSettings.enabled, true, "on")
    local help = Type(env, "help")
    Has(help, "/fpg debug - ")
    H.eq(Type(env, ""), "", "the bare command is the window")
    Has(Type(env, "dance"), "[FPG] Failed to find subcommand 'dance'. Use /fpg help to see available commands")
    Has(Type(env, "on now"), "[FPG] Failed to execute command. Wrong number of arguments for 'on' (expected 0)")
    H.eq(env.ForeverPvPGearingSettings.enabled, true, "an error changes nothing")
end)

-- A client that answers everything /fpg debug asks
local function Answers(env)
    env.C_MajorFactions = { GetMajorFactionProgressionInfo = function(id)
        H.eq(id, 2800, "the PvP faction")
        return { renownLevel = 5, renownReputationEarned = 1200, renownLevelThreshold = 4500,
            currentWeekProgressiveMaxLevel = 9 }
    end }
    env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
        H.eq(id, 1792, "Honor")
        return { quantity = 2345, maxQuantity = 15000 }
    end }
    local counts = { [20558] = 3, [20559] = 4, [20560] = 0, [274895] = 7 }
    env.C_Item = { GetItemCount = function(id, bank) return counts[id] + (bank and 10 or 0) end }
    env.Enum = { AddOnRestrictionType = { Combat = 0, Encounter = 1, PvPMatch = 3 } }
    env.active = {}
    env.C_RestrictedActions = { IsAddOnRestrictionActive = function(kind) return env.active[kind] or false end }
end

H.test("/fpg debug prints the rank, Honor, marks and restrictions", function()
    local _, env = Load(nil, nil, Answers)
    local text = Type(env, "debug")
    Has(text, "Forever PvP Gearing v0.0.0-test is on")
    Has(text, "rank: 5, Rank Points 1200 of 4500, this week's cap reaches rank 9")
    Has(text, "Honor: 2345 of 15000")
    Has(text, "marks: Warsong Gulch 3 (with the bank 13), Arathi Basin 4 (with the bank 14), "
        .. "Alterac Valley 0 (with the bank 10), Darkspear Islands 7 (with the bank 17)")
    Has(text, "AddOn restrictions: none")
    env.active = { [3] = true, [0] = true }
    Has(Type(env, "debug"), "AddOn restrictions: Combat, PvPMatch")
end)

H.test("/fpg debug with hidden values, no answers and missing functions", function()
    local _, env = Load(nil, nil, Answers)
    env.C_MajorFactions.GetMajorFactionProgressionInfo = function()
        return { renownLevel = SECRET, renownReputationEarned = SECRET, renownLevelThreshold = 4500 }
    end
    env.C_CurrencyInfo.GetCurrencyInfo = function() return SECRET end
    env.C_Item.GetItemCount = function() return SECRET end
    env.active = { [1] = SECRET }
    local text = Type(env, "debug")
    Has(text, "rank: secret, Rank Points secret of 4500, this week's cap reaches rank nil")
    Has(text, "Honor: secret")
    Has(text, "Warsong Gulch secret (with the bank secret)")
    Has(text, "AddOn restrictions: Encounter (secret)")
    env.C_MajorFactions.GetMajorFactionProgressionInfo = function() end
    env.C_CurrencyInfo.GetCurrencyInfo = function() end
    text = Type(env, "debug")
    Has(text, "rank: the game does not tell it now")
    Has(text, "Honor: the game does not tell it now")
    env.C_MajorFactions, env.C_CurrencyInfo, env.C_Item, env.C_RestrictedActions = nil, nil, nil, nil
    text = Type(env, "debug")
    for _, line in ipairs({ "rank: missing", "Honor: missing", "marks: missing", "AddOn restrictions: missing" }) do
        Has(text, line)
    end
end)

H.test("the settings page's checkbox follows and sets the setting", function()
    local _, env = Load()
    local box = env.ForeverPvPGearingSettingsenabled
    Type(env, "off")
    H.eq(box.checked, false, "after /fpg off")
    box.checked = true
    box.scripts.OnClick(box)
    H.eq(env.ForeverPvPGearingSettings.enabled, true, "ticked")
end)

H.test("the settings page's trinket checkbox, weights and Defaults", function()
    local ns, env = Load()
    local box, dropdown = env.ForeverPvPGearingSettingstrinketFirst, env.ForeverPvPGearingSettingsWeights
    function dropdown:OverrideText(text) self.shown = text end
    Type(env, "trinket")
    H.eq(box.checked, false, "after /fpg trinket")
    box.checked = true
    box.scripts.OnClick(box)
    H.eq(env.ForeverPvPGearingSettings.trinketFirst, true, "ticked")
    Type(env, "weights caster damage")
    H.eq(dropdown.shown, "Caster damage (built-in)", "after /fpg weights")
    ns.SetWeights(ns.WeightsList()[5])
    H.same(ns.GetCharacter().weights, { profile = "healer" }, "picked in the menu")
    Type(env, "trinket")
    -- an alert by its name, its checkbox, and what goes with the aim's alert
    Has(Type(env, "alerts"), "aim - Your aim can be bought: on")
    Has(Type(env, "alerts aim"), "[FPG] Your aim can be bought: off")
    H.eq(env.ForeverPvPGearingSettings.alertAim, false, "switched")
    H.eq(env.ForeverPvPGearingSettingsalertAim.checked, false, "its checkbox")
    Has(Type(env, "alerts loud"), "Failed to find the alert 'loud'")
    local marks = env.ForeverPvPGearingSettingsalertMarks
    marks.checked = false
    marks.scripts.OnClick(marks)
    H.eq(env.ForeverPvPGearingSettings.alertMarks, false, "unticked")
    Type(env, "off")
    P.Confirm(env, "Defaults")
    H.same(env.ForeverPvPGearingSettings, P.Settings(ns, { enabled = false }), "Defaults, but for the switch")
    H.same(ns.GetCharacter().weights, { profile = "healer" }, "the weights are the character's own")
end)

H.test("the shipped reward data: the Alliance hunter's pairs, and every reward whole", function()
    local ns = Load()
    local pairsOfHunter = { [272737] = 272774, [272736] = 272777, [272734] = 272775, [272735] = 272776,
        [272713] = 272771, [272715] = 272772, [272830] = 272770, [272712] = 272773 }
    for blue, epic in pairs(pairsOfHunter) do
        H.eq(ns.ITEMS[blue].epic, epic, "the epic piece of " .. blue)
        for _, id in ipairs({ blue, epic }) do
            H.eq(ns.ITEMS[id].faction, "Alliance", "faction of " .. id)
            H.eq(ns.ITEMS[id].classes, ns.CLASS_BITS.HUNTER, "class of " .. id)
        end
        H.eq(ns.ITEMS[blue].slot, ns.ITEMS[epic].slot, "slot of " .. blue)
    end
    -- per class, faction and armor slot one blue piece at least, each with an epic one of its own
    local seen, taken = {}, {}
    for id, item in pairs(ns.ITEMS) do
        H.eq(item.faction == "Alliance" or item.faction == "Horde", true, "faction of " .. id)
        H.eq((ns.SEALS[item.slot] or ns.RANKS[item.slot]) ~= nil, true, "the rank of " .. id .. "'s slot")
        if ns.SEALS[item.slot] and item.quality == 3 then
            local epic = ns.ITEMS[item.epic]
            H.eq(epic.quality .. epic.slot .. epic.faction .. epic.classes, 4 .. item.slot .. item.faction .. item.classes,
                "the epic piece of " .. id)
            H.eq(taken[item.epic], nil, "an epic piece of one blue one")
            taken[item.epic] = true
            seen[item.classes .. item.faction .. item.slot] = true
        end
        if item.set then
            local listed = false
            for _, piece in ipairs(ns.SETS[item.set].pieces) do listed = listed or piece == id end
            H.eq(listed, true, id .. " in its set")
        end
    end
    for class, bit in pairs(ns.CLASS_BITS) do
        for _, faction in ipairs({ "Alliance", "Horde" }) do
            for slot in pairs(ns.SEALS) do
                H.eq(seen[bit .. faction .. slot], true, class .. " " .. faction .. " " .. slot)
            end
        end
    end
    for set, data in pairs(ns.SETS) do
        for _, piece in ipairs(data.pieces) do H.eq(ns.ITEMS[piece].set, set, "the set of " .. piece) end
    end
    for _, mark in ipairs(ns.MARKS) do
        H.eq(ns.L.BATTLEGROUNDS[mark.battleground] ~= nil, true, "a name for battleground " .. mark.battleground)
    end
end)
