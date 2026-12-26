-- ForeverFreeMarket: the shared channel (FRV-819, share/). Rules:
--   * a message has the protocol version, the kind and the auction house in front; an unknown version or kind, another
--     auction house and a malformed one are dropped with their reason, never an error
--   * the queue: a message in 2 seconds at most, held at the house's budget of the last 10 minutes, a throttle waits longer
--     each time, a lockdown and five refusals hold it until released, a hidden answer counts as taken
--   * a sender over its pace is not read
--   * the channel is joined late, behind the player's channels, whose numbers stay; in no chat window; with 20 channels or
--     a join that fails it is not tried in a loop; left while the marketplace is off
--   * with ForeverCampFeatures loaded too, in either order, both end joined and nothing moves any more
--   * FRV-1171: only after a yes (ForeverMarketDB.shareAnswer). Not asked, no, and the saved data of an always-on version: no
--     channel is joined, not even a placeholder, nothing is sent, what arrives anyway is dropped, /ffm share says that it is
--     off and where to turn it on. The answer can change at any time, without a /reload. A yes to an older text counts as
--     not asked, a no stays a no. The dialog itself: shareask_test.lua
--   * two copies exchange the hello; nothing about the channel is written into the chat by itself (FRV-1168)
-- The client's answers are faked here as they were seen in the game with ForeverCampFeatures; the rest is the in-game test

local H = require("harness")

local ADDON = "addons/ForeverFreeMarket"
local CAMP = "addons/ForeverCampFeatures"
local OURS, CAMPS = "ForeverFreeMarket", "ForeverCampFeatures"
local RESULTS = { Success = 0, InvalidMessage = 2, AddonMessageThrottle = 3, InvalidChannel = 7, ChannelThrottle = 8,
    GeneralError = 9, AddOnMessageLockdown = 11 }

---------------------------------------------------------------- the world: a clock, timers and the game clients in it

local function World()
    local world = { clock = 1000, timers = {}, clients = {} }
    function world.After(delay, callback)
        world.timers[#world.timers + 1] = { at = world.clock + delay, callback = callback }
    end
    function world.Advance(seconds)
        for _ = 1, seconds * 4 do
            world.clock = world.clock + 0.25
            for _, client in ipairs(world.clients) do
                for _, env in pairs(client.envs) do env.clock = world.clock end
            end
            local waiting = world.timers
            world.timers = {}
            for _, timer in ipairs(waiting) do
                if timer.at <= world.clock then timer.callback() else world.timers[#world.timers + 1] = timer end
            end
        end
    end
    return world
end

-- One player's client: channels by number, joined and left half a second after the call with the client's events; a
-- channel carries messages half a second after its join. options: channels, name, guid, faction, saved (ForeverMarketDB)
local function Client(world, options)
    options = options or {}
    local client = { envs = {}, channels = {}, carries = {}, joins = {}, leaves = {}, sent = {}, answers = {},
        windows = { { "General", 1, OURS, 0 }, {} }, name = options.name or "Jim", guid = options.guid or "Player-6842-00CB83C3" }
    for number, name in pairs(options.channels or { "General", "Trade", "LocalDefense" }) do client.channels[number] = name end
    world.clients[#world.clients + 1] = client

    function client.Fire(event, ...)
        for _, env in pairs(client.envs) do env.FireEvent(event, ...) end
    end
    function client.NumberOf(name)
        for number = 1, 20 do
            if client.channels[number] == name then return number end
        end
        return 0
    end
    -- the channels as "1 General, 2 Trade"
    function client.List()
        local list = {}
        for number = 1, 20 do
            if client.channels[number] then list[#list + 1] = number .. " " .. client.channels[number] end
        end
        return table.concat(list, ", ")
    end
    local function Changed()
        client.Fire("CHANNEL_UI_UPDATE")
        client.Fire("CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED")
    end
    -- the first free number, none when all 20 are taken
    function client.Join(name)
        if client.NumberOf(name) > 0 then return end
        for number = 1, 20 do
            if not client.channels[number] then
                client.channels[number] = name
                world.After(0.5, function() client.carries[name] = true end)
                Changed()
                return
            end
        end
    end
    function client.Leave(name)
        client.channels[client.NumberOf(name)] = nil
        client.carries[name] = nil
        Changed()
    end

    -- the client's functions the two AddOns read, in the environment of either
    function client.Install(env, addon)
        client.envs[addon] = env
        env.clock = world.clock
        env.C_Timer = { After = world.After, NewTicker = function() return { Cancel = function() end } end }
        env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
        env.math = setmetatable({ random = function(a, b) return a and b and a or 0.5 end }, { __index = math })
        env.Enum = { SendAddonMessageResult = RESULTS, UIMapType = { Zone = 3 }, TooltipDataType = { Unit = 2, Object = 4 },
            RecipeRequirementType = { SpellFocus = 0, Totem = 1, Area = 2 }, AddOnRestrictionType = { Chat = 5 } }
        env.UnitName = function() return client.name end
        env.UnitGUID = function() return client.guid end
        env.UnitFactionGroup = function() return options.faction or "Alliance" end
        env.InCombatLockdown = function() return client.fighting == true end
        env.C_AddOns = { GetAddOnMetadata = function() return client.version or "1.235.0" end,
            IsAddOnLoaded = function() return false end }
        env.GetChannelName = client.NumberOf
        env.GetChannelList = function()
            local list = {}
            for number = 1, 20 do
                if client.channels[number] then
                    list[#list + 1], list[#list + 2], list[#list + 3] = number, client.channels[number], false
                end
            end
            return unpack(list)
        end
        env.JoinTemporaryChannel = function(name)
            client.joins[#client.joins + 1] = name
            if not options.noJoin then world.After(0.5, function() client.Join(name) end) end
        end
        env.JoinPermanentChannel = function() error("JoinPermanentChannel called") end
        env.LeaveChannelByName = function(name)
            client.leaves[#client.leaves + 1] = name
            world.After(0.5, function() client.Leave(name) end)
        end
        env.NUM_CHAT_WINDOWS = 2
        env.GetChatWindowChannels = function(window) return unpack(client.windows[window]) end
        env.RemoveChatWindowChannel = function(window, name)
            local kept = {}
            for i = 1, #client.windows[window], 2 do
                local entry = client.windows[window][i]
                if entry ~= name then kept[#kept + 1], kept[#kept + 2] = entry, client.windows[window][i + 1] end
            end
            client.windows[window] = kept
        end
        env.filters = {}
        env.ChatFrameUtil = { AddMessageEventFilter = function(event, filter) env.filters[event] = filter end }
        env.C_ChatInfo = {
            RegisterAddonMessagePrefix = function() return 0 end,
            InChatMessagingLockdown = function() return client.lockdown == true end,
            AreOutgoingAddonChatMessagesRestricted = function() return client.lockdown == true end,
            SendAddonMessage = function(prefix, text, distribution, target)
                local name = client.channels[tonumber(target)]
                local answer = table.remove(client.answers, 1) or client.answer
                if not answer and not (distribution == "CHANNEL" and name and client.carries[name]) then answer = "InvalidChannel" end
                client.sent[#client.sent + 1] = { prefix = prefix, text = text, at = world.clock, answer = answer or "Success" }
                if answer and answer ~= "Success" then return RESULTS[answer] end
                for _, other in ipairs(world.clients) do
                    if other.NumberOf(name) > 0 then
                        other.Fire("CHAT_MSG_ADDON", prefix, text, "CHANNEL", client.name, "", 0, other.NumberOf(name), name, 0)
                    end
                end
                return RESULTS.Success
            end,
        }
        return env
    end
    return client
end

-- ForeverFreeMarket in a client, logged in; the namespace. The player has said yes, unless asIs: the saved data as given
local function Market(client, saved, asIs)
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "share/", "core/SlashCommands.lua" }, function(env)
        client.Install(env, OURS)
    end)
    FM.ViewChanged = function() end
    env.ForeverMarketDB = saved
    FM.InitializeSavedData()
    if not asIs then FM.db.shareAnswer = { answer = "yes", terms = FM.SHARE_TERMS } end
    FM.RegisterSlashCommands()
    env.printed = {}
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    return FM, env
end

-- ForeverCampFeatures in the same client, logged in
local function Camp(client)
    local ns, env = H.LoadAddon(CAMP, { "JimsForeverSettings.lua", "Locale.lua", "Data.lua", "Core.lua", "SettingsList.lua",
        "ForeverCampFeatures.lua", "Alert.lua", "Detect.lua", "Share.lua" }, function(env)
        client.Install(env, CAMPS)
        env.C_Spell = { GetSpellName = function() end, IsSpellUsable = function() return false end, GetSpellDescription = function() end }
        env.C_Item = { GetItemNameByID = function() end, GetItemSpell = function() end, RequestLoadItemDataByID = function() end }
        env.C_TradeSkillUI = { GetRecipeRequirements = function() return {} end, GetRecipeInfo = function() end,
            GetFilteredRecipeIDs = function() return {} end, IsDataSourceChanging = function() return false end }
        env.C_TooltipInfo = { GetWorldCursor = function() end }
        env.IsInGuild = function() return false end
        env.IsInGroup = function() return false end
        env.IsInRaid = function() return false end
        env.SOUNDKIT = {}
        env.PlaySound = function() end
    end)
    ns.RegisterSettingsPanel = function() end
    env.FireEvent("ADDON_LOADED", CAMPS)
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    return ns, env
end

-- The value of a line of /ffm share
local function ShareLine(FM, label)
    for _, line in ipairs(FM.ShareLines()) do
        if line[1] == label then return line[2] end
    end
end

local function Protocol()
    return H.LoadAddon(ADDON, { "share/Protocol.lua" }).ShareProtocol
end

---------------------------------------------------------------- the envelope

H.test("share: a message carries version, kind and auction house and reads back", function()
    local P = Protocol()
    local tag = P.HouseTag("Player-6842-00CB83C3", "Alliance")
    H.eq(tag, "6842A", "realm number and faction")
    H.eq(P.HouseTag("Player-6842-00CB83C3", "Horde"), "6842H", "Horde")
    H.eq(P.HouseTag("Player-6842-00CB83C3", "Neutral"), nil, "no faction yet")
    H.eq(P.HouseTag(nil, "Horde"), nil, "no GUID yet")
    local text = P.Write("h", tag, P.Hello("1.235.0", true))
    H.eq(text, "1h6842A:1.235.0?", "the hello")
    H.same(P.Read(text, tag), { kind = "h", record = { version = "1.235.0", asks = true } }, "read")
    H.same(P.Read(P.Write("h", tag, P.Hello("1.235.0")), tag).record, { version = "1.235.0", asks = false }, "an answer")
    H.eq(P.Hello("dev"), nil, "no version")
    H.eq(P.Write("h", tag, "tab\there"), nil, "not printable")
    H.eq(P.Write("h", tag, ("x"):rep(250)), nil, "too long")
    H.eq(P.Write("q", tag, "x"), nil, "an unknown kind")
    H.eq(P.Write("h", nil, "x"), nil, "no auction house")
end)

H.test("share: what cannot be read is dropped with its reason, never an error", function()
    local P = Protocol()
    local function Why(text) return (select(2, P.Read(text, "6842A"))) end
    H.eq(Why("2h6842A:1.235.0"), "version", "a newer protocol")
    H.eq(Why("2~~~"), "version", "a newer one that looks different")
    H.eq(Why("zh6842A:1.235.0"), "version", "the highest")
    H.eq(Why("0h6842A:1.235.0"), "version", "under the lowest")
    H.eq(Why("1q6842A:1.235.0"), "kind", "an unknown kind")
    H.eq(Why("1h6842H:1.235.0"), "house", "the other faction")
    H.eq(Why("1h7000A:1.235.0"), "house", "another realm")
    for _, text in ipairs({ "", "1", "1h", "1h6842A", "1h6842A:", "1h6842A:x", "1h6842A:1.235.0??", ":", "1h6842A:1.2.3\n",
        "1h6842A:" .. ("9"):rep(10) .. ".1.1234", "1h6842A:" .. ("1"):rep(300), "\1\2\3" }) do
        H.eq(Why(text), "malformed", "malformed: " .. text:sub(1, 20))
    end
    H.eq(Why(nil), "malformed", "no text")
    H.eq(Why(5), "malformed", "a number")
    P.VERSION, P.LOWEST = 3, 2
    H.eq(Why("1h6842A:1.235.0"), "version", "a version cut off by LOWEST")
    H.eq(P.Read("2h6842A:1.235.0", "6842A").kind, "h", "an older one still read")
end)

---------------------------------------------------------------- the queue

H.test("share: the queue lets one message out in 2 seconds and replaces one that waits under its key", function()
    local P = Protocol()
    local q = P.NewQueue()
    H.same({ q:Next(100) }, { nil, nil, "empty" }, "nothing waits")
    q:Push("h", "a", "k1")
    q:Push("h", "b", "k2")
    q:Push("h", "A", "k1")
    H.eq(#q.waiting, 2, "the key's message replaced")
    H.eq(q:Next(100).text, "A", "in its place")
    q:Answer(100, "Success")
    local item, wait, why = q:Next(100.5)
    H.same({ item, wait, why }, { nil, 1.5, "gap" }, "the next after the gap")
    H.eq(q:Next(102).text, "b", "2 seconds later")
    q:Answer(102, "hidden")
    H.eq(q.sent.h, 2, "an answer that cannot be read counts as taken")
    H.eq(q:Push("h", nil), false, "no text")
    P.QUEUE_MAX = 1
    H.eq(q:Push("h", "x"), true, "room")
    H.eq(q:Push("h", "y"), false, "full")
    H.eq(q.lost, 1, "counted")
end)

H.test("share: a throttle waits longer each time, a lockdown and refusals hold the queue", function()
    local P = Protocol()
    local q = P.NewQueue()
    q:Push("h", "a")
    local now, waits = 0, {}
    for i = 1, 7 do
        q:Answer(now, i % 2 == 0 and "ChannelThrottle" or "AddonMessageThrottle")
        local _, wait, why = q:Next(now)
        H.eq(why, "throttle", "throttled")
        waits[i] = wait
        now = now + wait
    end
    H.same(waits, { 30, 60, 120, 240, 480, 600, 600 }, "the waits")
    H.eq(q.held, nil, "a throttle never gives up")
    q:Answer(now, "Success")
    q:Push("h", "b")
    H.eq(select(2, q:Next(now)), 2, "back to the gap after a success")
    q:Answer(now + 2, "AddOnMessageLockdown")
    H.same({ q:Next(now + 9999) }, { nil, nil, "lockdown" }, "held, no time to look again")
    q:Release("refused")
    H.eq(q.held, "lockdown", "another reason's end changes nothing")
    q:Release("lockdown")
    H.eq(q:Next(now + 9999).text, "b", "goes on after the lockdown")
    now = now + 9999
    for _ = 1, 5 do
        q:Answer(now, "InvalidChannel")
        now = now + 1000
    end
    H.same({ q:Next(now) }, { nil, nil, "refused" }, "five refusals hold it")
    H.eq(#q.waiting, 1, "the message still waits")
    q:Release()
    H.eq(q:Next(now).text, "b", "tried again once released")
    q:Answer(now, "InvalidMessage")
    H.same({ #q.waiting, q.lost }, { 0, 1 }, "one the game never takes is dropped")
end)

H.test("share: the house's budget of the last 10 minutes holds a copy back, whoever sent", function()
    local P = Protocol()
    local q = P.NewQueue()
    q:Push("h", "a")
    for i = 1, 41 do q:Heard(1000 + i) end
    H.eq(q:Next(1050).text, "a", "41 heard: one more")
    H.eq(q:Quiet(1050), false, "but no quiet channel")
    q:Heard(1050)
    local item, wait, why = q:Next(1050)
    H.same({ item, why }, { nil, "house" }, "42: held")
    H.eq(wait > 500 and wait <= 610, true, "until the first leave the count")
    H.eq(q:Next(1050 + wait).text, "a", "then it goes on")
    H.eq(q:House(1700), 0, "all of them gone")
    H.eq(q:Quiet(1700), true, "quiet")
    -- your own count when they do not come back
    for i = 1, 42 do
        q:Push("h", "m" .. i)
        q:Answer(2000 + i, "Success")
    end
    q:Push("h", "last")
    H.eq(select(3, q:Next(2100)), "house", "your own 42 without an echo")
end)

H.test("share: a sender over its pace is not read, and is read again later", function()
    local P = Protocol()
    local s = P.NewSenders()
    local read = 0
    for _ = 1, 30 do
        if s:Allow("Bob", 50) then read = read + 1 end
    end
    H.eq(read, 10, "a burst")
    H.eq(s:Allow("Ann", 50) ~= nil, true, "another sender is not touched")
    H.eq(s:Allow("Bob", 52) ~= nil, true, "one more after 2 seconds")
    H.eq(s:Allow("Bob", 52), nil, "and no second")
    H.eq(s.count, 2, "two senders")
end)

---------------------------------------------------------------- the channel

H.test("share: the channel is joined behind the player's channels, in no chat window, and says hello once", function()
    local world = World()
    local client = Client(world, { channels = { "General", "Trade", [4] = "LookingForGroup", [6] = "Friends" } })
    local FM, env = Market(client)
    world.Advance(7)
    H.eq(#client.joins, 0, "not at once")
    world.Advance(60)
    H.eq(client.List(), "1 General, 2 Trade, 4 LookingForGroup, 6 Friends, 7 " .. OURS, "behind the last, no number moved")
    H.eq(FM.ShareChannel.Ready(), 7, "ready")
    H.same(client.windows, { { "General", 1 }, {} }, "in no chat window")
    local filter = env.filters.CHAT_MSG_CHANNEL_NOTICE
    H.eq(filter(nil, nil, "YOU_CHANGED", "", "", "7. " .. OURS, "", "", 0, 7, OURS), true, "its notices are dropped")
    H.eq(filter(nil, nil, "YOU_CHANGED", "", "", "8. " .. OURS .. "Hold2", "", "", 0, 8, ""), true, "a placeholder's too")
    H.eq(filter(nil, nil, "YOU_CHANGED", "", "", "1. General", "", "", 0, 1, "General"), false, "no other channel's")
    H.eq(#client.sent, 1, "one message")
    H.same({ client.sent[1].text, client.sent[1].answer }, { "1h6842A:1.235.0?", "Success" }, "the hello, taken at the first try")
    H.eq(ShareLine(FM, "Shared channel:"), "joined as number 7, behind your chat channels", "/ffm share")
    H.eq(ShareLine(FM, "Sent:"), "hello 1; the game's last answer: Success; waiting: 0", "sent")
    H.eq(ShareLine(FM, "Your own that came back:"), "hello 1", "the echo")
    H.eq(ShareLine(FM, "Players heard:"), "0; their versions: none", "you are no other player")
    local joins = #client.joins
    world.Advance(600)
    H.eq(#client.joins, joins, "nothing moves any more")
    -- the player leaves a channel in front: the number may stay; he joins one that lands behind: ours moves behind it
    client.Join("Guildies")
    client.Join("Later")
    client.Join("Latest")
    world.Advance(60)
    local number = client.NumberOf(OURS)
    H.eq(number > client.NumberOf("Latest"), true, "behind the new channel: " .. client.List())
    H.eq(client.List():find("Hold", 1, true), nil, "no placeholder left")
    H.eq(FM.ShareChannel.Ready(), number, "ready there")
    H.eq(#client.sent, 1, "no second hello")
end)

H.test("share: with all 20 channels in use it says so and does not try until one is free", function()
    local world = World()
    local channels = {}
    for i = 1, 20 do channels[i] = "Mine" .. i end
    local client = Client(world, { channels = channels })
    local FM = Market(client)
    world.Advance(900)
    H.eq(#client.joins, 0, "no try")
    H.eq(ShareLine(FM, "Shared channel:"), "not joined: all 20 chat channels are in use; it joins once one is free", "/ffm share")
    H.eq(ShareLine(FM, "Sent:"), "nothing; the game's last answer: none yet; waiting: 0", "nothing sent")
    client.Leave("Mine20")
    world.Advance(60)
    H.eq(client.NumberOf(OURS), 20, "joined on the free number")
end)

H.test("share: a join that never takes is tried five times, a minute apart, then no more", function()
    local world = World()
    local client = Client(world, { noJoin = true })
    local FM = Market(client)
    world.Advance(3600)
    H.eq(#client.joins, 5, "five tries")
    H.eq(ShareLine(FM, "Shared channel:"), "not joined: the game did not let it join; it tries at most 5 times", "/ffm share")
    H.eq(#client.sent, 0, "nothing sent")
end)

H.test("share: nothing is tried in a fight", function()
    local world = World()
    local client = Client(world)
    Market(client)
    client.fighting = true
    world.Advance(300)
    H.eq(#client.joins, 0, "no join in the fight")
    client.fighting = false
    world.Advance(120)
    H.eq(client.NumberOf(OURS), 4, "joined after it")
end)

H.test("share: the marketplace switched off leaves the channel at once, on joins it again", function()
    local world = World()
    local client = Client(world)
    local FM = Market(client)
    world.Advance(60)
    H.eq(client.NumberOf(OURS), 4, "joined")
    FM.SetPartEnabled("market", false)
    world.Advance(5)
    H.eq(client.List(), "1 General, 2 Trade, 3 LocalDefense", "left")
    H.eq(ShareLine(FM, "Shared channel:"), "not joined: the marketplace is disabled", "/ffm share")
    H.eq(FM.ShareSend("h", "1.235.0"), false, "nothing is queued")
    world.Advance(600)
    H.eq(client.NumberOf(OURS), 0, "stays away")
    FM.SetPartEnabled("market", true)
    world.Advance(60)
    H.eq(FM.ShareChannel.Ready(), 4, "joined again")
    H.eq(#client.sent, 1, "the hello was said before")
end)

H.test("share: a login with the marketplace off joins and says nothing", function()
    local world = World()
    local client = Client(world)
    local _, env = Market(client, { settings = { marketEnabled = false } })
    world.Advance(300)
    H.same({ #client.joins, #client.sent, #env.printed }, { 0, 0, 0 }, "nothing")
end)

---------------------------------------------------------------- the answer (FRV-1171)

for name, case in pairs({
    ["not asked yet"] = { asked = false },
    ["an account from an always-on version"] = { saved = { version = 1, settings = {}, realms = {}, shareTold = 1 }, asked = false },
    ["a no"] = { saved = { shareAnswer = { answer = "no", terms = 1 } }, asked = true },
    ["a no to an older text"] = { saved = { shareAnswer = { answer = "no", terms = 0 } }, asked = true },
    ["a yes to an older text"] = { saved = { shareAnswer = { answer = "yes", terms = 0 } }, asked = false },
    ["a yes without its text"] = { saved = { shareAnswer = { answer = "yes" } }, asked = false },
    ["a broken answer"] = { saved = { shareAnswer = true }, asked = false },
}) do
    H.test("share: " .. name .. ": nothing is joined, sent or read, /ffm share says off", function()
        local world = World()
        local client = Client(world, { channels = { "General", [4] = "Friends" } }) -- a gap, which would need placeholders
        local FM, env = Market(client, case.saved, true)
        H.eq(FM.ShareAnswer(), case.asked and "no" or nil, "the answer")
        world.Advance(600)
        client.Join("Later")
        env.FireEvent("ADDON_RESTRICTION_STATE_CHANGED", 5, 0)
        env.FireEvent("CHAT_MSG_ADDON", "ForeverFreeMkt", "1h6842A:1.235.0?", "CHANNEL", "Ann", "", 0, 4, OURS, 0)
        H.eq(FM.ShareSend("h", "1.235.0"), false, "a record is not queued")
        world.Advance(600)
        H.same({ #client.joins, #client.sent, #env.printed }, { 0, 0, 0 }, "no join, no message, nothing in the chat")
        local S = FM.ShareState
        H.same({ S.received, S.dropped, S.senders.count, #S.queue.waiting }, { {}, {}, 0, 0 }, "the message is not read")
        H.same(FM.ShareLines(), {
            { "Sharing market data:", "off" .. (case.asked and "" or " (you have not answered yet)")
                .. ": nothing is sent or received. Turn it on with \"Share market data\" in /ffm options, General" },
            { "Shared channel:", "not joined: sharing is off" },
        }, "/ffm share")
        env.SlashCmdList.FOREVERFREEMARKET("share probe")
        world.Advance(60)
        H.eq(#client.sent, 0, "no test either")
        H.eq(env.printed[1]:find("sharing is off", 1, true) ~= nil, true, env.printed[1])
    end)
end

H.test("share: a yes to a newer text than this version's stays a yes", function()
    local world = World()
    local client = Client(world)
    Market(client, { shareAnswer = { answer = "yes", terms = 9 } }, true)
    world.Advance(60)
    H.eq(client.NumberOf(OURS), 4, "joined")
end)

H.test("share: yes joins at once, no leaves and drops what the others sent, yes again starts anew; no /reload", function()
    local world = World()
    local client = Client(world)
    local FM, env = Market(client, nil, true)
    world.Advance(120)
    H.eq(#client.joins, 0, "not asked")
    FM.SetShareAnswer(true)
    H.same(env.ForeverMarketDB.shareAnswer, { answer = "yes", terms = FM.SHARE_TERMS }, "saved")
    world.Advance(20)
    H.same({ client.NumberOf(OURS), #client.sent }, { 4, 1 }, "joined, the hello said")
    env.FireEvent("CHAT_MSG_ADDON", "ForeverFreeMkt", "1h6842A:1.230.0", "CHANNEL", "Ann", "", 0, 4, OURS, 0)
    H.eq(FM.ShareState.senders.count, 1, "one player heard")
    FM.ShareSend("h", "1.235.0")
    FM.SetShareAnswer(false)
    H.same({ client.leaves[#client.leaves], FM.ShareChannel.Ready() }, { OURS, nil }, "left at once")
    H.same({ FM.ShareState.senders.count, #FM.ShareState.queue.waiting }, { 0, 0 }, "nothing of the others kept, nothing waits")
    H.eq(env.ForeverMarketDB.shareAnswer.answer, "no", "saved")
    local sent, joins = #client.sent, #client.joins
    world.Advance(600)
    H.same({ client.NumberOf(OURS), #client.sent, #client.joins }, { 0, sent, joins }, "it stays away")
    FM.SetShareAnswer(true)
    world.Advance(20)
    H.same({ client.NumberOf(OURS), #client.sent }, { 4, sent + 1 }, "joined again with a new hello")
end)

H.test("share: a no in a fight sends nothing any more and leaves the channel after it", function()
    local world = World()
    local client = Client(world)
    local FM = Market(client)
    world.Advance(60)
    client.fighting = true
    local sent = #client.sent
    FM.SetShareAnswer(false)
    H.eq(FM.ShareSend("h", "1.235.0"), false, "nothing is queued")
    world.Advance(120)
    client.fighting = false
    world.Advance(120)
    H.same({ client.NumberOf(OURS), #client.sent }, { 0, sent }, "left, nothing sent")
end)

H.test("share: a no while a hello waits to be answered or the test runs sends nothing more", function()
    local world = World()
    local client = Client(world)
    local FM, env = Market(client)
    world.Advance(60)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverFreeMkt", "1h6842A:1.230.0?", "CHANNEL", "Ann", "", 0, 4, OURS, 0)
    H.eq(FM.ShareState.answering, true, "an answer is due")
    env.SlashCmdList.FOREVERFREEMARKET("share probe")
    FM.SetShareAnswer(false)
    local sent = #client.sent
    world.Advance(120)
    H.eq(#client.sent, sent, "none")
end)

H.test("share: a yes while the marketplace is off joins once it is on", function()
    local world = World()
    local client = Client(world)
    local FM = Market(client, { settings = { marketEnabled = false } }, true)
    FM.SetShareAnswer(true)
    world.Advance(120)
    H.eq(#client.joins, 0, "not while it is off")
    H.eq(ShareLine(FM, "Shared channel:"), "not joined: the marketplace is disabled", "/ffm share")
    FM.SetPartEnabled("market", true)
    world.Advance(60)
    H.eq(client.NumberOf(OURS), 4, "joined")
end)

---------------------------------------------------------------- with ForeverCampFeatures

for _, order in ipairs({ "market first", "camp first", "camp there long before", "market there long before" }) do
    for _, gaps in ipairs({ false, true }) do
        H.test("share: with ForeverCampFeatures, " .. order .. (gaps and ", free numbers between" or "") .. ": both end joined, nothing moves", function()
            local world = World()
            local mine = gaps and { "General", "Trade", [5] = "LookingForGroup", [9] = "Friends" } or { "General", "Trade", "LocalDefense" }
            local client = Client(world, { channels = mine })
            local FM
            if order == "market first" then
                FM = Market(client)
                Camp(client)
            elseif order == "camp first" then
                Camp(client)
                FM = Market(client)
            elseif order == "camp there long before" then
                Camp(client)
                world.Advance(120)
                H.eq(client.NumberOf(CAMPS) > 0, true, "Camp Features joined")
                FM = Market(client)
            else
                FM = Market(client)
                world.Advance(120)
                Camp(client)
            end
            world.Advance(180)
            local list = client.List()
            H.eq(client.NumberOf(OURS) > 0 and client.NumberOf(CAMPS) > 0, true, "both joined: " .. list)
            for number, name in pairs(mine) do H.eq(client.channels[number], name, "his number " .. number .. " in " .. list) end
            H.eq(list:find("Hold", 1, true), nil, "no placeholder left in " .. list)
            local last = gaps and 9 or 3
            H.eq(client.NumberOf(OURS) > last and client.NumberOf(CAMPS) > last, true, "both behind his: " .. list)
            H.eq(FM.ShareChannel.Ready(), client.NumberOf(OURS), "ready")
            local joins, leaves = #client.joins, #client.leaves
            world.Advance(1800)
            H.same({ #client.joins, #client.leaves, client.List() }, { joins, leaves, list }, "no further move")
        end)
    end
end

---------------------------------------------------------------- two copies

H.test("share: two copies exchange the hello and show each other's version, one answer however many copies", function()
    local world = World()
    local one = Client(world, { name = "Jim" })
    local two = Client(world, { name = "Ann", guid = "Player-6842-00000002", channels = { "General" } })
    two.version = "1.236.0"
    local three = Client(world, { name = "Bob", guid = "Player-6842-00000003" })
    local A = Market(one)
    world.Advance(60)
    local B = Market(two)
    world.Advance(60)
    H.eq(ShareLine(A, "Players heard:"), "1; their versions: 1.236.0 (1)", "the first hears the second")
    H.eq(ShareLine(B, "Players heard:"), "1; their versions: 1.235.0 (1)", "and answers it")
    H.eq(ShareLine(A, "Received:"), "hello 1", "received")
    local before = #one.sent + #two.sent
    local C = Market(three)
    world.Advance(120)
    H.eq(#three.sent, 1, "the third's hello")
    H.eq(#one.sent + #two.sent - before, 1, "one answer from the two")
    H.eq(ShareLine(C, "Players heard:"):sub(1, 1), "1", "heard")
    H.eq(ShareLine(C, "Your own that came back:"), "hello 1", "its own came back")
    local dropped = ShareLine(C, "Dropped:")
    H.eq(dropped, "nothing", "nothing dropped")
end)

H.test("share: another faction's, a strange, a hidden and a whispered message are counted and change nothing", function()
    local world = World()
    local client = Client(world)
    local FM, env = Market(client)
    world.Advance(60)
    local function Get(text, sender, distribution, name)
        env.FireEvent("CHAT_MSG_ADDON", "ForeverFreeMkt", text, distribution or "CHANNEL", sender or "Ann", "", 0, 4, name or OURS, 0)
    end
    Get("1h6842H:1.235.0")
    Get("9whatever")
    Get("1q6842A:x")
    Get("1garbage!")
    Get("1h6842A:1.235.0", "Ann", "WHISPER", "")
    Get("1h6842A:1.235.0", "Ann", "CHANNEL", "Trade")
    local secret = {}
    env.issecretvalue = function(value) return value == secret end
    Get(secret)
    Get("1h6842A:1.235.0", secret)
    env.FireEvent("CHAT_MSG_ADDON", secret, "x", "CHANNEL", "Ann", "", 0, 4, OURS, 0)
    env.FireEvent("CHAT_MSG_ADDON", "OtherPrefix", "x", "CHANNEL", "Ann", "", 0, 4, OURS, 0)
    H.eq(ShareLine(FM, "Dropped:"), "3 malformed, 1 of another protocol version, 1 of an unknown kind, 1 of another realm or faction, "
        .. "2 not from the channel", "each with its reason")
    H.eq(ShareLine(FM, "Received:"), "nothing", "none read")
    for _ = 1, 20 do Get("1h6842A:1.235.0", "Eve") end
    H.eq(ShareLine(FM, "Received:"), "hello 10", "a sender's burst")
    H.eq(ShareLine(FM, "Dropped:"):find("10 over a sender's limit", 1, true) ~= nil, true, "the rest dropped")
end)

---------------------------------------------------------------- lockdown and throttle on the live queue

H.test("share: nothing is sent in a chat lockdown; its end sends what waits", function()
    local world = World()
    local client = Client(world)
    client.lockdown = true
    local FM = Market(client)
    world.Advance(300)
    H.eq(#client.sent, 0, "no message in the lockdown")
    H.eq(ShareLine(FM, "Sent:"), "nothing; the game's last answer: none yet; waiting: 1 (the game does not let AddOns send here)", "/ffm share")
    client.lockdown = false
    client.Fire("ADDON_RESTRICTION_STATE_CHANGED", 5, 0)
    world.Advance(5)
    H.eq(#client.sent, 1, "the hello after it")
    -- the send itself answers with the lockdown: held until its end
    client.answers = { "AddOnMessageLockdown" }
    FM.ShareSend("h", "1.235.0")
    world.Advance(600)
    H.eq(#client.sent, 2, "one try")
    client.Fire("ADDON_RESTRICTION_STATE_CHANGED", 5, 0)
    world.Advance(5)
    H.eq(#client.sent, 3, "again once it is over")
end)

H.test("share: a throttled hello is tried again later, an account that may not send stops after five", function()
    local world = World()
    local client = Client(world)
    client.answers = { "ChannelThrottle", "AddonMessageThrottle" }
    Market(client)
    world.Advance(300)
    H.eq(#client.sent, 3, "two throttles, then taken")
    H.eq(client.sent[2].at - client.sent[1].at >= 30, true, "30 seconds after the first")
    H.eq(client.sent[3].at - client.sent[2].at >= 60, true, "60 after the second")

    local trial = Client(World())
    trial.answer = "GeneralError"
    local trialWorld = World()
    trial = Client(trialWorld)
    trial.answer = "GeneralError"
    local FM = Market(trial)
    trialWorld.Advance(7200)
    H.eq(#trial.sent, 5, "five tries in two hours")
    H.eq(ShareLine(FM, "Sent:"), "nothing; the game's last answer: GeneralError; waiting: 1 (the game refused it too often; tried again after the next join)",
        "/ffm share")
end)

---------------------------------------------------------------- nothing in the chat

for name, saved in pairs({
    ["a first login"] = {},
    ["a login that read the line of 1.235"] = { shareTold = 1 },
    ["a login after an update"] = { shareTold = 0 },
    ["a login after a version with a higher number"] = { shareTold = 7 },
}) do
    H.test("share: " .. name .. " writes nothing into the chat, the old mark goes", function()
        local world = World()
        local client = Client(world)
        local FM, env = Market(client, next(saved) and saved or nil)
        H.eq(FM.db.shareTold, nil, "the mark")
        world.Advance(600)
        H.same({ #client.joins > 0, #client.sent }, { true, 1 }, "joined and said hello")
        H.same(env.printed, {}, "the chat")
        H.eq(FM.db.shareTold, nil, "no mark made")
    end)
end

---------------------------------------------------------------- /ffm share

H.test("share: /ffm share prints its lines without a name, a wrong word is an error", function()
    local world = World()
    local client = Client(world)
    local _, env = Market(client)
    world.Advance(60)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverFreeMkt", "1h6842A:1.230.0", "CHANNEL", "Zaphod", "", 0, 4, OURS, 0)
    env.printed = {}
    env.SlashCmdList.FOREVERFREEMARKET("share")
    H.eq(#env.printed, 9, "nine lines")
    H.eq(env.printed[1]:find("on. Turn it off with \"Share market data\" in /ffm options, General", 1, true) ~= nil, true, env.printed[1])
    H.eq(table.concat(env.printed):find("Zaphod", 1, true), nil, "no name")
    env.printed = {}
    env.SlashCmdList.FOREVERFREEMARKET("share now")
    H.eq(#env.printed, 1, "one line")
    H.eq(env.printed[1]:find("Invalid argument 'now' for 'share'", 1, true) ~= nil, true, "the error")
end)

H.test("share: /ffm share probe finds where the game stops and which bytes come back", function()
    local world = World()
    local client = Client(world)
    local FM, env = Market(client)
    env.printed = {}
    env.SlashCmdList.FOREVERFREEMARKET("share probe")
    H.eq(env.printed[1]:find("not joined", 1, true) ~= nil, true, "not without the channel")
    world.Advance(60)
    env.printed = {}
    client.sent = {}
    for i = 1, 10 do client.answers[i] = "Success" end
    client.answers[11] = "ChannelThrottle"
    env.SlashCmdList.FOREVERFREEMARKET("share probe")
    H.eq(#client.sent, 11, "until the first refusal")
    H.eq(client.sent[1].prefix ~= "ForeverFreeMkt", true, "on a prefix no other copy reads")
    FM.ShareSend("h", "1.235.0")
    world.Advance(45)
    H.eq(env.printed[#env.printed - 1]:find("10 taken, message 11 was answered with ChannelThrottle; 10 came back", 1, true) ~= nil, true,
        env.printed[#env.printed - 1])
    H.eq(env.printed[#env.printed]:find("every one came back", 1, true) ~= nil, true, env.printed[#env.printed])
    local bytes = {}
    for _, message in ipairs(client.sent) do
        if message.text:find("^%d+b%d+:") then
            for char in message.text:match(":(.*)$"):gmatch(".") do bytes[char] = true end
        end
        H.eq(#message.text <= 255, true, "short enough")
    end
    local count = 0
    for _ in pairs(bytes) do count = count + 1 end
    H.eq(count, 255, "every byte value but 0")
    H.eq(client.sent[#client.sent].prefix, "ForeverFreeMkt", "the queue goes on after the test")
    env.printed = {}
    env.SlashCmdList.FOREVERFREEMARKET("share probe")
    H.eq(env.printed[1]:find("wait", 1, true) ~= nil, true, "not again at once")
    H.eq(FM.ShareState.senders.count, 0, "the test counts as no player")
end)
