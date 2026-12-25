local _, ns = ...

-- 3. Shared between players: an object you placed or found in range goes out as a short AddOn message (Core.lua's
-- format: object, map, coordinates, placed or seen, age) to the other players who run the AddOn.
-- Route: a custom chat channel the AddOn joins by itself, C_ChatInfo.SendAddonMessage with the CHANNEL distribution;
-- while the channel is not joined, or with "Share with: My guild and group only" (FRV-591), which leaves the channel, the
-- guild and your party or raid instead. Reports are taken only from these routes, never from a whisper, and validated
-- (Core.lua), rate-limited per sender, held to a number of known objects per sender and merged with what is known.
-- The chat lockdown is checked before every send;
-- SendAddonMessage's own result tells whether the game took a message: only a message it took counts as sent, each
-- route for itself, so what could not go out (no channel yet, the lockdown, a refusal) goes out later (FRV-1013).
-- C_ChatInfo.AreOutgoingAddonChatMessagesRestricted() is only shown in /fcf debug: Blizzard reads it to load a
-- tournament realm feature (CooldownBroadcaster, sent through C_Commentator), so it is expected to be true on normal
-- realms and says nothing about C_ChatInfo.SendAddonMessage.
-- The channel never takes a number in front of the player's own channels (FRV-287):
-- - it is a temporary channel (JoinTemporaryChannel): the game leaves it at logout and never joins it again at the
--   next login before General, as it did with the permanent channel of the versions before 1.6.0
-- - it is joined only once the channel list was quiet for a while after entering the world, so the game's channels
--   and the player's own are in first, and the first free number after them is taken
-- - when it is in front of one of his channels anyway, it changes places with the free number after his last one
--   (C_ChatInfo.SwapChatChannelsByChannelIndex, the call of the chat settings' channel reorder), so none of his
--   channels changes its number; a move that does not take is tried at most 5 times, then the channel is left
-- - it is in no chat window: joined without one, taken out of a window that lists it, and every message and notice
--   of it dropped by a chat filter
-- Once per character, the permanent channel of an earlier version is moved behind his channels and left.

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local tostring = tostring
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort
local time = time

local IsSecret = ns.IsSecret
local PlainString = ns.PlainString
local Show = ns.ShowValue

local PREFIX = "ForeverCampFeat"
local CHANNEL_NAME = "ForeverCampFeatures"
local CHANNEL_LOWER = CHANNEL_NAME:lower()
-- The first check this long after entering the world (seconds), so the game's channels and the player's own are in
local JOIN_DELAY = 10
-- Join, move or repair only after the channel list was quiet this long (seconds); a change starts the wait over
local SETTLE = 5
-- Check again this soon after a join, a move or a leave of the AddOn's own (seconds)
local VERIFY = 2
-- Try to join (or leave) again this often while it fails (seconds), at most this many times each per session
-- and again after each change of the settings by the player
local JOIN_RETRY = 60
local MAX_JOIN_TRIES = 5
-- One entry is sent at most this often on one route (seconds): an object you stay in range of goes out again after it
local RESEND_INTERVAL = 300
-- A message the game refused is tried again after this long (seconds), not at each of the 4 checks a second
local REFUSED_RETRY = 15
-- The highest chat channel number
local MAX_CHANNELS = Constants and Constants.ChatFrameConstants and Constants.ChatFrameConstants.MaxChatChannels or 20
-- Version of the one-time repair of an earlier version's permanent channel, saved per character. 2: the mark waits
-- until the old channel is seen gone (review builds with 1 marked it before; a mark of 1 runs the repair once more,
-- which leaves and joins again a channel that is already the temporary one)
local CHANNEL_REPAIR = 2
-- The chat events of a channel's messages and notices, dropped for the AddOn's channel
local CHANNEL_EVENTS = { "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER",
    "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE" }

ns.SHARE_PREFIX = PREFIX
ns.SHARE_CHANNEL = CHANNEL_NAME

local stats = {
    sent = {},       -- distribution -> count
    results = {},    -- distribution -> last result name
    received = {},   -- distribution -> count
    invalid = 0,
    limited = 0,
    full = 0,        -- the sender has SENDER_LIMIT known objects already
    ignored = 0,     -- "Show objects others found" off, the object switched off, or not on a route reports are taken from
    lockdown = 0,    -- chat lockdown
    noRoute = 0,     -- no channel, no guild, no group (an entry counts once per RESEND_INTERVAL)
    joinTries = 0,
    leaveTries = 0
}
local senders = {}
-- What each entry was told as on each map, and the last try on each route: entry -> { [map] = { x, y, routes =
-- { [route] = { at (time()), took } } } }, for every entry shared since the login or /reload (weak keys: expired entries
-- leave it with the list); the route "NONE" is a try without any. A report names one map, so an object at a border you
-- are in range of from both sides goes out once for each (FRV-1009), also when you have changed the map before the
-- first one could be sent (FRV-1032)
local tries = setmetatable({}, { __mode = "k" })
local prefixResult
local lastInvalid
local joinScheduled = false
local joinResult
-- The game blocked one of the AddOn's calls (ADDON_ACTION_BLOCKED / FORBIDDEN): the function's name; joining stops
local blockedCall
-- Changes of the channel list seen (CHANNEL_UI_UPDATE, a channel notice): a check scheduled before one waits again
local channelChanges = 0
-- The last join has not been seen yet: when it still is not there at the next check, the next try waits
local freshJoin = false
-- Moves of the channel behind the player's channels tried since it was last behind them (or his own change)
local placeTries = 0
-- Why the channel is not joined or had to be left (a key of L), nil while nothing stands in the way
local channelProblem
-- The channel could not stay behind the player's channels: no join again until the player changes the settings
local placeFailed = false
-- A scheduled check found the channel list quiet once since login: before it, nothing is joined, moved or repaired
local settledOnce = false
-- Steps of the repair tried this session, and whether its chat line was printed
local repairTries = 0
local repairTold = false

-- The channel's number, 0 while not joined
local function ChannelID()
    if not GetChannelName then
        return 0
    end
    local id = GetChannelName(CHANNEL_NAME)
    if IsSecret(id) or type(id) ~= "number" then
        return 0
    end
    return id
end

-- The numbers of the other chat channels and the highest of them. GetChannelList gives number, name and disabled
-- for each channel; a zone channel the game keeps a number for counts while it is disabled
local function OtherChannels(ours)
    local numbers, last = {}, 0
    if not GetChannelList then
        return numbers, last
    end
    local list = { GetChannelList() }
    for i = 1, #list, 3 do
        local number = list[i]
        if not IsSecret(number) and type(number) == "number" and number > 0 and number ~= ours then
            numbers[number] = true
            if number > last then
                last = number
            end
        end
    end
    return numbers, last
end

-- General's number, nil when the client does not say
local function GeneralNumber()
    if not (C_ChatInfo and C_ChatInfo.GetGeneralChannelLocalID) then
        return nil
    end
    local ok, number = pcall(C_ChatInfo.GetGeneralChannelLocalID)
    if ok and not IsSecret(number) and type(number) == "number" then
        return number
    end
    return nil
end

-- True when the client can reorder chat channels
local function CanSwap()
    return C_ChatInfo ~= nil and C_ChatInfo.SwapChatChannelsByChannelIndex ~= nil
end

-- Swap the channels (or a channel and a free number) on two numbers
local function Swap(first, second)
    pcall(C_ChatInfo.SwapChatChannelsByChannelIndex, first, second)
end

-- Move what is on number "from" to number "to" one step at a time, like the chat settings' Move down: every
-- channel between them moves one number down
local function Bubble(from, to)
    for number = from, to - 1 do
        Swap(number, number + 1)
    end
end

-- True for the AddOn's channel name (any case); a secret name is never it
local function IsOurName(name)
    local plain = PlainString(name)
    return plain ~= nil and plain:lower() == CHANNEL_LOWER
end

-- Take the channel out of every chat window that lists it (the window's saved channels; the chat filter below
-- drops whatever reaches a window anyway). Nothing is written to the chat frames themselves
local function RemoveFromChatWindows()
    if not (GetChatWindowChannels and RemoveChatWindowChannel) then
        return
    end
    for window = 1, NUM_CHAT_WINDOWS or 10 do
        -- name, zone channel ID for each channel of the window
        local list = { GetChatWindowChannels(window) }
        for i = 1, #list, 2 do
            if IsOurName(list[i]) then
                pcall(RemoveChatWindowChannel, window, CHANNEL_NAME)
                break
            end
        end
    end
end

-- Chat filter: a message or notice of the AddOn's channel never prints ("5. ForeverCampFeatures" in channelString,
-- the name alone in channelName). The chat frame skips a filter while an argument is secret
local function ChatFilter(_, _, _, _, _, channelString, _, _, _, _, channelName)
    if IsOurName(channelName) then
        return true
    end
    local plain = PlainString(channelString)
    if plain and plain:lower():match("^%d+%. (.+)$") == CHANNEL_LOWER then
        return true
    end
    return false
end
ns.ShareChatFilter = ChatFilter

-- True when the settings share with every player who runs the AddOn, false with your guild and group only
local function ToEveryone()
    return ns.GetDB().shareWith ~= ns.SHARE_GUILD_AND_GROUP
end

-- True when the AddOn should be in the channel
local function WantsChannel()
    local db = ns.GetDB()
    return db.enabled and (db.share or db.showShared) and ToEveryone()
end

-- The name of an enum value (SendAddonMessage's result) for the debug lines
local function EnumName(enum, value)
    if IsSecret(value) then
        return "secret"
    end
    for name, enumValue in pairs(enum or {}) do
        if enumValue == value then
            return name
        end
    end
    return tostring(value)
end

-- True while the chat lockdown keeps AddOns from sending
local function InLockdown()
    if not C_ChatInfo.InChatMessagingLockdown then
        return false
    end
    local lockdown = C_ChatInfo.InChatMessagingLockdown()
    return IsSecret(lockdown) or lockdown == true
end

-- The repair's one chat line, once a session
local function TellRepair()
    if not repairTold then
        repairTold = true
        ns.Print(L.CHANNEL_MOVED)
    end
end

-- True when this character's channel repair is done: its mark at CHANNEL_REPAIR or above, compared with >= (root
-- AGENTS.md, Coding Rules), so an older release a player goes back to neither repairs again nor writes its lower
-- number over a newer release's mark
local function ChannelRepaired()
    local mark = ns.CharData().channelRepair
    return type(mark) == "number" and mark >= CHANNEL_REPAIR
end

-- Once per character: the permanent channel of a version before 1.6.0, which the game joined at every login before
-- General, goes behind the player's channels and is left for good. When it is already gone but left number 1 empty
-- with General on 2, every channel moves back one number. The repair is marked done only when a check finds the
-- old channel gone and nothing left to move, so a leave that does not take is never taken for the AddOn's own
-- channel. Returns "changed" when it changed the channel list, "stuck" when the old channel would not go after
-- MAX_JOIN_TRIES tries (nothing is joined then), nil when it is done
local function RepairOldChannel()
    if ChannelRepaired() then
        return nil
    end
    local char = ns.CharData()
    local id = ChannelID()
    local others, last = OtherChannels(id)
    if id > 0 then
        if repairTries >= MAX_JOIN_TRIES then
            channelProblem = "DEBUG_CHANNEL_OLD_STAYS"
            return "stuck"
        end
        repairTries = repairTries + 1
        if id < last and CanSwap() then
            Bubble(id, last)
            TellRepair()
        end
        pcall(LeaveChannelByName, CHANNEL_NAME)
        return "changed"
    end
    if not others[1] and last > 1 and CanSwap() and GeneralNumber() == 2 and repairTries < MAX_JOIN_TRIES then
        repairTries = repairTries + 1
        Bubble(1, last)
        TellRepair()
        return "changed"
    end
    char.channelRepair = CHANNEL_REPAIR
    return nil
end

-- Keep the channel behind the player's last channel. In front of one (a free number between his channels on
-- joining, or a channel the game joined later behind it) it changes places with the free number after his last
-- channel in one swap, so none of his channels changes its number. Returns false with the reason when the channel
-- cannot stay behind them (no reordering, no number left after them, or moves that do not take)
local function PlaceChannel(id)
    local _, last = OtherChannels(id)
    if id > last then
        -- behind them: the last move took, only moves that fail one after another count toward the limit
        placeTries = 0
        return true
    end
    if not CanSwap() or placeTries >= MAX_JOIN_TRIES then
        return false, "DEBUG_CHANNEL_NO_MOVE"
    end
    if last >= MAX_CHANNELS then
        return false, "DEBUG_CHANNEL_FULL"
    end
    placeTries = placeTries + 1
    Swap(id, last + 1)
    return true, nil, true
end

-- Join, leave, repair or move the channel to match the settings; returns the seconds until the next check, or nil
-- when none is needed. In combat nothing is tried. changedNow: the player just changed the settings, so the tries
-- start over (the limit stops retries of a join or a leave that does not take, never the player's own clicks; a
-- call the game blocked stays stopped). unsettled: the channel list changed since the check was scheduled, so a
-- join, a move or the repair waits for it to be quiet (leaving never waits)
function ns.UpdateChannel(changedNow, unsettled)
    if not (GetChannelName and LeaveChannelByName) then
        return nil
    end
    if changedNow then
        stats.joinTries = 0
        stats.leaveTries = 0
        placeFailed = false
        placeTries = 0
    end
    if InCombatLockdown() then
        return JOIN_RETRY
    end
    local id = ChannelID()
    local repaired = ChannelRepaired()
    if repaired and not WantsChannel() then
        channelProblem = nil
        freshJoin = false
        if id > 0 and stats.leaveTries < MAX_JOIN_TRIES then
            stats.leaveTries = stats.leaveTries + 1
            pcall(LeaveChannelByName, CHANNEL_NAME)
            return VERIFY
        end
        return nil
    end
    -- a join, a move or the repair waits until a scheduled check found the list quiet once since login, also when
    -- the player changes a setting in the first seconds, so his channels are in first
    if unsettled == false then
        settledOnce = true
    end
    if unsettled or not settledOnce then
        if id == 0 then
            channelProblem = "DEBUG_CHANNEL_SETTLING"
        end
        return SETTLE
    end
    if not repaired then
        local repair = RepairOldChannel()
        if repair == "changed" then
            return VERIFY
        elseif repair == "stuck" then
            return nil
        end
    end
    if not WantsChannel() then
        return nil
    end
    if id == 0 then
        if freshJoin then
            -- the join did not take: the next try waits
            freshJoin = false
            return JOIN_RETRY
        end
        if placeFailed or blockedCall or stats.joinTries >= MAX_JOIN_TRIES then
            return nil
        end
        -- never JoinPermanentChannel (nor JoinChannelByName, its name before 8.0): the game would join it again at
        -- the next login before General
        local join = JoinTemporaryChannel
        if not join then
            channelProblem = "DEBUG_CHANNEL_NO_TEMPORARY"
            return nil
        end
        local _, last = OtherChannels(0)
        if last >= MAX_CHANNELS then
            channelProblem = "DEBUG_CHANNEL_FULL"
            return nil
        end
        stats.joinTries = stats.joinTries + 1
        channelProblem = nil
        freshJoin = true
        -- the name alone, no chat window: the channel and its notices show nowhere
        local ok, result = pcall(join, CHANNEL_NAME)
        joinResult = ok and Show(result) or "error"
        return VERIFY
    end
    RemoveFromChatWindows()
    freshJoin = false
    local ok, problem, moved = PlaceChannel(id)
    if not ok then
        -- in front of the player's channels it would push them up a number: the guild and the group instead
        channelProblem = problem
        placeFailed = true
        pcall(LeaveChannelByName, CHANNEL_NAME)
        return nil
    end
    channelProblem = nil
    return moved and VERIFY or nil
end

-- Check the channel a while after entering the world, a change of the settings or of the channel list (delay, else
-- JOIN_DELAY), and again for as long as a check asks for it (after combat, while a join or a leave has not taken,
-- while the channel list keeps changing)
function ns.ScheduleChannel(delay)
    if joinScheduled then
        return
    end
    joinScheduled = true
    local changesBefore = channelChanges
    C_Timer.After(delay or JOIN_DELAY, function()
        joinScheduled = false
        local again = ns.UpdateChannel(false, channelChanges ~= changesBefore)
        if again then
            ns.ScheduleChannel(again)
        end
    end)
end

-- Send one message on one distribution and count the result; returns true when the game took it. Only an answer that
-- says otherwise is a refusal: one the client hides or does not give counts as taken, so nothing goes out twice
local function Send(text, distribution, target)
    local results = Enum and Enum.SendAddonMessageResult
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, text, distribution, target)
    local took = ok and (IsSecret(result) or result == nil or not results or result == results.Success)
    stats.sent[distribution] = (stats.sent[distribution] or 0) + (took and 1 or 0)
    stats.results[distribution] = ok and EnumName(results, result) or "error"
    return took
end

-- An entry's report on the map it is on now (tries), a new one when it has none there, with the entry's place
local function ReportOf(entry)
    tries[entry] = tries[entry] or {}
    local report = tries[entry][entry.map] or { routes = {} }
    report.x, report.y = entry.x, entry.y
    tries[entry][entry.map] = report
    return report
end

-- True when a report may go out on a route now: not tried on it yet, or refused there REFUSED_RETRY ago
local function IsDue(report, route, now)
    local last = report.routes[route]
    return not last or (not last.took and now - last.at >= REFUSED_RETRY)
end

-- True when a report has not reached the channel
local function IsWaiting(report)
    return not (report.routes.CHANNEL and report.routes.CHANNEL.took)
end

-- True when every report of the entry, on any map, reached all it is for: the channel, or with your guild and group only
-- each of the routes open now
local function HasArrived(entry, routes)
    for _, report in pairs(tries[entry]) do
        if ToEveryone() then
            if IsWaiting(report) then
                return false
            end
        else
            for _, route in ipairs(routes) do
                local last = report.routes[route.name]
                if not (last and last.took) then
                    return false
                end
            end
        end
    end
    return true
end

-- The routes open now: the channel, or without it the guild and your party or raid. With your guild and group only the
-- channel is none, also while the AddOn is still in it (it is left after a fight)
local function Routes()
    local id = ToEveryone() and ChannelID() or 0
    if id > 0 then
        return { { name = "CHANNEL", target = tostring(id) } }
    end
    local routes = {}
    if IsInGuild and IsInGuild() then
        routes[#routes + 1] = { name = "GUILD" }
    end
    if IsInRaid and IsInRaid() then
        routes[#routes + 1] = { name = "RAID" }
    elseif IsInGroup and IsInGroup() then
        routes[#routes + 1] = { name = "PARTY" }
    end
    return routes
end

-- True while the AddOn may send: it and "Share the camp features I place or find" are on
local function MaySend()
    local db = ns.GetDB()
    return db.enabled and db.share and C_ChatInfo ~= nil and C_ChatInfo.SendAddonMessage ~= nil
end

-- Send an entry's report on a map on every open route it is due on (IsDue), never once the entry's lifetime is over
local function SendReport(entry, map, report)
    local now = time()
    local age = now - entry.time
    if age >= ns.OBJECT_BY_KEY[entry.key].duration then
        return
    end
    local routes = Routes()
    if #routes == 0 then
        -- noted only for the count: a route that opens later is tried at once
        if IsDue(report, "NONE", now) then
            report.routes.NONE = { at = now, took = true }
            stats.noRoute = stats.noRoute + 1
        end
        return
    end
    local text
    for _, route in ipairs(routes) do
        if IsDue(report, route.name, now) then
            if InLockdown() then
                stats.lockdown = stats.lockdown + 1
                return
            end
            text = text or ns.EncodeReport({ key = entry.key, map = map, x = report.x, y = report.y,
                kind = entry.kind, age = age })
            local took = Send(text, route.name, route.target)
            report.routes[route.name] = { at = now, took = took }
            if took and HasArrived(entry, routes) then
                entry.toSend = nil
            end
        end
    end
end

-- Share one entry you placed or found in range: at most once per RESEND_INTERVAL on each route and map, and until the channel
-- took it SharePending tries again (without the channel: on every route it has not reached yet). isPlacement: your new
-- placement goes out at once, also in the entry of your earlier one
function ns.ShareEntry(entry, isPlacement)
    if isPlacement then
        -- a new object: nothing of the earlier one goes out any more
        tries[entry] = nil
    end
    if not MaySend() then
        return
    end
    local now = time()
    local report = ReportOf(entry)
    for name, try in pairs(report.routes) do
        if try.took and now - try.at >= RESEND_INTERVAL then
            -- you are still at it: the route is told again
            report.routes[name] = nil
        end
    end
    if isPlacement then
        entry.toSend = true
    end
    SendReport(entry, entry.map, report)
end

-- At every check: what the channel has not taken yet (it was not joined, the chat lockdown, a refusal), for each map it
-- was found on, also when you have left it since. A placement and a soft target are reported only once, so they have no
-- other way out. Each route gets a map's report once; a placement saved before a /reload goes out only from the
-- character who placed it (another one of the account can be on another realm), as on the map it was on last
function ns.SharePending(entries)
    if not MaySend() then
        return
    end
    for _, entry in ipairs(entries) do
        if ns.IsObjectEnabled(entry.key) then
            if not tries[entry] and entry.toSend and entry.owner == ns.CharKey() then
                ReportOf(entry)
            end
            for map, report in pairs(tries[entry] or {}) do
                if IsWaiting(report) then
                    SendReport(entry, map, report)
                end
            end
        end
    end
end

-- Where the messages of your guild and group come from
local CLOSE = { GUILD = true, RAID = true, PARTY = true }

-- True when a message on a channel came through the AddOn's own: by the channel's name, else by its number; where the
-- client gives neither, there is nothing that names another one
local function IsOwnChannel(number, name)
    local plain = PlainString(name)
    if plain and plain ~= "" then
        return IsOurName(plain)
    end
    if IsSecret(number) or type(number) ~= "number" or number == 0 then
        return true
    end
    return number == ChannelID()
end

-- True for the routes the AddOn sends on, the only ones a report is taken from (FRV-1014): your guild and group, and its
-- own channel unless you share with those alone. Never a whisper, which could aim made-up reports at one player
local function IsTakenFrom(distribution, number, name)
    if CLOSE[distribution] then
        return true
    end
    return distribution == "CHANNEL" and ToEveryone() and IsOwnChannel(number, name)
end

-- A message of another player who runs the AddOn (the payload of CHAT_MSG_ADDON)
local function OnAddonMessage(prefix, text, distribution, sender, _, _, channelNumber, channelName)
    if IsSecret(prefix) or prefix ~= PREFIX then
        return
    end
    text, distribution, sender = PlainString(text), PlainString(distribution) or "?", PlainString(sender)
    stats.received[distribution] = (stats.received[distribution] or 0) + 1
    local db = ns.GetDB()
    if not (db.enabled and db.showShared) or not IsTakenFrom(distribution, channelNumber, channelName) then
        stats.ignored = stats.ignored + 1
        return
    end
    local now = time()
    if not sender or not ns.AllowSender(senders, sender, now) then
        stats.limited = stats.limited + 1
        return
    end
    local report, reason = ns.DecodeReport(text, ns.OBJECT_BY_KEY)
    if report and not C_Map.GetMapInfo(report.map) then
        report, reason = nil, "unknown map"
    end
    if not report then
        stats.invalid = stats.invalid + 1
        lastInvalid = reason
        return
    end
    if not ns.IsObjectEnabled(report.key) then
        stats.ignored = stats.ignored + 1
        return
    end
    local _, _, isFull = ns.ReportFind({ key = report.key, map = report.map, x = report.x, y = report.y,
        time = now - report.age, kind = report.kind, source = ns.SOURCE_SHARED, sender = sender })
    if isFull then
        stats.full = stats.full + 1
    end
    ns.PruneSenders(senders, now)
end

-- "CHANNEL 3 (Success), GUILD 1 (NotInGuild)"
local function CountsText(counts, results)
    local parts = {}
    for distribution, count in pairs(counts) do
        local result = results and results[distribution]
        parts[#parts + 1] = result and string_format("%s %d (%s)", distribution, count, result)
            or string_format("%s %d", distribution, count)
    end
    table_sort(parts)
    return #parts > 0 and table_concat(parts, ", ") or "0"
end

-- Debug lines of the sharing
function ns.DebugShareLines()
    local lines = {}
    local id = ChannelID()
    lines[#lines + 1] = string_format(L.DEBUG_CHANNEL, CHANNEL_NAME,
        id > 0 and string_format(L.DEBUG_CHANNEL_JOINED, id) or L.DEBUG_CHANNEL_NOT_JOINED,
        stats.joinTries, blockedCall and string_format(L.DEBUG_BLOCKED, blockedCall) or joinResult or "-")
    -- where it sits among the player's channels, and why it is not joined
    local _, last = OtherChannels(id)
    lines[#lines + 1] = string_format(L.DEBUG_CHANNEL_ORDER, last,
        channelProblem and L[channelProblem] or (id > last and L.DEBUG_CHANNEL_BEHIND or "-"),
        ChannelRepaired() and L.DEBUG_CHANNEL_REPAIR_DONE or L.DEBUG_CHANNEL_REPAIR_DUE)
    local C = C_ChatInfo
    local restricted = C.AreOutgoingAddonChatMessagesRestricted and Show(C.AreOutgoingAddonChatMessagesRestricted()) or "?"
    local lockdown = C.InChatMessagingLockdown and Show(C.InChatMessagingLockdown()) or "?"
    local chatRestriction = "?"
    if C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive and Enum.AddOnRestrictionType then
        chatRestriction = Show(C_RestrictedActions.IsAddOnRestrictionActive(Enum.AddOnRestrictionType.Chat))
    end
    lines[#lines + 1] = string_format(L.DEBUG_SEND_STATE, restricted, lockdown, chatRestriction, prefixResult or "?")
    lines[#lines + 1] = string_format(L.DEBUG_SHARE_WITH, ns.settings:Describe("shareWith", ns.GetDB().shareWith))
    lines[#lines + 1] = string_format(L.DEBUG_ROUTES, Show(IsInGuild and IsInGuild()), Show(IsInGroup and IsInGroup()),
        Show(IsInRaid and IsInRaid()))
    lines[#lines + 1] = string_format(L.DEBUG_SENT, CountsText(stats.sent, stats.results), stats.lockdown,
        stats.noRoute)
    lines[#lines + 1] = string_format(L.DEBUG_RECEIVED, CountsText(stats.received), stats.invalid,
        lastInvalid or "-", stats.limited, stats.full, ns.SENDER_LIMIT, stats.ignored)
    local shared = 0
    for _, entry in ipairs(ns.Known()) do
        if entry.source == ns.SOURCE_SHARED then
            shared = shared + 1
        end
    end
    lines[#lines + 1] = string_format(L.DEBUG_SHARED_KNOWN, shared)
    return lines
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_ADDON" then
        OnAddonMessage(...)
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        -- the game names the AddOn and the function; if joining the channel is protected, the guild and the
        -- group stay the route and the AddOn does not try again
        local addon, call = ...
        if PlainString(addon) == ns.ADDON_NAME then
            blockedCall = PlainString(call) or "?"
        end
    elseif event == "CHANNEL_UI_UPDATE" or event == "CHAT_MSG_CHANNEL_NOTICE" then
        -- the channel list changed (login, a zone change, a channel joined late): check again once it is quiet
        channelChanges = channelChanges + 1
        ns.ScheduleChannel(SETTLE)
    elseif event == "UPDATE_CHAT_WINDOWS" then
        -- a chat window added or changed must not list the channel either
        if ChannelID() > 0 then
            RemoveFromChatWindows()
        end
    end
end)

-- Register the prefix and start listening (at login)
function ns.InitShare()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        local ok, result = pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
        prefixResult = ok and EnumName(Enum and Enum.RegisterAddonMessagePrefixResult, result) or "error"
    end
    frame:RegisterEvent("CHAT_MSG_ADDON")
    frame:RegisterEvent("ADDON_ACTION_BLOCKED")
    frame:RegisterEvent("ADDON_ACTION_FORBIDDEN")
    frame:RegisterEvent("CHANNEL_UI_UPDATE")
    frame:RegisterEvent("CHAT_MSG_CHANNEL_NOTICE")
    frame:RegisterEvent("UPDATE_CHAT_WINDOWS")
    -- nothing of the channel prints in a chat window (ChatFrame_AddMessageEventFilter before the chat frame split)
    local addFilter = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
    if addFilter then
        for _, event in ipairs(CHANNEL_EVENTS) do
            addFilter(event, ChatFilter)
        end
    end
end
