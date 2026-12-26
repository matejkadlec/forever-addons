local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing right after its installation (FRV-689): empty saved data, no optional AddOn, for each of the nine
-- classes on both factions. The plan comes from the shipped data, the window with its tabs and the settings page open, the
-- commands that only print answer, and the next login finds what the first one saved. Then the same while the game tells
-- nothing yet.

local Has = P.Has

local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local FACTIONS = { "Alliance", "Horde" }
-- Every command that only prints or shows
local COMMANDS = { "plan", "weights", "skip", "unpin", "enchants", "enchants feet", "alerts", "way", "games", "rates",
    "prices", "debug", "help" }

-- The rewards' IDs are above this one, what a new player wears is below it
local FIRST_REWARD = 200000

-- A new player's client: plain gear in every slot, a hearthstone, no Honor, no rank, no battleground played
local function NewPlayer(env)
    env.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and 16 or 0 end,
        GetContainerItemID = function(_, slot) return slot == 1 and 6948 or nil end,
        GetContainerItemInfo = function() return { stackCount = 1 } end
    }
    env.GetInventoryItemID = function(_, slot) return 1000 + slot end
    env.GetInventoryItemLink = function(_, slot) return "|Hitem:" .. 1000 + slot .. "::::|h[Plain]|h" end
    env.C_CurrencyInfo = { GetCurrencyInfo = function() return { quantity = 0, maxQuantity = 25000 } end }
    env.C_MajorFactions = {
        GetMajorFactionProgressionInfo = function()
            return { renownLevel = 0, renownReputationEarned = 0, renownLevelThreshold = 750,
                currentWeekProgressiveMaxLevel = 3 }
        end,
        GetTotalReputationForRenownLevel = function(_, level) return level * 1000 end
    }
    env.C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return 3 * 24 * 3600 end }
    env.C_Item = {
        GetItemInfo = function(item)
            local id = type(item) == "number" and item or tonumber(item:match("item:(%d+)"))
            return "Item " .. id, "|Hitem:" .. id .. "::::|h[Item " .. id .. "]|h", 3
        end,
        GetItemInfoInstant = function() return 1, "", "", "INVTYPE_WEAPON" end,
        GetItemStats = function(link)
            local amount = tonumber(link:match("item:(%d+)")) > FIRST_REWARD and 20 or 5
            return { ITEM_MOD_STRENGTH_SHORT = amount, ITEM_MOD_AGILITY_SHORT = amount, ITEM_MOD_STAMINA_SHORT = amount,
                ITEM_MOD_INTELLECT_SHORT = amount, ITEM_MOD_SPELL_POWER_SHORT = amount }
        end,
        GetItemCount = function() return 0 end
    }
end

-- The character's login with these saved data (nil: none), Client(env): what the game answers
local function Login(class, faction, Client, settings, data)
    local ns, env = P.Load(settings, data, function(env)
        env.UnitClass = function() return class, class, 1 end
        env.UnitFactionGroup = function() return faction end
        -- as in the game: opening the settings page shows it, which runs its OnShow
        env.Settings.OpenToCategory = function() env.ForeverPvPGearingSettingsPanel:Show() end
        Client(env)
        -- every text shown on a frame
        local create = env.CreateFrame
        env.made = {}
        env.CreateFrame = function(...)
            local frame = create(...)
            env.made[#env.made + 1] = frame
            return frame
        end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(20)
    return ns, env
end

-- The texts of the frames shown, one string
local function Shown(env)
    local texts = {}
    for _, frame in ipairs(env.made) do
        if type(frame.text) == "string" and frame.shown ~= false then texts[#texts + 1] = frame.text end
    end
    return table.concat(texts, "\n")
end

-- No text says that a price is not confirmed: the shipped ones count (FRV-1115)
local function NothingToConfirm(text)
    H.eq(text:lower():find("confirmed", 1, true), nil, "no price to confirm")
end

-- Open the window and each of its tabs, and run the commands; returns the Plan tab's texts and { [command] = its answer }
local function UseAll(ns, env)
    env.SlashCmdList.FPG("")
    local frame = env.ForeverPvPGearingFrame
    H.eq(frame:IsShown(), true, "the window")
    local text = Shown(env)
    H.eq(#frame.Tabs, 5, "tabs")
    for i, tab in ipairs(frame.Tabs) do
        tab.scripts.OnClick(tab)
        H.eq(frame.selectedTab, i, "tab " .. i)
        NothingToConfirm(Shown(env))
    end
    local answers = {}
    for _, command in ipairs(COMMANDS) do
        env.printed = {}
        env.SlashCmdList.FPG(command)
        env.Advance(10)
        answers[command] = P.Plain(env)
        H.eq(answers[command] ~= "", true, "/fpg " .. command .. " answers")
        NothingToConfirm(answers[command])
    end
    ns.OpenSettings()
    env.Advance(1)
    H.eq(env.ForeverPvPGearingSettingsPanel:IsShown(), true, "the settings page")
    return text, answers
end

for _, class in ipairs(CLASSES) do
    for _, faction in ipairs(FACTIONS) do
        H.test("a fresh install: " .. class .. ", " .. faction, function()
            local ns, env = Login(class, faction, NewPlayer)
            H.same(env.ForeverPvPGearingSettings, P.Settings(ns), "every setting at its default")
            local plan, info = ns.GetPlan(true)
            H.eq(info.loading, 0, "every item valued")
            H.eq(plan.aim ~= nil, true, "an aim")
            H.eq(#plan.steps > 1, true, "and purchases after it")
            for _, step in ipairs(plan.steps) do
                for _, id in ipairs(step.items) do
                    H.eq(ns.IsForClass(id, class, faction), true, id .. " is for this character")
                end
                H.eq(step.price.honor > 0, true, step.items[1] .. " has a price")
                H.eq(ns.StepVendor(step, faction).faction, faction, "sold by the own faction")
            end

            local text, answers = UseAll(ns, env)
            Has(text, "Honor 0 of 25,000")
            Has(text, "Rank 0: 0 of 750 Rank Points")
            NothingToConfirm(text)
            for _, step in ipairs(plan.steps) do
                for _, id in ipairs(step.items) do
                    NothingToConfirm(table.concat(ns.SoldByLines(id, faction, {}) or {}, "\n"))
                end
            end
            for command, answer in pairs(answers) do
                H.eq(answer:find("Failed to", 1, true), nil, "/fpg " .. command .. " works")
            end
            Has(answers.plan, "Your next PvP reward:")
            Has(answers.plan, "Still an estimate, with fewer than 3 games of your own: Warsong Gulch, ")
            H.eq(plan.total.hours ~= nil, true, "the times are estimated from the start")
            Has(answers.prices, "Prices of your class's PvP rewards:")
            Has(answers.games, "No battleground recorded yet")

            -- the next login: what was saved is read again and gives the same plan
            local aim = plan.aim.items
            ns = Login(class, faction, NewPlayer, env.ForeverPvPGearingSettings, env.ForeverPvPGearingDB)
            H.same(ns.GetPlan(true).aim.items, aim, "the same aim")
        end)
    end
end

H.test("the tracker and the alerts of who can buy at once: no price to confirm", function()
    for _, who in ipairs({ { "HUNTER", "Alliance" }, { "MAGE", "Alliance" }, { "WARRIOR", "Horde" } }) do
        local honor = 0
        local _, env = Login(who[1], who[2], function(env)
            NewPlayer(env)
            env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
                return id == 1792 and { quantity = honor, maxQuantity = 25000 } or nil
            end }
            -- the rank the trinket needs
            env.C_MajorFactions.GetMajorFactionProgressionInfo = function()
                return { renownLevel = 5, renownReputationEarned = 0, renownLevelThreshold = 1500,
                    currentWeekProgressiveMaxLevel = 12 }
            end
        end)
        env.printed = {}
        honor = 24000
        env.FireEvent("CURRENCY_DISPLAY_UPDATE", 1792)
        env.Advance(10)
        local chat, shown = P.Plain(env), Shown(env)
        Has(chat, "You can buy your PvP reward now:")
        H.eq(env.ForeverPvPGearingTracker:IsShown(), true, "the tracker")
        Has(shown, "you can buy it now")
        H.eq(env.ForeverPvPGearingAlert:IsShown(), true, "the text on the screen")
        NothingToConfirm(chat)
        NothingToConfirm(shown)
    end
end)

H.test("a fresh install while the game tells nothing yet but the class and faction", function()
    for _, class in ipairs(CLASSES) do
        for _, faction in ipairs(FACTIONS) do
            local ns, env = Login(class, faction, function() end)
            local text = UseAll(ns, env)
            Has(text, "Honor not known now")
            Has(text, "Rank not available now")
        end
    end
end)
