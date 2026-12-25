local H = require("harness")

-- ForeverCraftQueue's crafting stations without the client (Stations.lua's first part, StationData.lua; FRV-1061): how
-- you stand with a station, the shared cooldown from the game's answer and from your own placement, the saved placement's
-- cleanup, the tooltip's lines and the generated tables. What the panel shows of it: addon_test.lua.

local function Load()
    return H.LoadAddon("addons/ForeverCraftQueue", { "Locale.lua", "Core.lua", "StationData.lua", "Stations.lua" })
end

-- The facts of a Sewing Machine you can place and hold, changed by the fields given ("nil": the field is not known)
local function Facts(change)
    local facts = { name = "Sewing Machine", profession = "Leatherworking", near = false, rank = 300, skill = 300,
        bags = 1, bank = 0 }
    for key, value in pairs(change or {}) do
        if value == "nil" then value = nil end
        facts[key] = value
    end
    return facts
end

H.test("a station's state: near, the skill, the cooldown, in your bags, none", function()
    local ns = Load()
    local cases = {
        { {}, "bags", "you can place the one you have" },
        { { bags = 0 }, "none", "you can place one, but have none" },
        { { bags = 0, bank = 2 }, "none", "one in the bank is not at hand" },
        { { rank = 299 }, "skill", "one point short" },
        { { rank = false }, "skill", "not your profession" },
        { { rank = "nil" }, "bags", "a skill not known is no reason" },
        { { rank = "nil", bags = 0 }, "none", "nor without one" },
        { { cooldown = 2040 }, "cooldown", "with one in the bags" },
        { { cooldown = 2040, bags = 0 }, "cooldown", "and without" },
        { { cooldown = 2040, rank = 10 }, "skill", "the skill comes first: waiting does not help" },
        { { near = true, cooldown = 2040, rank = 10, bags = 0 }, "near", "whoever placed it, nothing is left to do" },
        { { near = "nil", placed = 899, cooldown = 2701 }, "near", "the game does not say: yours stands 15 minutes" },
        { { near = "nil", placed = 900, cooldown = 2700 }, "cooldown", "and is gone after them" },
        { { near = "nil", placed = -5 }, "bags", "a clock set back" },
        { { near = false, placed = 60, cooldown = 3540 }, "cooldown", "the game says you walked away" }
    }
    for _, case in ipairs(cases) do
        H.eq(ns.StationState(Facts(case[1])), case[2], case[3])
    end
end)

H.test("the shared cooldown: the game's answer wins, else an hour from your own placement", function()
    local ns = Load()
    H.eq(ns.CampCooldown(1500, 600), 1500, "the game's, shorter with the Field Guide")
    H.eq(ns.CampCooldown(1500, nil), 1500, "without a placement seen")
    H.eq(ns.CampCooldown(nil, 600), 3000, "only the placement is known")
    H.eq(ns.CampCooldown(nil, 3599), 1, "to its last second")
    H.eq(ns.CampCooldown(nil, 3600), nil, "over")
    H.eq(ns.CampCooldown(nil, nil), nil, "nothing known")
    H.eq(ns.CampCooldown(false, 600), 3000, "'none' right after a login is not believed")
    H.eq(ns.CampCooldown(false, 2700), nil, "it is once the shortest cooldown can be over")
    H.eq(ns.CampCooldown(false, nil), nil, "none")
    H.eq(ns.CampCooldown(nil, -10), nil, "a clock set back")
end)

H.test("the saved placement: kept for its hour, dropped when broken", function()
    local ns = Load()
    H.same(ns.CleanPlaced({ item = 279945, at = 1000, x = 1 }, 4599), { item = 279945, at = 1000 }, "kept")
    H.eq(ns.CleanPlaced({ item = 279945, at = 1000 }, 4600), nil, "its cooldown is over")
    H.eq(ns.CleanPlaced({ item = 279945, at = 1000 }, 999), nil, "from the future")
    for _, broken in ipairs({ 5, {}, { item = "x", at = 1000 }, { item = 279945 }, { item = 279945, at = 0 / 0 } }) do
        H.eq(ns.CleanPlaced(broken, 1000), nil, "broken")
    end
    H.eq(ns.CleanPlaced(nil, 1000), nil, "none")
end)

H.test("the tooltip's lines of a station", function()
    local ns = Load()
    local function Lines(change)
        local facts = Facts(change)
        facts.state = ns.StationState(facts)
        return table.concat(ns.StationLines(facts), " | ")
    end
    H.eq(Lines(), "Sewing Machine: in your bags")
    H.eq(Lines({ bags = 0 }), "Sewing Machine: none in your bags")
    H.eq(Lines({ bags = 0, bank = 1 }), "Sewing Machine: none in your bags (1 in your bank)")
    H.eq(Lines({ rank = 285 }), "Sewing Machine: needs Leatherworking 300 to place (you have 285)")
    H.eq(Lines({ rank = false }), "Sewing Machine: needs Leatherworking 300 to place (you do not have the profession)")
    H.eq(Lines({ cooldown = 2045 }), "Sewing Machine: in your bags | Camp features on cooldown: 34 min")
    H.eq(Lines({ cooldown = 2045, bags = 0 }), "Sewing Machine: none in your bags | Camp features on cooldown: 34 min")
    H.eq(Lines({ cooldown = 2045, near = true }), "Sewing Machine: near you", "the cooldown is no matter then")
end)

H.test("the generated tables: the ticket's stations, every recipe's station known and placed by a spell", function()
    local ns = Load()
    local names, placed = {}, {}
    for _, item in pairs(ns.CAMP_USE) do placed[item] = true end
    for item, station in pairs(ns.STATIONS) do
        names[station.name] = station.profession .. " " .. station.skill
        H.eq(placed[item], true, "a use spell of " .. station.name)
    end
    H.same(names, {
        ["Sewing Machine"] = "Leatherworking 300", ["Tanning Rack"] = "Leatherworking 125", ["Loom"] = "Tailoring 300",
        ["Spinning Wheel"] = "Tailoring 140", ["Iron Oven"] = "Cooking 300", ["Master Forge"] = "Blacksmithing 300",
        ["Molten Foundry"] = "Mining 300", ["Fermenter"] = "Alchemy 140", ["Alchemy Laboratory"] = "Alchemy 300",
        ["Anarchist's Workbench"] = "Engineering 300", ["Arcane Forge"] = "Enchanting 300"
    }, "stations")
    for recipe, item in pairs(ns.RECIPE_STATION) do
        H.eq(ns.STATIONS[item] ~= nil, true, "the station of recipe " .. recipe)
    end
    H.eq(ns.RECIPE_STATION[19097], 279945, "Devilsaur Leggings")
    H.eq(ns.RECIPE_STATION[17635], 279990, "Flask of the Titans (its focus is the Alchemy Lab)")
    H.eq(ns.RECIPE_STATION[9207], nil, "Dusky Boots need none")
end)
