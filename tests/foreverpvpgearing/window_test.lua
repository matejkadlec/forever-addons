local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's window (FRV-681, Window.lua) on a faked client: opened and closed, what its status bar, list and
-- detail say, the row menu and the modified clicks, its notes in place of a plan, and that it follows the plan.

local Load, Has = P.Load, P.Has
local WARSONG, ARATHI = 20558, 20559
local FEET, HANDS, HANDS_EPIC, TRINKET = 272713, 272715, 272772, 274445
local NAMES = { [FEET] = "Premier Chainmail Boots", [HANDS] = "Premier Chainmail Gauntlets",
    [TRINKET] = "Insignia of the Alliance" }

local function Client(env)
    env.honor, env.bags, env.texts = 5300, { { 6948, 1 }, { WARSONG, 12 }, { ARATHI, 28 } }, {}
    env.level = 5
    env.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and 5 or 0 end,
        GetContainerItemID = function(_, slot) return env.bags[slot] and env.bags[slot][1] end,
        GetContainerItemInfo = function(_, slot) return { stackCount = env.bags[slot][2] } end
    }
    env.GetInventoryItemID = function() return nil end
    env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
        return id == 1792 and { quantity = env.honor, maxQuantity = 25000 } or nil
    end }
    env.C_MajorFactions = {
        GetMajorFactionProgressionInfo = function()
            return env.level and { renownLevel = env.level, renownReputationEarned = 300, renownLevelThreshold = 1500,
                currentWeekProgressiveMaxLevel = 12 } or nil
        end,
        GetTotalReputationForRenownLevel = function(_, level) return level * 1000 end
    }
    env.C_Item = {
        GetItemInfo = function(id)
            id = type(id) == "number" and id or tonumber(id:match("item:(%d+)"))
            return NAMES[id] or "Item " .. id, "|Hitem:" .. id .. "::::|h[" .. (NAMES[id] or id) .. "]|h", 3
        end,
        GetItemStats = function(link)
            return link:find("27271[35]") and { ITEM_MOD_AGILITY_SHORT = 30 } or { ITEM_MOD_AGILITY_SHORT = 5 }
        end,
        GetItemSetInfo = function() return "Champion's Pursuit" end
    }
    env.clicked = {}
    env.HandleModifiedItemClick = function(link) env.clicked[#env.clicked + 1] = link end
    env.IsModifiedClick = function() return env.held == true end
    -- every font string and frame made, so a test can read what the window shows
    local create = env.CreateFrame
    env.made = {}
    env.CreateFrame = function(...)
        local frame = create(...)
        env.made[#env.made + 1] = frame
        return frame
    end
end

local function Started(settings, before)
    local ns, env = Load(settings, nil, function(new)
        Client(new)
        if before then before(new) end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(10)
    env.printed = {}
    return ns, env
end

-- The list's rows as text, top to bottom: "# header", "a text" or "1. name | note"
local function Rows(env)
    local lines = {}
    for _, frame in ipairs(env.made) do
        if frame.line and frame:IsShown() then
            local text = "# " .. frame.header:GetText()
            if frame.line.id then
                text = frame.number:GetText() .. frame.name:GetText() .. " | " .. frame.note:GetText()
            elseif frame.line.text then
                text = frame.text:GetText()
            end
            lines[#lines + 1] = text
        end
    end
    return lines
end

-- The first row of an item
local function Row(env, id)
    for _, frame in ipairs(env.made) do
        if frame.line and frame:IsShown() and frame.line.id == id then return frame end
    end
    error("no row of item " .. id, 2)
end

local function Click(env, id, button)
    local row = Row(env, id)
    row.scripts.OnClick(row, button or "LeftButton")
end

-- The detail side's texts and bars that are shown, as one text
local function Detail(env)
    local parts = {}
    for _, frame in ipairs(env.made) do
        if frame.needs and frame.lines then
            parts = { frame.name:GetText(), frame.slot:GetText() }
            for _, line in ipairs(frame.lines) do
                if line:IsShown() then parts[#parts + 1] = line:GetText() end
            end
            for _, text in ipairs({ frame.group, frame.oneByOne }) do
                if text:IsShown() then parts[#parts + 1] = text:GetText() end
            end
            for _, need in ipairs(frame.needs) do
                if need:IsShown() then parts[#parts + 1] = need.name:GetText() .. " " .. need.bar.text:GetText() end
            end
            if frame.vendor:IsShown() then parts[#parts + 1] = frame.vendor:GetText() end
        end
    end
    return table.concat(parts, "\n")
end

H.test("opened and closed by /fpg and the key binding, its place saved", function()
    local ns, env = Started()
    H.eq(env.ForeverPvPGearingFrame, nil, "made when it is opened")
    env.SlashCmdList.FPG("")
    local frame = env.ForeverPvPGearingFrame
    H.eq(frame:IsShown(), true, "/fpg")
    H.same(env.UISpecialFrames, { "ForeverPvPGearingFrame" }, "Escape closes it")
    env.ForeverPvPGearing_ToggleWindow()
    H.eq(frame:IsShown(), false, "the key binding")
    function frame:GetPoint() return "TOP", nil, "CENTER", 12, -34 end
    frame.scripts.OnDragStop(frame)
    H.same(env.ForeverPvPGearingDB.window, { point = "TOP", relPoint = "CENTER", x = 12, y = -34 }, "dragged")
    ns.ShowWindow()
    ns.ShowWindow()
    H.eq(frame:IsShown(), true, "the menu's entry only opens it")
    H.eq(env.BINDING_NAME_FOREVERPVPGEARING_TOGGLE, "Open or close Forever PvP Gearing", "the binding's name")
end)

H.test("the status bar: Honor, rank and marks, orange near their limits", function()
    local _, env = Started(nil, function(env) env.honor, env.UnitLevel = 22500, function() return 60 end end)
    env.SlashCmdList.FPG("")
    local status = env.ForeverPvPGearingFrame.status
    H.eq(status.honor.text:GetText(), "Honor 22,500 of 25,000")
    H.eq(status.rank.text:GetText(), "Rank 5: 300 of 1,500 Rank Points")
    H.eq(status.marks[1].text:GetText(), "Warsong Gulch: 12 of 30")
    H.eq(status.marks[2].text:GetText(), "Arathi Basin: 28 of 30")
    status.marks[2].scripts.OnEnter(status.marks[2])
    H.same(env.tip, { "Nearly full: you cannot carry more than 30. Now: hand in 12 Arathi Basin marks for 400 Honor at "
        .. "Alliance Brigadier General (Stormwind)" }, "why it is orange")
    env.tip = {}
    status.marks[1].scripts.OnEnter(status.marks[1])
    H.same(env.tip, {}, "nothing to say")
    -- ranks not there
    _, env = Started(nil, function(env) env.level = nil end)
    env.SlashCmdList.FPG("")
    H.eq(env.ForeverPvPGearingFrame.status.rank.text:GetText(), "Rank not available now")
end)

H.test("the list: the aim with its line, the next steps, what is owned", function()
    local _, env = Started(nil, function(env)
        env.bags[4], env.UnitLevel = { HANDS_EPIC, 1 }, function() return 60 end
    end)
    env.SlashCmdList.FPG("")
    local rows = Rows(env)
    H.eq(rows[1], "# Your aim")
    H.eq(rows[2], "Insignia of the Alliance | Trinket, Rank 2, 5,250 Honor + 1g 50s")
    H.eq(rows[3], "Insignia of the Alliance: you can buy it now: Master Sergeant Biggins, Champion's Hall, Stormwind "
        .. "(75.2, 67.3)")
    -- FRV-690, FRV-1254: 28 marks, which the games until a later step bring back
    H.eq(rows[4]:match("^Also worth getting: .+ and %d+ more$") ~= nil, true, "the picks, told below the aim (FRV-1256)")
    H.eq(rows[5], "Now: hand in 27 Arathi Basin marks for 900 Honor at Alliance Brigadier General (Stormwind). Do it before "
        .. "more are lost")
    H.eq(rows[6], "Now: hand in 12 Warsong Gulch marks for 400 Honor at Alliance Brigadier General (Stormwind)")
    H.eq(rows[7], "# Next")
    H.eq(rows[8]:match("^%d+%."), "2.", "numbered as /fpg plan does")
    H.same({ rows[#rows - 1], rows[#rows] }, { "# Done", "Item 272772 | Hands" }, "owned")
    Row(env, TRINKET).scripts.OnEnter(Row(env, TRINKET))
    H.same(env.tip, { "item 274445", " ", "Why now: the PvP trinket comes first" }, "its reason")
end)

H.test("the selected step: the aim until another row is clicked", function()
    local _, env = Started()
    env.SlashCmdList.FPG("")
    local text = Detail(env)
    Has(text, "Insignia of the Alliance\nTrinket, Blue\n")
    Has(text, "points to your gear (built-in weights Ranged physical)")
    Has(text, "Honor 5,300 of 5,250\nRank 5 of 2\nSold by Master Sergeant Biggins, Champion's Hall, Stormwind (75.2, 67.3)")
    Click(env, FEET)
    text = Detail(env)
    Has(text, "Premier Chainmail Boots\nFeet, Blue\nPiece 1 of 6 of Champion's Pursuit\nCompletes the bonus for 2 pieces\n")
    Has(text, "It comes after the purchases above it in the list: about 12.5 hours from now")
    Has(text, "Warsong Gulch marks 12 of 10")
    Has(text, "Darkspear Islands marks 0 of 10")
    Has(text, "Captain Dirgehammer")
end)

H.test("the row menu pins and skips, and takes both back", function()
    local _, env = Started()
    local char = env.ForeverPvPGearingDB.characters["6842-Elfiehu Ntress"]
    env.SlashCmdList.FPG("")
    Click(env, HANDS, "RightButton")
    env.menu["Pin as my next aim"]()
    H.eq(char.pin, HANDS, "pinned")
    H.eq(Rows(env)[1], "# Your aim (pinned)", "shown at once")
    H.eq(Rows(env)[2]:match("^[^|]+"), "Premier Chainmail Gauntlets ", "as the aim")
    Click(env, HANDS, "RightButton")
    H.eq(env.menu["Pin as my next aim"], nil, "pinned already")
    env.menu["Remove pin"]()
    H.eq(char.pin, nil, "unpinned")
    H.eq(Rows(env)[2]:match("^[^|]+"), "Insignia of the Alliance ", "the plan's own aim")
    Click(env, TRINKET, "RightButton")
    env.menu["Skip this item"]()
    H.same(char.skip, { [TRINKET] = true }, "skipped")
    local rows = Rows(env)
    H.same({ rows[#rows - 1], rows[#rows] }, { "# Left out", "Insignia of the Alliance | Trinket" }, "at the end")
    Click(env, TRINKET, "RightButton")
    env.menu["Remove skip"]()
    H.same(char.skip, {}, "back")
    -- what is owned has no menu
    env.bags[5], env.menu = { FEET, 1 }, nil
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(2)
    Click(env, FEET, "RightButton")
    H.eq(env.menu, nil, "owned")
end)

H.test("a modified click is the game's own, and selects nothing", function()
    local _, env = Started()
    env.SlashCmdList.FPG("")
    env.held = true
    Click(env, FEET)
    H.same(env.clicked, { "|Hitem:272713::::|h[Premier Chainmail Boots]|h" }, "the link")
    Has(Detail(env), "Insignia of the Alliance\nTrinket")
end)

H.test("it follows the plan while it is open", function()
    local _, env = Started()
    env.SlashCmdList.FPG("")
    env.honor, env.bags[4] = 50, { TRINKET, 1 }
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(2)
    H.eq(env.ForeverPvPGearingFrame.status.honor.text:GetText(), "Honor 50 of 25,000")
    local rows = Rows(env)
    H.eq(rows[#rows], "Insignia of the Alliance | Trinket", "bought")
    H.eq(rows[2]:find("Insignia", 1, true), nil, "another aim")
end)

H.test("notes in place of a plan: off, no class told, everything owned", function()
    local ns, env = Started()
    env.SlashCmdList.FPG("")
    local frame = env.ForeverPvPGearingFrame
    H.eq(frame.note:GetText(), "", "a plan")
    H.eq(frame.pages[1]:IsShown(), true, "its tab")
    env.SlashCmdList.FPG("off")
    env.Advance(1)
    Has(frame.note:GetText(), "Forever PvP Gearing is off")
    H.eq(frame.pages[1]:IsShown(), false, "no list")
    env.SlashCmdList.FPG("on")
    env.Advance(2)
    H.eq(frame.note:GetText(), "", "on again")
    -- nothing left that would be a gain
    local char = ns.GetCharacter()
    char.skip = {}
    for id in pairs(ns.ITEMS) do char.skip[id] = true end
    ns.PlanChanged()
    env.Advance(1)
    H.eq(Rows(env)[2], "No PvP reward left that would improve your gear")
    _, env = Started(nil, function(new) new.UnitClass = function() return nil end end)
    env.SlashCmdList.FPG("")
    H.eq(env.ForeverPvPGearingFrame.note:GetText(), "The game does not tell your class and faction now")
end)

-- FRV-1160: a step of several pieces
local CHEST, LEGS, FEET_EPIC, HANDS_SEAL = 272734, 272735, 272771, 275239

-- The window with only these items in the plan: { [item] = its Agility and Intellect }, over(env): what else differs
local function Worth(worth, over)
    local ns, env = Started({ trinketFirst = false }, function(env)
        env.C_Item.GetItemStats = function(link)
            local amount = worth[tonumber(link:match("item:(%d+)"))] or 0
            return { ITEM_MOD_AGILITY_SHORT = amount, ITEM_MOD_INTELLECT_SHORT = amount }
        end
        over(env)
    end)
    local char = ns.GetCharacter()
    char.skip = {}
    for id in pairs(ns.ITEMS) do char.skip[id] = not worth[id] or nil end
    ns.PlanChanged()
    env.Advance(1)
    env.SlashCmdList.FPG("")
    return ns, env
end

H.test("FRV-1160: two pieces for a set bonus: the heading says why, each row has its own price", function()
    local worth = { [HANDS] = 30, [FEET] = 30, [CHEST] = 14, [LEGS] = 14 }
    local function Two(env)
        env.honor, env.bags = 1554, { { HANDS, 1 }, { FEET, 1 }, { ARATHI, 3 } }
    end
    local _, env = Worth(worth, Two)
    local rows = Rows(env)
    H.same({ rows[1], rows[2], rows[3] }, { "# Your aim (both for the set bonus)",
        "Item 272734 | Chest, 9,350 Honor + 15 Arathi Basin marks", "Item 272735 | Legs, 9,000 Honor + 15 Warsong Gulch marks" })
    Has(rows[4], "Item 272734 + Item 272735: 16,796 Honor, 15 Warsong Gulch marks and 12 Arathi Basin marks to go")
    for _, id in ipairs({ CHEST, LEGS }) do
        Click(env, id)
        local text = Detail(env)
        Has(text, "\nBoth pieces together add ")
        Has(text, "\nFor both pieces\nYou can buy them one at a time.\nHonor 1,554 of 18,350\n"
            .. "Warsong Gulch marks 0 of 15\nArathi Basin marks 3 of 15\nSold by")
    end
    -- the chest is bought: the leggings are a single piece
    _, env = Worth(worth, function(env)
        Two(env)
        env.bags[4] = { CHEST, 1 }
    end)
    rows = Rows(env)
    H.same({ rows[1], rows[2] }, { "# Your aim", "Item 272735 | Legs, 9,000 Honor + 15 Warsong Gulch marks" }, "one left")
    local text = Detail(env)
    Has(text, "\nAdds ")
    H.eq(text:find("together", 1, true) or text:find("one at a time", 1, true), nil, "no words of a pair")
end)

H.test("FRV-1160: a blue piece with its seal, and two seals of which one is held", function()
    local _, env = Worth({ [HANDS] = 1, [HANDS_EPIC] = 60 }, function(env) env.level, env.bags = 12, {} end)
    local rows = Rows(env)
    H.same({ rows[1], rows[2], rows[3] }, { "# Your aim", "Premier Chainmail Gauntlets | Hands, 7,500 Honor + 10 Warsong Gulch marks",
        "Item 272772 | Hands with its seal, Rank 10, 2,250 Honor" }, "one item in the end")
    Has(Detail(env), "\nThe piece and its seal together add ")
    Has(Detail(env), "\nFor the piece and its seal\nYou can buy them one at a time.\nHonor 5,300 of 9,750\n")
    _, env = Worth({ [HANDS] = 30, [FEET] = 30, [HANDS_EPIC] = 60, [FEET_EPIC] = 60 }, function(env)
        env.level, env.bags = 12, { { HANDS, 1 }, { FEET, 1 }, { HANDS_SEAL, 1 } }
    end)
    rows = table.concat(Rows(env), "\n")
    Has(rows, "# Your aim (both for the set bonus)")
    Has(rows, "Item 272771 | Feet with its seal, Rank 9, 1,500 Honor")
    Has(rows, "Item 272772 | Hands with its seal, you hold its seal")
    Has(Detail(env), "\nFor both pieces\nHonor 5,300 of 1,500\n")
end)

H.test("FRV-1160: the rows and headings fit, a weapon's price in its short form", function()
    -- px per letter, a little wider than the client's (tests/lib/geometry.lua)
    local SMALL, NORMAL = 5.6, 6.6
    local ns, main, held
    ns = Load()
    for id, item in pairs(ns.ITEMS) do
        if ns.IsForClass(id, "PRIEST", "Alliance") then
            main = item.slot == "mainhand" and id or main
            held = item.slot == "held" and id or held
        end
    end
    local env
    ns, env = Worth({ [main] = 70, [held] = 50 }, function(env)
        env.UnitClass = function() return "Priest", "PRIEST", 5 end
        env.level, env.bags = 14, {}
        local create = env.CreateFrame
        env.CreateFrame = function(...)
            local frame = create(...)
            local make = frame.CreateFontString
            function frame:CreateFontString(...)
                local text = make(self, ...)
                function text:GetUnboundedStringWidth() return #(self:GetText() or "") * SMALL end
                return text
            end
            return frame
        end
    end)
    local rows = table.concat(Rows(env), "\n")
    Has(rows, "Main hand, Rank 14, 10 DI Marks + 12,000 Honor")
    Has(rows, "Held in off-hand, Rank 14, 10 DI Marks + 10,500 Honor")
    for _, frame in ipairs(env.made) do
        if frame.line and frame.line.id then
            H.eq(#frame.note:GetText() * SMALL <= 308, true, frame.note:GetText())
        end
    end
    local L = ns.L
    for _, text in ipairs({ L.WINDOW_AIM_BONUS.pair, L.WINDOW_AIM_BONUS.three, L.WINDOW_AIM_BETTER }) do
        H.eq(#text * NORMAL <= 368, true, text)
    end
    H.eq(#"Feet, 7,500 Honor + 10 Darkspear Islands marks" * SMALL <= 308, true, "armor with the longest name needs no short form")
end)
