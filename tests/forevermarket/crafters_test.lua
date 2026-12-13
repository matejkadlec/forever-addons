-- ForeverMarket: the professions of your other characters (FRV-12; scan/Characters.lua FM.CraftCharacters,
-- trade/Sources.lua FM.BuildSources, the craft helpers in core/Core.lua).
-- Rules:
--   * the characters read: the logged-in one first, then, while "Count my other characters" is on, every other one of
--     this realm and faction that ForeverMarket knows with its GUID (R.charInfo), the latest seen first; a character
--     of another realm or faction (another bucket) or one forgotten with /fm forget is not read
--   * a character's recipes are its ForeverArtisan entries by its first name and its GUID's last part
--   * one row per product: the logged-in character's when it knows the recipe, else another character's that knows
--     it, else the one that can learn it cheapest (the logged-in one at the same price); craft.knownBy names the other
--     characters that know it
--   * the profession dropdown: the logged-in character's professions as before ("LW"), another character's once per
--     character ("Leatherworking (Bankalt)", "LW@Bankalt"); multi only while more than one character has professions;
--     a profession ForeverArtisan knows a character has but whose recipes it never read is listed apart (unread)
--   * another character's skill and level count for its recipes (Picks: Learnable), its standing is not known
--   * Picks' steps of another character's recipe start "On Bankalt: "

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Characters.lua", "trade/Sources.lua" }
local NOW = 1795100000 -- epoch seconds
local ME, ALT, STRANGER = "Player-1-0000000A", "Player-1-0000000B", "Player-1-0000000C"

local function Recipe(itemId, learned)
    return { itemId = itemId, learned = learned and true or false, reagents = { { id = 7392, n = 2 } } }
end

-- Tester (logged in, Leatherworking 150 of 175) and Bankalt (Leatherworking 210 of 225, Tailoring not read yet);
-- Stranger has recipes in ForeverArtisan but is not one of this realm and faction's characters in ForeverMarket
local function Load(opts)
    opts = opts or {}
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    env.clock = NOW
    env.UnitName = function() return "Tester" end
    env.UnitNameUnmodified = function() return "Tester" end
    env.UnitGUID = function() return ME end
    env.UnitLevel = function() return 60 end
    env.C_Item = { GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end }
    env.C_TooltipInfo = { GetItemByID = function() return nil end }
    FM.InitializeSavedData()
    local r = FM.R()
    r.charInfo.Tester = { guid = ME }
    if not opts.noAlt then
        r.charInfo.Bankalt = { guid = ALT, full = "Bankalt Alt", class = "MAGE", level = 40, lwSpec = "", seen = NOW - 100 }
    end
    if opts.noArtisan then return FM, env end
    local chars = {
        ["Tester--0000000A"] = { skill = 150, skillMax = 175, scanned = NOW - 60, recipes = {
            ["Both Belt"] = Recipe(2001, true), ["Mine Only"] = Recipe(2002, true), ["Learn Cheap"] = Recipe(2003),
            ["High Skill"] = Recipe(2005) } },
        ["Stranger--0000000C"] = { skill = 100, skillMax = 150, recipes = { ["Stranger Boots"] = Recipe(2006, true) } },
    }
    if not opts.mineOnly then
        chars["Bankalt--0000000B"] = { skill = 210, skillMax = 225, scanned = NOW - 3 * 86400, recipes = {
            ["Both Belt"] = Recipe(2001, true), ["Alt Only"] = Recipe(2004, true), ["Learn Cheap"] = Recipe(2003),
            ["High Skill"] = Recipe(2005) } }
    end
    env.ForeverArtisanLeatherworkingDB = { chars = chars }
    env.ForeverArtisanSettings = { account = { chars = {
        ["Bankalt--0000000B"] = { name = "Bankalt", class = "MAGE", level = 40, trades = { leatherworking = 210, tailoring = 120 } },
    } } }
    -- both recipes to learn from one trainer: Learn Cheap at skill 100, High Skill at 200 (over Tester's cap of 175)
    env.ForeverArtisanContactsDB = { entries = {
        t1 = { kind = "trainer", name = "Trainer Tom", zone = "Town", skills = {
            { name = "Learn Cheap", skillReq = "Leatherworking 100", priceCopper = 500, status = "available" },
            { name = "High Skill", skillReq = "Leatherworking 200", priceCopper = 1000, status = "available" } } },
    } }
    return FM, env
end

local function Keys(list)
    local out = {}
    for i, c in ipairs(list) do out[i] = c.key end
    return table.concat(out, ",")
end

H.test("crafters: the logged-in character first, then the others with a GUID, the latest seen first", function()
    local FM = Load()
    local r = FM.R()
    H.eq(FM.PlayerName(), "Tester", "the logged-in key, pinned to its GUID")
    r.charInfo.Older = { guid = "Player-1-0000000D", seen = NOW - 5000 }
    r.charInfo.NoGuid = { seen = NOW } -- never logged in with this version: no GUID, not read
    r.charInfo.Twin = { guid = ME } -- a key that carries the logged-in character's GUID is not another character
    local list = FM.CraftCharacters()
    H.eq(Keys(list), "Tester,Bankalt,Older", "the order")
    H.eq(list[1].current, true, "the logged-in one")
    H.eq(list[2].level, 40, "Bankalt's saved level")
    H.eq(type(list[2].specs) == "table" and next(list[2].specs), nil, "Bankalt has no specialization (an earlier version's lwSpec)")
    H.eq(list[2].class, "MAGE", "its class")
    H.eq(list[2].who.first, "Bankalt", "its first name for ForeverArtisan")
    H.eq(list[2].who.guid, ALT, "its GUID")
end)

H.test("crafters: with Count my other characters off or after /fm forget, only the logged-in character", function()
    local FM = Load()
    FM.GetSettings().stockOtherChars = false
    H.eq(Keys(FM.CraftCharacters()), "Tester", "the setting off")
    FM.GetSettings().stockOtherChars = true
    H.eq(Keys(FM.CraftCharacters()), "Tester,Bankalt", "on again")
    H.eq(FM.ForgetCharacter("Bankalt"), true, "forgotten")
    H.eq(Keys(FM.CraftCharacters()), "Tester", "Bankalt is gone")
end)

H.test("crafters: another character's ForeverArtisan entries by its first name and GUID", function()
    local FM = Load()
    local db = { chars = { ["Bankalt--0000000B"] = { skill = 1 }, ["Bankalt--0000000E"] = { skill = 2 },
        ["Other--0000000B"] = { skill = 3 } } }
    local entries = FM.ArtisanEntries(db, { first = "Bankalt", guid = ALT })
    H.eq(#entries, 1, "one entry")
    H.eq(entries[1].skill, 1, "the one of its GUID")
    H.eq(#FM.ArtisanEntries(db, { first = "Bankalt" }), 0, "no GUID: nothing")
end)

H.test("crafters: one row per product, the logged-in character's when it knows the recipe", function()
    local FM = Load()
    local s = FM.BuildSources()
    local both = s.byKey["2001"]
    H.eq(both.char, "Tester", "both know Both Belt: the logged-in character crafts it")
    H.eq(both.other, nil, "not another character's")
    H.eq(both.knownBy and #both.knownBy, 1, "one other knows it")
    H.eq(both.knownBy[1].name, "Bankalt", "Bankalt knows it too")
    H.eq(s.byKey["2002"].char, "Tester", "Mine Only")
    local alt = s.byKey["2004"]
    H.eq(alt.char, "Bankalt", "Alt Only is Bankalt's")
    H.eq(alt.other, true, "another character's")
    H.eq(alt.charName, "Bankalt", "its name")
    H.eq(alt.charClass, "MAGE", "its class")
    H.eq(alt.charLevel, 40, "its level")
    H.eq(alt.skillNow, 210, "its skill")
    H.eq(alt.scanned, NOW - 3 * 86400, "when ForeverArtisan read its recipes")
    H.eq(s.byKey["2006"], nil, "Stranger is not a character of this realm and faction: not read")
    local count = 0
    for _, craft in ipairs(s.crafts) do if craft.key == "2001" then count = count + 1 end end
    H.eq(count, 1, "Both Belt is one row")
    H.eq(s.byChar.Bankalt["2001"] ~= nil, true, "Bankalt's own recipes stay apart (byChar)")
end)

H.test("crafters: a recipe nobody knows: the character that can learn it, the logged-in one at the same price", function()
    local FM = Load()
    local s = FM.BuildSources()
    H.eq(s.byKey["2003"].char, "Tester", "both learn Learn Cheap for 5s: the logged-in character")
    H.eq(s.byKey["2003"].learned, false, "still to learn")
    -- skill 200 is over Tester's cap of 175: only Bankalt can learn High Skill now
    H.eq(s.byKey["2005"].char, "Bankalt", "High Skill: Bankalt learns it")
    H.eq(#s.byKey["2005"].learn, 1, "its way to learn it")
end)

-- FRV-354: ForeverArtisan_Contacts saves a vendor's lines as the character that opened it saw them (seenBy): a pattern
-- they call "Already known" is no way to learn for that character, and stays one for your other characters (also a
-- recipe built from the pattern's lines, FRV-199); without seenBy it is no way for anyone, as before
H.test("crafters: a vendor pattern Already known to the character that opened the vendor stays a way for the others", function()
    local function Sources(seenBy, testerKnows)
        local FM, env = Load()
        local r = FM.R()
        r.names["2007"], r.names["2008"], r.names["7392"] = "Vendor Vest", "Lined Vest", "Green Whelp Scale"
        local lw = env.ForeverArtisanLeatherworkingDB.chars
        lw["Tester--0000000A"].recipes["Vendor Vest"] = Recipe(2007, testerKnows)
        lw["Bankalt--0000000B"].recipes["Vendor Vest"] = Recipe(2007, false)
        local function Pattern(itemId, made)
            return { itemId = itemId, type = "Recipe", name = "Pattern: " .. made, priceCopper = 800,
                requires = { "Requires Leatherworking (120)" },
                tooltip = { "Pattern: " .. made, "Use: Teaches you how to craft " .. made .. ".", "Green Whelp Scale (2)",
                    "Requires Leatherworking (120)", "Already known" } }
        end
        -- Lined Vest: in no ForeverArtisan list, built from its pattern's lines (FRV-199)
        env.ForeverArtisanContactsDB.entries.v1 = { kind = "vendor", name = "Vendor Vera", zone = "Town", seenBy = seenBy,
            items = { Pattern(3007, "Vendor Vest"), Pattern(3008, "Lined Vest") } }
        return FM.BuildSources()
    end
    -- Tester opened the vendor and knows both: Bankalt still learns them there
    local s = Sources("Tester-CAMWOW EU4 Realm 2 PvP", true)
    H.eq(s.byChar.Tester["2007"].learned, true, "Tester knows Vendor Vest")
    local alt = s.byChar.Bankalt["2007"]
    H.eq(alt and alt.learned, false, "Bankalt does not")
    H.eq(alt and alt.learn[1] and alt.learn[1].npc, "Vendor Vera", "its way to learn it: the vendor Tester opened")
    local lined = s.byChar.Bankalt["2008"]
    H.eq(lined and lined.fromPattern, true, "Lined Vest built from the pattern's lines for Bankalt")
    H.eq(lined and lined.learned, false, "a recipe for Bankalt to learn")
    H.eq(lined and lined.learn[1] and lined.learn[1].npc, "Vendor Vera", "at the same vendor")
    H.eq(s.byChar.Tester["2008"], nil, "no way for Tester: the vendor told it knows the pattern")
    -- Bankalt opened it: the lines are Bankalt's, Tester learns Vendor Vest there
    s = Sources("Bankalt-CAMWOW EU4 Realm 2 PvP", false)
    local mine = s.byChar.Tester["2007"]
    H.eq(mine and mine.learn[1] and mine.learn[1].npc, "Vendor Vera", "Tester's way to learn it")
    H.eq(s.byChar.Bankalt["2007"], nil, "none for Bankalt, which the vendor told knows it")
    -- a vendor saved without seenBy: no way for anyone, as before 1.99.5
    s = Sources(nil, true)
    H.eq(s.byChar.Bankalt["2007"], nil, "nobody learns it there")
    H.eq(s.byChar.Bankalt["2008"], nil, "nor Lined Vest")
end)

H.test("crafters: the profession dropdown lists another character's profession once per character", function()
    local FM = Load()
    local s = FM.BuildSources()
    H.eq(s.multi, true, "two characters have professions")
    H.eq(#s.profs, 2, "Leatherworking twice")
    H.eq(s.profs[1].label, "Leatherworking", "the logged-in character's as before")
    H.eq(s.profs[1].value, "LW", "its value as before")
    H.eq(s.profs[2].label, "Leatherworking (Bankalt)", "Bankalt's")
    H.eq(s.profs[2].value, "LW@Bankalt", "its value")
    H.eq(s.profs[2].skill, 210, "its skill")
    H.eq(#s.unread, 1, "one profession not read yet")
    H.eq(s.unread[1].char, "Bankalt", "Bankalt's")
    H.eq(s.unread[1].prof, "Tailoring", "Tailoring")
end)

H.test("crafters: off, only your data or no ForeverArtisan: nothing of another character and no error", function()
    local FM = Load()
    FM.GetSettings().stockOtherChars = false
    local s = FM.BuildSources()
    H.eq(s.multi, false, "the setting off: one character")
    H.eq(#s.profs, 1, "the logged-in character's profession")
    H.eq(s.profs[1].label, "Leatherworking", "as before")
    H.eq(s.byKey["2004"], nil, "no recipe of Bankalt")
    H.eq(s.byKey["2005"], nil, "High Skill waits for your skill (Learn only)")
    FM = Load({ mineOnly = true })
    s = FM.BuildSources()
    H.eq(s.multi, false, "Bankalt has no profession data")
    H.eq(s.byKey["2001"].char, "Tester", "your recipes")
    FM = Load({ noArtisan = true })
    s = FM.BuildSources()
    H.eq(#s.crafts, 0, "no crafts without ForeverArtisan")
    H.eq(s.multi, false, "one character")
    H.eq(#s.unread, 0, "nothing unread")
end)

H.test("crafters: a profession of the dropdown and its fallback when that character is no longer read", function()
    local FM = Load()
    local s = FM.BuildSources()
    local mine, alt = s.byKey["2002"], s.byKey["2004"]
    H.eq(FM.CraftInProf(mine, nil), true, "all professions")
    H.eq(FM.CraftInProf(mine, "LW"), true, "your Leatherworking")
    H.eq(FM.CraftInProf(alt, "LW"), false, "Bankalt's is not yours")
    H.eq(FM.CraftInProf(alt, "LW@Bankalt"), true, "Bankalt's Leatherworking")
    H.eq(FM.CraftInProf(mine, "LW@Bankalt"), false, "yours is not Bankalt's")
    H.eq(FM.CraftInProf(alt, "Tail@Bankalt"), false, "another profession")
    H.eq(FM.TableProf({ tableProf = "LW@Bankalt" }), "LW@Bankalt", "read: kept")
    H.eq(FM.TableProf({ tableProf = "LW" }), "LW", "yours")
    H.eq(FM.TableProf({ tableProf = "LW@Gone" }), nil, "a character no longer read: all professions")
end)

H.test("crafters: another character's level, name and standing", function()
    local FM = Load()
    local s = FM.BuildSources()
    local alt, mine = s.byKey["2004"], s.byKey["2002"]
    H.eq(FM.CraftLevel(alt), 40, "Bankalt's level")
    H.eq(FM.CraftLevel(mine), 60, "yours")
    H.eq(FM.CraftOtherChar(alt), "Bankalt", "another character's")
    H.eq(FM.CraftOtherChar(mine), nil, "yours")
    H.eq(FM.CraftCharLabel(mine), nil, "no name for yours")
    H.eq(FM.CraftCharLabel(mine, true), "Tester", "the Character column names yours too")
    local rep = { faction = "Timbermaw Hold", standing = 6 }
    H.eq(FM.RepFor(mine, rep), rep, "your recipe: as it is")
    local theirs = FM.RepFor(alt, rep)
    H.eq(theirs.who, "Bankalt", "Bankalt's")
    H.eq(rep.who, nil, "the shared requirement is left as it is")
    H.eq(FM.RepMet(theirs), false, "its standing is not known: not met")
    H.eq(FM.RepNeedText(theirs), "Honored with Timbermaw Hold (Bankalt's standing is not known)", "the text")
    local route = { kind = "vendor", repReq = rep }
    H.eq(FM.RouteRepLocked(alt, route).who, "Bankalt", "a way to learn it that asks for a standing is locked for Bankalt")
end)

---------------------------------------------------------------- the prices of a craft's materials (trade/Calc.lua)

local CALC_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "trade/Sources.lua",
    "trade/Calc.lua" }

-- Light Hide ("783") at 10c on the AH; Cured Light Hide ("4231") and Heavy Thread ("4300") at 50s each. Tester knows
-- the Cured Light Hide recipe, Bankalt the Heavy Thread one (both from one hide); each crafts a product of both:
-- Tester's Belt ("2300"), Bankalt's Boots ("2400")
H.test("crafters: a craft's materials are crafted only from its own character's recipes", function()
    local FM, env = H.LoadAddon("addons/ForeverMarket", CALC_FILES)
    FM.InitializeSavedData()
    env.clock = NOW
    FM.VendorUnit = function() return nil end
    FM.SuffixUnknown = function() return false end
    FM.RunSliced = function(list, _, fn, done)
        for i, v in ipairs(list) do fn(v, i) end
        if done then done() end
    end
    local B = require("fixtures").Base36
    local function Craft(key, reagents, char, recipe)
        local list = {}
        for i, k in ipairs(reagents) do list[i] = { key = k, n = 1 } end
        return { key = key, learned = true, makes = 1, reagents = list, recipe = recipe or key, prof = "LW",
            profName = "Leatherworking", char = char, charName = char, other = char ~= "Tester" or nil }
    end
    local cured = Craft("4231", { "783" }, "Tester", "Cured Light Hide")
    local thread = Craft("4300", { "783" }, "Bankalt", "Heavy Thread")
    local belt = Craft("2300", { "4231", "4300" }, "Tester", "Belt")
    local boots = Craft("2400", { "4231", "4300" }, "Bankalt", "Boots")
    local sources = { crafts = { belt, boots }, byKey = { ["2300"] = belt, ["2400"] = boots, ["4231"] = cured,
        ["4300"] = thread }, byChar = { Tester = { ["2300"] = belt, ["4231"] = cured },
        Bankalt = { ["2400"] = boots, ["4300"] = thread } }, me = "Tester", later = {}, vendors = {}, profs = {} }
    FM.BuildSources = function() FM.sources = sources return sources end
    FM.R().last = { t = env.clock, fp = {
        ["783"] = ":" .. B(100) .. ":" .. B(1000) .. ":3",
        ["4231"] = ":" .. B(50) .. ":" .. B(250000) .. ":3",
        ["4300"] = ":" .. B(50) .. ":" .. B(250000) .. ":3",
        ["2300"] = ":1:" .. B(200000) .. ":3", ["2400"] = ":1:" .. B(200000) .. ":3",
    } }
    FM.ComputeTrade(false)
    env.FlushTimers()
    H.eq(FM.trade.err, nil, "the pass ran through")
    local rows = {}
    for _, row in ipairs(FM.trade.crafts or {}) do rows[row.key] = row end
    local function Src(row, key)
        for _, m in ipairs(row and row.parts or {}) do if m.key == key then return m.src end end
        return nil
    end
    H.eq(Src(rows["2300"], "4231"), "craft", "Tester's Belt: Tester crafts its Cured Light Hide")
    H.eq(Src(rows["2300"], "4300"), "ah", "Tester's Belt: Heavy Thread bought, Tester has no recipe for it")
    H.eq(Src(rows["2400"], "4300"), "craft", "Bankalt's Boots: Bankalt crafts its Heavy Thread")
    H.eq(Src(rows["2400"], "4231"), "ah", "Bankalt's Boots: Cured Light Hide bought, Bankalt has no recipe for it")
end)

---------------------------------------------------------------- Picks and the market table

local PICK_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
    "trade/Calc.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE }

H.test("crafters: Picks' steps of another character's recipe start with that character", function()
    local FM = H.LoadAddon("addons/ForeverMarket", PICK_FILES)
    FM.InitializeSavedData()
    local text = FM.PickStepsText({ steps = { "buy 3 Wool Cloth", "make 3", "list 3" }, char = "Bankalt" })
    H.eq(text:find("On Bankalt: buy 3 Wool Cloth", 1, true), 1, "the character first, the step as it is: " .. text)
    text = FM.PickStepsText({ steps = { "buy 3 Wool Cloth", "make 3" } })
    H.eq(text:find("Buy 3 Wool Cloth", 1, true), 1, "your own: the first step capitalized")
end)

H.test("crafters: the Character column only while two characters have professions, hidden with a profession chosen", function()
    local FM = H.LoadAddon("addons/ForeverMarket", PICK_FILES)
    FM.InitializeSavedData()
    local T = FM.TableUI
    local craft, learn = T.TAB_BY_ID.latest, T.TAB_BY_ID.learn
    H.eq(craft.columns[#craft.columns].title, "Character", "Craft's last column")
    H.eq(learn.columns[#learn.columns].title, "Character", "Learn's last column")
    FM.sources = { multi = false, profs = {} }
    H.eq(T.ShownCount(craft), #craft.columns - 1, "one character: no Character column")
    H.eq(T.ShownCount(learn), #learn.columns - 1, "Learn: its Profession column stays")
    FM.sources = { multi = true, profs = { { value = "LW" } } }
    H.eq(T.ShownCount(craft), #craft.columns, "two characters: the Character column")
    FM.GetSettings().tableProf = "LW"
    H.eq(T.ShownCount(craft), #craft.columns - 1, "a profession chosen names the character")
    H.eq(T.ShownCount(learn), #learn.columns - 2, "Learn: Profession and Character hidden")
end)

H.test("crafters: Learn keeps another character's recipe by that character's level, an unknown one counts as none", function()
    local function Kept(level, rows)
        local FM, env = H.LoadAddon("addons/ForeverMarket", PICK_FILES)
        FM.InitializeSavedData()
        env.UnitLevel = function() return level end
        FM.IsExcluded = function() return false end
        FM.trade = { learn = rows }
        local keys = {}
        for _, row in ipairs(FM.TableUI.BuildRows(FM.TableUI.TAB_BY_ID.learn, true)) do keys[#keys + 1] = row.key end
        table.sort(keys)
        return table.concat(keys, ",")
    end
    -- a recipe still to learn from a trainer at level 45
    local function Row(key, other, charLevel)
        return { key = key, learned = false, craft = { key = key, prof = "LW", learned = false, other = other,
            char = other and "Bankalt" or "Tester", charLevel = charLevel,
            learnAll = { { kind = "trainer", req = 0, level = 45, price = 100 } } } }
    end
    H.eq(Kept(60, { Row("1", true, 40), Row("2", true, nil), Row("3", nil, nil) }), "2,3",
        "you are 60: Bankalt at 40 cannot learn it, an unknown level is no limit, yours fits")
    H.eq(Kept(30, { Row("4", true, 50), Row("5", nil, nil) }), "4", "you are 30: Bankalt at 50 can, you cannot")
end)
