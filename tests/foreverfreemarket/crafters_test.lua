-- ForeverFreeMarket: the professions of your other characters (FRV-12; scan/Characters.lua FM.CraftCharacters,
-- trade/sources/Build.lua FM.BuildSources, the craft helpers in core/CraftCharacter.lua) and the character choice of Picks, Craft and
-- Learn (FRV-622; trade/Crafters.lua).
-- Rules:
--   * the characters read: the logged-in one first, then, while "Count my other characters" is on, every other one of
--     this realm and faction that ForeverFreeMarket knows with its GUID (R.charInfo), the latest seen first; a character
--     of another realm or faction (another bucket) or one forgotten with /ffm forget is not read
--   * a character's recipes are its ForeverArtisan entries by its first name and its GUID's last part
--   * one row per product: the logged-in character's when it knows the recipe, else another character's that knows
--     it, else the one that can learn it cheapest (the logged-in one at the same price); sources.variants[key] has each
--     character's own craft of a product two or more of them have
--   * the profession dropdown: "Any profession (this character)" (the default), "Any profession (all characters)", then
--     each profession any of your characters has, once ("LW"); a profession ForeverArtisan knows a character has but whose
--     recipes it never read is listed apart (unread)
--   * the two "any" entries stand for both dropdowns (FRV-1292): the one shown follows from the profession and the
--     character saved, each sets both, and one click draws the list once
--   * the character dropdown: one character (the logged-in one by default) or all of them. One chosen: only its crafts
--     and recipes. All: a product is listed when any character passes the tab's filters at its own numbers, named in
--     order: who knows the recipe before who would learn it, then the logged-in one, the better placed one, the higher
--     skill, the name
--   * another character's skill and level count for its recipes (Picks: Learnable), its standing is not known
--   * Picks' steps of another character's recipe start "On Bankalt: "

local H = require("harness")
local UI = require("ui_stubs")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Characters.lua", "trade/sources/",
    "trade/Places.lua", "trade/calc/", "trade/Ranks.lua", "trade/SkillUpData.lua", "trade/SkillUp.lua", "trade/Crafters.lua" }
local NOW = 1795100000 -- epoch seconds
local ME, ALT, STRANGER = "Player-1-0000000A", "Player-1-0000000B", "Player-1-0000000C"

local function Recipe(itemId, learned)
    return { itemId = itemId, learned = learned and true or false, reagents = { { id = 7392, n = 2 } } }
end

-- Tester (logged in, Leatherworking 150 of 175) and Bankalt (Leatherworking 210 of 225, Tailoring not read yet);
-- Stranger has recipes in ForeverArtisan but is not one of this realm and faction's characters in ForeverFreeMarket
local function Load(opts)
    opts = opts or {}
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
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

H.test("crafters: with Count my other characters off or after /ffm forget, only the logged-in character", function()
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
    local variants = s.variants["2001"]
    H.eq(variants and #variants, 2, "both characters' own crafts of it")
    H.same({ variants[1].char, variants[2].char }, { "Tester", "Bankalt" }, "in the characters' order")
    H.eq(s.variants["2002"], nil, "Mine Only: one character")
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

H.test("crafters: the profession dropdown lists each profession of your characters once", function()
    local FM = Load()
    local s = FM.BuildSources()
    H.eq(#s.profs, 2, "read per character: Leatherworking twice")
    H.eq(s.profs[2].skill, 210, "Bankalt's skill")
    H.same(FM.ProfessionChoices(s), { { value = "LW", name = "Leatherworking" } }, "one entry, without a character")
    s.profs[3] = { name = "Cooking", short = "Cook", value = "Cook", char = "Bankalt" }
    H.same(FM.ProfessionChoices(s), { { value = "Cook", name = "Cooking" }, { value = "LW", name = "Leatherworking" } },
        "one only Bankalt has too, by name")
    H.eq(#s.unread, 1, "one profession not read yet")
    H.eq(s.unread[1].char, "Bankalt", "Bankalt's")
    H.eq(s.unread[1].prof, "Tailoring", "Tailoring")
end)

H.test("crafters: off, only your data or no ForeverArtisan: nothing of another character and no error", function()
    local FM = Load()
    FM.GetSettings().stockOtherChars = false
    local s = FM.BuildSources()
    H.eq(#FM.ProfessionChoices(s), 1, "the setting off: one character's")
    H.eq(#s.profs, 1, "the logged-in character's profession")
    H.eq(s.profs[1].name, "Leatherworking", "as before")
    H.eq(s.byKey["2004"], nil, "no recipe of Bankalt")
    H.eq(s.byKey["2005"], nil, "High Skill waits for your skill (Learn only)")
    FM = Load({ mineOnly = true })
    s = FM.BuildSources()
    H.eq(#s.profs, 1, "Bankalt has no profession data")
    H.eq(s.byKey["2001"].char, "Tester", "your recipes")
    FM = Load({ noArtisan = true })
    s = FM.BuildSources()
    H.eq(#s.crafts, 0, "no crafts without ForeverArtisan")
    H.eq(#s.profs, 0, "no profession data")
    H.eq(#s.unread, 0, "nothing unread")
end)

H.test("crafters: a profession of the dropdown; one saved with a character before 1.164 reads as the profession", function()
    local FM = Load()
    local s = FM.BuildSources()
    local mine, alt = s.byKey["2002"], s.byKey["2004"]
    H.eq(FM.CraftInProf(mine, nil), true, "any profession")
    H.eq(FM.CraftInProf(mine, "LW"), true, "your Leatherworking")
    H.eq(FM.CraftInProf(alt, "LW"), true, "Bankalt's too")
    H.eq(FM.CraftInProf(alt, "Tail"), false, "another profession")
    H.eq(FM.TableProf({ tableProf = "LW" }), "LW", "read: kept")
    H.eq(FM.TableProf({ tableProf = "LW@Bankalt" }), "LW", "an earlier version's Leatherworking (Bankalt)")
    H.eq(FM.TableProf({}), nil, "nothing saved: any profession")
end)

H.test("crafters: the character dropdown: every character by name, the logged-in one by default, the choice kept", function()
    local FM = Load()
    FM.R().charInfo.Aaron = { guid = "Player-1-0000000D", class = "ROGUE", seen = NOW - 5000 }
    local list = FM.CharacterChoices()
    H.eq(Keys(list), "Aaron,Bankalt,Tester", "by name")
    H.eq(list[2].class, "MAGE", "with its class")
    H.eq(FM.TableChar(), "Tester", "nothing saved: the logged-in one")
    H.eq(FM.SetTableChar("Tester"), false, "chosen already: nothing changes")
    H.eq(FM.SetTableChar("Bankalt"), true, "Bankalt chosen")
    H.eq(FM.TableChar(), "Bankalt", "read back")
    H.eq(FM.SetTableChar("all"), true, "All characters")
    H.eq(FM.GetSettings().tableChar, "all", "saved")
    H.eq(FM.SetTableChar("Tester"), true, "back to the logged-in one")
    H.eq(FM.GetSettings().tableChar, nil, "nothing saved for it: whoever is logged in")
    FM.GetSettings().tableChar = "Gone"
    H.eq(FM.TableChar(), "Tester", "a character no longer known: the logged-in one")
end)

-- The two dropdowns of the filter row (ui/table/FilterRow.lua) over Tester's and Bankalt's professions. Returns FM and
-- { prof, char = each its Entries() and Pick(name), draws = how often the list was drawn, tab = the tab shown }
local ONE, ALL = "Any profession (this character)", "Any profession (all characters)"
local function Dropdowns(opts)
    local FM, env = Load(opts)
    UI.Install(env)
    local o = { draws = 0, tab = { id = "latest", crafts = true } }
    FM.TableUI = { CurrentTab = function() return o.tab end }
    FM.TableTipHook = function() end
    FM.TableFromTop = function() end
    FM.RefreshTable = function() o.draws = o.draws + 1 end
    local chunk = assert(loadfile("addons/ForeverFreeMarket/ui/table/FilterRow.lua"))
    setfenv(chunk, env)
    chunk("ForeverFreeMarket", FM)
    FM.sources = FM.BuildSources()
    local function Of(dd)
        local d = { frame = dd }
        -- the entries as "name" or "name*" for the one selected, the titles in brackets
        function d.Entries()
            local out, entries = {}, {}
            dd.fillMenu(dd, {
                CreateRadio = function(_, name, isSelected, choose, value)
                    out[#out + 1] = name .. (isSelected(value) and "*" or "")
                    entries[name] = function() choose(value) end
                end,
                CreateTitle = function(_, text) out[#out + 1] = "[" .. text .. "]" end })
            return out, entries
        end
        function d.Pick(name) select(2, d.Entries())[name]() end
        function d.Selected()
            local found
            for _, name in ipairs((d.Entries())) do
                if name:sub(-1) == "*" then
                    H.eq(found, nil, "one entry is selected")
                    found = name:sub(1, -2)
                end
            end
            return found
        end
        return d
    end
    local f = env.CreateFrame("Frame")
    o.prof, o.char = Of(FM.TableUI.ProfDropdown(f)), Of(FM.TableUI.CharDropdown(f))
    return FM, o
end

H.test("crafters: the profession dropdown starts with the two 'any' entries, this character the default (FRV-1292)", function()
    local FM, o = Dropdowns()
    H.same((o.prof.Entries()), { ONE .. "*", ALL, "Leatherworking", "[Recipes not read yet: open the window once on]",
        "[Tailoring: Bankalt]" }, "the order")
    H.same({ FM.GetSettings().tableProf, FM.TableChar() }, { nil, "Tester" }, "the logged-in character")
    o.prof.Pick(ONE)
    H.same({ FM.GetSettings().tableProf, FM.GetSettings().tableChar, o.draws }, { nil, nil, 0 }, "the one shown again: nothing")
end)

H.test("crafters: an 'any' entry sets both dropdowns, with one draw per click (FRV-1292)", function()
    local FM, o = Dropdowns()
    local s = FM.GetSettings()
    local function Now() return { s.tableProf or "-", FM.TableChar(), o.prof.Selected(), o.char.Selected(), o.draws } end
    o.prof.Pick(ALL)
    H.same(Now(), { "-", "all", ALL, "All characters", 1 }, "all characters: the character dropdown too")
    o.prof.Pick(ONE)
    H.same(Now(), { "-", "Tester", ONE, "Tester", 2 }, "from All characters: the logged-in one")
    H.eq(s.tableChar, nil, "whoever is logged in")
    s.tableChar = "Bankalt"
    o.prof.Pick("Leatherworking")
    H.same(Now(), { "LW", "Bankalt", "Leatherworking", "Bankalt", 3 }, "a profession: the character stays")
    o.prof.Pick(ONE)
    H.same(Now(), { "-", "Bankalt", ONE, "Bankalt", 4 }, "a character already chosen stays")
    o.prof.Pick("Leatherworking")
    o.prof.Pick(ALL)
    H.same(Now(), { "-", "all", ALL, "All characters", 6 }, "from a profession of one character to all of all")
    o.prof.Pick("Leatherworking")
    H.same(Now(), { "LW", "all", "Leatherworking", "All characters", 7 }, "a profession with All characters")
    o.prof.Pick(ONE)
    H.same(Now(), { "-", "Tester", ONE, "Tester", 8 }, "and back to one character")
end)

H.test("crafters: the character dropdown changes the 'any' entry shown, not a profession chosen (FRV-1292)", function()
    local FM, o = Dropdowns()
    H.eq(o.prof.Selected(), ONE, "one character")
    o.char.Pick("All characters")
    H.same({ o.prof.Selected(), o.draws }, { ALL, 1 }, "All characters")
    o.char.Pick(FM.CharacterLabel({ name = "Bankalt", class = "MAGE" }))
    H.same({ o.prof.Selected(), o.draws }, { ONE, 2 }, "Bankalt")
    o.prof.Pick("Leatherworking")
    o.char.Pick("All characters")
    H.same({ o.prof.Selected(), FM.GetSettings().tableProf }, { "Leatherworking", "LW" }, "a profession stays")
end)

H.test("crafters: a saved profession and a saved All characters are kept (FRV-1292)", function()
    local FM, o = Dropdowns()
    local s = FM.GetSettings()
    s.tableProf, s.tableChar = "LW", nil
    H.same({ o.prof.Selected(), o.char.Selected() }, { "Leatherworking", "Tester" }, "a profession")
    s.tableProf, s.tableChar = nil, "all"
    H.same({ o.prof.Selected(), o.char.Selected() }, { ALL, "All characters" }, "All characters")
    s.tableProf = "LW@Bankalt"
    H.eq(o.prof.Selected(), "Leatherworking", "one of a version before 1.164")
    H.same({ s.tableProf, s.tableChar, o.draws }, { "LW@Bankalt", "all", 0 }, "looking at them changes nothing")
end)

H.test("crafters: two dropdowns too wide for the row give up what is too much, neither under 90 px (FRV-1292)", function()
    local FM = Dropdowns()
    local function Pair(prof, char, over) return { FM.NarrowPair(prof, char, over), FM.NarrowPair(char, prof, over) } end
    H.same(Pair(250, 130, 0), { 250, 130 }, "room enough: in full")
    H.same(Pair(250, 130, -20), { 250, 130 }, "room to spare")
    H.same(Pair(250, 130, 40), { 230, 110 }, "half of it each")
    H.same(Pair(250, 130, 100), { 190, 90 }, "the character at its least: the profession gives the rest")
    H.same(Pair(110, 250, 100), { 90, 170 }, "the other way round")
    H.same(Pair(250, 130, 900), { 90, 90 }, "never under 90")
end)

-- The maps of these tests: 1453 Stormwind (a capital) and 1429 Elwynn Forest in the Eastern Kingdoms (1415), 1439
-- Darkshore in Kalimdor (1414)
local MAPS = {
    [1414] = { name = "Kalimdor", mapType = 2, parentMapID = 947 },
    [1415] = { name = "Eastern Kingdoms", mapType = 2, parentMapID = 947 },
    [947] = { name = "Azeroth", mapType = 1, parentMapID = 946 },
    [1439] = { name = "Darkshore", mapType = 3, parentMapID = 1414 },
    [1429] = { name = "Elwynn Forest", mapType = 3, parentMapID = 1415 },
    [1436] = { name = "Westfall", mapType = 3, parentMapID = 1415 },
    [1453] = { name = "Stormwind City", mapType = 3, parentMapID = 1415 },
}

-- One character's row of a product; o: learned, skill, level, learnAll, route
local function CharRow(char, o)
    return { key = "1", learned = o.learned, skillNow = o.skill, learnRoute = o.route, craft = { key = "1", prof = "LW",
        profName = "Leatherworking", char = char, charName = char, charClass = o.class, other = char ~= "Tester" or nil,
        learned = o.learned, skillNow = o.skill, charLevel = o.level, learnAll = o.learnAll, learn = o.learnAll,
        later = o.later } }
end

local function Chars(FM, env, maps)
    env.maps = MAPS
    FM.PlacesReset()
    for char, map in pairs(maps) do
        FM.R().charInfo[char] = FM.R().charInfo[char] or {}
        FM.R().charInfo[char].map = map
    end
end

H.test("crafters: their order: the logged-in one, the better placed one, the higher skill, the name", function()
    local FM, env = Load()
    local function Order(maps, rows)
        Chars(FM, env, maps)
        local _, entries = FM.SortCrafters(rows)
        local names = {}
        for i, e in ipairs(entries) do names[i] = e.name end
        return table.concat(names, ",")
    end
    local known = { learned = true, skill = 200 }
    H.eq(Order({ Bankalt = 1453, Tester = 1429 }, { CharRow("Bankalt", known), CharRow("Tester", known) }), "Tester,Bankalt",
        "the logged-in one first, wherever it is")
    H.eq(Order({ Ann = 1429, Bob = 1453 }, { CharRow("Ann", known), CharRow("Bob", { learned = true, skill = 100 }) }), "Bob,Ann",
        "a craft: the one in a capital city before the higher skill")
    H.eq(Order({ Ann = 1429, Bob = 1439 }, { CharRow("Ann", { learned = true, skill = 100 }), CharRow("Bob", known) }), "Bob,Ann",
        "none in a capital: the higher skill")
    H.eq(Order({ Ann = 1429, Bob = 1439 }, { CharRow("Bob", known), CharRow("Ann", known) }), "Ann,Bob", "the same skill: by name")
    -- a recipe to learn: at the trainer's zone, then its continent, then the rest
    local trainer = { kind = "trainer", mapID = 1429, zone = "Elwynn Forest" }
    local function Learner(char, skill) return CharRow(char, { learned = false, skill = skill, route = trainer }) end
    H.eq(Order({ Ann = 1439, Bob = 1453, Cid = 1429 }, { Learner("Ann", 300), Learner("Bob", 200), Learner("Cid", 100) }),
        "Cid,Bob,Ann", "a trainer in Elwynn Forest: there, then the Eastern Kingdoms, then Kalimdor")
    local ah = { kind = "ah", key = "77" }
    H.eq(Order({ Ann = 1429, Bob = 1453 }, { CharRow("Ann", { learned = false, skill = 300, route = ah }),
        CharRow("Bob", { learned = false, skill = 100, route = ah }) }), "Bob,Ann", "a pattern on the AH: the capital city")
end)

-- FRV-1335: Skill up counts a recipe to learn by the color it has once it can be learned, Over skill level alone says how
-- far above the skill Craft goes, past the cap of the rank too, whose level counts as the recipe's
H.test("crafters: Craft's recipes above the skill: Orange with the cap, over the rank's cap, the rank's level", function()
    local FM, env = Load()
    Chars(FM, env, {})
    FM.SkillUpBands = function(craft) return craft.y, craft.y and craft.y + 15, craft.y and craft.y + 30 end
    local filters = { learn = true, overSkill = true, overSkillCap = 10, overLevel = false, overLevelCap = 5, overRep = false, skillUp = 3 }
    local function Out(skill, cap, level, req, yellow, change)
        local ways = { { kind = "trainer", req = req, level = 0, price = 100 } }
        local row = CharRow("Ann", { learned = false, skill = skill, level = level, learnAll = ways })
        row.craft.learn, row.craft.profName, row.craft.skillCap, row.craft.y = ways, "Tailoring", cap, yellow
        local f = {}
        for k, v in pairs(filters) do f[k] = v end
        for k, v in pairs(change or {}) do f[k] = v end
        return FM.CrafterOut(row, "latest", f)
    end
    H.eq(Out(205, 225, 60, 215, 230), nil, "Soul Pouch: 215 at 205, within 10")
    H.eq(Out(205, 225, 60, 215, 230, { overSkillCap = 5 }), "Over skill level", "a cap of 5")
    H.eq(Out(205, 225, 60, 215, 230, { overSkill = false }), "Over skill level", "the filter off")
    H.eq(Out(205, 225, 60, 200, 190), "Skill up", "learnable now and yellow: Orange leaves it out as before")
    H.eq(Out(205, 225, 60, 215, 210), "Skill up", "learned past its yellow point: not Orange")
    H.eq(Out(205, 225, 60, 215, 210, { skillUp = 2 }), nil, "but Yellow")
    H.eq(Out(205, 225, 60, 215, nil), nil, "its points not known: Orange")
    -- the rank's cap
    H.same({ Out(150, 150, 60, 155, 170, { overSkillCap = 5 }), (Out(150, 150, 60, 160, 170, { overSkillCap = 5 })) }, { nil, "Over skill level" },
        "150 of 150, a cap of 5: up to 155")
    H.same({ Out(150, 150, 60, 300, 310, { overSkillCap = 250, skillUp = 0 }) }, {}, "a cap of 250: all of them")
    H.eq(Out(150, 150, 18, 155, 170), "Over character level", "level 18: Expert asks for 20")
    H.eq(Out(150, 150, 18, 155, 170, { overLevel = true }), nil, "with Over character level: 2 levels are within 5")
    H.eq(Out(140, 150, 18, 150, 170), nil, "up to the rank's cap no rank counts")
    -- Learn asks neither
    local ways = { { kind = "trainer", req = 155, level = 0, price = 100 } }
    local row = CharRow("Ann", { learned = false, skill = 150, level = 18, learnAll = ways })
    row.craft.learn, row.craft.profName, row.craft.skillCap = ways, "Tailoring", 150
    H.eq(FM.CrafterOut(row, "learn", filters), nil, "Learn's list does not change")
end)

H.test("crafters: Craft lists the recipes over the rank's cap too, and its footer says how far it goes (FRV-1335)", function()
    local FM = Load()
    local craft, later, other = { key = "1", craft = {} }, { key = "2", craft = { later = true } }, { key = "3", craft = {} }
    local trade = { crafts = { craft }, learn = { later, other } }
    H.same({ FM.CrafterSource(trade, "latest") }, { { craft, later } }, "Craft: its rows and the later ones")
    H.eq(#FM.CrafterSource(trade, "learn"), 2, "Learn's as before")
    H.eq(#trade.crafts, 1, "the pass's own list is not changed")
    FM.sources = { profs = { { char = "Ann", short = "TA", value = "TA", skill = 205 }, { char = "Bob", short = "TA", value = "TA", skill = 295 } } }
    local on = { learn = true, overSkill = true, overSkillCap = 10 }
    H.same({ FM.CraftSkillNote(on, "Ann", "TA"), FM.CraftSkillNote(on, "Bob", "TA"), FM.CraftSkillNote(on, "Ann") },
        { "up to skill 215", "up to skill 300", "up to 10 over your skill" }, "one profession, never past 300, any")
    H.same({ FM.CraftSkillNote({ learn = true, overSkill = false }, "Ann", "TA"), FM.CraftSkillNote({ learn = true, overSkill = false }, "Ann"),
        FM.CraftSkillNote({ learn = false, overSkill = true, overSkillCap = 10 }, "Ann", "TA") }, { "up to skill 205" }, "the filters off")
end)

H.test("crafters: All characters: each is judged by the tab's filters at its own skill, level and standing", function()
    local FM, env = Load()
    Chars(FM, env, {})
    local filters = { learn = true, overSkill = true, overSkillCap = 10, overLevel = false, overLevelCap = 5, overRep = false,
        learnOverRep = false, skillUp = 0 }
    local function Way(req, level, rep) return { { kind = "trainer", req = req, level = level, price = 100, repReq = rep } } end
    local function Names(rows, tabId, char, prof)
        for _, row in ipairs(rows) do row.variants = rows end
        local row, why = FM.CrafterRow(rows[1], tabId or "learn", filters, char or "all", prof)
        if not row or why then return nil, why end
        local names = {}
        for i, e in ipairs(FM.RowCrafters(row, tabId or "learn")) do names[i] = e.name end
        return table.concat(names, ",")
    end
    local function Ann(o) return CharRow("Ann", o) end
    local function Bob(o) return CharRow("Bob", o) end
    local function L(skill, level, ways) return { learned = false, skill = skill, level = level, learnAll = ways } end
    H.eq(Names({ Ann(L(200, 60, Way(205, 0))), Bob(L(180, 60, Way(205, 0))) }), "Ann", "the skill cap of 10: Bob at 180 is 25 short")
    H.eq(Names({ Ann(L(200, 40, Way(200, 45))), Bob(L(200, 60, Way(200, 45))) }), "Bob", "level 45: Ann is 40")
    H.eq(Names({ Ann(L(200, nil, Way(200, 45))), Bob(L(200, 60, Way(200, 45))) }), "Ann,Bob", "a level not known is no limit")
    local row, why = Names({ Ann(L(100, 60, Way(200, 0))), Bob(L(120, 60, Way(200, 0))) })
    H.eq(row, nil, "nobody passes")
    H.eq(why, "Over skill level", "the filter that left it out")
    row, why = Names({ Ann(L(200, 40, Way(200, 46))) })
    H.same({ row, why }, { nil, "Over character level" }, "the level alone")
    row, why = Names({ Ann(L(100, 40, Way(200, 46))) })
    H.same({ row, why }, { nil, "Over skill level, Over character level" }, "both")
    -- a standing one of them has
    FM.RepLocked = function(craft) return craft.char == "Ann" end
    H.eq(Names({ Ann(L(200, 60, Way(200, 0))), Bob(L(200, 60, Way(200, 0))) }), "Bob", "the reputation: Ann lacks it")
    FM.RepLocked = nil
    -- Exclude BoP (FRV-1282): nobody passes, and the reason is the one that alone leaves somebody out
    filters.learnNoBop = true
    FM.BopDrop = function() return true end
    row, why = Names({ Ann(L(300, 60, Way(200, 0))), Bob(L(100, 60, Way(200, 0))) })
    H.same({ row, why }, { nil, "Exclude BoP" }, "Ann passes the rest")
    row, why = Names({ Ann(L(100, 60, Way(200, 0))), Bob(L(300, 60, Way(200, 0))) })
    H.same({ row, why }, { nil, "Exclude BoP" }, "Bob does, Ann is short of skill")
    row, why = Names({ Ann(L(100, 60, Way(200, 0))), Bob(L(100, 60, Way(200, 0))) })
    H.same({ row, why }, { nil, "Over skill level" }, "both short of skill: that filter's row")
    H.eq(Names({ Ann(L(300, 60, Way(200, 0))) }, "latest"), "Ann", "Craft does not read it")
    filters.learnNoBop = false
    H.eq(Names({ Ann(L(300, 60, Way(200, 0))) }), "Ann", "unchecked")
    FM.BopDrop = nil
    -- Craft: who knows it before who would learn it
    local knows = { learned = true, skill = 150 }
    H.eq(Names({ Ann(L(300, 60, Way(200, 0))), Bob(knows) }, "latest"), "Bob", "Craft: Bob knows it")
    H.eq(Names({ Ann(L(300, 60, Way(200, 0))), Bob(knows) }, "learn"), nil, "Learn: nothing to learn, Bob knows it")
    H.eq(Names({ Ann(L(300, 60, Way(200, 0))), Bob(knows) }, "learn", "Ann"), "Ann", "Ann chosen: Ann can learn it")
    H.eq(Names({ Ann(L(300, 60, Way(200, 0))), Bob(knows) }, "latest", "Bob"), "Bob", "Bob chosen: Bob crafts it")
    H.same({ Names({ Ann(knows), Bob(knows) }, "latest", "Cid") }, { nil, "Character" }, "another one chosen: no row")
    H.same({ Names({ Ann(knows), Bob(knows) }, "latest", "all", "Tail") }, { nil, "Profession" }, "another profession chosen")
end)

H.test("crafters: the Character column's text for one, two and more characters, the tooltip's lines", function()
    local FM, env = Load()
    env._G = env._G or env
    env.LOCALIZED_CLASS_NAMES_MALE = { HUNTER = "Hunter", MAGE = "Mage" }
    local function E(name, class, level, skill, learned)
        return { name = name, class = class, level = level, prof = "Cooking", skill = skill, learned = learned }
    end
    local elf, sha, ret = E("Elfiehu", "HUNTER", 60, 300), E("Shapri", "MAGE", 45, 225), E("Retribae", nil, nil, nil)
    H.eq(FM.CraftersText({ elf }), "Elfiehu", "one")
    H.eq(FM.CraftersText({ sha, elf }), "Shapri, Elfiehu", "two")
    H.eq(FM.CraftersText({ sha, elf, ret }), "Shapri and 2 more", "three")
    H.eq(FM.CraftersText({}), nil, "none")
    H.same(FM.CraftersLines({ elf }), { "Can be learned by Elfiehu (level 60 Hunter, Cooking 300)" }, "one character: one line")
    H.same(FM.CraftersLines({ elf, sha, ret }), { "Can be learned by", "Elfiehu · level 60 Hunter · Cooking 300",
        "Shapri · level 45 Mage · Cooking 225", "Retribae · Cooking" }, "one line each")
    H.eq(FM.CraftersLines({ E("Elfiehu", "HUNTER", 60, 300, true), sha })[1], "Can be crafted by", "a recipe known")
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

---------------------------------------------------------------- the prices of a craft's materials (trade/calc/)

local CALC_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "trade/sources/",
    "trade/calc/", "trade/Crafters.lua" }

-- Light Hide ("783") at 10c on the AH; Cured Light Hide ("4231") and Heavy Thread ("4300") at 50s each. Tester knows
-- the Cured Light Hide recipe, Bankalt the Heavy Thread one (both from one hide); each crafts a product of both:
-- Tester's Belt ("2300"), Bankalt's Boots ("2400")
H.test("crafters: a craft's materials are crafted only from its own character's recipes", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", CALC_FILES)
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
    FM.RequestPass("refresh")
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
    "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE }

H.test("crafters: Picks' steps of another character's recipe start with that character", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", PICK_FILES)
    FM.InitializeSavedData()
    local text = FM.PickStepsText({ steps = { "buy 3 Wool Cloth", "make 3", "list 3" }, char = "Bankalt" })
    H.eq(text:find("Next on Bankalt: buy 3 Wool Cloth", 1, true), 1, "the character first, the step as it is: " .. text)
    text = FM.PickStepsText({ steps = { "buy 3 Wool Cloth", "make 3" } })
    H.eq(text:find("Next: buy 3 Wool Cloth", 1, true), 1, "your own: " .. text)
end)

H.test("crafters: the Character column right after the name, on Picks after Type, also with one character", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", PICK_FILES)
    FM.InitializeSavedData()
    local T = FM.TableUI
    local craft, learn, picks = T.TAB_BY_ID.latest, T.TAB_BY_ID.learn, T.TAB_BY_ID.picks
    H.eq(craft.columns[2].title, "Character", "Craft")
    H.eq(learn.columns[2].title, "Character", "Learn")
    H.same({ picks.columns[3].title, picks.columns[4].title }, { "Type", "Character" }, "Picks")
    H.eq(T.ShownCount(craft), #craft.columns, "always shown")
    FM.GetSettings().tableProf = "LW"
    H.eq(T.ShownCount(craft), #craft.columns, "with a profession chosen too")
    H.eq(T.ShownCount(learn), #learn.columns - 1, "Learn: only Profession hidden then")
    for _, tab in ipairs({ craft, learn, picks, T.TAB_BY_ID.farm }) do
        local width = 0
        for _, col in ipairs(tab.columns) do width = width + col.width end
        H.eq(width <= 932, true, tab.id .. ": the columns fit the window: " .. width)
    end
end)

H.test("crafters: one product of two characters is one row of Craft and Learn, its first character's", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", PICK_FILES)
    FM.InitializeSavedData()
    FM.IsExcluded = function() return false end
    local T = FM.TableUI
    local function Known(char, skill)
        local row = CharRow(char, { learned = true, skill = skill })
        row.key, row.craft.key, row.profit, row.p1g = "5", "5", 100, 10
        return row
    end
    local a, b = Known("Ann", 100), Known("Bob", 200)
    a.variants = { a, b }
    b.variants = a.variants
    FM.trade = { crafts = { a }, learn = {} }
    H.eq(#T.BuildRows(T.TAB_BY_ID.latest, true), 0, "the logged-in character has no such recipe")
    FM.GetSettings().tableChar = "all"
    local rows = T.BuildRows(T.TAB_BY_ID.latest, true)
    H.eq(#rows, 1, "All characters: one row")
    H.eq(rows[1], b, "the higher skill's")
    H.eq(T.TAB_BY_ID.latest.columns[2].text(rows[1]), "Bob, Ann", "both named, in their order")
end)

H.test("crafters: Learn keeps another character's recipe by that character's level, an unknown one counts as none", function()
    local function Kept(level, rows)
        local FM, env = H.LoadAddon("addons/ForeverFreeMarket", PICK_FILES)
        FM.InitializeSavedData()
        env.UnitLevel = function() return level end
        FM.IsExcluded = function() return false end
        FM.trade = { learn = rows }
        FM.GetSettings().tableChar = "all"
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
