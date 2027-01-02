local _, FM = ...

-- The saved data of every realm and faction (FRV-881): what the login does with those you are not logged in on, and what
-- Settings > About and /ffm wipe delete.
--   * A bucket was only cleaned when you logged in there: one you no longer play kept its per-scan records for good. After
--     the login's own sweep (FM.SweepItems, core/Store.lua) the same rules now run on every other bucket whose newest
--     per-scan record is older than LIMITS.detailHours: its items and depth flags are then what a visit at the same time
--     would leave. Its logs, characters, settings and marks stay as they are
--   * Deleting: the market data and the logs of one bucket go, what is no market data (KEPT) stays. The logged-in one's is
--     /ffm wipe confirm, which takes what was read at the realm's neutral Auction House with it; another one's goes alone
-- Nothing of data a newer build saved is touched (FM.SavedDataNewer). Tests: otherrealms_test.lua

local type, pairs, ipairs, tonumber = type, pairs, ipairs, tonumber
local next = next
local math_floor, math_max = math.floor, math.max

local LOOK_COST = 2   -- what reading an item's newest record and folding an item count as in a slice (FM.Sliced: it looks
local FOLD_COST = 25  -- at the frame's clock every 100)

local function IsNeutral(key) return key:match("%-" .. FM.NEUTRAL_HOUSE .. "$") ~= nil end

---------------------------------------------------------------- the other realms' expired records

-- The faction buckets of a neutral one's realm, a faction's itself: whose price watches and sniper's list keep a depth flag
local function Homes(bucket)
    local realm = bucket.key:match("^(.*)%-" .. FM.NEUTRAL_HOUSE .. "$")
    if not realm then return { bucket.r } end
    local homes = {}
    for _, faction in ipairs({ "Alliance", "Horde" }) do
        local r = FM.db.realms[realm .. "-" .. faction]
        if type(r) == "table" then homes[#homes + 1] = r end
    end
    return homes
end

-- The items whose depth flag a visit would keep
local function Kept(bucket, cutoff)
    local keep = FM.DepthKept(bucket.r, cutoff)
    for _, home in ipairs(Homes(bucket)) do
        for _, key in ipairs(type(home.snipe) == "table" and type(home.snipe.list) == "table" and home.snipe.list or {}) do keep[key] = true end
        for key in pairs(type(home.watchlist) == "table" and home.watchlist or {}) do keep[key] = true end
    end
    return keep
end

-- Whether a bucket's keys are this build's: an older one's are changed at the visit first (FM.MigrateRealm). The neutral
-- buckets are younger than the last change and carry no mark
local function Current(bucket)
    if IsNeutral(bucket.key) then return true end
    return type(bucket.r.keyVersion) == "number" and bucket.r.keyVersion >= FM.KEY_VERSION
end

-- The other buckets' expired records folded; onDone(changed): the items and flags changed, nil when it did not run
function FM.SweepOthers(onDone)
    local function Done(changed)
        if onDone then onDone(changed) end
    end
    if not (FM.realm and FM.SavedBuckets) or FM.SavedDataNewer() then return Done(nil) end
    local _, others = FM.SavedBuckets()
    local nowMinutes = math_floor((FM.Now() - FM.EPOCH) / 60) -- one time for all of it
    local fresh = nowMinutes - FM.LIMITS.detailHours * 60
    local cutoff = nowMinutes - FM.LIMITS.searchDays * 1440
    local changed, at = 0, 0
    local bucket, r, keys, i, keep -- the one worked on; keep: nil while its newest record is looked for
    FM.Sliced(function()
        -- (deleted meanwhile: nothing more to do there)
        if bucket and FM.db.realms[bucket.key] ~= bucket.r then bucket = nil end
        if not bucket then
            at = at + 1
            bucket = others[at]
            if not bucket then return true end
            r = bucket.r
            if type(r.items) ~= "table" or not Current(bucket) then
                bucket = nil
                return false, 1
            end
            keys, i, keep = {}, 0, nil
            for key in pairs(r.items) do keys[#keys + 1] = key end
            return false, #keys
        end
        i = i + 1
        local key = keys[i]
        if not keep then
            if key then
                local item = r.items[key]
                local newest = type(item) == "table" and FM.NewestMinutes(item.d)
                if newest and newest >= fresh then bucket = nil end -- read lately: its own next visit does it
                return false, LOOK_COST
            end
            r.depth = type(r.depth) == "table" and r.depth or {} -- (as every visit makes it)
            keep, i = Kept(bucket, cutoff), 0
            for flagged in pairs(r.depth) do
                if r.items[flagged] == nil then keys[#keys + 1] = flagged end
            end
            return false, #keys
        end
        if not key then
            bucket = nil
            return false, 1
        end
        FM.AsBucket(bucket, function()
            if FM.SweepKey(r, key, nowMinutes, cutoff, keep, true) then changed = changed + 1 end
        end)
        return false, FOLD_COST
    end, function(err)
        if err and geterrorhandler then geterrorhandler()(err) end
        if changed > 0 then
            if FM.ForgetSavedBytes then FM.ForgetSavedBytes() end
            if FM.RefreshSettingsPanel then FM.RefreshSettingsPanel() end
        end
        Done(changed)
    end)
end

---------------------------------------------------------------- deleting

-- What is no market data stays. charInfo, which characters are this realm's: with GetRealmName() empty the realm is found by
-- them (FM.RealmName, FRV-92), so the key and the feed import stay the same. Their own settings, scopes and filters (FRV-228,
-- FRV-254, FRV-674), your price watches (FRV-145: the next check gives them prices again), your characters' Legacy perk
-- history (FRV-410), their reactions to vendors (FRV-409), their standings with the route factions (FRV-509) and when their
-- recipe cooldowns end (FRV-520)
local KEPT = { "charInfo", "settings", "settingsScope", "charFilters", "watchlist", "legacy", "vendorRep", "standings", "cooldowns" }
local IS_KEPT = { keyVersion = true }
for _, name in ipairs(KEPT) do IS_KEPT[name] = true end

-- What goes and what stays, as /ffm wipe and the question of Settings > About say it (FRV-427); realm: an entry of
-- FM.SavedRealms, nil: the logged-in one
function FM.WipeText(realm)
    if realm and realm.neutral then
        return "This deletes what was read at this realm's neutral Auction House: its market data and your own auctions there. Everything else stays."
    end
    local here = not realm or realm.here
    return "This deletes all data of this realm and faction: the market data" .. (here and " (also of the neutral Auction House)" or "")
        .. " and your own logs (posts, sales, purchases, crafts, gold), the Profit history, the cost of what you hold, your characters' saved bags, bank and mailbox, your set and frozen picks and the sniper's list. Your characters, settings, price watches, Legacy perks, reputation standings and recipe cooldowns stay."
end

local function WipedBucket(r)
    local new = {}
    for _, name in ipairs(KEPT) do new[name] = type(r) == "table" and r[name] or nil end
    new.charInfo = new.charInfo or {}
    return new
end

-- The size and the number of values are read again
local function Recount()
    if FM.ForgetSavedBytes then FM.ForgetSavedBytes() end
    if FM.CheckSaved then FM.CheckSaved() end
end

-- /ffm wipe confirm: the logged-in realm and faction, with its neutral Auction House (FRV-896)
function FM.WipeHere()
    local old, key = FM.R(), FM.realmKey
    local neutral = FM.NeutralKey()
    if neutral then FM.db.realms[neutral] = nil end
    FM.db.realms[key] = WipedBucket(old)
    FM.realm = nil
    FM.R()
    FM.ResetSignatures()
    FM.dataVersion = FM.dataVersion + 1
    FM.Print("All data of " .. FM.RealmLabel(key) .. " deleted.")
    Recount()
end

-- Deletes the data of one bucket (Settings > About); returns whether it did. A neutral one holds market data and your
-- auctions there only, so it goes whole
function FM.DeleteRealmData(key)
    if FM.SavedDataNewer() then
        FM.PrintError("Failed to delete the data: it was saved by a newer version of Forever Free Market. Update the AddOn first.")
        return false
    end
    local r = FM.db.realms[key]
    if type(r) ~= "table" or not FM.realm then
        FM.PrintError("Failed to delete the data: it is no longer saved, or your realm is not known yet.")
        return false
    end
    if FM.DataBusy() then
        FM.PrintError("Failed to delete the data: a scan or a computing is running. Try again when it is done.")
        return false
    end
    if key == FM.realmKey then
        FM.WipeHere()
        return true
    end
    local label = FM.SavedBucketLabel(key)
    FM.db.realms[key] = not IsNeutral(key) and WipedBucket(r) or nil
    if key == FM.NeutralKey() then
        FM.ResetSignatures()
        FM.dataVersion = FM.dataVersion + 1
    end
    FM.Print("All data of " .. label .. " deleted.")
    Recount()
    return true
end

---------------------------------------------------------------- the list of Settings > About

-- Whether a bucket holds anything deleting takes
local function HoldsData(r)
    for name, value in pairs(r) do
        if not IS_KEPT[name] and type(value) == "table" and next(value) ~= nil then return true end
    end
    return false
end

-- When a bucket was last written: its newest market data or the last time one of its characters was seen; 0: unknown
local function WrittenAt(bucket)
    local t = bucket.t
    for _, info in pairs(type(bucket.r.charInfo) == "table" and bucket.r.charInfo or {}) do
        t = math_max(t, type(info) == "table" and tonumber(info.seen) or 0)
    end
    return t
end

-- { key, label, t, here (the logged-in realm and faction), neutral, holds } of every realm and faction saved: yours first, then
-- the one written last
function FM.SavedRealms()
    local list = {}
    if not FM.SavedBuckets then return list end
    local here, others = FM.SavedBuckets()
    for _, buckets in ipairs({ here, others }) do
        for _, bucket in ipairs(buckets) do
            list[#list + 1] = { key = bucket.key, label = FM.SavedBucketLabel(bucket.key), t = WrittenAt(bucket),
                here = bucket.key == FM.realmKey, mine = buckets == here, neutral = IsNeutral(bucket.key), holds = HoldsData(bucket.r) }
        end
    end
    table.sort(list, function(a, b)
        if a.here ~= b.here then return a.here end
        if a.mine ~= b.mine then return a.mine end
        if a.t ~= b.t then return a.t > b.t end
        return a.key < b.key
    end)
    return list
end

-- A realm's line: its size (nil: not measured yet) and when it was last written
function FM.SavedRealmText(realm, size)
    local sums = size and size.realms[realm.key]
    return (sums and "about " .. FM.FormatBytes(sums.total) or "size not read yet") .. ", "
        .. (realm.here and "in use now" or realm.t > 0 and "last written " .. FM.FormatAge(FM.Now() - realm.t) .. " ago" or "never written")
end
