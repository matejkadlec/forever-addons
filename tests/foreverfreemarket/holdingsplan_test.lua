-- ForeverFreeMarket trade/calc/: a new plan after your mail, bags, a purchase or a craft (FRV-767).
-- Rules:
--   * a pass of the triggers Mailbox, Bags and bank, Purchases and Crafts that makes a new plan makes it on the rows
--     shown while they stand (FM.RowsStand): what you hold is no part of them. Its rows and its plan are those of a
--     whole pass at the same moment
--   * the rows read of your stock only the turn-ins of a reputation route: a change of one of those makes them anew, any
--     other loot does not
--   * your listings, posts and sale mails make the rows anew for them only while "Your auctions" is ticked
--   * a pattern or a crafting station in your bags is no part of the rows: the plan reads what is in your bags itself
--   * rows that do not stand, and every other trigger: a whole pass
--   * finished units of a pick made from held materials alone stay in the next plans as a Stock pick until none is left (FRV-792)
-- (After such a trigger the plan is held, and only read again, when it can be: lightplan_test.lua. Here it never can.)

local H = require("harness")
local M = require("passmarket")
local W = require("holdings")

local function Load()
    local w = W.Load()
    w.FM.LightStands = function() return false end -- no held plan read again: a new one each time
    return w
end

-- The last pass was one for `why` that made only the plan, on the rows shown
local function Kept(w, why, what)
    local pass = W.LastPass(w)
    H.same({ pass.why, pass.first, pass.flags:find("k", 1, true) ~= nil }, { why, 12, true }, what .. ": only the plan")
end

local function Whole(w, why, what)
    local pass = W.LastPass(w)
    H.same({ pass.why, pass.first, pass.flags:find("k", 1, true) ~= nil }, { why, 1, false }, what .. ": everything")
end

H.test("plan after a trigger: a purchase, the mailbox, loot and a craft make only the plan", function()
    local w = Load()
    local events = {
        { "buy", function() W.Buy(w, M.CURED, 6, 170) end, "a purchase" },
        { "mail", function() W.Mailbox(w) end, "the mailbox" },
        { "mail", function() W.TakeMail(w) end, "the mail taken" },
        { "stock", function() W.Loot(w, M.CLOTH, 3) end, "loot" },
        { "craft", function() H.eq(W.Craft(w, M.BELT, 2), 2, "2 crafts") end, "a craft" },
        { "stock", function() W.Loot(w, M.LEATHER, -5) end, "units gone" },
    }
    for _, e in ipairs(events) do
        w.env.clock = w.env.clock + 60
        local rows, at = w.FM.trade.crafts, w.FM.trade.pickAt
        e[2]()
        Kept(w, e[1], e[3])
        H.eq(w.FM.trade.crafts == rows and w.FM.trade.pickAt > at, true, e[3] .. ": the rows shown, a new plan")
    end
end)

H.test("plan after a trigger: after random events the rows and the plan are those of a whole pass", function()
    for seed = 1, 3 do
        local a, b = Load(), Load()
        b.FM.RowsStand = function() return false end -- a whole pass each time
        local next, kept, steps = W.Random(seed), 0, 0
        for i = 1, 30 do
            local event, wait = W.Event(next), next(35) * 60
            local what = string.format("seed %d, event %d (%s)", seed, i, event[1])
            local step, rows, at = a.FM.trade.rowsOf.step, a.FM.trade.crafts, a.FM.trade.pickAt
            for _, w in ipairs({ a, b }) do
                w.env.clock = w.env.clock + wait
                event[2](w)
            end
            if a.FM.trade.pickAt ~= at then
                H.eq(W.LastPass(b).first, 1, what .. ": the other one is a whole pass")
                local same = a.FM.trade.rowsOf.step == step
                H.eq(a.FM.trade.crafts == rows, same, what .. ": the rows shown while the time makes no step, else new ones")
                if same then kept = kept + 1 else steps = steps + 1 end
            end
            H.eq(M.Text(a.FM, a.FM.trade) == M.Text(b.FM, b.FM.trade), true, what .. ": the same rows and plan")
        end
        H.eq(kept >= 15 and steps >= 1, true, "seed " .. seed .. ": both kinds, " .. kept .. " and " .. steps)
    end
end)

H.test("plan after a trigger: a turn-in the rows count makes them anew", function()
    local w = Load()
    local FM = w.FM
    H.same(FM.trade.rowsOf.held, { ["|" .. W.POUCH] = 0 }, "all the rows asked of your stock")
    local function Buys()
        for _, row in ipairs(FM.trade.learn) do
            if row.key == W.MIGHT then return row.repRoute.buy end
        end
    end
    local before = Buys()
    local at = FM.trade.pickAt
    w.env.clock = w.env.clock + 60
    W.Loot(w, W.POUCH, 40)
    H.eq(FM.trade.pickAt, at, "they start no pass themselves")
    W.Loot(w, M.CLOTH, 1)
    Whole(w, "stock", "40 turn-ins looted before")
    H.eq(Buys(), before - 40, "the route buys 40 fewer")
    W.Loot(w, M.CLOTH, 1)
    Kept(w, "stock", "nothing of them")
    -- one that comes by mail counts from the inbox on, taking it changes nothing
    W.Mailbox(w, { id = tonumber(W.POUCH), n = 10, sender = "Bankalt", subject = "for you" })
    Whole(w, "mail", "10 more in the mail")
    H.eq(Buys(), before - 50, "10 fewer")
    W.TakeMail(w)
    Kept(w, "mail", "the same 10 in the bags")
end)

H.test("plan after a trigger: sale mails, posts and listings count while Your auctions is ticked", function()
    for _, ticked in ipairs({ false, true }) do
        local w = Load()
        w.FM.GetSettings().tableAutoAuctions = ticked
        local Is = ticked and Whole or Kept
        W.Mailbox(w, { money = 5000, subject = "Auction successful" })
        Is(w, "mail", "a sale mail")
        W.TakeMail(w)
        w.FM.postsVersion = (w.FM.postsVersion or 0) + 1
        W.Loot(w, M.CLOTH, 1)
        Is(w, "stock", "a post")
        w.FM.listingsVersion = (w.FM.listingsVersion or 0) + 1
        W.Loot(w, M.CLOTH, 1)
        Is(w, "stock", "your listings")
        W.Loot(w, M.CLOTH, 1)
        Kept(w, "stock", "nothing of them")
    end
end)

H.test("plan after a trigger: rows that do not stand and the other triggers compute everything", function()
    local w = Load()
    w.FM.dataVersion = w.FM.dataVersion + 1
    W.Loot(w, M.CLOTH, 1)
    Whole(w, "stock", "the realm's data changed")
    w.env.clock = w.env.clock + 86400
    W.Loot(w, M.CLOTH, 1)
    Whole(w, "stock", "a day later")
    for _, why in ipairs({ "skill", "scan", "login", "refresh" }) do
        w.FM.RequestPass(why)
        M.Settle(w.FM, w.env)
        Whole(w, why, why)
    end
    -- two of them at once: a changed recipe is no part of what you hold
    w.FM.recipesVersion = (w.FM.recipesVersion or 0) + 1
    W.Loot(w, M.CLOTH, 1)
    Whole(w, "stock", "a recipe learned with it")
    H.eq(W.LastPass(w).record.moved, "recipes", "its record names what had changed (FRV-866)")
end)

H.test("plan after the last craft of a pick from held materials: its finished units are still listed (FRV-792)", function()
    local w = W.Load()
    local FM, KEY = w.FM, M.BELT
    local function Refresh()
        FM.RequestPass("refresh")
        W.Settle(w)
    end
    local function Pick()
        for _, p in ipairs(FM.trade.picks) do
            if p.key == KEY then return p end
        end
    end
    -- a minimum the item misses at the AH's prices and reaches at what its materials bring sold back (three of them: of more
    -- some would not sell, and each is expected to bring less than that, FRV-957)
    FM.GetSettings().tableProfitPct = 990
    for _, g in ipairs(FM.Sources().byKey[KEY].reagents) do W.Loot(w, g.key, g.n * 3 - (w.bags[tonumber(g.key)] or 0)) end
    Refresh()
    local pick = Pick()
    H.same({ pick and pick.kind, pick and pick.soldBack }, { "craft", true }, "a pick from what you hold")
    local made, cost = pick.made, pick.unitCost
    H.eq(W.Craft(w, KEY, made), made, "all of it crafted")
    Refresh()
    pick = Pick()
    H.same({ pick and pick.kind, pick and pick.listUnits, pick and pick.unitCost }, { "stock", made, cost }, "all of them to list, at the same cost")
    W.Loot(w, KEY, -1)
    Refresh()
    pick = Pick()
    H.same({ pick and pick.kind, pick and pick.listUnits, pick and pick.profitUnits }, { "stock", made - 1, made }, "the rest, in a later plan")
    W.Loot(w, KEY, 1 - made)
    Refresh()
    H.same({ Pick() == nil, FM.trade.pickSoldBack[KEY] }, { true, nil }, "none left: no pick, nothing kept of it")
    H.eq(FM.trade.pickWhy[KEY]:find("under your minimum profit per item", 1, true), 1, "as before")
end)
