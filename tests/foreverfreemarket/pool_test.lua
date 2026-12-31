-- ForeverFreeMarket trade/Pool.lua: what the units you hold cost you, a moving average cost per item (FRV-88), every unit
-- with its origin (FRV-395).
-- Rules (standard inventory accounting; no stacks are followed):
--   * a pool per item and character: the units held (bags and bank), what they cost together and where they came
--     from: b bought on the AH, v from a vendor, c crafted, l looted or the like, h held when the pool started with no
--     purchase or craft in the logs (FRV-423), o from earlier (saved data only)
--   * a unit costs the gold that was spent on it (FRV-392): looted, skinned or gathered units cost nothing. Until
--     1.104 they entered at the item's AH price of that moment, and without one they stayed out of the pool
--   * units come in: new average = (held x old average + new units x their cost) / all units
--       - an AH purchase at its price, recorded at the purchase; its units enter when they arrive in your bags, not
--         at the purchase (units you use or sell before you collect the mail were not the bought ones). They come
--         out of the mailbox: units that appear elsewhere while a purchase waits are not the bought ones either
--       - crafted units at their materials' basis from the craft log
--       - vendor purchases at the price paid: only the purchases scan/Vendor.lua recorded (R.vendor lines of kind b,
--         FRV-469) written since the last look (FRV-492)
--       - anything else: looted at 0, also at an open merchant and for an item a vendor sells without limit (until
--         1.140 a rise at a merchant counted as bought there, and such an item at the vendor's price anywhere: a
--         Black Lotus out of a quest's package read "from a vendor, 50g")
--   * units go out (used in a craft, sold, vendored, destroyed, mailed, posted): the count falls, the average stays,
--     every origin gives its share
--   * units posted on the AH that come back unsold come back at what they left with, with their origins; a line of
--     the out book saved before 1.105 kept no origins and reads as units from earlier
--   * purchases older than a week, and the oldest of more than 6, merge into one bought part: they stay bought
--   * it starts once from the data of that moment: the units held at the craft log's estimate, the rest held before
--     the pool started (h: at no cost and counted as looted units everywhere, only named apart, FRV-423; an item a
--     vendor sells without limit from a vendor at its price); pools that started before keep their start as looted
--     units, nothing is rewritten
--   * the saved data is bounded: an emptied pool is gone, waiting purchases live 30 days
--   * units that left and are back within half a minute are the same units (a bag read before its container was
--     loaded, an item taken back out of a mail): they come back at what they left with; no look right after a login
--   * one-time repairs (r.poolRepair, each step once): 1 sets the cost of every looted part saved before to 0; 2
--     makes the units of a vendor part beyond the character's own recorded purchases of the item and what the other
--     characters' purchases of it leave (units mailed between them keep their origin) looted at no cost, for parts
--     that took a unit after vendor purchases began to be recorded (FRV-492); 3 takes units that can no longer be on the
--     AH out of the out book (FRV-929)
--   * an AH mail of gear with a random suffix ("Wild Leather Helmet of the Owl") is its item's (FM.MailKey, FRV-929)
--   * arrival by the mailbox reading (FRV-397): of an item's waiting lines as old as the last complete reading or
--     older, all units but those it still holds can have arrived; a rise takes waiting lines only up to that number,
--     wherever the look runs, and lines that can have arrived and no rise took enter at their price and leave again
--     once the reading is a minute newer than them, or at once when an earlier complete reading of the session held
--     all their units. Without a complete reading, only a rise at the mailbox takes them
--   * units mailed to another character of yours (FRV-398) leave the sender with their share of every part and wait
--     in the receiver's book; a rise there takes them after crafts, purchases and returns, with the parts they left with
-- The AH price is what the test sets (the cheapest of others); a vendor sells item 3 for 30c without limit, and one
-- with limited stock sells a Black Lotus for 50g.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Vendor.lua", "trade/Crafts.lua", "trade/Cost.lua",
    "trade/Pool.lua" }
local NOW = 1800000000
local S = 100 -- copper in 1s
local PEARL, LEATHER, THREAD, BRACERS = "5498", "2318", "3", "100"
local HEAVY, LEGGINGS = "4234", "15059" -- Heavy Leather, Wild Leather Leggings (FRV-392's cases)
local LOTUS = "13468" -- Black Lotus (FRV-492's case)

-- A session of the character "Ada" (or name). state.units[key] = what its bags and bank hold, state.ah[key] = the
-- item's AH price now, state.gold its gold; Look() = the bags changed and the AddOn takes its look 2 s later;
-- state.Collect(key, n) = the mailbox is opened, mail taken until n units of the item are held, and closed again
local function Session(saved, clock, name)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    -- a hearthstone: bags that read empty tell nothing
    local state = { units = { ["6948"] = 1 }, ah = {}, gold = 100000 }
    name = name or "Ada"
    env.clock = clock or NOW
    env.ForeverMarketDB = saved
    env.UnitName = function() return name end
    env.UnitNameUnmodified = function() return name end
    env.UnitGUID = function() return "G-" .. name end
    env.GetMoney = function() return state.gold end
    FM.InitializeSavedData()
    local r = FM.R()
    FM.StockUnits = function()
        local units = {}
        for key, n in pairs(state.units) do
            if n > 0 then units[key] = n end
        end
        return units
    end
    FM.FreshUnitPrice = function(key) return state.ah[key] end
    FM.VendorUnit = function(key, allowLimited)
        if key == THREAD then return 30 end
        if key == LOTUS and allowLimited ~= false then return 500000 end
        return nil
    end
    FM.Owned = function(key) return state.units[key] or 0, state.units[key] or 0, state.units[key] or 0, state.units[key] or 0 end
    FM.RecipeOf = function() return nil end
    FM.LatestRecord = function() return nil end
    r.names[PEARL], r.names[LEATHER], r.names[BRACERS] = "Small Lustrous Pearl", "Light Leather", "Turtle Scale Bracers"
    local function Look()
        env.FireEvent("BAG_UPDATE_DELAYED")
        return FM.PoolUpdate()
    end
    function state.Collect(key, n)
        env.FireEvent("MAIL_SHOW")
        state.units[key] = n
        local looked = Look()
        env.FireEvent("MAIL_CLOSED")
        return looked
    end
    return FM, env, state, r, Look
end

-- A started pool: the first look takes what is held then
local function Started(units, ah)
    local FM, env, state, r, Look = Session(nil)
    for key, n in pairs(units or {}) do state.units[key] = n end
    for key, price in pairs(ah or {}) do state.ah[key] = price end
    H.eq(Look(), true, "the first look")
    H.eq(FM.PoolActive(), true, "the pool has started")
    return FM, env, state, r, Look
end

-- A purchase from a vendor as scan/Vendor.lua writes it when its units reach the bags (FRV-469): R.vendor
-- "t,b,key,qty,money,char", t = now
local function VendorBuy(env, r, key, qty, money, char)
    if type(r.vendor) ~= "table" then r.vendor = {} end
    r.vendor[#r.vendor + 1] = table.concat({ tostring(env.clock), "b", key, tostring(qty), tostring(money), char or "Ada" }, ",")
end

-- An item's pool as "units at average" (the average rounded to copper)
local function Pool(FM, key)
    local p = FM.PoolOf(key)
    if not p then return "none" end
    return string.format("%s at %d", tostring(math.floor(p.n + 0.5)), math.floor(p.unit + 0.5))
end

-- The mailbox reading scan/worth/ saves (FRV-397): char's ("Ada") mailbox at second t holding held[key] units,
-- complete (R.mailboxFull) unless partial (the inbox did not show every mail). A complete reading of the logged-in
-- character also goes to FM.PoolMailRead, as SaveMailbox hands it
local function Reading(FM, r, t, held, char, partial)
    char = char or "Ada"
    local parts, ids = {}, {}
    for key, n in pairs(held or {}) do
        parts[#parts + 1] = FM.Enc(tonumber(key)) .. ":" .. FM.Enc(n)
        ids[tonumber(key)] = n
    end
    if type(r.mailbox) ~= "table" then r.mailbox = {} end
    if type(r.mailboxFull) ~= "table" then r.mailboxFull = {} end
    r.mailbox[char] = FM.Stamp(t) .. "|0|" .. table.concat(parts, ",")
    r.mailboxFull[char] = not partial and t or nil
    if not partial and char == FM.PlayerName() then FM.PoolMailRead(t, ids) end
end

---------------------------------------------------------------- purchases

H.test("pool: 20 bought at 2s and 20 at 3s are 40 at 2s 50c, whether the mail is collected once or twice", function()
    for _, collects in ipairs({ 1, 2 }) do
        local FM, _, state, r, Look = Started()
        FM.LogPurchase(PEARL, 20, 20 * 2 * S)
        FM.LogPurchase(PEARL, 20, 20 * 3 * S)
        H.eq(#r.buys, 2, "both purchases are in the purchase log")
        Look()
        H.eq(Pool(FM, PEARL), "none", "bought, still in the mail: not in the pool")
        if collects == 1 then
            state.Collect(PEARL, 40)
        else
            state.Collect(PEARL, 20)
            H.eq(Pool(FM, PEARL), "20 at 200", "the first mail: the purchase made first")
            state.Collect(PEARL, 40)
        end
        H.eq(Pool(FM, PEARL), "40 at 250", "collected " .. collects .. " time(s): 40 at 2s 50c")
        H.eq(#r.pool.Ada.wait, 0, "nothing waits any more")
    end
end)

H.test("pool: using or selling units lowers the count and keeps the average", function()
    local FM, _, state, _, Look = Started()
    FM.LogPurchase(PEARL, 20, 20 * 2 * S)
    FM.LogPurchase(PEARL, 20, 20 * 3 * S)
    state.Collect(PEARL, 40)
    state.units[PEARL] = 25 -- 15 used in a craft
    Look()
    H.eq(Pool(FM, PEARL), "25 at 250", "15 used: 25 left at the same 2s 50c")
    state.units[PEARL] = 3 -- 22 vendored
    Look()
    H.eq(Pool(FM, PEARL), "3 at 250", "22 more gone: still 2s 50c")
    state.units[PEARL] = 0
    Look()
    H.eq(Pool(FM, PEARL), "none", "all gone: no pool")
    H.eq(FM.R().pool.Ada.items[PEARL], nil, "and nothing saved for it")
end)

H.test("pool: units count when they arrive: 20 at 4s used while 20 at 2s wait in the mail leave 20 at 2s", function()
    local FM, _, state, _, Look = Started()
    FM.LogPurchase(PEARL, 20, 20 * 4 * S)
    state.Collect(PEARL, 20)
    H.eq(Pool(FM, PEARL), "20 at 400", "20 in the bags at 4s")
    FM.LogPurchase(PEARL, 20, 20 * 2 * S) -- bought and left in the mail
    Look()
    H.eq(Pool(FM, PEARL), "20 at 400", "the purchase alone changes nothing")
    state.units[PEARL] = 0 -- the 20 from the bags used in a craft
    Look()
    H.eq(Pool(FM, PEARL), "none", "the bags' 20 are used up")
    state.Collect(PEARL, 20) -- the mail collected
    H.eq(Pool(FM, PEARL), "20 at 200", "20 at 2s: the units in the mail could not have been the ones used")
end)

H.test("pool: units looted while a purchase waits in the mail are looted units", function()
    local FM, _, state, r, Look = Started()
    state.ah[PEARL] = 400
    FM.LogPurchase(PEARL, 20, 20 * 2 * S) -- left in the mail
    state.units[PEARL] = 20 -- 20 looted meanwhile, far from a mailbox
    Look()
    H.eq(Pool(FM, PEARL), "20 at 0", "the looted 20 cost nothing: not the purchase's 2s, not the AH's 4s")
    H.eq(#r.pool.Ada.wait, 1, "the purchase still waits")
    state.units[PEARL] = 0 -- used
    Look()
    state.Collect(PEARL, 20)
    H.eq(Pool(FM, PEARL), "20 at 200", "the mail collected: 20 at the 2s they cost")
    H.eq(#r.pool.Ada.wait, 0, "nothing waits any more")
    -- its mail, read at the mailbox before the units were taken, was no second purchase
    FM.LogPurchase(PEARL, 5, 5 * 3 * S)
    FM.PoolMail({ "Ada", "buyer", "Small Lustrous Pearl", "", FM.Enc(5), FM.Enc(1500), FM.Enc(1500), FM.Enc(0), FM.Enc(0) })
    H.eq(#r.pool.Ada.wait, 1, "one purchase of 5 waits")
end)

H.test("pool: a bag event at the mailbox or a merchant that moved no unit explains no later rise", function()
    local FM, env, state, r, Look = Started()
    state.ah[PEARL] = 400
    FM.LogPurchase(PEARL, 20, 20 * 2 * S) -- left in the mail
    -- at the open mailbox an item goes into another bag slot: the bags fire, no unit came or left, and the settled
    -- look says so (FM.CheckStock calls FM.PoolSettled when your bags and bank are unchanged)
    env.FireEvent("MAIL_SHOW")
    env.FireEvent("BAG_UPDATE_DELAYED")
    FM.PoolSettled()
    env.FireEvent("MAIL_CLOSED")
    env.clock = env.clock + 600
    state.units[PEARL] = 20 -- 20 looted ten minutes later, far from a mailbox
    Look()
    H.eq(Pool(FM, PEARL), "20 at 0", "the looted 20 at no cost, not at the purchase's 2s")
    H.eq(#r.pool.Ada.wait, 1, "the purchase still waits")
    state.Collect(PEARL, 40)
    H.eq(Pool(FM, PEARL), "40 at 100", "the mail collected: 20 more at the 2s they cost")
    -- the same at a merchant: bags rearranged there, then a drop of something it sells
    state.ah["777"] = 250
    env.FireEvent("MERCHANT_SHOW")
    env.FireEvent("BAG_UPDATE_DELAYED")
    FM.PoolSettled()
    env.FireEvent("MERCHANT_CLOSED")
    env.clock = env.clock + 600
    state.units["777"] = 4
    Look()
    H.eq(Pool(FM, "777"), "4 at 0", "4 found later: looted at no cost")
    -- a change seen at the open mailbox still takes what waits
    FM.LogPurchase(LEATHER, 10, 10 * 200)
    state.ah[LEATHER] = 500
    state.Collect(LEATHER, 10)
    H.eq(Pool(FM, LEATHER), "10 at 200", "a rise at the open mailbox takes the waiting purchase as before")
end)

H.test("pool: the first look of a session takes what waits, wherever it arrived", function()
    local FM, _, _, r = Started()
    FM.LogPurchase(PEARL, 20, 20 * 2 * S)
    -- the mail was collected and the game left before the AddOn looked: the next session's first look
    local FM2, _, state2, r2, Look2 = Session(FM.db)
    H.eq(#r2.pool.Ada.wait, 1, "the purchase waits in the saved data")
    state2.units[PEARL] = 20
    Look2()
    H.eq(Pool(FM2, PEARL), "20 at 200", "20 at the 2s they cost, without a mailbox seen in this session")
    H.eq(#r2.pool.Ada.wait, 0, "nothing waits any more")
    H.eq(r, r2, "the same saved data")
end)

H.test("pool: the pearls case: units bought long ago and used no longer raise what you paid", function()
    local FM, _, state, _, Look = Started()
    -- 100 dear pearls bought and collected, then used in crafts
    FM.LogPurchase(PEARL, 100, 100 * 5 * S)
    state.Collect(PEARL, 100)
    state.units[PEARL] = 0
    Look()
    -- lately 147 bought at about 2s 30c
    FM.LogPurchase(PEARL, 80, 80 * 213)
    FM.LogPurchase(PEARL, 67, 67 * 250)
    state.Collect(PEARL, 147)
    local p = FM.PoolOf(PEARL)
    H.eq(math.floor(p.n + 0.5), 147, "147 held")
    H.eq(math.floor(p.unit + 0.5), math.floor((80 * 213 + 67 * 250) / 147 + 0.5), "at what these 147 cost: 2s 30c, not 5s")
end)

H.test("pool: a won auction's mail is a purchase, a commodity purchase's mail is not one more", function()
    local FM, _, state, r, Look = Started()
    -- a won auction (an item that is no commodity): known only from its mail
    FM.PoolMail({ "Ada", "buyer", "Turtle Scale Bracers", "Seller", FM.Enc(1), FM.Enc(30000), FM.Enc(30000), FM.Enc(0), FM.Enc(0) })
    H.eq(#r.pool.Ada.wait, 1, "the bracers wait")
    state.Collect(BRACERS, 1)
    H.eq(Pool(FM, BRACERS), "1 at 30000", "taken out of the mail: 1 at the 3g it cost")
    -- a commodity purchase: recorded at the purchase, its mail read later adds nothing
    FM.LogPurchase(PEARL, 20, 4000)
    FM.PoolMail({ "Ada", "buyer", "Small Lustrous Pearl", "", FM.Enc(20), FM.Enc(4000), FM.Enc(4000), FM.Enc(0), FM.Enc(0) })
    H.eq(#r.pool.Ada.wait, 1, "one purchase waits, not two")
    state.Collect(PEARL, 20)
    H.eq(Pool(FM, PEARL), "20 at 200", "20 at 2s")
    -- another character's mail is not this one's purchase
    FM.PoolMail({ "Bee", "buyer", "Small Lustrous Pearl", "", FM.Enc(5), FM.Enc(5000), FM.Enc(5000), FM.Enc(0), FM.Enc(0) })
    H.eq(#r.pool.Ada.wait, 0, "nothing waits for Ada")
end)

-- FRV-1226: the purchases are read once per change of the log; a mail sets a line that is not the newest one
H.test("pool: what you last bought an item at follows its mail, also when another purchase came after it", function()
    local FM, env, _, r = Started()
    FM.LogPurchase(PEARL, 20, 4000)
    FM.LogPurchase(BRACERS, 1, 500)
    H.eq(FM.LastBought(PEARL), 200, "the quote")
    local record = { "Ada", "buyer", "Small Lustrous Pearl", "", FM.Enc(20), FM.Enc(3000), FM.Enc(3000), FM.Enc(0), FM.Enc(0) }
    r.invoices[#r.invoices + 1] = FM.Stamp(env.clock) .. "," .. table.concat(record, ",") .. "," .. FM.Stamp(env.clock)
    H.eq(FM.BuysPaid({ { sent = env.clock, list = "invoices", record = record } }), 1, "one line set")
    H.eq(FM.LastBought(PEARL), 150, "what was paid")
    H.eq(FM.LastBought(BRACERS), 500, "the other item as it was")
end)

-- FRV-914: the AH can take less than the quote a purchase was logged at. Its won mail says so before its units leave the
-- mailbox, so the units still waiting cost what the mail says
H.test("pool: units on their way cost what their mail says when the AH took less than the quote (FRV-914)", function()
    local FM, env, state, r, Look = Started()
    -- a mail of 20 pearls, logged as scan/Ledger.lua logs one it reads
    local function MailRead(qty, money)
        local record = { "Ada", "buyer", "Small Lustrous Pearl", "", FM.Enc(qty), FM.Enc(money), FM.Enc(money), FM.Enc(0), FM.Enc(0) }
        r.invoices[#r.invoices + 1] = FM.Stamp(env.clock) .. "," .. table.concat(record, ",") .. "," .. FM.Stamp(env.clock)
        return FM.BuysPaid({ { sent = env.clock, list = "invoices", record = record } })
    end
    FM.LogPurchase(BRACERS, 1, 500)
    FM.LogPurchase(PEARL, 20, 4000)
    H.eq(MailRead(20, 3000), 1, "one line set")
    H.eq(r.buys[2]:match("^%d+,[^,]+,(%d+,%d+),"), "20,3000", "the purchase log")
    H.eq(#r.pool.Ada.wait, 2, "both purchases still wait")
    H.eq(r.pool.Ada.wait[1]:match("^%d+,[^,]+,([%d%.]+,[%d%.]+),c"), "1,500", "the other item's as it was")
    Look()
    state.Collect(PEARL, 20)
    H.eq(Pool(FM, PEARL), "20 at 150", "20 at the 1s 50c the AH took, not at the 2s of the quote")

    -- 8 of the next 20 already taken out: the 12 on their way cost their share of the mail's total
    env.clock = env.clock + 86400
    FM.LogPurchase(PEARL, 20, 4000)
    local wait = r.pool.Ada.wait
    wait[#wait] = wait[#wait]:gsub(",20,4000,c", ",12,2400,c")
    H.eq(MailRead(20, 3000), 1, "its line set")
    H.eq(wait[#wait]:match(",([%d%.]+,[%d%.]+),c"), "12,1800", "12 at 1s 50c")

    -- two purchases a minute apart, both for less (FRV-1214): the units of each at its own mail's total
    env.clock = env.clock + 86400
    FM.LogPurchase(PEARL, 5, 500)
    env.clock = env.clock + 60
    FM.LogPurchase(PEARL, 10, 1000)
    H.eq(MailRead(5, 400), 0, "5 of the 10 could be a part of the other one's")
    H.eq(MailRead(10, 900), 2, "both lines set")
    H.same({ wait[#wait - 1]:match(",([%d%.]+,[%d%.]+),c"), (wait[#wait]:match(",([%d%.]+,[%d%.]+),c")) }, { "5,400", "10,900" }, "both on their way")
end)

---------------------------------------------------------------- arrival by the mailbox reading (FRV-397)

-- The acceptance case, the maintainer's Heavy Leather of 2026-12-06 and 12-07 (FRV-392): 368 bought in three lots
-- and taken out of the mail while a craft used 11 of them before the look. Until 1.107 the 11 kept waiting, and the
-- next day's 120 at 4s 20c were booked as 11 at the old prices and 109 at 4s 20c, with 11 of them waiting again
H.test("pool: units used before the look end their purchase's line; the next purchase is booked at its own price", function()
    local FM, env, state, r, Look = Started()
    FM.LogPurchase(HEAVY, 120, 120 * 362)
    FM.LogPurchase(HEAVY, 245, 93958) -- 3s 83.5c each
    FM.LogPurchase(HEAVY, 3, 3 * 350)
    env.clock = NOW + 60
    Reading(FM, r, NOW + 60, { [HEAVY] = 368 })
    Look()
    H.eq(#r.pool.Ada.wait, 3, "all 368 in the mail: the three purchases wait")
    -- all taken, 11 used by a craft before the look; the reading after the take holds none of them
    env.clock = NOW + 90
    Reading(FM, r, NOW + 90, {})
    state.Collect(HEAVY, 357)
    local p = FM.PoolOf(HEAVY)
    H.same({ math.floor(p.n + 0.5), math.floor(p.goldN + 0.5), p.freeN }, { 357, 357, 0 }, "357 bought, none looted")
    H.eq(#r.pool.Ada.wait, 0, "no line waits: the 11 came and left between two looks")
    -- used in crafts later
    env.clock = NOW + 3600
    state.units[HEAVY] = 0
    Look()
    H.eq(Pool(FM, HEAVY), "none", "all used")
    -- the next day 120 at 4s 20c in three purchases, collected
    env.clock = NOW + 86400
    FM.LogPurchase(HEAVY, 43, 43 * 420)
    FM.LogPurchase(HEAVY, 9, 9 * 420)
    FM.LogPurchase(HEAVY, 68, 68 * 420)
    env.clock = NOW + 86400 + 120
    Reading(FM, r, NOW + 86400 + 120, {})
    state.Collect(HEAVY, 120)
    p = FM.PoolOf(HEAVY)
    H.same({ p.n, p.cost, p.goldN }, { 120, 50400, 120 }, "120 units for 50400c: 4s 20c each, all bought")
    H.eq(#r.pool.Ada.wait, 0, "and nothing waits again")
end)

H.test("pool: a session's first look takes a waiting purchase only when the reading says it left the mail", function()
    -- the reading (newer than the purchase) still holds it: 20 looted before a /reload are looted, the purchase waits
    local FM, _, _, r = Started()
    FM.LogPurchase(PEARL, 20, 20 * 2 * S)
    Reading(FM, r, NOW + 120, { [PEARL] = 20 })
    local FM2, _, state2, r2, Look2 = Session(FM.db, NOW + 600)
    state2.units[PEARL] = 20
    Look2()
    H.eq(Pool(FM2, PEARL), "20 at 0", "the 20 looted at no cost (FRV-395), not at the purchase's 2s")
    H.eq(#r2.pool.Ada.wait, 1, "the purchase still waits")
    -- the mail collected before the /reload: the reading no longer holds it, the first look takes it as bought
    local FM3, _, _, r3 = Started()
    FM3.LogPurchase(PEARL, 20, 20 * 2 * S)
    Reading(FM3, r3, NOW + 120, {})
    local FM4, _, state4, r4, Look4 = Session(FM3.db, NOW + 600)
    state4.units[PEARL] = 20
    Look4()
    H.eq(Pool(FM4, PEARL), "20 at 200", "20 at the 2s they cost")
    H.eq(#r4.pool.Ada.wait, 0, "nothing waits any more")
end)

H.test("pool: away from the mailbox a rise takes what the reading says left the mail; an incomplete reading does not", function()
    local FM, env, state, r, Look = Started()
    FM.LogPurchase(PEARL, 20, 20 * 2 * S)
    env.clock = NOW + 30
    Reading(FM, r, NOW + 30, {}) -- taken out of the mail
    env.clock = NOW + 40
    state.units[PEARL] = 20 -- the look comes later, away from the mailbox
    Look()
    H.eq(Pool(FM, PEARL), "20 at 200", "bought, at the 2s they cost")
    -- more mail on the server than the inbox showed: the reading tells nothing, the rule before 1.108 stands
    FM.LogPurchase(LEATHER, 10, 10 * 200)
    env.clock = NOW + 300
    Reading(FM, r, NOW + 300, {}, "Ada", true)
    state.units[LEATHER] = 10
    Look()
    H.eq(Pool(FM, LEATHER), "10 at 0", "away from the mailbox: looted, as before")
    H.eq(#r.pool.Ada.wait, 1, "the purchase still waits: nothing is dropped")
    state.units[LEATHER] = 0
    Look()
    state.Collect(LEATHER, 10)
    H.eq(Pool(FM, LEATHER), "10 at 200", "a rise at the mailbox takes it, as before")
end)

H.test("pool: a reading older than the take at the mailbox does not decide that look", function()
    local FM, env, state, r = Started()
    FM.LogPurchase(PEARL, 20, 20 * 2 * S)
    Reading(FM, r, NOW + 60, { [PEARL] = 20 }) -- seen in the mail
    -- taken out; the look comes before the reading after the take was saved
    env.clock = NOW + 120
    state.Collect(PEARL, 20)
    H.eq(Pool(FM, PEARL), "20 at 200", "a rise at the mailbox: bought, as without a reading")
    H.eq(#r.pool.Ada.wait, 0, "nothing waits")
end)

H.test("pool: a line that arrived unseen ends once the reading is a minute newer, and moves the average towards it", function()
    local FM, env, state, r, Look = Started()
    FM.LogPurchase(PEARL, 10, 10 * S)
    state.Collect(PEARL, 10)
    H.eq(Pool(FM, PEARL), "10 at 100", "10 at 1s")
    -- 10 more at 3s: taken out of the mail and used before any look
    FM.LogPurchase(PEARL, 10, 10 * 3 * S)
    env.clock = NOW + 59
    Reading(FM, r, NOW + 59, {})
    Look()
    H.eq(#r.pool.Ada.wait, 1, "a reading 59 s newer: the mail may still be on its way, the line waits")
    H.eq(Pool(FM, PEARL), "10 at 100", "nothing changed")
    env.clock = NOW + 60
    Reading(FM, r, NOW + 60, {})
    -- a purchase after the reading waits whatever the reading holds
    env.clock = NOW + 61
    FM.LogPurchase(PEARL, 5, 5 * 4 * S)
    Look()
    H.eq(Pool(FM, PEARL), "10 at 200", "the 10 at 3s came and left: (10 x 1s + 10 x 3s) / 20 for the 10 held")
    H.eq(#r.pool.Ada.wait, 1, "only the purchase newer than the reading waits")
    H.eq(r.pool.Ada.wait[1]:match("^%d+,%d+,(%d+),"), "5", "its 5 units")
end)

-- Review round 1 of PR 160: a purchase taken out within a minute of buying it and used before the look. The reading
-- at the mailbox's opening held all of it, so its mail had arrived: the units that came and left end their line at
-- once, and neither a later skinned rise nor the next purchase is booked on it
H.test("pool: units collected and used within a minute of their purchase end their line at once", function()
    local FM, env, state, r, Look = Started()
    FM.LogPurchase(HEAVY, 245, 93958) -- 3s 83.5c each
    FM.LogPurchase(HEAVY, 3, 3 * 350)
    env.clock = NOW + 20
    Reading(FM, r, NOW + 20, { [HEAVY] = 248 }) -- the mailbox opened: all in the mail
    env.clock = NOW + 26
    Reading(FM, r, NOW + 26, {}) -- all taken, 11 used by a craft before the look
    state.Collect(HEAVY, 237)
    H.eq(#r.pool.Ada.wait, 0, "no line waits: the reading at the opening saw all 248 in the mail")
    H.eq(Pool(FM, HEAVY), "237 at 383", "the 11 came and left: (245 x 3s 83.5c + 3 x 3s 50c) / 248")
    -- skinned later, away from the mailbox: looted, not bought
    env.clock = NOW + 3600
    state.units[HEAVY] = 242
    Look()
    local p = FM.PoolOf(HEAVY)
    H.same({ p.n, p.freeN }, { 242, 5 }, "the 5 skinned are looted at no cost")
    -- the next day's purchase, collected within a minute: booked at its own price, nothing waits
    env.clock = NOW + 86400
    FM.LogPurchase(HEAVY, 120, 120 * 420)
    env.clock = NOW + 86400 + 20
    Reading(FM, r, NOW + 86400 + 20, { [HEAVY] = 120 })
    env.clock = NOW + 86400 + 30
    Reading(FM, r, NOW + 86400 + 30, {})
    state.Collect(HEAVY, 362)
    H.eq(r.pool.Ada.items[HEAVY]:find("b:" .. (NOW + 86400) .. ":120:50400", 1, true) ~= nil, true, "120 at 4s 20c each")
    H.eq(#r.pool.Ada.wait, 0, "nothing waits")
end)

-- Review round 1 of PR 160: a won auction's line is written when its mail is read, here at its take, and the
-- reading after the take can carry the same second
H.test("pool: a won auction whose line has the second of the reading after its take arrives bought", function()
    local FM, env, state, r = Started()
    env.clock = NOW + 101
    FM.PoolMail({ "Ada", "buyer", "Turtle Scale Bracers", "Seller", FM.Enc(1), FM.Enc(30000), FM.Enc(30000), FM.Enc(0), FM.Enc(0) })
    Reading(FM, r, NOW + 101, {})
    state.Collect(BRACERS, 1)
    H.eq(Pool(FM, BRACERS), "1 at 30000", "bought at the 3g it cost, not looted")
    H.eq(#r.pool.Ada.wait, 0, "nothing waits")
end)

H.test("pool: a won auction and a commodity purchase both arrive by the reading", function()
    local FM, env, state, r, Look = Started()
    FM.PoolMail({ "Ada", "buyer", "Turtle Scale Bracers", "Seller", FM.Enc(1), FM.Enc(30000), FM.Enc(30000), FM.Enc(0), FM.Enc(0) })
    FM.LogPurchase(PEARL, 20, 4000)
    env.clock = NOW + 30
    Reading(FM, r, NOW + 30, { [BRACERS] = 1 }) -- the pearls taken, the bracers still in the mail
    state.units[BRACERS], state.units[PEARL] = 1, 20 -- away from the mailbox
    Look()
    H.eq(Pool(FM, PEARL), "20 at 200", "the commodity purchase arrived")
    H.eq(Pool(FM, BRACERS), "1 at 0", "the won bracers are still in the mail: this pair was looted")
    H.eq(#r.pool.Ada.wait, 1, "the won auction waits")
    state.units[BRACERS] = 0
    Look()
    env.clock = NOW + 100
    Reading(FM, r, NOW + 100, {})
    state.units[BRACERS] = 1
    Look()
    H.eq(Pool(FM, BRACERS), "1 at 30000", "taken out: at the 3g it cost")
    H.eq(#r.pool.Ada.wait, 0, "nothing waits")
end)

---------------------------------------------------------------- mail between your characters (FRV-398)

-- Ada's 8 Wild Leather Leggings crafted at 1g 23s 30c each (FRV-392: Elfiehu's, mailed to his second character)
local function Leggings(FM, r, state, Look)
    r.pool.Ada.items[LEGGINGS] = "8|98640|c:" .. NOW .. ":8:98640"
    state.units[LEGGINGS] = 8
    Look()
    H.eq(Pool(FM, LEGGINGS), "8 at 12330", "8 crafted at 1g 23s 30c")
end

H.test("pool: units mailed to another character of yours keep what they cost and their origin there", function()
    local FM, env, state, r, Look = Started()
    Leggings(FM, r, state, Look)
    -- attached at the mailbox: they leave the bags at once, the server confirms the mail later
    env.FireEvent("MAIL_SHOW")
    env.clock = NOW + 5
    state.units[LEGGINGS] = 0
    Look()
    env.clock = NOW + 50
    FM.PoolSent("Bee", { [tonumber(LEGGINGS)] = 8 })
    env.FireEvent("MAIL_CLOSED")
    H.eq(Pool(FM, LEGGINGS), "none", "the sender's pool lost them")
    H.same(r.pool.Bee.wait, { (NOW + 50) .. "," .. LEGGINGS .. ",8,98640,m,c:" .. NOW .. ":8:98640" },
        "Bee's book: 8 waiting with a crafted part of 9g 86s 40c")
    -- Bee logs in and takes the mail
    local FM2, env2, state2, r2, Look2 = Session(FM.db, NOW + 600, "Bee")
    H.eq(Look2(), true, "its first look starts its pool")
    env2.clock = NOW + 660
    Reading(FM2, r2, NOW + 660, {}, "Bee")
    state2.Collect(LEGGINGS, 8)
    H.eq(r2.pool.Bee.items[LEGGINGS], "8|98640|c:" .. NOW .. ":8:98640", "8 crafted at 1g 23s 30c each, not looted")
    H.eq(#r2.pool.Bee.wait, 0, "nothing waits")
    -- posted there: what they cost goes out on the AH with them
    r2.posts[#r2.posts + 1] = table.concat({ FM2.Stamp(NOW + 700), "Bee", LEGGINGS, FM2.Enc(8), FM2.Enc(15000), "2", "i" }, ",")
    env2.clock = NOW + 700
    state2.units[LEGGINGS] = 0
    Look2()
    H.eq(r2.pool.Bee.out[LEGGINGS], "8|98640|" .. (NOW + 700) .. "|c:" .. NOW .. ":8:98640", "on the AH at what they cost")
end)

H.test("pool: a mail of bought and looted units arrives as both, at what they cost", function()
    local FM, env, state, r, Look = Started()
    r.pool.Ada.items[PEARL] = "10|600|b:" .. NOW .. ":6:600;l:" .. NOW .. ":4:0"
    state.units[PEARL] = 10
    Look()
    -- the server confirms the mail first, the 5 leave the bags before the look after it
    env.FireEvent("MAIL_SHOW")
    FM.PoolSent("Bee", { [tonumber(PEARL)] = 5 })
    state.units[PEARL] = 5
    Look()
    env.FireEvent("MAIL_CLOSED")
    H.eq(Pool(FM, PEARL), "5 at 60", "5 left with Ada: 3 bought and 2 looted")
    H.same(r.pool.Bee.wait, { NOW .. "," .. PEARL .. ",5,300,m,b:" .. NOW .. ":3:300;l:" .. NOW .. ":2:0" },
        "3 bought for 3s and 2 looted on their way")
    local FM2, env2, state2, r2, Look2 = Session(FM.db, NOW + 600, "Bee")
    Look2()
    env2.clock = NOW + 660
    Reading(FM2, r2, NOW + 660, {}, "Bee")
    state2.Collect(PEARL, 5)
    local p = FM2.PoolOf(PEARL)
    H.same({ p.n, p.goldN, p.gold, p.freeN }, { 5, 3, 300, 2 }, "3 bought for 3s, 2 looted at no cost")
end)

H.test("pool: mail from your characters arrives in parts, after the purchases; its line lives 30 days", function()
    local FM, env, state, r, Look = Started()
    Leggings(FM, r, state, Look)
    env.FireEvent("MAIL_SHOW")
    FM.PoolSent("Bee", { [tonumber(LEGGINGS)] = 8 })
    state.units[LEGGINGS] = 0
    Look()
    env.FireEvent("MAIL_CLOSED")
    -- a mail to the character itself writes nothing (scan/Characters.lua passes no stranger's mail at all)
    FM.PoolSent("Ada", { [tonumber(LEGGINGS)] = 8 })
    H.eq(#r.pool.Ada.wait, 0, "nothing waits for Ada")
    H.eq(#r.pool.Bee.wait, 1, "one line for Bee")
    -- Bee bought 2 on the AH at 1g each; it takes 5 of the 10 in its mail: the purchase first, then 3 mailed ones
    local FM2, env2, state2, r2, Look2 = Session(FM.db, NOW + 600, "Bee")
    Look2()
    FM2.LogPurchase(LEGGINGS, 2, 2 * 10000)
    env2.clock = NOW + 660
    Reading(FM2, r2, NOW + 660, { [LEGGINGS] = 5 }, "Bee")
    state2.Collect(LEGGINGS, 5)
    local p = FM2.PoolOf(LEGGINGS)
    H.same({ p.n, p.gold }, { 5, 20000 + 3 * 12330 }, "2 bought at 1g, 3 crafted at 1g 23s 30c")
    H.same(r2.pool.Bee.wait, { NOW .. "," .. LEGGINGS .. ",5,61650,m,c:" .. NOW .. ":5:61650" }, "the line shrank to 5")
    -- the rest later
    env2.clock = NOW + 720
    Reading(FM2, r2, NOW + 720, {}, "Bee")
    state2.Collect(LEGGINGS, 10)
    p = FM2.PoolOf(LEGGINGS)
    H.same({ p.n, p.gold }, { 10, 20000 + 98640 }, "all 10 at what they cost")
    H.eq(#r2.pool.Bee.wait, 0, "nothing waits")
    -- a line never taken is gone after a mail's life
    local FM3, env3, state3, r3, Look3 = Started()
    Leggings(FM3, r3, state3, Look3)
    FM3.PoolSent("Bee", { [tonumber(LEGGINGS)] = 8 })
    state3.units[LEGGINGS] = 0
    Look3()
    local _, env4, _, r4, Look4 = Session(FM3.db, NOW + 29 * 86400, "Bee")
    Look4()
    Look4()
    H.eq(#r4.pool.Bee.wait, 1, "after 29 days it still waits")
    env4.clock = NOW + 31 * 86400
    Look4()
    H.eq(#r4.pool.Bee.wait, 0, "after 30 days it is gone")
end)

-- Review round 1 of PR 160: mailed units the receiver takes out and uses before its look end their line by the
-- reading, as purchases do, with the parts they left with
H.test("pool: mailed units that came and left before the look end their line with the parts they left with", function()
    local FM, env, state, r, Look = Started()
    Leggings(FM, r, state, Look)
    env.FireEvent("MAIL_SHOW")
    FM.PoolSent("Bee", { [tonumber(LEGGINGS)] = 8 })
    state.units[LEGGINGS] = 0
    Look()
    env.FireEvent("MAIL_CLOSED")
    -- Bee holds 2 looted ones; it takes the 8 and uses them before its look
    local FM2, env2, state2, r2, Look2 = Session(FM.db, NOW + 600, "Bee")
    Look2()
    r2.pool.Bee.items[LEGGINGS] = "2|0|l:" .. (NOW + 600) .. ":2:0"
    state2.units[LEGGINGS] = 2
    Look2()
    env2.clock = NOW + 660
    Reading(FM2, r2, NOW + 660, {}, "Bee")
    state2.Collect(LEGGINGS, 2)
    H.eq(#r2.pool.Bee.wait, 0, "the line ended")
    H.eq(Pool(FM2, LEGGINGS), "2 at 9864", "the 8 crafted at 1g 23s 30c came and left: (2 x 0 + 8 x 1g 23s 30c) / 10")
    local p = FM2.PoolOf(LEGGINGS)
    H.same({ p.n, math.floor(p.freeN * 10 + 0.5) }, { 2, 4 }, "of the 2 held, 0.4 looted and 1.6 crafted")
end)

---------------------------------------------------------------- other ways in

H.test("pool: looted units cost nothing, whatever the AH asks, and none waits for a price", function()
    local FM, _, state, r, Look = Started()
    state.ah[LEATHER] = 240
    state.units[LEATHER] = 12 -- skinned
    Look()
    H.eq(Pool(FM, LEATHER), "12 at 0", "12 at no cost, not at the 2s 40c the AH asks")
    H.eq(r.pool.Ada.items[LEATHER], "12|0|l:" .. NOW .. ":12:0", "one looted part, the saved text")
    local p = FM.PoolOf(LEATHER)
    H.same({ p.n, p.cost, p.goldN, p.gold, p.freeN }, { 12, 0, 0, 0, 12 }, "12 units, none of them cost gold")
    state.units[LEATHER] = 24
    Look()
    H.eq(r.pool.Ada.items[LEATHER], "24|0|l:" .. NOW .. ":24:0", "12 more join the looted part")
    -- an item nobody sells: in the pool at once, at no cost
    state.units[PEARL] = 5
    Look()
    H.eq(Pool(FM, PEARL), "5 at 0", "no price anywhere: in the pool all the same")
    -- the saved text reads back to the same pool
    H.eq(r.pool.Ada.items[PEARL], "5|0|l:" .. NOW .. ":5:0", "saved")
end)

-- The acceptance case of FRV-395: 9 Major Healing Potions bought for 3g 1s 95c and 2 looted
H.test("pool: a pool of bought and looted units: what cost gold, the units used take their share of every part", function()
    local FM, _, state, r, Look = Started()
    state.ah[PEARL] = 3372
    FM.LogPurchase(PEARL, 9, 30195)
    state.Collect(PEARL, 9)
    state.units[PEARL] = 11 -- 2 looted
    Look()
    local p = FM.PoolOf(PEARL)
    H.same({ p.n, p.cost, p.goldN, p.gold, p.freeN }, { 11, 30195, 9, 30195, 2 }, "11 units, 30195c, 9 cost gold")
    H.same({ FM.PaidBasis(PEARL, 11) }, { 9, 30195, 2 }, "the basis of all 11: 9 at 30195c, 2 at no cost")
    -- one used: every part gives its share
    state.units[PEARL] = 10
    Look()
    p = FM.PoolOf(PEARL)
    H.eq(math.floor(p.cost + 0.5), 27450, "10 left at 27450c")
    H.eq(string.format("%.2f / %.2f", p.goldN, p.freeN), "8.18 / 1.82", "8.18 bought, 1.82 looted")
    H.eq(r.pool.Ada.items[PEARL], "10|27450|b:" .. NOW .. ":8.182:27450;l:" .. NOW .. ":1.818:0", "the saved text")
end)

-- FRV-401: the parts are saved with at most 3 decimals, so three purchases of 10 with 8 units used leave three bought
-- parts of 7.333: 21.999 units in a pool of 22. The basis of all 22 is still all 22 (Picks' "you paid", the Sell tab's
-- "they cost you"); units the parts do not explain and units beyond the pool still read as partial
H.test("pool: parts that miss the pool's units only by their rounding are the basis of the whole pool", function()
    local FM, env, state, r, Look = Started()
    for i = 1, 3 do
        env.clock = NOW + i * 3600
        FM.LogPurchase(PEARL, 10, 10 * 2 * S)
        state.Collect(PEARL, 10 * i)
    end
    state.units[PEARL] = 22 -- 8 used in a craft
    Look()
    local p = FM.PoolOf(PEARL)
    H.eq(string.format("%.3f of %d", p.goldN + p.freeN, p.n), "21.999 of 22", "the saved parts add up to 21.999")
    local goldN, gold, freeN = FM.PaidBasis(PEARL, 22)
    H.same({ goldN, freeN }, { 22, 0 }, "the basis of all 22: all 22 cost gold, exactly")
    H.eq(math.floor(gold + 0.5), 4400, "at the 4400c the pool holds")
    goldN, gold, freeN = FM.PaidBasis(PEARL, 11)
    H.same({ goldN, freeN, math.floor(gold + 0.5) }, { 11, 0, 2200 }, "half of them: 11 at half the copper")
    -- a request beyond the pool: only the pool's 22 have a known cost
    goldN, gold, freeN = FM.PaidBasis(PEARL, 30)
    H.same({ goldN, freeN, math.floor(gold + 0.5) }, { 22, 0, 4400 }, "30 asked: 22 known, 8 not")
    -- bought and looted parts that miss by their rounding: each origin its share, adding up to the units asked for
    r.pool.Ada.items[LEATHER] = "22|3000|b:" .. NOW .. ":14.666:3000;l:" .. NOW .. ":7.333:0"
    goldN, gold, freeN = FM.PaidBasis(LEATHER, 22)
    H.eq(string.format("%.3f + %.3f = %s", goldN, freeN, tostring(goldN + freeN)), "14.667 + 7.333 = 22",
        "14.667 cost gold, 7.333 none, all 22 known")
    H.eq(gold, 3000, "the copper stays")
    -- parts that really leave units unexplained: partial as before
    r.pool.Ada.items[LEATHER] = "22|3000|b:" .. NOW .. ":20:3000"
    H.same({ FM.PaidBasis(LEATHER, 22) }, { 20, 3000, 0 }, "20 of 22 explained: 2 of unknown cost")
    r.pool.Ada.items[LEATHER] = "22|3000|b:" .. NOW .. ":21.98:3000"
    H.same({ FM.PaidBasis(LEATHER, 22) }, { 21.98, 3000, 0 }, "0.02 short: more than rounding, still partial")
end)

H.test("pool: vendor purchases enter at the price scan/Vendor.lua recorded, never at the gold that left", function()
    local FM, env, state, r, Look = Started()
    state.ah[THREAD] = 90 -- the AH is dearer than the vendor
    env.FireEvent("MERCHANT_SHOW")
    -- 10 thread bought at this merchant's 25c (a vendor elsewhere asks 30c): the line is written as they arrive
    state.units[THREAD], state.gold = 10, state.gold - 250
    VendorBuy(env, r, THREAD, 10, 250)
    Look()
    H.eq(Pool(FM, THREAD), "10 at 25", "the 25c paid, not a vendor price known elsewhere")
    H.eq(FM.PoolOf(THREAD).parts[1].kind, "v", "from a vendor")
    -- limited stock at 5s. A repair of 1g and an AH purchase of 3g between the two looks are no part of what the 4
    -- units cost
    env.clock = env.clock + 10
    FM.LogPurchase(PEARL, 10, 30000)
    state.units["777"], state.gold = 4, state.gold - 2000 - 10000 - 30000
    VendorBuy(env, r, "777", 4, 2000)
    Look()
    H.eq(Pool(FM, "777"), "4 at 500", "4 at the 5s paid")
    H.eq(Pool(FM, PEARL), "none", "the pearls bought meanwhile still wait in the mail")
    -- two clicks in one second, at two prices: both
    env.clock = env.clock + 10
    VendorBuy(env, r, THREAD, 5, 100)
    VendorBuy(env, r, THREAD, 5, 150)
    state.units[THREAD], state.gold = 20, state.gold - 250
    Look()
    H.eq(Pool(FM, THREAD), "20 at 25", "10 more: 5 at 20c, 5 at 30c")
    -- an item bought for items or a currency, or bought back after more than half a minute: no line, like looted
    -- units
    state.ah["778"] = 250
    state.units["778"], state.gold = 2, state.gold - 9000
    Look()
    H.eq(Pool(FM, "778"), "2 at 0", "no purchase recorded: no cost, not the AH price nor the 90s that left")
    env.FireEvent("MERCHANT_CLOSED")
    -- the gold of the last look, saved by 1.62.0 to 1.62.3, is dropped
    r.pool.Ada.money = 12345
    state.units[THREAD] = 19
    Look()
    H.eq(r.pool.Ada.money, nil, "the saved gold of an earlier build is gone after a look")
end)

H.test("pool: crafted units enter at their materials' basis from the craft log, the materials leave", function()
    local FM, _, state, r, Look = Started()
    FM.LogPurchase(LEATHER, 20, 20 * 200)
    state.Collect(LEATHER, 20)
    -- a craft of 2 bracers from 8 leather: the craft log's line with the materials' basis (8 x 2s = 16s)
    r.crafts = { string.format("%d,%s,2,2,Ada,900,%s:8:1600:20", NOW, BRACERS, LEATHER) }
    state.units[LEATHER], state.units[BRACERS] = 12, 2
    state.ah[BRACERS] = 5000 -- what the AH asks does not matter
    Look()
    H.eq(Pool(FM, BRACERS), "2 at 800", "2 bracers at the 8s of leather each took")
    H.eq(Pool(FM, LEATHER), "12 at 200", "the leather: 8 fewer, the same 2s")
    -- the same batch goes on: its line grows, only the new units enter
    r.crafts[1] = string.format("%d,%s,3,3,Ada,900,%s:12:2400:20", NOW, BRACERS, LEATHER)
    state.units[LEATHER], state.units[BRACERS] = 8, 3
    Look()
    H.eq(Pool(FM, BRACERS), "3 at 800", "one more bracer at its 8s")
    -- a look without a change adds nothing
    Look()
    H.eq(Pool(FM, BRACERS), "3 at 800", "nothing twice")
end)

H.test("pool: units posted on the AH come back at what they left with, sold ones do not come back", function()
    local FM, _, state, r, Look = Started()
    FM.LogPurchase(BRACERS, 5, 5 * 1000)
    state.Collect(BRACERS, 5)
    state.ah[BRACERS] = 9000
    -- 4 posted
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(NOW), "Ada", BRACERS, FM.Enc(4), FM.Enc(9000), "2", "i" }, ",")
    state.units[BRACERS] = 1
    Look()
    H.eq(Pool(FM, BRACERS), "1 at 1000", "1 left at its 10s")
    -- one sold: its mail is read
    FM.PoolMail({ "Ada", "seller", "Turtle Scale Bracers", "Buyer", FM.Enc(1), FM.Enc(9000), FM.Enc(9000), FM.Enc(18), FM.Enc(450) })
    -- the other 3 expired and are taken out of the mail
    state.Collect(BRACERS, 4)
    H.eq(Pool(FM, BRACERS), "4 at 1000", "3 back at the 10s they left with, not at the AH's 90s")
    -- one more appears that no post explains: looted, at no cost
    state.units[BRACERS] = 5
    Look()
    H.eq(Pool(FM, BRACERS), "5 at 800", "(4 x 10s + 1 x 0) / 5")
end)

-- An item a vendor sells without limit (thread, 30c): a rise nothing recorded explains is looted at no cost, at a
-- merchant that sells it and away from any merchant (traded, mailed by someone else). Until 1.140 it entered from a
-- vendor at 30c anywhere; every purchase from a vendor is recorded since 1.134 (FRV-492: 17 Roasted Quail looted read
-- "from a vendor, 7s 58c")
H.test("pool: an unexplained rise of an item a vendor sells without limit is looted, at a merchant too", function()
    local FM, env, state, r, Look = Started()
    state.units[THREAD] = 4 -- far from a merchant
    Look()
    H.eq(r.pool.Ada.items[THREAD], "4|0|l:" .. NOW .. ":4:0", "4 looted at no cost, not the vendor's 30c")
    env.FireEvent("MERCHANT_SHOW")
    state.units[THREAD] = 10
    Look()
    env.FireEvent("MERCHANT_CLOSED")
    H.eq(r.pool.Ada.items[THREAD], "10|0|l:" .. NOW .. ":10:0", "6 more at a merchant that sells it, none bought: looted")
end)

-- FRV-492, the maintainer's Black Lotus of 2026-12-11 (1.140.0): it came out of the package a Booty Bay NPC gives for
-- a weekly quest, opened at that NPC (a merchant), and read "1 from a vendor, 50g each" (the price of a vendor with
-- limited stock). A unit is from a vendor only when a purchase line covers it
H.test("pool: a unit looted at an open merchant or just after it closed is looted; a recorded purchase there is from a vendor", function()
    local FM, env, state, r, Look = Started()
    env.FireEvent("MERCHANT_SHOW")
    state.units[LOTUS] = 1 -- the package opened at the open merchant
    Look()
    H.eq(r.pool.Ada.items[LOTUS], "1|0|l:" .. NOW .. ":1:0", "looted at no cost, not the 50g a vendor asks")
    env.FireEvent("MERCHANT_CLOSED")
    -- a quest's reward a second after the window closed
    env.clock = env.clock + 1
    state.units[LOTUS] = 2
    Look()
    H.eq(Pool(FM, LOTUS), "2 at 0", "looted too")
    -- at the merchant again: 5 thread bought at its 20c and 2 thread of a quest's reward in the same second
    env.FireEvent("MERCHANT_SHOW")
    env.clock = env.clock + 60
    local t = env.clock
    VendorBuy(env, r, THREAD, 5, 100)
    state.units[THREAD] = 7
    Look()
    H.eq(r.pool.Ada.items[THREAD], "7|100|v:" .. t .. ":5:100;l:" .. t .. ":2:0", "5 from a vendor at the 20c paid, 2 looted")
    -- 3 more looted in the same second as that look: its purchase line is taken once
    state.units[THREAD] = 10
    Look()
    H.eq(r.pool.Ada.items[THREAD], "10|100|v:" .. t .. ":5:100;l:" .. t .. ":5:0", "the 5 bought once, the rest looted")
    -- another character's purchase (the log is the bucket's) explains no rise of this one
    env.clock = env.clock + 5
    VendorBuy(env, r, THREAD, 5, 100, "Bee")
    state.units[THREAD] = 12
    Look()
    H.eq(Pool(FM, THREAD), "12 at 8", "2 more looted: 5 x 20c / 12")
    -- a purchase whose units were used before a look saw them (its line written before that look) explains no later
    -- rise
    env.clock = env.clock + 5
    VendorBuy(env, r, THREAD, 5, 100)
    Look() -- the units came and went between two looks: nothing rose
    env.clock = env.clock + 30
    state.units[THREAD] = 13
    Look()
    H.eq(Pool(FM, THREAD), "13 at 8", "1 more looted, not from the purchase before the last look")
    env.FireEvent("MERCHANT_CLOSED")
    env.clock = env.clock + 60
    Look()
    H.eq(next(r.pool.Ada.vbuys), nil, "the marks of lines older than the last look are gone")
end)

-- Rule (FRV-395): units keep their origins through the AH: posted ones leave with the share of every part, a sale's
-- mail takes its share of every part, the ones that come back return with their kinds. Until 1.104 they came back as
-- one "older" part
H.test("pool: units posted and back from the AH keep their origins, a sale takes its share of every part", function()
    local FM, env, state, r, Look = Started()
    FM.LogPurchase(PEARL, 9, 30195)
    state.Collect(PEARL, 9)
    state.units[PEARL] = 11 -- 2 looted
    Look()
    -- 5 of the 11 posted: the out line holds 5/11 of each part
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(NOW), "Ada", PEARL, FM.Enc(5), FM.Enc(4000), "2", "c" }, ",")
    env.clock = NOW + 2
    state.units[PEARL] = 6
    Look()
    H.eq(r.pool.Ada.out[PEARL], "5|13725|" .. (NOW + 2) .. "|b:" .. NOW .. ":4.091:13725;l:" .. NOW .. ":0.909:0",
        "4.09 bought and 0.91 looted out on the AH")
    H.same({ FM.PoolPosted(PEARL).goldN, FM.PoolPosted(PEARL).freeN }, { 4.091, 0.909 }, "the posted units' origins")
    -- 1 sold: a fifth of every part
    FM.PoolMail({ "Ada", "seller", "Small Lustrous Pearl", "Buyer", FM.Enc(1), FM.Enc(4000), FM.Enc(4000), FM.Enc(0), FM.Enc(0) })
    H.eq(r.pool.Ada.out[PEARL], "4|10980|" .. (NOW + 2) .. "|b:" .. NOW .. ":3.273:10980;l:" .. NOW .. ":0.727:0",
        "the sale took its share of both parts")
    -- the other 4 expired and come back out of the mail with their kinds
    env.clock = NOW + 9 * 3600
    state.Collect(PEARL, 10)
    H.eq(r.pool.Ada.items[PEARL], "10|27450|b:" .. NOW .. ":8.182:27450;l:" .. NOW .. ":1.818:0",
        "back as bought and looted units in their own parts, no part from earlier")
    H.eq(r.pool.Ada.out[PEARL], nil, "nothing left on the AH")
    local posted = FM.PoolPosted(PEARL)
    H.eq(posted, nil, "and nothing posted")
end)

-- Rule (FRV-395): an out line saved before 1.105 ("units|cost|t") kept no origins; the units come back from earlier
H.test("pool: an out line of the old format comes back as units from earlier at what they left with", function()
    local FM, env, state, r, Look = Started()
    r.pool.Ada.out[BRACERS] = "13|119548.4|" .. (NOW - 3600)
    local posted = FM.PoolPosted(BRACERS)
    H.same({ posted.n, posted.goldN, posted.freeN, posted.parts[1].kind }, { 13, 13, 0, "o" }, "13 from earlier")
    H.eq(math.floor(posted.unit + 0.5), 9196, "at 91s 96c each")
    state.Collect(BRACERS, 13)
    H.eq(r.pool.Ada.items[BRACERS], "13|119548.4|o:0:13:119548.4", "back from earlier at 91s 96c")
end)

H.test("pool: a purchase older than a week stays bought, merged with the other old ones", function()
    local FM, env, state, r, Look = Started()
    FM.LogPurchase(PEARL, 10, 2000)
    state.Collect(PEARL, 10)
    env.clock = NOW + 8 * 86400
    FM.LogPurchase(PEARL, 10, 3000)
    state.Collect(PEARL, 20)
    H.eq(r.pool.Ada.items[PEARL], "20|5000|b:" .. NOW .. ":10:2000;b:" .. (NOW + 8 * 86400) .. ":10:3000",
        "the week-old purchase is still bought")
    env.clock = NOW + 9 * 86400
    FM.LogPurchase(PEARL, 10, 4000)
    state.Collect(PEARL, 30)
    local p = FM.PoolOf(PEARL)
    H.same({ p.goldN, p.gold, p.freeN }, { 30, 9000, 0 }, "all 30 cost gold")
    for _, part in ipairs(p.parts) do H.eq(part.kind, "b", "every part bought") end
end)

-- Rule (FRV-232): a post's line is written at the click on Post, its units leave the bags when the server answers. A
-- look in between finds the line before the units have left: they still count as posted when they leave at a later
-- look, for a minute
H.test("pool: a look between the post line and the units leaving still takes them for posted ones", function()
    local FM, env, state, r, Look = Started()
    FM.LogPurchase(LEATHER, 20, 20 * 200)
    state.Collect(LEATHER, 20)
    state.ah[LEATHER] = 500
    -- the click on Post: the line is written, the 20 are still in the bags when the look comes
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(NOW), "Ada", LEATHER, FM.Enc(20), FM.Enc(450), "2", "c" }, ",")
    Look()
    H.eq(Pool(FM, LEATHER), "20 at 200", "nothing has left yet")
    H.eq(r.pool.Ada.out[LEATHER], nil, "and nothing is out on the AH yet")
    -- two seconds later they have left
    env.clock = NOW + 2
    state.units[LEATHER] = 0
    Look()
    H.eq(r.pool.Ada.out[LEATHER], "20|4000|" .. (NOW + 2) .. "|b:" .. NOW .. ":20:4000",
        "the 20 are out on the AH at the 2s each cost, bought")
    -- the auction expires, the mail is collected
    env.clock = NOW + 9 * 3600
    state.Collect(LEATHER, 20)
    H.eq(Pool(FM, LEATHER), "20 at 200", "back at what they left with, not at the AH's 5s")
end)

H.test("pool: a post whose units leave over two looks puts all of them out on the AH", function()
    local FM, env, state, r, Look = Started()
    FM.LogPurchase(BRACERS, 5, 5 * 1000)
    state.Collect(BRACERS, 5)
    state.ah[BRACERS] = 9000
    -- one post of 5 single auctions: 2 are made by the first look, the other 3 by the second
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(NOW), "Ada", BRACERS, FM.Enc(5), FM.Enc(9000), "2", "i" }, ",")
    state.units[BRACERS] = 3
    Look()
    H.eq(r.pool.Ada.out[BRACERS], "2|2000|" .. NOW .. "|b:" .. NOW .. ":2:2000", "the first 2")
    env.clock = NOW + 3
    state.units[BRACERS] = 0
    Look()
    H.eq(r.pool.Ada.out[BRACERS], "5|5000|" .. (NOW + 3) .. "|b:" .. NOW .. ":5:5000", "all 5 at their 10s")
    env.clock = NOW + 9 * 3600
    state.Collect(BRACERS, 5)
    H.eq(Pool(FM, BRACERS), "5 at 1000", "all back at what they left with")
end)

-- 20 leather bought at NOW for 2s each, out on the AH
local POSTED20 = "20|4000|" .. NOW .. "|b:" .. NOW .. ":20:4000"

H.test("pool: units that leave without a post are not taken for posted ones, a minute after a post either", function()
    local FM, env, state, r, Look = Started()
    FM.LogPurchase(LEATHER, 40, 40 * 200)
    state.Collect(LEATHER, 40)
    state.ah[LEATHER] = 500
    -- 20 posted and gone at once: the post is used up
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(NOW), "Ada", LEATHER, FM.Enc(20), FM.Enc(450), "2", "c" }, ",")
    state.units[LEATHER] = 20
    Look()
    H.eq(r.pool.Ada.out[LEATHER], POSTED20, "the 20 posted")
    -- 10 more leave a moment later (sold to a vendor): no post is left for them
    env.clock = NOW + 4
    state.units[LEATHER] = 10
    Look()
    H.eq(r.pool.Ada.out[LEATHER], POSTED20, "the 10 vendored are not out on the AH")
    -- a post whose units never leave (the server refused it): what leaves over a minute later is no posted unit
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(NOW + 60), "Ada", LEATHER, FM.Enc(10), FM.Enc(450), "2", "c" }, ",")
    env.clock = NOW + 60
    Look()
    env.clock = NOW + 60 + 61
    state.units[LEATHER] = 0
    Look()
    H.eq(r.pool.Ada.out[LEATHER], POSTED20, "a post older than a minute takes no units")
end)

-- Rule (FRV-226): a post's line grows at its end after it was written, first by its auction ID, then by its two
-- deposit fields (an empty auction ID when none came). The line seen at the last look is still the same post
H.test("pool: a post line that grew by its auction ID and its deposit is the same post, not a new one", function()
    for _, grown in ipairs({ ",1naiyc,b4,b4", ",,b4,b4" }) do
        local FM, env, state, r, Look = Started()
        FM.LogPurchase(LEATHER, 40, 40 * 200)
        state.Collect(LEATHER, 40)
        r.posts[#r.posts + 1] = table.concat({ FM.Stamp(NOW), "Ada", LEATHER, FM.Enc(20), FM.Enc(450), "2", "c" }, ",")
        state.units[LEATHER] = 20
        Look()
        H.eq(r.pool.Ada.out[LEATHER], POSTED20, "the 20 posted")
        -- the line grows; 10 more leave a moment later without a post (vendored)
        r.posts[#r.posts] = r.posts[#r.posts] .. grown
        env.clock = NOW + 5
        state.units[LEATHER] = 10
        Look()
        H.eq(r.pool.Ada.out[LEATHER], POSTED20, "the grown line posts nothing again (" .. grown .. ")")
    end
end)

---------------------------------------------------------------- the start, the tooltip, the saved data

H.test("pool: it starts from the units held then, at the craft log's estimate", function()
    local FM, _, state, r, Look = Session(nil)
    -- 30 pearls bought a week ago at 2s, 12 leather nobody recorded (the AH asks 2s 40c), 5 threads from a vendor
    r.buys = { (NOW - 7 * 86400) .. "," .. PEARL .. ",30,6000,Ada" }
    state.units[PEARL], state.units[LEATHER], state.units[THREAD] = 30, 12, 5
    state.ah[LEATHER] = 240
    H.eq(FM.PoolActive(), false, "not started")
    H.eq(Look(), true, "the first look")
    H.eq(r.pool.Ada.items[PEARL], "30|6000|b:0:30:6000", "the pearls bought, at what their purchase cost")
    H.eq(r.pool.Ada.items[LEATHER], "12|0|h:0:12:0", "the leather nobody recorded: held before the pool started, at no cost")
    H.eq(r.pool.Ada.items[THREAD], "5|150|v:0:5:150", "the thread from a vendor at the vendor's price")
    H.eq(Pool(FM, "6948"), "1 at 0", "a hearthstone: at no cost")
    -- a purchase made after the last look into the mailbox still waits
    local FM2, _, state2, r2, Look2 = Session(nil)
    r2.mailbox = { Ada = FM2.Stamp(NOW - 3600) .. "|0|" }
    r2.buys = { (NOW - 600) .. "," .. PEARL .. ",20,5000,Ada" }
    Look2()
    H.eq(Pool(FM2, PEARL), "none", "none held yet")
    H.eq(#r2.pool.Ada.wait, 1, "the purchase waits")
    state2.Collect(PEARL, 20)
    H.eq(Pool(FM2, PEARL), "20 at 250", "collected: 20 at 2s 50c")
end)

-- The case of FRV-423: a new player's logs are empty, so his whole inventory starts with no purchase or craft behind
-- it. Until 1.112 it read "looted or gathered"; it is held before the pool started now, at no cost all the same
H.test("pool: units held at the start are their own origin, at no cost like looted ones; units looted later stay looted", function()
    local FM, env, state, r, Look = Session(nil)
    state.units[LEATHER] = 40
    state.ah[LEATHER] = 240
    H.eq(Look(), true, "the first look")
    H.eq(r.pool.Ada.items[LEATHER], "40|0|h:0:40:0", "40 held before the pool started, at no cost")
    local p = FM.PoolOf(LEATHER)
    H.same({ p.n, p.cost, p.goldN, p.gold, p.freeN }, { 40, 0, 0, 0, 40 }, "none of them cost gold, as looted units")
    H.same({ FM.PaidBasis(LEATHER, 40) }, { 0, 0, 40 }, "the Sell tab's and Picks' basis: 40 at no cost")
    local info = FM.CostInfo(LEATHER)
    H.same({ #info.origins, info.origins[1].kind, info.origins[1].n, info.goldN, info.gold, info.costUnit, info.floor },
        { 1, "h", 40, 0, 0, nil, nil }, "the cost section's origin: 40 held before, no cost floor")
    -- 12 skinned after the start: looted, beside the held ones
    env.clock = NOW + 60
    state.units[LEATHER] = 52
    Look()
    H.eq(r.pool.Ada.items[LEATHER], "52|0|h:0:40:0;l:" .. (NOW + 60) .. ":12:0", "the 12 skinned join as looted units")
    info = FM.CostInfo(LEATHER)
    H.same({ info.origins[1].kind, info.origins[1].n, info.origins[2].kind, info.origins[2].n }, { "h", 40, "l", 12 },
        "40 held before, then 12 looted")
    H.same({ FM.PaidBasis(LEATHER, 52) }, { 0, 0, 52 }, "all 52 at no cost")
    -- half of them used: both parts give their share and stay at no cost
    state.units[LEATHER] = 26
    Look()
    H.eq(r.pool.Ada.items[LEATHER], "26|0|h:0:20:0;l:" .. (NOW + 60) .. ":6:0", "each part gives its share")
end)

-- FRV-423's acceptance: the held units change no number. The same pool with the start saved as looted units (a pool
-- that started before) gives the same basis, cost and floor; it reads as it was saved, and a look rewrites nothing
H.test("pool: units held at the start give the numbers looted ones give; a pool saved before keeps its looted start", function()
    local FM, _, state, r, Look = Session(nil)
    -- 30 pearls bought a week ago at 2s and 12 nobody recorded
    r.buys = { (NOW - 7 * 86400) .. "," .. PEARL .. ",30,6000,Ada" }
    state.units[PEARL] = 42
    Look()
    H.eq(r.pool.Ada.items[PEARL], "42|6000|h:0:12:0;b:0:30:6000", "12 held before the pool started, 30 bought")
    -- the same units of a pool that started before FRV-423: its start saved as looted
    r.pool.Ada.items[HEAVY] = "42|6000|l:0:12:0;b:0:30:6000"
    state.units[HEAVY] = 42
    H.same({ FM.PaidBasis(PEARL, 42) }, { FM.PaidBasis(HEAVY, 42) }, "the same basis: 30 at 6000c, 12 at no cost")
    H.same({ FM.PaidBasis(PEARL, 42) }, { 30, 6000, 12 }, "30 at 6000c, 12 at no cost")
    local held, looted = FM.CostInfo(PEARL), FM.CostInfo(HEAVY)
    H.same({ held.goldN, held.gold, held.costUnit, held.floor, held.floorKind },
        { looted.goldN, looted.gold, looted.costUnit, looted.floor, looted.floorKind }, "the same Sell at least")
    H.same({ held.goldN, held.gold, held.costUnit, held.floorKind }, { 30, 6000, 200, "cost" }, "2s each, the cost's floor")
    H.same({ held.origins[2].kind, looted.origins[2].kind }, { "h", "l" }, "only the origin's name differs")
    Look()
    H.eq(r.pool.Ada.items[HEAVY], "42|6000|l:0:12:0;b:0:30:6000", "the pool saved before is not rewritten")
end)

H.test("pool: units that left and are back within half a minute come back at what they left with", function()
    local FM, env, state, _, Look = Started()
    FM.LogPurchase(PEARL, 20, 20 * 200)
    state.Collect(PEARL, 20)
    state.ah[PEARL] = 900
    -- a bag read before its container was loaded: 12 of the 20 seem gone, then they are there again
    state.units[PEARL] = 8
    Look()
    H.eq(Pool(FM, PEARL), "8 at 200", "12 seem gone")
    env.clock = NOW + 5
    state.units[PEARL] = 20
    Look()
    H.eq(Pool(FM, PEARL), "20 at 200", "back 5 seconds later: at the 2s they cost, not at the AH's 9s")
    H.eq(FM.R().pool.Ada.items[PEARL], "20|4000|b:" .. NOW .. ":20:4000", "with their origin, in one part")
    -- gone for good, and looted ones a minute later are new units at no cost
    state.units[PEARL] = 10
    Look()
    env.clock = NOW + 65
    state.units[PEARL] = 20
    Look()
    H.eq(Pool(FM, PEARL), "20 at 100", "10 new ones a minute later: (10 x 2s + 10 x 0) / 20")
end)

H.test("pool: no look in the first seconds after a login", function()
    local FM, env, state, _, Look = Started()
    FM.LogPurchase(PEARL, 20, 20 * 200)
    state.Collect(PEARL, 20)
    FM.loginAt = NOW + 100 -- a /reload
    env.clock = NOW + 103
    state.units[PEARL] = 0 -- the bags' containers still loading
    H.eq(Look(), false, "3 seconds after the login: no look")
    H.eq(Pool(FM, PEARL), "20 at 200", "the pool stays")
    env.clock = NOW + 115
    state.units[PEARL] = 20
    H.eq(Look(), true, "15 seconds after it: a look")
    H.eq(Pool(FM, PEARL), "20 at 200", "nothing changed")
end)

H.test("pool: bags that read empty tell nothing, and another character has its own pools", function()
    local FM, _, state, r, Look = Started({ [PEARL] = 10 }, { [PEARL] = 200 })
    H.eq(Pool(FM, PEARL), "10 at 0", "10 pearls nobody recorded")
    state.units = {}
    H.eq(Look(), false, "empty bags: no look")
    H.eq(Pool(FM, PEARL), "10 at 0", "the pool stays")
    H.eq(r.pool.Ada.items[PEARL] ~= nil, true, "saved under the character")
    H.eq(r.pool.Bee, nil, "no other character has one")
end)

H.test("pool: the cost section reads the pool: bought units by what they cost, looted ones apart", function()
    local FM, env, state, _, Look = Started()
    state.ah[PEARL] = 240
    -- 67 bought 10 days ago, 80 bought now, 12 looted
    env.clock = NOW - 10 * 86400
    FM.LogPurchase(PEARL, 67, 67 * 360)
    state.Collect(PEARL, 67)
    env.clock = NOW
    FM.LogPurchase(PEARL, 80, 80 * 221)
    state.Collect(PEARL, 147)
    state.units[PEARL] = 159 -- 12 looted
    Look()
    local gold = 67 * 360 + 80 * 221
    local info = FM.CostInfo(PEARL)
    H.same({ info.n, info.goldN, info.gold }, { 159, 147, gold }, "159 held, 147 of them cost gold")
    H.eq(#info.origins, 2, "two origins")
    H.same({ info.origins[1].kind, info.origins[1].n, info.origins[2].kind, info.origins[2].n }, { "b", 147, "l", 12 },
        "147 bought, 12 looted")
    H.eq(math.floor(info.origins[1].unit + 0.5), math.floor(gold / 147 + 0.5), "the bought ones at their average")
    H.same({ FM.PaidBasis(PEARL, 159) }, { 147, gold, 12 }, "Picks' basis: 147 at what they cost, 12 at no cost")
end)

---------------------------------------------------------------- the one-time repairs (FRV-395, FRV-492)

-- The maintainer's saved pools of 2026-12-07 (character Elfiehu): looted parts at the AH price of their moment
H.test("pool: the repair sets every looted part to no cost, once, in every character's pools", function()
    local FM, _, _, r = Started()
    r.pool.Ada.items["12345"] = "10|8220.582|c:1796077444:7.725:5813.765;l:1796309286:2.275:2406.817"
    r.pool.Ada.items["2318"] = "12|18456|l:1796657503:12:18456"
    r.pool.Ada.items["5498"] = "13|119548.4|o:0:13:119548.4"
    r.pool.Ada.out["5498"] = "13|119548.4|1796654265"
    r.pool.Bee = { t = NOW, items = { ["2318"] = "4|1400|b:1796657503:2:800;l:1796657600:2:600" }, wait = {}, out = {}, crafts = {} }
    r.poolRepair = nil -- FM.R() marked the new bucket
    H.eq(FM.RepairPool(r), 3, "three pools mended")
    H.eq(r.poolRepair, 3, "marked with every step")
    H.eq(r.pool.Ada.items["12345"], "10|5813.765|c:1796077444:7.725:5813.765;l:1796309286:2.275:0",
        "10 units at 5813.765c: the crafted part as it was, the looted part at 0")
    H.eq(r.pool.Ada.items["2318"], "12|0|l:1796657503:12:0", "12 looted units at no cost")
    H.eq(r.pool.Bee.items["2318"], "4|800|b:1796657503:2:800;l:1796657600:2:0", "another character's pool too")
    H.eq(r.pool.Ada.items["5498"], "13|119548.4|o:0:13:119548.4", "a part from earlier stays")
    H.eq(r.pool.Ada.out["5498"], "13|119548.4|1796654265", "an out line stays")
    -- a second run changes nothing, and a pool written by the new code is not touched
    r.pool.Ada.items["2318"] = "12|18456|l:1796657503:12:18456"
    H.eq(FM.RepairPool(r), nil, "once per bucket")
    H.eq(r.pool.Ada.items["2318"], "12|18456|l:1796657503:12:18456", "nothing rewritten")
end)

-- The maintainer's saved data of 2026-12-11 (1.140.0). His vendor log starts on 2026-12-09 20:24 (1796847869, the
-- first build with FRV-469), and its purchases: Elfiehu 75 Morning Glory Dew, Shapri 20 Dalaran Sharp and 20 Ice Cold
-- Milk. Parts "from a vendor" no purchase explains: Elfiehu's 17 Roasted Quail (looted; a vendor sells it without
-- limit, so a rise of it anywhere counted at 7s 20c) and Shapri's Refreshing Spring Water. The Black Lotus of FRV-492
-- (50g, out of a quest's package opened at a merchant) had been posted and sold by then; here it is still on the AH.
-- Units mailed between your characters keep their origin (FRV-398): the buyer's own parts take its purchases first,
-- then the other characters' parts of the item take what is left
H.test("pool: the repair makes the vendor parts no recorded purchase explains looted, at no cost, once", function()
    local FM, _, _, r = Started()
    local DEW, QUAIL, CHEESE, MILK, WATER, SPICES = "8766", "8952", "414", "1179", "159", "2692"
    r.vendor = { "1796847869,s,2222,1,1005,Elfiehu" } -- the log's first line: purchases are recorded from here on
    local function bought(times, line)
        for _ = 1, times do r.vendor[#r.vendor + 1] = line end
    end
    bought(1, "1796847923,b," .. SPICES .. ",20,720,Elfiehu")
    bought(4, "1796855553,b," .. CHEESE .. ",5,125,Shapri")
    bought(4, "1796855560,b," .. MILK .. ",5,125,Shapri")
    bought(15, "1796927640,b," .. DEW .. ",5,3600,Elfiehu")
    r.pool.Elfiehu = { t = 1796311800, items = {
        [QUAIL] = "17|12888.715|v:1796932213:17:12888.715",
        [DEW] = "11|7927.007|v:1796933848:11:7927.007",
        [MILK] = "15|375|v:1796856000:15:375", -- mailed by Shapri: 13 of her 20 are left after her own 7
        ["8529"] = "4|2800|v:1795902428:4:2800", -- before the log: no purchase was recorded then
        ["6529"] = "3|135|v:0:3:135", -- the pool's start: an item a vendor sells without limit
    }, out = { [LOTUS] = "1|500000|1796938000|v:1796936000:1:500000" }, wait = {}, crafts = {} }
    r.pool.Shapri = { t = 1796851800, items = {
        [WATER] = "5|5|v:1796915672:1:5;l:1796900000:4:0",
        [CHEESE] = "18|450|v:1796855553:18:450",
        [MILK] = "7|175|v:1796855560:7:175",
        [SPICES] = "5|180|v:1796860000:5:180", -- Elfiehu bought them and mailed them to Shapri
    }, out = { [CHEESE] = "6|150|1796860000|v:1796855553:6:150" }, wait = {}, crafts = {} }
    r.poolRepair = 1 -- the looted parts were mended in 1.105
    H.eq(FM.RepairPool(r), 5, "five lines mended")
    H.eq(r.poolRepair, 3, "marked")
    H.eq(r.pool.Elfiehu.items[QUAIL], "17|0|l:1796932213:17:0", "17 Roasted Quail looted at no cost")
    H.eq(r.pool.Elfiehu.out[LOTUS], "1|0|1796938000|l:1796936000:1:0", "the Black Lotus on the AH: looted at no cost")
    H.eq(r.pool.Elfiehu.items[DEW], "11|7927.007|v:1796933848:11:7927.007", "11 dew of the 75 bought: as it was")
    H.eq(r.pool.Elfiehu.items["8529"], "4|2800|v:1795902428:4:2800", "a part from before the log stays")
    H.eq(r.pool.Elfiehu.items["6529"], "3|135|v:0:3:135", "the start's part stays")
    H.eq(r.pool.Shapri.items[WATER], "5|0|l:1796915672:5:0", "the water joins the looted part")
    H.eq(r.pool.Shapri.items[MILK], "7|175|v:1796855560:7:175", "7 milk of the 20 bought: as it was")
    H.eq(r.pool.Shapri.items[SPICES], "5|180|v:1796860000:5:180", "Elfiehu's purchase, mailed to Shapri: as it was")
    H.eq(r.pool.Elfiehu.items[MILK], "15|325|v:1796856000:13:325;l:1796856000:2:0",
        "Shapri's milk mailed to Elfiehu: what her own 7 leave covers 13, 2 looted")
    H.eq(r.pool.Shapri.items[CHEESE], "18|450|v:1796855553:18:450", "18 cheese of the 20 bought: as it was")
    H.eq(r.pool.Shapri.out[CHEESE], "6|50|1796860000|v:1796855553:2:50;l:1796855553:4:0",
        "on the AH: the 2 the purchases still cover at their price, 4 looted")
    -- once per bucket
    r.pool.Elfiehu.items[QUAIL] = "17|12888.715|v:1796932213:17:12888.715"
    H.eq(FM.RepairPool(r), nil, "once")
    H.eq(r.pool.Elfiehu.items[QUAIL], "17|12888.715|v:1796932213:17:12888.715", "nothing rewritten")
end)

H.test("pool: without a vendor log line the vendor parts stay as they are", function()
    local FM, _, _, r = Started()
    r.vendor = nil
    r.pool.Ada.items["8952"] = "17|12888.715|v:1796932213:17:12888.715"
    r.poolRepair = 1
    H.eq(FM.RepairPool(r), 0, "nothing mended")
    H.eq(r.poolRepair, 3, "marked")
    H.eq(r.pool.Ada.items["8952"], "17|12888.715|v:1796932213:17:12888.715", "no purchase was recorded yet: as it was")
end)

H.test("pool: the repair runs when the saved data loads, a new bucket is marked without one", function()
    local FM, _, _, r = Started()
    H.eq(r.poolRepair, 3, "a new bucket: marked at once")
    -- saved data of 1.104: no mark, a looted part at the AH price of then; the next session mends it as it loads
    r.poolRepair = nil
    r.pool.Ada.items["2318"] = "12|18456|l:1796657503:12:18456"
    local _, _, _, r2 = Session(FM.db)
    H.eq(r2.poolRepair, 3, "marked")
    H.eq(r2.pool.Ada.items["2318"], "12|0|l:1796657503:12:0", "mended")
    -- saved data of 1.140.0: marked 1, a vendor part no purchase explains; mended as it loads
    r2.poolRepair = 1
    r2.vendor = { "1796847869,s,2222,1,1005,Ada" }
    r2.pool.Ada.items[LOTUS] = "1|500000|v:1796936000:1:500000"
    local _, _, _, r3 = Session(FM.db)
    H.eq(r3.poolRepair, 3, "marked")
    H.eq(r3.pool.Ada.items[LOTUS], "1|0|l:1796936000:1:0", "the Black Lotus looted at no cost")
end)

H.test("pool: the saved data is bounded", function()
    local FM, env, state, r, Look = Started()
    -- a purchase that never arrives waits 30 days, no longer
    FM.LogPurchase(PEARL, 20, 4000)
    env.clock = NOW + 29 * 86400
    state.units["6948"] = 1
    Look()
    H.eq(#r.pool.Ada.wait, 1, "after 29 days it still waits")
    env.clock = NOW + 31 * 86400
    Look()
    H.eq(#r.pool.Ada.wait, 0, "after 30 days the mail is gone: it waits no more")
    -- at most 300 waiting purchases
    for i = 1, 320 do FM.LogPurchase(PEARL, 1, 100 + i) end
    H.eq(#r.pool.Ada.wait, 300, "the oldest give way")
    -- a pool keeps at most a handful of parts however many purchases it saw
    for i = 1, 40 do
        env.clock = NOW + 40 * 86400 + i * 60
        FM.LogPurchase(LEATHER, 1, 100 + i)
        state.Collect(LEATHER, i)
    end
    local parts = 0
    for _ in r.pool.Ada.items[LEATHER]:gmatch("[^;]+") do parts = parts + 1 end
    H.eq(parts <= 7, true, "the bought parts of 40 purchases: the 6 newest and one for the older ones, got " .. parts)
    H.eq(Pool(FM, LEATHER):match("^(%d+) at"), "40", "and all 40 units are counted")
end)

---------------------------------------------------------------- crafted items on the AH (FRV-364)

-- Crafting diversity counts an item you list as crafted by the origins of the out lines of every character: half a
-- crafted unit is enough; units bought, from a vendor or looted alone are not crafted. Where the out lines cannot tell
-- (none, or only units from earlier) the craft log decides: any character crafted the item
H.test("pool: an item on the AH counts as crafted by its out lines' origins, else by the craft log", function()
    local FM, _, _, r = Started()
    r.pool.Ada.out[BRACERS] = "2|2000|" .. NOW .. "|c:" .. NOW .. ":2:2000"
    r.pool.Ada.out[LEATHER] = "20|4000|" .. NOW .. "|b:" .. NOW .. ":20:4000"
    r.pool.Ada.out[PEARL] = "5|0|" .. NOW .. "|l:" .. NOW .. ":5:0"
    r.pool.Bee = { t = NOW, items = {}, wait = {}, out = { ["7000"] = "3|300|" .. NOW .. "|b:" .. NOW .. ":2.6:200;c:" .. NOW .. ":0.4:100",
        ["7001"] = "3|300|" .. NOW .. "|b:" .. NOW .. ":2.4:200;c:" .. NOW .. ":0.6:100", ["7002"] = "4|400|" .. NOW },
        crafts = {} }
    local log = { [LEATHER] = true, [PEARL] = true, ["7000"] = true, ["7002"] = true, ["7003"] = true }
    H.eq(FM.PostedCrafted(BRACERS, {}), true, "crafted units out: counts")
    H.eq(FM.PostedCrafted(LEATHER, log), false, "only bought units out: not crafted, whatever the craft log says")
    H.eq(FM.PostedCrafted(PEARL, log), false, "only looted units out: not crafted")
    H.eq(FM.PostedCrafted("7000", log), false, "0.4 of a crafted unit: under half a unit")
    H.eq(FM.PostedCrafted("7001", {}), true, "another character's out line: 0.6 crafted counts")
    H.eq(FM.PostedCrafted("7002", log), true, "a line saved before 1.105 (units from earlier): the craft log says crafted")
    H.eq(FM.PostedCrafted("7002", {}), false, "... and not crafted when the craft log does not have it")
    H.eq(FM.PostedCrafted("7003", log), true, "no out line: the craft log decides")
    H.eq(FM.PostedCrafted("7004", log), false, "no out line, never crafted")
    -- the craft log as FM.CraftedKeys reads it: the items crafted with units, any character
    r.crafts[#r.crafts + 1] = string.format("%d,%s,3,3,Ada,900,%s:12:2400:20", NOW, "7005", LEATHER)
    r.crafts[#r.crafts + 1] = string.format("%d,%s,0,1,Bee,900,%s:12:2400:20", NOW, "7006", LEATHER)
    H.eq(FM.CraftedKeys()["7005"], true, "crafted: in the set")
    H.eq(FM.CraftedKeys()["7006"], nil, "a craft that made nothing: not")
    H.eq(FM.PostedCrafted("7005"), true, "the craft log read when none is passed")
end)

---------------------------------------------------------------- gear with a random suffix (FRV-929)

local HELMET, CLOAK = "8214", "6593"

local function SaleMail(FM, name)
    FM.PoolMail({ "Ada", "seller", name, "Buyer", FM.Enc(1), FM.Enc(9000), FM.Enc(9000), FM.Enc(18), FM.Enc(450) })
end

-- 2 helmets that cost 10s each, both posted
local function HelmetsPosted()
    local FM, env, state, r, Look = Started()
    r.names[HELMET] = "Wild Leather Helmet" -- the saved names hold no suffix
    FM.LogPurchase(HELMET, 2, 2000)
    state.Collect(HELMET, 2)
    H.eq(Pool(FM, HELMET), "2 at 1000", "2 helmets at 10s")
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(NOW), "Ada", HELMET, FM.Enc(2), FM.Enc(9000), "2", "i" }, ",")
    state.units[HELMET] = 0
    Look()
    H.eq(FM.PoolPosted(HELMET).n, 2, "both on the AH")
    return FM, env, state, r
end

H.test("pool: the sale mail of a variant takes its unit out of the out book (FRV-929)", function()
    local FM, env, state, r = HelmetsPosted()
    SaleMail(FM, "Wild Leather Helmet of the Owl")
    H.eq(FM.PoolPosted(HELMET).n, 1, "one sold")
    SaleMail(FM, "Wild Leather Helmet of Agility")
    H.eq(r.pool.Ada.out[HELMET], nil, "both sold: nothing left on the AH")
    -- a helmet that arrives at the mailbox afterwards is none of the sold ones come back
    env.clock = NOW + 3600
    state.Collect(HELMET, 1)
    H.eq(Pool(FM, HELMET), "1 at 0", "a unit nothing recorded explains, at no cost")
end)

H.test("pool: a won auction of a variant enters at its price (FRV-929)", function()
    local FM, _, state, r = Started()
    r.names[CLOAK] = "Battleforge Cloak"
    FM.PoolMail({ "Ada", "buyer", "Battleforge Cloak of Nature Protection", "Seller", FM.Enc(1), FM.Enc(1599), FM.Enc(1599),
        FM.Enc(0), FM.Enc(0) })
    H.eq(#r.pool.Ada.wait, 1, "the purchase waits for its unit")
    state.Collect(CLOAK, 1)
    H.eq(Pool(FM, CLOAK), "1 at 1599", "bought at 15s 99c")
    H.eq(r.pool.Ada.items[CLOAK]:match("|(%a):"), "b", "its origin: bought")
end)

H.test("pool: an AH mail's name is an item's own name first, else the longest saved name of gear it goes on from (FRV-929)", function()
    local FM, env = Started()
    env.C_Item = { GetItemInfoInstant = function(id)
        local class = ({ [14047] = 7, [1] = 4, [2] = 4, [3] = 4, [4] = 2 })[id] -- 7 trade goods, 4 armor, 2 weapon
        if class then return id, "", "", "", 0, class, 0 end
    end }
    local keys = FM.NameKeys({ names = { ["1"] = "Fine Gloves", ["2"] = "Fine Gloves of the Owl", ["3"] = "Fine", ["4"] = "Sword",
        ["14047"] = "Runecloth", ["5"] = "Relic" } })
    H.eq(FM.MailKey(keys, "Fine Gloves"), "1", "its own name")
    H.eq(FM.MailKey(keys, "Fine Gloves of the Owl"), "2", "an item of that name: no variant of the gloves")
    H.eq(FM.MailKey(keys, "Fine Gloves of the Owl of Agility"), "2", "the longest name")
    H.eq(FM.MailKey(keys, "Fine Gloves of the Monkey"), "1", "a variant")
    H.eq(FM.MailKey(keys, "Sword of Power"), "4", "a weapon's")
    H.eq(FM.MailKey(keys, "Swordfish"), nil, "a name that only starts with the letters")
    H.eq(FM.MailKey(keys, "Runecloth Bag"), nil, "cloth has no suffix")
    H.eq(FM.MailKey(keys, "Relic of the Owl"), "5", "an item the client tells nothing of may have one")
    H.same({ FM.MailKey(keys, "Hammer of the Owl"), FM.MailKey(keys, "") }, {}, "no item")
    H.eq(FM.MailKey(keys, nil), nil, "no name")
end)

-- An out book of 1.224: 2 helmets and 3 cloaks on the AH as Ada's book has it, her bags looked at 5 minutes ago. look = when
-- a complete look into her mailbox was made (nil: none), held = the units it held
local function OldOutBook(look, held)
    local FM, _, _, r = Started()
    r.names[HELMET], r.names[CLOAK] = "Wild Leather Helmet", "Battleforge Cloak"
    r.pool.Ada.t, r.pool.Ada.at = NOW - 10 * 86400, NOW - 300
    r.pool.Ada.out = {
        [HELMET] = "2|2000|" .. (NOW - 3 * 86400) .. "|b:" .. (NOW - 4 * 86400) .. ":2:2000",
        [CLOAK] = "3|4500|" .. (NOW - 7200) .. "|b:" .. (NOW - 4 * 86400) .. ":3:4500",
    }
    if look then Reading(FM, r, look, held or {}) end
    r.poolRepair = 2
    return FM, r
end

-- A post of hours hours made ago hours ago
local function Posted(FM, r, key, qty, ago, hours)
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(NOW - ago * 3600), "Ada", key, FM.Enc(qty), FM.Enc(9000),
        ({ [2] = "1", [8] = "2", [24] = "3" })[hours], "i", "a" .. #r.posts }, ",")
end

local function Invoice(FM, r, name, sent, kind)
    r.invoices[#r.invoices + 1] = table.concat({ FM.Stamp(sent), "Ada", kind or "seller", name, "Buyer", FM.Enc(1), FM.Enc(9000),
        FM.Enc(9000), FM.Enc(18), FM.Enc(450), FM.Stamp(sent) }, ",")
end

-- Ada's newest list of her auctions, read at t: key -> units that run
local function List(FM, r, t, units)
    local rows = {}
    for key, n in pairs(units) do rows[#rows + 1] = table.concat({ "b" .. #rows, key, FM.Enc(n), FM.Enc(9000), "a", "0" }, ":") end
    r.owned.Ada = { t = t, q = t - 1, full = 1, list = table.concat(rows, ",") }
end

-- The units of an out line, "0" without one
local function OutUnits(r, key)
    return tostring(r.pool.Ada.out[key] or "0"):match("^[^|]+")
end

H.test("pool: the repair takes the units out of the out book that all mails left out, once (FRV-929)", function()
    -- every auction ended days before the mailbox was looked at: it held one cloak, the rest is sold or back
    local FM, r = OldOutBook(NOW - 600, { [CLOAK] = 1 })
    Posted(FM, r, HELMET, 2, 72, 24)
    Posted(FM, r, CLOAK, 3, 72, 24)
    H.eq(FM.RepairPool(r), 2, "two lines mended")
    H.eq(r.poolRepair, 3, "marked")
    H.eq(r.pool.Ada.out[HELMET], nil, "no helmet is out")
    H.eq(r.pool.Ada.out[CLOAK], "1|1500|" .. (NOW - 7200) .. "|b:" .. (NOW - 4 * 86400) .. ":1:1500", "the cloak in the mail, at its share")
    -- once per bucket, and a mark of a newer build is left alone
    local line = "2|2000|" .. (NOW - 3 * 86400) .. "|b:" .. (NOW - 4 * 86400) .. ":2:2000"
    r.pool.Ada.out[HELMET] = line
    H.eq(FM.RepairPool(r), nil, "a second login")
    r.poolRepair = 4
    H.eq(FM.RepairPool(r), nil, "a newer mark")
    H.eq(r.poolRepair, 4, "the mark stays")
    H.eq(r.pool.Ada.out[HELMET], line, "nothing rewritten")
end)

H.test("pool: the repair leaves an item alone while a mail of its auctions can have come after the look (FRV-929)", function()
    -- { hours since the post, its hours, hours since the look, the units left }
    for name, case in pairs({
        ["it runs"] = { 20, 24, 0.2, "3" },
        ["it ended an hour before the look: a sale's mail may not have been there"] = { 9, 8, 0.2, "3" },
        ["it ended after the look"] = { 11, 8, 4, "3" },
        ["it was posted after the look"] = { 1, 2, 3, "3" },
        ["it ended 3 hours before the look"] = { 11.2, 8, 0.2, "0" },
    }) do
        local FM, r = OldOutBook(NOW - case[3] * 3600)
        Posted(FM, r, CLOAK, 3, 72, 24) -- an earlier post, long over
        Posted(FM, r, CLOAK, 3, case[1], case[2])
        List(FM, r, NOW - 600, {}) -- the newest list tells of none of them
        FM.RepairPool(r)
        H.eq(OutUnits(r, CLOAK), case[4], name)
    end
end)

H.test("pool: the units of a sale whose mail is not read yet leave the out book once, with the mail (FRV-929)", function()
    -- the mailbox was looked at 2 h ago; since then 2 of 3 cloaks were sold, and their mails went out before the list
    local FM, r = OldOutBook(NOW - 7200)
    Posted(FM, r, CLOAK, 3, 5, 8)
    List(FM, r, NOW - 600, { [CLOAK] = 1 })
    FM.RepairPool(r)
    H.eq(OutUnits(r, CLOAK), "3", "the repair takes none")
    for _ = 1, 2 do SaleMail(FM, "Battleforge Cloak of the Owl") end
    H.eq(OutUnits(r, CLOAK), "1", "the one that runs")
end)

H.test("pool: the repair takes nothing of an item with an open auction, whatever sale mails were read (FRV-929)", function()
    -- a helmet that was up before the pool started sold that day: its unit was never in the out book, so its mail tells
    -- nothing of the two posted 5 h ago
    local FM, r = OldOutBook(NOW - 600)
    Posted(FM, r, HELMET, 2, 5, 8)
    Invoice(FM, r, "Wild Leather Helmet of the Owl", r.pool.Ada.t + 6 * 3600)
    Invoice(FM, r, "Wild Leather Helmet of Agility", NOW - 2 * 86400)
    List(FM, r, NOW - 1200, {})
    local before = r.pool.Ada.out[HELMET]
    FM.RepairPool(r)
    H.eq(r.pool.Ada.out[HELMET], before, "both stay")
end)

H.test("pool: without a complete look into the mailbox the repair takes nothing (FRV-929)", function()
    local partial, p = OldOutBook()
    Reading(partial, p, NOW - 600, {}, nil, true)
    local early, e = OldOutBook(NOW - 600)
    e.pool.Ada.at = NOW - 900 -- units taken out of the mail right before a /reload: no look at the bags yet
    for name, book in pairs({ ["no look"] = { OldOutBook() }, ["a look that did not show every mail"] = { partial, p },
        ["the bags not looked at since"] = { early, e } }) do
        local FM, r = book[1], book[2]
        Posted(FM, r, HELMET, 2, 72, 24)
        Posted(FM, r, CLOAK, 3, 72, 24)
        Invoice(FM, r, "Wild Leather Helmet of the Owl", NOW - 2 * 86400)
        H.eq(FM.RepairPool(r), 0, name .. ": no line mended")
        H.eq(r.poolRepair, 3, name .. ": marked")
        H.eq(OutUnits(r, HELMET) .. " " .. OutUnits(r, CLOAK), "2 3", name .. ": all stay")
    end
end)

H.test("pool: what the last complete look into the mailbox held of an item back from the AH (FRV-1010)", function()
    local FM, env, _, r = Started()
    H.eq(FM.PoolMailed(PEARL), nil, "no complete look")
    -- 5 bought before the look and still in the mail beside 3 back from the AH
    FM.LogPurchase(PEARL, 5, 5 * 2 * S)
    env.clock = NOW + 600
    Reading(FM, r, env.clock, { [PEARL] = 8 })
    H.same({ FM.PoolMailed(PEARL) }, { env.clock, 3 }, "the purchase's units are not back from the AH")
    H.same({ FM.PoolMailed(LEATHER) }, { env.clock, 0 }, "none of another item")
    Reading(FM, r, env.clock, { [PEARL] = 8 }, nil, true)
    H.eq(FM.PoolMailed(PEARL), nil, "a look that did not show every mail tells nothing")
end)
