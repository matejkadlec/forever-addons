local H = require("harness")

-- ForeverCampFeatures loaded whole on stubs, the three ways of finding objects driven end to end: in range
-- (a recipe's requirement met), hover (a world tooltip), placed by you (your cast), shared (an AddOn message),
-- then the alert (TomTom waypoint or chat line), the sharing route, expiry, zones and the slash commands.
-- The client's answers are faked here; whether the live client gives them like this is the in-game test's job.

local FILES = { "JimsForeverSettings.lua", "Locale.lua", "Data.lua", "Core.lua", "SettingsList.lua",
    "ForeverCampFeatures.lua", "Alert.lua", "Detect.lua", "Share.lua", "SettingsPanel.lua" }
local IRONFORGE, DUN_MOROGH, STORMWIND = 1455, 1426, 1453
local IRON_OVEN_PLACE = 1300001 -- a placement spell ID made up for the test
local LOBSTER_STEW = 18245

-- Load the AddOn with the faked client; returns ns, env and what the fakes recorded
local function Load(options)
    options = options or {}
    local ns, env = H.LoadAddon("addons/ForeverCampFeatures", FILES)
    local seen = { sent = {}, waypoints = {}, crazy = {}, removed = {}, sounds = {}, joined = {}, arrow = {}, swaps = {},
        windowRemoved = {}, held = {} }
    env.clock = 1795400000
    -- what a /reload finds in SavedVariables
    env.ForeverCampFeaturesSettings = options.saved
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.C_Timer.NewTicker = function(_, fn) env.tick = fn return { Cancel = function() env.tick = nil end } end
    -- options.timed: the timers keep their delays and nothing has run when Load returns; env.Advance(seconds) lets the
    -- time pass, 4 checks a second, each after the timers that are due (the seconds before the channel is joined)
    if options.timed then
        local queue = {}
        env.C_Timer.After = function(delay, callback) queue[#queue + 1] = { at = env.clock + delay, callback = callback } end
        env.Advance = function(seconds)
            for _ = 1, seconds * 4 do
                env.clock = env.clock + 0.25
                local waiting = queue
                queue = {}
                for _, timer in ipairs(waiting) do
                    if timer.at <= env.clock then timer.callback() else queue[#queue + 1] = timer end
                end
                if env.tick then env.tick() end
            end
        end
    end
    env.Enum = {
        UIMapType = { Zone = 3, Dungeon = 4, Micro = 5 },
        RecipeRequirementType = { SpellFocus = 0, Totem = 1, Area = 2 },
        TooltipDataType = { Unit = 2, Object = 4 },
        SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3, InvalidChannel = 7, NotInGuild = 10 },
        RegisterAddonMessagePrefixResult = { Success = 0 },
        AddOnRestrictionType = { Chat = 5 }
    }
    -- maps: Ironforge, Dun Morogh, Stormwind (1000 x 500 yards each)
    env.maps[IRONFORGE] = { name = "Ironforge", mapType = 3 }
    env.maps[DUN_MOROGH] = { name = "Dun Morogh", mapType = 3 }
    env.maps[STORMWIND] = { name = "Stormwind City", mapType = 3 }
    env.playerMap, env.px, env.py = IRONFORGE, 0.385, 0.736
    env.C_Map.GetPlayerMapPosition = function(map)
        if map == env.playerMap and env.px then
            return { GetXY = function() return env.px, env.py end }
        end
    end
    env.C_Map.GetMapWorldSize = function() return 1000, 500 end
    -- spells and items of the camp objects
    env.C_Spell = {
        GetSpellName = function(id)
            return ({ [LOBSTER_STEW] = "Lobster Stew", [1263067] = "Iron Oven", [IRON_OVEN_PLACE] = "Iron Oven",
                [1263031] = "Tanning Rack" })[id]
        end,
        IsSpellUsable = function() return false, false end,
        GetSpellDescription = function() return "Places an Iron Oven for 15 min." end
    }
    env.C_Item = {
        GetItemNameByID = function(id) return id == 279982 and "Iron Oven" or nil end,
        GetItemSpell = function(id) if id == 279982 then return "Iron Oven", IRON_OVEN_PLACE end end,
        RequestLoadItemDataByID = function() end
    }
    -- the profession API: requirements per recipe, set by the test
    env.requirements = {}
    env.C_TradeSkillUI = {
        GetRecipeRequirements = function(id) return env.requirements[id] or {} end,
        GetRecipeInfo = function(id) if env.requirements[id] then return { learned = true } end end,
        GetFilteredRecipeIDs = function() return {} end,
        IsDataSourceChanging = function() return false end
    }
    env.C_TooltipInfo = { GetWorldCursor = function() return env.cursor end }
    -- chat: the player's channels by number (General, Trade, LocalDefense, LookingForGroup unless the test gives
    -- others), the AddOn's channel in env.channel (0 while not joined); a temporary join takes the first free number,
    -- so 5 here, and the AddOn's placeholders (FRV-1150) are in env.holds by number. options.oldChannel: an earlier version's permanent channel the game joined at login as number 1
    env.others = options.channels or { "General", "Trade", "LocalDefense", "LookingForGroup" }
    env.channel = 0
    env.holds = options.holds or {}
    if options.oldChannel then
        local shifted = {}
        for number, name in pairs(env.others) do shifted[number + 1] = name end
        env.others, env.channel = shifted, 1
    end
    -- options.joinedAs: the temporary channel the AddOn joined before a /reload, still joined
    if options.joinedAs then env.channel = options.joinedAs end
    local function NumberOf(name)
        if name == "ForeverCampFeatures" then return env.channel end
        for number, hold in pairs(env.holds) do
            if hold == name then return number end
        end
        return 0
    end
    local function NameOn(number)
        return env.others[number] or env.holds[number] or (env.channel == number and "ForeverCampFeatures") or nil
    end
    env.GetChannelName = function(name) return NumberOf(name) end
    env.GetChannelList = function()
        local list = {}
        for number = 1, 20 do
            local name = NameOn(number)
            if name then
                list[#list + 1], list[#list + 2], list[#list + 3] = number, name, false
            end
        end
        return unpack(list)
    end
    -- what the server does with a join or a leave: at once, or with options.live (and timed) half a second later with the
    -- client's events, the channel carrying messages only half a second after that
    env.carries = true
    local function Serve(change)
        if not options.live then return change() end
        env.C_Timer.After(0.5, function()
            change()
            env.FireEvent("CHANNEL_UI_UPDATE")
            env.FireEvent("CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED")
        end)
    end
    -- any channel joined takes the first free number, none when all 20 are taken
    env.JoinFree = function(name)
        for number = 1, 20 do
            if not NameOn(number) then
                if name == "ForeverCampFeatures" then
                    env.channel = number
                    if options.live then
                        env.carries = false
                        env.C_Timer.After(0.5, function() env.carries = true end)
                    end
                elseif name:find("^ForeverCampFeaturesHold") then
                    env.holds[number] = name
                else
                    env.others[number] = name
                end
                return
            end
        end
    end
    env.JoinTemporaryChannel = function(name)
        local isHold = name ~= "ForeverCampFeatures"
        local joins = isHold and seen.held or seen.joined
        joins[#joins + 1] = name
        if options.blockJoin then
            -- the game answers a protected call so
            env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverCampFeatures", "JoinTemporaryChannel()")
            return
        end
        -- options.noChannel: the channel's join does not take, options.noHold: a placeholder's
        if not options[isHold and "noHold" or "noChannel"] then
            Serve(function()
                if NumberOf(name) == 0 then env.JoinFree(name) end
                -- env.onJoin: what the player or the game does right after a join
                if env.onJoin then env.onJoin(name) end
            end)
        end
        return 1, name
    end
    -- the permanent join an earlier version used must never be called again
    env.JoinPermanentChannel = function() error("JoinPermanentChannel called") end
    env.LeaveChannelByName = function(name)
        if name == "ForeverCampFeatures" then seen.left = (seen.left or 0) + 1 end
        if options.leaveIgnored then return end
        Serve(function()
            local number = NumberOf(name)
            if name == "ForeverCampFeatures" then env.channel = 0 else env.holds[number] = nil end
        end)
    end
    -- the chat windows' saved channels, and the chat filters the AddOn adds
    env.NUM_CHAT_WINDOWS = 2
    env.windowChannels = options.windowChannels or { { "General", 1 }, {} }
    env.GetChatWindowChannels = function(window) return unpack(env.windowChannels[window] or {}) end
    env.RemoveChatWindowChannel = function(window, name)
        seen.windowRemoved[#seen.windowRemoved + 1] = window .. ":" .. name
        local list, kept = env.windowChannels[window], {}
        for i = 1, #list, 2 do
            if list[i] ~= name then kept[#kept + 1], kept[#kept + 2] = list[i], list[i + 1] end
        end
        env.windowChannels[window] = kept
    end
    env.chatFilters = {}
    env.ChatFrameUtil = {
        AddMessageEventFilter = function(event, filter) env.chatFilters[event] = filter end
    }
    env.restricted = false
    env.C_ChatInfo = {
        RegisterAddonMessagePrefix = function() return 0 end,
        -- env.refusal: the result of a message the game does not take
        SendAddonMessage = function(prefix, text, distribution, target)
            local refusal = env.refusal
            if distribution == "CHANNEL" and (env.noCarry or not env.carries or target ~= tostring(env.channel)) then
                refusal = 7
            end
            if refusal then
                seen.refused = (seen.refused or 0) + 1
                return refusal
            end
            seen.sent[#seen.sent + 1] = { prefix = prefix, text = text, distribution = distribution, target = target }
            return 0
        end,
        AreOutgoingAddonChatMessagesRestricted = function() return env.restricted end,
        InChatMessagingLockdown = function() return false end,
        GetGeneralChannelLocalID = function()
            for number, name in pairs(env.others) do
                if name == "General" then return number end
            end
        end
    }
    -- the chat settings' reorder: the channels on two numbers change places. With a free number it does nothing, as seen
    -- in game (FRV-1150) with the one after the last channel; options.freeSwaps: a client where it does
    if not options.noSwap then
        env.C_ChatInfo.SwapChatChannelsByChannelIndex = function(first, second)
            seen.swaps[#seen.swaps + 1] = first .. "<>" .. second
            if not options.freeSwaps and not (NameOn(first) and NameOn(second)) then return end
            local a, b = env.others[first], env.others[second]
            env.others[first], env.others[second] = b, a
            if env.channel == first then
                env.channel = second
            elseif env.channel == second then
                env.channel = first
            end
        end
    end
    env.inGuild = false
    env.IsInGuild = function() return env.inGuild end
    env.IsInGroup = function() return false end
    env.IsInRaid = function() return false end
    env.UnitGUID = function() return "Player-6842-00CB83C3" end
    env.SOUNDKIT = { RAID_WARNING = 8959, READY_CHECK = 8960 }
    env.PlaySound = function(kit) seen.sounds[#seen.sounds + 1] = kit end
    if not options.noTomTom then
        -- TomTom as far as the AddOn uses it (read from TomTom 4.4.1): the same map, place and title give the
        -- waypoint it already holds, a removed one is no longer valid, and its own arrow switch is in its profile.
        -- seen.Drop removes a waypoint the way TomTom does by itself when you arrive at it
        local held = {}
        local function Forget(uid)
            for key, waypoint in pairs(held) do
                if waypoint == uid then held[key] = nil end
            end
        end
        env.TomTom = {
            profile = { arrow = { enable = true } },
            AddWaypoint = function(_, map, x, y, opts)
                if env.tomTomError then error(env.tomTomError, 0) end
                if env.tomTomRefuses then return nil end
                local key = table.concat({ map, x, y, tostring(opts.title) }, ":")
                if not held[key] then
                    held[key] = { map, x, y, title = opts.title }
                    seen.waypoints[#seen.waypoints + 1] = held[key]
                    seen.crazy[#seen.waypoints] = opts.crazy
                end
                return held[key]
            end,
            IsValidWaypoint = function(_, uid)
                for _, waypoint in pairs(held) do
                    if waypoint == uid then return true end
                end
                return false
            end,
            RemoveWaypoint = function(_, uid)
                seen.removed[#seen.removed + 1] = uid
                Forget(uid)
            end,
            -- the arrow's target, as TomTom's SetCrazyArrow takes it
            SetCrazyArrow = function(_, uid, distance, title)
                seen.arrow[#seen.arrow + 1] = { uid = uid, distance = distance, title = title }
            end
        }
        seen.Drop = Forget
        -- the titles of the waypoints TomTom holds now, A-Z
        seen.Held = function()
            local titles = {}
            for _, waypoint in pairs(held) do titles[#titles + 1] = waypoint.title end
            table.sort(titles)
            return titles
        end
    end
    env.FireEvent("ADDON_LOADED", "ForeverCampFeatures")
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    -- options.atLogin: what the test does in the seconds after entering the world, before any check ran
    if options.atLogin then options.atLogin(ns, env, seen) end
    env.FlushTimers()
    -- what the login printed, kept apart so each test reads only its own lines
    env.loginPrinted = env.printed
    env.printed = {}
    return ns, env, seen
end

-- The chat lines that contain a text
local function Printed(env, text)
    local found = {}
    for _, line in ipairs(env.printed) do
        if line:find(text, 1, true) then found[#found + 1] = line end
    end
    return found
end

-- A moment later than a burst of alerts (FRV-265): the next alert plays its sound again, and the chat lines of the
-- burst before are printed
local function Later(env)
    env.clock = env.clock + 2
    env.FlushTimers()
end

-- Walk into another zone and back, a moment later than the alert before
local function LeaveAndReturn(env, home)
    Later(env)
    env.playerMap = home == DUN_MOROGH and IRONFORGE or DUN_MOROGH
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    env.playerMap = home
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
end

-- The Iron Oven is in range for Lobster Stew
local function OvenInRange(env, met)
    env.requirements[LOBSTER_STEW] = { { name = "Iron Oven", met = met, type = 0 } }
end

H.test("the AddOn loads without a line of its own, registers its prefix and joins its channel after entering the world", function()
    local ns, env, seen = Load()
    -- the shared JimsForeverAddOns.lua prints the one [JFA] login line (FRV-177)
    H.same(env.loginPrinted, {}, "nothing printed at login")
    H.eq(env.ForeverCampFeaturesSettings.enabled, true, "enabled by default")
    H.same(seen.joined, { "ForeverCampFeatures" }, "channel joined once")
    H.eq(env.tick ~= nil, true, "the once-a-second check runs")
    H.eq(ns.ObjectName(ns.OBJECT_BY_KEY.ironoven), "Iron Oven", "name from the client")
end)

H.test("in range: an Iron Oven a known recipe needs alerts once with a waypoint and is shared", function()
    local ns, env, seen = Load()
    OvenInRange(env, true)
    env.tick()
    H.eq(#seen.waypoints, 1, "waypoint")
    H.same(seen.waypoints[1], { IRONFORGE, 0.385, 0.736, title = "Iron Oven" }, "waypoint place")
    H.eq(#seen.sounds, 1, "sound")
    H.eq(#seen.sent, 1, "shared")
    H.same(seen.sent[1], { prefix = "ForeverCampFeat", text = "1,ironoven,1455,385,736,s,0", distribution = "CHANNEL",
        target = "5" }, "message")
    -- a second later it is still in range: no second alert, no second message
    env.clock = env.clock + 1
    env.tick()
    H.eq(#seen.waypoints, 1, "still one waypoint")
    H.eq(#seen.sent, 1, "still one message")
    H.eq(#ns.Known(), 1, "one known oven")
    H.eq(ns.Known()[1].time, env.clock, "the sighting is a second newer")
    -- still there 5 minutes later: shared again for players who came since, still no second alert
    env.clock = env.clock + 299
    env.tick()
    H.eq(#seen.sent, 2, "shared again after 5 minutes")
    H.eq(seen.sent[2].text, "1,ironoven,1455,385,736,s,0", "the latest sighting")
    H.eq(#seen.waypoints, 1, "no second alert")
end)

H.test("in range without TomTom: the coordinates go to the chat", function()
    local _, env = Load({ noTomTom = true })
    OvenInRange(env, true)
    env.tick()
    H.eq(#Printed(env, "Iron Oven in range"), 0, "the chat line waits for the end of the burst")
    env.FlushTimers()
    H.eq(#Printed(env, "Iron Oven in range at 38.5, 73.6, Ironforge"), 1, "chat line")
end)

H.test("in range: a requirement not met, a secret answer and combat find nothing", function()
    local ns, env, seen = Load()
    OvenInRange(env, false)
    env.tick()
    H.eq(#ns.Known(), 0, "not met")
    local secret = {}
    env.issecretvalue = function(value) return value == secret end
    OvenInRange(env, secret)
    env.tick()
    H.eq(#ns.Known(), 0, "secret met flag")
    OvenInRange(env, true)
    env.InCombatLockdown = function() return true end
    env.tick()
    H.eq(#ns.Known(), 0, "in combat")
    H.eq(#seen.sent, 0, "nothing sent")
end)

H.test("in range: a recipe read from the profession window adds its spell focus as a probe", function()
    local ns, env = Load()
    -- Arcanite Reaper needs the Master Forge; the window lists it
    env.requirements[16994] = { { name = "Master Forge", met = false, type = 0 }, { name = "Cooking Fire", met = true, type = 0 } }
    env.C_TradeSkillUI.GetFilteredRecipeIDs = function() return { 16994 } end
    env.FireEvent("TRADE_SKILL_SHOW")
    env.FlushTimers()
    local foci = env.ForeverCampFeaturesSettings.chars["Player-6842-00CB83C3"].foci
    H.eq(foci["Master Forge"], 16994, "Master Forge's recipe")
    H.eq(foci["Cooking Fire"], 16994, "Cooking Fire is kept for /fcf debug")
    env.tick()
    H.eq(#ns.Known(), 0, "a Cooking Fire is no camp object, the forge is not met")
    env.requirements[16994][1].met = true
    env.tick()
    H.eq(ns.Known()[1].key, "masterforge", "the forge in range")
end)

H.test("in range: an Anvil is never found this way (city anvils answer the same)", function()
    local ns, env = Load()
    env.requirements[LOBSTER_STEW] = { { name = "Anvil", met = true, type = 0 } }
    env.tick()
    H.eq(#ns.Known(), 0, "no anvil")
end)

H.test("in range: a flask's \"Alchemy Lab\" finds the Alchemy Laboratory, whose probe it is (FRV-527)", function()
    local ns, env, seen = Load()
    local TITANS = 17635
    env.requirements[TITANS] = { { name = "Alchemy Lab", met = false, type = 0 } }
    env.tick()
    H.eq(#ns.Known(), 0, "not met")
    env.requirements[TITANS][1].met = true
    env.tick()
    H.eq(#ns.Known(), 1, "found")
    H.eq(ns.Known()[1].key, "alchemylab", "the Laboratory")
    H.eq(seen.sent[1].text, "1,alchemylab,1455,385,736,s,0", "shared like any find in range")
    -- /fcf debug counts the flask's requirement as a camp object once the window listed the flask
    env.C_TradeSkillUI.GetFilteredRecipeIDs = function() return { TITANS } end
    env.FireEvent("TRADE_SKILL_SHOW")
    env.FlushTimers()
    env.tick()
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Requirements of your recipes: Alchemy Lab (?)"), 1, "the debug line")
    H.eq(#Printed(env, "(no camp object)"), 0, "tracked")
end)

H.test("in range: a name the client hides still finds the probe's object; a second spell focus or no probe finds nothing", function()
    local ns, env = Load()
    local secret = {}
    env.issecretvalue = function(value) return value == secret end
    env.requirements[17636] = { { name = secret, met = true, type = 0 } }
    env.tick()
    H.eq(#ns.Known(), 1, "found with a hidden name")
    H.eq(ns.Known()[1].key, "alchemylab", "the probe's object")
    -- a probe with two spell foci: the name that matches nothing is not taken for its object
    ns, env = Load()
    env.requirements[17635] = { { name = "Alchemy Lab", met = true, type = 0 }, { name = "Cooking Fire", met = false, type = 0 } }
    env.tick()
    H.eq(#ns.Known(), 0, "two spell foci")
    -- a recipe of yours that needs "Alchemy Lab" and is no probe adds no probe
    ns, env = Load()
    env.requirements[99999] = { { name = "Alchemy Lab", met = true, type = 0 } }
    env.C_TradeSkillUI.GetFilteredRecipeIDs = function() return { 99999 } end
    env.FireEvent("TRADE_SKILL_SHOW")
    env.FlushTimers()
    env.tick()
    H.eq(#ns.Known(), 0, "no probe")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Alchemy Lab (?) (no camp object)"), 1, "not a camp object to /fcf debug")
    -- the hover takes no spell focus name: a world object named "Alchemy Lab" is no Laboratory
    env.cursor = { type = 4, lines = { { leftText = "Alchemy Lab" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    H.eq(#ns.Known(), 0, "no hover find")
end)

H.test("placed: a gathering profession's camp object is found by its placement, and crafting it is none (FRV-527)", function()
    local ns, env = Load()
    -- the Greenhouse's recipe (1262980) crafts the item; its use (1307248) places the object
    env.C_Spell.GetSpellName = function(id) return (id == 1262980 or id == 1307248) and "Greenhouse" or nil end
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 1262980)
    H.eq(#ns.Known(), 0, "the recipe places nothing")
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", 1307248)
    H.eq(#ns.Known(), 1, "the placement")
    H.eq(ns.Known()[1].key, "greenhouse", "the Greenhouse")
end)

H.test("hover: a tracked object's world tooltip alerts with a waypoint where you stood and is not shared (FRV-183)", function()
    local ns, env, seen = Load()
    env.cursor = { type = 4, lines = { { leftText = "Tanning Rack" }, { leftText = "Leatherworking" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    H.eq(#seen.sounds, 1, "the alert")
    H.same(seen.waypoints, { { IRONFORGE, 0.385, 0.736, title = "Tanning Rack (seen from here)" } },
        "its waypoint is where you stood, and says so")
    H.eq(#Printed(env, "Tanning Rack in sight"), 0, "no coordinates in the chat")
    H.eq(#seen.sent, 0, "not shared")
    H.eq(ns.Known()[1].source, "hover", "source")
    -- the same rack again: no second alert
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    H.eq(#seen.sounds, 1, "one alert")
    H.eq(#seen.waypoints, 1, "one waypoint")
end)

H.test("hover without TomTom: the coordinates go to the chat", function()
    local _, env = Load({ noTomTom = true })
    env.cursor = { type = 4, lines = { { leftText = "Tanning Rack" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    env.FlushTimers()
    H.eq(#Printed(env, "Tanning Rack in sight near 38.5, 73.6, Ironforge"), 1, "chat line")
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    Later(env)
    H.eq(#Printed(env, "Tanning Rack in sight"), 1, "one alert")
end)

H.test("hover: a find that is later in range takes its waypoint to the exact place without a second alert (FRV-183)", function()
    local ns, env, seen = Load()
    env.cursor = { type = 4, lines = { { leftText = "Tanning Rack" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    H.eq(seen.waypoints[1].title, "Tanning Rack (seen from here)", "the hover's waypoint")
    -- 20 yards on, a recipe that needs the rack says it is in range
    env.px = 0.405
    env.requirements[LOBSTER_STEW] = { { name = "Tanning Rack", met = true, type = 0 } }
    env.tick()
    H.eq(#ns.Known(), 1, "the same rack")
    H.eq(#seen.sounds, 1, "no second alert")
    H.eq(seen.removed[1], seen.waypoints[1], "the waypoint of where you stood is gone")
    H.same(seen.waypoints[2], { IRONFORGE, 0.405, 0.736, title = "Tanning Rack" }, "the exact place, the plain name")
    env.clock = env.clock + 1
    env.tick()
    H.eq(#seen.waypoints, 2, "it stays there")
    -- in range right where you hovered it: the place is the same, the name loses its note
    ns, env, seen = Load()
    env.cursor = { type = 4, lines = { { leftText = "Tanning Rack" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    env.requirements[LOBSTER_STEW] = { { name = "Tanning Rack", met = true, type = 0 } }
    env.tick()
    H.same(seen.waypoints[2], { IRONFORGE, 0.385, 0.736, title = "Tanning Rack" }, "the same place, the plain name")
    H.eq(#seen.sounds, 1, "still one alert")
    -- a waypoint the player removed in TomTom is not put back by the next move
    ns, env, seen = Load()
    env.cursor = { type = 4, lines = { { leftText = "Tanning Rack" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    seen.Drop(seen.waypoints[1])
    env.px = 0.405
    env.requirements[LOBSTER_STEW] = { { name = "Tanning Rack", met = true, type = 0 } }
    env.tick()
    H.eq(#seen.waypoints, 1, "not set again without an alert")
end)

H.test("hover: a player or a pet named like a camp feature is none, a creature or an object is (FRV-1008)", function()
    local ns, env, seen = Load()
    local function Point(cursor)
        env.cursor = cursor
        env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
        env.tick()
    end
    Point({ type = 2, guid = "Player-6842-00AAAAAA", lines = { { leftText = "Iron Oven" } } })
    Point({ type = 2, guid = "Pet-0-3299-0-12-1201-0A00B1C2D3", lines = { { leftText = "Loom" } } })
    Point({ type = 2, lines = { { leftText = "Loom" } } })
    -- a type or a GUID the client hides
    local secret = {}
    env.issecretvalue = function(value) return value == secret end
    Point({ type = secret, guid = "Creature-0-3299-0-12-1300050-0000A1B2C3", lines = { { leftText = "Loom" } } })
    Point({ type = 2, guid = secret, lines = { { leftText = "Loom" } } })
    H.eq(#ns.Known(), 0, "nothing found")
    H.eq(#seen.sounds, 0, "no alert")
    H.eq(#seen.waypoints, 0, "no waypoint")
    Point({ type = 2, guid = "Creature-0-3299-0-12-1300050-0000A1B2C3", lines = { { leftText = "Repair Bot" } } })
    H.eq(#ns.Known(), 1, "a creature with a feature's name")
    -- the player "Iron Oven" steps aside and the oven behind comes under the cursor without an event
    Point({ type = 2, guid = "Player-6842-00AAAAAA", lines = { { leftText = "Iron Oven" } } })
    H.eq(#ns.Known(), 1, "the player again")
    env.cursor = { type = 4, lines = { { leftText = "Iron Oven" } } }
    env.tick()
    H.eq(#ns.Known(), 2, "the oven")
end)

-- The texts sent on a route
local function SentOn(seen, distribution)
    local texts = {}
    for _, message in ipairs(seen.sent) do
        if message.distribution == distribution then texts[#texts + 1] = message.text end
    end
    return texts
end

-- The world for two maps side by side, 1000 x 500 yards each: Dun Morogh's x = 1 is Ironforge's x = 0; Stormwind has
-- no world position
local function FakeWorld(env)
    env.CreateVector2D = function(x, y) return { GetXY = function() return x, y end } end
    env.C_Map.GetWorldPosFromMapPos = function(map, position)
        local x, y = position:GetXY()
        local left = ({ [DUN_MOROGH] = 0, [IRONFORGE] = 1000 })[map]
        if left then
            return 0, env.CreateVector2D(left + x * 1000, y * 500)
        end
    end
end

-- Step to a place of another map, as the next check sees it
local function Step(env, map, x)
    Later(env)
    env.playerMap, env.px = map, x
    env.tick()
end

H.test("two maps: an oven you point at from outside the gate and walk up to inside is one oven (FRV-1009)", function()
    local ns, env, seen = Load()
    FakeWorld(env)
    Step(env, DUN_MOROGH, 0.97)
    env.cursor = { type = 4, lines = { { leftText = "Iron Oven" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    H.same(seen.waypoints[1], { DUN_MOROGH, 0.97, 0.736, title = "Iron Oven (seen from here)" }, "seen from outside")
    env.cursor = nil
    OvenInRange(env, true)
    Step(env, IRONFORGE, 0.02) -- 50 yards on
    H.eq(#ns.Known(), 1, "one oven")
    H.eq(#seen.sounds, 1, "one alert")
    H.eq(seen.removed[1], seen.waypoints[1], "the waypoint outside is gone")
    H.same(seen.waypoints[2], { IRONFORGE, 0.02, 0.736, title = "Iron Oven" }, "the exact place")
    env.printed = {}
    env.SlashCmdList.FCF("")
    H.eq(#Printed(env, "Iron Oven"), 1, "one line in the list")
    -- back out of the gate, still in range: still one, on the map you are on, its waypoint too
    Step(env, DUN_MOROGH, 0.995)
    H.eq(#seen.sounds, 1, "still one alert")
    H.eq(ns.Known()[1].map, DUN_MOROGH, "in the zone you are in")
    H.same(seen.waypoints[3], { DUN_MOROGH, 0.995, 0.736, title = "Iron Oven" }, "moved along")
    H.eq(#seen.removed, 2, "one waypoint left")
end)

H.test("two maps: a move to the same coordinates of the other map moves the waypoint too (FRV-1009)", function()
    local _, env, seen = Load()
    FakeWorld(env)
    -- the two maps lie on top of each other
    env.C_Map.GetWorldPosFromMapPos = function(_, position) return 0, position end
    OvenInRange(env, true)
    Step(env, DUN_MOROGH, 0.5)
    Step(env, IRONFORGE, 0.5)
    H.same(seen.waypoints[2], { IRONFORGE, 0.5, 0.736, title = "Iron Oven" }, "the new map")
    H.eq(#seen.sounds, 1, "one alert")
end)

H.test("two maps: another player's report and your own find are one oven, in either order (FRV-1009)", function()
    -- reported inside, not alerted yet since you are outside; in range from outside
    local ns, env, seen = Load()
    FakeWorld(env)
    Step(env, DUN_MOROGH, 0.99)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,ironoven,1455,10,736,s,5", "CHANNEL", "Other")
    H.eq(#seen.sounds, 0, "the report is of the other zone")
    OvenInRange(env, true)
    env.tick()
    H.eq(#ns.Known(), 1, "one oven")
    H.eq(#seen.sounds, 1, "your find alerts it")
    H.eq(#seen.waypoints, 1, "one waypoint")
    Step(env, IRONFORGE, 0.01)
    H.eq(#seen.sounds, 1, "not again inside")
    -- found first, reported from the other side later
    ns, env, seen = Load()
    FakeWorld(env)
    OvenInRange(env, true)
    Step(env, DUN_MOROGH, 0.99)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,ironoven,1455,10,736,s,0", "CHANNEL", "Other")
    OvenInRange(env, false)
    Step(env, IRONFORGE, 0.05)
    H.eq(#ns.Known(), 1, "one oven")
    H.eq(#seen.sounds, 1, "one alert")
end)

H.test("two maps: an oven in range from both sides is told to the players of both, once each in 5 minutes (FRV-1009)", function()
    local ns, env, seen = Load()
    FakeWorld(env)
    OvenInRange(env, true)
    Step(env, DUN_MOROGH, 0.99)
    H.eq(#seen.sent, 1, "outside")
    H.eq(seen.sent[1].text, "1,ironoven,1426,990,736,s,0", "with the map outside")
    Step(env, IRONFORGE, 0.01)
    H.eq(#seen.sent, 2, "inside")
    H.eq(seen.sent[2].text, "1,ironoven,1455,10,736,s,0", "with the map inside")
    Step(env, DUN_MOROGH, 0.99)
    Step(env, IRONFORGE, 0.01)
    H.eq(#seen.sent, 2, "nothing for walking back and forth")
    env.clock = env.clock + 300
    env.tick()
    H.eq(#seen.sent, 3, "again after 5 minutes at it")
    H.eq(#ns.Known(), 1, "one oven")
    -- the chat lockdown holds the second map's report until it is over
    ns, env, seen = Load()
    FakeWorld(env)
    OvenInRange(env, true)
    Step(env, DUN_MOROGH, 0.99)
    env.C_ChatInfo.InChatMessagingLockdown = function() return true end
    Step(env, IRONFORGE, 0.01)
    H.eq(#seen.sent, 1, "held back")
    OvenInRange(env, false)
    env.C_ChatInfo.InChatMessagingLockdown = function() return false end
    env.tick()
    H.eq(#seen.sent, 2, "sent afterwards, also when you left it")
end)

H.test("two maps: an oven reported over the border alerts when you see it from here or it is reported here (FRV-1009)", function()
    local ns, env, seen = Load()
    FakeWorld(env)
    Step(env, DUN_MOROGH, 0.95)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,ironoven,1455,10,736,p,5", "CHANNEL", "Other")
    env.cursor = { type = 4, lines = { { leftText = "Iron Oven" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    H.eq(#ns.Known(), 1, "one oven")
    H.eq(#seen.sounds, 1, "seen: it alerts now")
    H.same(seen.waypoints[1], { IRONFORGE, 0.01, 0.736, title = "Iron Oven" }, "at its exact place, not where you stand")
    H.eq(seen.arrow[1] and seen.arrow[1].uid, seen.waypoints[1], "the arrow points there")
    -- a find of a lower priority on your side does not take the arrow from it
    Later(env)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,basiccampfire,1426,900,736,p,5", "CHANNEL", "Third")
    H.eq(#ns.Known(), 2, "a campfire on your side")
    H.eq(#seen.arrow, 1, "the arrow stays on the oven")
    Step(env, IRONFORGE, 0.2)
    H.eq(#seen.sounds, 2, "the oven and the campfire, the oven not again inside")
    -- a second report, now of the map you are on
    ns, env, seen = Load()
    FakeWorld(env)
    Step(env, DUN_MOROGH, 0.8)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,ironoven,1455,10,736,s,5", "CHANNEL", "Other")
    H.eq(#seen.sounds, 0, "the other zone's")
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,ironoven,1426,995,736,s,0", "CHANNEL", "Another")
    H.eq(#ns.Known(), 1, "one oven")
    H.eq(#seen.sounds, 1, "it stands at your zone's edge: it alerts")
end)

H.test("two maps: an oven over the border that you stand at is reached, and the arrow moves on (FRV-1032)", function()
    local function OvenAndCampfire(x)
        local _, env, seen = Load()
        FakeWorld(env)
        Step(env, DUN_MOROGH, x)
        env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,ironoven,1455,5,736,p,5", "CHANNEL", "Other")
        env.cursor = { type = 4, lines = { { leftText = "Iron Oven" } } }
        env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
        env.cursor = nil
        H.same(seen.waypoints[1], { IRONFORGE, 0.005, 0.736, title = "Iron Oven" }, "the oven alerts")
        Later(env)
        env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,basiccampfire,1426,900,736,p,5", "CHANNEL", "Third")
        H.eq(#seen.waypoints, 2, "a campfire on your side, of a lower priority")
        return env, seen
    end
    -- 7 yards from it when it alerts: it never takes the arrow
    local _, seen = OvenAndCampfire(0.998)
    H.eq(#seen.arrow, 1, "at the oven: the arrow is set once")
    H.eq(seen.arrow[1].uid, seen.waypoints[2], "on the campfire")
    -- 55 yards from it: the arrow leads you there, and moves on once you are at it, still on your side
    local env
    env, seen = OvenAndCampfire(0.95)
    H.eq(#seen.arrow, 1, "on the way: the arrow stays")
    H.eq(seen.arrow[1].uid, seen.waypoints[1], "on the oven")
    Step(env, DUN_MOROGH, 0.985)
    H.eq(#seen.arrow, 1, "20 yards are outside TomTom's arrival distance")
    Step(env, DUN_MOROGH, 0.998)
    H.eq(#seen.arrow, 2, "arrived")
    H.eq(seen.arrow[2].uid, seen.waypoints[2], "on to the campfire")
end)

H.test("two maps: what could not be sent on the first map goes out for both once it can (FRV-1032)", function()
    local OUTSIDE, INSIDE = "1,ironoven,1426,990,736,s,", "1,ironoven,1455,10,736,s,"
    for _, reason in ipairs({ "lockdown", "refusal" }) do
        local ns, env, seen = Load()
        FakeWorld(env)
        if reason == "lockdown" then
            env.C_ChatInfo.InChatMessagingLockdown = function() return true end
        else
            env.refusal = 3
        end
        OvenInRange(env, true)
        Step(env, DUN_MOROGH, 0.99)
        Step(env, IRONFORGE, 0.01)
        H.eq(#seen.sent, 0, reason .. ": nothing out yet")
        H.eq(#ns.Known(), 1, reason .. ": one oven")
        env.C_ChatInfo.InChatMessagingLockdown = function() return false end
        env.refusal = nil
        env.clock = env.clock + 15
        env.tick()
        local texts = SentOn(seen, "CHANNEL")
        table.sort(texts)
        H.same(texts, { OUTSIDE .. "0", INSIDE .. "0" }, reason .. ": both maps")
        for _ = 1, 240 do
            env.clock = env.clock + 1
            env.tick()
        end
        H.eq(#seen.sent, 2, reason .. ": once each")
    end
    -- before the channel is joined, and you are gone from the oven when it is
    local _, env, seen = Load({ timed = true })
    FakeWorld(env)
    OvenInRange(env, true)
    env.playerMap, env.px = DUN_MOROGH, 0.99
    env.Advance(3)
    env.playerMap, env.px = IRONFORGE, 0.01
    env.Advance(3)
    OvenInRange(env, false)
    env.px = 0.5
    H.eq(env.channel, 0, "the channel is not joined yet")
    env.Advance(60)
    local texts = SentOn(seen, "CHANNEL")
    table.sort(texts)
    H.eq(#texts, 2, "both maps after the join")
    H.eq(texts[1]:sub(1, #OUTSIDE), OUTSIDE, "outside, with its own coordinates")
    H.eq(texts[2]:sub(1, #INSIDE), INSIDE, "inside, with its own coordinates")
end)

H.test("two maps: your placement held back goes out for both maps, a newer one drops the earlier's reports (FRV-1032)", function()
    local ns, env, seen = Load()
    FakeWorld(env)
    env.C_ChatInfo.InChatMessagingLockdown = function() return true end
    env.playerMap, env.px = DUN_MOROGH, 0.99
    env.tick()
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", IRON_OVEN_PLACE)
    OvenInRange(env, true)
    Step(env, IRONFORGE, 0.01)
    H.eq(ns.Known()[1].toSend, true, "waits")
    env.C_ChatInfo.InChatMessagingLockdown = function() return false end
    env.tick()
    local texts = SentOn(seen, "CHANNEL")
    table.sort(texts)
    H.same(texts, { "1,ironoven,1426,990,736,p,2", "1,ironoven,1455,10,736,p,2" }, "both maps")
    H.eq(ns.Known()[1].toSend, nil, "nothing waits any more")
    -- held back on both maps, then placed again a few yards on, with sharing on or off then: the earlier place is told
    -- to nobody
    for _, share in ipairs({ true, false }) do
        ns, env, seen = Load()
        FakeWorld(env)
        env.C_ChatInfo.InChatMessagingLockdown = function() return true end
        env.playerMap, env.px = DUN_MOROGH, 0.99
        env.tick()
        env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", IRON_OVEN_PLACE)
        OvenInRange(env, true)
        Step(env, IRONFORGE, 0.01)
        OvenInRange(env, false)
        Later(env)
        ns.SetOption("share", share)
        env.px = 0.015
        env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", IRON_OVEN_PLACE)
        ns.SetOption("share", true)
        env.FlushTimers()
        env.C_ChatInfo.InChatMessagingLockdown = function() return false end
        env.tick()
        H.same(SentOn(seen, "CHANNEL"), { "1,ironoven,1455,15,736,p,0" }, "only the new place, sharing " .. tostring(share))
    end
end)

H.test("two maps: your own oven stays quiet from the other side; no or a secret world position compares as before (FRV-1009)", function()
    local ns, env, seen = Load()
    FakeWorld(env)
    Step(env, DUN_MOROGH, 0.99)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", IRON_OVEN_PLACE)
    OvenInRange(env, true)
    Step(env, IRONFORGE, 0.01)
    H.eq(#ns.Known(), 1, "your oven")
    H.eq(#seen.sounds, 0, "quiet")
    local secret = {}
    local answers = {
        none = function() end,
        secret = function() return secret, secret end,
        ["a secret place"] = function() return 0, { GetXY = function() return secret, secret end } end,
        ["an error"] = function() error("no such map") end
    }
    for name, answer in pairs(answers) do
        ns, env, seen = Load()
        FakeWorld(env)
        env.issecretvalue = function(value) return value == secret end
        env.C_Map.GetWorldPosFromMapPos = answer
        OvenInRange(env, true)
        Step(env, DUN_MOROGH, 0.99)
        Step(env, IRONFORGE, 0.01)
        H.eq(#ns.Known(), 2, name .. ": two finds, as before")
    end
end)

H.test("hover: other tooltips, a secret name, an object switched off and an anvil are ignored", function()
    local ns, env = Load()
    env.cursor = { type = 2, lines = { { leftText = "Ironforge Guard" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    local secret = {}
    env.issecretvalue = function(value) return value == secret end
    env.cursor = { type = 4, lines = { { leftText = secret } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    env.cursor = nil
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    ns.SetObjectEnabled("tanningrack", false)
    env.cursor = { type = 4, lines = { { leftText = "Tanning Rack" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    -- a city anvil has the camp Anvil's name
    env.cursor = { type = 4, lines = { { leftText = "Anvil" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    H.eq(#ns.Known(), 0, "nothing found")
end)

H.test("placed: your placement is shared as placed, without an alert at once; crafting the camp item is no placement", function()
    local ns, env, seen = Load()
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 1263067) -- the recipe "Iron Oven"
    H.eq(#ns.Known(), 0, "crafting")
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", IRON_OVEN_PLACE)
    H.eq(#ns.Known(), 1, "placed")
    H.eq(ns.Known()[1].kind, "p", "kind")
    H.eq(seen.sent[1].text, "1,ironoven,1455,385,736,p,0", "message")
    H.eq(#seen.waypoints, 0, "no waypoint when you place it")
    H.eq(#seen.sounds, 0, "no sound when you place it")
    local secret = {}
    env.issecretvalue = function(value) return value == secret end
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-3", secret)
    H.eq(#ns.Known(), 1, "a secret spell ID is skipped")
end)

-- Your own Iron Oven, placed where you stand
local function PlaceOven(env)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-oven", IRON_OVEN_PLACE)
end

-- Your own Tanning Rack, its placement spell known by its name
local function PlaceRack(env)
    env.C_Spell.GetSpellName = function(id) if id == 1400000 then return "Tanning Rack" end end
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-rack", 1400000)
end

-- The cursor rests on a Tanning Rack
local function HoverRack(env)
    env.cursor = { type = 4, lines = { { leftText = "Tanning Rack" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
end

-- What an alert leaves behind: sounds, waypoints, texts on the screen and chat lines
local function AlertTraces(ns, env, seen)
    env.FlushTimers()
    return { #seen.sounds, #seen.waypoints, #ns.ShownAlertTexts(), #env.printed }
end

H.test("placed: your own camp feature causes no text, sound, waypoint or chat line, in range or hovered (FRV-654)", function()
    for _, noTomTom in ipairs({ false, true }) do
        local ns, env, seen = Load({ noTomTom = noTomTom })
        PlaceOven(env)
        OvenInRange(env, true)
        env.tick()
        PlaceRack(env)
        Later(env)
        HoverRack(env)
        -- your own report comes back from the channel, a second later
        env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,ironoven,1455,385,736,p,0", "CHANNEL", "You")
        env.tick()
        H.same(AlertTraces(ns, env, seen), { 0, 0, 0, 0 }, "no alert of any kind")
        H.eq(#ns.Known(), 2, "both are known")
        H.same({ ns.Known()[1].x, ns.Known()[1].y, ns.Known()[1].kind }, { 0.385, 0.736, "p" }, "with the place")
        H.eq(#seen.sent, 2, "and shared as before")
    end
end)

H.test("placed: your own stays quiet when you come back to its zone and after a reload (FRV-654)", function()
    local ns, env, seen = Load()
    ns.SetOption("alertOnce", false)
    PlaceOven(env)
    OvenInRange(env, true)
    env.tick()
    LeaveAndReturn(env, IRONFORGE)
    env.tick()
    H.same(AlertTraces(ns, env, seen), { 0, 0, 0, 0 }, "back in its zone")
    local saved = env.ForeverCampFeaturesSettings
    saved.alertOnce = true
    ns, env, seen = Load({ saved = saved })
    OvenInRange(env, true)
    env.tick()
    H.eq(#ns.Known(), 1, "known after the reload")
    H.same(AlertTraces(ns, env, seen), { 0, 0, 0, 0 }, "quiet after it")
end)

H.test("placed: your own does not alert as a new one when its 15 minutes end, the next one does (FRV-654)", function()
    local ns, env, seen = Load()
    PlaceOven(env)
    OvenInRange(env, true)
    env.tick()
    -- the game still answers for it a moment after the AddOn's 15 minutes
    env.clock = env.clock + 901
    env.tick()
    H.eq(#seen.sounds, 0, "still yours")
    H.eq(#seen.sent, 1, "and too old to send again")
    OvenInRange(env, false)
    env.clock = env.clock + 59
    env.tick()
    H.eq(#ns.Known(), 0, "forgotten a minute after its time")
    OvenInRange(env, true)
    env.tick()
    H.eq(#seen.sounds, 1, "an oven found then is another player's")
end)

H.test("placed: near another player's camp feature yours stays quiet and theirs alerts, wherever you walk (FRV-654)", function()
    for _, yoursFirst in ipairs({ true, false }) do
        local ns, env, seen = Load()
        -- theirs stands 28 yards east of yours
        local function Theirs()
            env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,ironoven,1455,413,736,p,0", "CHANNEL", "Someone")
        end
        if not yoursFirst then Theirs() end
        env.clock = env.clock + 60
        PlaceOven(env)
        OvenInRange(env, true)
        env.tick()
        env.clock = env.clock + 60
        if yoursFirst then Theirs() end
        H.eq(#seen.sounds, 1, "theirs alerts")
        H.same(seen.waypoints[1], { IRONFORGE, 0.413, 0.736, title = "Iron Oven" }, "where they placed it")
        H.eq(seen.sent[1].text, "1,ironoven,1455,385,736,p,0", "yours is shared with its own place")
        -- 3 yards west of yours, 31 from theirs, still in range of yours
        env.px = 0.382
        Later(env)
        env.tick()
        H.same({ #ns.Known(), #seen.sounds, #seen.waypoints }, { 2, 1, 1 }, "your own oven stays quiet")
    end
end)

H.test("placed: a waypoint of your own does not come back after a reload with the option off again (FRV-654)", function()
    local ns, env, seen = Load()
    ns.SetOption("alertOwn", true)
    PlaceOven(env)
    OvenInRange(env, true)
    env.tick()
    H.eq(#seen.waypoints, 1, "the option on")
    ns.SetOption("alertOwn", false)
    ns, env, seen = Load({ saved = env.ForeverCampFeaturesSettings })
    env.tick()
    H.eq(#ns.Known(), 1, "still known")
    H.eq(#seen.waypoints, 0, "no waypoint")
end)

H.test("placed: on another character of yours it alerts like any other (FRV-654)", function()
    local ns, env, seen = Load()
    PlaceOven(env)
    env.UnitGUID = function() return "Player-6842-0B9E49AD" end
    OvenInRange(env, true)
    env.tick()
    H.eq(#seen.sounds, 1, "the other character is told")
    H.eq(#ns.Known(), 1, "one known oven")
end)

H.test("placed: with \"Alert for camp features I place\" on, your own Iron Oven alerts once in range, your own Tanning Rack when you hover it (FRV-654)", function()
    local ns, env, seen = Load()
    H.eq(env.ForeverCampFeaturesSettings.alertOwn, false, "off by default")
    ns.SetOption("alertOwn", true)
    PlaceOven(env)
    H.eq(#seen.sounds, 0, "placing it")
    OvenInRange(env, true)
    env.tick()
    H.eq(#seen.sounds, 1, "in range of your own oven")
    H.eq(#seen.waypoints, 1, "its waypoint")
    env.clock = env.clock + 1
    env.tick()
    H.eq(#seen.sounds, 1, "once")
    PlaceRack(env)
    H.eq(#seen.sounds, 1, "placing the rack")
    Later(env)
    HoverRack(env)
    H.eq(#seen.sounds, 2, "hovering your own rack")
    H.eq(#ns.Known(), 2, "one oven, one rack")
    ns.settings:ResetSet("*")
    H.eq(env.ForeverCampFeaturesSettings.alertOwn, false, "Defaults switches it off")
end)

H.test("placed: your placement in a spot already known goes out at once, as one of its own", function()
    local ns, env, seen = Load()
    -- an oven shared 14 minutes ago, right where you place yours
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,ironoven,1455,385,736,p,840", "CHANNEL", "Someone")
    H.eq(#seen.sent, 0, "a shared report is not passed on")
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", IRON_OVEN_PLACE)
    H.eq(#ns.Known(), 2, "beside the known oven")
    H.eq(seen.sent[1] and seen.sent[1].text, "1,ironoven,1455,385,736,p,0", "sent with its time")
    -- you stand at it, so in range sends again only after 5 minutes
    OvenInRange(env, true)
    env.clock = env.clock + 1
    env.tick()
    H.eq(#seen.sent, 1, "no second message")
end)

H.test("placed: a cast named like an object is learned as its placement spell", function()
    local ns, env = Load()
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 1263031) -- "Tanning Rack" is a recipe here
    H.eq(#ns.Known(), 0, "the recipe")
    env.C_Spell.GetSpellName = function(id) if id == 1400000 then return "Tanning Rack" end end
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", 1400000)
    H.eq(ns.Known()[1].key, "tanningrack", "placed")
    H.eq(env.ForeverCampFeaturesSettings.placeSpells[1400000], "tanningrack", "learned")
end)

H.test("placed: a use spell two camp items share places neither, their own names still match", function()
    local ns, env = H.LoadAddon("addons/ForeverCampFeatures", FILES)
    env.C_Spell = { GetSpellName = function(id) if id == 1500000 then return "Place Camp Feature" end end }
    env.C_Item = {
        GetItemNameByID = function(id) return ({ [279982] = "Iron Oven", [279941] = "Tanning Rack" })[id] end,
        GetItemSpell = function(id) if id == 279982 or id == 279941 then return "Place Camp Feature", 1500000 end end
    }
    env.FireEvent("ADDON_LOADED", "ForeverCampFeatures")
    ns.RefreshNames()
    H.eq(ns.ObjectForPlaceSpell(1500000), nil, "the shared spell")
    H.eq(ns.MatchName("Place Camp Feature"), nil, "the shared spell's name")
    H.eq(ns.MatchName("iron oven").key, "ironoven", "the oven's own name")
    H.eq(ns.MatchName("Tanning Rack").key, "tanningrack", "the rack's own name")
end)

H.test("shared: another player's report alerts with the distance and the age and gets a waypoint", function()
    local ns, env, seen = Load({ noTomTom = true })
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,60", "CHANNEL", "Someone", "", 0, 5,
        "ForeverCampFeatures", 0)
    env.FlushTimers()
    H.eq(#Printed(env, "Loom at 48.5, 73.6, Ironforge · 100 yd · placed 1 min ago"), 1, "chat line")
    H.eq(ns.Known()[1].time, env.clock - 60, "placed a minute ago")
    H.eq(#seen.sent, 0, "a shared report is not passed on")
end)

H.test("shared: invalid, too many, switched off and unwanted reports are dropped", function()
    local ns, env = Load()
    local function Receive(text, sender)
        env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", text, "CHANNEL", sender or "Someone")
    end
    Receive("1,stove,1455,485,736,p,60")
    Receive("1,loom,999,485,736,p,60") -- a map the client does not know
    H.eq(#ns.Known(), 0, "invalid")
    for index = 1, 8 do
        Receive(string.format("1,loom,1455,%d,500,p,60", index * 100), "Spammer")
    end
    H.eq(#ns.Known(), 6, "6 reports a minute per sender")
    env.FireEvent("CHAT_MSG_ADDON", "OtherAddon", "1,loom,1455,900,900,p,60", "CHANNEL", "Someone")
    H.eq(#ns.Known(), 6, "another prefix")
    ns.SetOption("showShared", false)
    Receive("1,ironoven,1455,900,900,p,60")
    H.eq(#ns.Known(), 6, "Show objects others found is off")
end)

H.test("shared: a report counts only from the AddOn's channel, the guild and the group, never from a whisper (FRV-1014)", function()
    local ns, env = Load()
    local function Receive(distribution, number, name)
        env.clock = env.clock + 60
        env.ForeverCampFeaturesSettings.known = {}
        env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,0", distribution, "Someone", "", 0,
            number, name, 0)
        return #ns.Known()
    end
    for _, distribution in ipairs({ "GUILD", "PARTY", "RAID" }) do
        H.eq(Receive(distribution, 0, ""), 1, distribution)
    end
    for _, distribution in ipairs({ "WHISPER", "INSTANCE_CHAT", "OFFICER", "SAY", "YELL" }) do
        H.eq(Receive(distribution, 0, ""), 0, distribution)
    end
    H.eq(Receive("CHANNEL", 5, "ForeverCampFeatures"), 1, "the AddOn's channel")
    H.eq(Receive("CHANNEL", 5, ""), 1, "by its number alone")
    H.eq(Receive("CHANNEL", 0, ""), 1, "a client that names no channel")
    H.eq(Receive("CHANNEL", 2, "Trade - City"), 0, "another channel")
    H.eq(Receive("CHANNEL", 2, ""), 0, "another channel by its number")
end)

H.test("shared: one sender has at most 12 known objects, also after a /reload, and /fcf debug counts the rest (FRV-1014)", function()
    local ns, env, seen = Load()
    local sent = 0
    local function Receive(count)
        for _ = 1, count do
            if sent % 6 == 0 then env.clock = env.clock + 60 end
            sent = sent + 1
            env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", string.format("1,loom,1455,%d,%d,p,0", (sent % 10) * 100,
                (math.floor(sent / 10) + 1) * 200), "CHANNEL", "Spammer", "", 0, 5, "ForeverCampFeatures", 0)
        end
    end
    Receive(15)
    H.eq(#ns.Known(), 12, "12 of 15")
    H.eq(#seen.waypoints, 12, "no waypoint for the others")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "0 rate-limited, 3 over their sender's 12 camp features, 0 ignored"), 1, "/fcf debug")
    local clock = env.clock
    ns, env = Load({ saved = env.ForeverCampFeaturesSettings })
    env.clock = clock
    Receive(3)
    H.eq(#ns.Known(), 12, "still 12 after a /reload")
end)

H.test("shared: a made-up early placement does not make an object you stand at alert again (FRV-1014)", function()
    local ns, env, seen = Load()
    OvenInRange(env, true)
    env.tick()
    H.eq(#seen.sounds, 1, "found")
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,ironoven,1455,385,736,p,899", "CHANNEL", "Someone")
    for _ = 1, 100 do
        env.clock = env.clock + 1
        env.tick()
    end
    H.eq(#seen.sounds, 1, "no second alert")
    H.eq(#ns.Known(), 1, "one oven")
end)

H.test("the channel: a join that does not take is tried 5 times a session, a blocked one only once", function()
    local _, env, seen = Load({ noChannel = true })
    H.eq(#seen.joined, 5, "tries")
    _, env, seen = Load({ blockJoin = true })
    H.eq(#seen.joined, 1, "blocked")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "not joined (the guild and the group are used) (join tries 1, last answer the game blocked JoinTemporaryChannel())"), 1,
        "debug line")
end)

H.test("the channel: /fcf off in combat leaves the channel once the fight is over", function()
    local _, env = Load()
    H.eq(env.channel, 5, "joined")
    local fighting = 2 -- the next two checks are in combat
    env.InCombatLockdown = function()
        fighting = fighting - 1
        return fighting >= 0
    end
    env.SlashCmdList.FCF("off")
    H.eq(env.channel, 5, "still in the channel during the fight")
    env.FlushTimers()
    H.eq(env.channel, 0, "left after the fight")
end)

H.test("the channel: /fcf off out of combat leaves at once, /fcf on joins at once (FRV-119)", function()
    local _, env, seen = Load()
    H.eq(env.channel, 5, "joined")
    env.SlashCmdList.FCF("off")
    H.eq(env.channel, 0, "left without waiting for the timer")
    env.printed = {}
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Channel ForeverCampFeatures: not joined"), 1, "/fcf debug says so right away")
    env.FlushTimers()
    H.eq(env.channel, 0, "the later check keeps it left")
    env.SlashCmdList.FCF("on")
    H.eq(env.channel, 5, "joined again at once")
    env.FlushTimers()
    H.eq(#seen.joined, 2, "one join at login, one for /fcf on")
end)

H.test("the channel: switching off both sharing options leaves at once, one of them keeps it (FRV-119)", function()
    local ns, env = Load()
    ns.SetOption("share", false)
    H.eq(env.channel, 5, "showing what others found still needs the channel")
    ns.SetOption("showShared", false)
    H.eq(env.channel, 0, "left at once")
    ns.SetOption("showShared", true)
    H.eq(env.channel, 5, "joined at once")
end)

H.test("the channel: switching sharing off and on many times still leaves at once every time (FRV-119)", function()
    local ns, env = Load()
    ns.SetOption("share", false)
    -- more toggles than the 5 tries a join or a leave that does not take gets
    for round = 1, 7 do
        ns.SetOption("showShared", false)
        H.eq(env.channel, 0, "left at once, round " .. round)
        ns.SetOption("showShared", true)
        H.eq(env.channel, 5, "joined at once, round " .. round)
    end
    env.SlashCmdList.FCF("off")
    H.eq(env.channel, 0, "/fcf off after it all")
end)

-- The player's channels as a list of names by number ("-" for a free number), to compare in one line
local function Numbers(env)
    local names = {}
    for number = 1, 8 do
        names[number] = env.others[number] or (env.channel == number and "FCF") or (env.holds[number] and "hold") or "-"
    end
    return table.concat(names, ",")
end

H.test("the channel (FRV-287): a temporary channel after the player's channels, never a permanent one", function()
    local _, env, seen = Load()
    H.same(seen.joined, { "ForeverCampFeatures" }, "joined once, with JoinTemporaryChannel")
    H.eq(Numbers(env), "General,Trade,LocalDefense,LookingForGroup,FCF,-,-,-", "the first free number after them")
    H.same(seen.swaps, {}, "nothing moved")
    H.same(env.loginPrinted, {}, "no repair line for a character that never had the old channel")
    H.eq(env.ForeverCampFeaturesSettings.chars["Player-6842-00CB83C3"].channelRepair, 2, "the repair is marked done")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Channel order: your last other channel 4; behind your channels; old channel repair: done"), 1,
        "/fcf debug")
end)

H.test("the channel (FRV-1150): with a free number between the player's channels it goes behind the last one", function()
    local _, env, seen = Load({ channels = { [1] = "General", [2] = "Trade", [4] = "LookingForGroup" } })
    H.eq(Numbers(env), "General,Trade,-,LookingForGroup,FCF,-,-,-", "LookingForGroup keeps its number")
    H.same(seen.held, { "ForeverCampFeaturesHold1" }, "one placeholder on number 3 while it joined")
    H.eq(#seen.joined, 1, "one join")
    H.same(seen.swaps, {}, "no swap")
end)

H.test("the channel (FRV-287): a channel the game joins later behind it keeps its number, the AddOn's goes behind", function()
    local _, env, seen = Load()
    env.others[6] = "world"
    env.FireEvent("CHANNEL_UI_UPDATE")
    env.FlushTimers()
    H.eq(Numbers(env), "General,Trade,LocalDefense,LookingForGroup,-,world,FCF,-", "behind world, which keeps 6")
    H.same({ seen.left, #seen.joined, #seen.held }, { 1, 2, 1 }, "left and joined again, with a placeholder on 5")
    -- the game kicking it out of the channel: joined again once the list is quiet, on the free number 5, then behind
    env.channel = 0
    env.FireEvent("CHAT_MSG_CHANNEL_NOTICE", "YOU_LEFT")
    env.FlushTimers()
    H.eq(Numbers(env), "General,Trade,LocalDefense,LookingForGroup,-,world,FCF,-", "joined again behind world")
    H.eq(#seen.joined, 3, "one join more")
end)

H.test("the channel (FRV-287): on a free number between the player's channels it never moves them, even when the join showed late", function()
    local options = { channels = { "General", "Trade", "LocalDefense", [5] = "lfg", [6] = "world",
        [7] = "global" }, noChannel = true }
    local _, env, seen = Load(options)
    H.eq(Numbers(env), "General,Trade,LocalDefense,-,lfg,world,global,-", "no placeholder left over from the failed joins")
    -- a join shows in the channel list only after the check that looked for it
    options.noChannel = nil
    env.channel = 4
    env.FireEvent("CHANNEL_UI_UPDATE")
    env.FlushTimers()
    H.eq(Numbers(env), "General,Trade,LocalDefense,-,lfg,world,global,FCF", "his channels keep 5 to 7")
    H.same(seen.swaps, {}, "no swap")
end)

H.test("the channel (FRV-287): it gets behind them every time, however many channels join behind it", function()
    local _, env, seen = Load()
    -- each round a channel joins on the number right after the AddOn's (numbers 6, 8, 10, ... up to 18)
    for round = 1, 7 do
        local before = env.channel
        env.others[before + 1] = "late" .. round
        env.FireEvent("CHANNEL_UI_UPDATE")
        env.FlushTimers()
        H.eq(env.channel, before + 2, "behind the newest channel, round " .. round)
    end
    H.eq(#seen.joined, 8, "one join more for each")
end)

-- The player's channels and the numbers they are on, to compare before and after
local function Others(env)
    local list = {}
    for number = 1, 20 do
        if env.others[number] then list[#list + 1] = number .. "." .. env.others[number] end
    end
    return table.concat(list, ",")
end

-- True while a placeholder is joined
local function Holds(env)
    return next(env.holds) ~= nil
end

-- What /fcf debug says about the channel's place
local function Order(env)
    env.printed = {}
    env.SlashCmdList.FCF("debug")
    return Printed(env, "Channel order:")[1]:match("your last other channel (.+); old channel repair")
end

-- Load with a client that takes its time (Serve above): the channels, more options; returns also the channels' numbers
local function LoadLive(channels, options)
    options = options or {}
    options.channels, options.live, options.timed = channels, true, true
    local ns, env, seen = Load(options)
    return ns, env, seen, Others(env)
end

-- His channels with number 2 free
local function OneGap()
    return { [1] = "General", [3] = "LocalDefense", [4] = "world" }
end

H.test("the channel (FRV-1150): no gap, one gap, three gaps: behind his channels within 30 s, their numbers the same all the time", function()
    local cases = {
        { channels = { "General", "Trade", "LocalDefense" }, number = 4, last = 3, held = 0 },
        { channels = { "General", [3] = "LocalDefense", [9] = "world", [4] = "a", [5] = "b", [6] = "c", [7] = "d", [8] = "e" },
            number = 10, last = 9, held = 1 },
        { channels = { [2] = "Trade", [4] = "LocalDefense", [6] = "world" }, number = 7, last = 6, held = 3 }
    }
    for index, case in ipairs(cases) do
        local _, env, seen, before = LoadLive(case.channels)
        for _ = 1, 60 do
            env.Advance(0.5)
            H.eq(Others(env), before, "his numbers, case " .. index)
        end
        H.eq(env.channel, case.number, "the number after his last channel, case " .. index)
        H.eq(Holds(env), false, "no placeholder left, case " .. index)
        H.same({ #seen.held, #seen.joined, seen.left or 0, #seen.swaps }, { case.held, 1, 0, 0 },
            "one placeholder for each gap, one join, case " .. index)
        H.eq(Order(env), case.last .. "; behind your channels", "/fcf debug, case " .. index)
        env.Advance(600)
        H.same({ #seen.held, #seen.joined, env.channel }, { case.held, 1, case.number }, "it stays there, case " .. index)
    end
end)

H.test("the channel (FRV-1150): with number 20 taken it is not joined, gaps or not, and takes no placeholder", function()
    local full, gaps = {}, { [1] = "General", [20] = "world" }
    for number = 1, 20 do full[number] = "Channel" .. number end
    for _, channels in ipairs({ full, gaps }) do
        local _, env, seen, before = LoadLive(channels)
        env.Advance(120)
        H.same({ #seen.joined, #seen.held, env.channel }, { 0, 0, 0 }, "nothing joined")
        H.eq(Others(env), before, "his numbers")
        H.eq(Order(env), "20; no channel number left after your channels", "/fcf debug says why")
    end
end)

H.test("the channel (FRV-1150): a channel the player joins in the middle keeps its number, the AddOn's goes behind it", function()
    for _, moment in ipairs({ "ForeverCampFeaturesHold1", "ForeverCampFeatures" }) do
        local _, env, seen = LoadLive(OneGap())
        local joined
        env.onJoin = function(name)
            if name == moment and not joined then
                env.JoinFree("mine")
                joined = Others(env)
            end
        end
        env.Advance(60)
        H.eq(Others(env), joined, "all of his numbers as when he joined it, after " .. moment)
        H.eq(joined, "1.General,3.LocalDefense,4.world," .. (moment == "ForeverCampFeatures" and 6 or 5) .. ".mine",
            "his new channel's number, after " .. moment)
        H.eq(env.channel, moment == "ForeverCampFeatures" and 7 or 6, "behind it, after " .. moment)
        H.eq(Holds(env), false, "no placeholder left, after " .. moment)
    end
end)

H.test("the channel (FRV-1150): a fight in the middle: nothing is done in it, no placeholder stays after it", function()
    for _, moment in ipairs({ "ForeverCampFeaturesHold1", "ForeverCampFeatures" }) do
        local ns, env, seen, before = LoadLive(OneGap())
        local fighting = false
        env.InCombatLockdown = function() return fighting end
        env.onJoin = function(name) if name == moment then fighting = true end end
        env.Advance(100)
        H.same({ fighting, Holds(env), #seen.held }, { true, true, 1 }, "held in the fight, " .. moment)
        env.onJoin = nil
        -- he switches sharing off and the fight ends: the placeholder is left soon, not a minute later
        ns.SetOption("shareWith", ns.SHARE_GUILD_AND_GROUP)
        fighting = false
        env.Advance(12)
        H.same({ Holds(env), env.channel }, { false, 0 }, "all left, " .. moment)
        ns.SetOption("shareWith", "everyone")
        env.Advance(30)
        H.same({ env.channel, Holds(env), Others(env) }, { 5, false, before }, "behind his channels, " .. moment)
    end
    -- without a change of the settings it goes on by itself after the fight
    local _, env, _, before = LoadLive(OneGap())
    local fighting = false
    env.InCombatLockdown = function() return fighting end
    env.onJoin = function() fighting = true end
    env.Advance(100)
    env.onJoin, fighting = nil, false
    env.Advance(6)
    H.eq(Holds(env), false, "left at the first check after the fight")
    env.Advance(30)
    H.same({ env.channel, Holds(env), Others(env) }, { 5, false, before }, "then behind his channels")
end)

H.test("the channel (FRV-1150): a placeholder left over from a /reload is left at the first check", function()
    -- a /reload before the channel was joined, and one right after it
    for _, joinedAs in ipairs({ 0, 5 }) do
        local saved = { chars = { ["Player-6842-00CB83C3"] = { foci = {}, channelRepair = 2 } } }
        local _, env, seen, before = LoadLive(OneGap(),
            { saved = saved, joinedAs = joinedAs, holds = { [2] = "ForeverCampFeaturesHold1" } })
        H.eq(Holds(env), true, "still joined after the /reload")
        env.Advance(11)
        H.eq(Holds(env), false, "left at the first check")
        env.Advance(40)
        H.same({ env.channel, Holds(env), Others(env) }, { 5, false, before }, "behind his channels")
        H.eq(#seen.joined, joinedAs == 0 and 1 or 0, "joined only when it was not")
    end
    -- with sharing off nothing stays either
    local _, env = LoadLive({ [1] = "General", [3] = "LocalDefense" }, { holds = { [2] = "ForeverCampFeaturesHold1" },
        saved = { share = false, showShared = false, chars = { ["Player-6842-00CB83C3"] = { channelRepair = 2 } } } })
    env.Advance(20)
    H.same({ Holds(env), env.channel }, { false, 0 }, "sharing off")
end)

H.test("the channel (FRV-1150): joins that do not take: no placeholder stays, the guild shares, /fcf debug says why", function()
    -- the channel's own join
    local _, env, seen, before = LoadLive(OneGap(), { noChannel = true })
    env.inGuild = true
    env.Advance(30)
    H.same({ #seen.joined, Holds(env) }, { 1, false }, "the next try waits without a placeholder")
    H.eq(Order(env), "4; joining it did not work", "/fcf debug")
    env.Advance(600)
    H.same({ #seen.joined, Holds(env), Others(env) }, { 5, false, before }, "5 tries")
    H.eq(Order(env), "4; joining it did not work", "/fcf debug after them")
    OvenInRange(env, true)
    env.tick()
    H.eq(#SentOn(seen, "GUILD"), 1, "the guild hears of it")
    -- the placeholders'
    _, env, seen, before = LoadLive(OneGap(), { noHold = true })
    env.Advance(120)
    H.same({ #seen.held, #seen.joined, env.channel, Others(env) }, { 5, 0, 0, before }, "5 tries, then no join in the gap")
    H.eq(Order(env), "4; the free numbers between your channels could not be taken, so it cannot get behind them",
        "/fcf debug")
    env.FireEvent("CHANNEL_UI_UPDATE")
    env.Advance(30)
    H.eq(#seen.held, 5, "not tried again by itself")
    H.eq(Order(env), "4; the free numbers between your channels could not be taken, so it cannot get behind them",
        "the reason stays")
end)

H.test("the channel (FRV-1150): a join that shows late is found soon, not at the next try a minute later", function()
    local options = { noChannel = true }
    local _, env = LoadLive({ [1] = "General", [3] = "LocalDefense" }, options)
    env.Advance(30)
    env.channel = 4
    env.FireEvent("CHANNEL_UI_UPDATE")
    env.Advance(6)
    H.eq(Order(env), "3; behind your channels", "found")
end)

H.test("the channel (FRV-1155): /fcf debug says \"behind your channels\" only once a report goes out on it", function()
    local waiting, behind = "3; waiting until your chat channels stop changing", "3; behind your channels"
    -- a /reload with the channel still joined
    local saved = { chars = { ["Player-6842-00CB83C3"] = { foci = {}, channelRepair = 2 } } }
    local ns, env, seen = LoadLive({ "General", "Trade", "LocalDefense" }, { saved = saved, joinedAs = 4 })
    env.inGuild = true
    H.same({ env.channel, Order(env) }, { 4, waiting }, "joined, no check yet")
    OvenInRange(env, true)
    env.tick()
    H.same({ #SentOn(seen, "GUILD"), #SentOn(seen, "CHANNEL") }, { 1, 0 }, "the report goes to the guild")
    env.Advance(40)
    H.same({ env.channel, #seen.joined, Order(env) }, { 4, 0, behind }, "after the check")
    -- sharing switched off and on again
    ns.SetOption("shareWith", ns.SHARE_GUILD_AND_GROUP)
    env.Advance(20)
    H.same({ env.channel, Order(env) }, { 0, "3; -" }, "left")
    ns.SetOption("shareWith", "everyone")
    for _ = 1, 60 do
        if env.channel > 0 then break end
        env.Advance(0.5)
    end
    H.same({ env.channel, Order(env) }, { 4, waiting }, "joined again, no check yet")
    env.Advance(40)
    H.eq(Order(env), behind, "after the check that follows the join")
    -- switched off in a fight: still joined, but nothing goes out on it any more
    env.InCombatLockdown = function() return true end
    ns.SetOption("shareWith", ns.SHARE_GUILD_AND_GROUP)
    H.same({ env.channel, Order(env) }, { 4, "3; -" }, "in the fight")
end)

H.test("the channel (FRV-1150): one that ends up in front of his channels 5 times more is given up", function()
    local _, env, seen = LoadLive({ [1] = "General" })
    -- each time it is joined, another channel appears behind it
    local rounds = 0
    env.onJoin = function(name)
        if name == "ForeverCampFeatures" then
            rounds = rounds + 1
            env.JoinFree("late" .. rounds)
        end
    end
    env.Advance(300)
    H.same({ rounds, #seen.joined, env.channel, Holds(env) }, { 6, 6, 0, false }, "given up")
    H.eq(Order(env), "13; it ended up in front of one of your channels again and again", "/fcf debug says why")
end)

H.test("sharing (FRV-1150): nothing goes out on the channel before it stands in its place", function()
    local _, env, seen = LoadLive(OneGap())
    OvenInRange(env, true)
    while env.channel == 0 do env.Advance(0.25) end
    H.eq(env.clock < 1795400000 + 30, true, "joined")
    H.eq(#seen.sent, 0, "nothing yet")
    env.Advance(5)
    H.same(SentOn(seen, "CHANNEL"), { "1,ironoven,1455,385,736,s,0" }, "the first message is taken")
    H.eq(seen.refused, nil, "none was refused")
    -- a channel joined behind it later: it moves, and is told on its new number
    env.others[6] = "late"
    env.FireEvent("CHANNEL_UI_UPDATE")
    env.Advance(400)
    H.eq(env.channel, 7, "behind the new one")
    H.same({ #SentOn(seen, "CHANNEL"), seen.sent[#seen.sent].target, seen.refused }, { 2, "7", nil }, "on its new number")
end)

H.test("sharing (FRV-1150): what the channel refuses as InvalidChannel goes to the guild and the group too, once each", function()
    local _, env, seen = Load()
    env.inGuild, env.noCarry = true, true
    env.IsInGroup = function() return true end
    OvenInRange(env, true)
    env.tick()
    H.same({ #SentOn(seen, "GUILD"), #SentOn(seen, "PARTY"), #SentOn(seen, "CHANNEL") }, { 1, 1, 0 }, "at once")
    for _ = 1, 100 do
        env.clock = env.clock + 1
        env.tick()
    end
    H.same({ #seen.sent, seen.refused }, { 2, 7 }, "the channel every 15 s, the others not again")
    env.noCarry = nil
    for _ = 1, 190 do
        env.clock = env.clock + 1
        env.tick()
    end
    H.same({ #SentOn(seen, "GUILD"), #SentOn(seen, "PARTY"), #SentOn(seen, "CHANNEL") }, { 1, 1, 1 },
        "then the channel, no route twice within 5 minutes")
    -- another refusal is the channel's alone
    _, env, seen = Load()
    env.inGuild, env.refusal = true, 3
    OvenInRange(env, true)
    env.tick()
    H.eq(seen.refused, 1, "a throttle: the channel later, not the guild")
end)

H.test("the channel (FRV-287): an earlier version's permanent channel on number 1 is moved behind and left, once per character", function()
    local _, env, seen = Load({ oldChannel = true })
    H.same(seen.swaps, { "1<>2", "2<>3", "3<>4", "4<>5" }, "moved behind the player's channels step by step")
    H.eq(Numbers(env), "General,Trade,LocalDefense,LookingForGroup,FCF,-,-,-", "General is 1 again")
    H.same(seen.joined, { "ForeverCampFeatures" }, "left, then joined the new way")
    H.eq(#Printed({ printed = env.loginPrinted }, "Moved its sharing channel behind your chat channels"), 1, "told once")
    -- a /reload: the temporary channel is still joined, nothing is repaired, left or joined again
    _, env, seen = Load({ saved = env.ForeverCampFeaturesSettings, joinedAs = 5 })
    H.same(seen.swaps, {}, "no swap")
    H.same(seen.joined, {}, "no join")
    H.eq(env.channel, 5, "still joined")
    H.same(env.loginPrinted, {}, "not told again")
end)

H.test("the channel (FRV-287): an old channel that will not leave is never taken for the AddOn's own", function()
    local _, env, seen = Load({ oldChannel = true, leaveIgnored = true })
    H.eq(seen.left, 5, "five tries to leave it")
    H.same(seen.joined, {}, "nothing joined")
    H.eq(env.ForeverCampFeaturesSettings.chars["Player-6842-00CB83C3"].channelRepair, nil, "the repair is not marked done")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "the channel of an earlier version would not be left; old channel repair: not yet"), 1,
        "/fcf debug says why")
end)

H.test("the channel (FRV-287): a repair marked by a review build runs once more and joins the channel again the new way", function()
    local saved = { chars = { ["Player-6842-00CB83C3"] = { foci = {}, channelRepair = 1 } } }
    local _, env, seen = Load({ saved = saved, joinedAs = 5 })
    H.eq(seen.left, 1, "left once")
    H.same(seen.joined, { "ForeverCampFeatures" }, "joined again")
    H.eq(env.channel, 5, "on the same number")
    H.same(env.loginPrinted, {}, "nothing moved, nothing to tell")
    H.eq(env.ForeverCampFeaturesSettings.chars["Player-6842-00CB83C3"].channelRepair, 2, "marked done")
end)

H.test("the channel (FRV-457): a newer release's higher repair mark counts as done and is never written over", function()
    local saved = { chars = { ["Player-6842-00CB83C3"] = { foci = {}, channelRepair = 3 } } }
    local _, env, seen = Load({ saved = saved, joinedAs = 5 })
    H.eq(seen.left, nil, "nothing left")
    H.same(seen.joined, {}, "nothing joined again")
    H.same(seen.swaps, {}, "nothing moved")
    H.eq(env.channel, 5, "still on its number")
    H.eq(env.ForeverCampFeaturesSettings.chars["Player-6842-00CB83C3"].channelRepair, 3, "the newer mark stays")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "old channel repair: done"), 1, "/fcf debug calls it done")
end)

H.test("the channel (FRV-287): a setting changed right after login waits for the quiet channel list", function()
    local joinedEarly
    local _, env, seen = Load({ oldChannel = true, atLogin = function(ns, env, seen)
        ns.SetOption("share", false)
        ns.SetOption("share", true)
        joinedEarly = #seen.joined
    end })
    H.eq(joinedEarly, 0, "no join before the first quiet check")
    H.eq(Numbers(env), "General,Trade,LocalDefense,LookingForGroup,FCF,-,-,-", "repaired and joined after it")
    H.same(seen.joined, { "ForeverCampFeatures" }, "joined once")
end)

H.test("the channel (FRV-287): number 1 left empty with General on 2 moves every channel back one number", function()
    local _, env, seen = Load({ channels = { [2] = "General", [3] = "Trade", [4] = "LocalDefense" }, freeSwaps = true })
    H.same(seen.swaps, { "1<>2", "2<>3", "3<>4" }, "the empty number goes behind them")
    H.eq(Numbers(env), "General,Trade,LocalDefense,FCF,-,-,-,-", "General is 1 again, the channel after them")
    H.eq(#Printed({ printed = env.loginPrinted }, "Moved its sharing channel"), 1, "told once")
    -- without General on 2 an empty number 1 is the player's own doing: his channels keep their numbers, and the
    -- channel goes behind them
    _, env, seen = Load({ channels = { [2] = "Trade", [3] = "LocalDefense" } })
    H.same(seen.swaps, {}, "nothing moved")
    H.eq(Numbers(env), "-,Trade,LocalDefense,FCF,-,-,-,-", "number 1 stays free")
    H.same(env.loginPrinted, {}, "nothing to tell")
end)

H.test("the channel (FRV-287): in no chat window, and nothing of it prints", function()
    local _, env, seen = Load({ windowChannels = { { "General", 1, "ForeverCampFeatures", 0 }, { "foreverCampFeatures", 0 } } })
    H.same(seen.windowRemoved, { "1:ForeverCampFeatures", "2:ForeverCampFeatures" }, "taken out of both windows")
    H.same(env.windowChannels[1], { "General", 1 }, "General stays")
    env.windowChannels[2] = { "ForeverCampFeatures", 0 }
    env.FireEvent("UPDATE_CHAT_WINDOWS")
    H.eq(#seen.windowRemoved, 3, "a window changed later loses it too")
    for _, event in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER",
        "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE" }) do
        H.eq(env.chatFilters[event] ~= nil, true, "a filter on " .. event)
    end
    local filter = env.chatFilters.CHAT_MSG_CHANNEL
    H.eq(filter({}, "CHAT_MSG_CHANNEL", "", "Someone", "", "1. ForeverCampFeatures", "", "", 0, 1, "ForeverCampFeatures"),
        true, "the empty line of the report dropped")
    H.eq(filter({}, "CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED", "", "", "5. ForeverCampFeatures", "", "", 0, 5, ""), true,
        "a notice with the name only in the channel string")
    H.eq(filter({}, "CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED", "", "", "2. ForeverCampFeaturesHold1", "", "", 0, 2, ""),
        true, "a notice of a placeholder (FRV-1150)")
    H.eq(filter({}, "CHAT_MSG_CHANNEL_JOIN", "", "Someone", "", "", "", "", 0, 2, "ForeverCampFeaturesHold12"), true,
        "a placeholder by its name alone")
    H.eq(filter({}, "CHAT_MSG_CHANNEL", "hi", "Someone", "", "1. General", "", "", 1, 1, "General"), false,
        "General prints")
    H.eq(filter({}, "CHAT_MSG_CHANNEL", "hi", "Someone", "", "6. ForeverCampFeaturesFans", "", "", 0, 6,
        "ForeverCampFeaturesFans"), false, "a channel whose name only starts the same prints")
end)

H.test("sharing: without the channel the guild gets it, the chat lockdown holds it back, off means off", function()
    local ns, env, seen = Load({ noChannel = true })
    env.inGuild = true
    OvenInRange(env, true)
    env.tick()
    H.eq(seen.sent[1] and seen.sent[1].distribution, "GUILD", "guild")
    -- the realm flag that Blizzard reads for a tournament realm feature does not stop the AddOn; the chat lockdown does
    ns, env, seen = Load()
    env.restricted = true
    OvenInRange(env, true)
    env.tick()
    H.eq(#seen.sent, 1, "sent with the realm flag set")
    ns, env, seen = Load()
    env.C_ChatInfo.InChatMessagingLockdown = function() return true end
    OvenInRange(env, true)
    env.tick()
    H.eq(#seen.sent, 0, "chat lockdown")
    env.C_ChatInfo.InChatMessagingLockdown = function() return false end
    env.clock = env.clock + 1
    env.tick()
    H.eq(#seen.sent, 1, "sent once the lockdown is over")
    ns, env, seen = Load()
    ns.SetOption("share", false)
    OvenInRange(env, true)
    env.tick()
    H.eq(#seen.sent, 0, "sharing off")
    H.eq(#seen.waypoints, 1, "the alert still shows")
end)

H.test("expiry: an object is gone 15 minutes after its placement, its waypoint too, and does not alert again", function()
    local ns, env, seen = Load()
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,0", "CHANNEL", "Someone")
    H.eq(#seen.waypoints, 1, "waypoint")
    env.clock = env.clock + 899
    env.tick()
    H.eq(#ns.Known(), 1, "still there after 14:59")
    env.clock = env.clock + 1
    env.tick()
    H.eq(#ns.Known(), 0, "gone after 15:00")
    H.eq(seen.removed[1], seen.waypoints[1], "waypoint removed")
    env.printed = {}
    env.SlashCmdList.FCF("")
    H.eq(#Printed(env, "No known camp objects in Ironforge."), 1, "the list is empty")
end)

-- Someone's report of the Iron Oven where you stand: placed or seen this many seconds ago
local function OvenReport(env, kind, age)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", string.format("1,ironoven,1455,385,736,%s,%d", kind, age),
        "CHANNEL", "Someone")
end

H.test("expiry: another player's camp feature you stand at ends quietly, one met after the minute of grace is new (FRV-1011)", function()
    for _, noTomTom in ipairs({ false, true }) do
        local ns, env, seen = Load({ noTomTom = noTomTom })
        OvenReport(env, "p", 0)
        Later(env)
        H.eq(#seen.sounds, 1, "alerts once")
        ns.HideAlerts()
        env.printed = {}
        OvenInRange(env, true)
        local start = env.clock - 2
        for age = 2, 899 do
            env.clock = start + age
            env.tick()
        end
        env.SlashCmdList.FCF("")
        H.eq(#Printed(env, "Iron Oven"), 1, "listed to its last second")
        H.eq(#seen.removed, 0, "with its waypoint")
        -- its 15 minutes are over, the game still answers for it at this check and the next one
        env.printed = {}
        env.clock = start + 900
        env.tick()
        env.clock = start + 900.25
        env.tick()
        env.FlushTimers()
        H.eq(#seen.sounds, 1, "no second alert")
        H.same(ns.ShownAlertTexts(), {}, "no text")
        H.eq(#env.printed, 0, "no chat line")
        H.eq(#seen.waypoints, noTomTom and 0 or 1, "no new waypoint")
        H.eq(#seen.removed, noTomTom and 0 or 1, "the old one is gone")
        env.SlashCmdList.FCF("")
        H.eq(#Printed(env, "No known camp objects in Ironforge."), 1, "and its line in the list")
        H.same(SentOn(seen, "CHANNEL"), { "1,ironoven,1455,385,736,p,2", "1,ironoven,1455,385,736,p,302",
            "1,ironoven,1455,385,736,p,602" }, "passed on with its placement time, never as seen just now")
        -- the game took it away; a minute later nothing of it is left, and a requirement met then is a new oven
        OvenInRange(env, false)
        env.clock = start + 961
        env.tick()
        H.eq(#env.ForeverCampFeaturesSettings.known, 0, "forgotten")
        OvenInRange(env, true)
        env.tick()
        H.eq(#seen.sounds, 2, "a new find")
        H.eq(seen.sent[#seen.sent].text, "1,ironoven,1455,385,736,s,0", "shared as one")
    end
end)

H.test("expiry: standing at your own camp feature to its end, its last message is the one at 10 minutes (FRV-1011)", function()
    local _, env, seen = Load()
    local start = env.clock
    PlaceOven(env)
    OvenInRange(env, true)
    for age = 0, 901 do
        env.clock = start + age
        env.tick()
    end
    H.same(SentOn(seen, "CHANNEL"), { "1,ironoven,1455,385,736,p,0", "1,ironoven,1455,385,736,p,300",
        "1,ironoven,1455,385,736,p,600" }, "at its placement, after 5 and after 10 minutes")
    H.eq(#seen.sounds, 0, "and no alert")
end)

H.test("expiry: who was told of a camp feature at its start is not alerted at its end; a report with no time left is none (FRV-1011)", function()
    local ns, env, seen = Load()
    env.px = 0.9
    local start = env.clock
    for _, age in ipairs({ 0, 300, 600 }) do
        env.clock = start + age
        env.tick()
        OvenReport(env, "p", age)
    end
    H.eq(#seen.sounds, 1, "told once")
    -- an older version at the oven sends both in its last second: its age, and the oven as seen just now
    env.clock = start + 900
    env.tick()
    OvenReport(env, "p", 900)
    OvenReport(env, "s", 0)
    env.tick()
    H.same({ #seen.sounds, #seen.waypoints, #ns.Known() }, { 1, 1, 0 }, "nothing at its end")
    -- a client that never heard of it
    ns, env, seen = Load()
    env.px = 0.9
    OvenReport(env, "p", 900)
    H.same({ #seen.sounds, #seen.waypoints, #env.ForeverCampFeaturesSettings.known }, { 0, 0, 0 }, "no entry, no alert")
    -- a find that reached its end on the way from the message to the list
    local entry = ns.ReportFind({ key = "ironoven", map = IRONFORGE, x = 0.385, y = 0.736, time = env.clock - 900,
        kind = "p", source = "shared" })
    H.same({ entry == nil, #seen.sounds, #ns.Known() }, { true, 0, 0 }, "also refused by the list itself")
end)

H.test("expiry: a finished camp feature alerts nowhere in its minute of grace: its zone entered, a reload, the options (FRV-1011)", function()
    local ns, env, seen = Load()
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1453,500,500,p,0", "CHANNEL", "Someone")
    ns.SetOption("showShared", false)
    OvenReport(env, "p", 0)
    ns.SetOption("alertOnce", false)
    env.clock = env.clock + 905
    env.tick()
    ns.SetOption("showShared", true)
    env.playerMap = STORMWIND
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    env.tick()
    H.same(AlertTraces(ns, env, seen), { 0, 0, 0, 0 }, "its zone entered after its end")
    -- a /reload next to it, 5 s after its end (Load starts the clock at the same moment)
    local saved = { known = { { key = "ironoven", map = IRONFORGE, x = 0.385, y = 0.736, time = 1795400000 - 905,
        expires = 1795400000 - 5, kind = "p", source = "shared", alerted = true } } }
    ns, env, seen = Load({ saved = saved })
    OvenInRange(env, true)
    env.tick()
    H.same(AlertTraces(ns, env, seen), { 0, 0, 0, 0 }, "after a reload")
    H.eq(#seen.sent, 0, "and nothing is sent")
end)

H.test("expiry: a camp feature placed where one just ended alerts at once and is shared with its own time (FRV-1011)", function()
    local ns, env, seen = Load()
    OvenReport(env, "p", 0)
    OvenInRange(env, true)
    env.clock = env.clock + 910
    env.tick()
    H.eq(#seen.sounds, 1, "the first one ended quietly")
    OvenReport(env, "p", 0)
    H.same({ #seen.sounds, #seen.waypoints, #ns.Known() }, { 2, 2, 1 }, "the next one alerts with its waypoint")
    env.clock = env.clock + 5
    env.tick()
    H.eq(seen.sent[#seen.sent].text, "1,ironoven,1455,385,736,p,5", "in range of it: passed on")
    -- your own one placed a moment after your last one ended: with the option on it alerts once found, as any
    ns, env, seen = Load()
    ns.SetOption("alertOwn", true)
    PlaceOven(env)
    OvenInRange(env, true)
    env.tick()
    env.clock = env.clock + 910
    env.tick()
    H.eq(#seen.sounds, 1, "your first one")
    PlaceOven(env)
    env.tick()
    H.same({ #seen.sounds, #seen.waypoints }, { 2, 2 }, "your next one")
end)

H.test("sharing: what is in range before the channel is joined goes out to it after the join (FRV-1013)", function()
    for _, inGuild in ipairs({ false, true }) do
        local _, env, seen = Load({ timed = true })
        env.inGuild = inGuild
        OvenInRange(env, true)
        env.Advance(9)
        H.eq(env.channel, 0, "the channel is not joined yet")
        H.same(SentOn(seen, "GUILD"), inGuild and { "1,ironoven,1455,385,736,s,0" } or {}, "the guild has it")
        env.printed = {}
        env.SlashCmdList.FCF("debug")
        H.eq(#Printed(env, inGuild and "0 without channel, guild or group" or "1 without channel, guild or group"), 1,
            "the entry counts once in /fcf debug")
        env.Advance(60)
        H.eq(env.channel, 5, "joined")
        H.same(SentOn(seen, "CHANNEL"), { "1,ironoven,1455,385,736,s,0" }, "the channel within a minute")
        env.Advance(230)
        H.eq(#seen.sent, inGuild and 2 or 1, "no route gets it twice within 5 minutes")
        env.Advance(30)
        H.same({ #SentOn(seen, "CHANNEL"), #SentOn(seen, "GUILD") }, { 2, inGuild and 1 or 0 }, "then the channel again")
    end
end)

H.test("sharing: a placement made before the channel is joined goes out to it once, with its age (FRV-1013)", function()
    for _, inGuild in ipairs({ false, true }) do
        local _, env, seen = Load({ timed = true })
        env.inGuild = inGuild
        env.Advance(3)
        PlaceRack(env)
        H.eq(#seen.sent, inGuild and 1 or 0, "at once only where there is a route")
        env.Advance(900)
        local texts = SentOn(seen, "CHANNEL")
        H.eq(#texts, 1, "once in its 15 minutes")
        local age = tonumber(texts[1]:match("^1,tanningrack,1455,385,736,p,(%d+)$"))
        H.eq(age ~= nil and age >= 7 and age <= 15, true, "with its age: " .. texts[1])
        H.same(SentOn(seen, "GUILD"), inGuild and { "1,tanningrack,1455,385,736,p,0" } or {}, "the guild once")
    end
    -- without the channel for good, the guild gets it once
    local _, env, seen = Load({ noChannel = true })
    env.inGuild = true
    PlaceRack(env)
    for _ = 1, 899 do
        env.clock = env.clock + 1
        env.tick()
    end
    H.eq(#seen.sent, 1, "no route gets it again")
end)

H.test("sharing: a placement made in the chat lockdown goes out after it, never once its time is over (FRV-1013)", function()
    for _, seconds in ipairs({ 100, 900 }) do
        local _, env, seen = Load()
        env.C_ChatInfo.InChatMessagingLockdown = function() return true end
        PlaceRack(env)
        for _ = 1, seconds do
            env.clock = env.clock + 1
            env.tick()
        end
        H.eq(#seen.sent, 0, "held back")
        env.C_ChatInfo.InChatMessagingLockdown = function() return false end
        for _ = 1, 400 do
            env.tick()
            env.clock = env.clock + 1
        end
        H.same(SentOn(seen, "CHANNEL"), seconds == 100 and { "1,tanningrack,1455,385,736,p,100" } or {},
            seconds .. " s of lockdown")
    end
end)

H.test("sharing: a message the game refuses is tried again, not at every check, and does not count as sent (FRV-1013)", function()
    local _, env, seen = Load()
    env.refusal = 3
    OvenInRange(env, true)
    PlaceRack(env)
    for _ = 1, 40 do
        env.tick()
        env.clock = env.clock + 0.25
    end
    H.eq(seen.refused, 2, "one try each in the first 10 s")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Sent: CHANNEL 0 (AddonMessageThrottle)"), 1, "none sent in /fcf debug, with the game's answer")
    env.refusal = nil
    for _ = 1, 240 do
        env.tick()
        env.clock = env.clock + 0.25
    end
    local texts = SentOn(seen, "CHANNEL")
    table.sort(texts)
    H.same(texts, { "1,ironoven,1455,385,736,s,0", "1,tanningrack,1455,385,736,p,15" }, "both within the next minute, once")
end)

H.test("sharing: a waiting placement goes out after a reload, only from its own character and only with sharing on (FRV-1013)", function()
    -- the placement waits in the lockdown when the game is left; returns the saved settings
    local function Waiting(share)
        local ns, env, seen = Load()
        ns.SetOption("share", share)
        env.C_ChatInfo.InChatMessagingLockdown = function() return true end
        PlaceRack(env)
        env.tick()
        H.eq(#seen.sent, 0, "held back")
        return env.ForeverCampFeaturesSettings
    end
    local _, env, seen = Load({ saved = Waiting(true) })
    env.tick()
    H.same(SentOn(seen, "CHANNEL"), { "1,tanningrack,1455,385,736,p,0" }, "the same character")
    _, env, seen = Load({ saved = Waiting(true) })
    env.UnitGUID = function() return "Player-6842-0B9E49AD" end
    env.tick()
    H.eq(#seen.sent, 0, "another character of the account")
    -- placed with sharing off: nothing waits, also when it is switched on later
    local ns
    ns, env, seen = Load({ saved = Waiting(false) })
    env.tick()
    ns.SetOption("share", true)
    env.tick()
    H.eq(#seen.sent, 0, "placed with sharing off")
    -- switched off while it waits
    ns, env, seen = Load({ saved = Waiting(true) })
    ns.SetOption("share", false)
    env.tick()
    H.eq(#seen.sent, 0, "sharing switched off")
    -- its object switched off while it waits
    ns, env, seen = Load({ saved = Waiting(true) })
    env.ForeverCampFeaturesSettings.objects.tanningrack = false
    env.tick()
    H.eq(#seen.sent, 0, "its object switched off")
    -- the guild has it, the channel was never joined before the game was left
    _, env, seen = Load({ timed = true })
    env.inGuild = true
    env.Advance(3)
    PlaceRack(env)
    H.eq(#SentOn(seen, "GUILD"), 1, "told to the guild")
    _, env, seen = Load({ saved = env.ForeverCampFeaturesSettings })
    env.tick()
    H.eq(#SentOn(seen, "CHANNEL"), 1, "the channel still gets it")
    -- placed again within 5 minutes: a new object, told at once
    env.clock = env.clock + 60
    PlaceRack(env)
    H.same({ #seen.sent, seen.sent[#seen.sent].text }, { 2, "1,tanningrack,1455,385,736,p,0" }, "the next one")
end)

H.test("once: an object that alerted stays quiet when you come back to its zone, one of another zone waits for you (FRV-182)", function()
    local ns, env, seen = Load()
    H.eq(env.ForeverCampFeaturesSettings.alertOnce, true, "on by default")
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,0", "CHANNEL", "Someone")
    H.eq(#seen.sounds, 1, "first alert")
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    H.eq(#seen.sounds, 1, "still in Ironforge")
    LeaveAndReturn(env, IRONFORGE)
    H.eq(#seen.sounds, 1, "back in Ironforge: no second alert")
    H.eq(#Printed(env, "Loom at"), 0, "and no chat line")
    -- an object of another zone waits for you there, once
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1453,500,500,p,0", "CHANNEL", "Someone")
    H.eq(#seen.sounds, 1, "Stormwind's loom waits")
    Later(env)
    env.playerMap = STORMWIND
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    H.eq(#seen.sounds, 2, "in Stormwind")
    LeaveAndReturn(env, STORMWIND)
    H.eq(#seen.sounds, 2, "back in Stormwind: quiet")
    H.eq(#ns.Known(), 2, "both known")
end)

H.test("once off: an object alerts again only after you left its zone and came back (FRV-182)", function()
    local ns, env, seen = Load()
    ns.SetOption("alertOnce", false)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,0", "CHANNEL", "Someone")
    H.eq(#seen.sounds, 1, "first alert")
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    H.eq(#seen.sounds, 1, "still in Ironforge")
    env.playerMap = DUN_MOROGH
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    H.eq(#seen.sounds, 1, "Dun Morogh has none")
    Later(env)
    env.playerMap = IRONFORGE
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    H.eq(#seen.sounds, 2, "back in Ironforge")
    -- an object of another zone waits for you there
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1453,500,500,p,0", "CHANNEL", "Someone")
    H.eq(#seen.sounds, 2, "Stormwind's loom waits")
    Later(env)
    env.playerMap = STORMWIND
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    H.eq(#seen.sounds, 3, "in Stormwind")
    H.eq(#ns.Known(), 2, "both known")
    -- switched on again, what alerted stays quiet from now on
    ns.SetOption("alertOnce", true)
    LeaveAndReturn(env, STORMWIND)
    H.eq(#seen.sounds, 3, "once again")
end)

-- A loom in Ironforge as a /reload finds it in SavedVariables, alerted before
local function SavedLoom(env_clock, settings)
    settings.known = { { key = "loom", map = IRONFORGE, x = 0.485, y = 0.736, time = env_clock - 60,
        expires = env_clock + 840, kind = "p", source = "shared", alerted = true } }
    return settings
end

H.test("once: a /reload keeps what alerted, also with the dropped \"Reset on reload\" saved as on (FRV-182, FRV-581)", function()
    local clock = 1795400000
    for _, settings in ipairs({ {}, { alertOnceReset = true }, { alertOnce = false, alertOnceReset = true } }) do
        local ns, env, seen = Load({ saved = SavedLoom(clock, settings) })
        H.eq(#ns.Known(), 1, "the loom is still known")
        H.eq(#seen.sounds, 0, "quiet after the reload")
        H.eq(ns.Known()[1].alerted, true, "its mark is kept")
        H.eq(env.ForeverCampFeaturesSettings.alertOnceReset, nil, "the dropped option is gone")
        env.tick()
        H.eq(#seen.sounds, 0, "and quiet a second later")
    end
end)

H.test("once: /fcf debug reset lets every known object alert once more, your own placement stays quiet (FRV-581)", function()
    local clock = 1795400000
    local ns, env, seen = Load({ saved = SavedLoom(clock, {}) })
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1453,500,500,p,0", "CHANNEL", "Someone")
    PlaceRack(env)
    env.SlashCmdList.FCF("debug reset")
    local line = Printed(env, "Known camp objects that may alert once more:")[1]
    H.eq(line:gsub("|c%x%x%x%x%x%x%x%x", ""):match("more: (%d+)"), "2", "the two that are not yours")
    H.eq(#seen.sounds, 1, "the loom of your zone alerts")
    H.eq(#seen.waypoints, 1, "with its waypoint")
    H.eq(ns.Known()[1].alerted, true, "marked again")
    H.eq(ns.Known()[2].alerted, false, "Stormwind's loom waits for you there")
    H.eq(ns.Known()[3].placedByYou, true, "your rack")
    env.tick()
    LeaveAndReturn(env, IRONFORGE)
    H.eq(#seen.sounds, 1, "once")
end)

H.test("waypoints: a repeated alert keeps the waypoint TomTom holds and sets one TomTom removed again, never the chat line (FRV-183)", function()
    local ns, env, seen = Load()
    -- alerts repeat when you come back to the zone
    ns.SetOption("alertOnce", false)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,0", "CHANNEL", "Someone")
    H.eq(#seen.waypoints, 1, "first alert: a waypoint")
    H.eq(#Printed(env, "Loom at"), 0, "no coordinates in the chat")
    LeaveAndReturn(env, IRONFORGE)
    H.eq(#seen.sounds, 2, "the alert repeats")
    H.eq(#seen.waypoints, 1, "its waypoint is still the one")
    H.eq(#Printed(env, "Loom at"), 0, "still no coordinates in the chat")
    -- you arrived at it: TomTom cleared the waypoint itself
    seen.Drop(seen.waypoints[1])
    LeaveAndReturn(env, IRONFORGE)
    H.eq(#seen.sounds, 3, "the alert repeats again")
    H.eq(#seen.waypoints, 2, "the waypoint is set again")
    H.same(seen.waypoints[2], { IRONFORGE, 0.485, 0.736, title = "Loom" }, "in the same place")
    H.eq(#Printed(env, "Loom at"), 0, "and still no chat line")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "TomTom: loaded; waypoint option: on; arrow option: on; TomTom's own arrow: on"), 1, "debug: TomTom")
    H.eq(#Printed(env, "Waypoints set: 1, still in TomTom: 1"), 1, "debug: the waypoints")
    H.eq(#Printed(env, "Last request 0 s ago: Loom -> set"), 1, "debug: the last request")
end)

H.test("waypoints: after a /reload the objects that alerted get their waypoints back, quietly and without the arrow (FRV-183)", function()
    local clock = 1795400000
    local saved = SavedLoom(clock, {})
    -- your own oven, placed and never alerted: it had no waypoint; a rack hidden by the settings gets none
    saved.known[2] = { key = "ironoven", map = IRONFORGE, x = 0.2, y = 0.2, time = clock - 60, expires = clock + 840,
        kind = "p", source = "placed", alerted = true, placedByYou = true }
    saved.known[3] = { key = "tanningrack", map = STORMWIND, x = 0.3, y = 0.3, time = clock - 60, expires = clock + 840,
        kind = "p", source = "shared", alerted = true }
    saved.known[4] = { key = "anvil", map = IRONFORGE, x = 0.4, y = 0.4, time = clock - 60, expires = clock + 840,
        kind = "p", source = "shared", alerted = true }
    saved.objects = { anvil = false }
    local ns, env, seen = Load({ saved = saved })
    H.eq(#seen.waypoints, 0, "nothing before the first check")
    env.tick()
    H.eq(#seen.sounds, 0, "no alert")
    H.eq(#env.printed, 0, "no chat line")
    H.eq(#seen.waypoints, 2, "the loom and the rack of another zone")
    H.same(seen.waypoints[1], { IRONFORGE, 0.485, 0.736, title = "Loom" }, "the loom's")
    H.same(seen.waypoints[2], { STORMWIND, 0.3, 0.3, title = "Tanning Rack" }, "the rack's")
    H.same({ seen.crazy[1], seen.crazy[2] }, { false, false }, "the arrow is left alone")
    env.clock = env.clock + 1
    env.tick()
    H.eq(#seen.waypoints, 2, "only once")
    -- an expired object still loses its waypoint
    env.clock = env.clock + 900
    env.tick()
    H.eq(#seen.removed, 2, "both removed with their objects")
    -- the option off, or no TomTom: nothing to set
    saved = SavedLoom(clock, { waypoint = false })
    ns, env, seen = Load({ saved = saved })
    env.tick()
    H.eq(#seen.waypoints, 0, "the waypoint option is off")
    ns, env, seen = Load({ saved = SavedLoom(clock, {}), noTomTom = true })
    env.tick()
    H.eq(#env.printed, 0, "without TomTom: nothing, also no chat line")
end)

H.test("waypoints: the option off, TomTom refusing or failing put the coordinates in the chat, and /fcf debug says why (FRV-183)", function()
    local ns, env, seen = Load()
    ns.SetOption("waypoint", false)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,0", "CHANNEL", "Someone")
    H.eq(#seen.waypoints, 0, "option off: no waypoint")
    env.FlushTimers()
    H.eq(#Printed(env, "Loom at 48.5, 73.6, Ironforge"), 1, "option off: chat line")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "waypoint option: off"), 1, "debug: the option")
    H.eq(#Printed(env, "No waypoint asked for since login"), 1, "debug: nothing asked")
    -- TomTom returns nothing
    ns, env, seen = Load()
    env.tomTomRefuses = true
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,0", "CHANNEL", "Someone")
    env.FlushTimers()
    H.eq(#Printed(env, "Loom at 48.5, 73.6, Ironforge"), 1, "refused: chat line")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Loom -> TomTom returned no waypoint"), 1, "debug: refused")
    H.eq(#Printed(env, "Waypoints set: 0, still in TomTom: 0"), 1, "debug: none set")
    -- TomTom raises an error: the alert still shows, the error is kept for the debug report
    ns, env, seen = Load()
    env.tomTomError = "attempt to index a nil value"
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,0", "CHANNEL", "Someone")
    H.eq(#seen.sounds, 1, "the alert itself")
    env.FlushTimers()
    H.eq(#Printed(env, "Loom at 48.5, 73.6, Ironforge"), 1, "failed: chat line")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Loom -> TomTom failed: attempt to index a nil value"), 1, "debug: the error")
    -- without TomTom
    ns, env, seen = Load({ noTomTom = true })
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "TomTom: not loaded; waypoint option: on; arrow option: on; TomTom's own arrow: unknown"), 1,
        "debug: no TomTom")
end)

H.test("arrow: the find takes TomTom's arrow unless \"TomTom waypoint arrows\" is off; TomTom's own switch is read (FRV-184, FRV-264)", function()
    local ns, env, seen = Load()
    H.eq(env.ForeverCampFeaturesSettings.waypointArrow, true, "on by default")
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,0", "CHANNEL", "Someone")
    H.eq(seen.crazy[1], false, "the waypoint never takes the arrow by itself")
    H.eq(#seen.arrow, 1, "on: the AddOn points the arrow")
    H.eq(seen.arrow[1].uid, seen.waypoints[1], "at the loom's waypoint")
    H.eq(seen.arrow[1].title, "Loom", "with its title")
    H.eq(seen.arrow[1].distance, 15, "TomTom's default arrival distance when its profile has none")
    ns.SetOption("waypointArrow", false)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,ironoven,1455,200,200,p,0", "CHANNEL", "Someone")
    H.eq(seen.crazy[2], false, "off: no arrow from the waypoint")
    H.eq(#seen.arrow, 1, "off: the arrow is left alone")
    -- TomTom's own "Enable floating waypoint arrow"
    H.eq(ns.TomTomArrowEnabled(), true, "enabled in TomTom")
    env.TomTom.profile.arrow.enable = false
    H.eq(ns.TomTomArrowEnabled(), false, "disabled in TomTom")
    env.TomTom.profile = nil
    env.TomTom.db = { profile = { arrow = { enable = false } } }
    H.eq(ns.TomTomArrowEnabled(), false, "read from TomTom's database when the shortcut is missing")
    env.TomTom.db = nil
    H.eq(ns.TomTomArrowEnabled(), nil, "TomTom without readable settings")
    env.TomTom = nil
    H.eq(ns.TomTomArrowEnabled(), nil, "no TomTom")
end)

--------------------------------------------------------------------------------
-- Faster detection, timing, many finds, the arrow (FRV-262 to FRV-265)
--------------------------------------------------------------------------------

-- The soft target and the nameplates as the test sets them: env.softGUID / env.softName, env.plateNames[unit] and
-- env.plateGUIDs[unit] (a creature's GUID unless the test gives one)
local function FakeUnits(env)
    env.plateNames = {}
    env.plateGUIDs = {}
    env.UnitGUID = function(unit)
        if unit == "softinteract" then return env.softGUID end
        if env.plateNames[unit] then return env.plateGUIDs[unit] or "Creature-0-3299-0-12-1300050-0000A1B2C3" end
        return "Player-6842-00CB83C3"
    end
    env.UnitName = function(unit)
        if unit == "softinteract" then return env.softName end
        return env.plateNames[unit] or "Tester"
    end
end

-- Another player's report of an object: "1,<key>,<map>,<x>,<y>,p,<age>", each from its own sender
local reports = 0
local function Report(env, key, x, age)
    reports = reports + 1
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", string.format("1,%s,1455,%d,736,p,%d", key, x, age or 0),
        "CHANNEL", "Player" .. reports)
end

H.test("hover: a thing whose name comes later alerts when its data arrives; timing shows the wait (FRV-262)", function()
    local ns, env, seen = Load()
    env.SlashCmdList.FCF("debug timing")
    H.eq(#Printed(env, "Timing is on"), 1, "timing on")
    H.eq(env.ForeverCampFeaturesSettings.debugTiming, true, "kept in the settings")
    -- the cursor is on a Fish Bowl whose name the client still looks up
    env.cursor = { type = 4, dataInstanceID = 7, lines = {} }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    H.eq(#ns.Known(), 0, "no name yet")
    env.clock = env.clock + 1
    env.cursor = { type = 4, dataInstanceID = 7, lines = { { leftText = "Fish Bowl" } } }
    env.FireEvent("TOOLTIP_DATA_UPDATE", 8)
    H.eq(#ns.Known(), 0, "the data of another tooltip changes nothing")
    env.FireEvent("TOOLTIP_DATA_UPDATE", 7)
    H.eq(ns.Known()[1].key, "fishbowl", "found when its data arrived")
    H.eq(#seen.sounds, 1, "the alert")
    H.eq(#Printed(env, "Timing: Fish Bowl alerted 1.00 s after the first notice (world cursor +0.00, name arrived +1.00)"),
        1, "the timing line")
    local record = env.ForeverCampFeaturesSettings.timings[1]
    H.same({ record.key, record.delay, record.source }, { "fishbowl", 1, "hover" }, "saved while timing is on")
    env.printed = {}
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Timing of the last alerts (/fcf debug timing: on):"), 1, "the timing section")
    H.eq(#Printed(env, "Fish Bowl 0 s ago: alert 1.00 s after the first notice; world cursor +0.00, name arrived +1.00"),
        1, "its line")
    H.eq(#Printed(env, "without a name at first: 1, named later: 1"), 1, "the hover counts")
    env.SlashCmdList.FCF("debug timing")
    H.eq(#Printed(env, "Timing is off"), 1, "off again")
    H.eq(env.ForeverCampFeaturesSettings.timings, nil, "nothing saved any more")
end)

H.test("timing: measured for the session, saved only while /fcf debug timing is on (FRV-581)", function()
    local _, env = Load({ saved = { timings = { { key = "loom", delay = 1, at = 1795399000, source = "hover", notices = {} } } } })
    H.eq(env.ForeverCampFeaturesSettings.timings, nil, "what an earlier version saved with timing off goes")
    env.cursor = { type = 4, lines = { { leftText = "Fish Bowl" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    H.eq(env.ForeverCampFeaturesSettings.timings, nil, "an alert with timing off is not saved")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Fish Bowl 0 s ago: alert 0.00 s after the first notice"), 1, "but shown in this session")
    env.SlashCmdList.FCF("debug timing")
    H.eq(env.ForeverCampFeaturesSettings.timings[1].key, "fishbowl", "switched on: saved")
    _, env = Load({ saved = env.ForeverCampFeaturesSettings })
    H.eq(env.ForeverCampFeaturesSettings.timings[1].key, "fishbowl", "and kept over a reload")
end)

H.test("hover: a thing that comes under a cursor that does not move is found by the next check (FRV-262)", function()
    local ns, env = Load()
    env.cursor = { type = 4, lines = { { leftText = "Fish Bowl" } } }
    env.tick()
    H.eq(ns.Known()[1] and ns.Known()[1].source, "hover", "found without the event")
    -- a name that arrives later is found by a check too
    ns, env = Load()
    env.cursor = { type = 4, lines = {} }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    env.cursor = { type = 4, lines = { { leftText = "First Aid Kit" } } }
    env.tick()
    H.eq(ns.Known()[1] and ns.Known()[1].key, "firstaidkit", "named later, read by the check")
    -- the same thing at the next checks is read only once
    env.tick()
    env.tick()
    env.printed = {}
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "World tooltips: 2, camp objects: 1, hidden by the client: 0"), 1, "two reads")
    H.eq(#Printed(env, "Read by the cursor timer: 1; without a name at first: 1, named later: 1"), 1, "one by the timer")
end)

H.test("soft target: the object the game offers to interact with alerts in range and is shared (FRV-262)", function()
    local ns, env, seen = Load()
    FakeUnits(env)
    env.softGUID = "GameObject-0-3299-0-12-482901-0000A1B2C3"
    env.softName = "Fish Bowl"
    env.FireEvent("PLAYER_SOFT_INTERACT_CHANGED", "", env.softGUID)
    H.eq(ns.Known()[1] and ns.Known()[1].source, "range", "in range: the interact range")
    H.same(seen.waypoints[1], { IRONFORGE, 0.385, 0.736, title = "Fish Bowl" }, "its waypoint where you stand")
    H.eq(#seen.sent, 1, "shared like an object in range")
    env.tick()
    H.eq(#ns.Known(), 1, "the same target at the next check: nothing new")
    -- a name that comes a moment later, a secret name, a player and no target
    env.softGUID = "GameObject-0-3299-0-12-482955-0000A1B2C4"
    env.softName = nil
    env.FireEvent("PLAYER_SOFT_INTERACT_CHANGED", "", env.softGUID)
    H.eq(#ns.Known(), 1, "no name yet")
    env.softName = "Camp Tent"
    env.tick()
    H.eq(ns.Known()[2] and ns.Known()[2].key, "camptent", "the name came, the check reads it")
    local secret = {}
    env.issecretvalue = function(value) return value == secret end
    env.softGUID = "GameObject-0-3299-0-12-482999-0000A1B2C5"
    env.softName = secret
    env.FireEvent("PLAYER_SOFT_INTERACT_CHANGED", "", env.softGUID)
    env.softGUID = "Player-6842-00CB83C4"
    env.softName = "Tanning Rack"
    env.FireEvent("PLAYER_SOFT_INTERACT_CHANGED", "", env.softGUID)
    env.softGUID = nil
    env.tick()
    H.eq(#ns.Known(), 2, "nothing more")
    env.C_CVar = { GetCVar = function(name) return name == "SoftTargetInteract" and "1" or nil end }
    env.printed = {}
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Interact key (softTargetInteract): 1, gamepad only"), 1, "the player's setting, only read")
    H.eq(#Printed(env, "Soft targets: 3, camp objects: 2, without a name at first: 1, hidden by the client: 1"), 1,
        "the counts")
    H.eq(#Printed(env, "GameObject 482999 \"secret\""), 1, "the last target with its object ID")
end)

-- The Fish Bowl becomes the soft target: the game tells it once
local function FishBowlSoftTarget(env)
    env.softGUID = "GameObject-0-3299-0-12-482901-0000A1B2C3"
    env.softName = "Fish Bowl"
    env.FireEvent("PLAYER_SOFT_INTERACT_CHANGED", "", env.softGUID)
end

H.test("sharing: a find that is not reported again goes out after the join, once (FRV-1013)", function()
    for _, way in ipairs({ "soft target", "left again" }) do
        for _, inGuild in ipairs({ false, true }) do
            local _, env, seen = Load({ timed = true })
            FakeUnits(env)
            env.inGuild = inGuild
            local text = "^1,fishbowl,1455,385,736,s,(%d+)$"
            if way == "soft target" then
                -- you stay at it, with no recipe that needs it
                FishBowlSoftTarget(env)
                env.Advance(9)
            else
                -- a recipe's requirement met for 3 seconds, then you walk away
                text = "^1,ironoven,1455,385,736,s,(%d+)$"
                OvenInRange(env, true)
                env.Advance(3)
                OvenInRange(env, false)
                env.px = 0.9
                env.Advance(6)
            end
            H.eq(env.channel, 0, way .. ": the channel is not joined yet")
            H.eq(#SentOn(seen, "GUILD"), inGuild and 1 or 0, way .. ": the guild has it")
            env.Advance(60)
            local texts = SentOn(seen, "CHANNEL")
            H.eq(#texts, 1, way .. ": the channel within a minute")
            local age = tonumber(texts[1]:match(text))
            H.eq(age ~= nil and age >= 5 and age <= 15, true, way .. ": with its age: " .. texts[1])
            env.Advance(840)
            H.eq(#seen.sent, inGuild and 2 or 1, way .. ": no route gets it again")
        end
    end
end)

H.test("sharing: a soft target held back or refused goes out later, not with sharing off (FRV-1013)", function()
    for _, reason in ipairs({ "lockdown", "refusal", "off" }) do
        local ns, env, seen = Load()
        FakeUnits(env)
        if reason == "refusal" then
            env.refusal = 3
        else
            env.C_ChatInfo.InChatMessagingLockdown = function() return true end
        end
        FishBowlSoftTarget(env)
        for _ = 1, 40 do
            env.tick()
            env.clock = env.clock + 0.25
        end
        H.same({ #seen.sent, seen.refused }, { 0, reason == "refusal" and 1 or nil }, reason .. ": nothing in 10 s")
        env.refusal = nil
        env.C_ChatInfo.InChatMessagingLockdown = function() return false end
        if reason == "off" then ns.SetOption("share", false) end
        for _ = 1, 240 do
            env.tick()
            env.clock = env.clock + 0.25
        end
        local expected = { lockdown = { "1,fishbowl,1455,385,736,s,10" }, refusal = { "1,fishbowl,1455,385,736,s,15" }, off = {} }
        H.same(SentOn(seen, "CHANNEL"), expected[reason], reason .. ": within the next minute, once")
    end
end)

H.test("nameplates: a nameplate that names a camp feature alerts in sight (FRV-262)", function()
    local ns, env, seen = Load()
    FakeUnits(env)
    env.plateNames.nameplate1 = "Ironforge Guard"
    env.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate1")
    H.eq(#ns.Known(), 0, "another unit")
    env.plateNames.nameplate2 = "Repair Bot"
    env.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
    H.eq(ns.Known()[1] and ns.Known()[1].key, "repairbot", "the bot")
    H.eq(ns.Known()[1].source, "hover", "in sight from where you stand")
    H.eq(seen.waypoints[1].title, "Repair Bot (seen from here)", "its waypoint says so")
    H.eq(#seen.sent, 0, "not shared")
    -- a player or a pet named like a camp feature is no find
    env.plateNames.nameplate3, env.plateGUIDs.nameplate3 = "Loom", "Player-6842-00CB83C9"
    env.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
    env.plateNames.nameplate4, env.plateGUIDs.nameplate4 = "Lodestone", "Pet-0-3299-0-12-416-0100A1B2C3"
    env.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate4")
    -- a secret GUID cannot tell what it is
    local secret = {}
    env.issecretvalue = function(value) return value == secret end
    env.plateNames.nameplate5, env.plateGUIDs.nameplate5 = "Greenhouse", secret
    env.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate5")
    H.eq(#ns.Known(), 1, "only the bot")
end)

H.test("many finds: three lines by priority, a smaller line for the rest, one sound (FRV-265)", function()
    local ns, env, seen = Load()
    Report(env, "basiccampfire", 400)
    Report(env, "camptent", 410)
    Report(env, "ironoven", 600)
    Report(env, "tanningrack", 390)
    Report(env, "campchair", 420)
    local texts = ns.ShownAlertTexts()
    H.eq(#texts, 4, "three alerts and the line for the rest")
    H.eq(texts[1]:find("^Iron Oven at") ~= nil, true, "the highest priority on top")
    H.eq(texts[2]:find("^Tanning Rack at") ~= nil, true, "then priority 2")
    H.eq(texts[3]:find("^Camp Chair at") ~= nil, true, "then the newest of priority 3")
    H.eq(texts[4], "... and 2 more Camp Features", "the rest")
    H.eq(#seen.sounds, 1, "one sound for the burst")
    -- 3 seconds later one more: its own burst, its own sound; it waits under the higher ones
    env.clock = env.clock + 3
    Report(env, "fishbowl", 430)
    H.eq(#seen.sounds, 2, "a new burst")
    H.eq(ns.ShownAlertTexts()[4], "... and 3 more Camp Features", "counted with the rest")
    -- the first five end after 7.5 s; the Fish Bowl moves up, the line for the rest is gone
    env.clock = env.clock + 5
    env.ForeverCampFeaturesAlertFrame.scripts.OnUpdate()
    texts = ns.ShownAlertTexts()
    H.eq(#texts, 1, "only the Fish Bowl is left")
    H.eq(texts[1]:find("^Fish Bowl at") ~= nil, true, "it shows now")
    env.clock = env.clock + 3
    env.ForeverCampFeaturesAlertFrame.scripts.OnUpdate()
    H.same(ns.ShownAlertTexts(), {}, "all gone")
end)

H.test("many finds without TomTom: the chat gets three lines by priority and one for the rest (FRV-265)", function()
    local _, env, seen = Load({ noTomTom = true })
    Report(env, "basiccampfire", 400)
    Report(env, "camptent", 410)
    Report(env, "ironoven", 600)
    Report(env, "tanningrack", 390)
    Report(env, "campchair", 420)
    H.eq(#env.printed, 0, "the lines wait for the end of the burst")
    env.FlushTimers()
    H.eq(#env.printed, 4, "three lines and one for the rest")
    H.eq(env.printed[1]:find("Iron Oven at", 1, true) ~= nil, true, "the highest priority first")
    H.eq(env.printed[2]:find("Tanning Rack at", 1, true) ~= nil, true, "then priority 2")
    H.eq(env.printed[3]:find("Camp Chair at", 1, true) ~= nil, true, "then the newest of priority 3")
    H.eq(env.printed[4]:find("... and 2 more Camp Features", 1, true) ~= nil, true, "the rest")
    H.eq(#seen.sounds, 1, "one sound")
end)

H.test("arrow: the highest-priority find of your zone takes it, then the nearest; it moves on when its find ends (FRV-264)", function()
    local _, env, seen = Load()
    local function Arrow()
        return seen.arrow[#seen.arrow] and seen.arrow[#seen.arrow].title
    end
    -- you stand at 38.5; a campfire 25 yards away takes the arrow
    Report(env, "basiccampfire", 410)
    H.eq(Arrow(), "Basic Campfire", "the only find")
    -- an Iron Oven 215 yards away, placed 10 minutes ago: the higher priority takes it
    Report(env, "ironoven", 600, 600)
    H.eq(Arrow(), "Iron Oven", "the higher priority")
    -- a Tanning Rack 25 yards away: a lower priority never takes it
    local count = #seen.arrow
    Report(env, "tanningrack", 360)
    H.eq(#seen.arrow, count, "the arrow stays on the oven")
    -- a Master Forge 65 yards away: the same priority as the oven, nearer
    Report(env, "masterforge", 450)
    H.eq(Arrow(), "Master Forge", "the same priority: the nearest")
    -- another zone's loom never takes it
    count = #seen.arrow
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1453,500,500,p,0", "CHANNEL", "Elsewhere")
    H.eq(#seen.arrow, count, "a find of another zone")
    -- you arrive at the forge: TomTom removes its waypoint, the next check moves the arrow to the oven
    seen.Drop(seen.arrow[#seen.arrow].uid)
    env.tick()
    H.eq(Arrow(), "Iron Oven", "the next one by the same rule")
    -- the oven expires 5 minutes later: the rack is next
    env.clock = env.clock + 301
    env.tick()
    H.eq(Arrow(), "Tanning Rack", "the oven expired")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Arrow: Tanning Rack (priority 2)"), 1, "debug: the arrow's find")
    -- you walk to the rack: inside TomTom's arrival distance it is reached, and the campfire is next
    env.px = 0.37
    env.tick()
    H.eq(Arrow(), "Basic Campfire", "reached: the next one")
end)

H.test("arrow: a find where you stand is reached at once and never takes the arrow from one elsewhere (FRV-264)", function()
    local ns, env, seen = Load()
    local function Arrow()
        return seen.arrow[#seen.arrow] and seen.arrow[#seen.arrow].title
    end
    -- a Loom 100 yards away has the arrow
    Report(env, "loom", 485)
    H.eq(Arrow(), "Loom", "the loom")
    -- you stand at an Iron Oven: the same priority and 0 yards away, but you are there already
    Later(env)
    OvenInRange(env, true)
    env.tick()
    H.eq(ns.Known()[2] and ns.Known()[2].key, "ironoven", "the oven alerted")
    H.eq(#seen.waypoints, 2, "with its waypoint where you stand")
    H.eq(Arrow(), "Loom", "the arrow stays on the loom")
    -- a Tanning Rack you hover: its waypoint is where you stand too
    Later(env)
    env.cursor = { type = 4, lines = { { leftText = "Tanning Rack" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    H.eq(#seen.waypoints, 3, "the rack's waypoint")
    H.eq(Arrow(), "Loom", "still the loom")
    -- you walk away from the oven: it stays reached, and the loom keeps the arrow
    env.px = 0.30
    env.tick()
    H.eq(Arrow(), "Loom", "a reached find does not take the arrow back")
    -- TomTom's own arrival distance counts: at 200 yards you have reached the loom 185 yards away, and every find
    -- is reached, so the AddOn leaves the arrow
    env.TomTom.profile.arrow.arrival = 200
    env.tick()
    env.printed = {}
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Arrow: not set by the AddOn"), 1, "nothing left to point at")
end)

H.test("settings: an object switched off and shared objects while they are hidden leave the list and the alerts", function()
    local ns, env, seen = Load()
    -- coming back to a zone alerts its objects again, your own ones too
    ns.SetOption("alertOnce", false)
    ns.SetOption("alertOwn", true)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,0", "CHANNEL", "Someone")
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", IRON_OVEN_PLACE)
    H.eq(#seen.waypoints, 1, "the loom alerted")
    ns.SetObjectEnabled("loom", false)
    env.playerMap = DUN_MOROGH
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    env.playerMap = IRONFORGE
    env.FireEvent("ZONE_CHANGED_NEW_AREA")
    -- back in Ironforge: your oven alerts again, the loom switched off does not
    H.eq(#seen.waypoints, 2, "one more alert")
    H.eq(seen.waypoints[2].title, "Iron Oven", "the oven's")
    env.printed = {}
    env.SlashCmdList.FCF("")
    H.eq(#Printed(env, "Loom"), 0, "not in the list")
    H.eq(#Printed(env, "Iron Oven"), 1, "your oven is")
    ns.SetObjectEnabled("loom", true)
    ns.SetOption("showShared", false)
    env.printed = {}
    env.SlashCmdList.FCF("")
    H.eq(#Printed(env, "Loom"), 0, "a shared object while shared ones are hidden")
    ns.SetOption("showShared", true)
    env.printed = {}
    env.SlashCmdList.FCF("")
    H.eq(#Printed(env, "Loom"), 1, "shown again")
end)

H.test("off: no checks, no alerts, the channel is left; on brings them back", function()
    local ns, env, seen = Load()
    env.SlashCmdList.FCF("off")
    H.eq(env.ForeverCampFeaturesSettings.enabled, false, "disabled")
    H.eq(env.tick, nil, "no checks")
    env.FlushTimers()
    H.eq(env.channel, 0, "channel left")
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,0", "CHANNEL", "Someone")
    env.cursor = { type = 4, lines = { { leftText = "Tanning Rack" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    H.eq(#ns.Known(), 0, "nothing while off")
    env.SlashCmdList.FCF("on")
    env.FlushTimers()
    H.eq(env.tick ~= nil, true, "checks again")
    H.eq(env.channel, 5, "channel joined again")
    H.eq(#seen.sounds, 0, "no alert while off")
end)

-- The title on TomTom's arrow as the AddOn set it last
local function ArrowTitle(seen)
    return seen.arrow[#seen.arrow] and seen.arrow[#seen.arrow].title
end

H.test("off: /fcf off takes the AddOn's waypoints away, never your own; on brings back those of what still stands (FRV-1012)", function()
    local _, env, seen = Load()
    env.TomTom:AddWaypoint(IRONFORGE, 0.1, 0.1, { title = "My own" })
    Report(env, "ironoven", 600, 600)
    Report(env, "tanningrack", 800)
    Report(env, "loom", 200)
    env.tick()
    H.same(seen.Held(), { "Iron Oven", "Loom", "My own", "Tanning Rack" }, "three finds and your own")
    -- you remove the loom's waypoint yourself: it does not come back
    for _, waypoint in ipairs(seen.waypoints) do
        if waypoint.title == "Loom" then seen.Drop(waypoint) end
    end
    env.SlashCmdList.FCF("off")
    H.same(seen.Held(), { "My own" }, "off: only your own is left")
    env.SlashCmdList.FCF("on")
    H.same(seen.Held(), { "Iron Oven", "My own", "Tanning Rack" }, "on: the finds have theirs again")
    local count = #seen.arrow
    env.tick()
    H.eq(#seen.arrow, count + 1, "the arrow is set again")
    H.eq(ArrowTitle(seen), "Iron Oven", "on the highest priority")
    H.eq(#seen.sounds, 1, "without an alert")
    -- off for 6 minutes: the oven's 15 minutes are over, the rack still stands
    env.SlashCmdList.FCF("off")
    env.clock = env.clock + 360
    env.SlashCmdList.FCF("on")
    env.tick()
    H.same(seen.Held(), { "My own", "Tanning Rack" }, "the expired one stays gone")
    H.eq(ArrowTitle(seen), "Tanning Rack", "the arrow on what is left")
end)

H.test("off: a find you had been to does not take the arrow after off and on (FRV-1012)", function()
    local _, env, seen = Load()
    Report(env, "loom", 390)
    Report(env, "tanningrack", 800)
    env.tick()
    H.eq(ArrowTitle(seen), "Tanning Rack", "the loom is where you stand")
    env.px = 0.6
    env.SlashCmdList.FCF("off")
    env.SlashCmdList.FCF("on")
    env.tick()
    H.same(seen.Held(), { "Loom", "Tanning Rack" }, "both are back")
    H.eq(ArrowTitle(seen), "Tanning Rack", "the loom stays reached")
end)

H.test("settings: what you switch off loses its waypoint and the arrow moves on; switched on it comes back (FRV-1012)", function()
    local ns, env, seen = Load()
    Report(env, "ironoven", 600)
    Report(env, "tanningrack", 800)
    env.tick()
    H.eq(ArrowTitle(seen), "Iron Oven", "the higher priority")
    ns.SetObjectEnabled("ironoven", false)
    H.same(seen.Held(), { "Tanning Rack" }, "one feature off")
    env.tick()
    H.eq(ArrowTitle(seen), "Tanning Rack", "the arrow moved to the next find")
    ns.SetObjectEnabled("ironoven", true)
    H.same(seen.Held(), { "Iron Oven", "Tanning Rack" }, "on again")
    env.tick()
    H.eq(ArrowTitle(seen), "Iron Oven", "the arrow by the same rule")
    ns.ToggleProfession("COOKING")
    H.same(seen.Held(), { "Tanning Rack" }, "its profession off")
    ns.ToggleProfession("COOKING")
    H.eq(#seen.Held(), 2, "its profession on")
    ns.SetAllObjects(false)
    H.same(seen.Held(), {}, "all off")
    ns.SetAllObjects(true)
    H.eq(#seen.Held(), 2, "all on")
    -- the campfire you see yourself stays when the others' finds are hidden
    Later(env)
    env.cursor = { type = 4, lines = { { leftText = "Basic Campfire" } } }
    env.FireEvent("WORLD_CURSOR_TOOLTIP_UPDATE", 0)
    H.eq(#seen.Held(), 3, "a campfire you hover")
    ns.SetOption("showShared", false)
    H.same(seen.Held(), { "Basic Campfire (seen from here)" }, "others' finds hidden: your own find keeps its waypoint")
    -- while the AddOn is off nothing comes back, Defaults switches every feature on
    env.SlashCmdList.FCF("off")
    ns.SetOption("showShared", true)
    H.same(seen.Held(), {}, "nothing while off")
    ns.SetAllObjects(false)
    env.SlashCmdList.FCF("on")
    H.same(seen.Held(), {}, "every feature is off")
    ns.settings:ResetSet("*")
    H.eq(#seen.Held(), 3, "Defaults brings them back")
    -- with the waypoint option off none is set
    env.SlashCmdList.FCF("off")
    ns.SetOption("waypoint", false)
    env.SlashCmdList.FCF("on")
    H.same(seen.Held(), {}, "the waypoint option is off")
end)

H.test("off: a waypoint of your own object does not come back with its option off meanwhile (FRV-1012)", function()
    local ns, env, seen = Load()
    ns.SetOption("alertOwn", true)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", IRON_OVEN_PLACE)
    OvenInRange(env, true)
    env.tick()
    H.same(seen.Held(), { "Iron Oven" }, "your oven alerted")
    OvenInRange(env, false)
    env.SlashCmdList.FCF("off")
    ns.SetOption("alertOwn", false)
    env.SlashCmdList.FCF("on")
    env.tick()
    H.same(seen.Held(), {}, "it stays quiet now")
end)

H.test("settings: what was off during a /reload gets its waypoint when it is switched on again (FRV-1047)", function()
    local clock = 1795400000
    local saved = SavedLoom(clock, { objects = { loom = false } })
    -- your own oven that never alerted had no waypoint, it gets none either
    saved.objects.ironoven = false
    saved.known[2] = { key = "ironoven", map = IRONFORGE, x = 0.2, y = 0.2, time = clock - 60, expires = clock + 840,
        kind = "p", source = "placed", alerted = true, placedByYou = true }
    local ns, env, seen = Load({ saved = saved })
    env.tick()
    H.same(seen.Held(), {}, "nothing while they are off")
    ns.SetObjectEnabled("loom", true)
    ns.SetObjectEnabled("ironoven", true)
    H.same(seen.Held(), { "Loom" }, "the loom's is back")
    env.tick()
    H.eq(ArrowTitle(seen), "Loom", "the arrow by the same rule as without the reload")
    H.eq(#seen.sounds, 0, "without an alert")
    ns.SetObjectEnabled("loom", false)
    ns.SetObjectEnabled("loom", true)
    H.eq(#seen.waypoints, 2, "off and on again after that: set once more")
    -- the others' finds hidden during the reload
    ns, env, seen = Load({ saved = SavedLoom(clock, { showShared = false }) })
    env.tick()
    H.same(seen.Held(), {}, "others' finds are hidden")
    -- the AddOn off and on meanwhile changes nothing
    env.SlashCmdList.FCF("off")
    env.SlashCmdList.FCF("on")
    H.same(seen.Held(), {}, "still hidden")
    ns.SetOption("showShared", true)
    H.same(seen.Held(), { "Loom" }, "shown again")
    -- its time over before it is switched on
    ns, env, seen = Load({ saved = SavedLoom(clock, { objects = { loom = false } }) })
    env.tick()
    env.clock = env.clock + 900
    ns.SetObjectEnabled("loom", true)
    H.same(seen.Held(), {}, "none for one that is gone")
end)

H.test("slash commands: the list, help, debug, test and errors", function()
    local ns, env = Load()
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,60", "CHANNEL", "Someone")
    env.printed = {}
    env.SlashCmdList.FCF("")
    H.eq(#Printed(env, "Camp objects in Ironforge:"), 1, "list header")
    H.eq(#Printed(env, "48.5, 73.6 · 100 yd · placed 1 min ago · shared"), 1, "list line")
    H.eq(#env.printed, 2, "the list alone: no pointer to the help after it (FRV-181)")
    env.SlashCmdList.FCF("help")
    H.eq(#Printed(env, "/fcf debug objects"), 1, "help")
    -- the debug report runs every section (its lines are for the in-game test)
    OvenInRange(env, true)
    env.tick()
    env.printed = {}
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Lobster Stew (18245), known: true: Iron Oven = true"), 1, "probe line")
    H.eq(#Printed(env, "In range now: Iron Oven"), 1, "in range line")
    H.eq(#Printed(env, "Channel ForeverCampFeatures: joined as 5"), 1, "channel line")
    H.eq(#Printed(env, "Outgoing AddOn messages restricted (the tournament realm flag): false"), 1, "restriction line")
    env.SlashCmdList.FCF("debug objects")
    H.eq(#Printed(env, "placement spell 1300001 \"Iron Oven\": Places an Iron Oven for 15 min."), 1, "objects")
    env.SlashCmdList.FCF("test")
    H.eq(ns.ShownAlertTexts()[1]:find("^Iron Oven at 50.0, 50.0, Ironforge.*%(test%)$") ~= nil, true, "test alert")
    H.eq(#Printed(env, "Iron Oven at 50.0, 50.0, Ironforge"), 0, "TomTom would hold its waypoint: no chat line")
    env.SlashCmdList.FCF("bogus")
    H.eq(#Printed(env, "Failed to find subcommand 'bogus'"), 1, "unknown command")
    -- the list is the bare command, as the help says
    env.SlashCmdList.FCF("list")
    H.eq(#Printed(env, "Failed to find subcommand 'list'"), 1, "no hidden list subcommand")
    env.SlashCmdList.FCF("debug things")
    H.eq(#Printed(env, "Invalid value 'things' for 'debug' (expected objects, reset, timing)"), 1, "bad value")
    env.SlashCmdList.FCF("on now")
    H.eq(#Printed(env, "Wrong number of arguments for 'on' (expected 0)"), 1, "argument count")
    env.SlashCmdList.FCF("debug objects now")
    H.eq(#Printed(env, "Wrong number of arguments for 'debug' (expected 0-1)"), 1, "argument range")
    H.eq(#ns.Known(), 2, "known objects")
end)

H.test("slash commands: the bare command prints the list and nothing else, also when it is empty (FRV-181)", function()
    local _, env = Load()
    env.SlashCmdList.FCF("")
    H.eq(#env.printed, 1, "one line")
    H.eq(#Printed(env, "No known camp objects in Ironforge."), 1, "the empty list")
    H.eq(#Printed(env, "/fcf help"), 0, "no pointer to the help")
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,60", "CHANNEL", "Someone")
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,ironoven,1455,385,736,p,60", "CHANNEL", "Someone")
    env.printed = {}
    env.SlashCmdList.FCF("")
    H.eq(#env.printed, 3, "the header and one line per object")
    H.eq(#Printed(env, "Camp objects in Ironforge:"), 1, "the header")
    H.eq(env.printed[2]:find("Iron Oven", 1, true) ~= nil, true, "the nearest first")
    -- spaces alone are the bare command too
    env.printed = {}
    env.SlashCmdList.FCF("  ")
    H.eq(#env.printed, 3, "spaces only: the list too")
    -- disabled: the hint how to enable it stays
    env.SlashCmdList.FCF("off")
    env.printed = {}
    env.SlashCmdList.FCF("")
    H.eq(#env.printed, 1, "one line while disabled")
    H.eq(#Printed(env, "Forever Camp Features is disabled. Use /fcf on to enable it."), 1, "the hint")
end)

H.test("sound: Raid Warning by default, the sound picked in the settings on the next alert, none while off (FRV-121)", function()
    local ns, env, seen = Load()
    H.eq(env.ForeverCampFeaturesSettings.alertSoundKit, "RAID_WARNING", "default")
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,0", "CHANNEL", "Someone")
    H.eq(seen.sounds[1], 8959, "Raid Warning")
    ns.SetOption("alertSoundKit", "READY_CHECK")
    ns.PreviewSound("READY_CHECK")
    H.eq(seen.sounds[2], 8960, "the preview of the picked sound")
    Later(env)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,ironoven,1455,200,200,p,0", "CHANNEL", "Someone")
    H.eq(seen.sounds[3], 8960, "the next alert plays it")
    ns.SetOption("alertSoundKit", "NO_SUCH_SOUND")
    H.eq(env.ForeverCampFeaturesSettings.alertSoundKit, "READY_CHECK", "a sound the client lacks changes nothing")
    ns.SetOption("alertSound", false)
    Later(env)
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,tanningrack,1455,300,300,p,0", "CHANNEL", "Someone")
    H.eq(#seen.sounds, 3, "no sound while Sound is off")
end)

H.test("look: the alert's settings are checked at load; a sound the client no longer has falls back (FRV-121, FRV-122)", function()
    local _, env = H.LoadAddon("addons/ForeverCampFeatures", FILES)
    env.SOUNDKIT = { RAID_WARNING = 8959, READY_CHECK = 8960 }
    env.ForeverCampFeaturesSettings = {
        alertSoundKit = "REMOVED_IN_A_PATCH",
        alertFont = 12,
        alertFontSize = 99,
        alertTextColor = { r = 1, g = "x", b = 1 },
        alertBackground = { r = 0.5, g = 0.5, b = 0.5, a = 2 },
        alertPosition = { x = 10, y = "up" }
    }
    env.FireEvent("ADDON_LOADED", "ForeverCampFeatures")
    local db = env.ForeverCampFeaturesSettings
    H.eq(db.alertSoundKit, "RAID_WARNING", "sound")
    H.eq(db.alertFont, "default", "font: the game's own")
    H.eq(db.alertFontSize, 40, "size clamped")
    H.same(db.alertTextColor, { r = 1, g = 0.82, b = 0 }, "text color: the default")
    H.same(db.alertBackground, { r = 0.5, g = 0.5, b = 0.5 }, "background: its color")
    H.eq(db.alertBackgroundOpacity, 100, "its opacity, a part of the color before 1.9.0, clamped")
    H.eq(db.alertPosition, nil, "position: the default place")
    -- what was set before a /reload is kept as it is
    _, env = H.LoadAddon("addons/ForeverCampFeatures", FILES)
    env.SOUNDKIT = { RAID_WARNING = 8959, READY_CHECK = 8960 }
    local saved = {
        alertSoundKit = "READY_CHECK",
        alertFont = "Fonts\\MORPHEUS.TTF",
        alertFontSize = 30,
        alertTextColor = { r = 0.5, g = 1, b = 0.25 },
        alertBackground = { r = 0, g = 0, b = 0 },
        alertBackgroundOpacity = 0,
        alertPosition = { x = -100, y = 250 }
    }
    env.ForeverCampFeaturesSettings = {}
    for key, value in pairs(saved) do
        env.ForeverCampFeaturesSettings[key] = value
    end
    env.FireEvent("ADDON_LOADED", "ForeverCampFeatures")
    for key, value in pairs(saved) do
        H.same(env.ForeverCampFeaturesSettings[key], value, key .. " kept")
    end
    -- as a version before 1.9.0 saved them: the game's own font, and the opacity in the color
    _, env = Load({ saved = { alertFont = "", alertBackground = { r = 0.1, g = 0.2, b = 0.3, a = 0.35 } } })
    db = env.ForeverCampFeaturesSettings
    H.same({ db.alertFont, db.alertBackground, db.alertBackgroundOpacity },
        { "default", { r = 0.1, g = 0.2, b = 0.3 }, 35 }, "the same look")
end)

H.test("look: Defaults restores the look and leaves the alerts' place (FRV-122, FRV-581)", function()
    local ns, env = Load()
    local db = env.ForeverCampFeaturesSettings
    ns.SetOption("alertSoundKit", "READY_CHECK")
    ns.SetOption("alertFont", "Fonts\\ARIALN.TTF")
    ns.SetOption("alertFontSize", 33)
    ns.SetOption("alertTextColor", { r = 1, g = 1, b = 1 })
    ns.SetOption("alertBackgroundOpacity", 0)
    ns.SetAlertPosition({ x = 40, y = -60 })
    H.same({ db.alertSoundKit, db.alertFont, db.alertFontSize }, { "READY_CHECK", "Fonts\\ARIALN.TTF", 33 }, "changed")
    H.same(db.alertPosition, { x = 40, y = -60 }, "moved")
    ns.settings:ResetSet("*")
    H.same({ db.alertSoundKit, db.alertFont, db.alertFontSize, db.alertBackgroundOpacity },
        { "RAID_WARNING", "default", 20, 50 }, "defaults")
    H.same(db.alertTextColor, { r = 1, g = 0.82, b = 0 }, "text color")
    H.same(db.alertPosition, { x = 40, y = -60 }, "the place is no setting: Reset position moves them back")
end)

H.test("look: the text stays as long as the settings say, then fades (FRV-591)", function()
    local ns, env = Load()
    local function ShownAfter(seconds)
        env.clock = env.clock + seconds
        env.ForeverCampFeaturesAlertFrame.scripts.OnUpdate()
        return #ns.ShownAlertTexts()
    end
    env.SlashCmdList.FCF("test")
    H.same({ ShownAfter(7), ShownAfter(1) }, { 1, 0 }, "6 seconds and the fading by default")
    ns.SetOption("alertSeconds", 15)
    env.SlashCmdList.FCF("test")
    H.same({ ShownAfter(16), ShownAfter(1) }, { 1, 0 }, "15 seconds")
end)

H.test("look: the newest alert sits a quarter of the screen above the center, or where it was moved (FRV-122)", function()
    local ns, env = Load()
    local frame = env.ForeverCampFeaturesAlertFrame
    local anchors = {}
    frame.SetPoint = function(_, point, relativeTo, relativePoint, x, y)
        anchors[#anchors + 1] = { point, relativeTo == env.UIParent, relativePoint, x, y }
    end
    env.UIParent.GetHeight = function() return 768 end
    env.SlashCmdList.FCF("test")
    H.same(anchors[#anchors], { "CENTER", true, "CENTER", 0, 192 }, "a quarter of 768 above the center")
    ns.SetAlertPosition({ x = -300, y = 50 })
    H.same(anchors[#anchors], { "CENTER", true, "CENTER", -300, 50 }, "the moved place")
    ns.SetAlertPosition(nil)
    H.same(anchors[#anchors], { "CENTER", true, "CENTER", 0, 192 }, "Reset position")
end)

H.test("look: Move shows a preview until Done, switching the text or the AddOn off ends it (FRV-122)", function()
    local ns, env = Load()
    ns.SetMoving(true)
    H.eq(ns.IsMoving(), true, "moving")
    H.eq(env.ForeverCampFeaturesAlertFrame:IsShown(), true, "the preview shows")
    ns.SetMoving(false)
    H.eq(env.ForeverCampFeaturesAlertFrame:IsShown(), false, "Done hides it")
    ns.SetMoving(true)
    ns.SetOption("alertText", false)
    H.eq(ns.IsMoving(), false, "text off")
    ns.SetOption("alertText", true)
    ns.SetMoving(true)
    env.SlashCmdList.FCF("test")
    H.eq(ns.IsMoving(), false, "Test shows the alert instead")
    ns.SetMoving(true)
    env.SlashCmdList.FCF("off")
    H.eq(ns.IsMoving(), false, "AddOn off")
end)

H.test("look: while the settings page shows, the alert draws above the settings window, else with the HUD (FRV-122)", function()
    local ns, env = Load()
    local frame = env.ForeverCampFeaturesAlertFrame
    frame.SetFrameStrata = function(self, strata) self.strata = strata end
    env.SlashCmdList.FCF("test")
    H.eq(frame.strata, "HIGH", "no settings open")
    -- the settings page is open: its Test button's alert must not hide behind the window (HIGH, centered)
    local shown = true
    ns.IsSettingsShown = function() return shown end
    env.SlashCmdList.FCF("test")
    H.eq(frame.strata, "FULLSCREEN_DIALOG", "over the settings window")
    shown = false
    ns.UpdateAlertStrata()
    H.eq(frame.strata, "HIGH", "back when the page closes")
    ns.SetMoving(true)
    H.eq(frame.strata, "FULLSCREEN_DIALOG", "the Move preview")
    ns.SetMoving(false)
    H.eq(frame.strata, "HIGH", "Move done")
end)

H.test("look: the font list is the game's fonts and LibSharedMedia's others, named in the settings (FRV-122)", function()
    local ns, env = Load()
    local names = {}
    for index, font in ipairs(ns.FontChoices()) do
        names[index] = font.name
    end
    H.same(names, { "Friz Quadrata", "Arial Narrow", "Skurri", "Morpheus", "2002", "2002 Bold" }, "the game's")
    env.LibStub = function(name, silent)
        H.eq(silent, true, "no error without the library")
        if name == "LibSharedMedia-3.0" then
            return { HashTable = function()
                return { ["Friz Quadrata TT"] = "Fonts/frizqt__.ttf", Expressway = "Interface\\AddOns\\Media\\Expressway.ttf",
                    ["Accidental Presidency"] = "Interface\\AddOns\\Media\\AP.ttf" }
            end }
        end
    end
    local choices = ns.FontChoices()
    H.eq(#choices, 8, "two more; Friz Quadrata is there already")
    H.same(choices[7], { name = "Accidental Presidency", path = "Interface\\AddOns\\Media\\AP.ttf", shared = true }, "A-Z")
    H.eq(ns.FontName("default"), "Game default", "the client's own")
    H.eq(ns.FontName("Interface\\AddOns\\Media\\Expressway.ttf"), "Expressway", "a shared font")
    H.eq(ns.FontName("Interface\\AddOns\\Gone\\Font.ttf"), "Font.ttf", "a font no longer listed")
end)

H.test("saved data: broken and expired entries are dropped at load, live ones kept", function()
    local ns, env = H.LoadAddon("addons/ForeverCampFeatures", FILES)
    env.clock = 1795400000
    env.ForeverCampFeaturesSettings = {
        enabled = "yes",
        objects = { loom = false, stove = false, ironoven = "off" },
        known = {
            { key = "loom", map = 1455, x = 0.5, y = 0.5, time = env.clock - 100, expires = env.clock + 800, kind = "p", source = "shared" },
            { key = "loom", map = 1455, x = 0.5, y = 0.5, time = env.clock - 1000, expires = env.clock - 100, kind = "p", source = "shared" },
            { key = "stove", map = 1455, x = 0.5, y = 0.5, time = env.clock, expires = env.clock + 900, kind = "p", source = "shared" },
            "broken"
        },
        chars = { a = { foci = { ["Iron Oven"] = LOBSTER_STEW } }, b = "broken" }
    }
    env.FireEvent("ADDON_LOADED", "ForeverCampFeatures")
    local db = env.ForeverCampFeaturesSettings
    H.eq(db.enabled, true, "enabled reset to its default")
    H.same({ db.objects.loom, db.objects.stove, db.objects.ironoven }, { false, nil, true }, "objects")
    H.eq(#db.known, 1, "known")
    H.eq(db.known[1].alerted, false, "alerts again after a reload")
    H.eq(db.chars.b, nil, "broken character data")
    H.eq(db.chars.a.foci["Iron Oven"], LOBSTER_STEW, "character data kept")
    H.eq(ns.IsObjectEnabled("loom"), false, "loom off")
    H.eq(ns.IsObjectEnabled("ironoven"), true, "oven on")
end)

local COOKING = { "basiccampfire", "journeymancampfire", "expertcampfire", "cookiesfeast", "ironoven" }

H.test("settings: a profession's features switch together, on unless all of them are on already (FRV-158)", function()
    local ns, env = Load()
    H.eq(ns.ToggleProfession("COOKING"), false, "all on: the click switches them off")
    for _, key in ipairs(COOKING) do
        H.eq(ns.IsObjectEnabled(key), false, key .. " off")
    end
    H.eq(ns.IsObjectEnabled("loom"), true, "another profession's stays")
    ns.SetObjectEnabled("ironoven", true)
    H.eq(ns.ToggleProfession("COOKING"), true, "only one on: the click switches all on")
    for _, key in ipairs(COOKING) do
        H.eq(ns.IsObjectEnabled(key), true, key .. " on")
    end
    H.eq(ns.ToggleProfession("JEWELCRAFTING"), nil, "a profession without features")
end)

-- The settings of FRV-591 -------------------------------------------------------------------------------------------

H.test("/fcf test shows what an alert would: no text, sound or chat line that is switched off (FRV-581, FRV-591)", function()
    local ns, env, seen = Load()
    ns.SetOption("alertText", false)
    env.SlashCmdList.FCF("test")
    H.eq(#ns.ShownAlertTexts(), 0, "no text")
    H.eq(#Printed(env, "\"Text on the screen\" is switched off in the settings, so alerts show no text."), 1, "it says why")
    H.eq(#seen.sounds, 1, "the sound")
    ns.SetOption("alertText", true)
    ns.SetOption("alertSound", false)
    ns.SetOption("chatLine", "always")
    env.printed = {}
    env.SlashCmdList.FCF("test")
    H.eq(#ns.ShownAlertTexts(), 1, "the text")
    H.eq(#seen.sounds, 1, "no sound")
    H.eq(#Printed(env, "Iron Oven at 50.0, 50.0, Ironforge"), 1, "the chat line")
end)

H.test("chat line: without a waypoint by default, always or never (FRV-591)", function()
    for _, case in ipairs({ { nil, 0, 1 }, { "noWaypoint", 0, 1 }, { "always", 1, 1 }, { "never", 0, 0 } }) do
        for index, noTomTom in ipairs({ false, true }) do
            local ns, env = Load({ noTomTom = noTomTom })
            if case[1] then ns.SetOption("chatLine", case[1]) end
            Report(env, "loom", 485)
            env.FlushTimers()
            H.eq(#Printed(env, "Loom at 48.5, 73.6"), case[index + 1],
                (case[1] or "default") .. (noTomTom and " without TomTom" or " with TomTom"))
        end
    end
end)

-- A fight that lasts until the test ends it
local function StartFight(env)
    local fighting = true
    env.InCombatLockdown = function() return fighting end
    return function() fighting = false end
end

H.test("hold: an alert found in a fight comes when it ends, its waypoint and chat line at once (FRV-591)", function()
    local ns, env, seen = Load()
    H.eq(ns.GetDB().holdAlerts, false, "off by default")
    ns.SetOption("holdAlerts", true)
    ns.SetOption("chatLine", "always")
    Report(env, "camptent", 410)
    H.same({ #ns.ShownAlertTexts(), #seen.sounds }, { 1, 1 }, "outside a fight nothing waits")
    Later(env)
    env.clock = env.clock + 10
    env.ForeverCampFeaturesAlertFrame.scripts.OnUpdate()
    local EndFight = StartFight(env)
    Report(env, "loom", 485)
    Report(env, "ironoven", 600)
    env.tick()
    Later(env)
    H.same({ #ns.ShownAlertTexts(), #seen.sounds }, { 0, 1 }, "no text, no sound in the fight")
    H.eq(#seen.waypoints, 3, "the waypoints are set")
    H.eq(#Printed(env, "Loom at 48.5"), 1, "and the chat has its line")
    EndFight()
    env.tick()
    H.eq(#ns.ShownAlertTexts(), 2, "both texts after it")
    H.eq(ns.ShownAlertTexts()[1]:find("^Iron Oven at") ~= nil, true, "by priority")
    H.eq(#seen.sounds, 2, "one sound for both")
    env.tick()
    Later(env)
    env.tick()
    H.eq(#seen.sounds, 2, "only once")
    H.eq(#Printed(env, "Loom at 48.5"), 1, "no second chat line")
end)

H.test("hold: one that expired in the fight or was hidden never comes, off alerts in the fight (FRV-591)", function()
    local ns, env, seen = Load()
    ns.SetOption("holdAlerts", true)
    local EndFight = StartFight(env)
    -- placed 14 minutes ago: gone when the fight ends
    Report(env, "loom", 485, 840)
    Report(env, "ironoven", 600)
    Report(env, "tanningrack", 390)
    ns.SetObjectEnabled("tanningrack", false)
    env.clock = env.clock + 90
    EndFight()
    env.tick()
    local texts = ns.ShownAlertTexts()
    H.eq(#texts, 1, "one of three")
    H.eq(texts[1]:find("^Iron Oven at") ~= nil, true, "the one that still stands")
    -- the option switched off in the fight: what it held comes at the next check
    env.clock = env.clock + 2
    StartFight(env)
    Report(env, "camptent", 410)
    local before = #seen.sounds
    ns.SetOption("holdAlerts", false)
    env.tick()
    H.eq(#seen.sounds, before + 1, "released")
    env.clock = env.clock + 2
    Report(env, "campchair", 420)
    H.eq(#seen.sounds, before + 2, "and in a fight at once")
end)

H.test("hold: a /reload in the fight does not lose the alert, /fcf off does (FRV-591)", function()
    local ns, env, seen = Load()
    ns.SetOption("holdAlerts", true)
    StartFight(env)
    Report(env, "loom", 485)
    H.eq(ns.Known()[1].held, true, "held")
    ns, env, seen = Load({ saved = env.ForeverCampFeaturesSettings })
    H.eq(#seen.sounds, 1, "the loom alerts after the reload")
    H.eq(ns.Known()[1].held, nil, "nothing is held any more")
    StartFight(env)
    Report(env, "ironoven", 600)
    env.SlashCmdList.FCF("off")
    H.eq(ns.Known()[2].held, nil, "switched off: dropped")
end)

H.test("distance: a shared camp feature farther away than the limit alerts when you come closer (FRV-591)", function()
    local ns, env, seen = Load()
    H.eq(ns.GetDB().sharedDistance, 0, "no limit by default")
    Report(env, "camptent", 900)
    H.eq(#seen.sounds, 1, "the whole zone")
    Later(env)
    ns.SetOption("sharedDistance", 100)
    -- you stand at 38.5; the zone is 1000 yards wide
    Report(env, "loom", 685)
    Report(env, "ironoven", 480)
    H.eq(#seen.sounds, 1 + 1, "the oven at 95 yards alerts")
    H.eq(#seen.waypoints, 2, "the loom at 300 yards does not")
    H.eq(ns.Known()[2].alerted, false, "but it is known")
    env.printed = {}
    env.SlashCmdList.FCF("")
    H.eq(#Printed(env, "68.5, 73.6"), 1, "and listed")
    Later(env)
    env.tick()
    H.eq(#seen.sounds, 2, "still too far")
    env.px = 0.6
    env.tick()
    H.eq(#seen.sounds, 3, "85 yards away now")
    -- a limit switched off lets what it kept back alert
    Later(env)
    Report(env, "tanningrack", 100)
    H.eq(#seen.sounds, 3, "500 yards away")
    env.tick()
    ns.SetOption("sharedDistance", 0)
    env.tick()
    H.eq(#seen.sounds, 4, "no limit any more")
end)

H.test("distance: your own find always alerts, and without a position there is no limit (FRV-591)", function()
    local ns, env, seen = Load()
    ns.SetOption("sharedDistance", 50)
    -- a rack reported 75 yards away; you see it yourself, from here
    Report(env, "tanningrack", 460)
    H.eq(#seen.sounds, 0, "too far")
    HoverRack(env)
    H.eq(#ns.Known(), 1, "the same rack")
    H.eq(#seen.sounds, 1, "seen")
    -- the client gives no position
    Later(env)
    env.px = nil
    Report(env, "loom", 900)
    H.eq(#seen.sounds, 2, "no position: no limit")
    -- nor the map's size
    ns, env, seen = Load()
    env.C_Map.GetMapWorldSize = function() return 0, 0 end
    ns.SetOption("sharedDistance", 50)
    Report(env, "ironoven", 900)
    H.eq(#seen.sounds, 1, "no size: no limit")
end)

H.test("share with guild and group: the channel is left, reports go to and come from them alone (FRV-591)", function()
    local ns, env, seen = Load()
    env.inGuild = true
    env.IsInGroup = function() return true end
    H.eq(env.channel, 5, "in the channel by default")
    ns.SetOption("shareWith", "guildAndGroup")
    H.eq(env.channel, 0, "left at once")
    env.SlashCmdList.FCF("debug")
    H.eq(#Printed(env, "Share with: My guild and group only"), 1, "/fcf debug says so")
    PlaceOven(env)
    H.eq(#SentOn(seen, "CHANNEL"), 0, "nothing on the channel")
    H.same({ #SentOn(seen, "GUILD"), #SentOn(seen, "PARTY") }, { 1, 1 }, "the guild and the party")
    H.eq(ns.Known()[1].toSend, nil, "it arrived")
    for _ = 1, 8 do env.tick() end
    H.eq(#seen.sent, 2, "once each")
    env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455,485,736,p,0", "CHANNEL", "Someone")
    H.eq(#ns.Known(), 1, "a report on the channel is not read")
    for index, distribution in ipairs({ "GUILD", "PARTY", "RAID" }) do
        env.FireEvent("CHAT_MSG_ADDON", "ForeverCampFeat", "1,loom,1455," .. index * 150 .. ",100,p,0", distribution, "Friend" .. index)
    end
    H.eq(#ns.Known(), 4, "those of the guild and the group are")
    ns.SetOption("shareWith", "everyone")
    H.eq(env.channel, 5, "joined again at once")
end)

H.test("share with guild and group: while a fight keeps the channel, nothing goes out on it (FRV-591)", function()
    local ns, env, seen = Load()
    local EndFight = StartFight(env)
    ns.SetOption("shareWith", "guildAndGroup")
    H.eq(env.channel, 5, "still joined in the fight")
    PlaceOven(env)
    env.tick()
    H.eq(#seen.sent, 0, "no guild, no group: told to nobody")
    H.eq(ns.Known()[1].toSend, true, "it waits")
    env.inGuild = true
    env.tick()
    H.same({ #seen.sent, #SentOn(seen, "GUILD") }, { 1, 1 }, "the guild, once there is one")
    EndFight()
    env.FireEvent("PLAYER_REGEN_ENABLED")
    env.FlushTimers()
    H.eq(env.channel, 0, "left after the fight")
end)
