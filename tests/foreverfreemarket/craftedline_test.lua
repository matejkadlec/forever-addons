-- ForeverFreeMarket: who of your characters can craft or learn the item of an Upgrades row (FRV-1334; trade/Crafters.lua
-- FM.WhoCrafts and FM.WhoCraftsText, ui/CraftedLine.lua). Rules:
--   * can craft: knows the recipe; can learn: one way asks for no more than its skill, level and standing now; never both
--   * craft before learn; in each the logged-in one, then the higher skill, then the name, wherever they are
--   * the first name in its class color, with the surname where two of your characters share it
--   * short: the first name and "(+1)"; with Shift and in a sticky window every name
--   * behind the client's own "Crafted" line, known by its place and color in any language, where the whole text fits the
--     tooltip's width; else a wrapping line of our own after the blank line; nobody: the blank line alone

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Characters.lua", "trade/sources/",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "ui/CraftedLine.lua" }
local ITEM = "7047"

local function Plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = 1795100000
    env.UnitName = function() return "Shapri" end
    env.UnitGUID = function() return "Player-1-0000000A" end
    env.UnitLevel = function() return 24 end
    env.RAID_CLASS_COLORS = {}
    for class, hex in pairs({ HUNTER = "ffaad372", PRIEST = "ffffffff" }) do
        env.RAID_CLASS_COLORS[class] = { WrapTextInColorCode = function(_, text) return "|c" .. hex .. text .. "|r" end }
    end
    FM.InitializeSavedData()
    FM.R().charInfo.Shapri = { guid = "Player-1-0000000A", full = "Shapri Ntress" }
    FM.ROW_TIP_WIDTH = 340
    FM.sources = { byChar = {} }
    return FM, env
end

-- A character's recipe of the item: o.learned, skill, level, learn (its ways)
local function Has(FM, char, o)
    o.key, o.char, o.charName, o.charClass = ITEM, char, char, o.class or "HUNTER"
    o.other = char ~= "Shapri" or nil
    o.learned, o.skillNow, o.charLevel = o.learned or false, o.skill or 100, o.level or 30
    FM.sources.byChar[char] = { [ITEM] = o }
end
local function Learns(FM, char, skill) Has(FM, char, { skill = skill, learn = { { kind = "trainer", req = 50 } } }) end
-- The sources built again
local function Anew(FM) FM.sources = { byChar = {} } end

local function Text(FM, full)
    local text = FM.WhoCraftsText(FM.WhoCrafts(ITEM), full)
    return text and Plain(text)
end

H.test("crafted line: one, two or more, craft before learn, every name with Shift", function()
    local FM = Load()
    H.eq(Text(FM), nil, "nobody")
    Anew(FM)
    Has(FM, "Elfiehu", { learned = true })
    H.eq(Text(FM), "Elfiehu can craft it", "one crafts")
    H.eq(Text(FM, true), "Elfiehu can craft it", "one, with Shift")
    H.eq(FM.WhoCraftsText(FM.WhoCrafts(ITEM)), "|cffaad372Elfiehu|r can craft it", "in the hunter's color")
    Anew(FM)
    Learns(FM, "Shapri", 60)
    H.eq(Text(FM), "Shapri can learn it", "one learns")
    Anew(FM)
    Has(FM, "Elfiehu", { learned = true, skill = 200 })
    Has(FM, "Retribae", { learned = true, skill = 100 })
    H.eq(Text(FM), "Elfiehu (+1) can craft it", "two craft")
    H.eq(Text(FM, true), "Elfiehu and Retribae can craft it", "two, with Shift")
    Learns(FM, "Janedoe", 60)
    Learns(FM, "Johndoe", 70)
    Learns(FM, "Shapri", 55)
    FM.sources = { byChar = FM.sources.byChar }
    H.eq(Text(FM), "Elfiehu (+1) can craft it, Shapri (+2) can learn it", "some craft, some learn")
    H.eq(Text(FM, true), "Elfiehu and Retribae can craft it, Shapri, Johndoe and Janedoe can learn it", "all five")
    H.eq(FM.WhoCrafts("1"), nil, "another item")
end)

H.test("crafted line: the order goes by skill and name, not by the place; a shared first name has the surname", function()
    local FM = Load()
    local info = FM.R().charInfo
    info.Ann, info.Bob = { map = 1453 }, { map = 1429 } -- (Ann in Stormwind)
    Has(FM, "Ann", { learned = true, skill = 100 })
    Has(FM, "Bob", { learned = true, skill = 200 })
    Has(FM, "Abe", { learned = true, skill = 100 })
    H.eq(Text(FM, true), "Bob, Abe and Ann can craft it", "the higher skill, then the name")
    Anew(FM)
    info["Elfiehu-2"], info.Elfiehu = { full = "Elfiehu Other" }, { full = "Elfiehu Ntress" }
    Has(FM, "Elfiehu", { learned = true })
    FM.sources.byChar["Elfiehu-2"] = {}
    H.eq(Text(FM), "Elfiehu Ntress can craft it", "two Elfiehus")
    Anew(FM)
    Has(FM, "Elfiehu", { learned = true })
    H.eq(Text(FM), "Elfiehu can craft it", "the only one that counts")
end)

H.test("crafted line: who can learn it now", function()
    local FM, env = Load()
    local function Can(char, o)
        Anew(FM)
        Has(FM, char, o)
        return FM.WhoCrafts(ITEM) ~= nil
    end
    local trainer = { kind = "trainer", req = 100 }
    H.eq(Can("Elfiehu", { skill = 100, learn = { trainer } }), true, "at its skill")
    H.eq(Can("Elfiehu", { skill = 99, learn = { trainer } }), false, "one point short")
    H.eq(Can("Elfiehu", { skill = 100, level = 19, learn = { { kind = "ah", req = 100, level = 20 } } }), false, "under the level")
    H.eq(Can("Elfiehu", { skill = 100, level = 19, learn = { { kind = "ah", req = 100, level = 20 }, { kind = "trainer", req = 120 } } }),
        false, "one way short of the level, the other of the skill")
    H.eq(Can("Elfiehu", { skill = 100, learn = {} }), false, "no known way")
    H.eq(Can("Elfiehu", { skill = 100, specNeed = 1, learn = { trainer } }), false, "a specialization still to choose")
    local honored = { kind = "vendor", req = 100, repReq = { faction = "Timbermaw Hold", standing = 6 } }
    H.eq(Can("Elfiehu", { skill = 100, learn = { honored } }), false, "another character's standing is not known")
    H.eq(Can("Elfiehu", { skill = 100, learn = { honored, trainer } }), true, "another way asks for none")
    local standing = 5
    FM.FactionStanding = function() return standing end
    H.eq(Can("Shapri", { skill = 100, learn = { honored } }), false, "yours too low")
    standing = 6
    H.eq(FM.WhoCrafts(ITEM), nil, "kept until something changed")
    FM.reputationVersion = FM.reputationVersion + 1
    H.eq(FM.WhoCrafts(ITEM) ~= nil, true, "the standing reached")
    H.eq(Can("Shapri", { skill = 100, learn = { { kind = "ah", req = 100, level = 25 } } }), false, "your level too low")
    env.UnitLevel = function() return 25 end
    H.eq(FM.WhoCrafts(ITEM) ~= nil, true, "after the level-up")
    FM.RouteRepLocked = function() return true end
    H.eq(FM.WhoCrafts(ITEM) ~= nil, true, "kept")
    FM.itemsVersion = FM.itemsVersion + 1
    H.eq(FM.WhoCrafts(ITEM), nil, "the client told of a pattern's reputation late")
    FM.sources = nil
    H.eq(FM.WhoCrafts(ITEM), nil, "the recipes not read")
end)

H.test("crafted line: Count my other characters, off and on again, with the sources as they were", function()
    local FM = Load()
    Learns(FM, "Shapri", 60)
    Has(FM, "Elfiehu", { learned = true })
    FM.sources.others = true
    local forgot = 0
    FM.ForgetSources = function() forgot = forgot + 1 end
    H.eq(Text(FM), "Elfiehu can craft it, Shapri can learn it", "on")
    FM.GetSettings().stockOtherChars = false
    H.eq(Text(FM), "Shapri can learn it", "off: only the logged-in one, at once")
    FM.GetSettings().stockOtherChars = true
    H.eq(Text(FM), "Elfiehu can craft it, Shapri can learn it", "on again")
    H.eq(forgot, 0, "the sources hold both")
    FM.sources.byChar.Elfiehu, FM.sources.others, FM.sources.who = nil, false, nil -- (made while it was off)
    FM.GetSettings().stockOtherChars = false
    H.eq(Text(FM), "Shapri can learn it", "off")
    H.eq(forgot, 0, "nothing to make again")
    FM.GetSettings().stockOtherChars = true
    H.eq(Text(FM), "Shapri can learn it", "on: this drawing has what there is")
    H.eq(forgot, 1, "and the sources are made again, with the others")
end)

H.test("crafted line: the sources say whether your other characters were counted", function()
    local FM = Load()
    H.eq(FM.BuildSources().others, true, "on by default")
    FM.GetSettings().stockOtherChars = false
    H.eq(FM.BuildSources().others, false, "off")
end)

-- GameTooltip with the item's own lines: second = the line under the name { type, text, color }
local AQUA = { r = 0x86 / 255, g = 0xF6 / 255, b = 0xF0 / 255 }
local function Tip(FM, env, second, width)
    env.Enum = { TooltipDataLineType = { None = 0, ItemBinding = 20, ItemQuality = 35 } }
    local data = { lines = { { type = 22, leftText = "Wildstalker's Legguards" } } }
    for _, line in ipairs(second) do data.lines[#data.lines + 1] = { type = line[1], leftText = line[2], leftColor = line[3] } end
    data.lines[#data.lines + 1] = { type = 20, leftText = "Binds when equipped", leftColor = { r = 1, g = 1, b = 1 } }
    local texts, added = {}, {}
    for i, line in ipairs(data.lines) do
        texts[i] = line.leftText
        env["GameTooltipTextLeft" .. i] = { GetText = function() return texts[i] end, SetText = function(_, text) texts[i] = text end }
    end
    env.GameTooltip = { GetName = function() return "GameTooltip" end, GetPrimaryTooltipData = function() return data end,
        GetWidth = function() return width or 300 end,
        AddLine = function(_, text, _, _, _, wrap) added[#added + 1] = (wrap and "wraps: " or "") .. Plain(text) end }
    FM.TipTextWidth = function(text) return 6 * #Plain(text) end
    return texts, added
end

H.test("crafted line: behind the client's line in any language where it fits, else a line of our own", function()
    local FM, env = Load()
    Has(FM, "Elfiehu", { learned = true })
    Has(FM, "Retribae", { learned = true, skill = 90 })
    Learns(FM, "Shapri", 60)
    local shift = false
    env.IsShiftKeyDown = function() return shift end
    local row = { key = ITEM }
    local function Draw(second, width, withTitle)
        local texts, added = Tip(FM, env, second, width)
        FM.UpgradeLinesHead(env.GameTooltip, row, withTitle)
        return Plain(texts[2]), added, texts
    end
    local SHORT = "Elfiehu (+1) can craft it, Shapri can learn it"
    local OWN = { " ", "wraps: Crafted · " .. SHORT }
    local line, added = Draw({ { 0, "Hergestellt", AQUA } }, 400)
    H.eq(line, "Hergestellt · " .. SHORT, "the client's line in German")
    H.same(added, { " " }, "no line of our own")
    line, added = Draw({ { 0, "Crafted", AQUA } }, 300)
    H.eq(line, "Crafted", "it would make the tooltip wider")
    H.same(added, OWN, "so a line of our own")
    line, added = Draw({}, 400)
    H.eq(line, "Binds when equipped", "an item without the line")
    H.same(added, OWN, "a line of our own")
    line = Draw({ { 0, "Crafted", { r = 1, g = 1, b = 1 } } }, 400)
    H.eq(line, "Crafted", "another line of that word: not touched")
    local _, _, texts = Draw({ { 35, "Epic", AQUA }, { 0, "Crafted", AQUA } }, 400)
    H.eq(Plain(texts[3]), "Crafted · " .. SHORT, "under the quality of the color blind mode")
    line, added = Draw({ { 0, "Crafted", AQUA } }, 400, true)
    H.same(added, OWN, "without the item's own tooltip above")
    shift = true
    line = Draw({ { 0, "Crafted", AQUA } }, 600)
    H.eq(line, "Crafted · Elfiehu and Retribae can craft it, Shapri can learn it", "with Shift")
    shift = false
    local sticky = {}
    FM.UpgradeLinesHead({ AddLine = function(_, text) sticky[#sticky + 1] = Plain(text) end }, row, true)
    H.same(sticky, { " ", "Crafted · Elfiehu and Retribae can craft it, Shapri can learn it" }, "a sticky window names everybody")
    row = { key = "1" }
    line, added = Draw({ { 0, "Crafted", AQUA } }, 400)
    H.eq(line, "Crafted", "nobody of yours: as the client has it")
    H.same(added, { " " }, "and nothing of ours")
    -- a hidden value is left alone
    row = { key = ITEM }
    FM.IsSecret = function(value) return value == "Crafted" end
    line, added = Draw({ { 0, "Crafted", AQUA } }, 400)
    H.eq(line, "Crafted", "a secret text")
    H.same(added, OWN, "a line of our own")
end)
