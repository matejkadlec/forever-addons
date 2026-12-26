local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's chat lines (FRV-1116): what a line is about yellow, the rest white, what is still to do or missing
-- light blue, only the prefix orange. lib/pvp_client.lua checks every line that any test here prints for orange and for a
-- link without a color behind it; this file runs every command, with links in their color as the game has them, and holds
-- the colors of a line of each kind.

local Has = P.Has
local ARATHI = 20559
local SHOULDER, HANDS, HANDS_EPIC, HANDS_SEAL, TRINKET = 272736, 272715, 272772, 275239, 274445

local function Link(id)
    return "|cff0070dd|Hitem:" .. id .. "::::|h[Item " .. id .. "]|h|r"
end

-- An item's link as P.Marked shows it, white behind it
local function Marked(id)
    return "<rare>|Hitem:" .. id .. "::::|h[Item " .. id .. "]|h<white>"
end

-- A hunter with env.honor, env.bags = { { item, count }, ... } and env.map, the instance map
local function Client(env)
    env.honor, env.bags, env.map = 5318, { { 6948, 1 } }, 0
    env.GetInstanceInfo = function() return "Place", env.map == 0 and "none" or "pvp", 0, "", 0, 0, false, env.map end
    env.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and 6 or 0 end,
        GetContainerItemID = function(_, slot) return env.bags[slot] and env.bags[slot][1] end,
        GetContainerItemInfo = function(_, slot) return { stackCount = env.bags[slot][2] } end
    }
    env.GetInventoryItemID = function() return nil end
    env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
        return id == 1792 and { quantity = env.honor, maxQuantity = 25000 } or nil
    end }
    env.rankPoints = 300
    env.C_MajorFactions = {
        GetMajorFactionProgressionInfo = function()
            return { renownLevel = 5, renownReputationEarned = env.rankPoints, renownLevelThreshold = 1500,
                currentWeekProgressiveMaxLevel = 12 }
        end,
        GetTotalReputationForRenownLevel = function(_, level) return level * 1000 end
    }
    env.C_Item = {
        GetItemInfo = function(item)
            local id = type(item) == "number" and item or tonumber(item:match("item:(%d+)"))
            return "Item " .. id, Link(id), 3
        end,
        GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 10 } end
    }
end

-- Logged in; Type(text) runs /fpg text and returns the lines it printed, their colors by name
local function Started(before)
    local ns, env = P.Load(nil, nil, function(new)
        Client(new)
        if before then before(new) end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(10)
    env.printed = {}
    local function Type(text)
        env.printed = {}
        env.SlashCmdList.FPG(text)
        env.Advance(10)
        return P.Marked(table.concat(env.printed, "\n"))
    end
    return ns, env, Type
end

local START = "<orange>[FPG] <yellow>"

H.test("the line after a battleground, with what is to go for the aim", function()
    local _, env, Type = Started()
    H.eq(Type("pin " .. SHOULDER), START .. "Pinned, your aim until you buy it: <white>" .. Marked(SHOULDER):gsub("<white>$", ""))
    env.printed = {}
    env.map = 529
    env.FireEvent("PLAYER_ENTERING_WORLD", false, false)
    env.Advance(600)
    env.GetBattlefieldArenaFaction = function() return 1 end
    env.FireEvent("PVP_MATCH_COMPLETE", 0, 600)
    env.honor, env.rankPoints, env.bags[2] = env.honor + 189, env.rankPoints + 25, { ARATHI, 1 }
    env.map = 0
    env.FireEvent("PLAYER_ENTERING_WORLD", false, false)
    env.Advance(10)
    H.eq(P.Marked(table.concat(env.printed, "\n")), START .. "<red>Lost Arathi Basin<white>: <white>+189 Honor Points, "
        .. "+1 Arathi Basin Mark, +25 Rank Points: <blue>843 Honor Points<white> and <blue>9 Arathi Basin Marks<white> to go "
        .. "for " .. Marked(SHOULDER), "word for word")
end)

H.test("a purchase and a seal used", function()
    local _, env = Started(function(new)
        new.honor, new.bags[2] = 9000, { HANDS, 1 }
        -- gear counts as read once something is worn
        new.GetInventoryItemID = function(_, slot) return slot == 1 and 1001 or nil end
        new.GetInventoryItemLink = function(_, slot) return slot == 1 and Link(1001) or nil end
    end)
    env.FireEvent("MERCHANT_SHOW")
    env.honor, env.bags[3] = 9000 - 5250, { TRINKET, 1 }
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(10)
    env.FireEvent("MERCHANT_CLOSED")
    Has(P.Marked(table.concat(env.printed, "\n")), START .. "Bought <white>" .. Marked(TRINKET) .. " for 5,250 Honor + 1g 50s")
    env.bags[4] = { HANDS_SEAL, 1 }
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(10)
    env.printed = {}
    env.bags[2], env.bags[4] = { HANDS_EPIC, 1 }, nil
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(10)
    Has(P.Marked(table.concat(env.printed, "\n")), START .. "Seal used: <white>" .. Marked(HANDS) .. " is now ")
end)

H.test("a line of each list: its label yellow, the rest white, what is missing light blue", function()
    local ns, env, Type = Started()
    Has(Type("help"), "\n  <yellow>/fpg on <white>- Enable Forever PvP Gearing")
    Has(Type("alerts"), "\n  <yellow>game <white>- Gains after a battleground: on")
    Has(Type("alerts game"), START .. "Gains after a battleground: <white>off")
    Has(Type("rates"), "\n  <yellow>Warsong Gulch:<white> not known yet")
    local prices = Type("prices")
    Has(prices, "\n  <yellow>Blue armor<white> - Captain Dirgehammer, ")
    Has(prices, "\n    <yellow>Head:<white> 9,000 Honor + 15 Alterac Valley marks")
    Has(Type("way"), START .. "Your vendor: <white>Master Sergeant Biggins, Champion's Hall, Stormwind")
    Has(Type("debug"), "\n  <yellow>plan:<white> ")
    Has(Type("skip " .. HANDS), START .. "Left out of the plan: <white><rare>|Hitem")
    Has(Type("skip"), "\n  " .. "<white>" .. Marked(HANDS))
    Has(Type("nonsense"), "<orange>[FPG] <error>Failed to find subcommand 'nonsense'")
    env.honor = 0
    env.FireEvent("CURRENCY_DISPLAY_UPDATE", 1792)
    local plan = Type("plan")
    Has(plan, START .. "Your next PvP reward: <white>" .. Marked(TRINKET))
    Has(plan, "\n  <white>Worth ")
    Has(plan, "\n  <white>" .. Marked(TRINKET) .. ": <blue>5,250 Honor<white> to go; play 3 games in a battleground")
    Has(plan, "\n  <yellow>Why now:<white> the PvP trinket comes first")
    Has(plan, "\n  <yellow>After it:<white>")
    H.eq(P.Marked(ns.StepReason({ rank = 9, bonuses = {} }, 7, ns.ToDo)), "waits for <blue>Rank 9<white>")
    -- what the picks not bought with Honor lack
    Has(plan, "<white>: Revered with the League of Arathor, <blue>21,000 reputation<white> to go")
end)

H.test("every command, twice and with its errors, breaks no rule of the colors", function()
    local _, env, Type = Started()
    local texts = { "", "on", "off", "off", "on", "plan", "pin " .. SHOULDER, "pin", "pin nothing", "unpin", "unpin",
        "skip " .. SHOULDER, "skip", "skip " .. SHOULDER, "weights", "weights 2", "weights none", "trinket", "trinket",
        "picks", "picks", "enchants", "enchants feet", "enchants advice", "enchants mine", "enchants none", "way", "alerts",
        "alerts aim", "alerts none", "tracker", "tracker lock", "tracker combat", "tracker scale 120", "tracker scale 9",
        "tracker opacity 50", "tracker none", "tooltip", "queue", "games", "rates", "prices", "options", "debug", "help",
        "none", "on now" }
    local run = {}
    for _, text in ipairs(texts) do
        Type(text)
        run[text:match("^%S*")] = true
    end
    -- none of the help's commands is left out above
    Type("help")
    local count = 0
    for command in P.Plain(env):gmatch("\n  /fpg ?(%l*)") do
        H.eq(run[command], true, "/fpg " .. command)
        count = count + 1
    end
    H.eq(count > 20, true, "the help's commands")
end)
