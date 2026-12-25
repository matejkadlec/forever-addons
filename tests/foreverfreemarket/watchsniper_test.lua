-- ForeverFreeMarket trade/Watch.lua with scan/Sniper.lua: the price watch and the sniper (FRV-149).
-- Rules:
--   * while an item is sniped (in the sniper's list, not paused, not done) its watch's Drops to is silent (no chat line,
--     text or sound: the sniper's banner and ping are the signal) and its state says "sniped"; Rises to and Changes by
--     notify as before
--   * once the snipe bought its max. units, Drops to stays off with the state "done: the sniper bought 144" until Save
--     in the watch's dialog switches it on again; a snipe without max. units never finishes
--   * pausing or removing the snipe makes the watch live again: a price under Drops to notifies at the next check
--   * "Snipe at <price>" (the row menu, the dialog): the item into the sniper at the watch's Drops to, or its buyout
--     updated when it is there already, with its max. units and what it bought kept; only for an item the sniper takes
--     (not one sold per auction); a paused snipe snipes again
--   * "Watch price instead" on a sniper row: the snipe is paused (its buyout and counts stay), the item gets a Drops to
--     at the snipe's buyout; a watch it has already keeps its other conditions and its own Drops to; nothing is bought
--   * every full search gives the watch its price, also the sniper's searches that the log keeps only every 10 minutes

local H = require("harness")
local F = require("fixtures")
local B = F.Base36

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/SearchQueue.lua", "scan/Search.lua",
    "scan/Sniper.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Watch.lua" }
local LEATHER, CLOTH, SWORD = "2318", "2592", "2488" -- two commodities and an item sold per auction

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    -- the rules before FRV-506 (an item without a number buys what the budget allows) hold with Require max units in
    -- sniper off; the requirement's own tests turn it on
    FM.GetSettings().snipeRequireUnits = false
    env.clock = FM.EPOCH + 400000 * 60
    env.C_Item = { GetItemMaxStackSizeByID = function(id) return id == tonumber(SWORD) and 1 or 20 end }
    local r = FM.R()
    for key, name in pairs({ [LEATHER] = "Light Leather", [CLOTH] = "Wool Cloth", [SWORD] = "Broadsword" }) do r.names[key] = name end
    FM.WatchLoadingDone()
    env.clock = env.clock + 10
    return FM, env
end

-- A deep scan with these listings of others ({ [key] = { { unit, qty }, ... } }), an hour after the one before, then
-- the check after it
local function Scan(FM, env, items)
    env.clock = env.clock + 3600
    local fp = {}
    for key, ladder in pairs(items) do
        local parts = {}
        for _, l in ipairs(ladder) do parts[#parts + 1] = "?:" .. B(l[2]) .. ":" .. B(l[1] * l[2]) .. ":3" end
        fp[key] = table.concat(parts, ",")
    end
    FM.R().last = { t = env.clock, fp = fp, source = "rep" }
    return FM.WatchCheckSnapshot(env.clock) or {}
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"))
end

local function State(FM, env, key)
    return (FM.WatchState(FM.WatchOf(key), env.clock, key))
end

H.test("watch and sniper: a sniped item's Drops to is silent and reads sniped; its Rises to still notifies", function()
    local FM, env = Load()
    FM.WatchSave(LEATHER, { d = 250, u = 400 }, env.clock)
    FM.SnipeSet(LEATHER, 250)
    local mark = #env.printed
    H.eq(#Scan(FM, env, { [LEATHER] = { { 210, 38 } } }), 0, "under 2s 50c: no notification")
    H.eq(#env.printed, mark, "no chat line")
    H.eq(State(FM, env, LEATHER), "sniped", "the state")
    H.eq(select(2, FM.WatchCount()), 0, "not counted as met")
    local hits = Scan(FM, env, { [LEATHER] = { { 410, 38 } } })
    H.eq(#hits, 1, "over 4s: Rises to notifies")
    H.same(hits[1].conds, { "u" }, "Rises to")
end)

H.test("watch and sniper: a snipe that bought its max. units leaves Drops to off until Save switches it on again", function()
    local FM, env = Load()
    FM.WatchSave(LEATHER, { d = 250 }, env.clock)
    FM.SnipeSet(LEATHER, 250, 144)
    FM.SnipeSaved(LEATHER).got = 144
    H.eq(#Scan(FM, env, { [LEATHER] = { { 210, 38 } } }), 0, "no notification")
    H.eq(State(FM, env, LEATHER), "done: the sniper bought 144", "the state")
    FM.WatchSave(LEATHER, { d = 250 }, env.clock) -- Save in the dialog
    H.eq(#Scan(FM, env, { [LEATHER] = { { 210, 38 } } }), 1, "switched on again: it notifies")
    H.eq(FM.WatchOf(LEATHER).so, true, "the switch is kept while the snipe is done")
    FM.SnipeSet(LEATHER, 250, 300) -- more to buy: it snipes again
    H.eq(State(FM, env, LEATHER), "sniped", "sniped again")
    Scan(FM, env, { [LEATHER] = { { 210, 38 } } })
    H.eq(FM.WatchOf(LEATHER).so, nil, "the switch is gone with a new round of sniping")
end)

H.test("watch and sniper: a snipe without max. units never finishes", function()
    local FM, env = Load()
    FM.WatchSave(LEATHER, { d = 250 }, env.clock)
    FM.SnipeSet(LEATHER, 250)
    FM.SnipeSaved(LEATHER).got = 5000
    H.eq(State(FM, env, LEATHER), "sniped", "still sniped")
end)

H.test("watch and sniper: pausing or removing the snipe makes the watch live again", function()
    local FM, env = Load()
    FM.GetSettings().watchQuietMin = 0
    FM.WatchSave(LEATHER, { d = 250 }, env.clock)
    FM.SnipeSet(LEATHER, 250)
    H.eq(#Scan(FM, env, { [LEATHER] = { { 210, 38 } } }), 0, "sniped: silent")
    FM.SnipeSetPaused(LEATHER, true)
    H.eq(#Scan(FM, env, { [LEATHER] = { { 210, 38 } } }), 1, "paused: it notifies")
    FM.SnipeSetPaused(LEATHER, false)
    H.eq(#Scan(FM, env, { [LEATHER] = { { 210, 38 } } }), 0, "resumed: silent again")
    FM.SnipeRemove(LEATHER)
    local mark = #env.printed
    H.eq(#Scan(FM, env, { [LEATHER] = { { 210, 38 } } }), 1, "removed: it notifies")
    H.eq(Plain(env.printed[mark + 1]), "[FFM] Watchlist: Light Leather 2s 10c (drops to 2s 50c) (deep scan)", "its line")
    -- a done snipe that is removed: the watch notifies again
    FM.WatchSave(CLOTH, { d = 90 }, env.clock)
    FM.SnipeSet(CLOTH, 90, 144)
    FM.SnipeSaved(CLOTH).got = 144
    H.eq(#Scan(FM, env, { [CLOTH] = { { 85, 40 } } }), 0, "done: off")
    FM.SnipeRemove(CLOTH)
    H.eq(#Scan(FM, env, { [CLOTH] = { { 85, 40 } } }), 1, "removed: it notifies again")
end)

H.test("watch and sniper: Snipe at puts the Drops to price into the sniper, its count kept, not for gear", function()
    local FM, env = Load()
    FM.WatchSave(LEATHER, { d = 250 }, env.clock)
    H.eq(FM.WatchSnipePrice(LEATHER), 250, "the watch's price")
    H.eq(FM.WatchSnipe(LEATHER), true, "sniped")
    H.eq(FM.IsSniped(LEATHER), true, "in the sniper's list")
    H.eq(FM.SnipeSaved(LEATHER).p, 250, "at 2s 50c")
    -- already sniped with a limit and purchases: only its buyout changes
    FM.SnipeSet(LEATHER, 300, 144)
    FM.SnipeSaved(LEATHER).got = 40
    FM.SnipeSetPaused(LEATHER, true)
    H.eq(FM.WatchSnipe(LEATHER), true, "again")
    local saved = FM.SnipeSaved(LEATHER)
    H.same({ saved.p, saved.n, saved.got }, { 250, 144, 40 }, "the buyout updated, the limit and the count kept")
    H.eq(FM.SnipePaused(LEATHER), false, "a paused snipe snipes again")
    -- an item sold per auction: neither the entry nor the button
    FM.WatchSave(SWORD, { d = 50000 }, env.clock)
    H.eq(FM.WatchSnipePrice(SWORD), nil, "gear: no price to snipe at")
    H.eq(FM.WatchSnipeable(SWORD), false, "the sniper does not take it")
    FM.WatchSave(CLOTH, { u = 100 }, env.clock)
    H.eq(FM.WatchSnipePrice(CLOTH), nil, "a watch without Drops to: none")
end)

H.test("watch and sniper: Watch price instead pauses the snipe and watches its buyout", function()
    local FM, env = Load()
    FM.SnipeSet(LEATHER, 250, 144)
    FM.SnipeSaved(LEATHER).got = 40
    H.eq(FM.WatchFromSnipe(LEATHER, env.clock), true, "done")
    local saved = FM.SnipeSaved(LEATHER)
    H.same({ FM.SnipePaused(LEATHER), saved.p, saved.n, saved.got }, { true, 250, 144, 40 }, "paused, its buyout and counts kept")
    H.eq(Plain(FM.WatchLabel(FM.WatchOf(LEATHER))), "drops to 2s 50c", "a Drops to at its buyout")
    H.eq(#Scan(FM, env, { [LEATHER] = { { 210, 38 } } }), 1, "the watch is live")
    FM.SnipeSetPaused(LEATHER, false)
    H.eq(State(FM, env, LEATHER), "sniped", "resumed: a snipe again, the watch stays")
    -- an item with a watch of its own: its conditions and its own Drops to stay
    FM.WatchSave(CLOTH, { d = 80, u = 200, n = 20 }, env.clock)
    FM.WatchSetPaused(CLOTH, true)
    FM.SnipeSet(CLOTH, 95)
    H.eq(FM.WatchFromSnipe(CLOTH, env.clock), true, "done")
    local w = FM.WatchOf(CLOTH)
    H.same({ w.d, w.u, w.n, w.p }, { 80, 200, 20, nil }, "its own Drops to, Rises to and min. units, resumed")
    -- one with Rises to only gets a Drops to next to it
    FM.WatchSave(SWORD, { u = 90000 }, env.clock)
    FM.R().snipe.list[#FM.R().snipe.list + 1] = SWORD
    FM.R().snipe.saved[SWORD] = { p = 50000 }
    H.eq(FM.WatchFromSnipe(SWORD, env.clock), true, "done")
    H.same({ FM.WatchOf(SWORD).d, FM.WatchOf(SWORD).u }, { 50000, 90000 }, "Drops to added, Rises to kept")
end)

H.test("watch and sniper: every full search gives the watch its price, the sniper's skipped log too", function()
    local FM, env = Load()
    FM.WatchSave(CLOTH, { d = 90 }, env.clock)
    FM.SearchLive(CLOTH, { { aid = 1, qty = 40, buyout = 85 * 40, left = 3600, owner = "?" } }, true)
    H.eq(FM.WatchOf(CLOTH).pr, 85, "a full search: the price")
    H.eq(select(2, FM.WatchCount()), 1, "met")
    FM.SearchLive(CLOTH, { { aid = 2, qty = 40, buyout = 70 * 40, left = 3600, owner = "?" } }, false)
    H.eq(FM.WatchOf(CLOTH).pr, 85, "a partial one changes nothing")
end)
