local _, FM = ...

-- The saved data of this realm and faction (FM.R): the realm's name and key, and the stray buckets folded into its own

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber

-- The player's faction ("Alliance"), "?" while it cannot be read
local function Faction()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if FM.IsSecret(faction) or type(faction) ~= "string" or faction == "" then return "?" end
    return faction
end

-- A saved data key "Realm-Faction" split in its realm and faction (the faction is after the last "-")
local function SplitKey(key)
    if type(key) ~= "string" then return nil, nil end
    return key:match("^(.*)%-([^%-]*)$")
end

-- A realm part that is no realm: an empty name (client 1.60.1.71037 on, before 1.30.2) or "?" (none at all)
local function StrayRealm(realm)
    return realm == nil or realm == "" or realm == "?"
end

-- The server part of a player GUID ("Player-6842-00CB83C3" -> "6842")
local function ServerOf(guid)
    return type(guid) == "string" and guid:match("^Player%-(%d+)%-") or nil
end

-- Whether a saved character was seen after the one kept so far (the newest wins; the same time: the smaller realm, so
-- the choice does not hang on the order pairs() gives)
local function SeenLater(seen, realm, keptSeen, keptRealm)
    if not keptRealm then return true end
    if seen ~= keptSeen then return seen > keptSeen end
    return realm < keptRealm
end

-- The realm's name, the first part of the saved data's key (FRV-92). Since the client 1.60.1.71037 (2026-11-20)
-- GetRealmName() returns "" on Forever (that build's Blizzard Lua stopped comparing realm names), so every bucket
-- saved since is keyed "Server <id>". The realm is the saved one whose characters (charInfo) hold this character's
-- GUID, else one of the same server (the GUID's second part; the most recently seen), and only then the name the
-- client gives (FRV-438: a client that names the realm again keeps writing into the bucket its characters are saved
-- in, nothing is renamed), else the only realm saved for this faction when nothing says it is another server (the GUID
-- cannot be read, or that realm's characters have no GUID saved), else "Server <id>" for a realm without saved data.
-- nil while neither the name nor the GUID can be read and the saved data does not decide it. The realm part is the
-- same for both factions, so a bucket of the other faction names the realm as well
function FM.RealmName()
    local name = GetRealmName and GetRealmName()
    if FM.IsSecret(name) or type(name) ~= "string" then name = "" end
    local guid = FM.PlayerGUID and FM.PlayerGUID()
    local server = ServerOf(guid)
    local faction = Faction()
    local own, ownSeen, sameServer, sameSeen, only, onlyHasGuids, several
    for key, r in pairs(FM.db and FM.db.realms or {}) do
        local realm, keyFaction = SplitKey(key)
        if not StrayRealm(realm) and type(r) == "table" then
            local hasGuids = false
            for _, info in pairs(type(r.charInfo) == "table" and r.charInfo or {}) do
                if type(info) == "table" and type(info.guid) == "string" then
                    hasGuids = true
                    local seen = tonumber(info.seen) or 0
                    if guid and info.guid == guid and SeenLater(seen, realm, ownSeen, own) then
                        own, ownSeen = realm, seen
                    end
                    if server and ServerOf(info.guid) == server and SeenLater(seen, realm, sameSeen, sameServer) then
                        sameServer, sameSeen = realm, seen
                    end
                end
            end
            if keyFaction == faction then
                if only and only ~= realm then several = true end
                if not only then only, onlyHasGuids = realm, hasGuids end
            end
        end
    end
    if own then return own end
    if sameServer then return sameServer end
    if name ~= "" then return name end
    -- its characters are on other servers: a character of a new realm does not write into it
    if only and not several and not (server and onlyHasGuids) then return only end
    return server and ("Server " .. server) or nil
end

function FM.RealmKey()
    return (FM.RealmName() or "?") .. "-" .. Faction()
end

-- The realm as the texts name it (FRV-427: /ffm status, /ffm chars, /ffm wipe, Settings > About): its key, "Realm-Alliance",
-- or "this realm (Alliance)" while the key holds no realm name, only the server's number ("Server 6842-Alliance") or
-- nothing yet ("?-Alliance"). The saved data's key stays as it is
function FM.RealmLabel(key)
    key = key or FM.realmKey
    local realm, faction = SplitKey(key)
    if not realm then return "?" end
    if StrayRealm(realm) or realm:match("^Server %d+$") then return "this realm (" .. faction .. ")" end
    return key
end

local REALM_TABLES = { "scans", "items", "names", "quality", "depth", "posts", "events", "invoices", "invSeen", "owned", "gold",
    "chars", "farm", "worth", "bank", "mailbox", "bags", "charInfo", "sent", "watchlist", "batches", "expected", "gather",
    "seeds" }

-- What a stray bucket must not hold to be dropped: market data and logs that nothing else can bring back
local STRAY_MARKET = { "items", "scans", "posts", "events", "eventsKept", "invoices", "owned", "sent", "mailed", "crafts", "buys",
    "deposits", "track", "depth", "mailSeen", "watchlist", "vendor", "gather", "seeds", "runs", "answered", "answeredMarks" }

local function HoldsMarketData(stray)
    for _, name in ipairs(STRAY_MARKET) do
        if type(stray[name]) == "table" and next(stray[name]) ~= nil then return true end
    end
    local snipe, farm = stray.snipe, stray.farm
    if type(snipe) == "table" and ((type(snipe.list) == "table" and next(snipe.list) ~= nil)
        or (type(snipe.saved) == "table" and next(snipe.saved) ~= nil)) then return true end
    if type(farm) == "table" and ((tonumber(farm.kills) or 0) > 0
        or (type(farm.mobs) == "table" and next(farm.mobs) ~= nil)) then return true end
    return false
end

-- Whether every character a stray bucket knows by GUID is the realm bucket's character of the same key: then the
-- sessions behind it were this realm's own (FRV-106)
local function SameCharacters(stray, r)
    local any = false
    for key, info in pairs(type(stray.charInfo) == "table" and stray.charInfo or {}) do
        if type(info) == "table" and type(info.guid) == "string" then
            local own = type(r.charInfo) == "table" and r.charInfo[key]
            if type(own) ~= "table" or own.guid ~= info.guid then return false end
            any = true
        end
    end
    return any
end

-- The logs of a realm bucket and the moment a line of each belongs to (an AH mail: when it was read, as the log is
-- written)
local STRAY_LOGS = {
    invoices = function(line)
        local f = FM.Split(line, ",")
        return FM.Unstamp(f[11]) or FM.Unstamp(f[1])
    end,
    posts = function(line) return FM.Unstamp(line:match("^(%w+),")) end,
    events = function(line) return FM.Unstamp(line:match("^(%w+),")) end,
    eventsKept = function(line) return FM.Unstamp(line:match("^(%w+),")) end, -- FRV-926 (core/Logs.lua)
    gold = function(line) return FM.Unstamp(line:match("^(%w+),")) end,
    buys = function(line) return tonumber(line:match("^(%d+),")) end,
    crafts = function(line) return tonumber(line:match("^(%d+),")) end,
    vendor = function(line) return tonumber(line:match("^(%d+),")) end, -- FRV-469 (scan/Vendor.lua)
    gather = function(line) return tonumber(line:match("^(%d+),")) end, -- FRV-524 (scan/GatherLog.lua)
    seeds = function(line) return tonumber(line:match("^%a,(%d+),")) end, -- FRV-526 (scan/SeedLog.lua)
    answered = function(line) return FM.Unstamp(line:match("^(%w+),")) end, -- FRV-1020 (scan/AnsweredLog.lua)
}

-- Tables by item of a stray bucket whose entries the realm takes where it has none
local STRAY_KEYED = { "deposits", "names", "quality", "depth", "watchlist", "answeredMarks" }

-- The logs of a stray bucket into the realm's, each line at its moment (a line the realm's log holds already is not
-- taken twice). Returns how many lines came over.
-- A realm whose AH mail log was mended already (FM.RepairMailLog, scan/Ledger.lua, runs once per bucket) is never
-- mended again, so the stray bucket's own mails from before 1.38 that were logged twice are paired by the same rule
-- before they join it, and R.mailSeen is made again from the joined log at the next look into the mailbox (the
-- stray's entries are keyed with the other player's name). FRV-114: with two characters the fold can come only in a
-- later session, once both are known in the realm's charInfo. A fold before the repair leaves both to the repair
local function MergeStrayLogs(r, stray)
    local moved = 0
    local mended = FM.MAIL_REPAIR ~= nil and type(r.mailRepair) == "number" and r.mailRepair >= FM.MAIL_REPAIR
    if mended and stray.mailRepair == nil and FM.PairMailTwins and type(stray.invoices) == "table" then
        FM.PairMailTwins(stray.invoices)
    end
    -- the same for the cancel lines of its sales and expiries (FM.RepairCancels, FRV-826)
    if FM.CANCELS_REPAIR and (tonumber(r.cancelsRepair) or 0) >= FM.CANCELS_REPAIR
        and (tonumber(stray.cancelsRepair) or 0) < FM.CANCELS_REPAIR and type(stray.events) == "table" then
        FM.MendCancels(stray.events)
    end
    for name, timeOf in pairs(STRAY_LOGS) do
        local from = type(stray[name]) == "table" and stray[name] or {}
        if #from > 0 then
            if type(r[name]) ~= "table" then r[name] = {} end
            local list, have, rows = r[name], {}, {}
            for i, line in ipairs(list) do
                have[line] = true
                rows[i] = { line = line, t = type(line) == "string" and timeOf(line) or 0, n = i }
            end
            for _, line in ipairs(from) do
                if type(line) == "string" and not have[line] then
                    rows[#rows + 1] = { line = line, t = timeOf(line) or 0, n = #rows + 1 }
                    moved = moved + 1
                end
            end
            table.sort(rows, function(a, b)
                if a.t ~= b.t then return a.t < b.t end
                return a.n < b.n
            end)
            for i, row in ipairs(rows) do list[i] = row.line end
        end
    end
    -- the mails those sessions logged stay known as logged (a mended realm: made again from the joined log); deposits,
    -- names, the items with full depth, the price watches (FRV-145) and the marks of items answered within minutes (FRV-1023)
    -- only where the realm has none
    if mended then
        if (type(stray.invoices) == "table" and #stray.invoices > 0) or (type(stray.mailSeen) == "table" and next(stray.mailSeen) ~= nil) then
            r.mailSeen = nil
        end
    elseif type(stray.mailSeen) == "table" then
        if type(r.mailSeen) ~= "table" then r.mailSeen = {} end
        for base, stamps in pairs(stray.mailSeen) do
            if type(stamps) == "string" then
                local known = r.mailSeen[base]
                r.mailSeen[base] = (type(known) == "string" and known ~= "") and (known .. "," .. stamps) or stamps
            end
        end
    end
    for _, name in ipairs(STRAY_KEYED) do
        if type(stray[name]) == "table" then
            if type(r[name]) ~= "table" then r[name] = {} end
            for key, value in pairs(stray[name]) do
                if r[name][key] == nil then r[name][key] = value end
            end
        end
    end
    -- the item searches of those sessions (items[key].s "s<t>,...;..." and .a "t|...", scan/Search.lua): a search
    -- record the realm lacks joins its item's at its time, the newer listing stays. An item with anything else (scan
    -- records) is not taken: it stays in the stray bucket
    for key, item in pairs(type(stray.items) == "table" and stray.items or {}) do
        local searches = type(item) == "table"
        for field in pairs(searches and item or {}) do
            if field ~= "s" and field ~= "a" then searches = false end
        end
        if searches then
            if type(r.items) ~= "table" then r.items = {} end
            local own = r.items[key]
            if type(own) ~= "table" then
                r.items[key] = item
            else
                if type(item.s) == "string" and item.s ~= "" then
                    local have, rows = {}, {}
                    local function Take(record)
                        if record ~= "" and not have[record] then
                            have[record] = true
                            rows[#rows + 1] = { record = record, t = FM.Dec(record:match("^s(%w+),")) or 0, n = #rows }
                        end
                    end
                    for _, record in ipairs(FM.Split(type(own.s) == "string" and own.s or "", ";")) do Take(record) end
                    for _, record in ipairs(FM.Split(item.s, ";")) do Take(record) end
                    table.sort(rows, function(a, b)
                        if a.t ~= b.t then return a.t < b.t end
                        return a.n < b.n
                    end)
                    local out = {}
                    for i, row in ipairs(rows) do out[i] = row.record end
                    own.s = table.concat(out, ";")
                end
                local theirs = type(item.a) == "string" and FM.Dec(item.a:match("^(%w+)|"))
                local ours = type(own.a) == "string" and FM.Dec(own.a:match("^(%w+)|")) or -1
                if theirs and theirs > ours then own.a = item.a end
            end
            stray.items[key] = nil
        end
    end
    -- a character's list of its auctions from those sessions: the realm's newer list of the same character replaces
    -- it, as the next visit to the AH would; where the realm has none, it comes over
    for char, list in pairs(type(stray.owned) == "table" and stray.owned or {}) do
        if type(r.owned) ~= "table" then r.owned = {} end
        local own = r.owned[char]
        local theirs = type(list) == "table" and tonumber(list.t) or 0
        if type(own) ~= "table" or (tonumber(own.t) or 0) < theirs then r.owned[char] = list end
        stray.owned[char] = nil
    end
    -- what came over is the realm's now
    for name in pairs(STRAY_LOGS) do stray[name] = nil end
    stray.mailSeen = nil
    for _, name in ipairs(STRAY_KEYED) do stray[name] = nil end
    return moved
end

-- Buckets an unreadable realm name made ("-Alliance", "?-Alliance"; FRV-92): the sessions behind them saw none of
-- the real data, so their per-character readings (bags, Profit readings with nothing held) are wrong; their gold
-- lines are real and join the realm's own bucket, the rest goes. One with market data: when its characters are this
-- realm's own (the same keys with the same GUIDs), its logs and item searches join the realm's too (FRV-106: the
-- sales, purchases, posts and crafts of those sessions were missing from the Profit tab; in the maintainer's data 69
-- sale mails worth 54g of the night of 2026-11-21), and it goes when nothing of market data is left in it; what the
-- realm cannot take (scan records, a sniper list, a farm log) stays there. Else it stays whole, and the chat says so
local function FoldStrayBuckets(r, faction)
    for _, realm in ipairs({ "", "?" }) do
        local key = realm .. "-" .. faction
        local stray = FM.db.realms[key]
        if type(stray) == "table" and stray ~= r then
            if not HoldsMarketData(stray) then
                for _, line in ipairs(type(stray.gold) == "table" and stray.gold or {}) do r.gold[#r.gold + 1] = line end
                FM.db.realms[key] = nil
            elseif SameCharacters(stray, r) then
                local moved = MergeStrayLogs(r, stray)
                local rest = HoldsMarketData(stray)
                if not rest then FM.db.realms[key] = nil end
                if moved > 0 or not rest then
                    FM.Print("Folded the saved data under \"" .. key .. "\" into " .. FM.realmKey .. ": lines of its logs (AH mail, posts, purchases, crafts, gold) moved over:", tostring(moved))
                end
                if rest then
                    FM.PrintError("Failed to fold the rest of the saved data under \"" .. key .. "\" into " .. FM.realmKey
                        .. ": it holds scan data. It stays saved apart, nothing is lost.")
                end
            else
                FM.PrintError("Failed to fold the saved data under \"" .. key .. "\" into " .. FM.realmKey
                    .. ": it holds market data. It stays saved apart, nothing is lost.")
            end
        end
    end
end

-- Data of the current realm and faction (the AH is per realm and faction). Kept for the session once the realm is
-- known; while it is not (FM.RealmName nil), each call looks again. In code that works at a neutral Auction House
-- (FM.houseScope, core/House.lua) the view of that house: its own market data, everything else your faction's
local function HomeR()
    if FM.realm then return FM.realm end
    if not FM.db then return nil end
    local key = FM.RealmKey()
    local r = FM.db.realms[key]
    if type(r) ~= "table" then
        r = {}
        FM.db.realms[key] = r
    end
    for _, name in pairs(REALM_TABLES) do
        if type(r[name]) ~= "table" then r[name] = {} end
    end
    r.lastReplicateT = r.lastReplicateT or 0
    -- the FRV-54 test's purchase event lines (1.25 to 1.29): the test is over, they go
    if not FM.SavedDataNewer() then r.ahev = nil end
    FM.realmKey = key
    local realm, faction = SplitKey(key)
    if StrayRealm(realm) then return r end -- not known yet: the next call looks again
    FM.realm = r
    -- data a newer build saved is neither folded, migrated nor repaired (FRV-437: FM.DB_VERSION). A bucket no build has
    -- marked yet (keyVersion, the key migration's mark, every build writes it) is one this session made (a new realm
    -- or faction, /ffm wipe confirm): it holds only this build's data and gets its marks as on any data, each repair
    -- finding nothing to mend, so the newer build does not repair it again after an update (review round 1 of PR 173)
    local newer = FM.SavedDataNewer()
    if not newer then FoldStrayBuckets(r, faction) end
    if not newer or r.keyVersion == nil then
        if FM.MigrateRealm then FM.MigrateRealm(r) end
        -- the one-time repairs, each once per bucket: the AH mail first, the purchase log is mended from it (FRV-113: a
        -- mail logged twice gave the purchase repair a copy), the craft log's material cost from the mended purchase log
        if FM.RepairMailLog then FM.RepairMailLog(r) end -- AH mails logged twice go once (FRV-106, scan/Ledger.lua)
        if FM.RepairBuys then FM.RepairBuys(r) end -- the purchase log mended once from your AH mail (FRV-102, FRV-113, trade/PurchaseMail.lua)
        if FM.RepairCrafts then FM.RepairCrafts(r) end -- the craft log's material cost worked out again (FRV-112, trade/Crafts.lua)
        if FM.RepairPool then FM.RepairPool(r) end -- looted units in your pools cost nothing, sold ones leave the out book (FRV-395, FRV-929, trade/Pool.lua)
        if FM.RepairVariants then FM.RepairVariants(r) end -- the random suffix marks an empty name set go (FRV-138, core/Store.lua)
        if FM.RepairItemSearches then FM.RepairItemSearches(r) end -- item searches' last auctions in one unit (FRV-276, scan/Search.lua)
        if FM.RepairFarmSkins then FM.RepairFarmSkins(r) end -- the farm log's false skins go (FRV-295, scan/FarmLog.lua)
        if FM.RepairVendorSales then FM.RepairVendorSales(r) end -- sales to a vendor logged twice go (FRV-508, scan/Vendor.lua)
        -- sales and expiries logged as cancels, before what is read from those lines (FRV-826, scan/Ledger.lua)
        if FM.RepairCancels then FM.RepairCancels(r) end
        -- your batches per item filled once from the logs, after the repairs of the AH mail and the cancels, once more
        -- from the mended cancels, and once more without the sales no mail came of (FRV-442, FRV-826, FRV-1157,
        -- trade/Listings.lua)
        if FM.FillOwnBatches then FM.FillOwnBatches(r) end
        -- the Profit tab's readings left out because a fall with a sale's mail in it could not heal, judged again after
        -- the log repairs (FRV-468, scan/Worth.lua)
        if FM.RepairHeldMarks then FM.RepairHeldMarks(r) end
        -- frozen picks whose target was over what their plan makes (FRV-890, trade/picks/Frozen.lua)
        if FM.RepairFrozenTargets then FM.RepairFrozenTargets(r) end
    end
    if FM.PruneHiddenPicks then FM.PruneHiddenPicks(r) end -- picks whose hide time is over (FRV-193, FRV-627, trade/PickState.lua)
    return r
end

function FM.R()
    local r = HomeR()
    if FM.houseScope and r then return FM.HouseView(r) end
    return r
end

---------------------------------------------------------------- your own newest snapshot

-- R.last is the newest prices: your scan's or the Data Feed's, or for the session a stand-in made of the Market Data's
-- (source "pack", scan/MarketData.lua, FRV-817), which keeps yours in its field own. What must be yours asks here: the scan
-- the next one is compared with, the listings your auctions stand among, what the price watches check. nil without one
function FM.OwnLast(r)
    local last = type(r) == "table" and r.last
    if type(last) == "table" and last.source == "pack" then last = last.own end
    return type(last) == "table" and last or nil
end

-- Whether an entry of a snapshot's gear tells "of the ..." variants of an item: bonus IDs, of gear that was not checked and
-- found without variants (as FM.IsVariant, trade/Variants.lua)
local function TellsVariants(key, entry)
    if type(entry) ~= "string" or not (FM.HasVariants(key) or FM.SuffixUnknown and FM.SuffixUnknown(key)) then return false end
    for variant in entry:gmatch("([%d:]*)=") do
        if FM.GearBonusKey(variant) ~= "" then return true end
    end
    return false
end

-- The snapshot an item's gear listings are read from: of, else the newest prices, but behind a stand-in your own for an item
-- that both list and yours tells "of the ..." variants of, since a pack does not say which variant a price is of. Second
-- value then: its time, older than the newest prices'
function FM.GearLast(key, of)
    local last = of or FM.R().last
    local own = not of and type(last) == "table" and last.source == "pack" and last.own
    if own and type(own.gear) == "table" and type(own.fp) == "table" and own.fp[key] and last.fp[key] and TellsVariants(key, own.gear[key]) then
        return own, own.t
    end
    return last
end

FM.STAND_IN_AGE = 12 * 3600 -- the Market Data's prices stand in for a snapshot this much older than they are

-- A snapshot of yours that came in: the newest prices from now on, or behind a stand-in that much newer than it
function FM.KeepLast(r, last)
    local now = r.last
    if type(now) == "table" and now.source == "pack" and now.t - last.t >= FM.STAND_IN_AGE then
        now.own = last
    else
        r.last = last
    end
end
