-- ForeverFreeMarket: gear variants of the latest snapshot (FRV-200). Rules:
--   * FM.GearVariant(link) is the part of an item link from itemContext on (itemContext:numBonusIDs[:bonusID...]:
--     numModifiers[:type:value...], trailing empty fields trimmed); "" for nil, a secret value, an empty name or a link
--     that does not parse. FM.GearLink builds the item string back, FM.GearBonusKey sorts the bonus IDs
--   * a snapshot counts each auction of someone else in its variant: r.last.gear[key] = "<variant>=<min>:<n>:<band>;..."
--     (the cheapest buyout, the auctions, the time left of the cheapest); a key whose only variant is "" has no entry,
--     FM.GearListings gives it the cheapest of its fingerprints not marked "@"
--   * your own auctions are in no variant: the ones the scan names as yours and the ones the best fit marks as yours
--   * only weapons and armor: the deep scan reads the link of a gear auction only, no other item costs a call
--   * a link without a name (the client has not loaded the item's data yet) or no link at all tells nothing (FRV-215):
--     the deep scan asks for those items' data and reads their links again before it saves, each auction then in the
--     variant its named link gives. An auction whose link still has no name after 8 seconds stays under "". The
--     attempt keeps the counts: unread at first and why, read again, still unread
--   * the walk is complete before that second reading: the Auction House closing during it ends the second reading,
--     not the scan. The snapshot is saved as a finished walk always was, the links not read again stay under ""
--   * r.last.gear goes with r.last: the next snapshot replaces it, a feed import without gear leaves none (FM.GearSnapshot nil; with gear:
--     gearfeed_test.lua, FRV-201)
-- The deep scan reads the list of the test Auction House (lib/test_ah.lua).

local H = require("harness")
local AH = require("test_ah")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua" }

local LINK_POWER = "|cff1eff00|Hitem:15638::::::::44:1485::1:1:12733:1:28:6061:::::|h[Formidable Shoulder Pads of Power]|h|r"
local LINK_GREAVES = "|cff1eff00|Hitem:7542::::::::44:1485:::1:12733::::::|h[Champion's Greaves of Power]|h|r"
local LINK_MODS = "|cff1eff00|Hitem:13128::::::::44:1485::1::1:28:5243:::::|h[High Bergg Helm]|h|r"

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    FM.R()
    FM.ItemStacks = function() return false end
    env.clock = FM.EPOCH + 1000 * 60
    return FM, env
end

-- One snapshot of auctions { key, buyout, variant, owner, band }, finished
local function Scan(FM, env, auctions)
    local snap = FM.NewSnapshot("fm")
    for _, a in ipairs(auctions) do
        FM.SnapshotAdd(snap, a[1], "", 1, a[2], a[4], a[5] or 2, a[3])
    end
    local done = false
    FM.FinalizeSnapshot(snap, function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the snapshot finished")
    return FM.R().last
end

H.test("gear variants: the variant of a link, field by field", function()
    local FM = Load()
    H.eq(FM.GearVariant(LINK_POWER), "1:1:12733:1:28:6061", "context, one bonus ID, one modifier")
    H.eq(FM.GearVariant(LINK_GREAVES), ":1:12733", "no context, one bonus ID, no modifier")
    H.eq(FM.GearVariant(LINK_MODS), "1::1:28:5243", "a context and a modifier, no bonus ID")
    H.eq(FM.GearVariant("|cffffffff|Hitem:2589::::::::44:1485:::::::::|h[Linen Cloth]|h|r"), "", "none of them")
    H.eq(FM.GearVariant("item:2589::::::::44"), "", "a short item string")
    H.eq(FM.GearVariant(nil), "", "no link")
    local nameless = "|cffffffff|Hitem:15638::::::::44:1485::1:1:12733:1:28:6061:::::|h[]|h|r"
    H.eq(FM.GearVariant(nameless), "", "an empty name")
    -- FRV-215: what such a link's fields say can be read for counting, and a link tells whether it has no name
    H.eq(FM.GearVariant(nameless, true), "1:1:12733:1:28:6061", "its fields, when asked for them")
    H.eq(FM.LinkNameless(nameless), true, "a link without a name")
    H.eq(FM.LinkNameless(LINK_POWER), false, "a link with one")
    H.eq(FM.LinkNameless(nil), false, "no link")
    H.eq(FM.GearVariant("no link at all"), "", "no item string")
    H.eq(FM.GearVariant("item:15638::::::::44:1485::1:2:12733"), "", "two bonus IDs announced, one there")
    H.eq(FM.GearVariant("item:15638::::::::44:1485::x:1:12733"), "", "a context that is no number")
    FM.IsSecret = function(value) return value == LINK_POWER end
    H.eq(FM.GearVariant(LINK_POWER), "", "a secret link")
end)

H.test("gear variants: the item string back, and the bonus key", function()
    local FM = Load()
    for _, variant in ipairs({ "1:1:12733:1:28:6061", ":1:12733", "1::1:28:5243", "", "3:2:12001:12733" }) do
        local link = FM.GearLink("15638", variant, 44)
        H.eq(FM.GearVariant(link), variant, "round trip of " .. variant)
        H.eq(FM.KeyFromLink(link), "15638", "the key of " .. link)
    end
    H.eq(FM.GearLink("15638", ":1:12733", 44), "item:15638::::::::44:::" .. ":1:12733", "the item string")
    H.eq(FM.GearBonusKey("1:2:12733:12001:1:28:6061"), "12001.12733", "sorted, context and modifiers left out")
    H.eq(FM.GearBonusKey(":1:12733"), "12733", "one bonus ID")
    H.eq(FM.GearBonusKey("1::1:28:5243"), "", "no bonus ID")
    H.eq(FM.GearBonusKey(""), "", "no variant")
end)

H.test("gear variants: each variant's cheapest buyout and its auctions in r.last.gear", function()
    local FM, env = Load()
    local A, B = "1:1:12733:1:28:6061", "1:1:12728:1:28:6061"
    local last = Scan(FM, env, {
        { "15638", 20000, A, nil, 3 }, { "15638", 10000, A, nil, 1 }, { "15638", 30000, B, nil, 2 },
        { "2589", 500 }, -- Linen Cloth: no gear, no variant
    })
    H.eq(FM.GearSnapshot(), last.t, "the snapshot holds gear variants")
    H.eq(last.gear["15638"], B .. "=" .. FM.Enc(30000) .. ":1:2;" .. A .. "=" .. FM.Enc(10000) .. ":2:1",
        "sorted by variant: B's 3g once, A's 1g twice (band of the cheapest)")
    H.eq(last.gear["2589"], nil, "no entry for an item that is no gear")
    local listings = FM.GearListings("15638")
    H.eq(#listings, 2, "two listings")
    H.same(listings[2], { variant = A, bonus = "12733", buyout = 10000, n = 2, band = 1 }, "variant A")
    H.same(listings[1], { variant = B, bonus = "12728", buyout = 30000, n = 1, band = 2 }, "variant B")
    H.eq(last.fp["15638"]:find("@", 1, true), nil, "the fingerprints are as before")
end)

H.test("gear variants: on a tie the longer time left, and a key with only \"\" has no entry", function()
    local FM, env = Load()
    local last = Scan(FM, env, {
        { "15638", 10000, ":1:12733", nil, 1 }, { "15638", 10000, ":1:12733", nil, 3 },
        { "7542", 9000, "", nil, 1 }, { "7542", 8000, "", nil, 0 }, { "7542", 8000, "", nil, 2 },
    })
    H.eq(last.gear["15638"], ":1:12733=" .. FM.Enc(10000) .. ":2:3", "the longer band of two at one price")
    H.eq(last.gear["7542"], nil, "only the plain item: no entry")
    H.same(FM.GearListings("7542"), { { variant = "", bonus = "", buyout = 8000, n = 3, band = 2 } },
        "from the fingerprints: the cheapest, the longer band on a tie, all three auctions")
    H.eq(FM.GearListings("9999"), nil, "an item not in the snapshot")
end)

H.test("gear variants: your own auctions are in no variant", function()
    local FM, env = Load()
    env.UnitNameUnmodified = function() return "Tester", "Surname" end
    -- one of yours that the best fit finds: 1 unit at 25000 (a running auction of yours)
    FM.BuildOwnPool = function() return { ["15638"] = { { units = { 25000 }, left = 1 } } } end
    local last = Scan(FM, env, {
        { "15638", 5000, ":1:12733", "Tester Surname" }, -- named as yours by the scan
        { "15638", 25000, ":1:12728" },                   -- yours by the best fit
        { "15638", 40000, ":1:12733" },
        { "15638", 41000, ":1:12728" },
    })
    H.eq(last.gear["15638"], ":1:12728=" .. FM.Enc(41000) .. ":1:2;:1:12733=" .. FM.Enc(40000) .. ":1:2",
        "only the auctions of others")
    -- a key whose auctions are all yours: nothing to list
    FM.BuildOwnPool = function() return {} end
    last = Scan(FM, env, { { "7542", 7000, "", "Tester Surname" } })
    H.eq(last.gear["7542"], nil, "no entry")
    H.eq(FM.GearListings("7542"), nil, "and no listing from its fingerprints (all marked @)")
end)

H.test("gear variants: the next snapshot replaces them, a feed import without gear leaves none", function()
    local FM, env = Load()
    Scan(FM, env, { { "15638", 10000, ":1:12733" }, { "15638", 20000, ":1:12728" } })
    H.eq(FM.R().last.gear["15638"] ~= nil, true, "the first snapshot has the item")
    env.clock = env.clock + 20 * 60
    local last = Scan(FM, env, { { "7542", 9000, ":1:12733" }, { "7542", 9500, "" } })
    H.eq(last.gear["15638"], nil, "gone with the snapshot it was in")
    H.eq(last.gear["7542"], "=" .. FM.Enc(9500) .. ":1:2;:1:12733=" .. FM.Enc(9000) .. ":1:2", "the new one's")
    -- a scan that read no gear variant at all, and the r.last of a feed without gear (an older feed or server)
    env.clock = env.clock + 20 * 60
    last = Scan(FM, env, { { "2589", 500 } })
    H.eq(last.gear, nil, "a scan without gear variants writes none")
    H.eq(FM.GearSnapshot(), nil, "no gear data yet")
    H.eq(FM.GearListings("7542"), nil, "and no listings")
    FM.R().last = { t = env.clock, fp = { ["7542"] = "?:1:" .. FM.Enc(100) .. ":2" }, source = "api" }
    H.eq(FM.GearSnapshot(), nil, "after a feed import without gear: no gear data yet")
end)

---------------------------------------------------------------- the deep scan reads the links of gear only

local DEEP_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "scan/AHTraffic.lua", "scan/DeepScan.lua" }

local LINEN = 2589
local DATA_SECONDS = 3 -- until an item's data is there, once the client was asked for it

-- A deep scan of the test Auction House. list = { { id, buyout, link = the link once the item's data is loaded, noLink = no
-- link at all until then (else one without a name), yours = one of your auctions }, ... }. loads[id] = true: that item's
-- data is not loaded yet; "never": it does not come either. Returns FM, env, the world
local function DeepScan(list, gear, loads, fullName)
    local items = { [15638] = { name = "Formidable Shoulder Pads", stack = 1, vendor = 100, class = 4 },
        [7542] = { name = "Champion's Greaves", stack = 1, vendor = 100, class = 4 } }
    local w = AH.With(DEEP_FILES, { replicates = true, items = items, itemData = DATA_SECONDS, frame = 0.1 })
    local FM, env = w.FM, w.env
    -- the character's first name and surname, as the full scan names the seller of your own auctions
    if fullName then env.UnitNameUnmodified = function() return fullName[1], fullName[2] end end
    FM.InitializeSavedData()
    FM.R()
    FM.ItemStacks = function() return false end
    FM.IsGear = function(key) return gear[key] == true end -- trade/sources/ reads the client
    FM.FeedAuctionator = function(_, done) done(0) end
    FM.UpdateAHButton = function() end
    env.debugprofilestop = function() return 0 end
    for id, how in pairs(loads or {}) do w.notLoaded[id] = how end
    for _, e in ipairs(list) do
        -- (name "": the list itself names none, so the check for random suffixes reads no link of its own)
        local listed = { name = "", link = e.link, noLink = e.noLink }
        local a = e.yours and w.MyAuction(e.id, e.buyout, 1) or w.OtherPosts(e.id, e.buyout, 1)
        a.listed = listed
    end
    return FM, env, w
end

-- The scan starts and its list is read once: it is saved then, or waits for the data of items it asked for
local function Walked(w)
    w.FM.ahOpen = true
    H.eq(w.FM.StartDeepScan(true), true, "the scan starts")
    local read = w.Until(function() return w.FM.deep.state == "idle" or #w.Calls("RequestLoadItemDataByID") > 0 end, 60)
    H.eq(read, true, "(the list is read)")
end

local function Saved(w)
    H.eq(w.Until(function() return w.FM.deep.state == "idle" end, 60), true, "(the scan is over)")
    return w.FM.R().last
end

-- The items whose links the client was asked for, in order
local function LinksRead(w)
    local ids = {}
    for i, c in ipairs(w.Calls("GetReplicateItemLink")) do
        ids[i] = select(17, w.env.C_AuctionHouse.GetReplicateItemInfo(c.args[1]))
    end
    return ids
end

local function LastAttempt(FM)
    local log = FM.R().scanLog
    return log[#log]
end

H.test("gear variants: the deep scan reads the link of each gear auction and of nothing else", function()
    local FM, _, w = DeepScan({
        { id = 15638, buyout = 20000, link = LINK_POWER },
        { id = 15638, buyout = 15000, link = LINK_POWER },
        { id = 15638, buyout = 30000, link = (LINK_POWER:gsub("12733", "12728")) },
        { id = 7542, buyout = 9000, link = LINK_GREAVES },
        { id = LINEN, buyout = 500 },
        { id = LINEN, buyout = 600 },
    }, { ["15638"] = true, ["7542"] = true })
    Walked(w)
    local last = Saved(w)
    H.eq(last and last.source, "fm", "the snapshot is saved")
    H.same(LinksRead(w), { 15638, 15638, 15638, 7542 }, "four gear auctions, four links, no link of Linen Cloth")
    H.eq(last.fp["2589"] ~= nil, true, "(Linen Cloth is in the snapshot)")
    H.eq(last.gear["15638"], "1:1:12728:1:28:6061=" .. FM.Enc(30000) .. ":1:2;1:1:12733:1:28:6061="
        .. FM.Enc(15000) .. ":2:2", "the shoulders' two variants")
    H.eq(last.gear["7542"], ":1:12733=" .. FM.Enc(9000) .. ":1:2", "one variant of the greaves is an entry too")
    H.eq(last.gear["2589"], nil, "Linen Cloth has none")
    local a = LastAttempt(FM)
    H.eq(a.links, 4, "the attempt counts the links read")
    H.eq(type(a.walk), "number", "and the walk's time")
    H.eq(FM.DescribeScanAttempt(a):find("read in ", 1, true) ~= nil, true, "/ffm scanlog shows it")
end)

H.test("gear variants: a gear link without a name is read again once the item's data is there (FRV-215)", function()
    local FM, _, w = DeepScan({
        { id = 15638, buyout = 20000, link = LINK_POWER },
        { id = 15638, buyout = 15000, link = LINK_POWER },
        { id = 15638, buyout = 30000, link = (LINK_POWER:gsub("12733", "12728")), noLink = true },
        { id = 7542, buyout = 9000, link = LINK_GREAVES }, -- its data was loaded: read at once
        { id = LINEN, buyout = 500 },
    }, { ["15638"] = true, ["7542"] = true }, { [15638] = true })
    Walked(w)
    H.eq(FM.R().last, nil, "not saved yet: three gear links wait for their item's data")
    w.Run(DATA_SECONDS - 0.5)
    H.eq(FM.R().last, nil, "still not, a moment before the answer")
    local asked = w.Calls("RequestLoadItemDataByID")
    H.same({ #asked, asked[1].args[1] }, { 1, 15638 }, "the item is asked for once, the loaded one not at all")
    w.Run(1)
    local last = FM.R().last
    H.eq(last and last.source, "fm", "the snapshot is saved once the answer is there")
    H.eq(last.gear["15638"], "1:1:12728:1:28:6061=" .. FM.Enc(30000) .. ":1:2;1:1:12733:1:28:6061="
        .. FM.Enc(15000) .. ":2:2", "each of the three auctions in the variant its named link gives")
    H.eq(last.gear["7542"], ":1:12733=" .. FM.Enc(9000) .. ":1:2", "the greaves as before")
    H.eq(#LinksRead(w), 4 + 3, "four gear links in the walk, three read again")
    local a = LastAttempt(FM)
    H.same({ a.links, a.unread, a.noname, a.nolink, a.bonus, a.again, a.same, a.still }, { 4, 3, 2, 1, 2, 3, 2, 0 },
        "the attempt: 4 links, 3 unread (2 without a name, 1 no link; 2 with bonus IDs already), 3 read again, 2 as before, 0 left")
    local line = FM.DescribeScanAttempt(a)
    H.eq(line:find("3 gear links unread at first (2 without a name, 1 no link; 2 of them with bonus IDs already)", 1, true) ~= nil,
        true, "/ffm scanlog says how many and why: " .. line)
    H.eq(line:find("3 read again after", 1, true) ~= nil and line:find("0 still unread", 1, true) ~= nil, true,
        "and what reading again brought")
end)

H.test("gear variants: a link that still has no name after 8 seconds leaves its auction under \"\" (FRV-215)", function()
    local FM, _, w = DeepScan({
        { id = 15638, buyout = 20000, link = LINK_POWER },
        { id = 7542, buyout = 9000, link = LINK_GREAVES },
        { id = 7542, buyout = 8000, link = LINK_GREAVES },
    }, { ["15638"] = true, ["7542"] = true }, { [15638] = true, [7542] = "never" }) -- the greaves' data never comes
    Walked(w)
    w.Run(4)
    H.eq(w.fired.ITEM_DATA_LOAD_RESULT, 1, "(the shoulders' data is there)")
    H.eq(FM.R().last, nil, "after 4 seconds it still waits for the greaves")
    w.Run(4.5)
    local last = FM.R().last
    H.eq(last and last.source, "fm", "after 8 seconds it saves what it has")
    H.eq(last.gear["15638"], "1:1:12733:1:28:6061=" .. FM.Enc(20000) .. ":1:2", "the shoulders in their variant")
    H.eq(last.gear["7542"], nil, "the greaves only under \"\": no entry")
    H.same(FM.GearListings("7542"), { { variant = "", bonus = "", buyout = 8000, n = 2, band = 2 } }, "both auctions, no variant known")
    local a = LastAttempt(FM)
    H.same({ a.unread, a.again, a.still }, { 3, 1, 2 }, "3 unread, 1 read again, 2 still unread")
    H.eq(a.rwait >= 8, true, "it waited the 8 seconds")
end)

H.test("gear variants: a scan with every gear link read waits for nothing, and yours stay in no variant (FRV-215)", function()
    local FM, _, w = DeepScan({
        { id = 15638, buyout = 20000, link = LINK_POWER },
        -- yours, named by the scan; its link has no name
        { id = 15638, buyout = 5000, link = (LINK_POWER:gsub("%[.-%]", "[]")), yours = true },
    }, { ["15638"] = true }, nil, { "Tester", "Surname" })
    H.eq(FM.IsOwnChar("Tester Surname"), true, "the scan's name of your auctions is known")
    Walked(w)
    H.eq((select(14, w.env.C_AuctionHouse.GetReplicateItemInfo(1))), "Tester Surname", "(the list names you)")
    local last = FM.R().last
    H.eq(last and last.source, "fm", "saved without waiting: your auction's link is not needed")
    H.eq(#w.Calls("RequestLoadItemDataByID"), 0, "(no item's data asked for)")
    H.eq(#LinksRead(w), 2, "two links read in the walk, none again")
    H.eq(last.gear["15638"], "1:1:12733:1:28:6061=" .. FM.Enc(20000) .. ":1:2", "the other one's variant only")
    local a = LastAttempt(FM)
    H.eq(a.unread, 0, "nothing to read again")
    H.eq(FM.DescribeScanAttempt(a):find("every gear link read", 1, true) ~= nil, true, "/ffm scanlog says so")
end)

H.test("gear variants: closing the AH while the links wait for their data still saves the scan (FRV-215)", function()
    local list = {
        { id = 15638, buyout = 20000, link = LINK_POWER },
        { id = 7542, buyout = 9000, link = LINK_GREAVES },
    }
    -- the close event itself, then a close only the wait's own tick notices
    for _, how in ipairs({ "event", "tick" }) do
        local FM, _, w = DeepScan(list, { ["15638"] = true, ["7542"] = true }, { [15638] = true })
        Walked(w)
        H.eq(FM.R().last, nil, how .. ": the scan waits for the shoulders' data")
        if how == "event" then
            w.Fire("AUCTION_HOUSE_CLOSED")
        else
            FM.ahOpen = false
        end
        w.Run(0.2)
        H.eq(w.fired.ITEM_DATA_LOAD_RESULT, nil, how .. ": (the data is not there yet)")
        local last = FM.R().last
        H.eq(last and last.source, "fm", how .. ": the walk was complete: the snapshot is saved")
        H.eq(FM.deep.state, "idle", how .. ": the scan is over")
        H.eq(last.gear["7542"], ":1:12733=" .. FM.Enc(9000) .. ":1:2", how .. ": the greaves' variant, read in the walk")
        H.eq(last.gear["15638"], nil, how .. ": the shoulders stay under \"\": no entry")
        H.same(FM.GearListings("15638"), { { variant = "", bonus = "", buyout = 20000, n = 1, band = 2 } },
            how .. ": their auction is in the snapshot, without a variant")
        local a = LastAttempt(FM)
        H.same({ a.out, a.unread, a.again, a.still }, { "ok", 1, 0, 1 }, how .. ": saved, 1 unread, none read again, 1 still unread")
        -- a late answer changes nothing
        w.Run(DATA_SECONDS + 1)
        H.eq(w.fired.ITEM_DATA_LOAD_RESULT, 1, how .. ": (the data came)")
        H.eq(FM.R().last, last, how .. ": the snapshot stays as it was saved")
        H.eq(last.gear["15638"], nil, how .. ": the shoulders still under \"\"")
    end
end)

H.test("gear variants: closing the AH during the walk itself still ends the scan unsaved (FRV-215)", function()
    local list = {}
    for i = 1, 4500 do list[i] = { id = LINEN, buyout = 500 + i } end
    local FM, env, w = DeepScan(list, {})
    -- without the client's clock the walk reads 2,000 auctions per frame: the AH closes after the first frame
    env.debugprofilestop = nil
    local after, read = env.C_Timer.After, nil
    env.C_Timer.After = function(delay, fn)
        after(delay, fn)
        if FM.deep.state == "walking" and FM.ahOpen then
            read = FM.deep.progress * 4500
            w.Fire("AUCTION_HOUSE_CLOSED")
        end
    end
    Walked(w)
    H.eq(read, 2000, "(closed after the first 2,000)")
    w.Run(5)
    H.eq(FM.R().last, nil, "no snapshot of a list read in part")
    H.eq(LastAttempt(FM).out, "closed", "the attempt says the AH closed")
end)

H.test("gear variants: Auctionator's full scan passes the variant of its entries' links", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "scan/Diff.lua", "scan/Snapshot.lua", "scan/Auctionator.lua" })
    FM.InitializeSavedData()
    FM.ItemStacks = function() return false end
    FM.IsGear = function(key) return key == "15638" end
    FM.deep = { state = "idle" } -- scan/DeepScan.lua's state
    env.clock = FM.EPOCH + 1000 * 60
    local listener
    env.Auctionator = {
        EventBus = { Register = function(_, l) listener = l end },
        IncrementalScan = { Events = { ScanStart = "IncStart", ScanComplete = "IncComplete", ScanFailed = "IncFailed" } },
        FullScan = { Events = { ScanStart = "FullScanStart", ScanComplete = "FullScanComplete", ScanFailed = "FullScanFailed" } },
    }
    H.eq(FM.HookAuctionator(), true, "hooked")
    local function Entry(id, buyout, link)
        local info = {}
        info[1], info[3], info[10], info[17] = "", 1, buyout, id
        return { replicateInfo = info, itemLink = link, timeLeft = 3 }
    end
    listener:ReceiveEvent("FullScanComplete", {
        Entry(15638, 12000, LINK_POWER), Entry(15638, 11000, nil), Entry(2589, 500, "|Hitem:2589::::::::44|h[Linen Cloth]|h"),
    })
    env.FlushTimers()
    local last = FM.R().last
    H.eq(last.source, "aucr", "saved as Auctionator's scan")
    H.eq(last.gear["15638"], "=" .. FM.Enc(11000) .. ":1:3;1:1:12733:1:28:6061=" .. FM.Enc(12000) .. ":1:3",
        "the link's variant, and \"\" for an entry without a link")
    H.eq(last.gear["2589"], nil, "no gear, no entry")
end)
