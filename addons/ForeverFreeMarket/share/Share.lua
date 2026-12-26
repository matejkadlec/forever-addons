local _, FM = ...

-- Shared data between the players of the AddOn (FRV-819, designed in FRV-804): sends what waits in the queue on the shared
-- channel, reads what others send, says hello, and /ffm share.
-- Nothing about the channel is written into the chat by itself (the maintainer's decision, FRV-1168): only /ffm share prints.
-- share/Protocol.lua holds the format, the queue and its budgets, share/Channel.lua how the channel is joined.
-- Only after the player said yes (share/Consent.lua, FRV-1171; always on until 1.236): without that yes, and while the
-- marketplace is switched off, nothing is sent and nothing that arrives is read.
-- Now only the hello is sent: the AddOn's version. A copy says it once after joining and asks for the others' ("?"); one of
-- them answers, after a random moment and only when no other did, so a login costs two messages however many copies
-- there are. The records of FRV-820, FRV-822 and FRV-824 go through FM.ShareSend and an entry of TAKE.

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local tostring = tostring
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort

local P = FM.ShareProtocol
local C = FM.ShareChannel

local PREFIX = "ForeverFreeMkt" -- at most 16 characters
-- A hello is answered after a random time between these (seconds), and by one copy at most once in ANSWER_GAP
local ANSWER_MIN, ANSWER_MAX = 2, 20
local ANSWER_GAP = 60
-- While the client says that chat is locked and something waits, it is asked again this often (seconds): nothing is sent
local LOCKDOWN_CHECK = 60

-- What was seen since the login or /reload
local S = {
    queue = P.NewQueue(),
    senders = P.NewSenders(),
    received = {}, -- kind -> messages of others that were read
    own = {}, -- kind -> your own messages that came back
    dropped = {}, -- why -> messages (P.Read's reasons, "sender" over its limit, "elsewhere" not on the channel)
}
FM.ShareState = S

local function Plain(value)
    if FM.IsSecret(value) or type(value) ~= "string" then return nil end
    return value
end

local function Add(counts, key)
    counts[key] = (counts[key] or 0) + 1
end

-- The auction house of the logged-in character, nil while it cannot be read
local function HouseTag()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    return P.HouseTag(FM.PlayerGUID(), Plain(faction))
end

-- True while the client keeps AddOns from sending
local function InLockdown()
    if not (C_ChatInfo and C_ChatInfo.InChatMessagingLockdown) then return false end
    local lockdown = C_ChatInfo.InChatMessagingLockdown()
    return FM.IsSecret(lockdown) or lockdown == true
end

-- Send a text on the channel; the name of the game's answer ("hidden" when it cannot be read, "error" for a Lua error)
local function Send(prefix, text, number)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return "error" end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, prefix, text, "CHANNEL", tostring(number))
    if not ok then return "error" end
    if FM.IsSecret(result) or result == nil then return "hidden" end
    for name, value in pairs(Enum and Enum.SendAddonMessageResult or {}) do
        if value == result then return name end
    end
    return result == 0 and "Success" or tostring(result)
end

---------------------------------------------------------------- sending

local pumpAt, pumpNumber = nil, 0
local Pump

-- Look at the queue again in wait seconds; a look that comes sooner anyway stays
local function PumpIn(wait)
    local at = GetTime() + wait
    if pumpAt and pumpAt <= at then return end
    pumpAt = at
    pumpNumber = pumpNumber + 1
    local number = pumpNumber
    C_Timer.After(wait, function()
        if number ~= pumpNumber then return end
        pumpAt = nil
        Pump()
    end)
end

-- Send the next message when it may go out. Without the channel, while a test runs or while the queue is held nothing is
-- waited for: C.OnReady, the test's end or the end of the lockdown looks again
Pump = function()
    if S.probe or not FM.ShareOn() then return end
    local number = C.Ready()
    if not number then return end
    local queue, now = S.queue, GetTime()
    local item, wait = queue:Next(now)
    if item then
        if InLockdown() then
            PumpIn(LOCKDOWN_CHECK)
            return
        end
        queue:Answer(now, Send(PREFIX, item.text, number))
        item, wait = queue:Next(now)
        if item then wait = 0 end
    end
    if wait then PumpIn(wait) end
end

-- Queue a record of a kind (P.KINDS) for your auction house; a key replaces one that still waits under it. False when it
-- cannot be sent (sharing or the marketplace off, not printable, too long, no auction house read yet, too many waiting)
function FM.ShareSend(kind, body, key)
    if not FM.ShareOn() then return false end
    if not S.queue:Push(kind, P.Write(kind, HouseTag(), body), key) then return false end
    Pump()
    return true
end

local function SayHello(asks)
    return FM.ShareSend("h", P.Hello(FM.GetVersion(), asks), "hello")
end

-- The channel stands in its place (share/Channel.lua)
function C.OnReady()
    S.queue:Release("refused")
    if not S.greeted then S.greeted = SayHello(true) end
    Pump()
end

-- The marketplace was switched on or off (FM.SetPartEnabled) or sharing was (FM.SetShareAnswer)
function FM.ShareFollow()
    if FM.ShareAnswer() ~= "yes" then
        -- what the others sent goes; turned on again, it starts as after a login and asks for it with a new hello
        S.queue:Clear()
        S.senders = P.NewSenders()
        S.greeted = false
    elseif not FM.MarketEnabled() then
        S.queue:Clear()
        -- a hello that never went out is said after the next join
        if not S.queue.sent.h then S.greeted = false end
    end
    C.Follow()
end

---------------------------------------------------------------- receiving

-- What a receiver does with a record: kind -> function(record, entry, now), entry = the sender's (memory only)
local TAKE = {}

-- A hello: the sender's version. One that asks gets an answer from one of the copies that hear it, while the channel is
-- quiet: this one's when none came in the meantime
function TAKE.h(record, entry, now)
    entry.version = record.version
    if not record.asks then
        S.answeredAt = now
        return
    end
    if S.answering or not S.queue.sent.h or (S.answerAt and now - S.answerAt < ANSWER_GAP) then return end
    S.answering = true
    C_Timer.After(ANSWER_MIN + math.random() * (ANSWER_MAX - ANSWER_MIN), function()
        S.answering = false
        local later = GetTime()
        if (S.answeredAt and S.answeredAt >= now) or not S.queue:Quiet(later) then return end
        S.answerAt = later
        SayHello(false)
    end)
end

-- True for the logged-in character's name as the game puts it on a message, with or without its realm
local function IsSelf(sender)
    local name = sender:match("^([^%-]+)") or sender
    return name == FM.PlayerFullName() or name == FM.PlayerFirstName()
end

local OnProbeMessage

FM.On("CHAT_MSG_ADDON", function(prefix, text, distribution, sender, _, _, number, name)
    if FM.IsSecret(prefix) then return end
    if S.probe and prefix == S.probe.prefix then
        OnProbeMessage(Plain(text))
        return
    end
    if prefix ~= PREFIX or not FM.ShareOn() then return end
    -- only the channel, never a whisper, which could aim made-up records at one player
    if Plain(distribution) ~= "CHANNEL" or not C.IsOurs(number, name) then
        Add(S.dropped, "elsewhere")
        return
    end
    local now = GetTime()
    S.queue:Heard(now)
    text, sender = Plain(text), Plain(sender)
    if not text or not sender then
        Add(S.dropped, "malformed")
        return
    end
    local own = IsSelf(sender)
    local entry = not own and S.senders:Allow(sender, now)
    if not own and not entry then
        Add(S.dropped, "sender")
        return
    end
    local message, why = P.Read(text, HouseTag())
    if not message then
        Add(S.dropped, why)
        return
    end
    Add(own and S.own or S.received, message.kind)
    if not own and TAKE[message.kind] then TAKE[message.kind](message.record, entry, now) end
end)

---------------------------------------------------------------- the lockdown's end and a blocked call

local function LockdownOver()
    if S.queue.held ~= "lockdown" and #S.queue.waiting == 0 then return end
    -- the event comes before a restriction becomes active too: Pump asks the client again
    C_Timer.After(1, function()
        S.queue:Release("lockdown")
        Pump()
    end)
end
FM.On("ADDON_RESTRICTION_STATE_CHANGED", LockdownOver)
FM.On("PLAYER_ENTERING_WORLD", LockdownOver)

local function Blocked(addon, call)
    if Plain(addon) == FM.ADDON_FULL_NAME and (Plain(call) or ""):find("SendAddonMessage", 1, true) then
        S.queue:Hold("refused")
    end
end
FM.On("ADDON_ACTION_BLOCKED", Blocked)
FM.On("ADDON_ACTION_FORBIDDEN", Blocked)

FM.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
end)

---------------------------------------------------------------- /ffm share

-- What holds the queue, in words (P.NewQueue's Next)
local WAITS = {
    lockdown = "the game does not let AddOns send here",
    refused = "the game refused it too often; tried again after the next join",
    throttle = "the game asked to slow down or refused the last one",
    gap = "one message in " .. P.OWN_GAP .. " seconds",
    house = "enough was sent on the channel for now",
}
-- The reasons a message was dropped, in the order they are printed
local DROPS = {
    { "malformed", "malformed" },
    { "version", "of another protocol version" },
    { "kind", "of an unknown kind" },
    { "house", "of another realm or faction" },
    { "sender", "over a sender's limit" },
    { "elsewhere", "not from the channel" },
}

-- "hello 2" for each kind with a count, "nothing" without any
local function Kinds(counts)
    local parts = {}
    for kind, count in pairs(counts) do parts[#parts + 1] = P.KINDS[kind].name .. " " .. count end
    table_sort(parts)
    return parts[1] and table_concat(parts, ", ") or "nothing"
end

-- The versions of the others: "1.235.0 (2), 1.236.0 (1)"; never a name
local function Versions()
    local counts, parts = {}, {}
    for _, entry in pairs(S.senders.list) do
        if entry.version then Add(counts, entry.version) end
    end
    for version, count in pairs(counts) do parts[#parts + 1] = version .. " (" .. count .. ")" end
    table_sort(parts)
    return parts[1] and table_concat(parts, ", ") or "none"
end

-- The first line of /ffm share by the answer; nil = not asked yet
local SHARING = "Sharing market data:"
local WHERE = " \"" .. FM.GUIDE.shareAsk.setting .. "\" in " .. FM.SLASH_COMMAND .. " options, General"

-- The lines of /ffm share: { label, value }; without a yes only that it is off, where to turn it on and the channel
function FM.ShareLines()
    local answer = FM.ShareAnswer()
    if answer ~= "yes" then
        return {
            { SHARING, "off" .. (answer == nil and " (you have not answered yet)" or "")
                .. ": nothing is sent or received. Turn it on with" .. WHERE },
            { "Shared channel:", C.Describe() },
        }
    end
    local queue, now = S.queue, GetTime()
    local _, _, why = queue:Next(now)
    if #queue.waiting > 0 and not S.probe then
        if not C.Ready() then why = nil elseif InLockdown() then why = "lockdown" end
    end
    local dropped = {}
    for _, drop in ipairs(DROPS) do
        if S.dropped[drop[1]] then dropped[#dropped + 1] = S.dropped[drop[1]] .. " " .. drop[2] end
    end
    if queue.lost > 0 then dropped[#dropped + 1] = queue.lost .. " of your own, never sent" end
    return {
        { SHARING, "on. Turn it off with" .. WHERE },
        { "Shared channel:", C.Describe() },
        { "Sent:", string_format("%s; the game's last answer: %s; waiting: %d%s", Kinds(queue.sent), queue.last or "none yet",
            #queue.waiting, #queue.waiting > 0 and WAITS[why] and (" (" .. WAITS[why] .. ")") or "") },
        { "Your own that came back:", Kinds(S.own) },
        { "Received:", Kinds(S.received) },
        { "Dropped:", dropped[1] and table_concat(dropped, ", ") or "nothing" },
        { "Players heard:", string_format("%d; their versions: %s", S.senders.count, Versions()) },
        { "On the channel in the last 10 minutes:", string_format("%d messages of at most %d", (queue:House(now)),
            P.HOUSE_BUDGET) },
        { "This copy:", string_format("version %s, protocol %d, realm and faction %s", FM.GetVersion(), P.VERSION,
            HouseTag() or "not read yet") },
    }
end

---------------------------------------------------------------- /ffm share probe

-- How many messages the game takes at once and which byte values come through, measured on the live channel. On a prefix of
-- its own, which only a copy that has run the test listens to: it costs no other player's budget. The queue waits meanwhile
local PROBE_PREFIX = "ForeverFreeMkTst"
local PROBE_BURST = 20 -- messages at once, until the first one the game does not take
local PROBE_REST = 15 -- seconds until the allowance is full again
local PROBE_STEP = 2 -- seconds between the messages with the byte values
local PROBE_BYTES = 32 -- byte values in one message
local PROBE_WAIT = 5 -- seconds the last ones have to come back
local PROBE_GAP = 300 -- seconds between two tests

OnProbeMessage = function(text)
    local probe = S.probe
    if text and probe.sent[text] == "sent" then
        probe.sent[text] = "back"
        if text:sub(1, #probe.burst) == probe.burst then probe.burstBack = probe.burstBack + 1 end
    end
end

local function ProbeReport(probe)
    if probe.refused then
        FM.Print("Messages at once:", string_format("%d taken, message %d was answered with %s; %d came back", probe.taken,
            probe.taken + 1, probe.refused, probe.burstBack))
    else
        FM.Print("Messages at once:", string_format("all %d taken; %d came back", probe.taken, probe.burstBack))
    end
    local missing = {}
    for _, part in ipairs(probe.parts) do
        if probe.sent[part.text] ~= "back" then
            missing[#missing + 1] = string_format("%d to %d (%s)", part.first, part.last,
                part.answer == "Success" and "taken, not back" or part.answer or "not sent")
        end
    end
    FM.Print("Byte values 1 to 255:", missing[1] and ("did not come back: " .. table_concat(missing, ", "))
        or "every one came back")
end

-- The byte values from first on, a message every PROBE_STEP seconds, then the report
local function ProbeBytes(probe, first)
    local number = C.Ready()
    if first > 255 or not number then
        C_Timer.After(PROBE_WAIT, function()
            S.probe = nil
            ProbeReport(probe)
            Pump()
        end)
        return
    end
    local last, bytes = math.min(first + PROBE_BYTES - 1, 255), {}
    for value = first, last do bytes[#bytes + 1] = string.char(value) end
    local part = { first = first, last = last, text = probe.id .. "b" .. first .. ":" .. table_concat(bytes) }
    probe.parts[#probe.parts + 1] = part
    probe.sent[part.text] = "sent"
    part.answer = Send(PROBE_PREFIX, part.text, number)
    C_Timer.After(PROBE_STEP, function() ProbeBytes(probe, last + 1) end)
end

-- Start the test; nil, or why it cannot run now
function FM.ShareProbe()
    local now, number = GetTime(), C.Ready()
    if S.probe then return "the test is running" end
    if S.probedAt and now - S.probedAt < PROBE_GAP then
        return string_format("the last test was a moment ago, wait %d seconds", math.ceil(PROBE_GAP - (now - S.probedAt)))
    end
    if not number then return "the shared channel is " .. C.Describe() end
    if InLockdown() then return WAITS.lockdown end
    S.probedAt = now
    if C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PROBE_PREFIX) end
    local id = tostring(math.random(10000, 99999))
    local probe = { prefix = PROBE_PREFIX, id = id, burst = id .. "n", taken = 0, burstBack = 0, sent = {}, parts = {} }
    S.probe = probe
    for i = 1, PROBE_BURST do
        local text = probe.burst .. i
        probe.sent[text] = "sent" -- before the call: the message can come back within it
        local answer = Send(PROBE_PREFIX, text, number)
        if answer ~= "Success" and answer ~= "hidden" then
            probe.refused = answer
            break
        end
        probe.taken = probe.taken + 1
    end
    C_Timer.After(PROBE_REST, function() ProbeBytes(probe, 1) end)
    return nil
end

-- /ffm share, /ffm share probe
function FM.ShareCommand(arg)
    if arg == "probe" then
        local why = FM.ShareProbe()
        if why then
            FM.PrintError("Failed to test the shared channel: " .. why .. ".")
        else
            FM.Print("Testing the shared channel with a few messages no other player's copy reads. The result comes in about",
                "40 seconds")
        end
        return
    end
    if arg ~= "" then
        FM.PrintError("Failed to execute command. Invalid argument '" .. arg .. "' for 'share' (expected probe or nothing)")
        return
    end
    for _, line in ipairs(FM.ShareLines()) do FM.Print(line[1], line[2]) end
end
