-- ForeverFreeMarket trade/PickSteps.lua, its section in the tooltip (ui/PickTips.lua) and the row's line (ui/table/PicksRow.lua):
-- what to do for a pick, step by step (FRV-1213), on the maintainer's case of tests/lib/pickworld.lua. Rules:
--   * the steps in their order, each done by what you did, at once: bought, taken from the mail, crafted, station placed, listed.
--     The first one that is not done is the next
--   * a craft step per material the plan makes, the ones others need first; a station that a material needs is named in its step
--   * the mailbox only while materials of this pick wait there, "Look in the mailbox" while it was not read this session
--   * the camp features' cooldown stands in the step it stops
--   * at most 8 lines; the row says what is next and what follows
--   * a pick frozen by an earlier version has them too; flips, vendor flips, Stock picks and recipes to learn have their own

local H = require("harness")
local W = require("pickworld")

local HIDE, SALT, CURED, LEATHER, BRACERS = W.HIDE, W.SALT, W.CURED, W.LEATHER, W.BRACERS
local MARK = { done = "v ", next = "> ", later = "  " }

-- The section's lines, "v " before one that is done, "> " before the next one
local function Steps(w, pick)
    local out = {}
    for i, l in ipairs(w.FM.PickStepLines(w.FM.PickSteps(pick or w.Pick()), 8)) do
        out[i] = MARK[l.state] .. w.Plain(l.text) .. (l.hint and " " .. l.hint or "") .. (l.note and " " .. l.note or "")
    end
    return out
end
local function Row(w, pick) return w.Plain(w.FM.PickStepsText(pick or w.Pick())) end

local RACK = "279941"
-- The bracers and the cured hides need a Tanning Rack, which is in the bags; left: the minutes the camp features' cooldown has left
local function Rack(w, minutes, mat)
    local FM = w.FM
    FM.R().names[RACK] = "Tanning Rack"
    if not w.bags[RACK] then w.Bags({ [RACK] = 1 }) end
    FM.CampCooldownLeft = function() return minutes and minutes * 60 or nil end
    for _, p in ipairs({ w.Pick(), FM.FrozenPickEntry(BRACERS) and FM.FrozenPickEntry(BRACERS).pick }) do
        p.stations = { { key = RACK, name = "Tanning Rack", how = "held", mat = mat } }
    end
end

H.test("pick steps: the maintainer's case, each step ticked off as it is done, without a new plan", function()
    local w = W.World({ bags = { [HIDE] = 3, [CURED] = 17 }, amount = 10 })
    w.FM.AcceptPick(BRACERS)
    Rack(w)
    local LIST = "  List 10 at 1g 50s for 8h"
    H.same(Steps(w), { "> Buy 80 Heavy Leather and 3 more on the AH (Shift+LMB sends them to the sniper)", "  Buy 9 Salt at Edna Mullby (Trade District)",
        "  Craft 3 Cured Heavy Hide", "  Place your Tanning Rack", "  Craft 10 Barbaric Bracers", LIST }, "all to do")
    w.Buy(LEATHER, 80)
    w.Buy(W.PEARL, 40)
    w.Buy(W.FANG, 40)
    w.Buy(W.RAPTOR, 10)
    H.same(Steps(w), { "v Buy the materials on the AH", "> Buy 9 Salt at Edna Mullby (Trade District)", "  Take 80 Heavy Leather and 3 more from the mailbox",
        "  Craft 3 Cured Heavy Hide", "  Place your Tanning Rack", "  Craft 10 Barbaric Bracers", LIST }, "the AH's are bought: they wait in the mail")
    w.Vendor(SALT, 9)
    H.same(Steps(w), { "v Buy the materials", "> Take 80 Heavy Leather and 3 more from the mailbox", "  Craft 3 Cured Heavy Hide", "  Place your Tanning Rack",
        "  Craft 10 Barbaric Bracers", LIST }, "the salt too")
    H.eq(Row(w), "Frozen: Next: take 80 Heavy Leather and 3 more from the mailbox  >  craft 3 Cured Heavy Hide  >  +3 steps", "the row")
    w.Collect()
    H.same(Steps(w), { "v Buy the materials", "v Take the materials from the mailbox", "> Craft 3 Cured Heavy Hide", "  Place your Tanning Rack",
        "  Craft 10 Barbaric Bracers", LIST }, "taken")
    w.Make(CURED, 1)
    H.eq(Steps(w)[3], "> Craft 2 more Cured Heavy Hide", "1 of 3 cured")
    w.Make(CURED, 2)
    H.same(Steps(w), { "v Buy the materials", "v Take the materials from the mailbox", "v Craft 3 Cured Heavy Hide", "> Place your Tanning Rack",
        "  Craft 10 Barbaric Bracers", LIST }, "cured")
    w.FM.StationPlaced = function(key) return key == RACK and w.FM.Now() + 800 or nil end
    H.same({ Steps(w)[4], Steps(w)[5] }, { "v Place your Tanning Rack", "> Craft 10 Barbaric Bracers" }, "placed")
    w.Make(BRACERS, 4)
    H.eq(Steps(w)[5], "> Craft 6 more Barbaric Bracers", "4 made")
    w.Make(BRACERS, 6)
    local last = Steps(w)
    H.same({ last[5], last[6] }, { "v Craft 10 Barbaric Bracers", "> List 10 at 1g 50s for 8h" }, "all made: only the listing is left")
    H.eq(Row(w):find("list 10 at 1g 50s for 8h", 1, true) ~= nil, true, "the row: " .. Row(w))
    table.insert(w.FM.R().posts, table.concat({ w.FM.Stamp(w.env.clock), w.FM.PlayerName(), BRACERS, "a", "bke" }, ","))
    w.FM.PickPosted(BRACERS)
    H.eq(w.FM.PickSteps(w.Pick()).next, nil, "listed: nothing left to do")
end)

H.test("pick steps: all in the bags: it starts with the craft step; no word of a mailbox with nothing for it", function()
    local bags = W.Bags()
    bags[SALT] = 9
    local w = W.World({ bags = bags, amount = 10 })
    H.same(Steps(w), { "> Craft 3 Cured Heavy Hide", "  Craft 10 Barbaric Bracers", "  List 10 at 1g 50s for 8h" }, "the steps")
    H.eq(Row(w), "Next: craft 3 Cured Heavy Hide  >  craft 10 Barbaric Bracers  >  +1 step", "the row")
    -- something else waits there: nothing of this pick
    w.inbox[1] = { W.OTHER, 5, sent = w.env.clock }
    w.Collect(true)
    H.eq(H.Steps(w.FM, w.Pick(), "mail"), "", "no mail step")
end)

H.test("pick steps: a mailbox not read this session: look there, not that it is there", function()
    local w = W.World({ bags = { [CURED] = 20, [W.PEARL] = 40, [W.RAPTOR] = 10, [W.FANG] = 40 }, amount = 10, unread = true })
    w.FM.AcceptPick(BRACERS)
    H.eq(H.Steps(w.FM, w.Pick(), "mail"), "", "nothing known of it")
    w.Buy(LEATHER, 80)
    H.eq(H.Steps(w.FM, w.Pick(), "mail"), "Look in the mailbox for 80 Heavy Leather", "bought, the mailbox not read")
    w.Collect(true)
    H.eq(H.Steps(w.FM, w.Pick(), "mail"), "Take 80 Heavy Leather from the mailbox", "seen there")
end)

H.test("pick steps: the camp features' cooldown in the step it stops, a material's own station in its step", function()
    local bags = W.Bags()
    bags[SALT] = 9
    local w = W.World({ bags = bags, amount = 10 })
    w.FM.AcceptPick(BRACERS)
    Rack(w, 36.4)
    H.same(Steps(w), { "> Craft 3 Cured Heavy Hide", "  Place your Tanning Rack (ready in 37 min)", "  Craft 10 Barbaric Bracers", "  List 10 at 1g 50s for 8h" },
        "the pick's own craft needs it")
    Rack(w, 36.4, CURED)
    H.same(Steps(w), { "> Craft 3 Cured Heavy Hide at your Tanning Rack (ready in 37 min)", "  Craft 10 Barbaric Bracers", "  List 10 at 1g 50s for 8h" },
        "only the cured hides do")
    Rack(w, nil, CURED)
    H.eq(Steps(w)[1], "> Craft 3 Cured Heavy Hide at your Tanning Rack", "no cooldown")
    -- the note of that cooldown under Confidence goes while the step has it
    w.FM.CampReasons = function() return { { "h", "Confidence", "conf" }, { "n", "The camp features are on cooldown for 37 min", camp = true }, { "n", "else" } } end
    Rack(w, 36.4)
    H.eq(#w.FM.TipPickReasons({ fmView = { on = {} } }, w.Pick()), 2, "said once")
    H.eq(#w.FM.TipPickReasons({ fmView = { on = { steps = false } } }, w.Pick()), 3, "What to do switched off: it stays")
end)

H.test("pick steps: a station none is to be had of has no step, also with the cooldown running", function()
    for _, minutes in ipairs({ false, 36.4 }) do
        for _, how in ipairs({ "none", "short" }) do -- (short: one is there, the skill to place it is missing)
            local bags = W.Bags()
            bags[SALT], bags[RACK] = 9, how == "short" and 1 or nil
            local w = W.World({ bags = bags, amount = 10 })
            w.FM.CampCooldownLeft = function() return minutes and minutes * 60 or nil end
            w.Pick().stations = { { key = RACK, name = "Tanning Rack", how = how, short = how == "short" or nil } }
            H.same(Steps(w), { "> Craft 3 Cured Heavy Hide", "  Craft 10 Barbaric Bracers", "  List 10 at 1g 50s for 8h" }, how .. ", cooldown " .. tostring(minutes))
        end
    end
end)

H.test("pick steps: a tool the plan buys is ticked off once you have one, any that will do", function()
    local HAMMER, MITHRIL = "5956", "9900"
    local bags = W.Bags()
    bags[SALT] = 9
    local w = W.World({ bags = bags, amount = 10 })
    w.FM.sources.byKey[BRACERS].toolItems = { ["Blacksmith Hammer"] = { tonumber(HAMMER), tonumber(MITHRIL) } }
    w.FM.R().names[HAMMER] = "Blacksmith Hammer"
    w.FM.AcceptPick(BRACERS)
    w.Pick().toolsToBuy, w.Pick().buyTools = { "Blacksmith Hammer" }, { "Blacksmith Hammer" }
    H.same({ Steps(w)[1], Steps(w)[2] }, { "> Buy Blacksmith Hammer", "  Craft 3 Cured Heavy Hide" }, "to buy")
    H.eq(Row(w), "Frozen: Next: buy Blacksmith Hammer  >  craft 3 Cured Heavy Hide  >  +2 steps", "the row")
    w.Buy(HAMMER, 1, 18)
    H.same({ Steps(w)[1], Steps(w)[2], Steps(w)[3] }, { "v Buy Blacksmith Hammer", "> Take 1 Blacksmith Hammer from the mailbox", "  Craft 3 Cured Heavy Hide" }, "it waits in the mail")
    w.Collect()
    H.same({ Steps(w)[1], Steps(w)[2] }, { "v Buy Blacksmith Hammer", "> Craft 3 Cured Heavy Hide" }, "taken")
    w.Bags({ [HAMMER] = -1 })
    H.eq(Steps(w)[1], "> Buy Blacksmith Hammer", "sold again")
    w.Bags({ [MITHRIL] = 1 })
    H.eq(Steps(w)[1], "v Buy Blacksmith Hammer", "another hammer will do")
    -- a skill-up or a vendor drops the recipes until the next pass
    w.FM.sources = nil
    H.same({ Steps(w)[1], Steps(w)[2] }, { "v Buy Blacksmith Hammer", "> Craft 3 Cured Heavy Hide" }, "the recipes dropped: still there")
    w.Pick().row = nil
    H.same({ Steps(w)[1], Steps(w)[2] }, { "v Buy Blacksmith Hammer", "> Craft 3 Cured Heavy Hide" }, "without its row too, as after a /reload")
    -- the plan keeps the items with the pick: no recipe was ever built this session
    local known = w.FM.KnownCraft
    w.FM.KnownCraft = function() return nil end
    H.eq(Steps(w)[1], "> Buy Blacksmith Hammer", "a pick of an earlier version waits for the recipes")
    w.Pick().toolItems = { ["Blacksmith Hammer"] = { tonumber(HAMMER), tonumber(MITHRIL) } }
    H.eq(Steps(w)[1], "v Buy Blacksmith Hammer", "one of this version does not")
    w.FM.KnownCraft = known
end)

H.test("pick steps: nothing is ticked off or loses its station while the recipes are not there", function()
    local bags = W.Bags()
    bags[SALT] = 9
    local w = W.World({ bags = bags, amount = 10 })
    w.FM.AcceptPick(BRACERS)
    Rack(w)
    w.FM.sources.byKey[CURED].stations = { { name = "Tanning Rack" } } -- (the hides need the bracers' station too)
    local all = { "> Place your Tanning Rack", "  Craft 3 Cured Heavy Hide at your Tanning Rack", "  Craft 10 Barbaric Bracers", "  List 10 at 1g 50s for 8h" }
    H.same(Steps(w), all, "as built")
    w.FM.sources, w.Pick().row = nil, nil
    H.same(Steps(w), all, "a skill-up dropped them")
    -- a saved plan shown before the first pass: what a craft takes is not known yet
    w.FM.PickMaterials = function() return nil end
    H.same(Steps(w), all, "the hides are not ticked off")
    w = W.World({ bags = { [HIDE] = 3, [CURED] = 17 }, amount = 10 })
    w.FM.AcceptPick(BRACERS)
    w.Buy(LEATHER, 80)
    w.FM.PickMaterials = function() return nil end
    for _, text in ipairs(Steps(w)) do H.eq(text:find("mailbox", 1, true), nil, "what waits in the mail is not taken: " .. text) end
end)

H.test("pick steps: an accepted recipe to learn, learned: its crafts go on and are ticked off", function()
    local w = W.World({ bags = W.Bags(), amount = 10 })
    local FM = w.FM
    FM.AcceptPick(BRACERS)
    w.Vendor(SALT, 9)
    local p = w.Pick()
    p.kind, p.from = "learn", "learn"
    table.insert(p.steps, 1, "learn it from Wolfgang (1g)")
    for _, at in ipairs({ "useStep", "buyStep", "makeStep" }) do p[at] = p[at] and p[at] + 1 end
    FM.sources.byKey[BRACERS].learned = false
    FM.LinksStale()
    H.same(Steps(w), { "> Learn it from Wolfgang (1g)", "v Buy the materials", "  Craft 3 Cured Heavy Hide", "  Craft 10 Barbaric Bracers", "  List 10 at 1g 50s for 8h" }, "to learn")
    FM.sources.byKey[BRACERS].learned = true
    H.eq(FM.PickDone(w.Pick()), true, "learned: the pick's goal is reached")
    H.eq(Steps(w)[3], "> Craft 3 Cured Heavy Hide", "the hides are next")
    w.Make(CURED, 1)
    H.eq(Steps(w)[3], "> Craft 2 more Cured Heavy Hide", "1 of 3 cured")
    w.Make(CURED, 2)
    H.same(Steps(w), { "v Learn it from Wolfgang (1g)", "v Buy the materials", "v Craft 3 Cured Heavy Hide", "> Craft 10 Barbaric Bracers", "  List 10 at 1g 50s for 8h" }, "all cured")
end)

H.test("pick steps: a crafted material that takes another crafted one comes after it", function()
    -- the bracers take a Hide Belt, which takes 3 Cured Heavy Hide, each of 1 Heavy Hide and 3 Salt
    local w = W.World({ bags = W.Bags(), amount = 10 })
    local p = w.Pick()
    local cured = { key = CURED, n = 3, unit = 1135, src = "craft", makes = 1, parts = { { key = HIDE, n = 1, unit = 1000, src = "ah" }, { key = SALT, n = 3, unit = 45, src = "vendor" } } }
    p.row = { key = BRACERS, craft = p.row.craft, parts = { { key = W.OTHER, n = 1, unit = 3000, src = "craft", makes = 1, parts = { cured } } } }
    p.mats = { [W.OTHER] = { craft = 10 }, [CURED] = { craft = 30 }, [HIDE] = { stock = 30 }, [SALT] = { stock = 90 } }
    p.purchases, p.buys, p.buyStep = {}, {}, nil
    H.eq(H.Steps(w.FM, p, "material"), "Craft 30 Cured Heavy Hide  >  Craft 10 Hide Belt", "the hides first")
end)

H.test("pick steps: at most 8 lines, what is next always among them", function()
    local w = W.World({ bags = W.Bags(), amount = 10 })
    for total = 1, 14 do
        for next = 1, total + 1 do
            local steps = {}
            for i = 1, total do steps[i] = { id = "x", text = "Step " .. i, done = i < next } end
            steps.next = next <= total and next or nil
            local lines = w.FM.PickStepLines(steps, 8)
            local what = total .. " steps, the next is " .. next .. ": "
            H.eq(#lines <= 8, true, what .. #lines .. " lines")
            local seen, shown = false, 0
            for _, l in ipairs(lines) do
                seen = seen or l.state == "next" and l.text == "Step " .. next
                shown = shown + (tonumber(l.text:match("^(%d+) steps done$")) or tonumber(l.text:match("^%+(%d+) steps$")) or 1)
            end
            H.same({ seen or next > total, shown }, { true, total }, what .. "the next one is there, each step counted")
        end
    end
end)

H.test("pick steps: a pick frozen by an earlier version has them too", function()
    local w = W.World({ bags = W.Bags(), amount = 10 })
    w.FM.AcceptPick(BRACERS)
    local saved = w.FM.FrozenCopy(w.FM.FrozenPickEntry(BRACERS).pick)
    saved.cut, saved.limit, saved.amountShort, saved.heldOwn = nil, nil, nil, nil
    w.FM.trade.picks = { saved }
    w.FM.LinksStale()
    H.same(Steps(w), { "> Buy 9 Salt at Edna Mullby (Trade District)", "  Craft 3 Cured Heavy Hide", "  Craft 10 Barbaric Bracers", "  List 10 at 1g 50s for 8h" }, "the same steps")
end)

H.test("pick steps: a flip, a vendor flip, a Stock pick and a recipe to learn", function()
    local w = W.World({ bags = {}, amount = 10 })
    local FM, now = w.FM, w.env.clock
    -- a flip of 12 Raptor Hide, 5 bought
    local flip = { key = W.RAPTOR, kind = "flip", from = "flip", frozen = true, frozenAt = now, frozenNo = 1, goalBase = 0, amount = 12, listUnits = 12,
        planAt = now, unitCost = 205, buys = { { key = W.RAPTOR, ah = 12, top = 210 } }, purchases = {}, reasons = {},
        steps = { "buy 12 up to 2s 10c", "list at 5s for 8h" } }
    FM.trade.picks = { flip }
    FM.LinksStale()
    H.same(Steps(w, flip), { "> Buy 12 up to 2s 10c on the AH (Shift+LMB sends them to the sniper) (not confirmed yet)", "  List 12 at 5s for 8h" }, "a flip")
    w.Wait(5)
    local function Bought(n) w.Buy(W.RAPTOR, n, 210) flip.goalBase = flip.goalBase + n end -- (counted as a pick saved with it)
    Bought(5)
    H.same(Steps(w, flip), { "> Buy 7 more up to 2s 10c on the AH (Shift+LMB sends them to the sniper) (not confirmed yet)", "  Take 5 Raptor Hide from the mailbox", "  List 12 at 5s for 8h" }, "5 bought")
    Bought(7)
    H.same(Steps(w, flip), { "v Buy 12", "> Take 12 Raptor Hide from the mailbox", "  List 12 at 5s for 8h" }, "all bought")
    w.Collect()
    H.same(Steps(w, flip), { "v Buy 12", "v Take them from the mailbox", "> List 12 at 5s for 8h" }, "taken")
    -- a vendor flip
    local vendor = { key = SALT, kind = "vendor", from = "vendor", planAt = now, amount = 20, listUnits = 20, unitCost = 45, buys = {}, reasons = {},
        offer = { npc = "Edna Mullby", where = W.EDNA.where, unit = 45 }, steps = { "buy 20 at Edna Mullby (45c each)", "list at 1s for 8h" } }
    H.eq(H.Steps(FM, vendor):find("^Buy 20 at Edna Mullby %(.-%)  >  List 20 at 1s for 8h$") ~= nil, true, "a vendor flip: " .. H.Steps(FM, vendor))
    -- a Stock pick only lists
    local stock = { key = W.FANG, kind = "stock", planAt = now, amount = 30, listUnits = 30, buys = {}, reasons = {}, steps = { "list your 30 at 2s for 8h" } }
    H.same(Steps(w, stock), { "> List your 30 at 2s for 8h" }, "a Stock pick")
    -- a recipe to learn: its first step, then a craft's
    FM.sources.byKey[BRACERS].learned = false
    local learn = { key = BRACERS, kind = "learn", from = "learn", planAt = now, since = now, made = 4, target = 4, amount = 1, listUnits = 4, matRuns = 4, row = W.Row(BRACERS),
        mats = { [LEATHER] = { ah = 32, top = 400 } }, buys = { { key = LEATHER, ah = 32, top = 400 } }, purchases = { { key = LEATHER, ah = 32, vendor = 0, top = 400 } },
        reasons = {}, steps = { "learn it from Wolfgang (1g)", "buy 32 Heavy Leather", "make 4", "list at 1g 50s for 8h" }, buyStep = 2, makeStep = 3 }
    H.eq(H.Steps(FM, learn), "Learn it from Wolfgang (1g)  >  Buy 32 Heavy Leather on the AH  >  Craft 4 Barbaric Bracers  >  List 4 at 1g 50s for 8h", "a recipe to learn")
    -- one out of reach (FRV-1305): its materials first, then the recipe
    learn.steps = { "buy 32 Heavy Leather", "learn its recipe at Leatherworking 300: Wolfgang, 1g", "make 4", "list at 1g 50s for 8h" }
    learn.buyStep, learn.learnStep, learn.makeStep = 1, 2, 3
    H.eq(H.Steps(FM, learn), "Buy 32 Heavy Leather on the AH  >  Learn its recipe at Leatherworking 300: Wolfgang, 1g  >  Craft 4 Barbaric Bracers  >  "
        .. "List 4 at 1g 50s for 8h", "a recipe out of reach")
end)

H.test("pick steps: the row's next step fits the smallest window, whatever it says", function()
    -- the line spans the row, 932 px at the smallest; the widest letters of its font take 7 of them
    local LETTERS = math.floor(932 / 7)
    local w = W.World({ bags = {}, amount = 10 })
    w.FM.AcceptPick(BRACERS)
    w.Search(W.PEARL, { { 202, 28 } })
    local function Next() return (Row(w):match("^(.-)  >  ") or Row(w)) end
    local seen = {}
    local function Check(what)
        seen[#seen + 1] = Next()
        H.eq(#Next() <= LETTERS, true, what .. ": " .. #Next() .. ", " .. Next())
    end
    Check("the materials to buy, with the warning")
    H.eq(Next():find("only)", 1, true) ~= nil, true, "the warning behind it: " .. Next())
    for _, key in ipairs({ LEATHER, W.PEARL, W.FANG, W.RAPTOR, HIDE }) do
        local n = w.Left(key)
        if n > 0 then w.Buy(key, n) end
        Check(W.NAME[key])
    end
    w.Collect(true)
    Check("the mailbox")
    H.eq(Row(w):find("+", 1, true) ~= nil, true, "the rest as a number: " .. Row(w))
end)

H.test("pick steps: the tooltip's section: ticks, the arrow, colors, and none for a pick that is done", function()
    local w = W.World({ bags = W.Bags(), amount = 10 })
    w.FM.AcceptPick(BRACERS)
    w.Vendor(SALT, 9)
    local lines = {}
    local tt = { fmView = { on = {} }, AddLine = function(_, text) lines[#lines + 1] = text end }
    w.FM.TipPickSteps(tt, w.Pick())
    local at = #lines - 3 -- (the blank line and the header, then four steps)
    H.eq(w.Plain(lines[at - 1]), "What to do", "the header")
    H.eq(lines[at]:find("ReadyCheck-Ready", 1, true) ~= nil and lines[at]:find("|cFF9D9D9DBuy the materials", 1, true) ~= nil, true, "done: a tick, grey: " .. lines[at])
    H.eq(lines[at + 1]:find("ChatFrameExpandArrow", 1, true) ~= nil and lines[at + 1]:find("|cFFFFF468Craft 3 Cured Heavy Hide", 1, true) ~= nil, true, "next: an arrow, bright: " .. lines[at + 1])
    H.eq(lines[at + 2]:find("|cFFFFFFFFCraft 10 Barbaric Bracers", 1, true) ~= nil, true, "later: white: " .. lines[at + 2])
end)
