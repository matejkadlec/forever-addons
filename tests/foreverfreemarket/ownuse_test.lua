-- ForeverFreeMarket's "Ignore non-profit purchases" on the Profit tab (FRV-467): trade/Basis.lua (FM.UnitFates: where
-- each purchase's units went) and trade/Performance.lua (FM.OwnUse, the series of both views).
-- Rules:
--   * a purchase counts when its units are traded: listed on the AH again by any of your characters, sold, or
--     crafted into something listed; the rest is your own use
--   * consumables, ammo, recipes, mounts and pets (by item class) not listed within FM.OWN_USE_WINDOW (an hour) of
--     their purchase are own use from then on, held or not; within the window they count as before
--   * everything else is held at cost while held, and own use once it leaves without ever having been listed
--   * a crafting station (a Camping recipe's product) and its materials are a cost of your crafting, never own use
--   * a unit listed after the window is traded again: its sale counts against its purchase cost
--   * a post lists the newest units not listed yet, also those bought or made in its own minute; units that came back
--     unsold (expired, cancelled) are listed no longer and the next post lists them first, not a newer purchase
--   * a sale takes the listed units, of any purchase; a craft and the units a reading no longer finds take the units
--     not listed (a reading counts your auctions, and the sales of every character whose mail is not read yet)
--   * checked, own use is out of the AH's money, Bought and the "Paid over the usual price" loss, and out of what you
--     hold; unchecked, every purchase counts as before
--   * All characters: listed by any of them; one character alone: a unit it mailed to another of yours (R.mailed)
--     keeps the rule of every purchase in its own view: a mail takes the sender's newest units of the item from before
--     it (its purchases, traded or own use, and its crafts), not those it still holds, nor own use known to be gone
--     before it; units no logged purchase or craft can give (looted) take nothing
-- The readings here are readings of what you hold at cost ("hbmc4"); the bags hold a hearthstone, so they never read
-- empty.

local H = require("harness")
local F = require("fixtures")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/Worth.lua", "scan/Characters.lua",
    "trade/Crafts.lua", "trade/Basis.lua", "trade/Performance.lua" }
local NOW = 1795100000 -- epoch seconds
local HOUR = 3600

-- items and their class / subclass (Enum.ItemClass)
local POTION, PELLETS, PATTERN, MOUNT = "13446", "11630", "15761", "13321"
local RING, LEATHER, BRACERS, RACK = "9800", "4304", "15085", "279941"
local CLASS = {
    [POTION] = { 0, 1 }, [PELLETS] = { 6, 3 }, [PATTERN] = { 9, 1 }, [MOUNT] = { 15, 5 },
    [RING] = { 4, 0 }, [LEATHER] = { 7, 6 }, [BRACERS] = { 4, 2 }, [RACK] = { 15, 0 },
}
local NAMES = {
    [POTION] = "Major Healing Potion", [PELLETS] = "Rockshard Pellets", [PATTERN] = "Pattern: Pristine Scorpid Leggings",
    [MOUNT] = "Horn of the Frostwolf", [RING] = "Silver Ring", [LEATHER] = "Thick Leather", [BRACERS] = "Wicked Leather Bracers",
    [RACK] = "Tanning Rack",
}

-- A session of one character; state.bags = { [key] = units } it holds right now
local function Session(first, clock)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local state = { bags = { ["6948"] = 1 }, gold = 100000 }
    env.clock = clock or NOW
    env.UnitName = function() return first or "Ada" end
    env.UnitNameUnmodified = function() return first or "Ada" end
    env.UnitGUID = function() return "G-" .. (first or "Ada") end
    env.GetMoney = function() return state.gold end
    env.C_Item = {
        GetItemMaxStackSizeByID = function(id) return CLASS[tostring(id)] and CLASS[tostring(id)][1] == 4 and 1 or 20 end,
        GetItemInfoInstant = function(id)
            local c = CLASS[tostring(id)]
            if not c then return nil end
            return id, "", "", "", 0, c[1], c[2]
        end,
    }
    FM.InitializeSavedData()
    FM.FairPrice = function() return 100 end -- the usual price: 1s a unit
    FM.Deposit = function() return 0 end
    FM.BagIndex = function()
        local index = {}
        for key, n in pairs(state.bags) do index[tonumber(key)] = { all = n, free = n } end
        return index
    end
    local r = FM.R()
    for key, name in pairs(NAMES) do r.names[key] = name end
    return FM, env, state, r
end

local function Buy(r, t, key, qty, total, who)
    r.buys = r.buys or {}
    r.buys[#r.buys + 1] = string.format("%d,%s,%d,%d,%s", t, key, qty, total, who or "Ada")
end

local function Post(FM, r, t, key, qty, who)
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(t), who or "Ada", key, B(qty), B(500), "2", "c", "" }, ",")
end

-- A craft batch: units of product made from matUnits of mat
local function Craft(r, t, product, units, mat, matUnits, who)
    r.crafts = r.crafts or {}
    r.crafts[#r.crafts + 1] = string.format("%d,%s,%d,%d,%s,1234,%s:%d:%d:0", t, product, units, units, who or "Ada",
        mat, matUnits, matUnits * 100)
end

-- The own-use units of each item: { [key] = units }, and of each the units still held
local function Own(FM, r, held, now)
    local own = FM.OwnUse(r, now or NOW, held)
    local units, kept = {}, {}
    for _, e in ipairs(own.list) do
        units[e.key] = (units[e.key] or 0) + e.units
        kept[e.key] = (kept[e.key] or 0) + math.floor(e.held + 0.5)
    end
    return units, kept, own
end

-- A stored reading "t,gold,held,hbmc4"
local function Reading(FM, t, held)
    return FM.Stamp(t) .. "," .. B(1) .. "," .. B(held) .. ",hbmc4"
end

local function Round(n)
    return math.floor(n + 0.5)
end

local function Bought(series)
    local qty, money = 0, 0
    for _, p in ipairs(series.periods) do
        for _, e in ipairs(p.bought) do qty, money = qty + e.qty, money + e.money end
    end
    return qty, money
end

---------------------------------------------------------------- the rule

H.test("ownuse: potions listed again within the hour are a flip; drunk, or kept past the hour, they are own use", function()
    local FM, _, _, r = Session()
    -- a flip: 20 bought, listed 30 minutes later, the auction still running
    Buy(r, NOW - 3 * HOUR, POTION, 20, 2000)
    Post(FM, r, NOW - 3 * HOUR + 1800, POTION, 20)
    H.same(Own(FM, r, {}), {}, "a flip is no own use")
    -- 10 more bought: 6 drunk, 4 still in the bags 2 hours later (a reading counts the 20 on the AH too)
    Buy(r, NOW - 2 * HOUR, POTION, 10, 1000)
    local units, kept = Own(FM, r, { [POTION] = 24 })
    H.eq(units[POTION], 10, "drunk and kept past the hour: all 10 are own use")
    H.eq(kept[POTION], 4, "of them 4 still held")
    -- within the hour the ones still held count as bought to trade; the ones drunk are gone unlisted already
    local soon, soonKept = Own(FM, r, { [POTION] = 24 }, NOW - 2 * HOUR + 1200)
    H.eq(soon[POTION], 6, "20 minutes after the purchase: only the 6 drunk")
    H.eq(soonKept[POTION], 0, "the 4 held are not decided yet")
    H.eq(FM.OWN_USE_WINDOW, HOUR, "the window is an hour")
end)

H.test("ownuse: ammo shot, a pattern learned, a mount learned, gear worn are own use; gear still held is not", function()
    local FM, _, _, r = Session()
    Buy(r, NOW - 5 * HOUR, PELLETS, 1000, 1000)
    Buy(r, NOW - 5 * HOUR, PATTERN, 1, 5000)
    Buy(r, NOW - 5 * HOUR, MOUNT, 1, 90000)
    Buy(r, NOW - 5 * HOUR, RING, 2, 800)
    -- 400 pellets left, the pattern and the mount learned, one ring worn and one in the bags
    local units, kept, own = Own(FM, r, { [PELLETS] = 400, [RING] = 1 })
    H.same(units, { [PELLETS] = 1000, [PATTERN] = 1, [MOUNT] = 1, [RING] = 1 }, "what was used, and the ammo kept past the hour")
    H.same(kept, { [PELLETS] = 400, [PATTERN] = 0, [MOUNT] = 0, [RING] = 0 }, "the ammo in the bags")
    local once = {}
    for _, e in ipairs(own.list) do once[e.key] = e.gone[1] and e.gone[1].once or false end
    H.same(once, { [PELLETS] = false, [PATTERN] = true, [MOUNT] = true, [RING] = true },
        "learned and worn units leave at once, shot ammo over time")
    H.eq(FM.OwnUseKind(RING), "wear", "gear is worn")
    H.eq(FM.OwnUseKind(LEATHER), false, "a material is none of them")
end)

H.test("ownuse: a material crafted into something listed is traded; into something never listed it is own use", function()
    local FM, _, _, r = Session()
    -- 20 leather: 10 into 2 bracers that are listed (their auction runs), 10 still in the bags
    Buy(r, NOW - 6 * HOUR, LEATHER, 20, 2000)
    Craft(r, NOW - 5 * HOUR, BRACERS, 2, LEATHER, 10)
    Post(FM, r, NOW - 5 * HOUR + 600, BRACERS, 2)
    H.same(Own(FM, r, { [BRACERS] = 2, [LEATHER] = 10 }), {}, "the listed bracers' leather is traded, the rest held")
    H.same(Own(FM, r, { [LEATHER] = 10 }), {}, "the auction sold: still traded")
    -- 10 leather into 2 bracers never listed, worn and gone (a skill-up)
    local FM2, _, _, r2 = Session()
    Buy(r2, NOW - 6 * HOUR, LEATHER, 10, 1000)
    Craft(r2, NOW - 5 * HOUR, BRACERS, 2, LEATHER, 10)
    H.same(Own(FM2, r2, { [BRACERS] = 2 }), {}, "the bracers still held: their leather is held at cost")
    local units, _, own = Own(FM2, r2, {})
    H.eq(units[LEATHER], 10, "the leather of the bracers that left unlisted")
    H.eq(own.list[1].gone[1].once, true, "gone as the bracers, gear: at once")
    -- the materials of a craft that made nothing (a skill-up enchant) are gone with it
    local FM3, _, _, r3 = Session()
    Buy(r3, NOW - 6 * HOUR, LEATHER, 10, 1000)
    Craft(r3, NOW - 5 * HOUR, BRACERS, 0, LEATHER, 10)
    H.eq(Own(FM3, r3, {})[LEATHER], 10, "nothing came out: own use")
end)

H.test("ownuse: a unit listed later than the window comes back as a flip at its purchase cost", function()
    local FM, env, state, r = Session()
    local day = FM.PerfStart("day", NOW)
    r.worth.Ada = { Reading(FM, day - HOUR, 0), Reading(FM, day + 2 * HOUR, 1000) }
    Buy(r, day + HOUR, POTION, 10, 1000)
    env.clock = day + 4 * HOUR
    state.bags[POTION] = 10
    H.eq(Own(FM, r, { [POTION] = 10 }, env.clock)[POTION], 10, "kept 3 hours unlisted: own use")
    -- listed after all, 3 hours after the purchase, and sold for 1500 (75 cut)
    Post(FM, r, day + 4 * HOUR, POTION, 10)
    H.same(Own(FM, r, { [POTION] = 10 }, env.clock), {}, "listed: traded again")
    state.bags[POTION] = nil
    r.invoices[#r.invoices + 1] = table.concat({ FM.Stamp(day + 5 * HOUR), "Ada", "seller", NAMES[POTION], "Buyer", B(10),
        B(1500), B(1500), B(0), B(75), FM.Stamp(day + 5 * HOUR) }, ",")
    r.worth.Ada[3] = Reading(FM, day + 6 * HOUR, 0)
    env.clock = day + 7 * HOUR
    local series = FM.PerfSeries("day", env.clock, "char", true)
    H.eq(series.change, 1500 - 75 - 1000, "the sale against what the 10 potions cost, not at no cost")
end)

H.test("ownuse: units bought and posted in the same minute are the ones listed", function()
    local FM, _, _, r = Session()
    -- 20 potions bought at 20 seconds into a minute and posted 25 seconds later (a post's time is its minute)
    local minute = FM.Unstamp(FM.Stamp(NOW - 2 * HOUR))
    Buy(r, minute + 20, POTION, 20, 2000)
    Post(FM, r, minute + 45, POTION, 20)
    H.same(Own(FM, r, { [POTION] = 20 }), {}, "on the AH past the hour: a flip, no own use while held")
    H.same(Own(FM, r, {}), {}, "back unsold and drunk: traded, a real loss and no own use")
    -- a product posted in the minute its craft started is listed too
    local FM2, _, _, r2 = Session()
    Buy(r2, NOW - 6 * HOUR, LEATHER, 10, 1000)
    local craftMinute = FM2.Unstamp(FM2.Stamp(NOW - 5 * HOUR))
    Craft(r2, craftMinute + 10, BRACERS, 2, LEATHER, 10)
    Post(FM2, r2, craftMinute + 40, BRACERS, 2)
    H.same(Own(FM2, r2, {}), {}, "the bracers were listed: their leather is traded")
end)

H.test("ownuse: a post lists the newest units: potions drunk before a flip of the item stay own use", function()
    local FM, _, _, r = Session()
    -- 10 potions at 1s drunk, then 20 at 2s bought and listed 10 minutes later
    Buy(r, NOW - 5 * HOUR, POTION, 10, 1000)
    Buy(r, NOW - 3 * HOUR, POTION, 20, 4000)
    Post(FM, r, NOW - 3 * HOUR + 600, POTION, 20)
    local units, kept, own = Own(FM, r, { [POTION] = 20 })
    H.eq(units[POTION], 10, "10 own use")
    H.eq(own.list[1] and own.list[1].unit, 100, "the ones bought first, at 1s")
    H.eq(kept[POTION], 0, "the 20 the reading found are the ones on the AH: none of the 10 is held")
    -- the 20 sold: the sale takes the listed units, not the ones drunk
    r.invoices[#r.invoices + 1] = table.concat({ FM.Stamp(NOW - 2 * HOUR), "Ada", "seller", NAMES[POTION], "Buyer", B(20),
        B(6000), B(6000), B(0), B(300), FM.Stamp(NOW - 2 * HOUR) }, ",")
    units, _, own = Own(FM, r, {})
    H.eq(units[POTION], 10, "sold: still the 10 drunk")
    H.eq(own.list[1] and own.list[1].unit, 100, "sold: the ones bought first")
end)

H.test("ownuse: a flip listed before potions bought and drunk: the reading leaves the listed ones on the AH", function()
    local FM, _, _, r = Session()
    -- 20 at 2s bought and listed; while they run, 10 at 1s bought and drunk
    Buy(r, NOW - 5 * HOUR, POTION, 20, 4000)
    Post(FM, r, NOW - 5 * HOUR + 600, POTION, 20)
    Buy(r, NOW - 3 * HOUR, POTION, 10, 1000)
    local units, kept, own = Own(FM, r, { [POTION] = 20 })
    H.eq(units[POTION], 10, "the 10 drunk are own use")
    H.eq(kept[POTION], 0, "none of them held")
    H.eq(own.list[1] and own.list[1].unit, 100, "the ones bought last, at 1s")
    -- a material listed, then more bought and crafted into bracers never listed: the craft takes the ones not listed
    local FM2, _, _, r2 = Session()
    Buy(r2, NOW - 6 * HOUR, LEATHER, 10, 1000)
    Post(FM2, r2, NOW - 6 * HOUR + 600, LEATHER, 10)
    Buy(r2, NOW - 5 * HOUR, LEATHER, 10, 2000)
    Craft(r2, NOW - 4 * HOUR, BRACERS, 2, LEATHER, 10)
    local units2, _, own2 = Own(FM2, r2, { [LEATHER] = 10 })
    H.eq(units2[LEATHER], 10, "the 10 crafted are own use")
    H.eq(own2.list[1] and own2.list[1].unit, 200, "the ones bought last, at 2s")
    -- the listed leather sold: still the same
    r2.invoices[#r2.invoices + 1] = table.concat({ FM2.Stamp(NOW - 2 * HOUR), "Ada", "seller", NAMES[LEATHER], "Buyer",
        B(10), B(3000), B(3000), B(0), B(150), FM2.Stamp(NOW - 2 * HOUR) }, ",")
    H.eq(Own(FM2, r2, {})[LEATHER], 10, "sold: the 10 crafted are still own use")
end)

H.test("ownuse: the first reading, with a flip on the AH: the units it did not find are the drunk ones, gone at the reading", function()
    local FM, _, _, r = Session()
    -- 10 potions at 1s drunk, then 20 at 2s bought and listed; the first reading of all characters finds the 20 on the AH
    Buy(r, NOW - 6 * HOUR, POTION, 10, 1000)
    Buy(r, NOW - 5 * HOUR, POTION, 20, 4000)
    Post(FM, r, NOW - 5 * HOUR + 600, POTION, 20)
    r.heldRule = FM.HELD_RULE
    r.heldBase = { ["*"] = FM.Stamp(NOW - 4 * HOUR) .. "|" .. POTION .. "=" .. B(20) .. ";6948=1" }
    local units, kept, own = Own(FM, r, { [POTION] = 20 })
    local e = own.list[1]
    H.eq(units[POTION], 10, "the 10 drunk are own use")
    H.eq(kept[POTION], 0, "none of them held: the listed ones are those the reading found")
    H.eq(e and e.unit, 100, "the ones bought first, at 1s")
    H.eq(e and #e.gone, 1, "one fate")
    H.eq(e and e.gone[1] and e.gone[1].exact, true, "gone by the first reading, a known time")
    H.eq(e and e.gone[1] and Round(e.gone[1].units), 10, "all 10")
end)

H.test("ownuse: an auction that came back unsold and is posted again does not list a newer purchase", function()
    -- 20 potions listed, back unsold, 10 more bought and drunk, the 20 posted again
    local function Case(back)
        local FM, _, _, r = Session()
        Buy(r, NOW - 6 * HOUR, POTION, 20, 2000)
        Post(FM, r, NOW - 6 * HOUR + 600, POTION, 20)
        back(FM, r, NOW - 4 * HOUR)
        Buy(r, NOW - 3 * HOUR, POTION, 10, 1000)
        Post(FM, r, NOW - 2 * HOUR, POTION, 20)
        return Own(FM, r, { [POTION] = 20 })[POTION]
    end
    H.eq(Case(function(FM, r, t)
        r.events[#r.events + 1] = table.concat({ FM.Stamp(t), "Ada", "mexpired", NAMES[POTION] .. " (20)" }, ",")
    end), 10, "expired: the 10 drunk are own use")
    H.eq(Case(function(FM, r, t)
        r.events[#r.events + 1] = table.concat({ FM.Stamp(t), "Ada", "ocancel", POTION, B(20), B(100), "aid1",
            FM.Stamp(t - 600) }, ",")
    end), 10, "cancelled: the 10 drunk are own use")
    H.eq(Case(function() end), nil, "with no return logged the second post lists the newer ones, as before")
end)

H.test("ownuse: a crafting station and its materials are a cost of crafting, never own use", function()
    local FM, _, _, r = Session()
    FM.sources = { crafts = { { key = RACK, camping = true } } }
    Buy(r, NOW - 6 * HOUR, LEATHER, 10, 1000)
    Craft(r, NOW - 5 * HOUR, RACK, 1, LEATHER, 10)
    Buy(r, NOW - 5 * HOUR, RACK, 1, 3000)
    -- both racks were placed and are gone
    H.same(Own(FM, r, {}), {}, "the bought rack and the leather of the crafted one")
end)

H.test("ownuse: All characters: units one character bought and another listed are traded", function()
    local FM, _, _, r = Session("Bee")
    Buy(r, NOW - 4 * HOUR, POTION, 10, 1000, "Ada")
    Post(FM, r, NOW - 4 * HOUR + 1200, POTION, 10, "Bee")
    H.same(Own(FM, r, {}), {}, "listed by another of your characters: a flip")
    Buy(r, NOW - 3 * HOUR, POTION, 5, 500, "Ada")
    H.eq(Own(FM, r, {})[POTION], 5, "the 5 nobody listed were drunk")
end)

---------------------------------------------------------------- the two views

-- Ada: a reading the day before, 10 potions (10s) and a pattern (50s) bought at 01:00 and 01:30, the pattern 10s over
-- the usual price; the reading at 02:00 holds them, the potions drunk and the pattern learned by the one at 04:00
local function UsedDay()
    local FM, env, state, r = Session()
    local day = FM.PerfStart("day", NOW)
    FM.FairPrice = function(key) return key == PATTERN and 4000 or 100 end
    local function ReadAt(t, bags)
        env.clock = t
        state.bags = bags
        FM.WorthOthersChanged()
        FM.RecordWorth(true)
    end
    ReadAt(day - HOUR, { ["6948"] = 1 })
    Buy(r, day + HOUR, POTION, 10, 1000)
    Buy(r, day + HOUR + 1800, PATTERN, 1, 5000)
    ReadAt(day + 2 * HOUR, { ["6948"] = 1, [POTION] = 10, [PATTERN] = 1 })
    ReadAt(day + 4 * HOUR, { ["6948"] = 1 })
    H.eq(#r.worth.Ada, 3, "three readings")
    env.clock = day + 5 * HOUR
    FM.WorthOthersChanged()
    return FM, env, state, r, day
end

H.test("ownuse: All characters: an auction another character sold, whose mail it has not read yet, is held", function()
    local FM, _, state, r = Session()
    -- Ada keeps 10 potions past the hour; Bee bought 20, listed them and they sold, its mail not read yet
    Buy(r, NOW - 5 * HOUR, POTION, 10, 1000)
    state.bags[POTION] = 10
    Buy(r, NOW - 4 * HOUR, POTION, 20, 4000, "Bee")
    Post(FM, r, NOW - 4 * HOUR + 600, POTION, 20, "Bee")
    r.charInfo.Bee = { guid = "G-B", seen = NOW - HOUR }
    r.owned.Bee = { t = NOW - HOUR, v = 2, list = table.concat({ B(7), POTION, B(20), B(300), "s", B(0) }, ":") }
    FM.WorthOthersChanged()
    local parts = select(6, FM.WorthNow(true))
    H.eq(parts.all.othersSold and #parts.all.othersSold, 1, "Bee's sale is on its way")
    local items = FM.PerfOwnHeldNow(parts, NOW)
    H.eq(items[1] and Round(items[1].units), 10, "Ada's 10 potions are own use she still holds, not gone")
end)

H.test("ownuse: unchecked, every purchase counts as before; checked, own use leaves the line, Bought and the losses", function()
    local FM, env = UsedDay()
    local every = FM.PerfSeries("day", env.clock, "char", false)
    H.eq(every.change, -6000, "unchecked: the potions and the pattern are a loss")
    H.same({ Bought(every) }, { 11, 6000 }, "unchecked: both in Bought")
    H.eq(every.periods[#every.periods].lossTotal > 0, true, "unchecked: the pattern was paid over the usual price")
    H.eq(every.ignoreOwn, nil, "the series says which view it is")
    local own = FM.PerfSeries("day", env.clock, "char", true)
    H.eq(Round(own.change), 0, "checked: the line does not move")
    H.same({ Bought(own) }, { 0, 0 }, "checked: nothing in Bought")
    H.eq(own.periods[#own.periods].lossTotal, 0, "checked: no loss")
    H.eq(own.ignoreOwn, true, "the series says which view it is")
    for _, p in ipairs(own.periods) do H.eq(Round(p.change), 0, "no dot moves: " .. p.from) end
    -- the setting: checked by default, saved per character, and the default of FM.PerfSeries
    H.eq(FM.PerfIgnoreOwn(), true, "checked by default")
    FM.PerfSetIgnoreOwn(false)
    H.eq(FM.GetSettings().perfOwn, false, "saved")
    H.eq(FM.PerfSeries("day", env.clock, "char").change, -6000, "unchecked is the default now")
    FM.PerfSetIgnoreOwn(true)
    H.eq(Round(FM.PerfSeries("day", env.clock, "char").change), 0, "and checked again")
end)

H.test("ownuse: one character's view: a unit it mailed to another of yours keeps the rule of every purchase", function()
    local FM, env, _, r, day = UsedDay()
    -- the 10 potions went to Bee by mail at 03:00, and Bee drank them
    r.mailed = { Ada = { FM.Stamp(day + 3 * HOUR) .. "|" .. B(tonumber(POTION)) .. ":" .. B(10) } }
    H.eq(Own(FM, r, {}, env.clock)[POTION], 10, "all your characters together: own use")
    local alone = FM.PerfSeries("day", env.clock, "char", true)
    H.eq(Round(alone.change), -1000, "Ada alone: the potions she mailed count as before, the pattern she learned is out")
    H.same({ Bought(alone) }, { 10, 1000 }, "Ada alone: the potions stay in Bought")
    H.eq(Round(FM.PerfSeries("day", env.clock, "all", true).change), 0, "all characters: both are out")
end)

H.test("ownuse: one character's view: a mail goes to the units it could hold, not to an earlier purchase used up", function()
    local FM, env, state, r = Session()
    local day = FM.PerfStart("day", NOW)
    local function ReadAt(t, bags)
        env.clock = t
        state.bags = bags
        FM.WorthOthersChanged()
        FM.RecordWorth(true)
    end
    ReadAt(day - HOUR, { ["6948"] = 1 })
    -- 20 potions at 1s 50c drunk by Ada, then 10 at 1s mailed to Bee in the minute they were bought
    Buy(r, day + HOUR, POTION, 20, 3000)
    ReadAt(day + 2 * HOUR, { ["6948"] = 1, [POTION] = 20 })
    ReadAt(day + 4 * HOUR, { ["6948"] = 1 })
    local minute = FM.Unstamp(FM.Stamp(day + 5 * HOUR))
    Buy(r, minute + 30, POTION, 10, 1000)
    r.mailed = { Ada = { FM.Stamp(minute + 50) .. "|" .. B(tonumber(POTION)) .. ":" .. B(10) } }
    ReadAt(day + 6 * HOUR, { ["6948"] = 1 })
    env.clock = day + 7 * HOUR
    FM.WorthOthersChanged()
    local alone = FM.PerfSeries("day", env.clock, "char", true)
    H.same({ Bought(alone) }, { 10, 1000 }, "Ada alone: the 10 she mailed stay in Bought, the 20 she drank are out")
    H.eq(Round(alone.change), -1000, "Ada alone: only the mailed potions move the line")
end)

-- Ada's day for the mails below: a reading before, then readAt(t, bags) at each step
local function MailDay()
    local FM, env, state, r = Session()
    local day = FM.PerfStart("day", NOW)
    local function ReadAt(t, bags)
        env.clock = t
        state.bags = bags
        FM.WorthOthersChanged()
        FM.RecordWorth(true)
    end
    ReadAt(day - HOUR, { ["6948"] = 1 })
    return FM, env, r, day, ReadAt
end

local function Mail(FM, r, t, key, units, to)
    local line = FM.Stamp(t) .. "|" .. B(tonumber(key)) .. ":" .. B(units)
    r.mailed = r.mailed or {}
    r.mailed.Ada = r.mailed.Ada or {}
    table.insert(r.mailed.Ada, line)
    if to then
        -- on its way to the other character, who has not read its mailbox yet
        r.sent[to] = r.sent[to] or {}
        table.insert(r.sent[to], line)
        r.charInfo[to] = { seen = t - HOUR }
    end
end

H.test("ownuse: potions drunk, then a flip of the same potion still on the AH: checked, the line does not move", function()
    local FM, env, r, day, ReadAt = MailDay()
    Buy(r, day + HOUR, POTION, 10, 1000)
    ReadAt(day + 2 * HOUR, { ["6948"] = 1, [POTION] = 10 })
    ReadAt(day + 3 * HOUR, { ["6948"] = 1 })
    Buy(r, day + 4 * HOUR, POTION, 20, 4000)
    Post(FM, r, day + 4 * HOUR + 600, POTION, 20)
    -- the auction running, 12 hours left
    r.owned.Ada = { t = day + 4 * HOUR + 700, v = 2,
        list = table.concat({ B(9), POTION, B(20), B(300), "r", B(12 * HOUR) }, ":") }
    ReadAt(day + 5 * HOUR, { ["6948"] = 1 })
    env.clock = day + 6 * HOUR
    H.eq(Round(FM.PerfSeries("day", env.clock, "all", false).change), -1000, "unchecked: the 10 drunk are a loss")
    H.eq(Round(FM.PerfSeries("day", env.clock, "all", true).change), 0, "checked: they are own use, the flip is held")
end)

H.test("ownuse: one character's view: units mailed to another of yours that it still holds stay in the sender's view", function()
    local FM, env, r, day, ReadAt = MailDay()
    Buy(r, day + HOUR, POTION, 20, 2000)
    ReadAt(day + 2 * HOUR, { ["6948"] = 1, [POTION] = 20 })
    Mail(FM, r, day + 3 * HOUR, POTION, 20, "Bee")
    ReadAt(day + 4 * HOUR, { ["6948"] = 1 })
    env.clock = day + 5 * HOUR
    FM.WorthOthersChanged()
    H.eq(Own(FM, r, { [POTION] = 20 }, env.clock)[POTION], 20, "all your characters: Bee keeps them past the hour, own use")
    local alone = FM.PerfSeries("day", env.clock, "char", true)
    H.same({ Bought(alone) }, { 20, 2000 }, "Ada alone: the 20 she mailed stay in Bought")
    H.eq(Round(alone.change), -2000, "Ada alone: they left her at their cost, as before")
end)

H.test("ownuse: one character's view: a mail after a restock keeps all its units", function()
    local FM, env, r, day, ReadAt = MailDay()
    -- 20 potions, 10 more while she still holds them, then 20 mailed to Bee and her 10 drunk
    Buy(r, day + HOUR, POTION, 20, 2000)
    ReadAt(day + 2 * HOUR, { ["6948"] = 1, [POTION] = 20 })
    Buy(r, day + 3 * HOUR, POTION, 10, 1500)
    ReadAt(day + 4 * HOUR, { ["6948"] = 1, [POTION] = 30 })
    Mail(FM, r, day + 5 * HOUR, POTION, 20)
    ReadAt(day + 6 * HOUR, { ["6948"] = 1 })
    env.clock = day + 7 * HOUR
    FM.WorthOthersChanged()
    local alone = FM.PerfSeries("day", env.clock, "char", true)
    H.eq((Bought(alone)), 20, "Ada alone: the 20 she mailed stay in Bought, her 10 drunk are out")
end)

H.test("ownuse: one character's view: a mail of units that were not own use leaves the own use out", function()
    -- 10 potions drunk, then 20 bought to flip mailed to Bee, who lists them
    local FM, env, r, day, ReadAt = MailDay()
    Buy(r, day + HOUR, POTION, 10, 1000)
    ReadAt(day + 2 * HOUR, { ["6948"] = 1, [POTION] = 10 })
    ReadAt(day + 3 * HOUR, { ["6948"] = 1 })
    Buy(r, day + 4 * HOUR, POTION, 20, 2000)
    Mail(FM, r, day + 4 * HOUR + 600, POTION, 20)
    Post(FM, r, day + 5 * HOUR, POTION, 20, "Bee")
    ReadAt(day + 6 * HOUR, { ["6948"] = 1 })
    env.clock = day + 7 * HOUR
    FM.WorthOthersChanged()
    H.same({ Bought(FM.PerfSeries("day", env.clock, "char", true)) }, { 20, 2000 },
        "Ada alone: the 20 flipped stay, the 10 she drank are out")
    -- Bee's auction sold and its mail read
    r.invoices[#r.invoices + 1] = table.concat({ FM.Stamp(day + 6 * HOUR + 600), "Bee", "seller", NAMES[POTION], "Buyer",
        B(20), B(6000), B(6000), B(0), B(300), FM.Stamp(day + 6 * HOUR + 600) }, ",")
    env.clock = day + 7 * HOUR + 60
    FM.WorthOthersChanged()
    H.same({ Bought(FM.PerfSeries("day", env.clock, "char", true)) }, { 20, 2000 },
        "Ada alone, Bee's auction sold: still the 20 flipped, the 10 she drank out")
    -- the same with 20 potions she crafted and mailed
    local FM2, env2, r2, day2, ReadAt2 = MailDay()
    Buy(r2, day2 + HOUR, POTION, 10, 1000)
    ReadAt2(day2 + 2 * HOUR, { ["6948"] = 1, [POTION] = 10 })
    ReadAt2(day2 + 3 * HOUR, { ["6948"] = 1 })
    Craft(r2, day2 + 4 * HOUR, POTION, 20, LEATHER, 10)
    Mail(FM2, r2, day2 + 4 * HOUR + 600, POTION, 20)
    ReadAt2(day2 + 6 * HOUR, { ["6948"] = 1 })
    env2.clock = day2 + 7 * HOUR
    FM2.WorthOthersChanged()
    H.same({ Bought(FM2.PerfSeries("day", env2.clock, "char", true)) }, { 0, 0 },
        "Ada alone: her crafted potions went, the 10 she drank are out")
end)

H.test("ownuse: one character's view: a mail takes none of the units the sender still holds", function()
    -- 10 potions kept in the bags past the hour, then 20 looted potions mailed to Bee
    local FM, env, r, day, ReadAt = MailDay()
    Buy(r, day + HOUR, POTION, 10, 1000)
    ReadAt(day + 2 * HOUR, { ["6948"] = 1, [POTION] = 10 })
    Mail(FM, r, day + 4 * HOUR, POTION, 20)
    ReadAt(day + 5 * HOUR, { ["6948"] = 1, [POTION] = 10 })
    env.clock = day + 6 * HOUR
    FM.WorthOthersChanged()
    H.same({ Bought(FM.PerfSeries("day", env.clock, "char", true)) }, { 0, 0 },
        "Ada alone: the potions she holds are her own use, the looted ones mailed take nothing")
end)
