-- ForeverFreeMarket trade/Watch.lua: the three price watch conditions that follow the market by themselves (FRV-150).
-- Rules:
--   * "N % under its usual price" (a dip): the Flip tab's dip test at that depth (FM.FlipDip: its robust price, a fresh
--     dip, no flood, a steady price; FM.FlipUsual on FM.FlipSignals: one rule for both), the price that counts under
--     the dip price too; it moves with the usual price and needs no price typed in; its default, 25 %, is the depth the
--     Flip tab calls a dip (FLIP.DIP), and there the two agree for the same item and data (review round 1 of PR 120:
--     one cheap unit is no dip)
--   * "Cheapest of the last N days": met when the price is at or under the lowest price of others of today and the N - 1
--     days before it (per-scan records, daily rollups, searches; the data being checked left out); an item with fewer
--     days of data uses the days it has
--   * "Listed again": met when others list the item again after a check found none; once, and again only after it was
--     gone and came back
--   * each notifies once, stays met and silent until the price left it by 3 % (Listed again: until it is gone), and
--     the quiet time holds for them as for the others; the chat line and the labels name them
-- What the dialog's rows and notes look like is the in-game test's job.

local H = require("harness")
local F = require("fixtures")
local B = F.Base36

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "trade/calc/", "trade/Crafters.lua", "trade/Watch.lua" }
local LEATHER, CLOTH = "4234", "2592"

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 400000 * 60 + 12 * 3600
    local r = FM.R()
    r.names[LEATHER], r.names[CLOTH] = "Heavy Leather", "Wool Cloth"
    FM.WatchLoadingDone()
    env.clock = env.clock + 10
    return FM, env
end

-- A snapshot's fingerprints of one item: others' units at unit prices { { unit, qty }, ... }
local function Fp(others)
    local parts = {}
    for _, l in ipairs(others or {}) do parts[#parts + 1] = "?:" .. B(l[2]) .. ":" .. B(l[1] * l[2]) .. ":3" end
    return table.concat(parts, ",")
end

-- A deep scan now with these listings of others ({ [key] = { { unit, qty }, ... } }), then the check after it
local function Scan(FM, env, items)
    local fp = {}
    for key, l in pairs(items) do fp[key] = Fp(l) end
    FM.R().last = { t = env.clock, fp = fp, source = "rep" }
    return FM.WatchCheckSnapshot(env.clock) or {}
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|A.-|a", ""))
end

local function Minutes(env, n) env.clock = env.clock + n * 60 end

-- A deep record of the item at t with others' cheapest price
local function Deep(FM, t, othersMin)
    local f = { "r" .. B(math.floor((t - FM.EPOCH) / 60)), B(othersMin), "5", "1" }
    for i = 5, 21 do f[i] = "" end
    f[21] = B(othersMin)
    f[20] = ""
    local n = #f
    while n > 1 and f[n] == "" do n = n - 1 end
    return table.concat(f, ",", 1, n)
end

-- A daily rollup of the UTC day of t whose cheapest price of others was low
local function Rollup(FM, t, low)
    local day = math.floor((t - FM.EPOCH) / 86400)
    return "D" .. B(day) .. ",4,4," .. B(low) .. "," .. B(low * 4) .. ",20,0,0,0,0"
end

H.test("watch conditions: 10% under its usual price of 1s: 91c is not met, 90c is; it moves with the usual price", function()
    local FM, env = Load()
    local usual = 100
    -- the Flip tab's signals: a usual price of 1s, a fresh dip, a steady price, the usual units listed
    FM.FlipSignals = function() return { u72 = usual, fresh = true, conf = 0.8, swing = 0.2, listed72 = 100 } end
    H.eq(FM.WatchSave(LEATHER, { b = 10 }, env.clock), true, "saved without a price")
    H.eq(FM.WatchLabel(FM.WatchOf(LEATHER)), "10% under usual", "its label")
    H.eq(#Scan(FM, env, { [LEATHER] = { { 91, 5 } } }), 0, "91c: not met")
    H.eq(FM.WatchState(FM.WatchOf(LEATHER), env.clock), "1% above the dip price", "how far it is")
    local mark = #env.printed
    local hits = Scan(FM, env, { [LEATHER] = { { 90, 5 } } })
    H.same(hits[1] and hits[1].conds, { "b" }, "90c: met")
    H.eq(Plain(env.printed[mark + 1]), "[FFM] Watchlist: Heavy Leather 90c (10% under usual) (deep scan)", "the chat line names it")
    -- the usual price rises to 2s: 90 * 1.03 is passed, so it re-arms; the dip price is now 1s 80c
    usual = 200
    Minutes(env, 61)
    H.eq(#Scan(FM, env, { [LEATHER] = { { 190, 5 } } }), 0, "1s 90c under a usual of 2s: not met")
    H.eq(FM.WatchOf(LEATHER).m.b, nil, "re-armed")
    H.same((Scan(FM, env, { [LEATHER] = { { 180, 5 } } })[1] or {}).conds, { "b" }, "1s 80c: met, the usual price moved")
    FM.FlipSignals = function() return {} end -- an item without enough scans
    FM.WatchSave(CLOTH, { b = 10 }, env.clock)
    Scan(FM, env, { [CLOTH] = { { 5, 5 } } })
    H.eq(FM.WatchState(FM.WatchOf(CLOTH), env.clock), "no usual price yet", "no usual price: never met, it says why")
end)

H.test("watch conditions: the dip is the Flip tab's: the same usual price, 25% by default its depth", function()
    local FM, env = Load()
    H.eq(FM.WATCH_DIP_PCT, 25, "25% by default")
    H.eq(1 - FM.WATCH_DIP_PCT / 100, FM.FLIP.DIP, "the Flip tab's dip depth")
    local st = { u72 = 13000, u7d = 12000, buyers = 300, listed72 = 40, swing = 0.2, fresh = true, conf = 0.8, floor = 1,
        commodity = true }
    -- the market itself 30% under usual: a Dip (or a Buy-out) on the Flip tab
    local ladder = { { 8400, 3 }, { 8450, 4 }, { 8500, 10 }, { 8600, 20 } }
    local f = FM.FlipRule(ladder, st)
    H.eq(f ~= nil, true, "the Flip tab sees a flip in this market")
    FM.FlipSignals = function() return st end
    H.eq(FM.WatchUsual(LEATHER, env.clock), f.U, "the watch's usual price is the Flip tab's")
    H.eq(FM.WatchUsual(LEATHER, env.clock), 12000, "the lower of the 72h and the 7 days' price")
    FM.WatchSave(LEATHER, { b = FM.WATCH_DIP_PCT }, env.clock)
    local hits = Scan(FM, env, { [LEATHER] = ladder })
    H.same(hits[1] and hits[1].conds, { "b" }, "met where the Flip tab sees the dip")
    H.eq(FM.WatchDipPrice(FM.WatchOf(LEATHER)), FM.FLIP.DIP * f.U, "the dip price: 75% of usual")
end)

-- review round 1 of PR 120: the watch's dip is the Flip tab's test, not one cheap unit
H.test("watch conditions: one cheap unit is no dip, nor a price under usual for over a day, as on the Flip tab", function()
    local FM, env = Load()
    local st = { u72 = 12000, buyers = 300, listed72 = 40, swing = 0.2, fresh = true, conf = 0.8, floor = 1, commodity = true }
    FM.FlipSignals = function() return st end
    FM.WatchSave(LEATHER, { b = FM.WATCH_DIP_PCT }, env.clock)
    -- one unit at 70% of usual, the market at 99%
    local bait = { { 8400, 1 }, { 11900, 30 } }
    H.eq((FM.FlipDip(bait, st, 12000, FM.FLIP.DIP)), nil, "the Flip tab: no dip")
    H.eq(#Scan(FM, env, { [LEATHER] = bait }), 0, "the watch: not met either")
    H.eq(FM.WatchState(FM.WatchOf(LEATHER), env.clock), "32% above the dip price", "the robust price counts")
    -- the whole market at 70%, but for over a day: a new price
    st.fresh = false
    local low = { { 8400, 10 }, { 8450, 10 } }
    H.eq(select(2, FM.FlipDip(low, st, 12000, FM.FLIP.DIP)), "under usual for over a day: a new price, not a dip", "the Flip tab says why")
    H.eq(#Scan(FM, env, { [LEATHER] = low }), 0, "the watch: not met")
    H.eq(FM.WatchState(FM.WatchOf(LEATHER), env.clock), "no dip: under usual for over a day: a new price, not a dip", "it says why")
    st.fresh = true
    H.same((Scan(FM, env, { [LEATHER] = low })[1] or {}).conds, { "b" }, "a fresh dip: met")
end)

-- review round 1 of PR 120: "Watch price instead" (a sniper row) keeps the conditions without a price
H.test("watch conditions: Watch price instead adds Drops to and keeps Cheapest of and Listed again", function()
    local FM, env = Load()
    FM.SnipePrice = function() return 250 end -- scan/sniper/Targets.lua: the row's buyout
    FM.SnipeSetPaused = function() end
    FM.WatchSave(LEATHER, { y = 7, a = true, b = 20 }, env.clock)
    H.eq(FM.WatchFromSnipe(LEATHER, env.clock), true, "watched instead")
    local w = FM.WatchOf(LEATHER)
    H.same({ w.d, w.y, w.a, w.b }, { 250, 7, true, 20 }, "Drops to at the buyout, the others kept")
end)

H.test("watch conditions: cheapest of the last 7 days: at or under their low, the data checked left out", function()
    local FM, env = Load()
    local now = env.clock
    local item = FM.Item(LEATHER)
    local day = 86400
    item.r = table.concat({ Rollup(FM, now - 20 * day, 50), Rollup(FM, now - 5 * day, 100), Rollup(FM, now - 4 * day, 130) }, ";")
    item.d = table.concat({ Deep(FM, now - 2 * day, 115), Deep(FM, now - day, 110), Deep(FM, now, 40) }, ";")
    H.eq((FM.WatchLow(LEATHER, 7, now, now)), 100, "the low of 7 days: 1s 00c 5 days ago (50c of 20 days ago and the record checked now left out)")
    H.eq((FM.WatchLow(LEATHER, 3, now, now)), 110, "3 days: yesterday's 1s 10c")
    H.eq(select(2, FM.WatchLow(LEATHER, 7, now, now)), 4, "four days had a price")
    FM.WatchSave(LEATHER, { y = 7 }, now)
    H.eq(FM.WatchLabel(FM.WatchOf(LEATHER)), "cheapest of 7 days", "its label")
    H.eq(#Scan(FM, env, { [LEATHER] = { { 101, 5 } } }), 0, "1s 01c: not the cheapest")
    H.eq(FM.WatchState(FM.WatchOf(LEATHER), env.clock), "1% above the 7-day low", "how far it is")
    H.same((Scan(FM, env, { [LEATHER] = { { 100, 5 } } })[1] or {}).conds, { "y" }, "1s 00c: at the low, met")
    -- an item with two days of data uses them
    local cloth = FM.Item(CLOTH)
    cloth.d = table.concat({ Deep(FM, now - day, 60), Deep(FM, now - 2 * 3600, 55) }, ";")
    FM.WatchSave(CLOTH, { y = 7 }, env.clock)
    H.eq(#Scan(FM, env, { [CLOTH] = { { 56, 5 } } }), 0, "56c: above the 55c of today")
    H.same((Scan(FM, env, { [CLOTH] = { { 55, 5 } } })[1] or {}).conds, { "y" }, "55c: met")
    H.eq(FM.WatchLabel({ y = 1 }), "cheapest today", "one day: today")
end)

H.test("watch conditions: listed again notifies once when others list it again, then only after it was gone", function()
    local FM, env = Load()
    FM.WatchSave(LEATHER, { a = true }, env.clock)
    H.eq(FM.WatchLabel(FM.WatchOf(LEATHER)), "listed again", "its label")
    H.eq(#Scan(FM, env, { [LEATHER] = { { 100, 5 } } }), 0, "listed from the start: nothing")
    H.eq(FM.WatchState(FM.WatchOf(LEATHER), env.clock), "listed: met once gone and back", "it says what it waits for")
    H.eq(#Scan(FM, env, {}), 0, "gone: nothing")
    H.eq(FM.WatchState(FM.WatchOf(LEATHER), env.clock), "none listed", "none listed")
    local mark = #env.printed
    H.same((Scan(FM, env, { [LEATHER] = { { 120, 2 } } })[1] or {}).conds, { "a" }, "listed again: met")
    H.eq(Plain(env.printed[mark + 1]), "[FFM] Watchlist: Heavy Leather 1s 20c (listed again) (deep scan)", "the chat line")
    Minutes(env, 61)
    H.eq(#Scan(FM, env, { [LEATHER] = { { 110, 2 } } }), 0, "still listed: silent")
    H.eq(#Scan(FM, env, {}), 0, "gone again")
    H.same((Scan(FM, env, { [LEATHER] = { { 115, 1 } } })[1] or {}).conds, { "a" }, "back again: met again")
    Minutes(env, 5)
    Scan(FM, env, {})
    H.eq(#Scan(FM, env, { [LEATHER] = { { 115, 1 } } }), 0, "back within the quiet time: held")
    Minutes(env, 61)
    H.same((Scan(FM, env, { [LEATHER] = { { 115, 1 } } })[1] or {}).conds, { "a" }, "after the quiet time it notifies")
end)

H.test("watch conditions: saved alone or with others, clamped to their ranges; a changed one starts over", function()
    local FM, env = Load()
    H.eq(FM.WatchSave(LEATHER, { b = 150, y = 0.4, a = true, d = 250 }, env.clock), true, "saved")
    local w = FM.WatchOf(LEATHER)
    H.same({ w.b, w.y, w.a, w.d }, { 99, 1, true, 250 }, "99% at most, 1 day at least")
    H.eq(Plain(FM.WatchLabel(w)), "drops to 2s 50c, 99% under usual, cheapest today, listed again", "every condition named")
    w.m.b, w.ag = env.clock, true
    FM.WatchSave(LEATHER, { b = 30, d = 250 }, env.clock)
    H.same({ w.b, w.y, w.a, w.m.b, w.ag }, { 30, nil, nil, nil, nil }, "a new percent starts over; the ones switched off go")
    H.eq(FM.WatchSave(CLOTH, { b = 0, y = "x" }, env.clock), nil, "no condition on: not saved")
    FM.WatchSave(CLOTH, { y = 45 }, env.clock)
    H.eq(FM.WatchOf(CLOTH).y, 30, "30 days at most: the daily rollups there are (FRV-882)")
end)
