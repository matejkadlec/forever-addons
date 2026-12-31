-- ForeverFreeMarket scan/Characters.lua and the character key (FM.PlayerName, core/Player.lua): your characters on one
-- realm and faction (FRV-35).
-- Rules:
--   * the key of every per-character record is the first name; a character whose first name another character
--     (another GUID) already has gets its full name; a key keeps its character (R.charInfo[key].guid), so the
--     records of existing characters keep their keys; without a GUID yet the key is the first name
--   * bags are saved as "t|id:all:free,..." (the bank's format) per character; the account bank once per realm
--     bucket, only while Blizzard lets you view it
--   * FM.StockElsewhere(key): the item's units on your other characters (bags, bank, mailbox) and in the account
--     bank, with the time of the reading; never the logged-in character
--   * /ffm chars lists the characters; /ffm forget <name> removes a character's records and readings, keeps its
--     logs, refuses the logged-in character and answers an unknown name with the standard error
--   * FM.OtherCharsStock(key) (FRV-11): the item's units on your other characters by character, the most first: their
--     bags, bank and mailbox and the mail sent to them since their last look into it, never the logged-in character
--     or the account bank; free leaves soulbound units and an item that can never go to the AH out; empty while
--     "Count my other characters" is off. FM.AlsoOnText: the three that hold the most, in class color with their
--     units and the age of a reading of 7 days or more ("3w"), then "+n more"
--   * a character deleted and made again under the same first name and surname is listed once: the deleted one's
--     key is forgotten at login (FRV-236, the rules stand with its tests below), said once in the chat with the full
--     name it had (FRV-241); a login with nothing to forget says nothing

local H = require("harness")
local F = require("fixtures")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Characters.lua", "core/SlashCommands.lua" }
local NOW = 1795100000 -- epoch seconds

local function Load(guid, first, surname)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = NOW
    env.UnitName = function() return first or "Tester", surname end
    env.UnitNameUnmodified = function() return first or "Tester", surname end
    env.UnitGUID = function() return guid end
    return FM, env
end

-- A reading as the saved variables hold it: minutes stamp, then id:all:free entries
local function Reading(minutesAgo, entries, money)
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua" })
    local stamp = FM.Stamp(NOW - minutesAgo * 60)
    local parts = {}
    for i, e in ipairs(entries) do parts[i] = table.concat({ B(e[1]), B(e[2]), e[3] and B(e[3]) or nil }, ":") end
    if money then return stamp .. "|" .. B(money) .. "|" .. table.concat(parts, ",") end
    return stamp .. "|" .. table.concat(parts, ",")
end

H.test("characters: an existing character keeps its first name as its key and gets its GUID", function()
    local FM = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    FM.R().chars.Tester = "HUNTER" -- saved before 1.23
    H.eq(FM.PlayerName(), "Tester", "the key")
    H.eq(FM.R().charInfo.Tester.guid, "Player-1-A", "remembered")
end)

H.test("characters: a second character with the same first name gets its full name, the first keeps its own", function()
    local FM = Load("Player-1-B", "Tester", "Second")
    FM.InitializeSavedData()
    FM.R().charInfo.Tester = { guid = "Player-1-A" }
    H.eq(FM.PlayerName(), "Tester Second", "the second character")
    H.eq(FM.R().charInfo["Tester Second"].guid, "Player-1-B", "remembered under its full name")
    -- the first one logs in again (a new session)
    local saved = FM.db
    FM = Load("Player-1-A", "Tester", "Surname")
    FM.db = saved
    H.eq(FM.PlayerName(), "Tester", "the first character keeps its key")
    -- and the second one finds its key by its GUID
    FM = Load("Player-1-B", "Tester", "Second")
    FM.db = saved
    H.eq(FM.PlayerName(), "Tester Second", "found by GUID")
end)

H.test("characters: without a GUID yet the key is the first name and nothing is written", function()
    local FM = Load(nil, "Tester", "Surname")
    FM.InitializeSavedData()
    H.eq(FM.PlayerName(), "Tester", "the first name")
    H.eq(next(FM.R().charInfo), nil, "no character recorded")
end)

H.test("characters: your other characters' full names are yours in a deep scan, another surname is not", function()
    local FM = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    FM.R().charInfo.Alt = { guid = "Player-1-C", full = "Alt Family" }
    H.eq(FM.IsOwnChar("Alt Family"), true, "an alt by its full name")
    H.eq(FM.IsOwnChar("Alt Stranger"), false, "another player with the alt's first name")
end)

H.test("characters: bags are saved at login in the bank's format, as the logged-in character's", function()
    local FM, env = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    FM.BagIndex = function() return { [2589] = { all = 5, free = 3 }, [4306] = { all = 20, free = 20 } } end
    env.UnitClass = function() return "Hunter", "HUNTER" end
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    local r = FM.R()
    H.eq(r.bags.Tester, FM.Stamp(NOW) .. "|" .. B(2589) .. ":5:3," .. B(4306) .. ":k:k", "the reading")
    H.eq(r.charInfo.Tester.full, "Tester Surname", "the full name")
    H.eq(r.charInfo.Tester.class, "HUNTER", "the class")
    H.eq(r.charInfo.Tester.seen, NOW, "last seen")
end)

-- Rule (FRV-73): a read of the bags at login (before they have loaded) or at logout that finds no item is not saved,
-- the last reading stays and /ffm chars names the skipped read; at login the bags are read afresh
H.test("characters: an empty read at login or logout keeps the last reading", function()
    local FM, env = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    local r = FM.R()
    FM.PlayerName()
    local before = Reading(60, { { 2589, 5, 3 } })
    r.bags.Tester = before
    local index, fresh = {}, nil
    FM.BagIndex = function(again)
        fresh = again
        return index
    end
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    H.eq(fresh, true, "read afresh at login")
    H.eq(r.bags.Tester, before, "an empty read at login is not saved")
    H.eq(r.charInfo.Tester.bagsEmpty, "login," .. FM.Stamp(NOW), "the skipped read is noted")
    -- the bags load and change during play: that reading is saved
    FM.loginAt = NOW
    index = { [4306] = { all = 20, free = 20 } }
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FlushTimers()
    local played = FM.Stamp(NOW) .. "|" .. B(4306) .. ":k:k"
    H.eq(r.bags.Tester, played, "the reading during play")
    -- logout: the containers are gone
    index = {}
    env.clock = NOW + 600
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(r.bags.Tester, played, "an empty read at logout keeps the reading of play")
    H.eq(r.charInfo.Tester.bagsEmpty, "logout," .. FM.Stamp(NOW + 600), "the skipped read is noted")
    env.SlashCmdList.FOREVERFREEMARKET("chars")
    local line = env.printed[#env.printed]
    H.eq(line:find("bags read empty at logout", 1, true) ~= nil, true, "/ffm chars names it: " .. line)
    -- a logout read that finds items is saved
    index = { [4306] = { all = 19, free = 19 } }
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(r.bags.Tester, FM.Stamp(NOW + 600) .. "|" .. B(4306) .. ":j:j", "saved at logout")
end)

H.test("characters: a truly empty bag set is saved when it is read during play, and at login once the bags loaded", function()
    local FM, env = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    local r = FM.R()
    FM.PlayerName()
    r.bags.Tester = Reading(60, { { 2589, 5, 3 } })
    FM.BagIndex = function() return {} end
    FM.loginAt = NOW
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FlushTimers()
    H.eq(r.bags.Tester, FM.Stamp(NOW) .. "|", "emptied during play")
    -- a new session whose bags have loaded (BAG_UPDATE_DELAYED while loading) before the login save
    local saved = FM.db
    FM, env = Load("Player-1-A", "Tester", "Surname")
    FM.db = saved
    r = FM.R()
    r.bags.Tester = Reading(60, { { 2589, 5, 3 } })
    FM.BagIndex = function() return {} end
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    H.eq(r.bags.Tester, FM.Stamp(NOW) .. "|", "empty at login after the bags loaded")
end)

H.test("characters: the account bank is saved once per realm bucket while you may view it, else nothing", function()
    for _, canView in ipairs({ true, false }) do
        local FM, env = Load("Player-1-A", "Tester", "Surname")
        FM.InitializeSavedData()
        env.Enum = { BankType = { Character = 0, Guild = 1, Account = 2 } }
        local asked
        env.C_Bank = {
            CanViewBank = function(bankType) asked = bankType return canView end,
            FetchPurchasedBankTabIDs = function() return { 15, 16 } end,
        }
        local scanned
        FM.ScanContainers = function(ids)
            scanned = ids
            return { [12359] = { all = 40, free = 40 } }
        end
        env.FireEvent("BANKFRAME_OPENED")
        env.FlushTimers()
        local what = canView and " (viewable)" or " (not viewable)"
        H.eq(asked, 2, "asked for the account bank" .. what)
        if canView then
            H.same(scanned, { 15, 16 }, "its containers")
            H.eq(FM.R().accountBank, FM.Stamp(NOW) .. "|" .. B(12359) .. ":14:14", "saved")
        else
            H.eq(scanned, nil, "nothing read")
            H.eq(FM.R().accountBank, nil, "nothing saved")
        end
    end
end)

H.test("characters: the reader returns your other characters' units by place and the account bank, never yours", function()
    local FM = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    local r = FM.R()
    FM.PlayerName()
    r.charInfo.Alt = { guid = "Player-1-C", full = "Alt Family" }
    r.bags.Tester = Reading(5, { { 2589, 99, 99 } })            -- yours: not in it
    r.bags.Alt = Reading(60, { { 2589, 5, 3 }, { 4306, 1, 1 } })
    r.bank.Alt = Reading(120, { { 2589, 10, 10 } })
    r.mailbox.Alt = Reading(30, { { 2589, 2 } }, 500)             -- the mailbox keeps counts only
    r.accountBank = Reading(240, { { 2589, 7, 7 } })
    local list = FM.StockElsewhere("2589")
    table.sort(list, function(a, b) return a.place < b.place end)
    H.eq(#list, 4, "four readings")
    H.same(list[1], { char = nil, name = nil, place = "account bank", all = 7, free = 7, t = FM.Unstamp(FM.Stamp(NOW - 240 * 60)) }, "account bank")
    H.same(list[2], { char = "Alt", name = "Alt Family", place = "bags", all = 5, free = 3, t = FM.Unstamp(FM.Stamp(NOW - 3600)) }, "bags")
    H.same(list[3], { char = "Alt", name = "Alt Family", place = "bank", all = 10, free = 10, t = FM.Unstamp(FM.Stamp(NOW - 7200)) }, "bank")
    H.same(list[4], { char = "Alt", name = "Alt Family", place = "mailbox", all = 2, free = 2, t = FM.Unstamp(FM.Stamp(NOW - 1800)) }, "mailbox")
    H.eq(#FM.StockElsewhere("9999"), 0, "an item nobody holds")
end)

H.test("characters: /ffm chars lists them with gold and age, the logged-in one first", function()
    local FM, env = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    local r = FM.R()
    FM.PlayerName()
    r.chars.Tester, r.chars.Alt = "HUNTER", "MAGE"
    r.charInfo.Tester.seen = NOW
    r.charInfo.Alt = { guid = "Player-1-C", full = "Alt Family", seen = NOW - 7200 }
    r.goldLast = { Alt = { t = NOW - 7200, copper = 12345 } }
    r.bags.Alt = Reading(120, { { 2589, 5, 3 } })
    local list = FM.Characters()
    H.eq(#list, 2, "two characters")
    H.eq(list[1].key, "Tester", "the latest seen first")
    H.eq(list[1].current, true, "the logged-in one")
    H.eq(list[2].name, "Alt Family", "the full name")
    H.eq(list[2].gold, 12345, "its gold")
    H.eq(list[2].readings.bags, FM.Unstamp(FM.Stamp(NOW - 7200)), "its bags reading")
    H.eq(list[2].readings.bank, nil, "no bank reading")
    env.SlashCmdList.FOREVERFREEMARKET("chars")
    H.eq(#env.printed, 3, "a title and one line each")
    H.eq(env.printed[3]:find("Alt Family", 1, true) ~= nil, true, "the alt's line: " .. env.printed[3])
    H.eq(env.printed[3]:find("seen 2h ago", 1, true) ~= nil, true, "last seen")
    H.eq(env.printed[3]:find("bags 2h ago, bank -", 1, true) ~= nil, true, "its readings")
end)

H.test("characters: /ffm forget removes a character's records and readings, keeps its logs, refuses yourself", function()
    local FM, env = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    local slash = env.SlashCmdList.FOREVERFREEMARKET
    local r = FM.R()
    FM.PlayerName()
    r.chars.Tester, r.chars.Alt = "HUNTER", "MAGE"
    r.charInfo.Alt = { guid = "Player-1-C", full = "Alt Family" }
    r.bags.Alt, r.bank.Alt, r.mailbox.Alt = "x", "x", "x"
    r.owned.Alt = { t = 1, list = "" }
    r.goldLast = { Alt = { t = 1, copper = 1 } }
    r.posts[1] = "1,Alt,2589,1,1,3,i"
    r.worth.Alt = { "1,1,1,h" }
    slash("forget alt family")
    for _, field in ipairs({ "chars", "charInfo", "bags", "bank", "mailbox", "owned", "goldLast" }) do
        H.eq(r[field].Alt, nil, field .. " removed")
    end
    H.eq(r.posts[1], "1,Alt,2589,1,1,3,i", "its posts stay")
    H.same(r.worth.Alt, { "1,1,1,h" }, "its Profit readings stay")
    H.eq(#FM.Characters(), 1, "gone from the list")
    slash("forget Tester")
    H.eq(r.chars.Tester, "HUNTER", "the logged-in character stays")
    H.eq(env.printed[#env.printed]:find("Failed to forget Tester", 1, true) ~= nil, true, "refused: " .. env.printed[#env.printed])
    slash("forget Nobody")
    H.eq(env.printed[#env.printed]:find("Failed to execute command. Invalid value 'Nobody' for 'forget'", 1, true) ~= nil, true,
        "unknown: " .. env.printed[#env.printed])
    slash("forget")
    H.eq(env.printed[#env.printed]:find("Wrong number of arguments for 'forget' (expected 1)", 1, true) ~= nil, true, "no name")
end)

-- Rule (FRV-435): /ffm forget leaves no entry of the character in a per-character table of the realm but its Profit
-- history (worth, expected, mailed); since 1.137 that includes its first held reading, its held log, its last mailbox
-- visit, its set and frozen picks and its sniper budget. The logged-in character's entries stay
H.test("characters: /ffm forget leaves no key of the character but its Profit history", function()
    local FM, env = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    local slash = env.SlashCmdList.FOREVERFREEMARKET
    local r = FM.R()
    FM.PlayerName()
    r.chars.Tester, r.chars.Alt = "HUNTER", "MAGE"
    r.charInfo.Alt = { guid = "Player-1-C", full = "Alt Family" }
    local perChar = { "bags", "bank", "gearBank", "bankBagSlots", "windowRecipes", "windowCrafts", "mailbox", "mailboxFull", "owned",
        "goldLast", "sent", "pool", "settings", "settingsScope", "legacy", "vendorRep", "standings", "cooldowns", "stationPlaced", "snipeHeld", "heldBase", "heldLog",
        "missing", "mailVisit", "setPicks", "frozenPicks", "savedPlans", "planLast", "worth", "expected", "mailed" }
    local six = { "heldBase", "heldLog", "missing", "mailVisit", "setPicks", "frozenPicks" }
    for _, field in ipairs(perChar) do
        r[field] = type(r[field]) == "table" and r[field] or {}
        r[field].Alt = { 1 }
    end
    for _, field in ipairs(six) do r[field].Tester = { 2 } end
    r.snipe = { list = {}, saved = {}, budget = { Alt = { base = 1 }, Tester = { base = 2 } } }
    slash("forget alt family")
    local left = {}
    for field, t in pairs(r) do
        if type(t) == "table" and t.Alt ~= nil then left[#left + 1] = field end
    end
    if r.snipe.budget.Alt ~= nil then left[#left + 1] = "snipe.budget" end
    table.sort(left)
    H.eq(table.concat(left, " "), "expected mailed worth", "only its Profit history stays")
    for _, field in ipairs(six) do H.same(r[field].Tester, { 2 }, field .. ": the logged-in character's stays") end
    H.same(r.snipe.budget.Tester, { base = 2 }, "the logged-in character's budget stays")
end)

-- Rule (FRV-236): a full name belongs to one character of a realm at a time (both names are checked together when a
-- character is made). A character deleted and made again under the same first name and surname has a new GUID, and
-- where the deleted one's key was its first name the key rule gives the new one a key of its own (its full name);
-- the deleted one's key must not stay listed:
--   * at login, of the keys with one full name under different GUIDs the logged-in character's own stays, else the
--     one seen last; the others are forgotten as /ffm forget does it (records and readings; no log line is touched)
--   * so a made-again character is listed once from its first login on, and saved data of before 1.70.9 that holds
--     both keys is mended from either character
--   * two characters with the same first name and different surnames stay two; without a surname nothing tells two
--     characters apart and they stay together, nothing is dropped
--   * a forgotten key is free again, as after /ffm forget: the key rule gives it to the next character it fits, and
--     log lines an earlier character left under it would read as that one's (FRV-237 decides whether to keep that)
--   * this is about a deleted character whose key was its first name: one whose key was its full name never got a
--     second key, the unchanged rule pins that key to the new GUID (the test before the no-surname one)

-- A later session on the same saved variables
local function Next(saved, guid, first, surname)
    local FM, env = Load(guid, first, surname)
    env.ForeverMarketDB = saved
    FM.InitializeSavedData()
    return FM, env
end

-- Saved variables as 1.70.5 left them: the trader was deleted and made again and has two keys, "Trader" of the gone
-- one (its last bags, its pool, one Profit reading) and "Trader Market" of the new one (every log line); "Main" is
-- another character of the account
local function TwoKeys()
    local FM, env = Load(nil, "Nobody")
    FM.InitializeSavedData()
    local r = FM.R()
    r.chars.Trader, r.chars["Trader Market"], r.chars.Main = "WARRIOR", "WARRIOR", "HUNTER"
    r.charInfo.Trader = { guid = "Player-1-OLD", full = "Trader Market", class = "WARRIOR", seen = NOW - 6000 }
    r.charInfo["Trader Market"] = { guid = "Player-1-NEW", full = "Trader Market", class = "WARRIOR", seen = NOW - 600, since = NOW - 5400 }
    r.charInfo.Main = { guid = "Player-1-M", full = "Main Hunter", class = "HUNTER", seen = NOW - 300 }
    r.bags.Trader = Reading(100, { { 2589, 4, 4 } })
    r.pool = { Trader = { items = {} }, ["Trader Market"] = { items = { ["2589"] = "1|10|l:1:1:10" } }, Main = { items = {} } }
    r.worth.Trader = { "1,0,0,h" }
    r.bags["Trader Market"] = Reading(10, { { 4306, 2, 2 } })
    r.goldLast = { ["Trader Market"] = { t = NOW - 600, copper = 195125 }, Main = { t = NOW - 300, copper = 5 } }
    r.settings = { ["Trader Market"] = { tableInvestPicks = 5 }, Main = { tableInvestPicks = 3 } }
    r.bags.Main, r.bank.Main = Reading(5, { { 2589, 9, 9 } }), Reading(50, { { 2589, 1, 1 } })
    r.posts[1], r.posts[2] = "1,Trader Market,2589,1,1,3,i", "2,Main,2589,1,1,3,i"
    r.worth["Trader Market"], r.worth.Main = { "2,1,1,h" }, { "3,1,1,h" }
    return env.ForeverMarketDB
end

local function Names(FM)
    local names = {}
    for i, c in ipairs(FM.Characters()) do names[i] = c.key end
    table.sort(names)
    return names
end

H.test("characters: a character made again under the same name is listed once, the deleted one's key is forgotten", function()
    local FM, env = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    env.UnitClass = function() return "Warrior", "WARRIOR" end
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    local r = FM.R()
    H.eq(r.charInfo.Tester.full, "Tester Surname", "the first one's full name is saved with its key")
    r.chars.Tester = "WARRIOR"
    r.bags.Tester, r.bank.Tester, r.mailbox.Tester = Reading(60, { { 2589, 5, 3 } }), Reading(90, { { 2589, 1, 1 } }), "x"
    r.owned.Tester = { t = 1, list = "" }
    r.goldLast = { Tester = { t = 1, copper = 500 } }
    r.sent = { Tester = { "x" } }
    r.pool = { Tester = { items = {} } }
    r.posts[1] = "1,Tester,2589,1,1,3,i"
    r.worth.Tester = { "1,1,1,h" }
    -- deleted and made again: the same two names, another GUID
    FM, env = Next(env.ForeverMarketDB, "Player-1-Z", "Tester", "Surname")
    H.eq(FM.PlayerName(), "Tester Surname", "a new character: a key of its own, the first name is the deleted one's")
    r = FM.R()
    H.same(Names(FM), { "Tester", "Tester Surname" }, "until its login both keys are there")
    env.FireEvent("PLAYER_LOGIN")
    H.same(Names(FM), { "Tester Surname" }, "listed once from the login on")
    for _, field in ipairs({ "chars", "charInfo", "bags", "bank", "mailbox", "owned", "goldLast", "sent", "pool", "settings" }) do
        H.eq(type(r[field]) ~= "table" or r[field].Tester == nil, true, field .. " of the deleted character removed")
    end
    H.eq(r.posts[1], "1,Tester,2589,1,1,3,i", "its posts stay in the log")
    H.same(r.worth.Tester, { "1,1,1,h" }, "its Profit readings stay")
    H.eq(r.charInfo["Tester Surname"].guid, "Player-1-Z", "the new character's key is its own")
    H.eq(#FM.StockElsewhere("2589"), 0, "what the deleted one held counts as stock nowhere")
    env.FlushTimers()
    H.same(Names(FM), { "Tester Surname" }, "the same after the later check")
end)

-- The chat lines about forgotten keys (FRV-241), without their colors
local function ForgotLines(env)
    local list = {}
    for _, line in ipairs(env.printed) do
        local plain = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        if plain:find("Forgot", 1, true) then list[#list + 1] = plain end
    end
    return list
end

H.test("characters: a key forgotten at login is said once in the chat with the name it had, nothing to forget says nothing", function()
    local FM, env = Next(TwoKeys(), "Player-1-NEW", "Trader", "Market")
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers() -- the check 10 s later finds nothing more
    H.same(ForgotLines(env), { "[FFM] Forgot Trader (an earlier character named Trader Market, deleted or renamed since: its "
        .. "saved bags, bank, mailbox, auctions, gold and settings; its logs stay)" }, "one line for the forgotten key")
    -- the next login: the key is gone, nothing to forget and nothing said
    FM, env = Next(env.ForeverMarketDB, "Player-1-NEW", "Trader", "Market")
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    H.same(ForgotLines(env), {}, "no line at a later login")
    H.same(Names(FM), { "Main", "Trader Market" }, "the characters as they were")
end)

H.test("characters: saved data with a made-again character under two keys keeps the logged-in one's key", function()
    local saved = TwoKeys()
    local FM, env = Next(saved, "Player-1-NEW", "Trader", "Market")
    H.eq(FM.PlayerName(), "Trader Market", "found by its GUID")
    H.same(Names(FM), { "Main", "Trader", "Trader Market" }, "before the login: listed twice")
    env.FireEvent("PLAYER_LOGIN")
    local r = FM.R()
    H.same(Names(FM), { "Main", "Trader Market" }, "listed once from the login on")
    for _, field in ipairs({ "chars", "charInfo", "bags", "pool" }) do
        H.eq(r[field].Trader, nil, field .. " of the gone character removed")
    end
    H.same(r.worth.Trader, { "1,0,0,h" }, "its Profit reading stays, like after /ffm forget")
    H.same({ r.posts[1], r.posts[2] }, { "1,Trader Market,2589,1,1,3,i", "2,Main,2589,1,1,3,i" }, "no log line is touched")
    H.eq(r.charInfo["Trader Market"].guid, "Player-1-NEW", "the logged-in character keeps its key")
    H.eq(r.bags["Trader Market"], Reading(10, { { 4306, 2, 2 } }), "and its bags")
    H.eq(r.pool["Trader Market"].items["2589"], "1|10|l:1:1:10", "and its pool")
    H.same({ r.bags.Main, r.bank.Main, r.goldLast.Main.copper, r.settings.Main.tableInvestPicks },
        { Reading(5, { { 2589, 9, 9 } }), Reading(50, { { 2589, 1, 1 } }), 5, 3 }, "the other character is untouched")
    H.eq(#FM.StockElsewhere("2589"), 2, "the gone character's bags count as stock nowhere: Main's bags and bank only")
    env.FlushTimers()
    H.same(Names(FM), { "Main", "Trader Market" }, "the same after the later check")
end)

H.test("characters: from another character, of two keys with one full name the one seen last stays", function()
    local saved = TwoKeys()
    local FM, env = Next(saved, "Player-1-M", "Main", "Hunter")
    env.FireEvent("PLAYER_LOGIN")
    local r = FM.R()
    H.same(Names(FM), { "Main", "Trader Market" }, "the trader is listed once")
    H.eq(r.charInfo.Trader, nil, "the key seen earlier is the gone character's")
    H.eq(r.charInfo["Trader Market"].guid, "Player-1-NEW", "the key seen last stays as it is")
    H.eq(r.settings["Trader Market"].tableInvestPicks, 5, "with its settings")
    H.eq(r.goldLast["Trader Market"].copper, 195125, "and its gold")
end)

H.test("characters: made again once more, the freed first name is its key and the deleted one's key is forgotten", function()
    -- the first deletion is mended from the remade trader
    local FM, env = Next(TwoKeys(), "Player-1-NEW", "Trader", "Market")
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    H.same(Names(FM), { "Main", "Trader Market" }, "mended")
    -- deleted and made again a second time
    FM, env = Next(env.ForeverMarketDB, "Player-1-THIRD", "Trader", "Market")
    H.eq(FM.PlayerName(), "Trader", "the first name is free again: its key")
    env.FireEvent("PLAYER_LOGIN")
    local r = FM.R()
    H.same(Names(FM), { "Main", "Trader" }, "listed once")
    H.eq(r.charInfo.Trader.guid, "Player-1-THIRD", "the new character's key")
    H.eq(r.bags["Trader Market"], nil, "what the deleted one held is gone")
    H.eq(r.settings["Trader Market"], nil, "and its settings, as after /ffm forget")
    H.same({ r.posts[1], r.posts[2] }, { "1,Trader Market,2589,1,1,3,i", "2,Main,2589,1,1,3,i" }, "no log line is touched")
    H.eq(r.bags.Main, Reading(5, { { 2589, 9, 9 } }), "the other character is untouched")
end)

H.test("characters: the same first name with different surnames stays two characters, also after a login", function()
    local FM, env = Load(nil, "Nobody")
    FM.InitializeSavedData()
    local r = FM.R()
    r.charInfo.Tester = { guid = "Player-1-A", full = "Tester Surname", seen = NOW - 500 }
    r.charInfo["Tester Second"] = { guid = "Player-1-B", full = "Tester Second", seen = NOW - 100, since = NOW - 900 }
    r.bags.Tester, r.bags["Tester Second"] = Reading(9, { { 2589, 1, 1 } }), Reading(2, { { 2589, 2, 2 } })
    FM, env = Next(env.ForeverMarketDB, "Player-1-A", "Tester", "Surname")
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    H.same(Names(FM), { "Tester", "Tester Second" }, "both stay")
    H.eq(FM.R().bags["Tester Second"], Reading(2, { { 2589, 2, 2 } }), "with their readings")
    -- a third one of that first name is a new character: the first name is taken, no key carries its full name
    FM, env = Next(env.ForeverMarketDB, "Player-1-C", "Tester", "Third")
    H.eq(FM.PlayerName(), "Tester Third", "its full name as its key")
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    H.same(Names(FM), { "Tester", "Tester Second", "Tester Third" }, "three characters")
    H.eq(FM.R().bags.Tester, Reading(9, { { 2589, 1, 1 } }), "nothing of the others is dropped")
end)

-- Not changed by FRV-236, pinned here because it is the other way a made-again character gets its key (FRV-35's rule,
-- core/Player.lua): a deleted character whose key was its full name (another character holds the first name) has that
-- key pinned to the new GUID. One key, so the name was never listed twice and nothing is forgotten; what the deleted
-- one left under the key stays until it is read again (whether to keep that is FRV-237)
H.test("characters: a made-again character whose deleted namesake had a full-name key keeps that key", function()
    local FM, env = Load(nil, "Nobody")
    FM.InitializeSavedData()
    local r = FM.R()
    r.charInfo.Tester = { guid = "Player-1-A", full = "Tester Surname", seen = NOW - 500 }
    r.charInfo["Tester Second"] = { guid = "Player-1-B", full = "Tester Second", seen = NOW - 100, since = NOW - 900 }
    r.bags.Tester, r.bags["Tester Second"] = Reading(9, { { 2589, 1, 1 } }), Reading(2, { { 2589, 2, 2 } })
    r.posts[1] = "1,Tester Second,2589,1,1,3,i"
    -- "Tester Second" is deleted and made again
    FM, env = Next(env.ForeverMarketDB, "Player-1-Z", "Tester", "Second")
    H.eq(FM.PlayerName(), "Tester Second", "its full name, which is the deleted one's key")
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    r = FM.R()
    H.same(Names(FM), { "Tester", "Tester Second" }, "listed once, next to the other character of that first name")
    H.eq(r.charInfo["Tester Second"].guid, "Player-1-Z", "the key is pinned to the new GUID")
    H.eq(r.charInfo["Tester Second"].since, NOW - 900, "with its entry as it was")
    H.eq(r.bags["Tester Second"], Reading(2, { { 2589, 2, 2 } }), "and what the deleted one left under it")
    H.eq(r.posts[1], "1,Tester Second,2589,1,1,3,i", "its log lines read as this character's")
    H.eq(r.bags.Tester, Reading(9, { { 2589, 1, 1 } }), "the other character is untouched")
end)

H.test("characters: without a surname two characters of one name stay together, nothing is forgotten or dropped", function()
    local FM, env = Load(nil, "Nobody")
    FM.InitializeSavedData()
    local r = FM.R()
    r.charInfo.Solo = { guid = "Player-1-A", full = "Solo", seen = NOW - 500 }
    r.bags.Solo = Reading(9, { { 2589, 1, 1 } })
    FM, env = Next(env.ForeverMarketDB, "Player-1-B", "Solo", nil)
    H.eq(FM.PlayerName(), "Solo", "the shared key")
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    r = FM.R()
    H.eq(r.charInfo.Solo.guid, "Player-1-A", "the key keeps the character it had")
    H.eq(r.bags.Solo, Reading(9, { { 2589, 1, 1 } }), "and its reading")
    H.same(Names(FM), { "Solo" }, "one entry")
end)

H.test("characters: ForeverArtisan's skinning skill is found by the first name, also under a full-name key", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/FarmLog.lua" })
    env.clock = NOW
    env.UnitName = function() return "Tester", "Second" end
    env.UnitNameUnmodified = function() return "Tester", "Second" end
    env.UnitGUID = function() return "Player-1-B" end
    FM.InitializeSavedData()
    FM.R().charInfo.Tester = { guid = "Player-1-A" }
    H.eq(FM.PlayerName(), "Tester Second", "this character's record key")
    env.ForeverArtisanSkinningDB = { chars = { ["Other-TestRealm-1"] = { skill = 1 }, ["Tester-TestRealm-2B"] = { skill = 150 } } }
    H.eq(FM.SkinningSkill(), 150, "the skill under ForeverArtisan's key")
end)

-- Rule: a character that gets its full name as its key logged its mail under its first name before 1.23; that mail,
-- still in its inbox, is not logged a second time
H.test("characters: a new full-name key does not log the mail it logged under its first name again", function()
    local function Run(loggedUnderFirstName)
        local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua" })
        env.clock = NOW
        env.UnitName = function() return "Tester", "Second" end
        env.UnitNameUnmodified = function() return "Tester", "Second" end
        env.UnitGUID = function() return "Player-1-B" end
        FM.InitializeSavedData()
        local r = FM.R()
        r.charInfo.Tester = { guid = "Player-1-A" }
        H.eq(FM.PlayerName(), "Tester Second", "the full-name key")
        -- one sale mail, sent a day ago (29 of 30 days left)
        local sentMinutes = math.floor((NOW - 86400 - FM.EPOCH) / 60)
        r.mailSeen = {}
        if loggedUnderFirstName then
            -- the key of a logged mail has no player's name (FRV-106): its field stays empty
            r.mailSeen[table.concat({ "Tester", "seller", "Silk Cloth", "", B(1), B(1000), B(1000) }, "|")] = B(sentMinutes)
        end
        env.GetInboxNumItems = function() return 1 end
        env.GetInboxHeaderInfo = function() return nil, nil, nil, "Auction successful", nil, nil, 29 end
        env.GetInboxInvoiceInfo = function() return "seller", "Silk Cloth", "Buyer", 1000, 1000, 50, 50, nil, nil, nil, 1 end
        env.FireEvent("MAIL_INBOX_UPDATE")
        env.FlushTimers()
        return #r.invoices
    end
    H.eq(Run(true), 0, "seen under the first name: not logged again")
    H.eq(Run(false), 1, "a new mail is logged")
end)

-- Rule: only mail sent before the full-name key began counts as seen under the first name; what the character that
-- keeps the first name logs later stays its own, and an entry under the first name no mail used is not copied
H.test("characters: mail the other same-name character logs after the switch is never taken as this one's", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua" })
    env.clock = NOW
    env.UnitName = function() return "Tester", "Second" end
    env.UnitNameUnmodified = function() return "Tester", "Second" end
    env.UnitGUID = function() return "Player-1-B" end
    FM.InitializeSavedData()
    local r = FM.R()
    r.charInfo.Tester = { guid = "Player-1-A" }
    r.charInfo["Tester Second"] = { guid = "Player-1-B", since = NOW - 3 * 86400 } -- the key began 3 days ago
    H.eq(FM.PlayerName(), "Tester Second", "the full-name key")
    local base = table.concat({ "seller", "Silk Cloth", "", B(1), B(1000), B(1000) }, "|")
    local minutes = function(daysAgo) return math.floor((NOW - daysAgo * 86400 - FM.EPOCH) / 60) end
    -- the first-name character logged an identical sale a day ago (after the switch) and one 10 days ago
    r.mailSeen = { ["Tester|" .. base] = B(minutes(1)) .. "," .. B(minutes(10)) }
    env.GetInboxNumItems = function() return 1 end
    env.GetInboxHeaderInfo = function() return nil, nil, nil, "Auction successful", nil, nil, 29 end -- sent a day ago
    env.GetInboxInvoiceInfo = function() return "seller", "Silk Cloth", "Buyer", 1000, 1000, 50, 50, nil, nil, nil, 1 end
    env.FireEvent("MAIL_INBOX_UPDATE")
    env.FlushTimers()
    H.eq(#r.invoices, 1, "this character's sale is logged")
    H.eq(r.mailSeen["Tester Second|" .. base], B(minutes(1)), "only its own mail is kept under its key")
    H.eq(r.mailSeen["Tester|" .. base], B(minutes(1)) .. "," .. B(minutes(10)), "the other character's entries stay")
end)

-- Rule (FRV-106): a fully listed inbox forgets the entries no mail of it uses, but not while the character that
-- shares this one's first name may still hold mail it logged under that name (its full-name key is younger than a
-- mail's life)
H.test("characters: the first-name character's full inbox keeps the entries its same-name character still needs", function()
    local function Run(sinceDaysAgo)
        local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua" })
        env.clock = NOW
        env.UnitName = function() return "Tester" end
        env.UnitNameUnmodified = function() return "Tester" end
        env.UnitGUID = function() return "Player-1-A" end
        FM.InitializeSavedData()
        local r = FM.R()
        r.charInfo.Tester = { guid = "Player-1-A" }
        r.charInfo["Tester Second"] = { guid = "Player-1-B", since = NOW - sinceDaysAgo * 86400 }
        H.eq(FM.PlayerName(), "Tester", "the first-name key")
        -- a sale under the first name, sent 5 days ago: with a key that began 3 days ago it may be the other
        -- character's, logged before its key began, of a mail still in its inbox
        local theirs = table.concat({ "Tester", "seller", "Wool Cloth", "", B(1), B(500), B(500) }, "|")
        r.mailSeen = { [theirs] = B(math.floor((NOW - 5 * 86400 - FM.EPOCH) / 60)) }
        -- this character's inbox, all of it listed: one sale of its own
        env.GetInboxNumItems = function() return 1, 1 end
        env.GetInboxHeaderInfo = function() return nil, nil, nil, "Auction successful", 1000, 0, 29 end
        env.GetInboxInvoiceInfo = function() return "seller", "Silk Cloth", "Buyer", 1000, 1000, 50, 50, nil, nil, nil, 1 end
        env.FireEvent("MAIL_SHOW")
        env.FireEvent("MAIL_INBOX_UPDATE")
        env.FlushTimers()
        H.eq(#r.invoices, 1, "its own sale is logged")
        return r.mailSeen[theirs] ~= nil
    end
    H.eq(Run(3), true, "the other character's key began 3 days ago: its entry stays")
    H.eq(Run(40), false, "40 days ago: no mail from before it can exist, the entry goes")
end)

-- Rule: the account bank is read again after every item move while the bank is open, never as it closes
H.test("characters: the account bank follows item moves while open and keeps its reading after it closes", function()
    local FM, env = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    env.Enum = { BankType = { Character = 0, Guild = 1, Account = 2 } }
    env.C_Bank = { CanViewBank = function() return true end, FetchPurchasedBankTabIDs = function() return { 15 } end }
    local units = 40
    local reads = 0
    FM.ScanContainers = function()
        reads = reads + 1
        return { [12359] = { all = units, free = units } }
    end
    env.FireEvent("BANKFRAME_OPENED")
    env.FlushTimers()
    H.eq(FM.R().accountBank, FM.Stamp(NOW) .. "|" .. B(12359) .. ":14:14", "read when it opened")
    units = 60 -- you deposit 20
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FlushTimers()
    H.eq(FM.R().accountBank, FM.Stamp(NOW) .. "|" .. B(12359) .. ":1o:1o", "read again after the move")
    units = 70 -- a move right before the bank closes: read before it closes
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FireEvent("BANKFRAME_CLOSED")
    env.FlushTimers()
    H.eq(FM.R().accountBank, FM.Stamp(NOW) .. "|" .. B(12359) .. ":1y:1y", "the last move is in")
    env.FireEvent("BANKFRAME_CLOSED")
    units = 0 -- what a read after closing could see
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FlushTimers()
    H.eq(reads, 3, "nothing read as it closed or after")
    H.eq(FM.R().accountBank, FM.Stamp(NOW) .. "|" .. B(12359) .. ":1y:1y", "the open reading stays")
end)

-- Rule (FRV-11): your other characters' units by character, mail on its way included, yours and the account bank never
H.test("characters: other characters' stock by character, bags, bank, mailbox and mail on its way, never yours (FRV-11)", function()
    local FM = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    local r = FM.R()
    FM.PlayerName()
    r.chars.Alt, r.chars.Bankalt = "MAGE", "PRIEST"
    r.bags.Tester = Reading(5, { { 2589, 99, 99 } })              -- yours: FM.Owned has it live
    r.bags.Alt = Reading(60, { { 2589, 5, 3 }, { 4306, 1, 1 } })  -- 2 of them soulbound
    r.bank.Alt = Reading(120, { { 2589, 10, 10 } })
    r.bank.Bankalt = Reading(10, { { 2589, 30, 30 } })
    r.mailbox.Bankalt = Reading(30, { { 2589, 2 } }, 500)
    r.sent = { Bankalt = {
        FM.Stamp(NOW - 31 * 86400) .. "|" .. B(2589) .. ":" .. B(50), -- expired: gone back
        FM.Stamp(NOW - 600) .. "|" .. B(2589) .. ":" .. B(4),          -- waits in its mailbox
    }, Tester = { FM.Stamp(NOW - 600) .. "|" .. B(2589) .. ":" .. B(8) } } -- to you: FM.InMail's
    r.accountBank = Reading(240, { { 2589, 7, 7 } })                -- no character's
    local list, all, free = FM.OtherCharsStock("2589")
    H.eq(#list, 2, "two characters")
    H.same(list[1], { char = "Bankalt", name = "Bankalt", class = "PRIEST", all = 36, free = 36,
        t = FM.Unstamp(FM.Stamp(NOW - 1800)), places = { bank = 30, mailbox = 6 } }, "the most first, its oldest reading")
    H.same(list[2], { char = "Alt", name = "Alt", class = "MAGE", all = 15, free = 13,
        t = FM.Unstamp(FM.Stamp(NOW - 7200)), places = { bags = 5, bank = 10 } }, "soulbound units are not free")
    H.same({ all, free }, { 51, 49 }, "the sums")
    H.same({ FM.OtherCharsStock("9999") }, { {}, 0, 0 }, "an item nobody else holds")
    -- a reading that changes is read again (a new string), the same one comes from the memo
    r.bags.Alt = Reading(1, { { 2589, 1, 1 } })
    local _, all2 = FM.OtherCharsStock("2589")
    H.eq(all2, 47, "the new reading counts")
    -- the mailbox read: the mail on its way is in it now
    r.sent.Bankalt = nil
    local _, all3 = FM.OtherCharsStock("2589")
    H.eq(all3, 43, "no more mail on its way")
end)

-- Rule (FRV-11): an item that can never go to the AH has no free units anywhere; the setting off counts nobody
H.test("characters: other characters' stock: an item never sold has no free units, the setting off counts nobody (FRV-11)", function()
    local FM = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    local r = FM.R()
    FM.PlayerName()
    r.bags.Alt = Reading(60, { { 2589, 5, 5 }, { 4306, 3, 3 } })
    FM.NeverSellable = function(key) return key == "4306" end
    local list, all, free = FM.OtherCharsStock("4306")
    H.same({ list[1].all, list[1].free, all, free }, { 3, 0, 3, 0 }, "held, never for sale")
    H.eq(FM.OtherCharsOn(), true, "on by default")
    FM.GetSettings().stockOtherChars = false
    H.eq(FM.OtherCharsOn(), false, "off")
    H.same({ FM.OtherCharsStock("2589") }, { {}, 0, 0 }, "nobody counts")
end)

-- Rule (FRV-11): the Also on row: three characters in class color, a reading's age from 7 days, then "+n more"
H.test("characters: the Also on text names three characters with their units, an old reading's age and the rest (FRV-11)", function()
    local FM, env = Load("Player-1-A", "Tester", "Surname")
    env.RAID_CLASS_COLORS = { MAGE = { WrapTextInColorCode = function(_, text) return "|cff3fc7eb" .. text .. "|r" end } }
    local W, G = FM.COLOR.WHITE, FM.COLOR.GREY
    local day = 86400
    H.eq(FM.AlsoOnText({}), nil, "nobody")
    H.eq(FM.AlsoOnText({ { name = "Alt", class = "MAGE", all = 40, t = NOW - day } }, NOW),
        "|cff3fc7ebAlt|r " .. W .. "40|r", "one character, a fresh reading")
    local list = {
        { name = "Bankalt", all = 40, t = NOW - 22 * day },
        { name = "Miner", class = "MAGE", all = 12, t = NOW - 7 * day },
        { name = "Third", all = 5, t = NOW - 6 * day },
        { name = "Fourth", all = 2, t = NOW },
        { name = "Fifth", all = 1, t = NOW },
    }
    H.eq(FM.AlsoOnText(list, NOW), "Bankalt " .. W .. "40|r " .. G .. "3w|r, |cff3fc7ebMiner|r " .. W .. "12|r " .. G .. "1w|r, Third "
        .. W .. "5|r " .. G .. "+2 more|r", "three, their ages from 7 days, the rest counted")
    H.same({ FM.StockAgeText(7 * day - 1), FM.StockAgeText(7 * day), FM.StockAgeText(21 * day), FM.StockAgeText(nil) },
        { nil, "1w", "3w", nil }, "the age in whole weeks from 7 days")
end)

-- Rule (FRV-398): what mailed units cost goes with them. A mail to another character of yours that the server
-- confirmed hands its items to the cost pool (FM.PoolSent, trade/Pool.lua) with the receiver's key; a cash on delivery
-- mail and a mail to someone else hand nothing
H.test("characters: a confirmed mail to another character of yours hands its items to the cost pool, never a COD or a stranger's (FRV-398)", function()
    local FM, env = Load("G-A", "Ada")
    FM.InitializeSavedData()
    local r = FM.R()
    H.eq(FM.PlayerName(), "Ada", "the character's key")
    r.charInfo.Bee = { guid = "G-B", full = "Bee Keeper" }
    local slots, cod, handed = {}, 0, {}
    env.GetSendMailItem = function(i)
        if slots[i] then return "item", slots[i][1], nil, slots[i][2] end
    end
    env.GetSendMailCOD = function() return cod end
    env.SendMail = function() end
    FM.PoolSent = function(to, items) handed[#handed + 1] = { to = to, items = items } end
    env.FireEvent("PLAYER_LOGIN")
    slots = { { 2592, 20 }, { 2592, 5 }, [4] = { 4306, 1 } }
    env.SendMail("Bee Keeper", "subject", "body")
    H.eq(#handed, 0, "nothing before the server confirms the mail")
    env.FireEvent("MAIL_SEND_SUCCESS")
    H.same(handed, { { to = "Bee", items = { [2592] = 25, [4306] = 1 } } }, "the receiver's key and the units per item")
    -- cash on delivery: on its way as before (R.sent), no cost handed over
    cod = 5000
    env.SendMail("Bee", "subject", "body")
    env.FireEvent("MAIL_SEND_SUCCESS")
    H.eq(#handed, 1, "a COD mail hands nothing")
    H.eq(#r.sent.Bee, 2, "but counts as on its way")
    -- someone not of yours
    cod = 0
    env.SendMail("Stranger", "subject", "body")
    env.FireEvent("MAIL_SEND_SUCCESS")
    H.eq(#handed, 1, "a stranger's mail hands nothing")
end)

---------------------------------------------------------------- characters that are gone (FRV-631)
-- Rules:
--   * the client's own list of your characters (C_AutoComplete, the flag AccountCharacter) decides at two looks after the
--     login: a character both lack is forgotten when the list had it once or has every other one (two at least), and some
--     other character of yours; said once in the chat. No list, an empty or a short one, or an age forget nobody
--   * a mail to a character's full name that the server refuses for no such recipient forgets it; a first name alone,
--     another realm's, another error or a late answer does not
--   * a forgotten character that logs in again is listed and counted again

-- A realm with three alts; listed: the names the client's list holds (nil: the API is not there)
local function Alts(listed)
    local FM, env = Load("Player-1-A", "Tester", "Surname")
    FM.InitializeSavedData()
    local r = FM.R()
    for i, name in ipairs({ "Alt", "Banker", "Crafter" }) do
        r.charInfo[name] = { guid = "Player-1-C" .. i, full = name .. " Family", seen = NOW - 300 * 86400 }
        r.bags[name] = Reading(60, { { 2589, 5, 3 } })
    end
    local state = { listed = listed, asked = {} }
    if listed then
        env.Enum = env.Enum or {}
        env.Enum.AutoCompleteEntryFlag = { AccountCharacter = 128 }
        env.C_AutoComplete = { GetAutoCompleteResults = function(text, _, cursor, full, include, exclude)
            state.asked = { cursor, full, include, exclude }
            local out = {}
            for _, name in ipairs(state.listed) do
                if name:lower():sub(1, #text) == text:lower() then out[#out + 1] = { name = name, priority = 6, bnetID = 0 } end
            end
            return out
        end }
    end
    -- the looks of a session: login, then every timer; between: runs after the first look
    function state.Login(between)
        local timers = {}
        env.C_Timer.After = function(wait, fn) timers[#timers + 1] = { wait, fn } end
        env.FireEvent("PLAYER_LOGIN")
        table.sort(timers, function(a, b) return a[1] < b[1] end)
        for _, t in ipairs(timers) do
            if t[1] == 90 and between then between() end
            t[2]()
        end
    end
    function state.Known()
        local out = {}
        for _, c in ipairs(FM.Characters()) do out[#out + 1] = c.key end
        table.sort(out)
        return table.concat(out, " ")
    end
    return FM, env, state
end
local ALL = "Alt Banker Crafter Tester"

H.test("gone characters: one the client's list lacks is forgotten at the second look, said once, its logs kept", function()
    local FM, env, state = Alts({ "Banker Family", "Crafter Family-TestRealm", "Tester Surname" })
    FM.R().posts[1] = "1,Alt,2589,1,1,3,i"
    local at
    state.Login(function() at = state.Known() end)
    H.same(state.asked, { 0, true, 128, 0 }, "asked as Blizzard's chat box asks, for your characters alone")
    H.eq(at, ALL, "one look is not enough")
    H.eq(state.Known(), "Banker Crafter Tester", "forgotten")
    H.eq(FM.R().posts[1], "1,Alt,2589,1,1,3,i", "its posts stay")
    H.same(ForgotLines(env), { "[FFM] Forgot Alt Family (no longer one of your characters: deleted, renamed or moved): its saved "
        .. "bags, bank, mailbox, auctions, gold, recipes and settings; its logs stay and count in Profit's All characters" }, "one line")
end)

H.test("gone characters: no list, an empty one, a short one or an age forget nobody", function()
    for _, case in ipairs({
        { nil, "the API is not there" },
        { {}, "an empty list" },
        { { "Tester Surname" }, "only the logged-in character" },
        { { "Banker Family" }, "two of three missing that it never had" },
        { { "Alt Family", "Banker Family", "Crafter Family" }, "all there, not seen for 300 days" },
        { { "Alt", "Banker", "Crafter" }, "all there by their first names" },
    }) do
        local _, _, state = Alts(case[1])
        state.Login()
        H.eq(state.Known(), ALL, case[2])
    end
    local _, _, state = Alts({ "Banker Family", "Crafter Family" })
    state.Login(function() state.listed = { "Alt Family", "Banker Family", "Crafter Family" } end)
    H.eq(state.Known(), ALL, "the list was not complete at the first look")
end)

H.test("gone characters: one the list had in an earlier session needs one other character there", function()
    local FM, _, state = Alts({ "Alt Family", "Banker Family", "Crafter Family" })
    state.Login()
    H.eq(FM.R().charInfo.Alt.listed, true, "noted")
    state.listed = {}
    state.Login()
    H.eq(state.Known(), ALL, "an empty list still says nothing")
    state.listed = { "Banker Family" }
    state.Login()
    H.eq(state.Known(), "Banker Tester", "both that left it")
end)

H.test("gone characters: a refused mail to the full name forgets it, nothing else does", function()
    local function Mail(recipient, message, wait)
        local FM, env, state = Alts()
        env.ERR_MAIL_TARGET_NOT_FOUND = "Cannot find mail recipient."
        env.GetNormalizedRealmName = function() return "TestRealm" end
        env.SendMail = function() end
        state.Login()
        env.SendMail(recipient)
        env.clock = env.clock + (wait or 1)
        env.FireEvent("MAIL_FAILED")
        env.FireEvent("UI_ERROR_MESSAGE", 1, message or "Cannot find mail recipient.")
        return state.Known(), FM
    end
    H.eq((Mail("Alt Family")), "Banker Crafter Tester", "its full name")
    H.eq((Mail("alt family-TestRealm")), "Banker Crafter Tester", "with this realm's name")
    H.eq((Mail("Alt")), ALL, "a first name alone")
    H.eq((Mail("Alt Family-Elsewhere")), ALL, "another realm's")
    H.eq((Mail("Alt Family", "You can't mail soulbound items.")), ALL, "another error")
    H.eq((Mail("Alt Family", nil, 60)), ALL, "a minute later")
    H.eq((Mail("Stranger")), ALL, "somebody else")
end)

H.test("gone characters: a forgotten one that logs in is back", function()
    local FM, env = Alts()
    H.eq(FM.ForgetCharacter("Alt"), true, "forgotten")
    local saved = FM.db
    FM, env = Load("Player-1-C1", "Alt", "Family")
    FM.db = saved
    FM.BagIndex = function() return { [2589] = { all = 5, free = 3 } } end
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    H.eq(FM.PlayerName(), "Alt", "its key")
    H.eq(FM.R().charInfo.Alt.full, "Alt Family", "its record")
    H.eq(FM.R().bags.Alt ~= nil, true, "its bags")
end)

-- A menu's entries as the test reads them: { text, kind, entries of its submenu, click }
local function Menu(generate)
    local function Level()
        local level = { entries = {} }
        local function Add(kind) return function(_, text, click)
            local sub = Level()
            level.entries[#level.entries + 1] = { text = text, kind = kind, click = click, sub = sub.entries }
            return sub
        end end
        level.CreateTitle, level.CreateButton, level.CreateDivider = Add("title"), Add("button"), Add("divider")
        return level
    end
    local root = Level()
    generate(root)
    return root.entries
end

H.test("gone characters: the dropdowns' Forget <name>... asks once and forgets, none for the logged-in character", function()
    local FM, env = Alts()
    FM.TableUI = {}
    local chunk = assert(loadfile("addons/ForeverFreeMarket/ui/table/FilterRow.lua"))
    setfenv(chunk, env)
    chunk("ForeverFreeMarket", FM)
    local s = FM.GetSettings()
    s.tableChar, s.perfChar = "Alt", "Alt"
    local after, plans = 0, 0
    FM.trade, FM.DataMoved = { picks = {} }, function(why) plans = plans + (why == "forget" and 1 or 0) end
    local function Entries() return Menu(function(root) FM.ForgetMenu(root, function() after = after + 1 end) end) end
    local entries = Entries()
    local texts = {}
    for i, e in ipairs(entries) do texts[i] = e.text or e.kind end
    table.sort(texts)
    H.same(texts, { "Forget Alt Family...", "Forget Banker Family...", "Forget Crafter Family...", "divider" }, "each of the others")
    local alt
    for _, e in ipairs(entries) do if e.text == "Forget Alt Family..." then alt = e end end
    H.eq(alt.click, nil, "a click on it forgets nothing")
    local said = {}
    for _, e in ipairs(alt.sub) do if e.kind == "title" then said[#said + 1] = e.text end end
    said = table.concat(said, " ")
    H.eq(said:find("Deleted: its saved bags", 1, true) ~= nil and said:find("Kept: its logs", 1, true) ~= nil, true, "what goes, what stays: " .. said)
    local yes = alt.sub[#alt.sub]
    H.eq(yes.text, "Yes, forget Alt Family", "the one question")
    yes.click()
    H.same({ FM.R().charInfo.Alt, after, plans }, { nil, 1, 1 }, "forgotten, the view drawn, the data changed once")
    H.same({ s.tableChar, s.perfChar }, { nil, "*" }, "a dropdown that showed it is back to its default")
    H.eq(#Entries(), 3, "no entry of it any more")
end)
