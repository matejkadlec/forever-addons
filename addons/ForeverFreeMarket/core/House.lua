local _, FM = ...

-- Which Auction House is open (FRV-896). Your faction's houses share one market; the neutral ones (Booty Bay, Gadgetzan,
-- Everlook) share another, which both factions use. What is read at a neutral house is that market's and goes into a
-- bucket of its own, ForeverMarketDB.realms["<realm>-Neutral"]: until 1.222 it was saved as your faction's.
--
-- The marketplace stays your faction's everywhere: FM.R() is its bucket. Only what works at the open house asks for that
-- house's: FM.HouseR() (what is listed there, your auctions there) or a piece of code run by FM.InHouse, FM.AtHouse or
-- FM.KeepHouse, in which FM.R() itself is the open house's. At your faction's house all of them are plain FM.R().
--   * the neutral bucket holds HOUSE_TABLES: the scans, records and snapshot, the searches, your posts, auctions and
--     their events there. All else (names, characters, gold, mail, purchases, settings, the server's 15 minutes) is
--     read from and written into your faction's
--   * the live answers (FM.live, livePartial, liveVariant, liveMin) are the open house's too: a neutral house starts with
--     none, your faction's wait in FM.homeLive for the marketplace (FM.HomeLive) and are back when the house closes
-- The house is told by the auctioneer's NPC ID, else by the map: no function of the client names it
-- (docs/forever-api-notes.md, Auction House). What neither tells is your faction's, as before.

local type = type
local pairs = pairs
local pcall = pcall
local error = error
local tonumber = tonumber
local tostring = tostring
local setmetatable = setmetatable

local NEUTRAL = "Neutral"
FM.NEUTRAL_HOUSE = NEUTRAL

-- The auctioneers seen in the neutral towns (ForeverArtisan's Trade Contacts of the maintainer)
local NEUTRAL_NPCS = { [15677] = true, [9858] = true, [15681] = true, -- Booty Bay: Graves, Kresky, O'reely
    [8661] = true } -- Gadgetzan: Beardo
-- The zones whose only Auction House is a neutral one, for an auctioneer not in that list
local NEUTRAL_MAPS = { [1434] = "Booty Bay", [1446] = "Gadgetzan", [1452] = "Everlook" }

-- What is one house's own; tables but for the last two (trade/Listings.lua: the marks of R.batches)
local HOUSE_TABLES = { items = true, last = true, scans = true, gearDays = true, depth = true, owned = true, scanLog = true,
    posts = true, events = true, eventsKept = true, batches = true, batchesFill = true, batchesFrom = true }
local ALWAYS = { "items", "scans", "depth", "owned", "posts", "events", "batches" } -- as FM.R makes a bucket's tables

local LIVE = { "live", "livePartial", "liveVariant", "liveMin" }

---------------------------------------------------------------- the neutral bucket

local views = setmetatable({}, { __mode = "k" }) -- your faction's bucket -> its view of the neutral house

-- The key of the neutral bucket, nil while the realm is not known (FM.realm, core/Realm.lua)
function FM.NeutralKey()
    local realm = FM.realm and type(FM.realmKey) == "string" and FM.realmKey:match("^(.*)%-[^%-]*$")
    return realm and (realm .. "-" .. NEUTRAL) or nil
end

-- The saved neutral bucket, nil while nothing was read at a neutral house
function FM.NeutralBucket()
    local key = FM.NeutralKey()
    local r = key and FM.db and type(FM.db.realms) == "table" and FM.db.realms[key]
    return type(r) == "table" and r or nil
end

-- r (your faction's bucket) with the neutral house's tables in place of its own. While the realm is not known the
-- neutral part lasts the session, as your faction's does then
local function View(r)
    local key = FM.NeutralKey()
    local bucket = FM.NeutralBucket()
    local v = views[r]
    if v and v.key == key and (v.bucket == bucket or not key) then return v.view end
    if not bucket then
        bucket = {}
        if key then FM.db.realms[key] = bucket end
    end
    for _, name in pairs(ALWAYS) do
        if type(bucket[name]) ~= "table" then bucket[name] = {} end
    end
    local view = setmetatable({}, {
        __index = function(_, name)
            if HOUSE_TABLES[name] then return bucket[name] end
            return r[name]
        end,
        __newindex = function(_, name, value)
            if HOUSE_TABLES[name] then bucket[name] = value else r[name] = value end
        end,
    })
    views[r] = { key = key, bucket = bucket, view = view }
    return view
end
FM.HouseView = View

---------------------------------------------------------------- code that works at a house

-- FM.openHouse: the open Auction House, nil for your faction's (or none), else FM.NEUTRAL_HOUSE
-- FM.houseScope: the house whose bucket FM.R() is right now, nil for your faction's

local function Back(was, ok, ...)
    FM.houseScope = was
    if not ok then error((...), 0) end
    return ...
end

-- fn(...) with FM.R() as the bucket of a house (nil: your faction's); what it returns
function FM.InHouse(house, fn, ...)
    local was = FM.houseScope
    if was == house then return fn(...) end
    FM.houseScope = house
    return Back(was, pcall(fn, ...))
end

-- fn as a function that runs in the house open when it is called (an event's handler)
function FM.AtHouse(fn)
    return function(...) return FM.InHouse(FM.openHouse, fn, ...) end
end

-- fn as a function that later runs in the house of the code that hands it on (a timer's next step: the save of a scan
-- goes on after its house closed)
function FM.KeepHouse(fn)
    local house = FM.houseScope
    if not house then return fn end
    return function(...) return FM.InHouse(house, fn, ...) end
end

-- The bucket of the open house: what is listed there and your auctions there
function FM.HouseR()
    return FM.InHouse(FM.openHouse, FM.R)
end

-- The latest snapshot's gear listings of an item at the open house (FM.GearListings, core/Store.lua)
function FM.HouseListings(key, of)
    return FM.InHouse(FM.openHouse, FM.GearListings, key, of)
end

-- The snapshot those are of, for its time and source (FM.GearLast, core/Realm.lua)
function FM.HouseGear(key)
    return FM.InHouse(FM.openHouse, FM.GearLast, key)
end

-- The live answers of your faction's house ("live", "livePartial", "liveVariant" or "liveMin"), whatever house is open
function FM.HomeLive(name)
    return FM.homeLive and FM.homeLive[name] or FM[name]
end

-- The house one of your auctions is at, by its ID: the AH tells of a sale or an end anywhere. The one whose last list of
-- your auctions or posts hold it, else the open one
function FM.HouseOfAuction(aid)
    local bucket = aid ~= "" and FM.NeutralBucket()
    if not bucket then return FM.openHouse end
    local function Holds(r)
        local char = FM.PlayerName()
        local snap = type(r.owned) == "table" and r.owned[char]
        local list = type(snap) == "table" and type(snap.list) == "string" and snap.list or ""
        if ("," .. list):find("," .. aid .. ":", 1, true) then return true end
        local posts = type(r.posts) == "table" and r.posts or {}
        for i = #posts, math.max(1, #posts - 200), -1 do
            local f = FM.Split(posts[i], ",")
            if f[2] == char and f[8] == aid then return true end
        end
        return false
    end
    if Holds(bucket) then return NEUTRAL end
    if FM.openHouse and Holds(FM.InHouse(nil, FM.R)) then return nil end
    return FM.openHouse
end

-- The ledgers of your auctions: r itself and, once you posted or listed at a neutral house, its posts, auctions and their
-- events with the rest of r. An AH mail does not say which house it is from: the mails (R.invoices, and the lines of
-- expired and cancelled ones in R.events) are in both, so a mail can count for a like auction at either house
local ledger
function FM.Ledgers(r)
    local bucket = FM.NeutralBucket()
    if not bucket or r ~= FM.realm then return { r } end
    local posts, owned = type(bucket.posts) == "table" and bucket.posts or {}, type(bucket.owned) == "table" and bucket.owned or {}
    if not posts[1] and next(owned) == nil then return { r } end
    if not (ledger and ledger.r == r and ledger.bucket == bucket) then
        ledger = { r = r, bucket = bucket }
        ledger.view = setmetatable({}, { __index = function(view, name)
            if name == "eventsKept" then return bucket.eventsKept end -- (its cancels; the mails are read with r)
            if name ~= "events" then return r[name] end
            local events = {} -- (built only for a reader that asks: most need the posts alone)
            for _, line in ipairs(type(r.events) == "table" and r.events or {}) do
                if line:find(",mexpired,", 1, true) or line:find(",mcancelled,", 1, true) then events[#events + 1] = line end
            end
            for _, line in ipairs(type(bucket.events) == "table" and bucket.events or {}) do events[#events + 1] = line end
            view.events = events
            return events
        end })
    end
    local view = ledger.view
    view.posts, view.owned, view.events = posts, owned, nil
    return { r, view }
end

-- Whether a line of a ledger is a character's of your faction's bucket: the neutral house's logs hold those of your other
-- faction's characters too, whose mail and gold are in the other bucket. A character forgotten since (FM.ForgetCharacter)
-- is told by its Profit history, which stays with its logs. Asked by a reader of all your characters
function FM.LedgerHas(which, char)
    if not (ledger and which == ledger.view) or char == FM.PlayerName() then return true end
    local info, worth = ledger.r.charInfo, ledger.r.worth
    return type(info) == "table" and info[char] ~= nil or type(worth) == "table" and worth[char] ~= nil
end

---------------------------------------------------------------- which house opens

-- What a function of the client says, nil for an error or a secret value
local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if not ok or FM.IsSecret(value) then return nil end
    return value
end

-- The house of the auctioneer you talk to and what told it: { npc, map, faction, house }. The faction the client gives the
-- auctioneer decides nothing: what it says at your faction's house was not seen in game yet
local function Look()
    local seen = {}
    local guid = Ask(UnitGUID, "npc")
    seen.npc = type(guid) == "string" and tonumber(guid:match("^Creature%-.*%-(%d+)%-%x+$")) or nil
    local faction = Ask(UnitFactionGroup, "npc")
    seen.faction = type(faction) == "string" and faction or nil
    local map = C_Map and Ask(C_Map.GetBestMapForUnit, "player")
    seen.map = type(map) == "number" and map or nil
    local neutral = seen.npc ~= nil and NEUTRAL_NPCS[seen.npc] == true
    -- the map, or the zone around a town that has a map of its own
    local id = seen.map
    for _ = 1, 3 do
        if not id then break end
        if NEUTRAL_MAPS[id] then
            seen.town, neutral = NEUTRAL_MAPS[id], true
            break
        end
        local info = Ask(C_Map.GetMapInfo, id)
        id = type(info) == "table" and type(info.parentMapID) == "number" and info.parentMapID > 0 and info.parentMapID or nil
    end
    seen.house = neutral and NEUTRAL or nil
    return seen
end

local function Open(house)
    if house == FM.openHouse then return end
    if house then
        FM.homeLive = {}
        for _, name in pairs(LIVE) do FM.homeLive[name], FM[name] = FM[name], {} end
    elseif FM.homeLive then
        for _, name in pairs(LIVE) do FM[name] = FM.homeLive[name] end
        FM.homeLive = nil
    end
    FM.openHouse = house
end

-- The Auction House opens: before every other file's handler, so all of them read the right house (this file loads first)
function FM.EnterHouse()
    FM.houseSeen = Look()
    Open(FM.houseSeen.house)
end
FM.On("AUCTION_HOUSE_SHOW", FM.EnterHouse)

-- It closed: called by ForeverFreeMarket.lua after every other file's handler, which still end the visit's work there
function FM.LeaveHouse()
    if not FM.openHouse then return end
    Open(nil)
    if FM.RefreshTable then FM.RefreshTable() end -- the marketplace no longer says that another house is open
end

---------------------------------------------------------------- texts

-- "Neutral Auction House", nil at your faction's
function FM.HouseText()
    return FM.openHouse and "Neutral Auction House" or nil
end

-- Your faction as the texts name its market: "Alliance"
function FM.HomeFaction()
    return type(FM.realmKey) == "string" and FM.realmKey:match("%-([^%-]*)$") or "your faction"
end

-- /ffm status: the Auction House opened last in this session and what the client said of it, nil without one
function FM.HouseStatus()
    local seen = FM.houseSeen
    if not seen then return nil end
    return (seen.house and "neutral" .. (seen.town and (" (" .. seen.town .. ")") or "") or FM.HomeFaction())
        .. "  (auctioneer " .. tostring(seen.npc or "?") .. ", map " .. tostring(seen.map or "?") .. ", faction "
        .. tostring(seen.faction or "none") .. ")"
end
