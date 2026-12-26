local _, FM = ...

-- The shared channel's protocol (FRV-819, designed in FRV-804): how a message is written and read, the queue with its
-- two budgets, and what is taken from a sender. Plain Lua: no frame and no client call, the caller gives the time and the
-- game's answers (share/Share.lua), so tests/foreverfreemarket/share_test.lua runs all of it.
--
-- A message is printable text of at most 255 bytes and stands on its own (none needs another one to be read):
--   "1h6842A:1.235.0?"
--    1       the protocol version, one character of DIGITS
--    h       the kind of record, one character (P.KINDS)
--    6842A   the auction house: the realm number of the sender's GUID and the faction, A or H
--    :       then the record, as its kind writes it
-- A message of a version above VERSION or under LOWEST, of an unknown kind or of another auction house is dropped and
-- counted, never an error. LOWEST goes up when a change of the format must cut off the copies that are too old.
-- A new kind is an entry of P.KINDS (name, Read), what a receiver does with it an entry of TAKE in share/Share.lua, and
-- the disclosure texts say what it holds (addons/ForeverFreeMarket/AGENTS.md, Shared channel)

local type = type
local pairs = pairs
local setmetatable = setmetatable
local math_floor = math.floor
local math_max = math.max
local math_min = math.min

local P = {}
FM.ShareProtocol = P

P.VERSION = 1 -- what this copy writes
P.LOWEST = 1 -- the lowest version it still reads
P.MAX_BYTES = 255 -- the game's limit for one AddOn message

-- The sender's own budget: at most one message in OWN_GAP seconds. The game's allowance is 10 at once, then 1 a second
-- for each prefix (warcraft.wiki.gg, and Blizzard_CooldownBroadcaster/MessageQueue.lua uses the same numbers)
P.OWN_GAP = 2
-- The house's budget: every copy counts what it heard on the channel in the last HOUSE_WINDOW seconds and holds its own
-- messages back at HOUSE_BUDGET (6,000 a day)
P.HOUSE_WINDOW = 600
P.HOUSE_BUDGET = 42
-- After an answer that is no success the next try waits BACKOFF_FIRST seconds, twice as long each time up to BACKOFF_MAX
P.BACKOFF_FIRST = 30
P.BACKOFF_MAX = 600
-- So many refusals in a row that are no throttle (no such channel, an account that may not send) hold the queue until the
-- channel is joined again
P.MAX_REFUSALS = 5
-- More messages than this never wait
P.QUEUE_MAX = 500
-- What is read from one sender: SENDER_BURST messages at once, then SENDER_RATE a second, the pace OWN_GAP sends at
P.SENDER_BURST = 10
P.SENDER_RATE = 0.5

local BUCKET = 10 -- seconds one count of the house's window stands for

---------------------------------------------------------------- the kinds and the envelope

local DIGITS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

-- The kinds of record: name = as /ffm share prints it, Read(body) = the record, nil when it is malformed
P.KINDS = {}

-- The hello: the AddOn's version, with "?" when the sender has just joined and asks for the others' version
P.KINDS.h = { name = "hello", Read = function(body)
    local version, asks = body:match("^(%d+%.%d+%.%d+)(%??)$")
    if not version or #version > 15 then return nil end
    return { version = version, asks = asks == "?" }
end }

-- The body of a hello, nil for a version that is no "1.2.3"
function P.Hello(version, asks)
    if type(version) ~= "string" or not version:match("^%d+%.%d+%.%d+$") then return nil end
    return version .. (asks and "?" or "")
end

-- The tag of the auction house ("6842A"), nil while the GUID or the faction cannot be read
function P.HouseTag(guid, faction)
    local realm = type(guid) == "string" and guid:match("^Player%-(%d+)%-")
    local letter = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
    return realm and letter and (realm .. letter) or nil
end

-- A message as it is sent; nil when it is not printable or too long, or without a tag or a body
function P.Write(kind, tag, body)
    if not (P.KINDS[kind] and tag and type(body) == "string") then return nil end
    local text = DIGITS:sub(P.VERSION + 1, P.VERSION + 1) .. kind .. tag .. ":" .. body
    if #text > P.MAX_BYTES or text:find("[^\32-\126]") then return nil end
    return text
end

-- Read a message for the auction house of tag: { kind, record }, or nil and why it is dropped: "malformed", "version"
-- (another protocol version), "kind" (unknown here) or "house" (another auction house). The version is read first: the
-- rest of a newer message may look different
function P.Read(text, tag)
    if type(text) ~= "string" or #text > P.MAX_BYTES or text:find("[^\32-\126]") then return nil, "malformed" end
    local first = text:match("^%w")
    if not first then return nil, "malformed" end
    local version = DIGITS:find(first, 1, true) - 1
    if version > P.VERSION or version < P.LOWEST then return nil, "version" end
    local kind, house, body = text:match("^%w(%w)(%d+[AH]):(.*)$")
    if not kind then return nil, "malformed" end
    if not P.KINDS[kind] then return nil, "kind" end
    if house ~= tag then return nil, "house" end
    local record = P.KINDS[kind].Read(body)
    if not record then return nil, "malformed" end
    return { kind = kind, record = record }
end

---------------------------------------------------------------- the queue and its budgets

local Queue = {}
Queue.__index = Queue

-- waiting: { kind, text, key } in their order; held: why nothing goes out until Release ("lockdown", "refused");
-- notBefore: the earliest time of the next message; heard, own: messages by BUCKET seconds
function P.NewQueue()
    return setmetatable({ waiting = {}, notBefore = 0, refusals = 0, heard = {}, own = {}, sent = {}, lost = 0 }, Queue)
end

local function Count(buckets, bucket)
    buckets[bucket] = (buckets[bucket] or 0) + 1
end

-- The messages of the last HOUSE_WINDOW seconds, and when the oldest of them no longer count
local function Sum(buckets, now)
    local sum, oldest = 0, nil
    for bucket, n in pairs(buckets) do
        if (bucket + 1) * BUCKET + P.HOUSE_WINDOW <= now then
            buckets[bucket] = nil
        else
            sum = sum + n
            oldest = math_min(oldest or bucket, bucket)
        end
    end
    return sum, oldest and (oldest + 1) * BUCKET + P.HOUSE_WINDOW
end

-- A message was heard on the channel, whoever sent it (your own come back too)
function Queue:Heard(now)
    Count(self.heard, math_floor(now / BUCKET))
end

-- The messages on the channel in the last HOUSE_WINDOW seconds, and when the oldest leave the count. Your own are in what
-- was heard; should they not come back, they count all the same
function Queue:House(now)
    local heard, heardUntil = Sum(self.heard, now)
    local own, ownUntil = Sum(self.own, now)
    if own > heard then return own, ownUntil end
    return heard, heardUntil
end

-- True while under half of the house's budget is used: time for a message nobody needs
function Queue:Quiet(now)
    return self:House(now) * 2 < P.HOUSE_BUDGET
end

-- Add a message; one that waits under the same key is replaced where it stands. False when too many wait
function Queue:Push(kind, text, key)
    if not text then return false end
    if key then
        for _, item in pairs(self.waiting) do
            if item.key == key then
                item.kind, item.text = kind, text
                return true
            end
        end
    end
    if #self.waiting >= P.QUEUE_MAX then
        self.lost = self.lost + 1
        return false
    end
    self.waiting[#self.waiting + 1] = { kind = kind, text = text, key = key }
    return true
end

-- The message that may go out now. Else nil, the seconds until the next look (nil: something else has to happen first)
-- and why: "empty", "lockdown", "refused", "throttle" (after an answer that was no success), "gap" or "house"
function Queue:Next(now)
    local item = self.waiting[1]
    if not item then return nil, nil, "empty" end
    if self.held then return nil, nil, self.held end
    if now < self.notBefore then return nil, self.notBefore - now, self.backoff and "throttle" or "gap" end
    local count, free = self:House(now)
    if count >= P.HOUSE_BUDGET then return nil, free - now, "house" end
    return item
end

-- "hidden": the client gave no answer that can be read; it counts as taken, so nothing goes out twice
local TAKEN = { Success = true, hidden = true }
local THROTTLE = { AddonMessageThrottle = true, ChannelThrottle = true }

-- The game's answer to the first message of the queue, by the name of its Enum.SendAddonMessageResult
function Queue:Answer(now, result)
    self.last = result
    local item = self.waiting[1]
    if not item then return end
    if TAKEN[result] or result == "InvalidMessage" then
        table.remove(self.waiting, 1)
        self.notBefore, self.backoff, self.refusals = now + P.OWN_GAP, nil, 0
        if TAKEN[result] then
            self.sent[item.kind] = (self.sent[item.kind] or 0) + 1
            Count(self.own, math_floor(now / BUCKET))
        else
            self.lost = self.lost + 1 -- the game will never take this one
        end
        return
    end
    if result == "AddOnMessageLockdown" then
        self.held = "lockdown"
        return
    end
    if not THROTTLE[result] then
        self.refusals = self.refusals + 1
        if self.refusals >= P.MAX_REFUSALS then
            self.held = "refused"
            return
        end
    end
    self.backoff = self.backoff and math_min(self.backoff * 2, P.BACKOFF_MAX) or P.BACKOFF_FIRST
    self.notBefore = now + self.backoff
end

function Queue:Hold(why)
    self.held = why
end

-- What held the queue is over (only: only that reason). A throttle's wait goes on
function Queue:Release(only)
    if not self.held or (only and self.held ~= only) then return end
    self.held = nil
    self.refusals = 0
end

-- Nothing waits any more; the budgets and the counts stay
function Queue:Clear()
    self.waiting = {}
end

---------------------------------------------------------------- the senders

local Senders = {}
Senders.__index = Senders

-- Who was heard, by name, in memory for the session only: never saved and never shown
function P.NewSenders()
    return setmetatable({ list = {}, count = 0 }, Senders)
end

-- The sender's entry when a message of it is read now, nil when it sends more than a copy of the AddOn ever does
function Senders:Allow(name, now)
    local entry = self.list[name]
    if not entry then
        entry = { left = P.SENDER_BURST, at = now }
        self.list[name] = entry
        self.count = self.count + 1
    end
    entry.left = math_min(P.SENDER_BURST, entry.left + math_max(0, now - entry.at) * P.SENDER_RATE)
    entry.at = now
    if entry.left < 1 then return nil end
    entry.left = entry.left - 1
    return entry
end
