local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's picks not bought with Honor (FRV-683): the data's entries, how a pick competes with the rewards of
-- its slot (Plan.lua), what is left for one and its line (Picks.lua), and the whole way on a faked client: what
-- Character.lua reads, /fpg plan, skip and picks, the window's list and the alert for the Reals.

local Load, Has = P.Load, P.Has
local CLOAK, NECK, TRINKET = 272698, 274969, 274445
local FURS, SIGNET, STALWART, BEADS, MOJO = 272414, 272408, 272415, 22150, 22149
local PENDANT, JULIO, ASSISTANT = 19097, 19325, 272437
local FALRIN, WARBEADS, STORMPIKE = 8949, 21982, 730

local NAMES = { [FURS] = "Howler's Furs", [BEADS] = "Beads of Ogre Might", [PENDANT] = "Stormpike Soldier's Pendant",
    [SIGNET] = "Cutthroat's Signet", [JULIO] = "Don Julio's Band" }
local function Truthy(value, what)
    H.eq(not not value, true, what)
end

local function Name(id)
    return NAMES[id] or "item " .. id
end

-- A pick of a state with its worth, over: what differs
local function Pick(ns, id, value, char, over)
    local pick = ns.PICKS[id]
    local entry = { id = id, slot = pick.slot, value = value, owned = false, unique = pick.unique,
        progress = ns.PickProgress(id, "Alliance", char or {}, {}) }
    for key, field in pairs(over or {}) do entry[key] = field end
    return entry
end

-- A hunter who wears a cloak and a neck and may buy the Honor ones
local function Hunter(ns, picks, over)
    local state = { class = "HUNTER", faction = "Alliance", values = { [CLOAK] = 18.8, [NECK] = 20 }, bonus = {},
        worn = { { slot = "back", item = 1, value = 15 }, { slot = "neck", item = 2, value = 10 } }, owned = {},
        seals = {}, honor = 25000, honorCap = 25000, marks = { [20558] = 30, [20559] = 30, [20560] = 30,
        [274895] = 30 }, rank = { level = 14, total = 100000, weekLevel = 14 }, weekLeft = 1, weekHours = 10,
        prices = {}, trinketFirst = false, skip = { [TRINKET] = true }, picks = picks,
        play = ns.PlayRates(ns.AllRates({})) }
    for key, value in pairs(over or {}) do state[key] = value end
    return state
end

local function InPlan(plan, id)
    for _, step in ipairs(plan.steps) do
        for _, item in ipairs(step.items) do
            if item == id then return true end
        end
    end
    return false
end

local function Entry(plan, id)
    for _, entry in ipairs(plan.picks) do
        if entry.id == id then return entry end
    end
    return nil
end

H.test("every pick has an item, a source and what that source needs", function()
    local ns = Load()
    local count = 0
    for id, pick in pairs(ns.PICKS) do
        count = count + 1
        local at = "pick " .. tostring(id) .. ": "
        Truthy(type(id) == "number" and id > 0, at .. "its item ID")
        Truthy(ns.ITEMS[id] == nil, at .. "no reward of Honor")
        Truthy(type(pick.slot) == "string" and ns.L.SLOTS[pick.slot], at .. "its slot")
        Truthy(next(pick.classes or {}) ~= nil, at .. "its classes")
        for class in pairs(pick.classes) do Truthy(ns.CLASS_BITS[class], at .. tostring(class)) end
        Truthy(pick.faction == nil or pick.faction == "Alliance" or pick.faction == "Horde", at .. "its faction")
        Truthy(ns.L.WINDOW_PICK_SOURCES[pick.source], at .. "its source")
        if pick.source == "real" then
            Truthy(pick.reals and pick.reals > 0, at .. "its price in Reals")
        elseif pick.source == "quest" then
            for _, faction in ipairs({ "Alliance", "Horde" }) do
                local quest = ns.QUESTS[pick.quest[faction]]
                Truthy(quest and quest.name and quest.place, at .. "its quest")
                Truthy(not quest.item or (quest.itemName and quest.count), at .. "what its quest asks for")
            end
        else
            Truthy(ns.STANDING_STARTS[pick.standing] and ns.L.STANDINGS[pick.standing], at .. "its standing")
            Truthy(pick.gold and pick.gold > 0, at .. "its price")
            for _, faction in ipairs({ "Alliance", "Horde" }) do
                local reputation = ns.REPUTATIONS[pick.reputation][faction]
                Truthy(reputation and reputation.id and reputation.name, at .. "its faction")
            end
        end
    end
    Truthy(count > 150, "the picks")
    -- every class has a belt for Reals, and both factions the battlegrounds' rewards
    for class in pairs(ns.CLASS_BITS) do
        for _, faction in ipairs({ "Alliance", "Horde" }) do
            local belt, standing = false, false
            for _, id in ipairs(ns.PicksOf(class, faction)) do
                local pick = ns.PICKS[id]
                belt = belt or (pick.source == "real" and pick.slot == "waist")
                standing = standing or pick.faction == faction
            end
            Truthy(belt and standing, class .. " " .. faction)
        end
    end
end)

H.test("a pick that beats the Honor reward of its slot takes it out of the plan, with the reason", function()
    local ns = Load()
    local char = { real = { amount = 32, cap = 165 } }
    local plan = ns.MakePlan(Hunter(ns, { Pick(ns, FURS, 26.3, char) }))
    H.eq(InPlan(plan, CLOAK), false, "the cloak has left")
    H.eq(InPlan(plan, NECK), true, "the neck stays")
    H.eq(#plan.beaten, 1)
    H.eq(plan.beaten[1].id, CLOAK)
    H.eq(ns.BetterText(plan.beaten[1].pick, Name), "Howler's Furs is better: 43 Reals to go")
    H.eq(Entry(plan, FURS).wanted, true)
    H.eq(string.format("%.1f", Entry(plan, FURS).gain), "11.3", "over what is worn")
end)

H.test("\"I will not get this\" brings the Honor reward back", function()
    local ns = Load()
    local plan = ns.MakePlan(Hunter(ns, { Pick(ns, FURS, 26.3) }, { skip = { [TRINKET] = true, [FURS] = true } }))
    H.eq(InPlan(plan, CLOAK), true)
    H.eq(#plan.beaten, 0)
    H.eq(Entry(plan, FURS).state, "skipped")
end)

H.test("a pinned reward is not beaten", function()
    local ns = Load()
    local plan = ns.MakePlan(Hunter(ns, { Pick(ns, FURS, 26.3) }, { pin = CLOAK }))
    H.eq(plan.aim.items[1], CLOAK)
    H.eq(#plan.beaten, 0)
    Truthy(Entry(plan, FURS), "the pick is still listed")
end)

H.test("a weaker pick is listed and changes nothing, one that is no gain is not listed", function()
    local ns = Load()
    local before = ns.MakePlan(Hunter(ns, nil))
    local plan = ns.MakePlan(Hunter(ns, { Pick(ns, STALWART, 17), Pick(ns, PENDANT, 9) }))
    H.eq(#plan.steps, #before.steps)
    H.eq(plan.aim.items[1], before.aim.items[1])
    H.eq(plan.total.gain, before.total.gain)
    H.eq(Entry(plan, STALWART).wanted, nil)
    H.eq(string.format("%.1f", Entry(plan, STALWART).gain), "2.0")
    H.eq(Entry(plan, PENDANT), nil)
end)

H.test("without the picks the plan is as before", function()
    local ns = Load()
    local plan = ns.MakePlan(Hunter(ns, nil))
    H.eq(InPlan(plan, CLOAK), true)
    H.eq(InPlan(plan, NECK), true)
    H.eq(#plan.picks, 0)
    H.eq(#plan.beaten, 0)
end)

H.test("a set bonus a pick would break counts against it", function()
    local ns = Load()
    -- the blue Premier shoulders and feet with the bonus for two pieces, all owned
    local shoulder, feet = 272736, 272713
    local two
    for _, bonus in ipairs(ns.SETS[ns.ITEMS[shoulder].set].bonuses) do
        if bonus.pieces == 2 then two = bonus.spell end
    end
    local function Plan(value)
        return ns.MakePlan(Hunter(ns, { Pick(ns, 271956, value) }, { values = { [shoulder] = 30, [feet] = 20 },
            owned = { [shoulder] = true, [feet] = true }, bonus = { [two] = 20 } }))
    end
    H.eq(Entry(Plan(45), 271956), nil, "15 more, 20 lost")
    H.eq(string.format("%.1f", Entry(Plan(55), 271956).gain), "5.0")
    H.eq(#Plan(55).beaten, 0, "an owned reward does not leave a plan")
end)

H.test("FRV-1105: a pick that breaks a set bonus for a loss is neither listed nor takes a reward out of the plan", function()
    local ns = Load()
    -- the blue shoulders (30) and boots (20) are owned with their bonus for two pieces (20); a pick of 45 beats the epic
    -- shoulders (40), but leaves 5 less than there is now
    local shoulder, epic, feet, pick = 272736, 272777, 272713, 271956
    local two
    for _, bonus in ipairs(ns.SETS[ns.ITEMS[shoulder].set].bonuses) do
        if bonus.pieces == 2 then two = bonus.spell end
    end
    local function Plan(value)
        return ns.MakePlan(Hunter(ns, { Pick(ns, pick, value) }, { values = { [shoulder] = 30, [feet] = 20, [epic] = 40 },
            owned = { [shoulder] = true, [feet] = true }, bonus = { [two] = 20 } }))
    end
    H.eq(Entry(Plan(45), pick), nil, "a loss of 5")
    H.eq(#Plan(45).beaten, 0, "and nothing is left out for it")
    local entry = Entry(Plan(55), pick)
    H.eq(string.format("%.1f %s", entry.gain, tostring(entry.wanted)), "5.0 true", "a real gain is listed as before")
    H.eq(Plan(55).beaten[1].id, epic, "and beats the epic shoulders")
end)

H.test("FRV-1105: a weapon that pays only with what the other hand holds is no loss and still competes", function()
    local ns = Load()
    -- a two-hander is worn (100); the shield (50) goes with the one-hander of the plan (55) or with the pick (60)
    local sword, shield
    for id, item in pairs(ns.ITEMS) do
        if ns.IsForClass(id, "PALADIN", "Alliance") then
            if item.slot == "onehand" or item.slot == "mainhand" then sword = math.min(sword or id, id) end
            if item.slot == "shield" then shield = math.min(shield or id, id) end
        end
    end
    local pick = Pick(ns, FURS, 60)
    pick.slot = ns.ITEMS[sword].slot
    local plan = ns.MakePlan(Hunter(ns, { pick }, { class = "PALADIN", values = { [sword] = 55, [shield] = 50 },
        worn = { { slot = "twohand", item = 1, value = 100 } } }))
    H.eq(Entry(plan, FURS).gain, 0, "nothing by itself")
    H.eq(plan.beaten[1].id, sword, "better than the one-hander")
    H.eq(InPlan(plan, sword), false, "which costs no Honor")
    H.eq(InPlan(plan, shield), true, "the shield is worth it")
end)

H.test("a weapon not bought with Honor takes the best weapon of its kind out of the plan", function()
    local ns = Load()
    local twohand
    for id, item in pairs(ns.ITEMS) do
        if item.slot == "twohand" and ns.IsForClass(id, "HUNTER", "Alliance") then twohand = math.min(twohand or id, id) end
    end
    local plan = ns.MakePlan(Hunter(ns, { Pick(ns, 274419, 90) }, { values = { [twohand] = 80 } }))
    H.eq(InPlan(plan, twohand), false)
    H.eq(plan.beaten[1].id, twohand)
end)

H.test("rings: both slots, one of those that exclude each other, the trinket's slot kept for the PvP trinket", function()
    local ns = Load()
    local rings = { { slot = "finger", item = 3, value = 10 }, { slot = "finger", item = 4, value = 12 } }
    local plan = ns.MakePlan(Hunter(ns, { Pick(ns, JULIO, 30), Pick(ns, 21563, 28), Pick(ns, SIGNET, 25) },
        { worn = rings }))
    H.eq(Entry(plan, JULIO).wanted, true)
    H.eq(Entry(plan, SIGNET).wanted, true)
    H.eq(Entry(plan, 21563), nil, "the other Band of Don cannot be worn with it")
    H.eq(string.format("%.1f", Entry(plan, JULIO).gain), "20.0", "over the weaker ring")
    local worn = { { slot = "trinket", item = TRINKET, value = 0 }, { slot = "trinket", item = 5, value = 10 } }
    plan = ns.MakePlan(Hunter(ns, { Pick(ns, ASSISTANT, 15) }, { worn = worn, owned = { [TRINKET] = true } }))
    H.eq(string.format("%.1f", Entry(plan, ASSISTANT).gain), "5.0", "over the other trinket")
end)

H.test("a pick that cannot be worn with one that is held only replaces it", function()
    local ns = Load()
    local RODRIGO, OTHER = 21563, 272440
    local function Rings(julio, rodrigo, inBags)
        local rings = { { slot = "finger", item = 3, value = 10 },
            { slot = "finger", item = inBags and 4 or JULIO, value = inBags and 5 or julio } }
        return ns.MakePlan(Hunter(ns, { Pick(ns, JULIO, julio, nil, { owned = true }), Pick(ns, RODRIGO, rodrigo) },
            { worn = rings }))
    end
    H.eq(Entry(Rings(30, 28), RODRIGO), nil, "the weaker one is no gain over the other ring")
    H.eq(Entry(Rings(30, 28, true), RODRIGO), nil, "also while the better one is in the bags")
    local better = Entry(Rings(30, 34), RODRIGO)
    H.eq(string.format("%.1f", better.gain), "4.0", "the better one gains the difference")
    H.eq(better.wanted, true)
    -- the trinkets for Reals: with one worn no other is named as the purchase for Reals
    local worn = { { slot = "trinket", item = ASSISTANT, value = 15 }, { slot = "trinket", item = 5, value = 2 } }
    local plan = ns.MakePlan(Hunter(ns, { Pick(ns, ASSISTANT, 15, nil, { owned = true }), Pick(ns, OTHER, 12) },
        { worn = worn }))
    H.eq(Entry(plan, OTHER), nil)
    H.eq(ns.RealPick(plan.picks), nil)
end)

H.test("one purchase for Reals at a time", function()
    local ns = Load()
    local char = { real = { amount = 80, cap = 165 } }
    local plan = ns.MakePlan(Hunter(ns, { Pick(ns, SIGNET, 14, char), Pick(ns, FURS, 40, char) }))
    H.eq(ns.RealPick(plan.picks).id, FURS)
    H.eq(Entry(plan, SIGNET).after, FURS)
    Has(ns.PickLine(Entry(plan, FURS), Name), "Howler's Furs: you can buy it now for 75 Tarnished Undermine Real (you have 80)")
    H.eq(ns.PickLine(Entry(plan, SIGNET), Name),
        "Cutthroat's Signet: 75 Tarnished Undermine Real. Save for Howler's Furs first")
    H.eq(ns.PickLeft(Entry(plan, SIGNET), Name), "75 Reals, after Howler's Furs")
end)

H.test("the lines from their numbers", function()
    local ns = Load()
    local char = { real = { amount = 32, cap = 165 }, quests = { [FALRIN] = "on" }, standings = { [STORMPIKE] = 6850 } }
    local held = { [WARBEADS] = 11 }
    local function Line(id)
        return ns.PickLine({ id = id, state = "get", progress = ns.PickProgress(id, "Alliance", char, held) }, Name)
    end
    H.eq(Line(FURS), "Howler's Furs: 43 Tarnished Undermine Real to go: 1 per boss in level 55+ dungeons, once a day "
        .. "per boss; Pix Xizzix, Booty Bay")
    H.eq(Line(BEADS), "Beads of Ogre Might: quest Falrin's Vendetta in Dire Maul: 25 Ogre Warbeads, you have 11")
    H.eq(Line(PENDANT), "Stormpike Soldier's Pendant: Honored with the Stormpike Guard, 2,150 reputation to go")
    char.quests[FALRIN] = "off"
    Has(Line(BEADS), "you have 11. You do not have the quest yet")
    -- nothing read yet: everything is to go
    char = {}
    Has(Line(FURS), "75 Tarnished Undermine Real to go")
    Has(Line(PENDANT), "9,000 reputation to go")
    H.eq(Line(BEADS):find("do not have the quest", 1, true), nil, "not known is not said")
end)

H.test("a completed quest, a reached standing and an owned pick are shown as done", function()
    local ns = Load()
    local char = { quests = { [FALRIN] = "done" }, standings = { [STORMPIKE] = 9000 } }
    local plan = ns.MakePlan(Hunter(ns, { Pick(ns, BEADS, 30, char), Pick(ns, PENDANT, 25, char),
        Pick(ns, FURS, 26.3, char, { owned = true }) }))
    H.eq(Entry(plan, BEADS).state, "done")
    Has(ns.PickLine(Entry(plan, BEADS), Name), "quest Falrin's Vendetta in Dire Maul is done")
    H.eq(Entry(plan, PENDANT).progress.ready, true)
    Has(ns.PickLine(Entry(plan, PENDANT), Name),
        "Honored with the Stormpike Guard: reached, you can buy it for about 6g 44s")
    H.eq(plan.beaten[1].pick.id, PENDANT, "a done quest beats nothing")
    H.eq(Entry(plan, FURS).state, "owned")
    H.eq(InPlan(plan, CLOAK), false, "the better cloak is in the bags")
    H.eq(#plan.beaten, 1, "what is owned needs no reason")
end)

-- The client of a hunter: the values by each item's Agility, 32 Reals, the quest with 11 Warbeads, 6,850 Stormpike
local AGILITY = { [FURS] = 26, [CLOAK] = 18, [NECK] = 12, [BEADS] = 24, [PENDANT] = 16 }
local function Client(env)
    env.UnitFactionGroup = function() return "Alliance" end
    env.C_Item = {
        GetItemInfo = function(item)
            local id = type(item) == "number" and item or tonumber(item:match("item:(%d+)"))
            if not AGILITY[id] then return nil end
            return Name(id), "|Hitem:" .. id .. "::|h[" .. Name(id) .. "]|h", 3
        end,
        GetItemStats = function(link)
            return { ITEM_MOD_AGILITY_SHORT = AGILITY[tonumber(link:match("item:(%d+)"))] }
        end,
        RequestLoadItemDataByID = function(id) env.asked[#env.asked + 1] = id end
    }
    env.asked = {}
    env.reals, env.standing, env.quest = 32, 6850, "on"
    env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
        return id == 3469 and { quantity = env.reals, maxQuantity = 165 } or { quantity = 5000, maxQuantity = 25000 }
    end }
    env.C_QuestLog = {
        IsQuestFlaggedCompleted = function(id) return id == FALRIN and env.quest == "done" end,
        IsOnQuest = function(id) return id == FALRIN and env.quest == "on" end
    }
    env.C_Reputation = { GetFactionDataByID = function(id)
        return id == STORMPIKE and { currentStanding = env.standing } or nil
    end }
    env.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
        GetContainerItemID = function(_, slot) return slot == 1 and WARBEADS or nil end,
        GetContainerItemInfo = function() return { stackCount = 11 } end
    }
    env.GetInventoryItemID = function() return nil end
end

-- The game says it does not have what it was asked for
local function FailLoads(env)
    for _ = 1, 4 do
        local asked = env.asked
        env.asked = {}
        for _, id in ipairs(asked) do env.FireEvent("ITEM_DATA_LOAD_RESULT", id, false) end
        env.Advance(2)
    end
end

H.test("read from the game, listed by /fpg plan, left out by /fpg skip, switched by /fpg picks", function()
    local ns, env = Load(nil, nil, Client)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(4)
    FailLoads(env)
    local char = ns.GetCharacter()
    H.eq(char.quests[FALRIN], "on")
    H.eq(char.standings[STORMPIKE], 6850)
    H.eq(char.bags[WARBEADS], 11)
    local function Plan()
        env.printed = {}
        env.SlashCmdList.FPG("plan")
        env.Advance(10)
        return P.Plain(env)
    end
    local text = Plan()
    Has(text, "Also worth getting, not bought with Honor")
    Has(text, "43 Tarnished Undermine Real to go")
    Has(text, "25 Ogre Warbeads, you have 11")
    H.eq(text:find("Stormpike Guard", 1, true) ~= nil, true)
    Has(text, "is better: 43 Reals to go")
    H.eq(ns.PICKS[JULIO] ~= nil and text:find("Don Julio", 1, true), nil, "an item the game does not know is hidden")
    env.SlashCmdList.FPG("skip Howler's Furs")
    env.Advance(10)
    H.eq(char.skip[FURS], true)
    H.eq(Plan():find("is better: 43 Reals to go", 1, true), nil)
    env.SlashCmdList.FPG("pin Howler's Furs")
    env.Advance(10)
    H.eq(char.pin, nil, "a pick is no aim")
    env.SlashCmdList.FPG("picks")
    H.eq(ns.GetDB().includePicks, false)
    H.eq(Plan():find("Also worth getting", 1, true), nil)
end)

H.test("a finished quest is at no moment a pick to get, while the client does not tell it yet", function()
    local seen = {}
    for _, state in ipairs({ "done", "off" }) do
        local ns, env = Load(nil, nil, function(new)
            Client(new)
            new.quest = state
            local Done, from = new.C_QuestLog.IsQuestFlaggedCompleted, new.clock + 6
            new.C_QuestLog.IsQuestFlaggedCompleted = function(id) return new.clock >= from and (id == 1 or Done(id)) end
            new.C_QuestLog.GetAllCompletedQuestIDs = function() return new.clock >= from and { 1 } or {} end
        end)
        env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        seen[state] = {}
        for _ = 1, 40 do
            env.Advance(0.5)
            local plan = ns.GetPlan(true)
            local entry = plan and Entry(plan, BEADS)
            local list = seen[state]
            local now = entry and entry.state or "none"
            if list[#list] ~= now then list[#list + 1] = now end
        end
    end
    H.same(seen.done, { "none", "done" }, "a finished one")
    H.same(seen.off, { "none", "get" }, "an open one, once that is known")
end)

H.test("a standing or Reals gained make the plan again", function()
    local ns, env = Load(nil, nil, Client)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(4)
    FailLoads(env)
    env.standing, env.reals = 9100, 80
    env.FireEvent("UPDATE_FACTION")
    env.Advance(1)
    local plan = ns.GetPlan()
    H.eq(Entry(plan, PENDANT).progress.ready, true)
    H.eq(Entry(plan, FURS).progress.ready, true)
    env.quest = "done"
    env.FireEvent("QUEST_TURNED_IN")
    env.Advance(1)
    H.eq(Entry(ns.GetPlan(), BEADS).state, "done")
end)

H.test("the Reals nearly full are told once, with what to buy", function()
    local ns = Load()
    local char = { real = { amount = 148, cap = 165 } }
    local status = ns.StatusOf(char)
    H.eq(status.real.full, false)
    char.real.amount = 149
    status = ns.StatusOf(char)
    H.eq(status.real.full, true, "from 90% of the cap on")
    local plan = ns.MakePlan(Hunter(ns, { Pick(ns, FURS, 26.3, char) }))
    local session = {}
    local due = ns.DueAlerts(status, plan, P.Settings(ns, { alertAim = false, alertRank = false }), {}, session)
    H.eq(#due, 1)
    H.eq(due[1].kind, "real")
    H.eq(due[1].pick.id, FURS)
    H.eq(#ns.DueAlerts(status, plan, P.Settings(ns, { alertAim = false }), {}, session), 0, "once")
    H.eq(#ns.DueAlerts(status, ns.MakePlan(Hunter(ns, nil)), P.Settings(ns, { alertAim = false }), {}, {}), 0,
        "nothing to buy for them")
    H.eq(#ns.DueAlerts(status, plan, P.Settings(ns, { alertAim = false, alertHonor = false }), {}, {}), 0)
end)

H.test("the window: listed with the Reals, selected, left out by the row's menu and back, off by the option", function()
    local made = {}
    local ns, env = Load(nil, nil, function(new)
        Client(new)
        local create = new.CreateFrame
        new.CreateFrame = function(...)
            made[#made + 1] = create(...)
            return made[#made]
        end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(4)
    FailLoads(env)
    env.SlashCmdList.FPG("")
    -- the list as text, an item's row and the detail side's texts
    local function List()
        local lines, rows = {}, {}
        for _, frame in ipairs(made) do
            if frame.line and frame:IsShown() then
                local line = frame.line
                lines[#lines + 1] = line.header and "# " .. line.header or line.text
                    or frame.name:GetText() .. (frame.gain:GetText() ~= "" and " " .. frame.gain:GetText() or "")
                        .. " | " .. frame.note:GetText()
                if line.id and not rows[line.id] then rows[line.id] = frame end
            end
        end
        return table.concat(lines, "\n"), rows
    end
    local function Detail()
        for _, frame in ipairs(made) do
            if frame.needs and frame.lines then
                local parts = { frame.slot:GetText() }
                for _, line in ipairs(frame.lines) do
                    if line:IsShown() then parts[#parts + 1] = line:GetText() end
                end
                for _, need in ipairs(frame.needs) do
                    if need:IsShown() then
                        parts[#parts + 1] = need.name:GetText() .. " " .. need.bar.text:GetText()
                    end
                end
                if frame.vendor:IsShown() then parts[#parts + 1] = frame.vendor:GetText() end
                return table.concat(parts, "\n")
            end
        end
    end
    local text, rows = List()
    Has(text, "Also worth getting: Howler's Furs and 2 more", "below the aim")
    Has(text, "# Also worth getting: for reputation\nStormpike Soldier's Pendant +16.0 | Neck, Honored with the Stormpike "
        .. "Guard: 2,150 reputation to go")
    Has(text, "# Also worth getting: for Reals (you have 32 of 165)\nHowler's Furs +")
    Has(text, " | Back, 43 Reals to go")
    Has(text, "# Also worth getting: from quests\nBeads of Ogre Might +")
    Has(text, "# Left out")
    Has(text, "Howler's Furs is better: 43 Reals to go")
    rows[FURS].scripts.OnEnter(rows[FURS])
    Has(table.concat(env.tip, "\n"), "Howler's Furs: 43 Tarnished Undermine Real to go")
    rows[FURS].scripts.OnClick(rows[FURS], "LeftButton")
    text = Detail()
    Has(text, "Back, Tarnished Undermine Reals")
    Has(text, "so that left the plan")
    Has(text, "Reals 32 of 75")
    Has(text, "Pix Xizzix")
    -- a pick for a standing (FRV-1256): its vendor in the row and beside it, the price then, the games and the marks
    H.eq(rows[PENDANT].place:GetText(), "Thanthaldis Snowgleam, Alterac Mountains, about 6g 44s")
    rows[PENDANT].scripts.OnClick(rows[PENDANT], "LeftButton")
    text = Detail()
    Has(text, "Neck, Reputation reward")
    Has(text, "How many Alterac Valley games that takes is shown after 3 games of yours")
    Has(text, "Handing in 3 Alterac Valley marks gives 100 reputation too, and so do its quests (Quests tab)")
    Has(text, "Costs about 6g 44s")
    Has(text, "Reputation 6,850 of 9,000")
    Has(text, "Thanthaldis Snowgleam, Alterac Mountains (39.5, 81.8)")
    -- the line below the aim goes to them
    local top
    for _, frame in ipairs(made) do top = frame.line and frame.line.toPicks and frame or top end
    top.scripts.OnEnter(top)
    Has(table.concat(env.tip, "\n"), "Stormpike Soldier's Pendant: 2,150 reputation to go")
    local scrolled
    local tab = env.ForeverPvPGearingFrame.pages[1]
    function tab.scroll:SetVerticalScroll(to) scrolled = to end
    function tab.scroll:GetVerticalScrollRange() return 1000 end
    top.scripts.OnClick(top, "LeftButton")
    H.eq(scrolled, tab.picksAt)
    H.eq(scrolled > 0, true, "below the aim")
    rows[CLOAK].scripts.OnClick(rows[CLOAK], "LeftButton")
    Has(Detail(), "It left the plan: Howler's Furs is better")
    rows[FURS].scripts.OnClick(rows[FURS], "RightButton")
    H.eq(env.menu["Pin as my next aim"], nil, "a pick is no aim")
    env.menu["I will not get this"]()
    env.Advance(2)
    text, rows = List()
    H.eq(text:find("is better: 43 Reals", 1, true), nil, "the Honor cloak is back")
    Has(text:match("# Left out.*"), "Howler's Furs")
    rows[FURS].scripts.OnClick(rows[FURS], "RightButton")
    env.menu["I may get this"]()
    env.Advance(2)
    Has((List()), "is better: 43 Reals to go")
    env.reals = 150
    env.FireEvent("CURRENCY_DISPLAY_UPDATE")
    env.Advance(2)
    Has((List()), "Your Tarnished Undermine Reals are nearly full")
    ns.SetOption("includePicks", false)
    env.Advance(2)
    H.eq((List()):find("Also worth getting", 1, true), nil)
end)

--------------------------------------------------------------------------------
-- The battlegrounds' own vendors (FRV-1256)
--------------------------------------------------------------------------------

local RODRIGO, BAND, QUIVER, POUCH = 21563, 19514, 19319, 19320

local function Other(plan, id)
    for _, entry in ipairs(plan.others) do
        if entry.id == id then return entry end
    end
    return nil
end

-- A hunter who wears the maintainer's two rings
local function Rings(ns, picks, over)
    local state = Hunter(ns, picks, over)
    state.worn[3] = { slot = "finger", item = 272408, value = 35.4 }
    state.worn[4] = { slot = "finger", item = 17713, value = 27 }
    return state
end

H.test("every pick for a battleground's standing has a vendor of the player's faction, with its place", function()
    local ns = Load()
    for _, faction in ipairs({ "Alliance", "Horde" }) do
        for _, key in pairs(ns.BATTLEGROUND_REPUTATION) do
            local vendor, npc = ns.VendorOf(key, faction)
            Truthy(vendor and vendor.faction == faction and ns.VENDORS[npc] == vendor, key .. " " .. faction)
            Has(ns.VendorPlace(vendor), vendor.name .. ", " .. ns.L.PLACES[vendor.place or vendor.map])
            H.eq(vendor.unverified ~= true, npc == 13217 or npc == 15127, vendor.name .. ": seen in the game or not")
        end
    end
    H.eq(ns.VendorOf("real").name, "Pix Xizzix", "no other vendor for Reals")
    for id, pick in pairs(ns.PICKS) do
        Truthy(not pick.effect or (ns.L.PICK_EFFECTS[pick.effect] and ns.L.PICK_WHY[pick.slot]), "the effect of " .. id)
    end
end)

H.test("a ring against the two worn, and why a pick is not listed", function()
    local ns = Load()
    ns.PICKS[RODRIGO].classes = { HUNTER = true }
    NAMES[17713], NAMES[RODRIGO] = "Blackstone Ring", "Don Rodrigo's Band"
    local plan = ns.MakePlan(Rings(ns, { Pick(ns, JULIO, 38), Pick(ns, RODRIGO, 37), Pick(ns, BAND, 22.9),
        Pick(ns, STALWART, 15), Pick(ns, PENDANT, 9) }))
    H.eq(string.format("%.1f", Entry(plan, JULIO).gain), "11.0")
    H.eq(ns.AgainstText(Entry(plan, JULIO), Name), "+11.0 against your Blackstone Ring, +2.6 against your Cutthroat's Signet")
    H.eq(Entry(plan, RODRIGO), nil, "the two bands exclude each other")
    H.eq(ns.PickWhyText(Other(plan, RODRIGO), Name), "you can have only one of it and Don Julio's Band, which is better for you")
    H.eq(ns.PickWhyText(Other(plan, BAND), Name), "4.1 less than your Blackstone Ring")
    H.eq(ns.PickWhyText(Other(plan, STALWART), Name), "no better than your item 1")
    H.eq(ns.PickWhyText(Other(plan, PENDANT), Name), "1.0 less than your item 2")
    -- one band owned: the other one is compared with it
    plan = ns.MakePlan(Rings(ns, { Pick(ns, JULIO, 38, nil, { owned = true }), Pick(ns, RODRIGO, 37) }))
    H.eq(ns.PickWhyText(Other(plan, RODRIGO), Name), "you can have only one of it and Don Julio's Band, which is better for you")
end)

H.test("more than two gains for a slot, a set's bonus and the hands have their own reasons", function()
    local ns = Load()
    local function Why(over)
        local entry = { slot = "finger", value = 5, gain = 0 }
        for key, value in pairs(over) do entry[key] = value end
        entry.why = ns.PickWhy(entry, JULIO)
        return ns.PickWhyText(entry, Name)
    end
    H.eq(Why({ gain = 2.1 }), "+2.1, but Don Julio's Band is better for you")
    H.eq(Why({ breaks = true, rivals = { { item = 1, value = 9 } } }), "it would break a set bonus you wear")
    H.eq(Why({}), "no better than what you hold now")
end)

H.test("the PvP trinket is not what another trinket is compared with", function()
    local ns = Load()
    local state = Hunter(ns, { Pick(ns, ASSISTANT, 4) }, { trinketFirst = true, skip = {} })
    state.worn[3] = { slot = "trinket", item = TRINKET, value = 0 }
    state.worn[4] = { slot = "trinket", item = 5, value = 10 }
    H.eq(ns.PickWhyText(Other(ns.MakePlan(state), ASSISTANT), Name), "6.0 less than your item 5")
end)

H.test("a quiver has no worth: listed for its weapon, and the plan's purchases stay as they are", function()
    local ns = Load()
    local before = ns.MakePlan(Hunter(ns, nil))
    local plan = ns.MakePlan(Hunter(ns, { Pick(ns, QUIVER, 0, nil, { effect = "ranged_speed", unfit = false }),
        Pick(ns, POUCH, 0, nil, { effect = "ranged_speed", unfit = true }), Pick(ns, JULIO, 0.01) }))
    H.eq(#plan.picks, 0)
    H.eq(#plan.steps, #before.steps)
    for i, step in ipairs(plan.steps) do H.same(step.items, before.steps[i].items, "step " .. i) end
    local groups = ns.PickGroups(plan)
    H.eq(#groups, 1, "for reputation")
    H.eq(#groups[1].entries .. " " .. groups[1].entries[1].id, "1 " .. QUIVER, "the one for his weapon")
    H.eq(ns.PickWhyText(Other(plan, POUCH), Name), "it is for guns, not for your weapon")
end)

H.test("the groups: reputation, Reals, quests, each the best gain first; the line below the aim", function()
    local ns = Load()
    local plan = ns.MakePlan(Rings(ns, { Pick(ns, BEADS, 14), Pick(ns, FURS, 26.3), Pick(ns, SIGNET, 36), Pick(ns, PENDANT, 12),
        Pick(ns, JULIO, 38) }, { skip = { [TRINKET] = true, [CLOAK] = true, [NECK] = true } }))
    local text = {}
    for _, group in ipairs(ns.PickGroups(plan)) do
        for _, entry in ipairs(group.entries) do text[#text + 1] = group.source .. " " .. Name(entry.id) end
    end
    H.same(text, { "reputation Don Julio's Band", "reputation Stormpike Soldier's Pendant", "real Howler's Furs",
        "real Cutthroat's Signet", "quest Beads of Ogre Might" })
    local top, tip = ns.PicksTop(plan, Name)
    H.eq(top, "Also worth getting: Howler's Furs and 4 more")
    H.eq(#tip, 7, "a heading, the picks and what a click does")
    H.eq(ns.PicksTop({ picks = {}, others = {} }, Name), nil, "nothing to tell")
    H.eq((ns.PicksTop({ picks = { Entry(plan, JULIO) } }, Name)), "Also worth getting: Don Julio's Band")
end)

H.test("the games to go go by the player's own reputation a game", function()
    local ns = Load()
    local function Ways(have, games)
        return ns.StandingWays({ id = JULIO, progress = ns.PickProgress(JULIO, "Alliance", { standings = { [STORMPIKE] = have } }, {}) },
            "Alliance", games)
    end
    local games = {}
    for i = 1, 2 do games[i] = { battleground = 1, result = "win", reputation = 500 } end
    Has(Ways(10440, games)[1], "is shown after 3 games of yours")
    games[3] = { battleground = 1, result = "loss", reputation = 560 }
    games[4] = { battleground = 1, result = "left", reputation = 10 }
    games[5] = { battleground = 2, result = "win", reputation = 35 }
    games[6] = { battleground = 1, result = "win" }
    H.eq(Ways(10440, games)[1], "About 61 Alterac Valley games, at the 520 reputation a game gives you")
    H.eq(Ways(41900, games)[1], "About 1 Alterac Valley game, at the 520 reputation a game gives you")
    H.same(Ways(42000, games), {}, "reached")
    H.same(ns.StandingWays({ id = FURS, progress = ns.PickProgress(FURS, "Alliance", {}, {}) }, "Alliance", games), {})
end)

H.test("a long faction's name leaves the line before the reputation does", function()
    local ns = Load()
    local notes, places = ns.StandingLines({ id = JULIO, progress = ns.PickProgress(JULIO, "Alliance", {}, {}) }, "Alliance")
    H.same(notes, { "Finger, Exalted with the Stormpike Guard: 42,000 reputation to go",
        "Finger, Exalted with the Stormpike Guard: 42,000 to go", "Finger, Exalted: 42,000 reputation to go" })
    H.same(places, { "Thanthaldis Snowgleam, Alterac Mountains, about 68g", "Thanthaldis Snowgleam, about 68g" })
end)

H.test("a vendor's offer corrects the list: the price at Neutral and the standing its tooltip asks for", function()
    local ns, env = Load(nil, nil, Client)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(4)
    env.standing = 10440
    env.FireEvent("UPDATE_FACTION")
    env.Advance(1)
    env.ITEM_REQ_REPUTATION, env.FACTION_STANDING_LABEL7 = "Requires %s - %s", "Revered"
    env.GetMerchantNumItems = function() return 1 end
    env.GetMerchantItemID = function() return JULIO end
    env.GetMerchantItemLink = function() return nil end
    env.C_MerchantFrame = { GetItemInfo = function()
        return { price = 900000, hasExtendedCost = false, isPurchasable = true }
    end }
    env.C_Item.IsItemDataCachedByID = function() return env.cached end
    env.C_TooltipInfo = { GetMerchantItem = function()
        return { lines = { { leftText = "Don Julio's Band" }, { leftText = "Requires Stormpike Guard - Revered" } } }
    end }
    local _, unread = ns.ReadMerchant()
    H.eq(unread, 1, "its tooltip has not loaded")
    H.eq(ns.GetStore().picks[JULIO].gold, 1000000, "10% off at Honored")
    env.cached = true
    _, unread = ns.ReadMerchant()
    H.eq(unread, 0)
    H.eq(ns.GetStore().picks[JULIO].standing, 7)
    H.eq(next(ns.GetStore().prices), nil, "no price of a reward")
    local progress = ns.PickProgress(JULIO, "Alliance", ns.GetCharacter(), {}, ns.GetStore().picks)
    H.eq(progress.standing .. " " .. progress.left .. " " .. progress.gold, "7 10560 900000")
end)

H.test("a quiver in use counts as owned", function()
    local ns, env = Load(nil, nil, function(new)
        Client(new)
        new.C_Container.ContainerIDToInventoryID = function(bag) return 30 + bag end
        new.GetInventoryItemID = function(_, slot) return slot == 34 and QUIVER or nil end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(4)
    H.eq(ns.GetCharacter().bags[QUIVER], 1)
end)

H.test("the picks not worth it are folded at the end, each with its reason", function()
    local made = {}
    local ns, env = Load(nil, nil, function(new)
        Client(new)
        new.GetInventoryItemID = function(_, slot) return slot == 2 and BEADS or nil end
        local create = new.CreateFrame
        new.CreateFrame = function(...)
            made[#made + 1] = create(...)
            return made[#made]
        end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(4)
    FailLoads(env)
    env.SlashCmdList.FPG("")
    local function Row(what)
        for _, frame in ipairs(made) do
            if frame.line and frame:IsShown() and (frame.line.id == what or frame.line[what]) then return frame end
        end
        return nil
    end
    H.eq(Row(PENDANT), nil, "folded")
    Has(Row("fold").text:GetText(), "+ Other gear not bought with Honor (1)")
    Row("fold").scripts.OnClick(Row("fold"), "LeftButton")
    local row = Row(PENDANT)
    Has(row.note:GetText(), "less than your Beads of Ogre Might")
    row.scripts.OnClick(row, "LeftButton")
    local found
    for _, frame in ipairs(made) do
        if frame.needs and frame.lines then found = frame.lines[1]:GetText() end
    end
    Has(found, "Not worth it for you now: ")
    ns.ToggleWindow()
    ns.ToggleWindow()
    H.eq(Row(PENDANT), nil, "closed with the window")
end)
