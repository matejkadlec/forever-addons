local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's Characters tab (FRV-692): the rows from the saved states of several characters with their
-- warnings (Characters.lua), the plan of a character that is not logged in, made from its saved state alone (ns.PlanOf),
-- whose table it is after a rename (FRV-1089), forgetting one character, then the tab and the read-only plan in the window on a faked client.

local Load, Has = P.Load, P.Has
local WARSONG, ARATHI, ALTERAC = 20558, 20559, 20560
local HOUR, DAY = 3600, 86400
local WEEK = 7 * DAY
local NOW = 1797500000
local RESET = 3 * DAY
local ME, DUSTY, GRUM, OLD = "6842-Elfiehu Ntress", "6842-Dusty Glim", "6901-Grum Ashfist", "6842-Old Timer"

local function Copy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, entry in pairs(value) do copy[key] = Copy(entry) end
    return copy
end

-- Four battlegrounds played to the end, the last one ago hours before NOW
local function Games(ago)
    local games = {}
    for i = 1, 4 do
        local entered = NOW - (ago + (4 - i) * 5) * HOUR
        games[i] = { battleground = 2, result = i % 2 == 0 and "win" or "loss", entered = entered, left = entered + 1200,
            queue = 120, honor = 400, rank = 90, marks = { [WARSONG] = 2 } }
    end
    return games
end

-- A warrior seen two days ago, its Honor and one mark nearly full
local function Dusty(over)
    local char = { class = "WARRIOR", faction = "Alliance", level = 60, time = NOW - 2 * DAY,
        honor = { amount = 22500, cap = 25000 }, rank = { level = 5, points = 1240, needed = 1500, total = 6240, weekLevel = 7,
            weekCap = 7000 },
        bags = { [WARSONG] = 12, [ARATHI] = 20 }, bank = { [ARATHI] = 8 }, worn = { [1] = "|Hitem:1001::::|h[Plain]|h" },
        quests = {}, standings = {}, games = Games(50), dual = true }
    for key, value in pairs(over or {}) do char[key] = value end
    return char
end

-- The game's answers, the same for each character but for its class, faction and name
local function Client(env)
    env.C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return RESET - (env.clock - NOW) end }
    env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
        return id == 1792 and { quantity = 5300, maxQuantity = 25000 } or nil
    end }
    env.C_MajorFactions = {
        GetMajorFactionProgressionInfo = function()
            return { renownLevel = 5, renownReputationEarned = 300, renownLevelThreshold = 1500,
                currentWeekProgressiveMaxLevel = 9 }
        end,
        GetTotalReputationForRenownLevel = function(_, level) return level * 1000 end
    }
    env.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end,
        GetContainerItemID = function() return 6948 end,
        GetContainerItemInfo = function() return { stackCount = 1 } end
    }
    env.GetInventoryItemID = function(_, slot) return slot == 1 and 1001 or nil end
    env.GetInventoryItemLink = function() return "|Hitem:1001::::|h[Plain]|h" end
    env.CanDualWield = function() return true end
    -- [item] = true: the game has not loaded it
    env.unloaded, env.asked = {}, {}
    local function Number(item) return type(item) == "number" and item or tonumber(item:match("item:(%d+)")) end
    env.C_Item = {
        GetItemInfo = function(item)
            local id = Number(item)
            if env.unloaded[id] or env.unloaded.all then return nil end
            return "Item " .. id, "|Hitem:" .. id .. "::::|h[Item " .. id .. "]|h", 3
        end,
        GetItemInfoInstant = function() return 1, "", "", "INVTYPE_WEAPON" end,
        RequestLoadItemDataByID = function(id) env.asked[#env.asked + 1] = id end,
        GetItemStats = function(link)
            local id = Number(link)
            local amount = id < 2000 and 3 or 10 + id % 17
            return { ITEM_MOD_STRENGTH_SHORT = amount, ITEM_MOD_AGILITY_SHORT = id % 11, ITEM_MOD_STAMINA_SHORT = id % 13,
                ITEM_MOD_SPELL_POWER_SHORT = id % 7 }
        end
    }
    env.IsModifiedClick = function() return false end
    local create = env.CreateFrame
    env.made = {}
    env.CreateFrame = function(...)
        local frame = create(...)
        env.made[#env.made + 1] = frame
        return frame
    end
end

-- The login of a character: { first name, surname, class, faction, server, the end of its GUID (one of its own without
-- it) }, the hunter Elfiehu Ntress without one
local function Login(data, who, before, settings)
    local ns, env = Load(settings, data, function(env)
        Client(env)
        if who then
            env.UnitGUID = function(unit) return unit == "player" and "Player-" .. who[5] .. "-" .. (who[6] or who[1]) or nil end
            env.UnitNameUnmodified = function() return who[1], who[2] end
            env.UnitClass = function() return who[3], who[3], 1 end
            env.UnitFactionGroup = function() return who[4] end
        end
        if before then before(env) end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(10)
    env.printed = {}
    return ns, env
end

local function Data(characters)
    return { version = 1, prices = {}, characters = characters }
end

-- What a plan says, to compare two of them
local function Told(plan)
    return { steps = plan.steps, aim = plan.aim, total = plan.total, beaten = #plan.beaten,
        picks = #plan.picks }
end

local function Defaults(ns) return function() return ns.DEFAULTS end end
local function NoPlan() end
local function Name(id) return "Item " .. id end

--------------------------------------------------------------------------------
-- The rows
--------------------------------------------------------------------------------

H.test("a character's key: the server's number and the name with its surname", function()
    local ns = Load()
    H.same({ ns.KeyParts(DUSTY) }, { "6842", "Dusty Glim" })
    H.same({ ns.KeyParts("6842-Anne-Marie Glim") }, { "6842", "Anne-Marie Glim" }, "a hyphen in the name")
    H.eq(ns.KeyParts("no key"), nil)
    H.eq(ns.KeyParts(7), nil)
end)

H.test("the rows of several characters: the played one first, then by when they were seen", function()
    local ns = Load()
    local own = Dusty({ class = "HUNTER", time = NOW - 9 * DAY })
    local characters = { [ME] = own, [DUSTY] = Dusty(), [GRUM] = Dusty({ faction = "Horde", time = NOW - 3 * HOUR }),
        [OLD] = { time = "a text" }, ["6842-Bankie Mule"] = {}, ["6842-Pinned Mule"] = { pin = 272736, guid = "x" }, broken = {}, ["6842-Text"] = "text" }
    local rows = ns.CharacterRows(characters, own, Defaults(ns), NoPlan)
    local names = {}
    for i, row in ipairs(rows) do names[i] = row.name .. " " .. row.server end
    H.same(names, { "Elfiehu Ntress 6842", "Grum Ashfist 6901", "Dusty Glim 6842", "Old Timer 6842" })
    H.eq(rows[1].own, true)
    H.eq(rows[2].own, false)
    H.eq(rows[4].stale, true, "a reading of another format")
    -- the one that is played has its row before the first reading too
    H.eq(#ns.CharacterRows({ [ME] = characters[OLD], [OLD] = {} }, characters[OLD], Defaults(ns), NoPlan), 1)
    local empty = {}
    H.eq(#ns.CharacterRows({ [ME] = empty }, empty, Defaults(ns), NoPlan), 1)
end)

H.test("a character with the AddOn off leaves no row for the others", function()
    local settings = P.Settings(Load())
    settings.characters = { ["Bankie Mule"] = P.Settings(Load(), { enabled = false }) }
    local ns, env = Login(nil, { "Bankie", "Mule", "WARRIOR", "Alliance", "6842" }, nil, settings)
    H.eq(ns.GetDB().enabled, false)
    H.eq(ns.GetStore().characters["6842-Bankie Mule"] ~= nil, true, "its table is there for /fpg pin")
    ns = Login(env.ForeverPvPGearingDB, nil, nil, env.ForeverPvPGearingSettings)
    H.eq(ns.GetDB().enabled, true)
    local rows = ns.CharacterRows(ns.GetStore().characters, ns.GetCharacter(), ns.GetDBOf, ns.PlanOf)
    H.eq(#rows, 1)
    H.eq(rows[1].own, true)
end)

H.test("a row's texts: Honor against its cap, the marks, the rank and when it was seen", function()
    local ns = Load()
    local rows = ns.CharacterRows({ [DUSTY] = Dusty({ honor = { amount = 12300, cap = 25000 } }) }, nil, Defaults(ns), NoPlan)
    local cells = ns.CharacterCells(rows[1], NOW, Name)
    H.eq(cells.honor .. " " .. cells.honorOf, "12,300 of 25,000")
    H.eq(cells.honorFull, false)
    H.eq(#cells.marks, #ns.MARKS, "all four marks")
    H.same(cells.marks[1], { text = 12, full = false }, "Warsong Gulch")
    H.same(cells.marks[2], { text = 28, full = true }, "Arathi Basin, with the bank")
    H.eq(cells.rank .. ": " .. cells.points, "Rank 5: 1,240 of 1,500")
    H.eq(cells.seen, "2 days ago")
    -- ranks not there, no cap told, the highest rank
    local bare = Dusty({ honor = { amount = 40 } })
    bare.rank = nil
    rows = ns.CharacterRows({ [DUSTY] = bare }, nil, Defaults(ns), NoPlan)
    cells = ns.CharacterCells(rows[1], NOW, Name)
    H.eq(cells.honorOf, nil)
    H.eq(cells.rank, "?")
    rows = ns.CharacterRows({ [DUSTY] = Dusty({ rank = { level = 14, points = 0, needed = 0, total = 24750 } }) }, nil,
        Defaults(ns), NoPlan)
    H.eq(ns.CharacterCells(rows[1], NOW, Name).points, "24,750")
end)

H.test("FRV-1101: a row's next reward is the aim's own blue piece while that is bought first", function()
    local ns = Load()
    local row = ns.CharacterRows({ [DUSTY] = Dusty() }, nil, Defaults(ns), NoPlan)[1]
    local blue = { items = { 272713 }, rank = 0, wait = 0, missing = { honor = 7500, marks = { [ARATHI] = 10 } } }
    local seal = { items = { 272771 }, rank = 9, wait = 21, missing = { honor = 1500, marks = {} } }
    row.plan, row.info = { aim = seal, steps = { blue, seal } }, { weights = {}, loading = 0 }
    local cells = ns.CharacterCells(row, NOW, Name)
    H.eq(cells.aim .. ": " .. cells.left, Name(272713) .. ": 7,500 Honor and 10 Arathi Basin marks to go")
end)

H.test("when it was seen", function()
    local ns = Load()
    H.eq(ns.SeenText(NOW - 600, NOW), "under 1 h ago")
    H.eq(ns.SeenText(NOW - 5 * HOUR, NOW), "5 h ago")
    H.eq(ns.SeenText(NOW - DAY, NOW), "1 day ago")
    H.eq(ns.SeenText(NOW - 12 * DAY - HOUR, NOW), "12 days ago")
    H.eq(ns.SeenText(NOW + 60, NOW), "under 1 h ago", "a clock that went back")
    H.eq(ns.SeenText(0, NOW), "?", "never")
end)

H.test("the warnings come from the saved values: Honor at 90% of its cap, a mark at 28", function()
    local ns = Load()
    local function Warnings(over, settings)
        return ns.CharacterWarnings(ns.StatusOf(Dusty(over), settings))
    end
    H.same(Warnings(), { "Honor nearly full: 22,500 of 25,000", "Arathi Basin marks nearly full: 28 of 30" })
    H.same(Warnings({ honor = { amount = 22499, cap = 25000 }, bank = { [ARATHI] = 7 } }), {}, "one below each")
    H.same(Warnings({ bank = {}, bags = { [ALTERAC] = 30 } }), { "Honor nearly full: 22,500 of 25,000",
        "Alterac Valley marks nearly full: 30 of 30" })
    -- the character's own settings decide from when on
    H.same(Warnings({ bank = {} }, P.Settings(ns, { honorWarning = 95, marksWarning = 20 })),
        { "Arathi Basin marks nearly full: 20 of 30" })
end)

H.test("log in to refresh: nothing whole is saved, or it has another format", function()
    local ns = Load()
    H.eq(ns.NeedsLogin(Dusty()), false)
    for _, part in ipairs({ "class", "faction", "time", "honor" }) do
        local char = Dusty()
        char[part] = nil
        H.eq(ns.NeedsLogin(char), true, "without " .. part)
    end
    for part, value in pairs({ honor = 300, rank = 7, bags = "none", games = 4, class = "MONK", time = "today" }) do
        H.eq(ns.NeedsLogin(Dusty({ [part] = value })), true, part .. " in another format")
    end
    H.eq(ns.NeedsLogin(Dusty({ rank = { level = 5 } })), true, "a rank without its points")
    local row = ns.CharacterRows({ [DUSTY] = Dusty({ honor = 300 }) }, nil, Defaults(ns), error)[1]
    local cells = ns.CharacterCells(row, NOW, Name)
    H.eq(cells.left, "Log in to refresh")
    H.eq(cells.honor, nil, "no number of it is shown")
    local tip = ns.CharacterTip(row, cells, "Warrior")
    H.eq(tip[3].warn, true)
    Has(tip[3].text, "Log in on it once")
end)

--------------------------------------------------------------------------------
-- The plan of a character that is not logged in
--------------------------------------------------------------------------------

H.test("the plan from the saved state is the one the character sees itself", function()
    for _, who in ipairs({ { "Dusty", "Glim", "WARRIOR", "Alliance", "6842" }, { "Grum", "Ashfist", "MAGE", "Horde", "6901" },
        { "Lia", "Vale", "ROGUE", "Alliance", "6842" } }) do
        local key = who[5] .. "-" .. who[1] .. " " .. who[2]
        local ns, env = Login(Data({ [key] = { games = Games(5), bank = { [ARATHI] = 8 } } }), who)
        local own, ownInfo = ns.GetPlan(true)
        H.eq(own.aim ~= nil, true, "it has an aim")
        local saved = env.ForeverPvPGearingDB
        H.eq(saved.characters[key].dual, true, "whether it holds two weapons is saved")
        -- the hunter a moment later, on the same saved data
        ns, env = Login(saved)
        env.clock = NOW + 10
        local before = Copy(saved.characters[key])
        local plan, info = ns.PlanOf(key)
        H.same(Told(plan), Told(own), key)
        H.eq(info.state.class, who[3])
        H.eq(info.state.faction, who[4])
        H.eq(info.weekHours, ownInfo.weekHours, "its own hours a week")
        H.same(info.rates, ownInfo.rates, "its own rates")
        H.same(saved.characters[key], before, "only read")
        -- the hunter's own plan is another one, and stays the hunter's
        H.eq(select(2, ns.GetPlan()).state.class, "HUNTER")
        H.eq(ns.PlanOf(ME), ns.GetPlan(), "the played one's plan is its own")
    end
end)

H.test("nothing is written into the saved state, also with a pinned reward it owns by now", function()
    local ns = Login(Data({ [DUSTY] = Dusty() }))
    local char = ns.GetStore().characters[DUSTY]
    local reward = ns.PlanOf(DUSTY).steps[1].items[1]
    char.pin, char.bags[reward] = reward, 1
    ns.PlanChanged()
    local before = Copy(char)
    local plan = ns.PlanOf(DUSTY)
    H.eq(plan.aim.why ~= "pinned", true, "it is no aim any more")
    H.same(char, before)
    -- a pin and a skip it still needs count
    local other = plan.aim.items[1]
    char.pin, char.skip = nil, { [other] = true }
    ns.PlanChanged()
    H.eq(ns.PlanOf(DUSTY).aim.items[1] ~= other, true, "skipped")
    char.pin, char.skip = plan.steps[#plan.steps].items[1], nil
    ns.PlanChanged()
    H.eq(ns.PlanOf(DUSTY).aim.why, "pinned")
end)

H.test("its weights: the profile it chose, else its class's, never a Pawn scale", function()
    local function Pawn(env)
        env.PawnIsReady = function() return true end
        env.PawnGetAllScalesEx = function() return { { Name = "Mine", LocalizedName = "Mine", IsVisible = true } } end
        env.PawnGetItemData = function() return {} end
        env.PawnGetSingleValueFromItem = function() return 777, 777 end
        env.PawnGetItemValue = function() return 9 end
    end
    local ns = Login(Data({ [DUSTY] = Dusty({ weights = { scale = "Its own" } }),
        [GRUM] = Dusty({ weights = { profile = "agility" } }) }), nil, Pawn)
    local _, mine = ns.GetPlan()
    H.eq(mine.weights.scale, "Mine", "the hunter's")
    local _, info = ns.PlanOf(DUSTY)
    H.eq(info.weights.profile, "strength", "a warrior's")
    for _, value in pairs(info.state.values) do H.eq(value == 777, false, "a value of Pawn") end
    local rows = {}
    for _, row in ipairs(ns.CharacterRows(ns.GetStore().characters, ns.GetCharacter(), ns.GetDBOf, ns.PlanOf)) do
        rows[row.key] = ns.CharacterCells(row, NOW, Name)
    end
    H.eq(rows[DUSTY].values, "by built-in weights Melee Strength", "the row says so")
    H.eq(rows[GRUM].values, nil, "its own choice")
    H.eq(rows[ME].values, nil, "the played one's is no substitute")
    H.eq(select(2, ns.PlanOf(GRUM)).weights.profile, "agility")
    -- the hunter's values are still Pawn's
    H.eq(select(2, ns.GetPlan(true)).weights.scale, "Mine")
    for _, value in pairs(select(2, ns.GetPlan()).state.values) do H.eq(value, 777) end
    -- Pawn loaded: also one that chose nothing may use a scale. Without Pawn only one that chose a scale (FRV-1091)
    local function Cells(char, before)
        local own = Login(Data({ [DUSTY] = char }), nil, before)
        for _, row in ipairs(own.CharacterRows(own.GetStore().characters, own.GetCharacter(), own.GetDBOf, own.PlanOf)) do
            if row.key == DUSTY then
                local cells = own.CharacterCells(row, NOW, Name)
                local tip = {}
                for i, line in ipairs(own.CharacterTip(row, cells, "Warrior")) do tip[i] = line.text end
                H.eq(table.concat(tip, "\n"):find("Pawn's scales are known only", 1, true) ~= nil, cells.values ~= nil,
                    "the tooltip says the same")
                return cells.values
            end
        end
    end
    H.eq(Cells(Dusty(), Pawn), "by built-in weights Melee Strength", "with Pawn")
    H.eq(Cells(Dusty({ weights = { scale = "Its own" } })), "by built-in weights Melee Strength", "a scale chosen")
    H.eq(Cells(Dusty()), nil, "no Pawn")
    H.eq(Cells(Dusty({ weights = { profile = "agility" } }), Pawn), nil, "a profile chosen")
end)

H.test("its settings: its own set, else All characters'", function()
    local ns = Load()
    local settings = P.Settings(ns, { trinketFirst = true, includePicks = false })
    settings.characters = { ["Dusty Glim"] = P.Settings(ns, { trinketFirst = false, includePicks = true }) }
    ns = Login(Data({ [DUSTY] = Dusty(), [GRUM] = Dusty() }), nil, nil, settings)
    local _, dusty = ns.PlanOf(DUSTY)
    local _, grum = ns.PlanOf(GRUM)
    H.eq(dusty.state.trinketFirst, false)
    H.eq(dusty.state.picks ~= nil, true)
    H.eq(grum.state.trinketFirst, true)
    H.eq(grum.state.picks, nil)
end)

H.test("a change of a set the played character does not use reaches the other one's plan", function()
    local ns = Load()
    local settings = P.Settings(ns, { trinketFirst = true })
    settings.characters = { ["Dusty Glim"] = P.Settings(ns, { trinketFirst = true }) }
    local env
    ns, env = Login(Data({ [DUSTY] = Dusty(), [GRUM] = Dusty() }), nil, nil, settings)
    env.SlashCmdList.FPG("")
    ns.ViewCharacter(DUSTY)
    local mine, dusty = ns.GetPlan(), ns.PlanOf(DUSTY)
    local trinket = dusty.aim.items[1]
    H.eq(ns.ITEMS[trinket].slot, "trinket")
    -- as the settings page does for "Settings for: Dusty Glim"
    ns.SetOption("trinketFirst", false, "Dusty Glim")
    H.eq(ns.GetPlan(), mine, "the hunter's plan has nothing to do with it")
    local aim = ns.PlanOf(DUSTY).aim.items[1]
    H.eq(aim ~= trinket, true, "hers starts with something else")
    env.Advance(1)
    local first = env.ForeverPvPGearingFrame.pages[1].rows[2]
    H.eq(first.line.id, aim, "the open window shows it")
    -- her own set removed: All characters' counts again
    ns.settings:RemoveSet("Dusty Glim")
    H.eq(ns.PlanOf(DUSTY).aim.items[1], trinket)
    -- and All characters' while the hunter has its own
    ns.settings:CreateSet("Elfiehu Ntress")
    H.eq(ns.PlanOf(GRUM).aim.items[1], trinket)
    ns.SetOption("trinketFirst", false, "*")
    H.eq(ns.PlanOf(GRUM).aim.items[1] ~= trinket, true)
    H.eq(ns.GetPlan(true).aim.items[1], mine.aim.items[1], "the hunter's set stays")
end)

H.test("the open Field of Honor week goes by the running week too", function()
    local ns = Load()
    local quests = {}
    for number, week in ipairs(ns.WEEKLY_QUESTS) do quests[week.quest] = number <= 4 and "done" or "off" end
    local function Quest(from, number) return from.WEEKLY_QUESTS[number].quest end
    local char = Dusty({ time = NOW - 6 * DAY, quests = quests })
    H.eq(ns.OpenWeek(char, 4), nil, "not before its week")
    ns = Login(Data({ [DUSTY] = char, [GRUM] = Dusty({ quests = quests }) }))
    H.eq(select(2, ns.PlanOf(DUSTY)).week.number, 5, "since the reset it is")
    H.eq(select(2, ns.PlanOf(GRUM)).week.number, 5, "whatever its saved cap says")
    H.eq(ns.SeasonWeek(ns.WeekEnd()), 6, "the week the game is in")
    for number = 5, 6 do quests[Quest(ns, number)] = "done" end
    ns = Login(Data({ [DUSTY] = char }))
    H.eq(select(2, ns.PlanOf(DUSTY)).week, nil, "week 7 not before its week")
end)

H.test("the running week's cap counts for a character seen before the last weekly reset", function()
    local ns = Load()
    local rank = { level = 5, points = 240, needed = 1500, total = 5240, weekLevel = 7, weekCap = 7000 }
    local current = { level = 2, total = 2000, weekLevel = 9, weekCap = 9000 }
    local weekEnd = NOW + RESET
    H.eq(ns.RankNow(rank, NOW - 2 * DAY, current, weekEnd), rank, "this week")
    H.same(ns.RankNow(rank, weekEnd - WEEK - 1, current, weekEnd),
        { level = 5, points = 240, needed = 1500, total = 5240, weekLevel = 9, weekCap = 9000 }, "before the reset")
    H.eq(rank.weekLevel, 7, "the saved one stays")
    H.eq(ns.RankNow(rank, 0, nil, weekEnd), rank, "no other rank to go by")
    H.eq(ns.RankNow(rank, 0, current, nil), rank, "the reset not told")
    H.eq(ns.RankNow(nil, 0, current, weekEnd), nil)
    -- in its plan: it was at the old cap, which no longer holds it
    ns = Login(Data({ [DUSTY] = Dusty({ time = NOW - 6 * DAY,
        rank = { level = 7, points = 0, needed = 1500, total = 7000, weekLevel = 7, weekCap = 7000 } }) }))
    local _, info = ns.PlanOf(DUSTY)
    H.eq(info.state.rank.weekLevel, 9)
    H.eq(info.pace ~= nil, true, "it has Rank Points to earn again")
end)

H.test("its pace and hours a week are those of when it was seen last", function()
    local weeks = {}
    for ago = 5, 8 do weeks[NOW + RESET - ago * WEEK] = { start = (8 - ago) * 1000, last = (9 - ago) * 1000 } end
    local games = Games(4 * 7 * 24 + 24)
    local char = Dusty({ weeks = weeks, games = games, time = NOW - 4 * WEEK })
    local ns = Login(Data({ [DUSTY] = char }))
    H.eq((ns.CharacterPace(char, char.time)), 1000, "the weeks it was played")
    H.eq((ns.CharacterPace(char)), 0, "since then nothing")
    local _, info = ns.PlanOf(DUSTY)
    H.eq(info.weekHours, (ns.WeekHours(games, char.time)))
    H.eq((ns.CharacterPace(ns.GetCharacter(), ns.Now())), (ns.CharacterPace(ns.GetCharacter())), "the played one's as before")
end)

H.test("two weapons: as saved, else as its class can", function()
    local ns = Load()
    H.eq(ns.HoldsTwoWeapons({ class = "WARRIOR", dual = false }), false, "not learned yet")
    H.eq(ns.HoldsTwoWeapons({ class = "SHAMAN", dual = true }), true)
    H.eq(ns.HoldsTwoWeapons({ class = "ROGUE" }), true, "saved by an older version")
    H.eq(ns.HoldsTwoWeapons({ class = "MAGE" }), false)
end)

H.test("a plan is kept until something of it changes; the played one's readings are no such change", function()
    local ns, env = Login(Data({ [DUSTY] = Dusty() }))
    local plan = ns.PlanOf(DUSTY)
    H.eq(ns.PlanOf(DUSTY), plan, "kept")
    ns.PlanChanged(true)
    H.eq(ns.PlanOf(DUSTY), plan, "a change of the hunter's")
    ns.PlanChanged()
    local new = ns.PlanOf(DUSTY)
    H.eq(new ~= plan, true, "a setting or a price")
    env.clock = env.clock + 601
    H.eq(ns.PlanOf(DUSTY) ~= new, true, "after ten minutes")
    -- an item that loads makes only a plan again that misses a value
    plan = ns.PlanOf(DUSTY)
    env.unloaded[500], env.unloaded[501] = true, true
    ns.GetStore().characters[GRUM] = Dusty({ worn = { [1] = "|Hitem:500::::|h[Late]|h", [5] = "|Hitem:501::::|h[Late]|h" } })
    local missing = ns.PlanOf(GRUM)
    H.eq(select(2, ns.PlanOf(GRUM)).loading > 0, true)
    env.unloaded[500] = nil
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 500, true)
    H.eq(ns.PlanOf(DUSTY), plan, "it had every value")
    H.eq(ns.PlanOf(GRUM) ~= missing, true, "it waited for one")
    H.eq(ns.PlanOf("6842-Nobody"), nil)
    H.eq(ns.PlanOf(OLD), nil)
end)

--------------------------------------------------------------------------------
-- Whose table it is (FRV-1089)
--------------------------------------------------------------------------------

local GUID, OTHER_GUID, NEW = "Player-6842-0B57A1", "Player-6842-0AAAAA", "6842-Elfie Renamed"
local HUNTER_SHOULDERS = 272736 -- Premier Chainmail Pauldrons: Alliance, hunters only

-- What a hunter has saved that no login brings back
local function Hunter(over)
    local char = Dusty({ class = "HUNTER", pin = HUNTER_SHOULDERS, weights = { profile = "melee" }, skip = { [272842] = true },
        recipes = { [10487] = true }, turnIns = { [96919] = { time = NOW - DAY, rank = 100 } } })
    for key, value in pairs(over or {}) do char[key] = value end
    return char
end

local function Names(ns)
    local names = {}
    for i, row in ipairs(ns.CharacterRows(ns.GetStore().characters, ns.GetCharacter(), ns.GetDBOf, ns.PlanOf)) do
        names[i] = row.name
    end
    return names
end

H.test("a renamed character keeps everything saved of it, under its new name", function()
    local renamed = { "Elfie", "Renamed", "HUNTER", "Alliance", "6842", "0B57A1" }
    -- by the GUID in its table, and for one saved before by the name the shared settings code knew it by
    for case, guid in pairs({ ["by its GUID"] = GUID, ["by its former name"] = false }) do
        local mine, dusty = Hunter({ guid = guid or nil }), Dusty()
        local ns = Login(Data({ [ME] = mine, [DUSTY] = dusty }), renamed, function(env)
            if not guid then
                env.JimsForeverAddOnsDB = { characters = { ["Elfiehu Ntress"] = { guid = GUID, class = "HUNTER", seen = 1 } } }
            end
        end)
        local char, characters = ns.GetCharacter(), ns.GetStore().characters
        H.eq(char, mine, case .. ": the same table")
        H.eq(characters[NEW], mine, case .. ": under the new key")
        H.eq(characters[ME], nil, case .. ": the old key is gone")
        H.eq(char.guid, GUID, case)
        H.eq(#char.games, 4, case .. ": its battlegrounds")
        H.eq(char.pin, HUNTER_SHOULDERS, case .. ": its pin")
        H.same(char.weights, { profile = "melee" }, case)
        H.eq(char.recipes[10487], true, case)
        H.eq(char.turnIns[96919].rank, 100, case)
        H.eq(characters[DUSTY], dusty, case .. ": another one stays")
        H.eq(dusty.guid, nil, case)
        H.same(Names(ns), { "Elfie Renamed", "Dusty Glim" }, case .. ": one row of it")
    end
end)

H.test("a table that may be another character's is not moved", function()
    local renamed = { "Elfie", "Renamed", "HUNTER", "Alliance", "6842", "0B57A1" }
    -- no GUID saved and no former name known
    local mine = Hunter()
    local ns = Login(Data({ [ME] = mine }), renamed)
    H.eq(ns.GetStore().characters[ME], mine, "nothing says whose it is")
    H.eq(ns.GetCharacter().games, nil)
    -- a former name another character has now
    ns = Login(Data({ [ME] = mine }), renamed, function(env)
        env.JimsForeverAddOnsDB = { characters = { ["Elfie Renamed"] = { guid = GUID, seen = 1, former = { ["Elfiehu Ntress"] = true } },
            ["Elfiehu Ntress"] = { guid = OTHER_GUID, seen = 2 } } }
    end)
    H.eq(ns.GetStore().characters[ME], mine, "the one that has the name now")
    -- a former name whose table is tied to another GUID
    mine.guid = OTHER_GUID
    ns = Login(Data({ [ME] = mine }), renamed, function(env)
        env.JimsForeverAddOnsDB = { characters = { ["Elfiehu Ntress"] = { guid = GUID, seen = 1 } } }
    end)
    H.eq(ns.GetStore().characters[ME], mine, "tied to another one")
    -- what is saved under the new name already is not replaced
    local now = Hunter({ pin = 7 })
    local store = Data({ [ME] = Hunter({ guid = GUID }), [NEW] = now })
    H.eq(ns.ClaimCharacter(store, NEW, GUID, {}), now)
    H.eq(store.characters[ME] ~= nil, true)
end)

H.test("made again under a deleted one's name: it starts empty", function()
    local old = Hunter({ guid = OTHER_GUID, weights = { profile = "ranged" } })
    local ns = Login(Data({ [ME] = old }), { "Elfiehu", "Ntress", "MAGE", "Alliance", "6842", "0B57A1" })
    local char, plan = ns.GetCharacter(), ns.GetPlan(true)
    H.eq(char ~= old, true)
    H.eq(char.class, "MAGE")
    H.eq(char.guid, GUID)
    H.eq(ns.IsForClass(plan.aim.items[1], "MAGE", "Alliance"), true, "an aim a mage can use")
    H.eq(ns.CurrentWeights().profile, ns.CLASS_WEIGHTS.MAGE)
    H.eq(#(char.games or {}), 0)
    H.eq(next(char.recipes or {}), nil)
    H.same(Names(ns), { "Elfiehu Ntress" }, "no row of the old one")
end)

H.test("a name taken over from a character that was renamed: it gets its own back at its next login", function()
    local old = Hunter({ guid = OTHER_GUID })
    local ns, env = Login(Data({ [ME] = old }))
    H.eq(ns.GetStore().replaced[OTHER_GUID], old, "kept aside")
    local mine = ns.GetCharacter()
    ns = Login(env.ForeverPvPGearingDB, { "Elfie", "Renamed", "HUNTER", "Alliance", "6842", "0AAAAA" })
    H.eq(ns.GetCharacter(), old, "its own")
    H.eq(ns.GetStore().characters[ME], mine, "the other one's stays")
    H.eq(ns.GetStore().replaced[OTHER_GUID], nil)
    -- two that swapped their names
    local a, b = Hunter({ guid = GUID }), Hunter({ guid = OTHER_GUID })
    local store = Data({ [ME] = a, [NEW] = b })
    H.eq(ns.ClaimCharacter(store, NEW, GUID, {}), a)
    H.eq(ns.ClaimCharacter(store, ME, OTHER_GUID, {}), b)
    H.same(store.characters, { [NEW] = a, [ME] = b })
    -- one with nothing saved is not kept
    store = Data({ [ME] = { guid = OTHER_GUID } })
    H.same(ns.ClaimCharacter(store, ME, GUID, {}), { guid = GUID })
    H.eq(store.replaced, nil)
end)

H.test("a pinned reward of the other faction or of another class is no aim", function()
    local ns = Login(Data({ [ME] = Hunter({ guid = GUID }) }), { "Elfiehu", "Ntress", "HUNTER", "Horde", "6842", "0B57A1" })
    local char, plan = ns.GetCharacter(), ns.GetPlan(true)
    H.eq(char.faction, "Horde")
    H.eq(ns.IsForClass(plan.aim.items[1], "HUNTER", "Horde"), true)
    H.eq(plan.aim.why ~= "pinned", true)
    H.eq(char.pin, nil, "cleared")
    -- in the plan of another character: no aim either, but only read
    ns = Login(Data({ [DUSTY] = Dusty({ pin = HUNTER_SHOULDERS }) }))
    H.eq(ns.PlanOf(DUSTY).aim.why ~= "pinned", true)
    H.eq(ns.GetStore().characters[DUSTY].pin, HUNTER_SHOULDERS)
    -- its own class and faction: it stays
    ns = Login(Data({ [ME] = Hunter({ guid = GUID }) }))
    H.eq(ns.GetPlan(true).aim.why, "pinned")
    H.eq(ns.GetCharacter().pin, HUNTER_SHOULDERS)
end)

--------------------------------------------------------------------------------
-- Forgetting one
--------------------------------------------------------------------------------

H.test("forget this character: only that one, never the one that is played", function()
    local ns = Load()
    local own, grum = Dusty(), Dusty()
    local characters = { [ME] = own, [DUSTY] = Dusty(), [GRUM] = grum }
    H.eq(ns.ForgetCharacter(characters, DUSTY, own), true)
    H.same(characters, { [ME] = own, [GRUM] = grum })
    H.eq(characters[GRUM], grum, "untouched")
    H.eq(ns.ForgetCharacter(characters, DUSTY, own), false, "gone already")
    H.eq(ns.ForgetCharacter(characters, ME, own), false, "the played one")
    H.eq(characters[ME], own)
end)

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------

local function OpenTab(env, index)
    env["ForeverPvPGearingFrameTab" .. index].scripts.OnClick()
end

-- The tab's rows that are shown
local function CharacterRows(env)
    local rows = {}
    for _, row in ipairs(env.ForeverPvPGearingFrame.pages[4].rows) do
        if row:IsShown() then rows[#rows + 1] = row end
    end
    return rows
end

local function RowOf(env, name)
    for _, row in ipairs(CharacterRows(env)) do
        if row.entry.name == name then return row end
    end
    error("no row of " .. name, 2)
end

-- The Plan tab's list as text
local function PlanLines(env)
    local lines = {}
    for _, row in ipairs(env.ForeverPvPGearingFrame.pages[1].rows) do
        if row:IsShown() then
            lines[#lines + 1] = row.line.id and row.name:GetText() or row.line.header or row.text:GetText()
        end
    end
    return lines
end

local function Opened(characters, before, settings)
    local ns, env = Login(Data(characters), nil, before, settings)
    env.SlashCmdList.FPG("")
    OpenTab(env, 4)
    return ns, env
end

H.test("the tab: a row per character, its tooltip with the warnings", function()
    local ns, env = Opened({ [DUSTY] = Dusty(), [GRUM] = Dusty({ faction = "Horde", time = NOW - 9 * DAY }), [OLD] = { time = "a text" } })
    H.eq(env.ForeverPvPGearingFrameTab4:GetText(), "Characters")
    H.eq(env.ForeverPvPGearingFrame.selectedTab, 4)
    H.eq(#CharacterRows(env), 4)
    local mine, row = CharacterRows(env)[1], RowOf(env, "Dusty Glim")
    H.eq(mine.name:GetText(), "Elfiehu Ntress")
    H.eq(mine.seen:GetText(), "playing now")
    H.eq(mine.honor:GetText(), "5,300")
    H.eq(row.who:GetText(), "Warrior, Alliance")
    H.eq(row.server:GetText(), "Server 6842")
    H.eq(row.honor:GetText(), "22,500")
    H.eq(row.marks[2]:GetText(), 28)
    H.eq(row.rank:GetText(), "Rank 5")
    local plan = ns.PlanOf(DUSTY)
    H.eq(row.aim:GetText(), ns.ItemsText(plan.aim, ns.ItemName))
    H.eq(row.left:GetText(), "you can buy it now")
    H.eq(row.values:GetText(), "", "its own plan is the same without Pawn")
    row.scripts.OnEnter(row)
    local tip = table.concat(env.tip, "\n")
    Has(tip, "Dusty Glim\nLevel 60 Warrior, Alliance\nLast seen: 2 days ago\nHonor nearly full: 22,500 of 25,000\n"
        .. "Arathi Basin marks nearly full: 28 of 30\n")
    H.eq(tip:find("Pawn", 1, true), nil)
    H.eq(RowOf(env, "Old Timer").left:GetText(), "Log in to refresh")
    H.eq(RowOf(env, "Old Timer").honor:GetText(), "")
    -- the status bar is the played one's
    H.eq(env.ForeverPvPGearingFrame.status.honor.text:GetText(), "Honor 5,300 of 25,000")
end)

H.test("the tab: what is missing for the next reward, not how many games that takes", function()
    local _, env = Opened({ [DUSTY] = Dusty({ honor = { amount = 1000, cap = 25000 } }) })
    local row = RowOf(env, "Dusty Glim")
    H.eq(row.left:GetText(), "4,250 Honor to go")
    row.scripts.OnEnter(row)
    Has(table.concat(env.tip, "\n"), ": 4,250 Honor to go")
end)

H.test("a click shows its plan read only, the button goes back", function()
    local ns, env = Opened({ [DUSTY] = Dusty(), [OLD] = { time = "a text" } })
    local frame, before = env.ForeverPvPGearingFrame, Copy(ns.GetStore().characters[DUSTY])
    local stale = RowOf(env, "Old Timer")
    stale.scripts.OnClick(stale, "LeftButton")
    H.eq(frame.selectedTab, 4, "there is no plan of it")
    local row = RowOf(env, "Dusty Glim")
    row.scripts.OnClick(row, "LeftButton")
    H.eq(frame.selectedTab, 1, "on the Plan tab")
    local page = frame.pages[1]
    H.eq(page.other:IsShown(), true)
    H.eq(page.other.text:GetText(), "You are looking at Dusty Glim, last seen 2 days ago")
    H.eq(frame.status.honor.text:GetText(), "Honor 22,500 of 25,000", "its numbers")
    H.eq(frame.status.rank.text:GetText(), "Rank 5: 1,240 of 1,500 Rank Points")
    local lines = PlanLines(env)
    H.eq(lines[1], "Your aim")
    H.eq(lines[2], ns.ItemName(ns.PlanOf(DUSTY).aim.items[1]))
    -- nothing of it can be changed or walked to from here
    env.menu = nil
    for _, line in ipairs(page.rows) do
        if line:IsShown() then
            H.eq(line.line.way, nil, "no way")
            line.scripts.OnClick(line, "RightButton")
        end
    end
    H.eq(env.menu, nil, "no menu to pin or skip")
    H.eq(page.detail.vendor:IsShown(), true, "who sells it")
    H.eq(page.detail.way:IsShown(), false)
    H.eq(page.detail.enchants:IsShown(), false)
    H.eq(page.hint:GetText(), "Shift+click: link in chat. Ctrl+click: Dressing Room")
    H.same(ns.GetStore().characters[DUSTY], before)
    -- the other tabs stay with the character that is played
    OpenTab(env, 2)
    H.eq(frame.status.honor.text:GetText(), "Honor 5,300 of 25,000")
    OpenTab(env, 1)
    H.eq(page.other:IsShown(), true, "still looking at it")
    env.ForeverPvPGearingFrameBack.scripts.OnClick()
    H.eq(page.other:IsShown(), false)
    H.eq(frame.status.honor.text:GetText(), "Honor 5,300 of 25,000")
    H.eq(PlanLines(env)[2], ns.ItemName(ns.GetPlan().aim.items[1]))
    H.eq(page.detail.way:IsShown(), true)
    Has(page.hint:GetText(), "Right-click: pin or skip")
    -- closing the window goes back too
    ns.ViewCharacter(DUSTY)
    H.eq(page.other:IsShown(), true)
    env.SlashCmdList.FPG("")
    env.SlashCmdList.FPG("")
    H.eq(page.other:IsShown(), false)
    -- a click on the played one is its own plan
    OpenTab(env, 4)
    row = RowOf(env, "Elfiehu Ntress")
    row.scripts.OnClick(row, "LeftButton")
    H.eq(frame.selectedTab, 1)
    H.eq(page.other:IsShown(), false)
end)

H.test("a task of another character has its tooltip, but no way", function()
    local _, env = Opened({ [DUSTY] = Dusty({ bags = { [ALTERAC] = 30 }, bank = {} }) })
    local row = RowOf(env, "Dusty Glim")
    row.scripts.OnClick(row, "LeftButton")
    local found
    for _, line in ipairs(env.ForeverPvPGearingFrame.pages[1].rows) do
        if line:IsShown() and line.line.tip and line.text:GetText():find("marks", 1, true) then found = line end
    end
    Has(found.text:GetText(), "Alterac Valley marks")
    found.scripts.OnEnter(found)
    H.eq(#env.tip > 0, true)
    H.eq(table.concat(env.tip, "\n"):find("show the way", 1, true), nil)
end)

H.test("the row's menu forgets a character after a question", function()
    local ns, env = Opened({ [DUSTY] = Dusty(), [GRUM] = Dusty() })
    local page, characters = env.ForeverPvPGearingFrame.pages[4], ns.GetStore().characters
    local function Ask(name)
        local row = RowOf(env, name)
        env.menu = nil
        row.scripts.OnClick(row, "RightButton")
        env.menu["Forget this character"]()
    end
    local mine = RowOf(env, "Elfiehu Ntress")
    mine.scripts.OnClick(mine, "RightButton")
    H.eq(env.menu["Forget this character"], nil, "not the played one")
    H.eq(env.menu["Show the plan"] ~= nil, true)
    Ask("Dusty Glim")
    H.eq(page.confirm:IsShown(), true, "it asks")
    H.eq(page.hint:IsShown(), false)
    H.eq(page.confirm.text:GetText(),
        "Forget Dusty Glim? What is saved of it and its 4 recorded battlegrounds are deleted. This cannot be undone")
    page.confirm.keep.scripts.OnClick()
    H.eq(page.confirm:IsShown(), false)
    H.eq(characters[DUSTY] ~= nil, true, "kept")
    Ask("Dusty Glim")
    OpenTab(env, 1)
    OpenTab(env, 4)
    H.eq(page.confirm:IsShown(), false, "another tab ends the question")
    Ask("Dusty Glim")
    page.confirm.delete.scripts.OnClick()
    H.eq(characters[DUSTY], nil)
    H.eq(characters[GRUM] ~= nil and characters[ME] ~= nil, true, "only that one")
    H.eq(#CharacterRows(env), 2)
    Has(P.Plain(env), "Forgotten: Dusty Glim")
    -- gone from the saved data, so gone after a /reload
    local _, again = Opened(env.ForeverPvPGearingDB.characters)
    H.eq(#CharacterRows(again), 2)
end)

H.test("a plan that is looked at goes away with its character", function()
    local ns, env = Opened({ [DUSTY] = Dusty() })
    ns.ViewCharacter(DUSTY)
    H.eq(env.ForeverPvPGearingFrame.pages[1].other:IsShown(), true)
    ns.GetStore().characters[DUSTY] = nil
    ns.RefreshWindow()
    H.eq(env.ForeverPvPGearingFrame.pages[1].other:IsShown(), false)
    H.eq(env.ForeverPvPGearingFrame.status.honor.text:GetText(), "Honor 5,300 of 25,000")
end)

H.test("its items are asked for, and the row is filled when they are there", function()
    -- without the PvP trinket, which needs no value to be the aim
    local ns, env = Opened({ [DUSTY] = Dusty() }, function(env) env.unloaded.all = true end,
        P.Settings(Load(), { trinketFirst = false }))
    H.eq(RowOf(env, "Dusty Glim").left:GetText(), "Items are still loading")
    H.eq(#env.asked > 0, true)
    env.unloaded = {}
    for _, item in ipairs(env.asked) do env.FireEvent("ITEM_DATA_LOAD_RESULT", item, true) end
    env.Advance(3)
    H.eq(select(2, ns.PlanOf(DUSTY)).loading, 0)
    H.eq(RowOf(env, "Dusty Glim").aim:GetText(), ns.ItemsText(ns.PlanOf(DUSTY).aim, ns.ItemName))
end)
