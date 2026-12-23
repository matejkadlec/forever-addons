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
    local _, env = Started(nil, function(env) env.honor = 22500 end)
    env.SlashCmdList.FPG("")
    local status = env.ForeverPvPGearingFrame.status
    H.eq(status.honor.text:GetText(), "Honor 22,500 of 25,000")
    H.eq(status.rank.text:GetText(), "Rank 5: 300 of 1,500 Rank Points")
    H.eq(status.marks[1].text:GetText(), "Warsong Gulch: 12 of 30")
    H.eq(status.marks[2].text:GetText(), "Arathi Basin: 28 of 30")
    status.marks[2].scripts.OnEnter(status.marks[2])
    H.same(env.tip, { "Nearly full: you cannot carry more than 30. The plan needs them: buy with them, or hand in 3 to "
        .. "Alliance Brigadier General, Stormwind (about 81.2, 38.3) before more are lost" }, "why it is orange")
    env.tip = {}
    status.marks[1].scripts.OnEnter(status.marks[1])
    H.same(env.tip, {}, "nothing to say")
    -- ranks not there
    _, env = Started(nil, function(env) env.level = nil end)
    env.SlashCmdList.FPG("")
    H.eq(env.ForeverPvPGearingFrame.status.rank.text:GetText(), "Rank not available now")
end)

H.test("the list: the aim with its line, the next steps, what is owned", function()
    local _, env = Started(nil, function(env) env.bags[4] = { HANDS_EPIC, 1 } end)
    env.SlashCmdList.FPG("")
    local rows = Rows(env)
    H.eq(rows[1], "# Your aim")
    H.eq(rows[2], "Insignia of the Alliance | Trinket, Rank 2, 5,250 Honor + 1g 50s")
    H.eq(rows[3], "Insignia of the Alliance: you can buy it now: Master Sergeant Biggins, Champion's Hall, Stormwind "
        .. "(75.2, 67.3)")
    H.eq(rows[4], "This price is not confirmed at the vendor yet")
    Has(rows[5], "No price of your class is confirmed yet")
    -- FRV-690: 28 marks, and the plan needs them
    H.eq(rows[6], "# Also to do")
    H.eq(rows[7], "Your Arathi Basin marks are nearly full (28 of 30) and the plan needs them: buy with them, or hand in 3 "
        .. "before more are lost")
    H.eq(rows[8], "# Next")
    H.eq(rows[9]:match("^%d+%."), "2.", "numbered as /fpg plan does")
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
    Has(text, "It comes after the purchases above it in the list: time not known yet")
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
