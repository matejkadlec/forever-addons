-- ForeverFreeMarket scan/WorthTimes.lua: the first reading of what you hold after a login, in pieces and never in a fight
-- (FRV-1217), with FM.InPieces and FM.AfterFight of core/Timing.lua and FM.BasisBookAhead of trade/Basis.lua.
-- Rules:
--   * the book made in pieces is the one a single replay makes, wherever its frames end
--   * a log that changes between two pieces starts it again; who asks meanwhile gets a whole book at once
--   * the reading written 40 s after the login is the same line as one taken in one go
--   * in a fight neither a reading nor the gear check runs; each runs once at its end, the logout's reading always at once
--   * a piece waits behind a pass that runs

local H = require("harness")
local F = require("fixtures")
local Frames = require("frames")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "core/Timing.lua", "scan/Ledger.lua", "scan/Worth.lua",
    "scan/Characters.lua", "trade/Crafts.lua", "trade/Basis.lua", "trade/Performance.lua" }
local NOW = 1795100000
local CLOTH, BAG = "4338", "4499" -- Mageweave Cloth and a bag sewn from it
local CLOTH_NAME, BAG_NAME = "Mageweave Cloth", "Huge Brown Sack"

-- A character with a week of purchases, crafts, posts, sales and vendor sales. tight: every frame is over at once
local function Session(tight)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = NOW
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = function() return "Ada" end
    env.UnitGUID = function() return "G-A" end
    env.GetMoney = function() return 100000 end
    env.C_Timer.NewTicker = function() end
    Frames(env)
    local state = { fight = false }
    env.InCombatLockdown = function() return state.fight end
    FM.InitializeSavedData()
    FM.PerfSetIgnoreOwn(false)
    FM.Deposit = function(_, n) return n * 10 end
    FM.BagIndex = function() return { [tonumber(CLOTH)] = { all = 40, free = 40 }, [tonumber(BAG)] = { all = 3, free = 3 } } end
    if tight then FM.FrameTimeLeft = function() return false end end
    local r = FM.R()
    r.names[CLOTH], r.names[BAG] = CLOTH_NAME, BAG_NAME
    r.buys, r.crafts, r.vendor = {}, {}, {}
    for i = 1, 30 do
        local t = NOW - 7 * 86400 + i * 7200
        r.buys[#r.buys + 1] = string.format("%d,%s,%d,%d,Ada", t, CLOTH, 10, 1000 + 37 * i)
        if i % 3 == 0 then
            r.crafts[#r.crafts + 1] = string.format("%d,%s,1,1,Ada,3813,%s:20:0:100", t + 600, BAG, CLOTH)
            r.posts[#r.posts + 1] = table.concat({ FM.Stamp(t + 1200), "Ada", BAG, B(1), B(9000), "2", "i", B(500 + i) }, ",")
        end
        if i % 6 == 0 then
            r.invoices[#r.invoices + 1] = table.concat({ FM.Stamp(t + 9000), "Ada", "seller", BAG_NAME, "", B(1), B(9000),
                B(9000), B(10), B(450), FM.Stamp(t + 9600) }, ",")
            r.vendor[#r.vendor + 1] = string.format("%d,s,%s,2,30,Ada", t + 3000, CLOTH)
        end
    end
    return FM, env, state, r
end

-- What a book says, in one table: its tables (one by sale: each sale told by its content), what you held at each hour of
-- the week
local function Told(book)
    local out = {}
    for name, list in pairs(book) do
        if type(list) == "table" then
            out[name] = {}
            for k, v in pairs(list) do
                if type(k) == "table" then k = table.concat({ tostring(k.kind), tostring(k.key), tostring(k.t), tostring(k.sent) }, " ") end
                out[name][k] = v
            end
        end
    end
    out.heldAt = {}
    for i = 0, 7 * 24 do out.heldAt[i] = book.HeldAt(NOW - i * 3600) end
    return out
end

-- Runs FM.BasisBookAhead(r, char) to its end; between(n): called before its nth piece
local function Ahead(FM, env, r, char, between)
    local done, pieces = false, 0
    FM.InPieces(function() FM.BasisBookAhead(r, char) end, function()
        pieces = pieces + 1
        if between then between(pieces) end
        return true
    end, function() done = true end)
    env.AllFrames()
    H.eq(done, true, "it came to its end")
    return pieces
end

local function Buy(r, n)
    r.buys[#r.buys + 1] = string.format("%d,%s,%d,%d,Ada", NOW - 60, CLOTH, n, n * 111)
end

---------------------------------------------------------------- the book in pieces

for _, char in ipairs({ "Ada", "*" }) do
    H.test("first reading: the book cut after every entry is the one of a single replay (" .. char .. ")", function()
        local who = char ~= "*" and char or nil
        local FM, env, _, r = Session(true)
        local pieces = Ahead(FM, env, r, who)
        H.eq(pieces > 100, true, "a piece per entry: " .. pieces)
        local intake = FM.PerfIntake
        FM.PerfIntake = function() error("the book is there: nothing is read again") end
        local cut = Told(FM.BasisBook(r, who))
        FM.PerfIntake = intake
        local one, _, _, r2 = Session()
        H.same(cut, Told(one.BasisBook(r2, who)), "the same book")
        local sold = 0
        for _, cost in pairs(cut.cost) do sold = sold + cost end
        H.eq(cut.heldAt[0] > 0 and sold > 0, true, "which holds something and knows what its sales cost")
    end)
end

H.test("first reading: a log that changes between two pieces starts the book again, at every place", function()
    for _, at in ipairs({ 2, 40, 90, 130 }) do
        local FM, env, _, r = Session(true)
        local pieces = Ahead(FM, env, r, "Ada", function(n) if n == at then Buy(r, 5) end end)
        H.eq(pieces > at + 100, true, "from the start again: " .. pieces)
        local one, _, _, r2 = Session()
        Buy(r2, 5)
        H.same(Told(FM.BasisBook(r, "Ada")), Told(one.BasisBook(r2, "Ada")), "with the purchase, change at piece " .. at)
    end
end)

H.test("first reading: logs that change all the time leave the book to who asks", function()
    local FM, env, _, r = Session(true)
    local pieces = Ahead(FM, env, r, "Ada", function(n) if n % 20 == 0 then Buy(r, 1) end end)
    H.eq(pieces < 100, true, "three tries: " .. pieces)
    local one, _, _, r2 = Session()
    for _ = 1, #r.buys - 30 do Buy(r2, 1) end
    H.same(Told(FM.BasisBook(r, "Ada")), Told(one.BasisBook(r2, "Ada")), "the whole book")
end)

H.test("first reading: who asks for the book between two pieces gets all of it at once", function()
    local FM, env, _, r = Session(true)
    local one, _, _, r2 = Session()
    local want, asked = Told(one.BasisBook(r2, "Ada")), 0
    Ahead(FM, env, r, "Ada", function(n)
        if n ~= 50 then return end
        asked = asked + 1
        H.same(Told(FM.BasisBook(r, "Ada")), want, "all of it")
    end)
    H.eq(asked, 1, "asked in the middle")
end)

H.test("pieces: without the clock nothing is cut but between two steps, and an error still ends the work", function()
    local FM, env = Session()
    env.debugprofilestop = nil
    local told, steps, done = nil, 0, 0
    env.geterrorhandler = function() return function(err) told = err end end
    FM.InPieces(function()
        for _ = 1, 50 do FM.PieceBreak() end
        steps = steps + 1
        FM.PieceBreak(true)
        steps = steps + 1
        error("broken")
    end, nil, function() done = done + 1 end)
    env.Frame()
    H.eq(steps, 1, "the first step in one frame")
    env.AllFrames()
    H.same({ steps, done }, { 2, 1 }, "the second, then its end")
    H.eq(tostring(told):find("broken", 1, true) ~= nil, true, "the error is reported")
    H.eq(FM.PieceBreak(true), false, "outside such work a break does nothing")
end)

---------------------------------------------------------------- the reading after a login

-- Counts the calls of FM[name] and whether one ran in a fight
local function Count(FM, state, name)
    local real, seen = FM[name], { n = 0, fight = 0 }
    FM[name] = function(...)
        seen.n = seen.n + 1
        if state.fight then seen.fight = seen.fight + 1 end
        return real(...)
    end
    return seen
end

local function Seconds(env, n)
    for _ = 1, n * 64 do env.Frame() end
end

H.test("first reading: the line written after a login is the one a reading in one go writes", function()
    local FM, env, state, r = Session(true)
    local readings = Count(FM, state, "RecordWorth")
    env.FireEvent("PLAYER_LOGIN")
    Seconds(env, 39)
    H.eq(readings.n, 0, "not before 40 s")
    Seconds(env, 60)
    H.eq(readings.n, 1, "one reading")
    local one, _, _, r2 = Session()
    one.RecordWorth(true)
    H.eq(#r.worth.Ada, 1, "one line")
    H.same(r.worth.Ada, r2.worth.Ada, "the same line")
    H.same(r.heldLog, r2.heldLog, "of the same parts")
end)

H.test("first reading: its pieces wait behind a pass that runs", function()
    local FM, env, state = Session(true)
    local readings, books, busy = Count(FM, state, "RecordWorth"), Count(FM, state, "BasisBookAhead"), "pass"
    FM.DatabaseHeld = function() return busy end
    env.FireEvent("PLAYER_LOGIN")
    Seconds(env, 60)
    H.same({ books.n, readings.n }, { 0, 0 }, "nothing while it runs")
    busy = nil
    Seconds(env, 60)
    H.same({ books.n, readings.n }, { 2, 1 }, "then both books and the reading")
end)

H.test("in a fight: neither reading nor gear check runs, each once at its end, one a frame", function()
    local FM, env, state = Session()
    local readings, checks = Count(FM, state, "RecordWorth"), Count(FM, state, "CheckGear")
    state.fight = true
    env.FireEvent("PLAYER_LOGIN")
    Seconds(env, 60)
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 1, false)
    env.FireEvent("MAIL_CLOSED")
    env.FireEvent("MERCHANT_CLOSED")
    Seconds(env, 3)
    H.same({ readings.n, checks.n }, { 0, 0 }, "nothing in the fight")
    state.fight = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(readings.n + checks.n, 1, "one of them at the fight's end")
    env.Frame()
    H.eq(readings.n + checks.n, 2, "the other a frame later")
    Seconds(env, 5)
    H.eq(checks.n, 1, "one check")
    H.eq(readings.fight + checks.fight, 0, "none in the fight")
end)

H.test("in a fight again before the second one's frame: it waits for that end too", function()
    local FM, env, state = Session()
    local ran = {}
    state.fight = true
    for _, key in ipairs({ "a", "b", "a" }) do FM.AfterFight(key, function() ran[#ran + 1] = key end) end
    state.fight = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    state.fight = true
    env.AllFrames()
    H.same(ran, { "a" }, "the first alone")
    state.fight = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    env.AllFrames()
    H.same(ran, { "a", "b" }, "each once")
end)

H.test("in a fight: the reading at the logout is taken at once", function()
    local FM, env, state, r = Session()
    state.fight = true
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(#(r.worth.Ada or {}), 1, "written")
end)

H.test("in a fight: a forced reading and one that may be skipped wait as one forced reading", function()
    local FM, env, state, r = Session()
    FM.RecordWorth(true)
    state.fight = true
    FM.ReadWorth(true)
    FM.ReadWorth(false)
    H.eq(#r.worth.Ada, 1, "nothing yet")
    local forced
    FM.RecordWorth = function(force) forced = force end
    state.fight = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(forced, true, "the forced one counts")
end)
