-- ForeverFreeMarket ui/WatchAlert.lua with trade/Watch.lua: how a met price watch says so (FRV-147).
-- Rules:
--   * four ways, each a setting: the chat line (FRV-145), the text on the screen, a sound and the taskbar flash; a fresh
--     install has the first three on and the flash off
--   * one notification per check, however many watches it trips: one chat line, one text, one sound, one flash
--   * the text is the chat line's summary without links: its first item by name, its price and conditions, how many
--     more, and where the prices come from ("Watchlist: Heavy Leather 2s 10c (drops to 2s 50c), +3 more (deep scan)")
--   * in combat and for a few seconds after a loading screen nothing shows and nothing plays; after it, the held chat
--     lines and one text, one sound and one flash for all of them
--   * the sound is a SOUNDKIT key (default the game clock's alarm, ALARM_CLOCK_WARNING_2); a key the client no longer
--     has plays the default; the list of sounds is every SOUNDKIT key A-Z by a readable name
--   * Test shows a sample with the settings as they are
-- What the box looks like, where it sits, that it takes no clicks and what the sound sounds like is the in-game test's job.

local H = require("harness")
local F = require("fixtures")
local B = F.Base36

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Watch.lua",
    "ui/WatchAlert.lua" }
local LEATHER, CLOTH, HAT, HIDE, SILK = "4234", "2592", "4239", "4235", "4306"

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 400000 * 60
    local r = FM.R()
    for key, name in pairs({ [LEATHER] = "Heavy Leather", [CLOTH] = "Wool Cloth", [HAT] = "Comfortable Hat",
        [HIDE] = "Rugged Hide", [SILK] = "Silk Cloth" }) do r.names[key] = name end
    -- the game's sounds and what played, the flashes
    env.SOUNDKIT = { ALARM_CLOCK_WARNING_2 = 12867, RAID_WARNING = 8959, MAP_PING = 3175, UI_BNET_TOAST = 18019,
        IG_QUEST_LIST_OPEN = 875 }
    env.played, env.flashes = {}, 0
    env.PlaySound = function(id)
        env.played[#env.played + 1] = id
        return true, #env.played
    end
    env.FlashClientIcon = function() env.flashes = env.flashes + 1 end
    FM.WatchLoadingDone()
    env.clock = env.clock + 10
    return FM, env
end

-- A deep scan with these listings ({ [key] = { { unit, qty }, ... } } of others), then the check after it
local function Scan(FM, env, items)
    local fp = {}
    for key, ladder in pairs(items) do
        local parts = {}
        for _, l in ipairs(ladder) do parts[#parts + 1] = "?:" .. B(l[2]) .. ":" .. B(l[1] * l[2]) .. ":3" end
        fp[key] = table.concat(parts, ",")
    end
    FM.R().last = { t = env.clock, fp = fp, source = "rep" }
    return FM.WatchCheckSnapshot(env.clock) or {}
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"))
end

H.test("watch alert: a fresh install has the chat line, the text and the sound on and the flash off", function()
    local FM = Load()
    local s = FM.GetSettings()
    H.same({ s.watchChat, s.watchText, s.watchSound, s.watchFlash, s.watchSoundKit },
        { true, true, true, false, "ALARM_CLOCK_WARNING_2" }, "the defaults")
end)

H.test("watch alert: a met watch shows its text and plays one sound", function()
    local FM, env = Load()
    FM.WatchSave(LEATHER, { d = 250 }, env.clock)
    H.eq(#Scan(FM, env, { [LEATHER] = { { 210, 38 } } }), 1, "met")
    H.eq(Plain(FM.WatchAlertText()), "Watchlist: Heavy Leather 2s 10c (drops to 2s 50c) (deep scan)", "the text, no links")
    H.same(env.played, { 12867 }, "the alarm once")
    H.eq(env.flashes, 0, "no flash by default")
end)

H.test("watch alert: five watches met by one scan give one text, one sound, one flash", function()
    local FM, env = Load()
    FM.GetSettings().watchFlash = true
    for i, key in ipairs({ LEATHER, CLOTH, HAT, HIDE, SILK }) do FM.WatchSave(key, { d = 1000 + i }, env.clock) end
    local mark = #env.printed
    local items = {}
    for i, key in ipairs({ LEATHER, CLOTH, HAT, HIDE, SILK }) do items[key] = { { 100 * i, 5 } } end
    H.eq(#Scan(FM, env, items), 5, "five met")
    H.eq(#env.printed - mark, 1, "one chat line")
    H.eq(Plain(FM.WatchAlertText()), "Watchlist: Comfortable Hat 3s (drops to 10s 03c), +4 more (deep scan)",
        "the first by name, then how many more")
    H.eq(#env.played, 1, "one sound")
    H.eq(env.flashes, 1, "one flash")
end)

H.test("watch alert: each way switches off by itself", function()
    local FM, env = Load()
    local s = FM.GetSettings()
    s.watchChat, s.watchSound = false, false
    FM.WatchSave(LEATHER, { d = 250 }, env.clock)
    local mark = #env.printed
    Scan(FM, env, { [LEATHER] = { { 210, 3 } } })
    H.eq(#env.printed - mark, 0, "no chat line")
    H.eq(FM.WatchAlertText() ~= nil, true, "the text shows")
    H.eq(#env.played, 0, "no sound")
    -- only the sound
    s.watchText, s.watchSound = false, true
    FM.WatchSave(CLOTH, { d = 90 }, env.clock)
    env.clock = env.clock + 7 * 60
    FM.WatchSearched(CLOTH, { { 85, 40 } }, env.clock)
    H.eq(#env.played, 1, "the sound alone")
    H.eq(#env.printed - mark, 0, "still no chat line")
    -- everything off: the watch is met all the same, nothing tells
    s.watchSound = false
    FM.WatchSave(HAT, { u = 100 }, env.clock)
    FM.WatchSearched(HAT, { { 150, 1 } }, env.clock)
    H.eq(select(2, FM.WatchCount()) >= 2, true, "met")
    H.eq(#env.played, 1, "nothing played")
end)

H.test("watch alert: in combat nothing shows or plays; after the fight one notification for all that waited", function()
    local FM, env = Load()
    FM.GetSettings().watchFlash = true
    FM.WatchSave(LEATHER, { d = 250 }, env.clock)
    FM.WatchSave(CLOTH, { d = 90 }, env.clock)
    env.InCombatLockdown = function() return true end
    local mark = #env.printed
    H.eq(#Scan(FM, env, { [LEATHER] = { { 210, 3 } } }), 1, "a scan in the fight")
    H.eq(FM.WatchSearched(CLOTH, { { 85, 40 } }, env.clock) ~= nil, true, "a search in the fight")
    H.same({ FM.WatchAlertText(), #env.played, env.flashes, #env.printed - mark }, { nil, 0, 0, 0 }, "nothing yet")
    env.InCombatLockdown = function() return false end
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(#env.printed - mark, 2, "both chat lines")
    H.eq(Plain(FM.WatchAlertText()), "Watchlist: Heavy Leather 2s 10c (drops to 2s 50c), +1 more (search)",
        "one text for both, the newest source")
    H.same({ #env.played, env.flashes }, { 1, 1 }, "one sound, one flash")
end)

H.test("watch alert: a sound the client no longer has plays the default; the list is A-Z by name", function()
    local FM, env = Load()
    FM.GetSettings().watchSoundKit = "GONE_SINCE_THE_PATCH"
    FM.WatchSave(LEATHER, { d = 250 }, env.clock)
    Scan(FM, env, { [LEATHER] = { { 210, 3 } } })
    H.same(env.played, { 12867 }, "the alarm")
    H.eq(FM.SoundKit("GONE_SINCE_THE_PATCH"), "ALARM_CLOCK_WARNING_2", "the default")
    H.eq(FM.SoundKit("RAID_WARNING"), "RAID_WARNING", "one it has")
    local names = {}
    for i, sound in ipairs(FM.SoundList()) do names[i] = sound.name end
    H.same(names, { "Alarm Clock Warning 2", "IG Quest List Open", "Map Ping", "Raid Warning", "UI Bnet Toast" },
        "every sound A-Z, readable")
    FM.PreviewSound("MAP_PING")
    H.eq(env.played[#env.played], 3175, "a preview plays the one picked")
end)

H.test("watch alert: Test shows a sample with the settings as they are", function()
    local FM, env = Load()
    FM.GetSettings().watchFlash = true
    local mark = #env.printed
    FM.WatchTest()
    H.same({ Plain(env.printed[mark + 1]) }, { "[FFM] Watchlist: Heavy Leather 2s 10c (drops to 2s 50c) (test)" }, "the chat line")
    H.eq(Plain(FM.WatchAlertText()), "Watchlist: Heavy Leather 2s 10c (drops to 2s 50c) (test)", "the text")
    H.same({ #env.played, env.flashes }, { 1, 1 }, "the sound and the flash")
    FM.GetSettings().watchChat = false
    FM.WatchTest()
    H.eq(#env.printed, mark + 1, "no chat line with it off")
end)
