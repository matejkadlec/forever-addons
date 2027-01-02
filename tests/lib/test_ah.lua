-- One test Auction House that answers like the real one (FRV-1038; first version from the analysis FRV-1035): late, never,
-- not at all, dropped or wrong, by the clock. For the tests of Buying, Selling and Cancelling, with the whole AddOn loaded.
--
--   local w = AH.New({ seed = 1, ... })   one world: the AddOn loaded and logged in, the AH closed; options: AH.DEFAULTS
--   local w = AH.With(files, { ... })     a small world: these files of the AddOn alone, nothing logged in; w.FM, w.env
--   local w = AH.Into(env, { ... })       the same in an environment another loader makes (passmarket.lua's), before the files load
--   w.Open("buy")                         the AH opens, with one of our pages in front; w.Close(), w.Page(id)
--   w.Run(seconds), w.Until(fn, seconds)  the clock: C_Timer.After, NewTimer and NewTicker fire at their time and every
--                                         visible frame gets its OnUpdate each frame
--   w.Give(item, n, more), w.money, w.bags, w.mail, w.MyAuction(item, unit, qty, hours, more)      what the player has
--   w.MyExpires(id), w.Owned()            an auction of yours runs out; anyone asks for the list of your auctions
--   w.FullComes(), w.FullAgain(n)         a full scan's list nobody here asked for; updates of the list the client holds
--   w.OtherPosts, w.OtherCancels, w.OtherRelists, w.OtherBuys                          the other players
--   w.List(item, { { unit, qty }, ... })  ... have exactly these auctions of it; w.Costs(item, qty, total): ... whose cheapest qty
--                                         units cost that; w.Search(item): anyone's search of it, answered
--   w.server                              the truth: auctions, bought, posted, cancelled, sales; w.server.Truth(item)
--   w.Click(button, what)                 a click as the client delivers it: none for a hidden or disabled button
--   faults, once: w.nextLate[kind] = seconds, w.nextLost[kind], w.nextSilent[kind], w.nextMute[kind], w.nextUnheard[kind],
--                 w.nextRefuse[kind] = error code,
--                 w.nextDrop, w.ForeignError(code), w.postNeedsConfirm (until it is set to nil),
--                 w.nextBlocked[function name] = "BLOCKED" or "FORBIDDEN" (a commodity's two calls, PlaceBid, the posts and
--   their confirms); w.blockedAs = the name the event gives the call,
--                 w.before[function name], w.after[function name] = a function that runs inside every such call, before the
--   client has seen it or as it returns (the posts),
--                 w.raises[function name] = "once" (true: every call, until it is nil)
--   until undone: w.Hold(true) (the throttle stays busy), w.o.ownedPart = rows, w.notLoaded[item], w.cannotCancel[id],
--                 w.o.forgets, w.o.needsItem[kind], w.o.listUpdates (the minutes after a full scan, FRV-1270),
--                 w.unknown[id] = true (GetAuctionInfoByID says nothing of that auction),
--                 w.cancelCosts[id], w.Lacks(function name)
--   faults, by chance: late, lost, silent, mute, dropChance, foreignError, ghost, lag (AH.DEFAULTS)
--   w.Held(item), w.ignored               whether the client has the item's data now; the calls it ignored for want of it (needsItem)
--   w.trace (w.Tail(n))                   calls, answers, clicks and faults with their times
--   w.errors, w.outside                   Lua errors; restricted calls made outside a click, which the client blocks
-- kind = "search", "browse", "owned", "quote", "confirm", "bid", "post", "cancel" or "replicate".
-- Every number and rule below has its source, also in tests/README.md (The test Auction House): measured (in the
-- maintainer's saved data, docs/forever-api-notes.md), read in Blizzard's source, or assumed. What the tabs show is read
-- with tests/lib/ah_scene.lua; a player who clicks at random is tests/lib/ah_random.lua.
-- What the real client and server do stays in-game QA.

local H = require("harness")
local UI = require("ui_stubs")
local AHW = require("ah_window")

local T = {}

-- The AddOn's folder; its name until 1.228 is for a run of these files on an older revision (they prove a fix there)
T.ADDON = "addons/ForeverFreeMarket"
do
    local toc = io.open(T.ADDON .. "/ForeverFreeMarket.toc", "r")
    if toc then toc:close() else T.ADDON = "addons/ForeverMarket" end
end
local NAME = T.ADDON:match("([^/]+)$")

---------------------------------------------------------------- random numbers, the same on every machine

function T.Rng(seed)
    local state = math.floor(seed) % 2147483647
    if state <= 0 then state = state + 2147483646 end
    local r = {}
    function r.next()
        state = (state * 16807) % 2147483647
        return (state - 1) / 2147483646
    end
    function r.int(a, b) return a + math.floor(r.next() * (b - a + 1)) end
    function r.chance(p) return p > 0 and r.next() < p end
    function r.pick(list) return list[r.int(1, #list)] end
    function r.between(a, b) return a + r.next() * (b - a) end
    return r
end

---------------------------------------------------------------- the options

-- The defaults are the AH on a good hour: no fault. delay: { shortest, median, longest } seconds of an answer
T.DEFAULTS = {
    seed = 1,
    frame = 0.05,                     -- seconds per frame (20 fps)
    throttleWait = { 0.32, 0.52 },    -- after an answer until the next message may go (measured, FRV-617: by the hour)
    dropChance = 0,                   -- a call made while the throttle is busy is dropped with this chance (measured: 0 of
                                      -- 595 events of purchases; why the client would is not known)
    silent = {},                      -- [kind] = chance that a message is sent and never answered, the throttle free again at once (assumed)
    mute = {},                        -- [kind] = chance that the client takes a call and does nothing: no throttle event,
                                      -- nothing sent (measured, FRV-1035: 61 of 513 searches, 4 of 18 buyouts)
    silentFree = 5,                   -- the throttle frees itself this long after a message nobody answered (assumed)
    bidNeedsList = true,              -- a PlaceBid for an auction of any other item than the one searched last does nothing,
                                      -- without an event (measured, FRV-1123); "key": also one of another key of that item, such
                                      -- as another "of the ..." variant's (assumed)
    restID = true,                    -- what is left of a row of equal auctions one was bought from gets another auction ID, which the client
                                      -- knows after the item's next search; until then it does nothing with a PlaceBid on either (measured,
                                      -- FRV-1264: item 21301, rows of 6 and 2); false: the rest keeps the ID
    forgets = false,                  -- { holds = items, seconds = s, load = { from, to } }: the client has the data of an item only for so
                                      -- long after it was loaded, and only until so many others were; C_Item.RequestLoadItemDataByID and
                                      -- GetItemKeyInfo load it again, which takes load seconds. Meanwhile it has no name in the lists' links.
                                      -- (That it forgets within 22 s: measured, FRV-1222; how many it holds and how long a load takes: assumed)
    needsItem = {},                   -- [kind] = true ("search", "bid"): a call for an item whose data the client does not have is ignored: no
                                      -- event, no answer, nothing sent. That calls are ignored while a full scan's list loads: measured (FRV-1264:
                                      -- 9 of 16 buyouts, 28 of 71 searches in the second minute); that the missing data is why: inferred, so it is
                                      -- off here and only the random runs after a scan have it, until FRV-1271 has the proof
    listUpdates = false,              -- { seconds = { from, to }, every = s, flood = items }: after the full scan's list came its
                                      -- REPLICATE_ITEM_LIST_UPDATE goes on, `every` seconds, until so long after the request, and each one loads
                                      -- `flood` items, which push others out (options.forgets). (That it goes on, 3.5 to over 6.6 minutes: measured,
                                      -- FRV-484 and FRV-1264; how often and how many items: assumed)
    delay = {
        search = { 0.09, 0.15, 0.68 },   -- measured (FRV-617)
        browse = { 0.15, 0.30, 1.00 },   -- assumed
        owned = { 0.10, 0.25, 0.90 },    -- assumed
        quote = { 0.10, 0.15, 0.60 },    -- measured (FRV-617; one of 3.1 s)
        confirm = { 0.11, 0.20, 0.77 },  -- measured (FRV-617)
        bid = { 0.20, 0.46, 1.20 },      -- measured (FRV-1035: 14 answers, 220 to 993 ms, median 460)
        post = { 0.15, 0.30, 1.00 },     -- assumed
        cancel = { 0.15, 0.30, 1.00 },   -- assumed
        replicate = { 1.00, 3.00, 10.0 }, -- assumed
    },
    late = {},                        -- [kind] = chance that the server handles it only after lateFor = { from, to } seconds
    lateFor = { 4, 40 },              -- (assumed: no answer later than 1.2 s was seen, but some never came)
    lost = {},                        -- [kind] = chance that a message is never answered and nothing happens (measured: a sent
                                      -- search without an answer, 12 of 513; the other kinds assumed)
    lag = 0,                          -- seconds a search's answer is behind the server (seen, FRV-482; not timed)
    ghost = 0,                        -- chance that an auction that left stays in the searches' answers ...
    ghostFor = { 20, 120 },           -- ... this long (seen for minutes, FRV-482 and FRV-610)
    foreignError = 0,                 -- AUCTION_HOUSE_SHOW_ERRORs per second that belong to nothing the AddOn did (measured,
                                      -- FRV-1035: 119 in 13 days)
    quoteDearer = 0,                  -- a commodity's quote is this much dearer per unit than its list (measured, FRV-1035: 14
                                      -- of 208 quotes were dearer); one time: w.nextDearer
    saleFiresCanceled = true,         -- AUCTION_CANCELED fires for a sale and an expiry of yours too (measured, FRV-826)
    again = {},                       -- a search's results event comes again these seconds after its answer, with no request between
                                      -- (measured, FRV-1222: one to three events, the later ones 0.22 to 0.36 s and 0.84 to 0.98 s
                                      -- after the first, in 4 of 5 searches)
    againNew = false,                 -- true: a later event brings the list as the server has it by then (not known; else the one the client holds)
    sellSearchOfGear = false,         -- SendSellSearchQuery of a bare gear ID is answered (measured: 1 of 190 since mid-December)
    multisell = "messages",           -- a post of several single auctions: "messages" (the client sends one after another, each
                                      -- through its queue) or "server" (one message, the server makes them one by one). Assumed,
                                      -- and so are its events: AUCTION_MULTISELL_START, then per auction AUCTION_MULTISELL_UPDATE
                                      -- and AUCTION_HOUSE_AUCTION_CREATED (Blizzard's Sell page listens to them; nobody saw them)
    batch = {},                       -- ["item"], ["commodity"] or ["browse"] = rows an answer brings at most: the list is not whole
                                      -- until the RequestMore... calls brought the rest (source; how many: the server's)
    bidAnswer = "notification",       -- what tells of a bid taken: "notification", "formatted" (the AH's word with the auction),
                                      -- "list" (BIDS_UPDATED), "completed" (as of a purchase) or "none" (all assumed)
    bidTellsMoney = true,             -- PLAYER_MONEY fires for the gold a bid takes (assumed)
    ownedPart = false,                -- a number: the client has only that many rows of the list of your auctions so far and says that
                                      -- it is not whole; false again: the rest is there, without an event (how it comes: assumed)
    deposit = false,                  -- function(item, length 1 to 3, units) -> copper: what the calculator says, in place of a share
                                      -- of the vendor's price
    depositTaken = false,             -- the same for what a post really takes; false: what the calculator says
    replicates = false,               -- ReplicateItems is answered with every auction there is, at most every 15 minutes (measured,
                                      -- docs/forever-api-notes.md); false: the client lacks GetReplicateItemInfo, so no deep scan starts by itself
    fullSteps = 3,                    -- the full scan's list comes in this many parts, 0.3 s apart, each with its REPLICATE_ITEM_LIST_UPDATE
                                      -- (that it grows: seen in game; how many parts: assumed)
    itemData = false,                 -- a number: the data of an item of w.notLoaded comes this many seconds after it was asked for, with
                                      -- ITEM_DATA_LOAD_RESULT (how long: assumed), and until then the full scan's list has no name of it;
                                      -- false: the client lacks C_Item.IsItemDataCachedByID and no answer ever comes
    items = {},                       -- more items for this world, as AH.ITEMS has them
    busy = {},                        -- [kind] = what a call of it does while the throttle is busy, in place of AH.BUSY's
    money = 50000000,                 -- 5000g
    confirmKeepsQuote = false,        -- true: a confirm that has left is answered by the quote it left with, whatever the client starts or
                                      -- cancels meanwhile (assumed: the server has it already)
    wholeSeconds = false,             -- true: time() gives whole seconds, as the client's does, while GetTime() goes on in frames
}

-- What a call does that is made while the throttle is busy, per kind (FRV-1038: the first version had one rule for all):
--   "waits"    AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED, and it goes out in its turn; more than `keeps` waiting messages: the
--              oldest is dropped with AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED
--   "dropped"  that event for the call itself
--   "lost"     nothing: no event, nothing sent
T.BUSY = {
    cancel = { does = "waits", keeps = 1, source = "measured: five CancelAuction in a second, four dropped (2026-12-20 11:01, FRV-1035)" },
    bid = { does = "waits", keeps = 1, source = "waits: measured, 3 of 3 (FRV-1035); keeps: assumed" },
    quote = { does = "waits", keeps = 1, source = "waits: measured, 198 of 198 (FRV-1035); keeps: assumed" },
    confirm = { does = "waits", keeps = 1, source = "waits: measured, 207 of 207 (FRV-1035); keeps: assumed" },
    search = { does = "waits", keeps = 1, source = "assumed" },
    browse = { does = "waits", keeps = 1, source = "assumed" },
    owned = { does = "waits", keeps = 1, source = "assumed" },
    -- nobody measured it: Blizzard's page and Auctionator never send a post on a busy throttle, and Auctionator notes that
    -- one fails without a message. No rule of a test may rest on it: a test that needs it says so with options.busy
    post = { does = "waits", keeps = 1, source = "assumed" },
    replicate = { does = "waits", keeps = 1, source = "assumed: it does not go through the throttle, so this rule is never used" },
}

local function Merge(options)
    local o = {}
    for k, v in pairs(T.DEFAULTS) do o[k] = v end
    for k, v in pairs(options or {}) do o[k] = v end
    local delay = {}
    for k, v in pairs(T.DEFAULTS.delay) do delay[k] = v end
    for k, v in pairs(options and options.delay or {}) do delay[k] = v end
    o.delay = delay
    -- (a test may change these while the world runs: each world has its own)
    for _, name in ipairs({ "mute", "silent", "late", "lost", "batch", "needsItem" }) do
        local own = {}
        for k, v in pairs(o[name]) do own[k] = v end
        o[name] = own
    end
    local busy = {}
    for kind, rule in pairs(T.BUSY) do busy[kind] = { does = o.busy[kind] or rule.does, keeps = rule.keeps } end
    o.busy = busy
    return o
end

---------------------------------------------------------------- the items of the test world

-- stack > 1: a stackable good (a commodity); gear: its own item level is its key; vendor: what a vendor pays;
-- variants: [suffix] = { name = "Gladius of the Boar", bonus = 6661 }, the "of the ..." variants, each with a key of its own
T.ITEMS = {
    [2589] = { name = "Linen Cloth", stack = 20, vendor = 13, class = 7 },
    [2318] = { name = "Light Leather", stack = 20, vendor = 15, class = 7 },
    [4499] = { name = "Huge Brown Sack", stack = 1, vendor = 25000, class = 1 },
    [2488] = { name = "Gladius", stack = 1, vendor = 300, class = 2, gear = true, level = 22 },
    [9401] = { name = "Nimble Leather Gloves", stack = 1, vendor = 900, class = 4, gear = true, level = 31 },
}

-- more goods for scenes that need many items: 20 stackable ones (9001 to 9020) and 20 sold per auction (9101 to 9120)
for i = 1, 20 do
    T.ITEMS[9000 + i] = { name = "Test Herb " .. i, stack = 20, vendor = 10 + i, class = 7 }
    T.ITEMS[9100 + i] = { name = "Test Sack " .. i, stack = 1, vendor = 1000 + 100 * i, class = 1 }
end

local function LinkOf(id)
    return "|cff1eff00|Hitem:" .. id .. "::::::::22::::|h[" .. T.ITEMS[id].name .. "]|h|r"
end
T.Link = LinkOf

-- AuctionHouseDocumentation.lua of wow-ui-source forever (1.60.1): the calls with HasRestrictions
T.RESTRICTED = { PlaceBid = true, StartCommoditiesPurchase = true, PostItem = true, PostCommodity = true, CancelAuction = true,
    ConfirmPostItem = true, ConfirmPostCommodity = true }

T.ME = "Player-1-0000000A" -- the player's GUID, as the bidder of an auction
local ERR = { NotEnoughMoney = 0, HigherBid = 1, BidOwn = 3, NotFound = 4, IsBusy = 7, Database = 10, DoubleBid = 23 } -- Enum.AuctionHouseError
T.ERR = ERR

---------------------------------------------------------------- the world

-- The world without the AddOn: the clock, the player's hands, the server and the client's C_AuctionHouse on env.
-- strict: a Lua error of the AddOn ends the test at once (a small world, whose tests do not read w.errors)
local function World(env, options, strict)
    local o = Merge(options)
    local rng = T.Rng(o.seed)
    local w = { env = env, o = o, rng = rng, errors = {}, trace = {}, calls = {}, fired = {}, clicks = {}, outside = {} }
    local ITEMS = setmetatable({}, { __index = T.ITEMS })
    for id, item in pairs(o.items) do ITEMS[id] = item end
    w.items = ITEMS
    -- (variant: the suffix of an "of the ..." one)
    local function LinkOf(id, variant)
        local of = variant and ITEMS[id].variants[variant]
        return "|cff1eff00|Hitem:" .. id .. "::::::::22::::" .. (of and "1:" .. of.bonus or "") .. "|h[" .. (of or ITEMS[id]).name .. "]|h|r"
    end
    w.Link = LinkOf
    local function NameOf(a) return (a.variant and ITEMS[a.item].variants[a.variant] or ITEMS[a.item]).name end

    ------------------------------------------------------------ the clock: timers, tickers and frames

    if o.wholeSeconds then
        local time = env.time
        env.time = function(t) return t and time(t) or math.floor(time()) end
    end
    local due, seq = {}, 0
    local function At(when, fn, what)
        seq = seq + 1
        local item = { at = when, n = seq, fn = fn, what = what }
        due[#due + 1] = item
        return item
    end
    w.At = At
    local function Trace(text)
        if #w.trace >= 4000 then table.remove(w.trace, 1) end
        w.trace[#w.trace + 1] = string.format("%8.2f  %s", env.clock - (w.t0 or env.clock), text)
    end
    w.Trace = Trace
    -- The trace's last n lines (all of them without n), for a failure's text
    function w.Tail(n)
        return table.concat(w.trace, "\n", math.max(1, n and #w.trace - n + 1 or 1))
    end
    -- A Lua error of the AddOn is a finding, never the run's end
    local function Safe(what, fn, ...)
        local args, n = { ... }, select("#", ...)
        local ok, err = xpcall(function() return fn(unpack(args, 1, n)) end, debug.traceback)
        if not ok then
            w.errors[#w.errors + 1] = { at = env.clock - (w.t0 or 0), what = what, err = tostring(err) }
            Trace("LUA ERROR in " .. what .. ": " .. tostring(err):match("^[^\n]*"))
            if strict then error(what .. ": " .. tostring(err), 0) end
        end
        return ok
    end
    w.Safe = Safe
    if not strict then env.geterrorhandler = function()
        return function(err)
            w.errors[#w.errors + 1] = { at = env.clock - (w.t0 or 0), what = "error handler", err = tostring(err) }
            Trace("LUA ERROR (handler): " .. tostring(err):match("^[^\n]*"))
        end
    end end
    env.C_Timer.After = function(delay, fn) At(env.clock + math.max(0, tonumber(delay) or 0), fn, "timer") end
    env.C_Timer.NewTimer = function(delay, fn)
        local item = At(env.clock + math.max(0, tonumber(delay) or 0), fn, "timer")
        return { Cancel = function() item.dead = true end, IsCancelled = function() return item.dead == true end }
    end
    env.C_Timer.NewTicker = function(every, fn, times)
        local handle = { left = times }
        local function fire()
            if handle.dead then return end
            fn(handle)
            if handle.left then handle.left = handle.left - 1 end
            if not handle.dead and (not handle.left or handle.left > 0) then handle.item = At(env.clock + every, fire, "ticker") end
        end
        handle.item = At(env.clock + every, fire, "ticker")
        function handle:Cancel() self.dead = true end
        function handle:IsCancelled() return self.dead == true end
        return handle
    end
    -- The frames of the AddOn with an OnUpdate, and those that ever registered an event, in the order they were made: an
    -- OnUpdate runs each frame while its frame is visible, as in the client. (Lists of their own, since a run makes tens of
    -- thousands of frames that have neither)
    local updating, listening, made = {}, {}, 0
    local function Insert(list, nth, frame)
        local at = #list + 1
        while at > 1 and list[at - 1].nth > nth do at = at - 1 end
        if at > 1 and list[at - 1].nth == nth then return end -- (it is in the list)
        table.insert(list, at, { nth = nth, frame = frame })
    end
    local make = env.CreateFrame
    env.CreateFrame = function(...)
        local f = make(...)
        made = made + 1
        local nth = made
        for _, name in ipairs({ "SetScript", "HookScript" }) do
            local set = f[name]
            f[name] = function(self, script, fn)
                set(self, script, fn)
                if script == "OnUpdate" then Insert(updating, nth, f) end
            end
        end
        for _, name in ipairs({ "RegisterEvent", "RegisterUnitEvent" }) do
            local register = f[name]
            f[name] = function(self, event)
                register(self, event)
                Insert(listening, nth, f)
            end
        end
        return f
    end
    env.FireEvent = function(event, ...)
        local now = {}
        for i, entry in ipairs(listening) do now[i] = entry.frame end
        for _, f in ipairs(now) do
            if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
        end
    end
    local function RunDue()
        for _ = 1, 100000 do
            local best
            for i, item in ipairs(due) do
                if item.at <= env.clock + 1e-9 and (not best or item.at < due[best].at or item.at == due[best].at and item.n < due[best].n) then
                    best = i
                end
            end
            if not best then return end
            local item = table.remove(due, best)
            if not item.dead then Safe(item.what or "timer", item.fn) end
        end
        error("the test AH: timers keep queueing timers")
    end
    -- (the base stubs' queue holds nothing here: every timer waits for its time)
    env.FlushTimers = function() error("the test AH has a clock: w.Run(seconds) in place of env.FlushTimers()", 2) end
    local function Frame(step)
        env.clock = env.clock + step
        RunDue()
        local now = {}
        for i, entry in ipairs(updating) do now[i] = entry.frame end -- (an OnUpdate may make frames)
        for _, f in ipairs(now) do
            if f.hooks then -- (a frame of lib/ui_stubs.lua)
                if (f.scripts.OnUpdate or f.hooks.OnUpdate) and f:IsVisible() then Safe("OnUpdate", UI.Fire, f, "OnUpdate", step) end
            elseif f.scripts.OnUpdate and f:IsShown() then
                Safe("OnUpdate", f.scripts.OnUpdate, f, step)
            end
        end
        RunDue()
        if w.EachFrame then w.EachFrame(step) end
    end
    -- The world runs for this many seconds
    function w.Run(seconds)
        local target = env.clock + (seconds or 0)
        RunDue()
        while env.clock < target - 1e-9 do Frame(math.min(o.frame, target - env.clock)) end
    end
    -- ... or until fn() is true, at most `seconds`; returns whether it came true
    function w.Until(fn, seconds)
        local target = env.clock + (seconds or 30)
        while env.clock < target - 1e-9 do
            if fn() then return true end
            Frame(o.frame)
        end
        return fn() and true or false
    end
    function w.Now() return env.clock - w.t0 end

    local function Fire(event, ...)
        if w.client and w.client.deaf then return end -- (w.nextUnheard)
        local args, n = { ... }, select("#", ...)
        w.fired[event] = (w.fired[event] or 0) + 1
        Safe(event, function() env.FireEvent(event, unpack(args, 1, n)) end)
    end
    w.Fire = Fire

    ------------------------------------------------------------ the player: gold, bags, mail

    w.money = o.money
    env.GetMoney = function() return w.money end
    env.UnitGUID = env.UnitGUID or function(unit) return unit == "player" and T.ME or nil end
    env.InCombatLockdown = function() return w.combat == true end
    w.bags = {} -- slots: { id, n, variant, bound }
    w.mail = {} -- what the AH sent: { id, n, why }
    local function InBags(id)
        local n = 0
        for _, s in ipairs(w.bags) do if s.id == id then n = n + s.n end end
        return n
    end
    -- A slot one post can take from: of that item and "of the ..." variant, not bound
    local function Sellable(s, id, variant) return s.id == id and s.variant == variant and not s.bound end
    local function ToSell(id, variant)
        local n = 0
        for _, s in ipairs(w.bags) do if Sellable(s, id, variant) then n = n + s.n end end
        return n
    end
    -- more: { variant = its "of the ..." suffix, bound = true }
    function w.Give(id, n, more)
        local stack = ITEMS[id].stack
        while n > 0 do
            local take = math.min(stack, n)
            w.bags[#w.bags + 1] = { id = id, n = take, variant = more and more.variant, bound = more and more.bound }
            n = n - take
        end
    end
    local function TakeFromBags(id, n, variant)
        for i = #w.bags, 1, -1 do
            local s = w.bags[i]
            if Sellable(s, id, variant) and n > 0 then
                local take = math.min(s.n, n)
                s.n, n = s.n - take, n - take
                if s.n == 0 then table.remove(w.bags, i) end
            end
        end
        return n == 0
    end
    env.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 0
    env.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and #w.bags or 0 end,
        GetContainerItemInfo = function(bag, slot)
            local s = bag == 0 and w.bags[slot]
            return s and { itemID = s.id, stackCount = s.n, isBound = s.bound or false, hyperlink = LinkOf(s.id, s.variant) } or nil
        end,
    }
    local function Slot(loc) return type(loc) == "table" and w.bags[loc.slot] or nil end
    env.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot)
        return { bag = bag, slot = slot, bagID = bag, slotIndex = slot, IsValid = function(loc) return Slot(loc) ~= nil end }
    end }
    env.C_Item = env.C_Item or {}
    env.C_Item.GetItemMaxStackSizeByID = function(id) return ITEMS[id] and ITEMS[id].stack or nil end
    env.C_Item.RequestLoadItemDataByID = function() end
    env.C_Item.GetItemInfo, env.GetItemInfo = nil, function() return nil end
    for _, item in pairs(o.items) do
        if item.variants then -- the client names a variant by its item string
            env.C_Item.GetItemInfo = function(string)
                local of, bonus = tostring(string):match("item:(%d+):.*:1:(%d+)")
                for _, variant in pairs(of and ITEMS[tonumber(of)] and ITEMS[tonumber(of)].variants or {}) do
                    if variant.bonus == tonumber(bonus) and not w.unnamed then return variant.name end
                end
                return nil
            end
        end
    end
    env.C_Item.GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, ITEMS[id] and ITEMS[id].class or 15 end
    env.C_Item.GetDetailedItemLevelInfo = function(id) return ITEMS[id] and ITEMS[id].level or nil end
    env.C_Item.GetItemNameByID = function(id) return ITEMS[id] and ITEMS[id].name or nil end
    env.C_Item.DoesItemExist = function(loc) return Slot(loc) ~= nil end
    env.C_Item.GetItemID = function(loc) return Slot(loc) and Slot(loc).id end
    env.C_Item.GetItemLink = function(loc) return Slot(loc) and LinkOf(Slot(loc).id, Slot(loc).variant) end
    env.C_Item.GetItemCount = function(id) return InBags(id) end

    ------------------------------------------------------------ the server

    -- auctions: [id] = { id, item, unit (the price of one unit), qty, owner ("me" or a seller's name), born, died,
    -- ghostUntil, hours, bid (a starting bid under the buyout; unit is nil for an auction without a buyout), variant (its
    -- "of the ..." suffix), bids (those made on it) }. Dead ones stay for the history of lagging lists.
    local S = { auctions = {}, ids = {}, nextId = 5000, bought = {}, posted = {}, cancelled = {}, sales = {}, bids = {} }
    w.server = S
    local function Add(owner, item, unit, qty, hours)
        S.nextId = S.nextId + rng.int(1, 7)
        local a = { id = S.nextId, item = item, unit = unit, qty = qty, owner = owner, born = env.clock, hours = hours or 8 }
        S.auctions[a.id] = a
        S.ids[#S.ids + 1] = a.id
        return a
    end
    local function Kill(a, why)
        a.died, a.why = env.clock, why
        if why ~= "cancel" and rng.chance(o.ghost) then a.ghostUntil = env.clock + rng.between(o.ghostFor[1], o.ghostFor[2]) end
    end
    local function Alive(a) return a ~= nil and a.died == nil end
    local function Left(a) return math.max(0, (a.ends or a.born + a.hours * 3600) - env.clock) end
    -- An auction gets the ID a test names, one the server never had
    local function Named(a, id)
        S.auctions[a.id], S.auctions[id], S.ids[#S.ids], a.id = nil, a, id, id
    end
    local function Check(item, variant, id)
        if id and S.auctions[id] then error("the test AH has had an auction " .. id .. " already") end
        if variant and not (ITEMS[item].variants and ITEMS[item].variants[variant]) then
            error("the test AH has no variant " .. variant .. " of item " .. item .. ": name it in options.items")
        end
    end
    -- The auctions of an item as the server has them at time t (what a search sent then is answered with), the cheapest
    -- first, of one price the newest first (the order seen on the AH's own pages, FRV-1005)
    local function ListAt(item, t, searching)
        local list = {}
        for _, id in ipairs(S.ids) do
            local a = S.auctions[id]
            if a.item == item and a.born <= t and (a.died == nil or a.died > t or searching and a.ghostUntil and a.ghostUntil > t) then
                list[#list + 1] = a
            end
        end
        table.sort(list, function(x, y)
            if x.unit ~= y.unit then return (x.unit or math.huge) < (y.unit or math.huge) end
            return x.id > y.id
        end)
        return list
    end
    S.ListAt = ListAt
    function S.Truth(item) return ListAt(item, env.clock, false) end
    -- An auction of yours the server already has (posted on an earlier visit: the AddOn learns of it from the read of
    -- your auctions)
    -- more:
    --   id        the auction ID a test names
    --   variant   its "of the ..." suffix
    --   bid       its starting bid (of a sold one: the bid it went for; unit nil: it had no buyout)
    --   left      the seconds it has left
    --   sold      true: its sold row, until its mail goes out in `left` seconds (an hour); it can have the ID of one that
    --             still runs: a part of a stack was sold. Returns the sale
    --   link      what the client's list has as its link in place of the item's ("": none loaded yet)
    function w.MyAuction(item, unit, qty, hours, more)
        more = more or {}
        Check(item, more.variant, not more.sold and more.id)
        if more.sold then
            local sale = { id = more.id, item = item, variant = more.variant, unit = unit, qty = qty or 1, link = more.link,
                bid = more.bid, at = env.clock - 3600 + (more.left or 3600) }
            if not sale.id then
                S.nextId = S.nextId + 1
                sale.id = S.nextId
            end
            S.sales[#S.sales + 1] = sale
            return sale
        end
        local a = Add("me", item, unit, qty or 1, hours or 8)
        a.variant, a.bid, a.link = more.variant, more.bid, more.link
        if more.left then a.ends = env.clock + more.left end
        if more.id then Named(a, more.id) end
        return a
    end
    -- The AH's word on an auction of yours that sold or ran out and, with it, the event of a cancel: also for a part of a stack,
    -- the event first in 90 of 832 (measured, FRV-826)
    local function TellEnded(a, notification, what)
        if not w.open then return end
        local eventFirst = rng.chance(90 / 832)
        At(env.clock + 0.05, function()
            local function Event() if o.saleFiresCanceled then Fire("AUCTION_CANCELED", a.id) end end
            if eventFirst then Event() end
            Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", notification, NameOf(a), a.id)
            if not eventFirst then Event() end
        end, what)
    end
    -- An auction of yours runs out: its units come back by mail, and at the AH its word on it comes. (The clock alone ends none)
    function w.MyExpires(id)
        local a = S.auctions[id]
        if not (Alive(a) and a.owner == "me") then return false end
        Kill(a, "expired")
        w.mail[#w.mail + 1] = { id = a.item, n = a.qty, why = "expired" }
        TellEnded(a, env.Enum.AuctionHouseNotification.AuctionExpired, "expired")
        return true
    end
    -- Another player posts, cancels, lists again or buys. unit nil: an auction without a buyout. more:
    --   variant   its suffix
    --   bid       the starting bid; false: it takes none
    --   together  true: units sold one by one under one auction ID, as a row of the AH's page groups them
    --   id        the auction ID a test names, one the server never had
    --   mine      true: some of the row's units are yours, as a search that does not ask for yours apart shows them
    --   shows     the suffix its link tells in place of its key's
    --   listed    { name =, link = }: what the full scan's list says of it (options.replicates), such as "" for not loaded yet;
    --             { noItem = true }: not even its item ID; { noLink = true }: no link while the item is in w.notLoaded
    function w.OtherPosts(item, unit, qty, seller, more)
        local stack = ITEMS[item].stack
        local function One(n)
            if more then Check(item, more.variant, more.id) end
            local a = Add(seller or "Other" .. rng.int(1, 9), item, unit, n)
            if more then a.variant, a.bid, a.mixed, a.shows, a.listed = more.variant, more.bid, more.mine, more.shows, more.listed end
            if more and more.id then Named(a, more.id) end
            return a
        end
        if stack > 1 or more and more.together then return One(qty or 1) end
        local last
        for _ = 1, qty or 1 do last = One(1) end
        return last
    end
    -- The highest bid on an auction at time t: { at, amount, bidder, least = what the next one has to be }, nil without one
    local function BidAt(a, t)
        for i = #(a.bids or {}), 1, -1 do
            if a.bids[i].at <= t then return a.bids[i] end
        end
        return nil
    end
    local function Bid(a, amount, bidder)
        a.bids = a.bids or {}
        a.bids[#a.bids + 1] = { at = env.clock, amount = amount, bidder = bidder, least = amount + math.max(1, math.floor(amount / 20)) } -- (5% more: assumed)
    end
    S.BidAt = function(id) return BidAt(S.auctions[id], env.clock) end
    -- Another player bids on an auction; yours was the highest bid: your gold comes back by mail
    function w.OtherBids(id, amount)
        local a = S.auctions[id]
        local was = BidAt(a, env.clock)
        Bid(a, amount, "Player-1-0000000B")
        if was and was.bidder == T.ME then
            w.mail[#w.mail + 1] = { money = was.amount, why = "outbid" }
            if w.open then Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", env.Enum.AuctionHouseNotification.AuctionOutbid, ITEMS[a.item].name, id) end
        end
    end
    function w.OtherCancels(id)
        local a = S.auctions[id]
        if Alive(a) and a.owner ~= "me" then
            Kill(a, "cancel")
            return true
        end
        return false
    end
    -- The same seller lists it again at once: a new auction ID at the same price (or another one)
    function w.OtherRelists(id, unit)
        local a = S.auctions[id]
        if not (Alive(a) and a.owner ~= "me") then return nil end
        Kill(a, "cancel")
        return Add(a.owner, a.item, unit or a.unit, a.qty)
    end
    -- Somebody buys `qty` units of an auction (all of an item's): yours becomes a sale
    function w.OtherBuys(id, qty)
        local a = S.auctions[id]
        if not Alive(a) then return false end
        qty = math.min(qty or a.qty, a.qty)
        if a.owner == "me" then
            S.sales[#S.sales + 1] = { id = a.id, item = a.item, variant = a.variant, unit = a.unit, qty = qty, at = env.clock }
            TellEnded(a, env.Enum.AuctionHouseNotification.AuctionSold, "sale")
        end
        if qty == a.qty then Kill(a, "sold") else a.qty = a.qty - qty end
        return true
    end

    ------------------------------------------------------------ the client: the throttled message system

    local C = { ready = true, queue = {}, commodity = {}, item = {}, owned = { rows = {}, full = false }, browse = { rows = {}, shown = 0 },
        bids = {}, quote = nil, sent = 0,
        searched = nil, searchedKey = nil } -- the item of the last search that went out and its key (nil: the Sell page's,
                                            -- which lists every variant)
    w.client = C
    -- w.nextLate[kind] = seconds: the next answer of that kind takes this long; w.nextLost[kind] = true: it never comes;
    -- w.nextSilent[kind] = true: it is sent and never answered, but the throttle is free again at once (a number: the answer
    -- comes after that many seconds)
    -- w.nextDrop = true: the next call made while the throttle is busy is dropped (one shot each, for a scripted scene)
    -- w.nextMute[kind] = true: the next call of that kind is taken and nothing happens (a number: it seems so, and the server
    -- answers it all the same after that many seconds); w.nextRefuse[kind] = an error's number: the server answers the next
    -- message of that kind with that error and does nothing
    -- w.nextUnheard[kind] = true: the server does it, but no word of it ever comes (for a post, a cancel, a bid or a confirm)
    w.nextLate, w.nextLost, w.nextSilent, w.nextMute, w.nextRefuse, w.nextUnheard = {}, {}, {}, {}, {}, {}
    w.unknown = {}
    -- w.raises[name] = "once": the client refuses the next call of that function with a Lua error; true: every one
    w.raises = {}
    -- w.nextBlocked[name] = "BLOCKED" or "FORBIDDEN": the client does not allow the next call of that function: its event
    -- comes while the call runs, nothing is sent and w.Calls does not have it
    -- (w.blockedAs: the name the event gives instead, as the game's "UNKNOWN()")
    w.nextBlocked = {}
    -- w.before[name], w.after[name]: a test's function run inside each call of that function, first and last (the posts)
    w.before, w.after = {}, {}
    local function Around(name, call)
        return function(...)
            if w.before[name] then w.before[name]() end
            local answer = call(...)
            if w.after[name] then w.after[name]() end
            return answer
        end
    end
    local function Blocked(name)
        local how = w.nextBlocked[name]
        w.nextBlocked[name] = nil
        if not how then return false end
        Trace("(the client does not allow this " .. name .. ": " .. how .. ")")
        Fire("ADDON_ACTION_" .. how, NAME, w.blockedAs or "C_AuctionHouse." .. name .. "()")
        return true
    end
    local function Delay(kind)
        local d = o.delay[kind] or o.delay.search
        if w.nextLate[kind] then
            local late = w.nextLate[kind]
            w.nextLate[kind] = nil
            return late, "late"
        end
        if rng.chance(o.late[kind] or 0) then return rng.between(o.lateFor[1], o.lateFor[2]), "late" end
        local u = rng.next()
        if u < 0.5 then return d[1] + (d[2] - d[1]) * (u * 2) end
        -- a long tail: most of the upper half stays near the median
        local v = (u - 0.5) * 2
        return d[2] + (d[3] - d[2]) * v * v * v
    end
    -- The message that waits goes out first: no READY fires, and the throttle never reads as ready, while one waits (measured,
    -- FRV-617)
    local function Free()
        if C.held then
            C.freeDue = true
            return
        end
        local nextUp = table.remove(C.queue, 1)
        if nextUp then return nextUp.go() end
        C.ready = true
        Fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
    end
    -- w.Hold(true): someone else's message is on its way and the throttle stays busy, until w.Hold(false)
    function w.Hold(on)
        if on and not C.held then
            C.held, C.freeDue, C.ready = true, C.ready, false
        elseif not on and C.held then
            C.held = nil
            if C.freeDue then Free() end
        end
    end
    -- One message to the server: `answer` runs when its answer arrives (with the time the server handled it), `refused`
    -- after the error of one the server refused, `sent` when it leaves. Whether the client took the call: it is sent or waits
    local function Message(kind, call, answer, refused, sent)
        local function go()
            if sent then sent() end
            C.ready = false
            C.sent = C.sent + 1
            Fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
            local silent = w.nextSilent[kind]
            w.nextSilent[kind] = nil
            if silent or rng.chance(o.silent[kind] or 0) then
                Trace("  (no answer to this " .. call .. " for now, the throttle is free)")
                At(env.clock, Free, "throttle")
                if type(silent) == "number" then At(env.clock + silent, function() answer(env.clock) end, "answer:" .. call) end
                return
            end
            local lost = w.nextLost[kind]
            w.nextLost[kind] = nil
            local unheard = w.nextUnheard[kind]
            w.nextUnheard[kind] = nil
            if unheard then
                At(env.clock + 0.05, function()
                    C.deaf = true
                    answer(env.clock)
                    C.deaf = nil
                end, "unheard:" .. call)
            end
            if lost or unheard or rng.chance(o.lost[kind] or 0) then
                Trace("  (the server " .. (unheard and "does this " .. call .. " and never tells)" or "never answers this " .. call .. ")"))
                At(env.clock + o.silentFree, Free, "throttle")
                return
            end
            local delay, how = Delay(kind)
            -- the server handles it at once and the answer travels; a late one is handled only at its end
            local handled = env.clock + (how and delay or math.min(delay, 0.05))
            if how then Trace("  (the answer to this " .. call .. " takes " .. string.format("%.1f", delay) .. " s)") end
            -- a late answer does not hold the throttle for all its time (assumed: it frees itself as after a silent one)
            local freed = false
            if delay > o.silentFree then
                At(env.clock + o.silentFree, function()
                    freed = true
                    Free()
                end, "throttle")
            end
            At(env.clock + delay, function()
                local code = w.nextRefuse[kind]
                w.nextRefuse[kind] = nil
                if code then
                    Trace("  (the server refuses this " .. call .. ": error " .. code .. ")")
                    Fire("AUCTION_HOUSE_SHOW_ERROR", code)
                    if refused then refused() end
                else
                    answer(handled)
                end
                Fire("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
                if not freed then At(env.clock + rng.between(o.throttleWait[1], o.throttleWait[2]), Free, "throttle") end
            end, "answer:" .. call)
        end
        local mute = w.nextMute[kind]
        w.nextMute[kind] = nil
        if mute or rng.chance(o.mute[kind] or 0) then
            Trace("  (the client takes this " .. call .. " and does nothing: no event, nothing sent)")
            if type(mute) == "number" then At(env.clock + mute, function() answer(env.clock) end, "answer:" .. call) end
            return
        end
        if C.ready then return go() end
        local drop, rule = w.nextDrop, o.busy[kind]
        w.nextDrop = nil
        if rule.does == "lost" and not drop then
            Trace("  (the client loses this " .. call .. " on the busy throttle: no event, nothing sent)")
            return
        end
        if drop or rule.does == "dropped" or rng.chance(o.dropChance) then
            Trace("  (the client DROPS this " .. call .. ": the throttle is busy)")
            Fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
            return
        end
        while #C.queue >= rule.keeps do
            local old = table.remove(C.queue, 1)
            Trace("  (the client DROPS the waiting " .. old.call .. ": a newer call takes its place)")
            Fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
        end
        C.queue[#C.queue + 1] = { go = go, call = call }
        Fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
    end
    w.Message = Message

    local api = {}
    env.C_AuctionHouse = api
    env.Enum = env.Enum or {}
    env.Enum.AuctionHouseSortOrder = env.Enum.AuctionHouseSortOrder or { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4, TimeRemaining = 5 }
    env.Enum.AuctionHouseError = env.Enum.AuctionHouseError or { NotEnoughMoney = 0, HigherBid = 1, BidOwn = 3, ItemNotFound = 4, IsBusy = 7,
        DatabaseError = 10, DoubleBid = 23 }
    env.Enum.AuctionHouseNotification = env.Enum.AuctionHouseNotification or { BidPlaced = 0, AuctionRemoved = 1, AuctionWon = 2,
        AuctionOutbid = 3, AuctionSold = 4, AuctionExpired = 5 }
    env.Enum.AuctionStatus = env.Enum.AuctionStatus or { Active = 0, Sold = 1 }
    env.Enum.ItemCommodityStatus = env.Enum.ItemCommodityStatus or { Unknown = 0, Item = 1, Commodity = 2 }
    local function Called(name, ...)
        local parts = {}
        for i = 1, select("#", ...) do
            local v = select(i, ...)
            parts[i] = type(v) == "table" and (v.itemID and ("key " .. v.itemID .. (v.itemLevel and v.itemLevel > 0 and ("/" .. v.itemLevel) or "")) or "{}") or tostring(v)
        end
        w.calls[#w.calls + 1] = { name = name, at = env.clock, args = { ... } }
        -- a call Blizzard documents with HasRestrictions outside a click: the real client blocks it (and blames the AddOn)
        if T.RESTRICTED[name] and not w.inClick then
            w.outside[#w.outside + 1] = { name = name, at = env.clock - (w.t0 or 0) }
        end
        Trace("call " .. name .. "(" .. table.concat(parts, ", ") .. ")" .. (C.ready and "" or "   [throttle busy]"))
        if w.raises[name] then
            if w.raises[name] == "once" then w.raises[name] = nil end
            error("the test AH: the client refuses this " .. name)
        end
    end
    function w.Calls(name, since)
        local out = {}
        for _, c in ipairs(w.calls) do
            if c.name == name and (not since or c.at >= since) then out[#out + 1] = c end
        end
        return out
    end

    ---- what the client has loaded of an item (one cache for the item's data and what the AH shows of its key: assumed)

    w.notLoaded = {} -- [item] = true: the client has not loaded its data yet; "never": it does not come either (options.itemData, forgets)
    w.ignored = {} -- { call, item, at }: the calls the client ignored (options.needsItem)
    local cache = { loads = 0, at = {}, asked = {} } -- loads = how many items were loaded; at[item] = { nth, till }
    -- What is in your bags stays loaded (assumed)
    local function Held(id)
        if w.notLoaded[id] then return false end
        if not o.forgets or InBags(id) > 0 then return true end
        local e = cache.at[id]
        return e ~= nil and env.clock < e.till and cache.loads - e.nth < o.forgets.holds
    end
    w.Held = Held
    -- The item is asked for: its data comes, and the event with it; one that is there already is told of in the next frame
    local function Load(id, event, ...)
        local what = event .. id
        if w.notLoaded[id] == "never" or cache.asked[what] then return end
        local args, wait = { ... }, o.itemData or 0
        if o.forgets then
            wait = Held(id) and 0 or rng.between(o.forgets.load[1], o.forgets.load[2])
            cache.asked[what] = true
        end
        At(env.clock + wait, function()
            cache.asked[what], w.notLoaded[id] = nil, nil
            cache.loads = cache.loads + 1
            cache.at[id] = { nth = cache.loads, till = env.clock + (o.forgets and o.forgets.seconds or math.huge) }
            Fire(event, id, unpack(args))
        end, "item data")
    end
    -- options.needsItem: the client does nothing with this call
    local function Ignored(kind, call, id)
        if not o.needsItem[kind] or Held(id) then return false end
        Trace("  (the client ignores this " .. call .. ": it has no data of item " .. id .. ")")
        w.ignored[#w.ignored + 1] = { call = call, item = id, at = env.clock }
        return true
    end
    if o.itemData or o.forgets then
        env.C_Item.IsItemDataCachedByID = function(id) return Held(id) end
        env.C_Item.RequestLoadItemDataByID = function(id)
            w.calls[#w.calls + 1] = { name = "RequestLoadItemDataByID", at = env.clock, args = { id } }
            Load(id, "ITEM_DATA_LOAD_RESULT", true)
        end
    end

    api.IsThrottledMessageSystemReady = function() return C.ready end
    api.MakeItemKey = function(id, level, suffix) return { itemID = id, itemLevel = level or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 } end
    api.GetItemKeyInfo = function(itemKey)
        local item = type(itemKey) == "table" and ITEMS[itemKey.itemID]
        if not item or w.unnamed then return nil end -- (w.unnamed: the client has not loaded the names yet)
        if o.forgets and not Held(itemKey.itemID) then
            Load(itemKey.itemID, "ITEM_KEY_ITEM_INFO_RECEIVED")
            return nil
        end
        local of = item.variants and item.variants[itemKey.itemSuffix]
        return { itemID = itemKey.itemID, itemName = (of or item).name, isCommodity = item.stack > 1, isEquipment = item.gear == true, quality = 2, iconFileID = 1 }
    end
    api.GetItemKeyRequiredLevel = function() return 0 end
    api.GetItemKeyFromItem = function(loc)
        local s = Slot(loc)
        local item = s and ITEMS[s.id]
        return s and api.MakeItemKey(s.id, item.gear and item.level or 0, s.variant) or nil
    end
    api.GetItemCommodityStatus = function(loc)
        local s = Slot(loc)
        if not s or w.notLoaded[s.id] then return 0 end
        return ITEMS[s.id].stack > 1 and 2 or 1
    end
    api.GetAvailablePostCount = function(loc) return Slot(loc) and ToSell(Slot(loc).id, Slot(loc).variant) or 0 end
    api.IsSellItemValid = function(loc) return Slot(loc) ~= nil and not Slot(loc).bound end
    -- the deposits of docs/forever-api-notes.md in spirit: a share of the vendor price by the length
    local function Deposit(id, duration, n, taken)
        local own = taken and o.depositTaken or o.deposit
        if own then return own(id, duration, n) end
        local hours = ({ 2, 8, 24 })[duration] or 8
        return math.max(1, math.floor((ITEMS[id].vendor or 0) * 0.15 * hours / 2 * n / 20))
    end
    api.CalculateCommodityDeposit = function(id, duration, n) return Deposit(id, duration, n or 1) end
    api.CalculateItemDeposit = function(loc, duration, n) return Slot(loc) and Deposit(Slot(loc).id, duration, n or 1) or 0 end
    -- the key of an auction: gear has its item level in it, a variant its suffix
    local function KeyOf(a) return api.MakeItemKey(a.item, ITEMS[a.item].gear and ITEMS[a.item].level or 0, a.variant) end
    -- a function this client does not have
    function w.Lacks(name) api[name] = nil end

    ---- the full scan

    -- Its list: every auction there is, those of an item sold per auction one by one, the first with the index 0
    local function FullList()
        local rows = {}
        for _, id in ipairs(S.ids) do
            local a = S.auctions[id]
            if Alive(a) then
                local single = ITEMS[a.item].stack == 1
                for _ = 1, single and a.qty or 1 do rows[#rows + 1] = { a = a, count = single and 1 or a.qty, left = Left(a) } end
            end
        end
        return rows
    end
    C.full = {}
    C.fullShown = 0 -- how many of its rows the client has so far
    -- options.listUpdates: the client goes on telling of the list it got, and what it loads for it pushes other items out
    local function KeepTelling(at, till)
        C.telling = (C.telling or 0) + 1 -- (a newer list ends the stream of the one before)
        local mine = C.telling
        local function Again()
            local u = o.listUpdates
            if not u or mine ~= C.telling or env.clock > till then return end
            cache.loads = cache.loads + u.flood
            Fire("REPLICATE_ITEM_LIST_UPDATE")
            At(env.clock + u.every, Again, "list update")
        end
        At(at + o.listUpdates.every, Again, "list update")
    end
    -- The list comes, in parts
    local function BringFull(at, rows)
        local steps = math.max(1, o.fullSteps)
        for step = 1, steps do
            At(at + (step - 1) * 0.3, function()
                C.full, C.fullShown = rows, math.ceil(#rows * step / steps)
                Fire("REPLICATE_ITEM_LIST_UPDATE")
            end, "answer:ReplicateItems")
        end
        if o.listUpdates then
            KeepTelling(at + (steps - 1) * 0.3, env.clock + rng.between(o.listUpdates.seconds[1], o.listUpdates.seconds[2]))
        end
    end
    -- The client tells of the list it holds once more, n times, `every` seconds apart (0.3), as it does for minutes (seen, FRV-484)
    function w.FullAgain(n, every)
        for i = 1, n or 1 do
            At(env.clock + i * (every or 0.3), function() Fire("REPLICATE_ITEM_LIST_UPDATE") end, "full again")
        end
    end
    -- A list that nobody here asked for: a program whose request no AddOn saw. The server's 15 minutes count from now
    function w.FullComes()
        C.fullAsked = env.clock
        BringFull(env.clock + 0.05, FullList())
    end
    api.ReplicateItems = function()
        Called("ReplicateItems")
        if C.fullAsked and env.clock - C.fullAsked < 900 then return end
        local lost = w.nextLost.replicate
        w.nextLost.replicate = nil
        if lost then return end -- (it never reached the server, whose 15 minutes do not start: assumed, as the AddOn does, FRV-130)
        C.fullAsked = env.clock
        local rows = FullList()
        BringFull(env.clock + Delay("replicate"), rows)
    end
    api.GetNumReplicateItems = function() return C.fullShown end
    local function Row(index) return index < C.fullShown and C.full[index + 1] or nil end
    -- the client has no name of it now: it has none at all (w.unnamed), or not this item's data (options.itemData, forgets)
    local function Unnamed(a) return w.unnamed or (o.itemData or o.forgets) and not Held(a.item) end
    -- a listing as the client tells it at this moment: its link without a name while it has not the item's data (FRV-1268)
    local function AsTold(row)
        if not (row and row.itemLink and (o.itemData or o.forgets) and not Held(row.itemKey.itemID)) then return row end
        local told = {}
        for k, v in pairs(row) do told[k] = v end
        told.itemLink = row.itemLink:gsub("%[.-%]", "[]")
        return told
    end
    -- your first name and, where the client tells it, your surname (measured, FRV-56)
    local function YourName()
        local first, surname = (env.UnitNameUnmodified or env.UnitName)("player")
        return surname and surname ~= "" and first .. " " .. surname or first
    end
    api.GetReplicateItemInfo = function(index)
        local row = Row(index)
        if not row then return nil end
        local a, item = row.a, ITEMS[row.a.item]
        local name = a.listed and a.listed.name or Unnamed(a) and "" or NameOf(a)
        local you = a.owner == "me" and YourName() or nil -- (only yours are named: measured)
        return name, 1, row.count, 1, true, item.level or 1, nil, a.bid or 0, 0, (a.unit or 0) * row.count, 0, nil, nil, you, you, 0,
            not (a.listed and a.listed.noItem) and a.item or nil, name ~= ""
    end
    api.GetReplicateItemLink = function(index)
        w.calls[#w.calls + 1] = { name = "GetReplicateItemLink", at = env.clock, args = { index } } -- (not in the trace: one per auction)
        local row = Row(index)
        if not row then return nil end
        local listed, noData = row.a.listed or {}, (o.itemData or o.forgets) and not Held(row.a.item)
        if listed.noLink and noData then return nil end
        if listed.link and not noData then return listed.link end
        local link = listed.link or LinkOf(row.a.item, row.a.variant)
        return Unnamed(row.a) and link:gsub("%[.-%]", "[]") or link
    end
    -- under half an hour, two hours, twelve hours, more (Enum.AuctionHouseTimeLeftBand)
    api.GetReplicateItemTimeLeft = function(index)
        local row = Row(index)
        return row and (row.left < 1800 and 0 or row.left < 7200 and 1 or row.left < 43200 and 2 or 3) or nil
    end
    -- without options.replicates the client cannot tell what a list holds, so the AddOn starts no scan
    if not o.replicates then
        w.Lacks("GetReplicateItemInfo")
        api.ReplicateItems = function() end
    end
    api.GetQuoteDurationRemaining = function() return C.quote and math.max(0, C.quote.until_ - env.clock) or 0 end
    api.CloseAuctionHouse = function() end

    ---- searches

    local function Mine(a) return a.owner == "me" end
    local function CommodityRows(list)
        local rows, at = {}, {}
        for _, a in ipairs(list) do
            local row = at[a.unit]
            if not row then
                row = { itemID = a.item, unitPrice = a.unit, quantity = 0, numOwnerItems = 0, owners = {}, auctionID = a.id,
                    containsOwnerItem = false, containsAccountItem = false, totalNumberOfOwners = 0, timeLeftSeconds = nil }
                at[a.unit] = row
                rows[#rows + 1] = row
            end
            row.quantity = row.quantity + a.qty
            if Mine(a) then
                row.numOwnerItems = row.numOwnerItems + a.qty
                row.containsOwnerItem = true
                row.timeLeftSeconds = Left(a)
            end
            row.owners[#row.owners + 1] = Mine(a) and "player" or a.owner
            row.totalNumberOfOwners = #row.owners
        end
        return rows
    end
    local function ItemRows(list, t)
        local rows = {}
        for i, a in ipairs(list) do
            local bid = BidAt(a, t)
            local least = bid and bid.least or a.bid ~= false and (a.bid or a.unit) or nil
            local yours = Mine(a) or a.mixed == true
            rows[i] = { auctionID = a.id, buyoutAmount = a.unit, minBid = least, bidAmount = bid and bid.amount, bidder = bid and bid.bidder,
                itemLink = LinkOf(a.item, a.shows or a.variant), quantity = a.qty, timeLeft = 2,
                timeLeftSeconds = Mine(a) and Left(a) or nil,
                containsOwnerItem = yours, containsAccountItem = yours,
                owners = a.mixed and { "player", a.owner } or { Mine(a) and "player" or a.owner }, totalNumberOfOwners = a.mixed and 2 or 1,
                itemKey = KeyOf(a) }
        end
        return rows
    end
    local function KeyName(itemKey) return itemKey.itemID .. ":" .. (itemKey.itemLevel or 0) .. ":" .. (itemKey.itemSuffix or 0) end
    -- What an answer brings: all its rows, or the first batch
    local function Batch(kind, rows) return { rows = rows, shown = math.min(#rows, o.batch[kind] or #rows) } end
    local function Whole(answer) return answer ~= nil and answer.shown >= #answer.rows end
    -- The next batch of a list; `added` tells of its rows. Whether the list is whole already
    local function More(kind, call, message, answer, added)
        if not answer or Whole(answer) then return true end
        Message(message, call, function()
            local from = answer.shown
            answer.shown = math.min(#answer.rows, from + (o.batch[kind] or #answer.rows))
            added({ unpack(answer.rows, from + 1, answer.shown) })
        end)
        return false
    end
    local function Search(call, itemKey, viaSell, sorts, separate)
        Called(call, itemKey)
        -- what the call named besides: the sorts, and whether yours come apart (w.Calls(name)[n].search)
        w.calls[#w.calls].search = { sorts = sorts, separate = separate }
        if type(itemKey) ~= "table" or not ITEMS[itemKey.itemID] then
            if strict then error("the test AH has no item " .. tostring(type(itemKey) == "table" and itemKey.itemID) .. ": name it in options.items") end
            return
        end
        local id, item = itemKey.itemID, ITEMS[itemKey.itemID]
        if Ignored("search", call, id) then return end
        -- The client gets the list as the server has it at that time; the event that tells of it
        local function Bring(handled)
            local list = ListAt(id, handled - o.lag, true)
            if item.stack > 1 then
                C.commodity[id] = Batch("commodity", CommodityRows(list))
                return "COMMODITY_SEARCH_RESULTS_UPDATED", id
            end
            -- an item sold per auction is found by its own key: gear by the key of its item level, a variant by its suffix too,
            -- anything else by the bare one; the Sell page's search of a bare ID finds everything of it (gear: by option)
            local level = itemKey.itemLevel or 0
            local found = viaSell and (not item.gear or o.sellSearchOfGear) or not viaSell and level == (item.gear and item.level or 0)
            if viaSell and item.gear and not o.sellSearchOfGear then return end -- (no answer at all)
            local own = api.MakeItemKey(id, item.gear and item.level or 0)
            local answerKey = viaSell and own or itemKey
            local match = {}
            for _, a in ipairs(found and list or {}) do
                if viaSell or (a.variant or 0) == (itemKey.itemSuffix or 0) then match[#match + 1] = a end
            end
            C.item[KeyName(answerKey)] = Batch("item", ItemRows(match, handled - o.lag))
            return "ITEM_SEARCH_RESULTS_UPDATED", answerKey
        end
        Message("search", call, function(handled)
            local event, key = Bring(handled)
            if not event then return end
            Fire(event, key, nil)
            local visit = w.visits
            for _, seconds in ipairs(o.again) do
                At(env.clock + seconds, function()
                    if not w.open or w.visits ~= visit then return end
                    if o.againNew then Bring(env.clock) end
                    Fire(event, key, nil)
                end, "again:" .. call)
            end
        end, nil, function() C.searched, C.searchedKey = id, not viaSell and KeyName(itemKey) or nil end)
    end
    api.SendSearchQuery = function(itemKey, sorts, separate) Search("SendSearchQuery", itemKey, false, sorts, separate) end
    api.SendSellSearchQuery = function(itemKey, sorts, separate) Search("SendSellSearchQuery", itemKey, true, sorts, separate) end
    api.RefreshItemSearchResults = function(itemKey) Search("RefreshItemSearchResults", itemKey, false) end
    api.RefreshCommoditySearchResults = function(id) Search("RefreshCommoditySearchResults", api.MakeItemKey(id), false) end
    api.GetNumCommoditySearchResults = function(id) return C.commodity[id] and C.commodity[id].shown or 0 end
    api.GetCommoditySearchResultInfo = function(id, i) return C.commodity[id] and i <= C.commodity[id].shown and C.commodity[id].rows[i] or nil end
    api.HasFullCommoditySearchResults = function(id) return Whole(C.commodity[id]) end
    api.RequestMoreCommoditySearchResults = function(id)
        Called("RequestMoreCommoditySearchResults", id)
        return More("commodity", "RequestMoreCommoditySearchResults", "search", C.commodity[id], function() Fire("COMMODITY_SEARCH_RESULTS_ADDED", id) end)
    end
    api.GetNumItemSearchResults = function(itemKey) local e = C.item[KeyName(itemKey)] return e and e.shown or 0 end
    api.GetItemSearchResultInfo = function(itemKey, i) local e = C.item[KeyName(itemKey)] return e and i <= e.shown and AsTold(e.rows[i]) or nil end
    api.HasFullItemSearchResults = function(itemKey) return Whole(C.item[KeyName(itemKey)]) end
    api.RequestMoreItemSearchResults = function(itemKey)
        Called("RequestMoreItemSearchResults", itemKey)
        return More("item", "RequestMoreItemSearchResults", "search", C.item[KeyName(itemKey)], function() Fire("ITEM_SEARCH_RESULTS_ADDED", itemKey) end)
    end
    -- whether the client's lists show the auction under this ID (options.restID)
    local function Told(id)
        if S.auctions[id].sold then return false end
        for _, answer in pairs(C.item) do
            for _, row in ipairs(answer.rows) do
                if row.auctionID == id then return true end
            end
        end
        return false
    end
    api.GetAuctionInfoByID = function(id)
        local a = S.auctions[id]
        if a and (w.unknown[id] or o.restID and not Told(id)) then return nil end
        return a and a.item == C.searched
            and AsTold({ auctionID = id, buyoutAmount = a.unit, itemKey = KeyOf(a), itemLink = LinkOf(a.item, a.shows or a.variant) }) or nil
    end
    -- One row per key (a variant has its own), the cheapest first; without a buyout the bid counts as the price (assumed)
    local function BrowseRows(match)
        local rows, seen = {}, {}
        for _, id in ipairs(S.ids) do
            local a = S.auctions[id]
            local item = ITEMS[a.item]
            if Alive(a) and match(a.item, (a.variant and item.variants[a.variant] or item).name) then
                local itemKey, price = KeyOf(a), a.unit or a.bid
                local row = seen[KeyName(itemKey)]
                if not row then
                    row = { itemKey = itemKey, minPrice = price, totalQuantity = 0, containsOwnerItem = false }
                    seen[KeyName(itemKey)] = row
                    rows[#rows + 1] = row
                end
                row.minPrice = math.min(row.minPrice, price)
                row.totalQuantity = row.totalQuantity + a.qty
                row.containsOwnerItem = row.containsOwnerItem or Mine(a)
            end
        end
        table.sort(rows, function(x, y)
            if x.minPrice ~= y.minPrice then return x.minPrice < y.minPrice end
            return KeyName(x.itemKey) < KeyName(y.itemKey)
        end)
        return rows
    end
    api.SendBrowseQuery = function(query)
        Called("SendBrowseQuery", query and query.searchString, query)
        local text = type(query) == "table" and tostring(query.searchString or ""):lower() or ""
        Message("browse", "SendBrowseQuery", function()
            C.browse = Batch("browse", BrowseRows(function(_, name) return name:lower():find(text, 1, true) ~= nil end))
            Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        end)
    end
    api.SearchForItemKeys = function(keys, sorts)
        Called("SearchForItemKeys", keys and keys[1], keys, sorts)
        local want = {}
        for _, k in ipairs(keys or {}) do want[k.itemID] = true end
        Message("browse", "SearchForItemKeys", function()
            C.browse = Batch("browse", BrowseRows(function(id) return want[id] == true end))
            Fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        end)
    end
    api.SearchForFavorites = function() end
    api.GetBrowseResults = function() return { unpack(C.browse.rows, 1, C.browse.shown) } end
    api.HasFullBrowseResults = function() return Whole(C.browse) end
    api.RequestMoreBrowseResults = function()
        Called("RequestMoreBrowseResults")
        More("browse", "RequestMoreBrowseResults", "browse", C.browse, function(rows) Fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", rows) end)
    end

    ---- your auctions

    local function OwnedRows()
        local rows = {}
        for _, id in ipairs(S.ids) do
            local a = S.auctions[id]
            if a.owner == "me" and Alive(a) then
                local bid = BidAt(a, env.clock)
                rows[#rows + 1] = { auctionID = a.id, itemKey = KeyOf(a), itemLink = a.link or LinkOf(a.item, a.variant),
                    status = 0, quantity = a.qty, buyoutAmount = a.unit, bidAmount = bid and bid.amount or a.bid, bidder = bid and bid.bidder,
                    timeLeftSeconds = Left(a), timeLeft = 2 }
            end
        end
        -- a sale stays in the list as sold until its mail goes out (an hour)
        for _, sale in ipairs(S.sales) do
            if env.clock - sale.at < 3600 then
                rows[#rows + 1] = { auctionID = sale.id, itemKey = KeyOf(sale), itemLink = sale.link or LinkOf(sale.item, sale.variant),
                    status = 1, quantity = sale.qty, buyoutAmount = sale.unit and sale.unit * sale.qty, bidAmount = sale.bid, bidder = "Buyer",
                    timeLeftSeconds = math.max(0, sale.at + 3600 - env.clock), timeLeft = 1 }
            end
        end
        return rows
    end
    api.QueryOwnedAuctions = function(sorts)
        Called("QueryOwnedAuctions", sorts)
        C.owned.full = false
        Message("owned", "QueryOwnedAuctions", function()
            C.owned = { rows = OwnedRows(), full = true, at = env.clock }
            Fire("OWNED_AUCTIONS_UPDATED")
        end)
    end
    local function NumOwned() return math.min(#C.owned.rows, o.ownedPart or math.huge) end
    api.GetNumOwnedAuctions = NumOwned
    api.GetOwnedAuctionInfo = function(i) return i <= NumOwned() and C.owned.rows[i] or nil end
    api.HasFullOwnedAuctionResults = function() return C.owned.full and not o.ownedPart end
    api.GetOwnedAuctions = function() return C.owned.rows end
    -- the client answers these from its own copy of your auctions: what it listed last
    local function Listed(id)
        for _, row in ipairs(C.owned.rows) do
            if row.auctionID == id and row.status == 0 then return row end
        end
        return nil
    end
    w.cannotCancel, w.cancelCosts = {}, {} -- [auction ID] = true; [auction ID] = the copper a cancel costs (for a bid on it)
    api.CanCancelAuction = function(id) return Listed(id) ~= nil and not w.cannotCancel[id] end
    api.GetCancelCost = function(id) return w.cancelCosts[id] or 0 end

    ---- posting

    local function Post(call, loc, duration, units, unit, bid)
        if Blocked(call) then return end
        local s = Slot(loc)
        Called(call, s and s.id, duration, units, unit)
        -- what the call named besides: the bag slot, the starting bid, the variant in the slot (w.Calls(name)[n].post)
        w.calls[#w.calls].post = { slot = loc and loc.slot, bid = bid, variant = s and s.variant }
        if not s then return false end
        local id, hours = s.id, ({ 2, 8, 24 })[duration] or 8
        if w.postNeedsConfirm then
            C.confirmPost = { call = call, id = id, hours = hours, units = units, unit = unit, bid = bid, duration = duration,
                variant = s.variant }
            At(env.clock + 0.05, function() Fire("AUCTION_HOUSE_POST_WARNING") end, "post warning")
            return true
        end
        w.SendPost(call, id, hours, units, unit, bid, duration, s.variant)
        return false
    end
    -- The units leave the bags when the server has taken them, with their deposit; a refused post leaves both (FRV-1038: the
    -- fixes of Selling read the bags)
    function w.SendPost(call, id, hours, units, unit, bid, duration, variant)
        local each = ITEMS[id].stack == 1 and 1 or units
        local several = each < units
        if several then At(env.clock + 0.01, function() Fire("AUCTION_MULTISELL_START", units) end, "multisell") end
        local function Failed() if several then Fire("AUCTION_MULTISELL_FAILURE") end end
        local function Take(nth)
            if ToSell(id, variant) < each then
                Fire("AUCTION_HOUSE_SHOW_ERROR", ERR.NotFound)
                Failed()
                return false
            end
            TakeFromBags(id, each, variant)
            w.money = w.money - Deposit(id, duration or 2, each, true)
            local a = Add("me", id, unit, each, hours)
            a.bid, a.variant = bid, variant
            S.posted[#S.posted + 1] = { id = a.id, item = id, variant = variant, unit = unit, qty = a.qty, at = env.clock }
            Fire("PLAYER_MONEY")
            Fire("BAG_UPDATE_DELAYED")
            if several then Fire("AUCTION_MULTISELL_UPDATE", nth, units) end
            Fire("AUCTION_HOUSE_AUCTION_CREATED", a.id)
            Fire("CHAT_MSG_SYSTEM", "Auction created.")
            return true
        end
        local function One(nth)
            Message("post", call, function()
                if not Take(nth) or not several then return end
                if o.multisell == "messages" then
                    if nth < units then One(nth + 1) end
                    return
                end
                local function Next()
                    nth = nth + 1
                    if nth <= units and Take(nth) then At(env.clock + 0.3, Next, "multisell") end
                end
                At(env.clock + 0.3, Next, "multisell")
            end, Failed)
        end
        One(1)
    end
    api.PostCommodity = Around("PostCommodity", function(loc, duration, units, unit) return Post("PostCommodity", loc, duration, units, unit) end)
    api.PostItem = Around("PostItem", function(loc, duration, units, bid, buyout) return Post("PostItem", loc, duration, units, buyout, bid) end)
    local function ConfirmPost(call, loc, duration, units, unit, bid)
        if Blocked(call) then return end
        local s = Slot(loc)
        Called(call, s and s.id, duration, units, unit)
        w.calls[#w.calls].post = { slot = loc and loc.slot, bid = bid, variant = s and s.variant }
        local p = C.confirmPost
        C.confirmPost = nil
        if p then w.SendPost(p.call, p.id, p.hours, p.units, p.unit, p.bid, p.duration, p.variant) end
    end
    api.ConfirmPostCommodity = function(loc, duration, units, unit) ConfirmPost("ConfirmPostCommodity", loc, duration, units, unit) end
    api.ConfirmPostItem = function(loc, duration, units, bid, buyout) ConfirmPost("ConfirmPostItem", loc, duration, units, buyout, bid) end

    ---- cancelling

    api.CancelAuction = function(id)
        Called("CancelAuction", id)
        Message("cancel", "CancelAuction", function()
            local a = S.auctions[id]
            if not (Alive(a) and a.owner == "me") then
                Fire("AUCTION_HOUSE_SHOW_ERROR", ERR.NotFound)
                return
            end
            Kill(a, "cancel")
            S.cancelled[#S.cancelled + 1] = { id = id, item = a.item, qty = a.qty, at = env.clock }
            w.mail[#w.mail + 1] = { id = a.item, n = a.qty, why = "cancelled" }
            if w.cancelCosts[id] then
                w.money = w.money - w.cancelCosts[id]
                Fire("PLAYER_MONEY")
            end
            for i, row in ipairs(C.deaf and {} or C.owned.rows) do
                if row.auctionID == id and row.status == 0 then
                    table.remove(C.owned.rows, i)
                    break
                end
            end
            Fire("AUCTION_CANCELED", id)
            Fire("CHAT_MSG_SYSTEM", "Auction canceled.")
        end)
    end

    ---- your bids

    -- Who bids on an auction of yours: Blizzard's Auctions tab asks for a name it does not know yet (source; its answer: assumed)
    api.RequestOwnedAuctionBidderInfo = function(id)
        Called("RequestOwnedAuctionBidderInfo", id)
        Message("owned", "RequestOwnedAuctionBidderInfo", function()
            Fire("OWNED_AUCTION_BIDDER_INFO_RECEIVED", id, S.auctions[id] and BidAt(S.auctions[id], env.clock) and "Bidder" or nil)
        end)
        return ""
    end
    -- The auctions whose highest bid is yours: the client's own list, as the server told it last
    local function MyBids()
        local rows = {}
        for _, id in ipairs(S.ids) do
            local a = S.auctions[id]
            local bid = Alive(a) and BidAt(a, env.clock)
            if bid and bid.bidder == T.ME then
                rows[#rows + 1] = { auctionID = id, itemKey = KeyOf(a), itemLink = LinkOf(a.item, a.variant), timeLeft = 2, bidAmount = bid.amount,
                    minBid = bid.least, bidder = bid.bidder, buyoutAmount = a.unit }
            end
        end
        return rows
    end
    api.GetNumBids = function() return #C.bids end
    api.GetBidInfo = function(i) return C.bids[i] end
    api.QueryBids = function()
        Called("QueryBids")
        Message("owned", "QueryBids", function()
            C.bids = MyBids()
            Fire("BIDS_UPDATED")
        end)
    end
    -- The server took a bid under the buyout: the gold leaves, and the client tells of it as options.bidAnswer says
    local function BidTaken(a, amount)
        Bid(a, amount, T.ME)
        S.bids[#S.bids + 1] = { id = a.id, item = a.item, amount = amount, at = env.clock }
        w.money = w.money - amount
        C.bids = MyBids()
        if o.bidTellsMoney then Fire("PLAYER_MONEY") end
        local placed = env.Enum.AuctionHouseNotification.BidPlaced
        if o.bidAnswer == "notification" then
            Fire("AUCTION_HOUSE_SHOW_NOTIFICATION", placed)
        elseif o.bidAnswer == "formatted" then
            Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", placed, ITEMS[a.item].name, a.id)
        elseif o.bidAnswer == "list" then
            Fire("BIDS_UPDATED")
        elseif o.bidAnswer == "completed" then
            Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", a.id)
        end
    end

    ---- buying

    api.PlaceBid = function(id, amount)
        if Blocked("PlaceBid") then return end
        Called("PlaceBid", id, amount)
        if w.blockBids then
            At(env.clock, function() Fire("ADDON_ACTION_BLOCKED", NAME, "C_AuctionHouse.PlaceBid()") end, "blocked")
            return
        end
        local wanted = S.auctions[id]
        if wanted and Ignored("bid", "PlaceBid", wanted.item) then return end
        local otherKey = wanted and o.bidNeedsList == "key" and C.searchedKey and KeyName(KeyOf(wanted)) ~= C.searchedKey
        if o.restID and wanted and not Told(id) then
            Trace("  (the client does nothing with this PlaceBid: it does not know the auction)")
            return
        end
        if o.bidNeedsList and wanted and (wanted.item ~= C.searched or otherKey) then
            Trace("  (the client does nothing with this PlaceBid: another item was searched last)")
            return
        end
        Message("bid", "PlaceBid", function()
            local a = S.auctions[id]
            if not Alive(a) then return Fire("AUCTION_HOUSE_SHOW_ERROR", ERR.NotFound) end
            if a.owner == "me" then return Fire("AUCTION_HOUSE_SHOW_ERROR", ERR.BidOwn) end
            if w.money < amount then return Fire("AUCTION_HOUSE_SHOW_ERROR", ERR.NotEnoughMoney) end
            local bid = BidAt(a, env.clock)
            if not (a.unit and amount >= a.unit) then
                if bid and bid.bidder == T.ME then return Fire("AUCTION_HOUSE_SHOW_ERROR", ERR.DoubleBid) end
                if a.bid == false or amount < (bid and bid.least or a.bid or a.unit) then return Fire("AUCTION_HOUSE_SHOW_ERROR", ERR.HigherBid) end
                return BidTaken(a, amount)
            end
            if a.qty > 1 and o.restID then
                Add(a.owner, a.item, a.unit, a.qty - 1, a.hours).variant = a.variant
                Kill(a, "bought")
                a.sold = true
            elseif a.qty > 1 then
                a.qty = a.qty - 1
            else
                Kill(a, "bought")
            end
            w.money = w.money - a.unit
            S.bought[#S.bought + 1] = { id = id, item = a.item, variant = a.variant, qty = 1, paid = a.unit, at = env.clock }
            w.mail[#w.mail + 1] = { id = a.item, n = 1, why = "won" }
            Fire("PLAYER_MONEY")
            Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", id)
            Fire("CHAT_MSG_SYSTEM", "You won an auction for " .. ITEMS[a.item].name)
        end)
    end
    -- what `qty` units cost now, the cheapest of others first; nil when fewer are listed
    local function Cost(id, qty, t)
        local total, left = 0, qty
        for _, a in ipairs(ListAt(id, t, false)) do
            if a.owner ~= "me" and left > 0 then
                local take = math.min(left, a.qty)
                total, left = total + take * a.unit, left - take
            end
        end
        return left == 0 and total or nil
    end
    api.StartCommoditiesPurchase = function(id, qty)
        if Blocked("StartCommoditiesPurchase") then return end
        Called("StartCommoditiesPurchase", id, qty)
        C.quote = nil
        Message("quote", "StartCommoditiesPurchase", function(handled)
            local total = Cost(id, qty, handled)
            if not total then
                Fire("COMMODITY_PRICE_UNAVAILABLE")
                return
            end
            total = total + qty * (w.nextDearer or o.quoteDearer)
            w.nextDearer = nil
            C.quote = { id = id, qty = qty, total = total, until_ = env.clock + 60 }
            Fire("COMMODITY_PRICE_UPDATED", math.floor(total / qty), total)
        end)
    end
    api.ConfirmCommoditiesPurchase = function(id, qty)
        if Blocked("ConfirmCommoditiesPurchase") then return end
        Called("ConfirmCommoditiesPurchase", id, qty)
        local leftWith -- its quote then
        Message("confirm", "ConfirmCommoditiesPurchase", function()
            local q = o.confirmKeepsQuote and leftWith or C.quote
            local total = Cost(id, qty, env.clock) -- (only what is still there when the units change hands)
            -- the server sells at the quote's total or under it, never above
            if not (q and q.id == id and q.qty == qty and total and total <= q.total and w.money >= total) then
                C.quote = nil
                Fire("COMMODITY_PURCHASE_FAILED")
                return
            end
            local left = qty
            for _, a in ipairs(ListAt(id, env.clock, false)) do
                if a.owner ~= "me" and left > 0 then
                    local take = math.min(left, a.qty)
                    left = left - take
                    if take == a.qty then Kill(a, "bought") else a.qty = a.qty - take end
                end
            end
            total = q.total -- (a dearer quote is what it costs)
            w.money = w.money - total
            C.quote = nil
            S.bought[#S.bought + 1] = { item = id, qty = qty, paid = total, at = env.clock }
            w.mail[#w.mail + 1] = { id = id, n = qty, why = "won" }
            Fire("PLAYER_MONEY")
            Fire("COMMODITY_PURCHASE_SUCCEEDED")
            Fire("CHAT_MSG_SYSTEM", "You won an auction for " .. ITEMS[id].name)
        end, nil, function() leftWith = C.quote end)
    end
    api.CancelCommoditiesPurchase = function()
        Called("CancelCommoditiesPurchase")
        C.quote = nil
    end

    -- An error that belongs to nothing the AddOn did (Blizzard's page, another AddOn, a call of minutes ago)
    function w.ForeignError(code)
        Trace("(a foreign AUCTION_HOUSE_SHOW_ERROR " .. tostring(code or ERR.NotFound) .. ")")
        Fire("AUCTION_HOUSE_SHOW_ERROR", code or ERR.NotFound)
    end
    local watchers = {}
    -- fn(step) runs after every frame
    function w.OnFrame(fn) watchers[#watchers + 1] = fn end
    w.EachFrame = function(step)
        if o.foreignError > 0 and w.open and rng.chance(o.foreignError * step) then
            w.ForeignError(rng.pick({ ERR.NotFound, ERR.IsBusy, ERR.NotFound, ERR.Database }))
        end
        for _, fn in ipairs(watchers) do fn(step) end
    end

    ------------------------------------------------------------ what a small world does with it

    -- The others' auctions of an item are these and no more, a hidden change of the server's: { { unit, qty }, ... }, a row
    -- also with seller and what `more` of w.OtherPosts takes
    function w.List(item, rows)
        for _, a in ipairs(ListAt(item, env.clock, false)) do
            if a.owner ~= "me" then Kill(a, "cancel") end
        end
        for _, row in ipairs(rows or {}) do w.OtherPosts(item, row[1], row[2], row.seller, row) end
    end
    -- What `qty` units of others cost is exactly `total` from now on (the server's price, whatever the client last saw)
    function w.Costs(item, qty, total)
        local unit = math.floor(total / qty)
        local dearer = total - unit * qty -- units at a copper more
        local rows = { { unit, qty - dearer } }
        if dearer > 0 then rows[2] = { unit + 1, dearer } end
        w.List(item, rows)
    end
    -- Anyone's search of an item (Blizzard's page, another AddOn), until its answer is there and the next message may go;
    -- w.nextLate and the other faults count for it. Whether it was answered within `seconds` (30). variant: a suffix
    function w.Search(item, seconds, variant)
        local good = ITEMS[item]
        local event = good.stack > 1 and "COMMODITY_SEARCH_RESULTS_UPDATED" or "ITEM_SEARCH_RESULTS_UPDATED"
        w.Until(w.Ready, seconds)
        local before = w.fired[event] or 0
        env.C_AuctionHouse.SendSearchQuery(api.MakeItemKey(item, good.gear and good.level or 0, variant))
        local came = w.Until(function() return (w.fired[event] or 0) > before end, seconds)
        w.Until(w.Ready, seconds)
        return came
    end
    -- Anyone asks for the list of your auctions (Blizzard's Auctions tab does), until it is there and the next message may go
    function w.Owned(seconds)
        w.Until(w.Ready, seconds)
        local before = w.fired.OWNED_AUCTIONS_UPDATED or 0
        env.C_AuctionHouse.QueryOwnedAuctions({})
        local came = w.Until(function() return (w.fired.OWNED_AUCTIONS_UPDATED or 0) > before end, seconds)
        w.Until(w.Ready, seconds)
        return came
    end
    -- The next message may go: nothing on its way, nothing waiting
    function w.Ready() return C.ready and #C.queue == 0 end
    function w.Settle(seconds) return w.Until(w.Ready, seconds) end

    ------------------------------------------------------------ the player's hands

    local function Plain(text)
        return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
    end
    w.Plain = Plain
    -- What the chat said since line `from`
    function w.Said(from)
        local lines = {}
        for i = (from or 0) + 1, #env.printed do lines[#lines + 1] = Plain(env.printed[i]) end
        return table.concat(lines, " | ")
    end
    -- A click of the left mouse button on a widget, as the client delivers it: a hidden button gets none, a disabled one only
    -- the press (OnMouseDown); PreClick runs before OnClick.
    -- Returns "clicked", "disabled" or "hidden"; every click is kept in w.clicks with what the AddOn did about it
    function w.Click(button, what)
        local click = { what = what or "?", at = env.clock - w.t0, calls = #w.calls, said = #env.printed }
        w.clicks[#w.clicks + 1] = click
        if not button or (button.IsVisible and not button:IsVisible()) then
            click.how = "hidden"
        elseif button.enabled == false then
            click.how = "disabled"
            Safe("OnMouseDown " .. click.what, UI.Fire, button, "OnMouseDown", "LeftButton")
        else
            click.how = "clicked"
            w.inClick = true
            Safe("OnMouseDown " .. click.what, UI.Fire, button, "OnMouseDown", "LeftButton")
            Safe("PreClick " .. click.what, UI.Fire, button, "PreClick", "LeftButton")
            Safe("OnClick " .. click.what, UI.Fire, button, "OnClick", "LeftButton")
            w.inClick = nil
        end
        click.sent = #w.calls - click.calls
        Trace("CLICK " .. click.what .. ": " .. click.how .. (click.sent > 0 and (", " .. click.sent .. " call(s)") or "")
            .. (#env.printed > click.said and (", chat: " .. w.Said(click.said)) or ""))
        return click.how, click
    end
    return w
end

-- Items for options.items: AH.Goods({ [2319] = "Medium Leather" }) stackable ones, AH.Goods(names, 1) sold per auction
function T.Goods(names, stack)
    local items = {}
    for id, name in pairs(names) do items[id] = { name = name, stack = stack or 20, vendor = 10, class = 7 } end
    return items
end

-- A small world for a test of some files of the AddOn: they are loaded with this AH there and nothing else happened yet,
-- so the test logs in, opens the AH (w.Fire("AUCTION_HOUSE_SHOW")) or sets what the files left out would have. The clock
-- starts at options.clock. options.ui: the frames of lib/ui_stubs.lua in place of the base ones
-- T.Into: the same in an environment whose files another loader loads after it
function T.Into(env, options)
    if options and options.ui then UI.Install(env) end
    env.clock = options and options.clock or 1795100000
    local w = World(env, options, true)
    w.t0 = env.clock
    return w
end

function T.With(files, options)
    local w
    local FM, env = H.LoadAddon(T.ADDON, files, function(env) w = T.Into(env, options) end)
    w.FM = FM
    return w
end

-- One world: the AddOn loaded as the client loads it and logged in, the AH still closed. options.geometry: its frames have
-- real places (lib/geometry.lua)
function T.New(options)
    local FM, env = H.LoadAddon(T.ADDON, {})
    UI.Install(env, { geometry = options and options.geometry })
    local w = World(env, options, options and options.strict) -- (strict: a Lua error of the AddOn ends the test, as in a small world)
    w.FM = FM
    local o, C, Fire, Safe, ITEMS = w.o, w.client, w.Fire, w.Safe, w.items

    ------------------------------------------------------------ the AddOn, loaded as the client loads it

    for _, file in ipairs(AHW.FILES) do
        local chunk = assert(loadfile(T.ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk(NAME, FM)
    end
    env.clock = FM.EPOCH + (o.minutes or 400000) * 60 + (o.second or 0)
    w.t0 = env.clock
    Fire("ADDON_LOADED", NAME)
    Fire("PLAYER_LOGIN")
    w.Run(0.5)
    local r = FM.R()
    r.names = r.names or {}
    for id, item in pairs(T.ITEMS) do r.names[tostring(id)] = item.name end
    for id, item in pairs(o.items) do r.names[tostring(id)] = item.name end
    r.last = r.last or { t = env.clock - 300, fp = {}, source = "fm" }
    if o.settings then
        local settings = FM.GetSettings()
        for k, v in pairs(o.settings) do settings[k] = v end
    end

    -- The AH opens (again): Blizzard's window, then the client's event
    function w.Open(page)
        if not env.AuctionHouseFrame then AHW.Frame(env) else env.AuctionHouseFrame:Show() end
        w.open, w.visits = true, (w.visits or 0) + 1
        C.owned = { rows = {}, full = false }
        Fire("AUCTION_HOUSE_SHOW")
        w.Run(0.3)
        if page then w.Page(page) end
    end
    function w.Close()
        w.open = false
        if env.AuctionHouseFrame then env.AuctionHouseFrame:Hide() end
        Fire("AUCTION_HOUSE_CLOSED")
        w.Run(0.3)
    end
    -- One of our three pages in front: "buy", "sell", "auctions"
    function w.Page(id)
        Safe("AHTabSelect", FM.AHTabSelect, id)
        w.Run(0.2)
        return FM.AHPageShown and FM.AHPageShown()
    end

    -- the ban icons of the Cancelling tab's rows, as they are made
    w.icons = {}
    local makeIcon = FM.AuctionsCreateRowButton
    if makeIcon then
        FM.AuctionsCreateRowButton = function(b)
            local icon = makeIcon(b)
            w.icons[#w.icons + 1] = icon
            return icon
        end
    end
    return w
end

return T
