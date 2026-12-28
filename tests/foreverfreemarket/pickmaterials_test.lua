-- ForeverFreeMarket trade/PickMaterials.lua and ui/PickTips.lua: what a craft pick has and needs of each material (FRV-1211), on the
-- maintainer's case of tests/lib/pickworld.lua. Rules:
--   * the tooltip's first line says how many crafts there is everything for and what is missing, with where to get it, or what
--     is still to craft; "You have everything for 10." when all is there
--   * a line per material, have/need for the crafts left, the materials of one the plan crafts under it; green when it is all
--     there, else what is missing and what to do, "enough for 8" when it is enough for fewer crafts, red when the AH has too few
--   * have: only the units of this pick, in the bags, the bank and the mail. One that is gone does not count, one of another
--     pick neither, and two picks together never have more than there is
--   * what one craft takes stands in the grey notes of Extended Materials tooltip

local H = require("harness")
local W = require("pickworld")

local HIDE, SALT, CURED, LEATHER, BRACERS, OTHER = W.HIDE, W.SALT, W.CURED, W.LEATHER, W.BRACERS, W.OTHER

-- The materials of a pick, "  Salt 0/9 buy 9 at Edna Mullby", by the lines of FM.PickMaterials
local function Table(w, key)
    local pick, out = w.Pick(key), {}
    local now = w.FM.PickMaterials(pick)
    for i, l in ipairs(now and now.lines or {}) do
        local todo = w.Plain(table.concat(w.FM.PickLineTodo(pick, l, now.runs), ", "))
        out[i] = string.format("%s%s %d/%d%s", ("  "):rep(l.depth), W.NAME[l.key], l.have, l.need, todo ~= "" and " " .. todo or "")
    end
    return out
end

local function Line(w, key, item)
    for _, l in ipairs(Table(w, key)) do
        if l:find("^%s*" .. W.NAME[item] .. " ") then return (l:gsub("^%s+", "")) end
    end
end

local function Can(w, key) return w.Plain(w.FM.PickCanMakeText(w.Pick(key))) end

-- The tooltip's Materials section, the cells of a line split by " | "; raw: with its colors. extended: with the grey notes
local function Tip(w, extended, raw)
    local lines, pick = {}, w.Pick()
    w.FM.TipPickMaterials({ fmView = { on = { materials = true }, materialNotes = extended }, AddLine = function(_, text)
        text = text:gsub("|TInterface\\AddOns.-|t", "\t"):gsub("|T.-|t", "\t")
        if not raw then text = w.Plain(text) end
        lines[#lines + 1] = (text:gsub("^\t+", ""):gsub("\t+", " | "))
    end }, pick.row, pick)
    return lines
end

H.test("pick materials: the maintainer's case, before and after the 9 Salt and the 3 cured hides", function()
    local w = W.World({ bags = W.Bags(), amount = 10 })
    H.eq(Can(w), "You can make 8 of 10 now. Missing: 9 Salt (Edna Mullby, Trade District)", "the first line")
    H.same(Table(w), { "Heavy Leather 80/80", "Cured Heavy Hide 17/20 craft 3, enough for 8", "  Heavy Hide 3/3", "  Salt 0/9 buy 9 at Edna Mullby",
        "Small Lustrous Pearl 40/40", "Raptor Hide 10/10", "Large Fang 40/40" }, "the table of the ticket")
    H.eq(w.FM.PickLimit(w.Pick()), nil, "no warning")
    w.FM.AcceptPick(BRACERS)
    w.Vendor(SALT, 9)
    H.eq(Can(w), "You can make 8 of 10 now. Still to craft: 3 Cured Heavy Hide", "a half made material is not there yet")
    H.eq(Line(w, nil, SALT), "Salt 9/9", "the salt is there")
    w.Make(CURED, 1)
    H.same({ Can(w), Line(w, nil, CURED), Line(w, nil, SALT) }, { "You can make 9 of 10 now. Still to craft: 2 Cured Heavy Hide",
        "Cured Heavy Hide 18/20 craft 2, enough for 9", "Salt 6/6" }, "one cured: its materials are those of the 2 left")
    w.Make(CURED, 2)
    H.eq(Can(w), "You have everything for 10.", "all there")
    H.same(Table(w), { "Heavy Leather 80/80", "Cured Heavy Hide 20/20", "Small Lustrous Pearl 40/40", "Raptor Hide 10/10", "Large Fang 40/40" }, "nothing to do")
end)

H.test("pick materials: the section of the tooltip as it is drawn, its colors and its notes", function()
    local w = W.World({ bags = W.Bags(), amount = 10 })
    local M = function(c) return w.Plain(w.FM.MoneyShort(c)) end
    local lines = Tip(w)
    H.eq(lines[2], "Materials for 10 crafts", "the header")
    H.same({ lines[3], lines[4], lines[5], lines[6] }, { "Heavy Leather | 80/80 | " .. M(359), "Cured Heavy Hide | 17/20 | " .. M(1135) .. " | craft 3, enough for 8",
        "Heavy Hide | 3/3 | " .. M(1000), "Salt | 0/9 | " .. M(45) .. " | buy 9 at Edna Mullby" }, "its lines")
    local raw = table.concat(Tip(w, false, true), "\n")
    H.eq(raw:find("|cFF33FF6680/80|r", 1, true) ~= nil, true, "green: all there")
    H.eq(raw:find("|cFFFF993317/20|r", 1, true) ~= nil, true, "orange: some missing")
    H.eq(raw:find("per craft", 1, true), nil, "without the extended notes nothing says what one craft takes")
    local notes = Tip(w, true)
    H.eq(notes[4], "8 per craft, AH; your 80", "extended: what one craft takes, the source, whose units")
    -- the AH cannot give what is missing: red
    local bags = W.Bags()
    bags[CURED], bags[HIDE], bags[SALT] = 0, 0, 60
    w = W.World({ bags = bags, amount = 10, list = { [CURED] = {} } })
    w.Search(HIDE, {})
    H.eq(w.FM.PickLimit(w.Pick()) and w.FM.PickLimit(w.Pick()).key, HIDE, "no Heavy Hide listed")
    H.eq(table.concat(Tip(w, false, true), "\n"):find("|cFFFF55550/20|r", 1, true) ~= nil, true, "red")
end)

H.test("pick materials: after some crafts the numbers are those of the crafts left", function()
    local bags = W.Bags()
    bags[CURED] = 20
    local w = W.World({ bags = bags, amount = 10 })
    w.FM.AcceptPick(BRACERS)
    w.Make(BRACERS, 4)
    H.eq(Can(w), "You have everything for the 6 left.", "the first line")
    H.same(Table(w), { "Heavy Leather 48/48", "Cured Heavy Hide 12/12", "Small Lustrous Pearl 24/24", "Raptor Hide 6/6", "Large Fang 24/24" }, "for 6")
    w.Make(BRACERS, 6)
    H.same({ w.FM.PickMaterials(w.Pick()), w.FM.PickCanMakeText(w.Pick()) }, {}, "all made: no table, no line")
    H.eq(#Tip(w), 0, "and no section")
end)

H.test("pick materials: on the way and in the mailbox it is there, sold it is not", function()
    local w = W.World({ bags = { [CURED] = 20, [W.PEARL] = 40, [W.RAPTOR] = 10, [W.FANG] = 40 }, amount = 10 })
    w.FM.AcceptPick(BRACERS)
    H.same({ Can(w), Line(w, nil, LEATHER) }, { "You can make 0 of 10 now. Missing: 80 Heavy Leather (AH)", "Heavy Leather 0/80 buy 80 up to 3s 59c" }, "none")
    w.Buy(LEATHER, 50)
    H.same({ Can(w), Line(w, nil, LEATHER) }, { "You can make 6 of 10 now. Missing: 30 Heavy Leather (AH)", "Heavy Leather 50/80 buy 30 up to 3s 59c, enough for 6" }, "50 bought")
    w.Buy(LEATHER, 30)
    H.eq(Line(w, nil, LEATHER), "Heavy Leather 80/80", "all bought, still in the mail")
    w.Collect()
    H.eq(Can(w), "You have everything for 10.", "in the bags")
    w.Bags({ [LEATHER] = -16 })
    H.same({ Can(w), Line(w, nil, LEATHER) }, { "You can make 8 of 10 now. Missing: 16 Heavy Leather (AH)", "Heavy Leather 64/80 buy 16 up to 3s 59c, enough for 8" },
        "16 sold: to buy again")
end)

H.test("pick materials: two picks of the same leather count their own units, never more than there is", function()
    local belts = W.Row(OTHER)
    belts.sell, belts.usual, belts.profit = 3000, 3000, 3000 * 0.95 - belts.cost
    for _, there in ipairs({ 0, 30, 80, 100, 137 }) do
        local bags = W.Bags()
        bags[CURED], bags[LEATHER] = 20, there
        local w = W.World({ bags = bags, amount = 10, rows = { W.Row(BRACERS, true), belts } })
        local function Have(key) return w.FM.PickMaterials(w.Pick(key)).lines[1].have end
        w.FM.AcceptPick(BRACERS)
        w.Wait(700)
        w.Plan()
        H.eq(w.Pick(OTHER) ~= nil, true, "both are picks")
        H.eq(Have(BRACERS), math.min(80, there), there .. " there: the first pick's")
        H.eq(Have(BRACERS) + Have(OTHER), math.min(there, 80 + w.FM.PickMaterials(w.Pick(OTHER)).lines[1].need), there .. ": together no more than there is")
        w.FM.AcceptPick(OTHER)
        w.Wait(2)
        w.Buy(LEATHER, 10)
        w.Collect()
        H.eq(Have(BRACERS) + Have(OTHER) <= there + 10, true, there .. " and 10 bought: each once")
        w.Bags({ [LEATHER] = -math.min(20, there) })
        H.eq(Have(BRACERS) + Have(OTHER) <= w.bags[LEATHER], true, there .. ": some sold again, each once")
    end
end)

H.test("pick materials: one that is bought and crafted in part counts both", function()
    -- 10 of the 20 cured hides there, 12 on the AH ready made of which the plan takes 4, 6 to cure
    local bags = W.Bags()
    bags[CURED], bags[HIDE] = 10, 0
    local w = W.World({ bags = bags, amount = 10, list = { [CURED] = { { 500, 12 } } } })
    w.FM.AcceptPick(BRACERS)
    H.same({ Line(w, nil, CURED), Line(w, nil, HIDE), Line(w, nil, SALT) }, { "Cured Heavy Hide 10/20 craft 6, buy 4 up to 5s 00c, enough for 5",
        "Heavy Hide 0/6 buy 6 up to 10s 00c", "Salt 0/18 buy 18 at Edna Mullby" }, "4 to buy, 6 to cure")
    w.Buy(CURED, 4, 500)
    H.eq(Line(w, nil, CURED), "Cured Heavy Hide 14/20 craft 6, enough for 7", "bought")
    w.Buy(HIDE, 6)
    w.Vendor(SALT, 18)
    w.Collect()
    w.Make(CURED, 6)
    H.eq(Line(w, nil, CURED), "Cured Heavy Hide 20/20", "cured")
end)

H.test("pick materials: a pick saved by an earlier version has the table too", function()
    local w = W.World({ bags = W.Bags(), amount = 10 })
    w.FM.AcceptPick(BRACERS)
    local saved = w.FM.FrozenCopy(w.FM.FrozenPickEntry(BRACERS).pick)
    saved.cut, saved.limit, saved.amountShort = nil, nil, nil
    w.FM.trade.picks = { saved }
    w.FM.LinksStale()
    H.same({ Can(w), Line(w, nil, CURED) }, { "You can make 8 of 10 now. Missing: 9 Salt (Edna Mullby, Trade District)", "Cured Heavy Hide 17/20 craft 3, enough for 8" },
        "the same")
end)
