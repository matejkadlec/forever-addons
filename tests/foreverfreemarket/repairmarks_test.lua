-- ForeverFreeMarket: the one-time repairs and migrations of the saved data against a newer build's data (FRV-437). A player
-- can go back to an older release (CurseForge offers every file); its repairs must not run again on data a newer build
-- repaired, and not write their lower number over the newer one. Rules:
--   * each repair marks a realm bucket it has done with its number and leaves a bucket at that number or above alone
--     (>=; until 1.118 only exactly its own number): the item key migration (keyVersion), the AH mail log
--     (mailRepair), the purchase log (buysRepair), the craft log (craftsRepair), the pools (poolRepair), the random
--     suffix marks (variantsRepair), the item searches (itemSearchRepair), the farm log (farm.skinRepair), the fill
--     of your batches per item (batchesFill, FRV-442), the guard's marks of the Profit tab's readings (heldRepair,
--     FRV-468), the vendor log's sales logged twice (vendorRepair, FRV-508) and the sales and expiries logged as cancels
--     (cancelsRepair, FRV-826), the targets of frozen picks over what their plan makes (targetsRepair, FRV-890)
--   * a mark that is not a number counts as not done, as before
--   * ForeverMarketDB.version is FM.DB_VERSION: a build that loads a higher one runs no repair, migration or cleanup of
--     old data (the conversions of the settings, the stray buckets' fold, the key migration, the repairs), keeps the
--     higher version and says so once per session; data at its own version or below (or without a number) gets this
--     build's version and its repairs as before

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Search.lua",
    "scan/Ledger.lua", "scan/Worth.lua", "scan/FarmLog.lua", "scan/Vendor.lua", "trade/Sources.lua", "trade/Crafts.lua",
    "trade/Cost.lua", "trade/Pool.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua",
    "trade/Basis.lua", "trade/Performance.lua" }
local NOW = 1800000000
local REALM = "TestRealm-Alliance" -- the stubs' realm and faction
local QUIVER = "264043" -- Craftsman's Writ: Heavy Quiver, sold by the auction (an item search's rows of several)
local NEWER = "Failed to check the saved data: it was saved by a newer version of Forever Free Market. Update the AddOn; "
    .. "until then nothing is repaired or converted."

-- The thirteen marks: where each is saved and the build's number of it
local MARKS = {
    { name = "the item key migration", field = "keyVersion", mark = "KEY_VERSION" },
    { name = "the AH mail repair", field = "mailRepair", mark = "MAIL_REPAIR" },
    { name = "the purchase repair", field = "buysRepair", mark = "BUYS_REPAIR" },
    { name = "the craft repair", field = "craftsRepair", mark = "CRAFTS_REPAIR" },
    { name = "the pool repair", field = "poolRepair", mark = "POOL_REPAIR" },
    { name = "the variants repair", field = "variantsRepair", mark = "VARIANTS_REPAIR" },
    { name = "the item search repair", field = "itemSearchRepair", mark = "ITEM_SEARCH_REPAIR" },
    { name = "the farm log repair", field = "skinRepair", mark = "SKIN_REPAIR", farm = true },
    { name = "the own batches fill", field = "batchesFill", mark = "BATCHES_FILL" },
    { name = "the repair of the Profit tab's marks", field = "heldRepair", mark = "HELD_REPAIR" },
    { name = "the vendor log repair", field = "vendorRepair", mark = "VENDOR_REPAIR" },
    { name = "the repair of the cancels", field = "cancelsRepair", mark = "CANCELS_REPAIR" },
    { name = "the repair of the frozen picks' targets", field = "targetsRepair", mark = "TARGETS_REPAIR" },
}

local function SetMark(r, m, value)
    if m.farm then r.farm[m.field] = value else r[m.field] = value end
end

local function GetMark(r, m)
    if m.farm then return r.farm[m.field] end
    return r[m.field]
end

local function Copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = Copy(v) end
    return out
end

-- Whether two values differ anywhere
local function Differs(a, b)
    return not pcall(H.same, a, b, "bucket")
end

-- A session (a /reload) on the saved data db: the AddOn loaded fresh, its saved data initialized, the realm bucket read
local function Session(db)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = NOW
    env.ForeverMarketDB = db
    FM.InitializeSavedData()
    FM.dataVersion = 0 -- scan/Snapshot.lua starts it in the game
    return FM, env, FM.R()
end

-- A bucket that holds what each repair would change, saved by a first session (every mark at this build's number, so
-- nothing of it was repaired yet): returns the saved data and its bucket
local function Saved()
    local db = {}
    local FM, _, r = Session(db)
    local B = FM.Enc
    -- the key migration folds a key with a random suffix ID into the item ID
    r.items["2589:1"] = { d = "b" .. B(1000) .. ",64,5" }
    r.names["2589:1"] = "Linen Cloth"
    -- the variants repair drops every v = 1
    r.items["4234"] = { v = 1 }
    -- the item search repair multiplies a grouped row's buyout by its count (the row of 5 at 43s 99c)
    local stamp = B(399000)
    r.items[QUIVER] = { s = "s" .. stamp .. ",i,1,3," .. B(880) .. ":5/" .. B(4400) .. ":1",
        a = stamp .. "|1|" .. B(101) .. ":5:" .. B(4399) .. ":" .. B(7200) .. ":ab" }
    -- the mail repair makes R.mailSeen again from the log
    r.mailSeen = { ["Ada|seller|Cloak||1|1|1"] = FM.Stamp(NOW - 60) }
    -- the purchase repair works the log out again from the AH mail
    r.buys = { (NOW - 3600) .. ",2318,5,500,Ada" }
    -- the pool repair sets a looted part's cost to 0
    r.pool = { Ada = { t = NOW - 86400, at = NOW - 60, items = { ["2318"] = "12|2880|l:" .. (NOW - 86400) .. ":12:2880" },
        wait = {}, out = {}, crafts = {} } }
    -- the farm log repair clears every mob's skins
    r.farm.mobs = { ["1"] = { k = 2, l = 2, s = 2, sk = { ["2318"] = 2 } } }
    -- the own batches fill records a closed 8h post of a day ago (the oldest event two days ago, its list read since)
    r.events[#r.events + 1] = FM.Stamp(NOW - 2 * 86400) .. ",Ada,ocancel,9999,1,1,x1,"
    -- the repair of the cancels makes that line the sale the AH told of in the same minute
    r.events[#r.events + 1] = FM.Stamp(NOW - 2 * 86400) .. ",Ada,nsold,Thing,x1,5"
    r.posts[#r.posts + 1] = FM.Stamp(NOW - 86400) .. ",Ada,2318,5,64,2,i,"
    r.owned.Ada = { t = NOW - 60, list = "", v = 2 }
    -- the repair of the marks counts a rise back to the level before a fall no sale explains: 10s, 1s, 10s again
    -- (marked "x" until 1.132)
    r.worth.Ada = { FM.Stamp(NOW - 7200) .. ",1," .. B(1000) .. ",hc4," .. B(1000) .. ",",
        FM.Stamp(NOW - 5400) .. ",1," .. B(100) .. ",hc4," .. B(100) .. ",",
        FM.Stamp(NOW - 3600) .. ",1," .. B(1000) .. ",hc4," .. B(1000) .. ",,x" }
    -- the vendor log repair drops two sales read again a minute later
    r.vendor = { (NOW - 120) .. ",s,4304,1,300,Ada", (NOW - 120) .. ",s,2589,1,10,Ada", (NOW - 60) .. ",s,4304,1,300,Ada",
        (NOW - 60) .. ",s,2589,1,10,Ada" }
    -- the repair of the frozen picks' targets sets one of 54 with the materials of 19
    r.frozenPicks = { Ada = { ["2318"] = { pos = 1, at = NOW, pick = { key = "2318", kind = "craft", frozen = true, target = 54,
        made = 19, base = 0, amount = 19, since = NOW - 600 } } } }
    for _, m in ipairs(MARKS) do
        H.eq(GetMark(r, m), FM[m.mark], m.name .. ": a new bucket is marked at this build's number")
    end
    return db, db.realms[REALM], FM
end

H.test("repair marks: a bucket marked at this build's numbers loads unchanged (nothing to repair)", function()
    local db, r = Saved()
    local before = Copy(r)
    local _, _, again = Session(db)
    H.same(again, before, "bucket")
end)

-- Acceptance 1: each of the thirteen one above this build's number: no repair runs, no line changes, the higher mark stays.
-- Without the mark the same bucket is repaired, so the data is one the repair would change
H.test("repair marks: one above this build's number runs no repair and changes nothing, for each of the thirteen", function()
    for _, m in ipairs(MARKS) do
        local db, r, FM = Saved()
        local above = FM[m.mark] + 1
        SetMark(r, m, above)
        local before = Copy(r)
        local _, _, again = Session(db)
        H.same(again, before, m.name .. ", bucket")
        H.eq(GetMark(again, m), above, m.name .. ": the higher mark stays")
        -- the control: the same data without the mark is repaired at the next load
        db, r = Saved()
        SetMark(r, m, nil)
        before = Copy(r)
        _, _, again = Session(db)
        H.eq(Differs(again, before), true, m.name .. ": without its mark the bucket is repaired")
        H.eq(GetMark(again, m), FM[m.mark], m.name .. ": and marked")
    end
end)

H.test("repair marks: every mark above at once: nothing changes; a mark that is not a number is no mark", function()
    local db, r, FM = Saved()
    for _, m in ipairs(MARKS) do SetMark(r, m, FM[m.mark] + 1) end
    local before = Copy(r)
    local _, _, again = Session(db)
    H.same(again, before, "bucket")
    -- the text "9" is no number: the variants repair runs and writes its number
    db, r = Saved()
    r.variantsRepair = "9"
    local _, _, mended = Session(db)
    H.eq(mended.items["4234"].v, nil, "v = 1 dropped")
    H.eq(mended.variantsRepair, FM.VARIANTS_REPAIR, "marked")
end)

-- Acceptance 3: data a newer build saved (a higher ForeverMarketDB.version) gets no repair, migration or cleanup, keeps
-- its version, and the chat says so once per session
H.test("repair marks: a higher saved version runs no repair or migration and says so once", function()
    local db, r, FM = Saved()
    H.eq(db.version, FM.DB_VERSION, "a new file gets this build's version")
    db.version = FM.DB_VERSION + 1
    -- every repair but the key migration would run (a bucket a build saved always holds keyVersion)
    for _, m in ipairs(MARKS) do
        if m.field ~= "keyVersion" then SetMark(r, m, nil) end
    end
    r.watch = { [QUIVER] = "f" } -- the items with full depth of before 1.80 would move to R.depth
    r.inv = { x = 1 } -- the counts of FRV-85 would go
    r.ahev = { "x" } -- the purchase event lines of FRV-54 would go
    db.settings.tableTab = "vendor" -- the Vendor tab of before 1.89 would open as Flip
    db.realms["-Alliance"] = { gold = { "x" } } -- a stray bucket whose gold lines would join the realm's
    local before, beforeStray = Copy(r), Copy(db.realms["-Alliance"])
    local FM2, env, again = Session(db)
    H.eq(FM2.SavedDataNewer(), true, "newer data")
    H.same(again, before, "bucket")
    H.same(db.realms["-Alliance"], beforeStray, "the stray bucket stays where it is")
    H.eq(db.settings.tableTab, "vendor", "the saved tab is not converted")
    H.eq(db.version, FM.DB_VERSION + 1, "the higher version stays")
    -- the settings this build reads are still filled in
    H.eq(type(db.settings.tableFilters), "table", "the filter sets are there")
    -- one line, after the login lines
    H.eq(#env.printed, 0, "nothing at once")
    env.FlushTimers()
    local said = 0
    for _, line in ipairs(env.printed) do
        if line:find(NEWER, 1, true) then said = said + 1 end
    end
    H.eq(said, 1, "the chat line")
    H.eq(env.printed[1]:find("|cFFFF0000Failed to check", 1, true) ~= nil, true, "an error line, in red")
    -- the saved data read again in the same session: no second line
    FM2.InitializeSavedData()
    env.FlushTimers()
    H.eq(#env.printed, 1, "once per session")
end)

-- Review round 1 of PR 173: a bucket this build makes on newer data (a new realm or faction, or what /ffm wipe confirm
-- leaves: charInfo and the settings, no mark) holds only this build's data. It gets this build's marks as any new
-- bucket does, or the newer build would repair it from scratch after the update; stray buckets still stay apart
H.test("repair marks: a bucket made on newer data gets this build's marks, nothing is folded into it", function()
    for _, case in ipairs({ "a new realm", "after /ffm wipe confirm" }) do
        local db = { version = 99, settings = {}, realms = { ["-Alliance"] = { gold = { "x" } } } }
        if case ~= "a new realm" then db.realms[REALM] = { charInfo = { Ada = { guid = "G-Ada" } } } end
        local FM, _, r = Session(db)
        H.eq(FM.SavedDataNewer(), true, case .. ": newer data")
        for _, m in ipairs(MARKS) do
            H.eq(GetMark(r, m), FM[m.mark], case .. ": " .. m.name .. " marked")
        end
        H.same(db.realms["-Alliance"], { gold = { "x" } }, case .. ": the stray bucket stays where it is")
        H.eq(db.version, 99, case .. ": the higher version stays")
        if case ~= "a new realm" then H.same(r.charInfo, { Ada = { guid = "G-Ada" } }, case .. ": charInfo stays") end
    end
end)

-- Acceptance 2: data at this build's version, below it or without a number gets this build's version and is repaired
-- as before
H.test("repair marks: a saved version at this build's, below it or not a number: repaired as before", function()
    for _, version in ipairs({ "same", 0, "x", false }) do
        local db, r, FM = Saved()
        db.version = version == "same" and FM.DB_VERSION or (version or nil)
        SetMark(r, MARKS[6], nil) -- the variants repair would run
        local FM2, env, again = Session(db)
        H.eq(FM2.SavedDataNewer(), false, tostring(version) .. ": not newer")
        H.eq(db.version, FM.DB_VERSION, tostring(version) .. ": this build's version")
        H.eq(again.items["4234"].v, nil, tostring(version) .. ": repaired")
        env.FlushTimers()
        H.eq(#env.printed, 0, tostring(version) .. ": no line")
    end
end)
