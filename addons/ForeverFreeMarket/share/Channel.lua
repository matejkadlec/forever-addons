local _, FM = ...

-- The shared channel's place (FRV-819): one hidden, temporary chat channel, joined late, behind the player's own channels
-- and in no chat window. The way of joining is the one proven in the game with ForeverCampFeatures' Share.lua (FRV-287,
-- FRV-1150); no code is shared, the pattern is:
-- - JoinTemporaryChannel: the game leaves the channel at logout and never joins it again by itself at the next login
-- - joined only once the channel list was quiet for a while after entering the world, so the game's channels and the
--   player's own are in first
-- - a join takes the first free number. While there are free numbers between the player's channels, placeholder channels
--   take them for a few seconds, the channel is joined behind them all, then the placeholders are left. His channels keep
--   their numbers all the time
-- - in front of one of his channels anyway (he joined one later), it is left and joined again the same way, at most 5
--   times in a row. A join that does not take is tried 5 times, a minute apart; with all 20 channels in use it is not
--   tried at all until the channel list changes
-- ForeverCampFeatures wants the place behind the player's channels too, and counts every channel that is not its own as the
-- player's. So this file does not count its channel and its placeholders as the player's: ForeverCampFeatures moves behind
-- this channel once and both stay, whichever was there first. Would both count the other's, they would push each other on.
-- share/Share.lua sends on the channel (C.Ready) and is told when it stands (C.OnReady).

local ipairs = ipairs
local type = type
local pcall = pcall
local string_format = string.format

local C = {}
FM.ShareChannel = C

C.NAME = "ForeverFreeMarket"
local LOWER = C.NAME:lower()
-- A placeholder's name: this and its number from 1
local HOLD_NAME = C.NAME .. "Hold"
local HOLD_PATTERN = "^" .. HOLD_NAME:lower() .. "%d+$"
-- ForeverCampFeatures' channel and its placeholders (addons/ForeverCampFeatures/Share.lua)
local CAMP_NAME = "ForeverCampFeatures"
local CAMP_HOLD_NAME = CAMP_NAME .. "Hold"

-- The first check this long after entering the world (seconds): before ForeverCampFeatures' (10), which then joins behind
-- this channel at once and has nothing to move
local JOIN_DELAY = 8
-- Join or move only after the channel list was quiet this long (seconds); a change starts the wait over
local SETTLE = 5
-- Look again this soon after a join or a leave (seconds)
local VERIFY = 2
-- A join that did not take is tried again after this long (seconds); a fight is waited out as long
local JOIN_RETRY = 60
local MAX_TRIES = 5
local MAX_CHANNELS = Constants and Constants.ChatFrameConstants and Constants.ChatFrameConstants.MaxChatChannels or 20
-- The chat events of a channel's messages and notices, dropped for the AddOn's channels
local CHANNEL_EVENTS = { "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER",
    "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE" }

-- Why the channel is not there, for /ffm share
local PROBLEMS = {
    waiting = "waits until your chat channels are quiet",
    placing = "is being placed behind your chat channels",
    full = "all " .. MAX_CHANNELS .. " chat channels are in use; it joins once one is free",
    nojoin = "the game did not let it join; it tries at most " .. MAX_TRIES .. " times",
    noplace = "it could not get behind your chat channels; it tries again after your next login",
    nocall = "this game client has no temporary channels",
    off = "the marketplace is disabled",
    unshared = "sharing is off",
}

-- The state of the way to its place. ready = the number a check found it on behind the player's channels: nothing is sent
-- before (the first message right after a join was refused in the game). placing = the steps are under way, placeholders
-- are only good for the next one. fresh = a join that no check has seen yet. failed = given up until the player's own
-- change. joins, moves, holds, holdLeaves, leaves = tries in a row
local S = { joins = 0, moves = 0, holds = 0, holdLeaves = 0, leaves = 0 }
C.state = S

-- The delay of the check that is waited for (nil: none), its number, and the changes of the channel list seen so far
local scheduledDelay
local scheduledCheck = 0
local listChanges = 0

local function Plain(value)
    if FM.IsSecret(value) or type(value) ~= "string" then return nil end
    return value
end

-- Why the channel is not wanted: no yes to sharing (share/Consent.lua), or the marketplace is off; nil while it is wanted
local function WhyOff()
    if FM.ShareOn() then return nil end
    return FM.ShareAnswer() == "yes" and "off" or "unshared"
end

-- The number of a channel by its name, 0 while not joined
local function NumberOf(name)
    if not GetChannelName then return 0 end
    local number = GetChannelName(name)
    if FM.IsSecret(number) or type(number) ~= "number" then return 0 end
    return number
end

-- The names of the placeholders joined now
local function Held()
    local names = {}
    for i = 1, MAX_CHANNELS do
        if NumberOf(HOLD_NAME .. i) > 0 then names[#names + 1] = HOLD_NAME .. i end
    end
    return names
end

-- The numbers in use, and the last one that is the player's: neither this AddOn's nor ForeverCampFeatures'.
-- GetChannelList gives number, name and disabled for each channel; a zone channel the game keeps a number for counts while
-- it is disabled
local function ReadList()
    local hidden = { [NumberOf(C.NAME)] = true, [NumberOf(CAMP_NAME)] = true }
    for i = 1, MAX_CHANNELS do
        hidden[NumberOf(HOLD_NAME .. i)] = true
        hidden[NumberOf(CAMP_HOLD_NAME .. i)] = true
    end
    local taken, last = {}, 0
    local list = GetChannelList and { GetChannelList() } or {}
    for i = 1, #list, 3 do
        local number = list[i]
        if not FM.IsSecret(number) and type(number) == "number" and number > 0 then
            taken[number] = true
            if not hidden[number] and number > last then last = number end
        end
    end
    return taken, last
end

-- How many numbers from first to last are free
local function Free(taken, first, last)
    local free = 0
    for number = first, last do
        if not taken[number] then free = free + 1 end
    end
    return free
end

---------------------------------------------------------------- in no chat window

-- True for the channel's name or a placeholder's (any case); a secret name is never one
local function IsHidden(name)
    local plain = Plain(name)
    plain = plain and plain:lower()
    return plain ~= nil and (plain == LOWER or plain:match(HOLD_PATTERN) ~= nil)
end

-- Chat filter: a message or notice of the channel or a placeholder never prints ("5. ForeverFreeMarket" in channelString,
-- the name alone in channelName). The chat frame skips a filter while an argument is secret
local function ChatFilter(_, _, _, _, _, channelString, _, _, _, _, channelName)
    if IsHidden(channelName) then return true end
    local plain = Plain(channelString)
    return plain ~= nil and IsHidden(plain:match("^%d+%. (.+)$"))
end

-- Take the channel and its placeholders out of every chat window that lists them (the windows' saved channels; nothing is
-- written to the chat frames themselves)
local function LeaveChatWindows()
    if not (GetChatWindowChannels and RemoveChatWindowChannel) then return end
    for window = 1, NUM_CHAT_WINDOWS or 10 do
        local list = { GetChatWindowChannels(window) } -- name, zone channel ID for each channel of the window
        for i = 1, #list, 2 do
            if IsHidden(list[i]) then pcall(RemoveChatWindowChannel, window, list[i]) end
        end
    end
end

---------------------------------------------------------------- the steps to its place

-- Leave the placeholders; the seconds until the check that they are gone, nil when there are none (or they would not go:
-- the game leaves them at logout)
local function LeaveHeld(held)
    S.placing = false
    if #held == 0 then
        S.holdLeaves = 0
        return nil
    end
    if S.holdLeaves >= MAX_TRIES then return nil end
    S.holdLeaves = S.holdLeaves + 1
    for _, name in ipairs(held) do pcall(LeaveChannelByName, name) end
    return VERIFY
end

local function GiveUp(held)
    S.problem, S.failed = "noplace", true
    return LeaveHeld(held)
end

-- The channel is not joined: placeholders while there are free numbers in front of the player's last channel, then the
-- channel itself. Returns the seconds until the next check, nil when there is none
local function JoinStep(held)
    if S.fresh then
        -- the join did not take: the next try waits, and no placeholder waits with it
        S.fresh = false
        S.problem = "nojoin"
        LeaveHeld(held)
        return JOIN_RETRY
    end
    if S.failed then return LeaveHeld(held) end
    if not JoinTemporaryChannel then
        S.problem = "nocall"
        return LeaveHeld(held)
    end
    if S.blocked or S.joins >= MAX_TRIES then
        S.problem = "nojoin"
        return LeaveHeld(held)
    end
    local taken, last = ReadList()
    if Free(taken, last + 1, MAX_CHANNELS) == 0 then
        S.problem = "full"
        return LeaveHeld(held)
    end
    local free = Free(taken, 1, last)
    if free > 0 then
        if S.holds >= MAX_TRIES then return GiveUp(held) end
        S.holds = S.holds + 1
        S.placing, S.problem = true, "placing"
        for i = 1, MAX_CHANNELS do
            if free == 0 then break end
            if NumberOf(HOLD_NAME .. i) == 0 then
                pcall(JoinTemporaryChannel, HOLD_NAME .. i)
                free = free - 1
            end
        end
        return VERIFY
    end
    S.holds = 0
    S.joins = S.joins + 1
    S.fresh, S.problem = true, "placing"
    -- the name alone, no chat window: the channel and its notices show nowhere
    pcall(JoinTemporaryChannel, C.NAME)
    return VERIFY
end

-- The channel is joined: behind the player's last channel it is ready and the placeholders are left. In front of one it is
-- left, to be joined again behind them. Returns the seconds until the next check, nil when there is none
local function PlaceStep(number, held)
    S.fresh = false
    local _, last = ReadList()
    if number > last then
        S.joins, S.moves, S.holds, S.problem = 0, 0, 0, nil
        local isNew = S.ready ~= number
        S.ready = number
        if isNew and C.OnReady then C.OnReady() end
        return LeaveHeld(held)
    end
    S.ready = nil
    pcall(LeaveChannelByName, C.NAME)
    if S.moves >= MAX_TRIES then return GiveUp(held) end
    S.moves = S.moves + 1
    S.joins = 0 -- its join took, so it is none of the tries in a row
    S.placing, S.problem = true, "placing"
    return VERIFY
end

-- Join, leave or place the channel; returns the seconds until the next check, nil when none is needed. In a fight nothing
-- is tried. changedNow: the player just switched the marketplace or sharing on or off, so the tries start over. unsettled: the
-- channel list changed since the check was scheduled, so a join waits for it to be quiet (leaving never waits, nor do the
-- steps under way: they change the list themselves, and each reads it anew)
function C.Update(changedNow, unsettled)
    if not (GetChannelName and LeaveChannelByName) then
        S.problem = "nocall"
        return nil
    end
    if changedNow then
        S.joins, S.moves, S.holds, S.holdLeaves, S.leaves, S.failed = 0, 0, 0, 0, 0, false
    end
    local off = WhyOff()
    local wanted = off == nil
    if not wanted then S.ready, S.problem = nil, off end
    local held = Held()
    if InCombatLockdown() then
        S.placing, S.holds = false, 0
        return #held > 0 and SETTLE or JOIN_RETRY
    end
    local number = NumberOf(C.NAME)
    if not wanted then
        S.fresh = false
        local again = LeaveHeld(held)
        if number > 0 and S.leaves < MAX_TRIES then
            S.leaves = S.leaves + 1
            pcall(LeaveChannelByName, C.NAME)
            return VERIFY
        end
        return again
    end
    if not S.placing then
        -- left over from a fight or a /reload in the middle of the steps, or not gone yet
        local again = LeaveHeld(held)
        if again then return again end
    end
    if unsettled == false then S.settledOnce = true end
    if (unsettled and not S.placing) or not S.settledOnce then
        if number == 0 and not S.failed then S.problem = "waiting" end
        return SETTLE
    end
    if number == 0 then
        S.ready = nil
        return JoinStep(held)
    end
    LeaveChatWindows()
    return PlaceStep(number, held)
end

-- Check the channel after delay seconds, and again for as long as a check asks for it. instead: this check replaces the one
-- that is waited for
function C.Schedule(delay, instead)
    if scheduledDelay and not instead then return end
    scheduledDelay = delay
    scheduledCheck = scheduledCheck + 1
    local check, changesBefore = scheduledCheck, listChanges
    C_Timer.After(delay, function()
        if check ~= scheduledCheck then return end
        scheduledDelay = nil
        local again = C.Update(false, listChanges ~= changesBefore)
        if again then C.Schedule(again) end
    end)
end

-- The marketplace or sharing was switched on or off (FM.ShareFollow): the channel follows at once
function C.Follow()
    if not C.started then return end
    local again = C.Update(true)
    if again then C.Schedule(again, true) end
end

-- The channel's number while it stands in its place and may be sent on, else nil
function C.Ready()
    if S.ready and S.ready == NumberOf(C.NAME) then return S.ready end
    return nil
end

-- True when a message came through this channel: by the channel's name, else by its number
function C.IsOurs(number, name)
    local plain = Plain(name)
    if plain and plain ~= "" then return plain:lower() == LOWER end
    if FM.IsSecret(number) or type(number) ~= "number" or number == 0 then return false end
    return number == NumberOf(C.NAME)
end

-- The channel's state in words, for /ffm share
function C.Describe()
    local number = C.Ready()
    if number then return string_format("joined as number %d, behind your chat channels", number) end
    local why = PROBLEMS[WhyOff() or S.problem or "waiting"]
    number = NumberOf(C.NAME)
    if number > 0 then return string_format("joined as number %d, not used yet: %s", number, why) end
    return "not joined: " .. why
end

local function ListChanged()
    if not C.started then return end
    listChanges = listChanges + 1
    -- a join that shows only while the next try is waited for does not wait as long
    C.Schedule(SETTLE, scheduledDelay == JOIN_RETRY and NumberOf(C.NAME) > 0)
end
FM.On("CHANNEL_UI_UPDATE", ListChanged)
FM.On("CHAT_MSG_CHANNEL_NOTICE", ListChanged)

FM.On("UPDATE_CHAT_WINDOWS", function()
    -- a chat window added or changed must not list the channel or a placeholder either
    if C.started and (NumberOf(C.NAME) > 0 or #Held() > 0) then LeaveChatWindows() end
end)

-- The game names the AddOn and the function: when it does not let AddOns join a channel, nothing is tried again
local function Blocked(addon, call)
    if Plain(addon) == FM.ADDON_FULL_NAME and (Plain(call) or ""):find("Channel", 1, true) then S.blocked = true end
end
FM.On("ADDON_ACTION_BLOCKED", Blocked)
FM.On("ADDON_ACTION_FORBIDDEN", Blocked)

FM.On("PLAYER_LOGIN", function()
    C.started = true
    -- (ChatFrame_AddMessageEventFilter before the chat frame split)
    local add = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
    if add then
        for _, event in ipairs(CHANNEL_EVENTS) do add(event, ChatFilter) end
    end
end)

FM.On("PLAYER_ENTERING_WORLD", function()
    C.Schedule(JOIN_DELAY)
end)
