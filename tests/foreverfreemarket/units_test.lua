-- ForeverFreeMarket trade/Units.lua (FRV-1010): what became of the units you posted (FM.UnitsOut), as the item tooltip's head
-- and its line "Sold in the last 30 days" (FM.SoldLine) show it.
-- Rules:
--   * a unit is in one place: on the AH (an auction that runs now), in the mail (cancelled or expired since the last complete
--     look into the mailbox, or held by it), ended without a word yet (sold or in the mail), or sold: then it is yours no more,
--     from the AH's word on and with the mail unread
--   * the units never go over the out book (FM.PoolPosted); what it holds beyond all of these after a complete look into the
--     mailbox is not yours
--   * sold = the units of the sale mails sent in the last 30 days plus the sold ones whose mail was not read yet, each unit
--     once however often it was listed; of = those plus the units you have
--   * an auction gone from a list too early to have run out is a sale only until the mailbox shows its unit, or was read without
--     its mail when that had to be there
--   * a sale mail nothing else tells of (sold while offline, a stack's part) takes its units off the running auctions
--   * the logged-in character's auctions only

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Listings.lua", "trade/Crafts.lua",
    "trade/Cost.lua", "trade/Pool.lua", "ui/Tooltip.lua" }
local KEY, NAME = "19044", "Might of the Timbermaw"
local PRICE = 500000

-- A session of Ada with units of KEY in her bags and out units in the out book. The s functions write a log line `ago` minutes
-- before now, as the client's events do
local function Session(out, bags)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = 1800000000
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = env.UnitName
    env.UnitGUID = function() return "G-A" end
    FM.InitializeSavedData()
    local r = FM.R()
    r.names[KEY] = NAME
    local units = { ["6948"] = 1, [KEY] = bags }
    FM.StockUnits = function() return units end
    FM.Owned = function(key) return units[key] or 0, units[key] or 0, units[key] or 0, units[key] or 0 end
    FM.FreshUnitPrice = function() end
    FM.VendorUnit = function() end
    FM.RecipeOf = function() end
    FM.NeverSellable = function() return false end
    FM.LatestRecord = function() end
    H.eq(FM.PoolUpdate(), true, "the pool starts")
    local s = { FM = FM, env = env, r = r }
    function s.Out(n) r.pool.Ada.out[KEY] = n > 0 and n .. "|" .. n * 1000 .. "|" .. env.clock .. "|c:" .. env.clock .. ":" .. n .. ":" .. n * 1000 or nil end
    if (bags or 0) > 0 then r.pool.Ada.items[KEY] = bags .. "|" .. bags * 1000 .. "|c:" .. env.clock .. ":" .. bags .. ":" .. bags * 1000 end
    s.Out(out)
    local function At(ago) return FM.Stamp(env.clock - ago * 60) end
    local function Moved() FM.listingsVersion = (FM.listingsVersion or 0) + 1 end
    function s.Post(ago, aid, n, duration, kind, char)
        r.posts[#r.posts + 1] = table.concat({ At(ago), char or "Ada", KEY, FM.Enc(n or 1), FM.Enc(PRICE), duration or "2",
            kind or "i", aid or "" }, ",")
        Moved()
    end
    -- the AH's word: nsold or nexpired
    function s.Word(ago, kind, aid)
        r.events[#r.events + 1] = table.concat({ At(ago), "Ada", kind, NAME, aid, "0" }, ",")
        Moved()
    end
    -- a line of a list or a cancel; more = { "s", nth, mail in minutes before now }
    function s.Line(ago, kind, aid, prev, n, more)
        r.events[#r.events + 1] = table.concat({ At(ago), "Ada", kind, KEY, FM.Enc(n or 1), FM.Enc(PRICE), aid, At(prev or ago),
            more and "s" or nil, more and "1" or nil, more and At(more) or nil }, ",")
        Moved()
    end
    function s.Mail(ago, n, char)
        r.invoices[#r.invoices + 1] = table.concat({ At(ago), char or "Ada", "seller", NAME, "Bob", FM.Enc(n or 1),
            FM.Enc((n or 1) * PRICE), "0", "0", "0", At(0) }, ",")
    end
    -- a list of the running auctions: { { aid, minutes left, units, sold }, ... }; more = { q = asked for minutes before now,
    -- full = 0 for an incomplete one }
    function s.List(ago, rows, more)
        local list = {}
        for i, row in ipairs(rows) do
            list[i] = table.concat({ row[1], KEY, FM.Enc(row[3] or 1), FM.Enc(PRICE), row[4] and "s" or "a", FM.Enc(row[2] * 60) }, ":")
        end
        r.owned.Ada = { t = env.clock - ago * 60, list = table.concat(list, ","), v = 2, full = more and more.full or 1,
            q = more and more.q and env.clock - more.q * 60 or nil }
        Moved()
    end
    -- a complete look into the mailbox, which holds n units
    function s.Look(ago, n)
        local t = env.clock - ago * 60
        r.mailbox = r.mailbox or {}
        r.mailboxFull = r.mailboxFull or {}
        r.mailbox.Ada = FM.Stamp(t) .. "|0|" .. ((n or 0) > 0 and FM.Enc(tonumber(KEY)) .. ":" .. FM.Enc(n) or "")
        r.mailboxFull.Ada = t
    end
    -- the units left the mail for the bags
    function s.Bags(n) units[KEY] = n end
    -- "You have ..." and the sold line's value
    function s.Shows()
        local head, sold
        for _, line in ipairs(FM.CostLines(KEY) or {}) do
            local text = line.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", "")
            if line.kind == "head" then head = text end
            if text == "Sold in the last 30 days" then sold = line.value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
        end
        return head, sold
    end
    return s
end

local function Shows(s, head, sold, what)
    local h, v = s.Shows()
    H.eq(h, head, what .. ": the head")
    H.eq(v, sold, what .. ": sold")
end

H.test("units: a sale leaves You have at the AH's word, with its mail unread, and counts once when the mail is read", function()
    local s = Session(3)
    for i = 1, 3 do s.Post(30, "a" .. i) end
    s.List(20, { { "a1", 450 }, { "a2", 450 }, { "a3", 450 } })
    Shows(s, "You have 3 (3 on the AH)", "0 of 3 (0%)", "3 posted")
    s.Word(5, "nsold", "a2")
    Shows(s, "You have 2 (2 on the AH)", "1 of 3 (33%)", "one sold, the out book still holds 3")
    -- the next list shows it as a sold row: the same sale
    s.Line(4, "osold", "a2", 20, 1, -55)
    s.List(4, { { "a1", 434 }, { "a2", 55, 1, true }, { "a3", 434 } })
    Shows(s, "You have 2 (2 on the AH)", "1 of 3 (33%)", "and in the list")
    s.Mail(5)
    s.Out(2)
    Shows(s, "You have 2 (2 on the AH)", "1 of 3 (33%)", "its mail read")
end)

H.test("units: a sale mail sent an hour after the sale is that sale's", function()
    local s = Session(2)
    s.Post(200, "a1")
    s.Post(200, "a2")
    s.Word(180, "nsold", "a1")
    s.Mail(120)
    s.Out(1)
    Shows(s, "You have 1 (1 on the AH)", "1 of 2 (50%)", "not 2 sold")
end)

H.test("units: a cancelled auction goes from the AH to the mail to the bags, never counted twice", function()
    local s = Session(2)
    s.Look(60)
    s.Post(30, "a1")
    s.Post(30, "a2")
    s.List(20, { { "a1", 450 }, { "a2", 450 } })
    -- the cancel takes the row out of the list
    s.Line(5, "ocancel", "a1", 20)
    s.List(20, { { "a2", 450 } })
    Shows(s, "You have 2 (1 on the AH, 1 in the mail)", "0 of 2 (0%)", "cancelled")
    s.Look(2, 1)
    Shows(s, "You have 2 (1 on the AH, 1 in the mail)", "0 of 2 (0%)", "seen in the mailbox")
    s.Look(0, 0)
    s.Bags(1)
    s.Out(1)
    Shows(s, "You have 2 (1 on the AH)", "0 of 2 (0%)", "taken")
end)

H.test("units: an expired auction is in the mail at the AH's word; without a word it is sold or in the mail until you look", function()
    local s = Session(2)
    s.Look(700)
    s.Post(600, "a1")
    s.Post(600, "a2")
    s.List(590, { { "a1", 470 }, { "a2", 470 } })
    s.Word(120, "nexpired", "a1")
    Shows(s, "You have 2 (1 in the mail, 1 sold or in the mail)", "0 of 2 (0%)", "one with a word, one without")
    s.Look(10, 2)
    Shows(s, "You have 2 (2 in the mail)", "0 of 2 (0%)", "both seen in the mailbox")
    s.Look(10, 1)
    s.Mail(130)
    s.Out(1)
    Shows(s, "You have 1 (1 in the mail)", "1 of 2 (50%)", "one had sold")
end)

H.test("units: a unit listed five times and sold once is 1 of 1", function()
    local s = Session(1)
    for i = 1, 5 do
        s.Post(60 - i * 5, "a" .. i, 1, "1")
        if i < 5 then s.Line(58 - i * 5, "ocancel", "a" .. i, 59 - i * 5) end
    end
    Shows(s, "You have 1 (1 on the AH)", "0 of 1 (0%)", "the fifth listing")
    s.Word(5, "nsold", "a5")
    Shows(s, nil, "1 of 1 (100%)", "sold")
end)

H.test("units: several auctions of one post, whose line holds the first one's ID alone", function()
    local s = Session(4)
    s.Post(30, "a1", 4)
    Shows(s, "You have 4 (4 on the AH)", "0 of 4 (0%)", "no list yet")
    s.Word(20, "nsold", "a3")
    Shows(s, "You have 3 (3 on the AH)", "1 of 4 (25%)", "the third sold")
    s.Word(19, "nsold", "a1")
    Shows(s, "You have 2 (2 on the AH)", "2 of 4 (50%)", "and the first")
    -- a list held all of them: a cancelled first one leaves the others to the list
    s = Session(4)
    s.Post(30, "a1", 4)
    s.Line(29, "ocancel", "a1", 30)
    s.List(30, { { "a2", 480 }, { "a3", 480 }, { "a4", 480 } })
    Shows(s, "You have 4 (3 on the AH, 1 in the mail)", "0 of 4 (0%)", "read and cancelled within the minute of the post")
end)

H.test("units: of a stack only the list or the mail tells how many sold", function()
    local s = Session(20)
    s.Post(30, "c1", 20, "2", "c")
    s.Word(10, "nsold", "c1")
    Shows(s, "You have 20 (20 on the AH)", "0 of 20 (0%)", "the AH's word has no amount")
    s.Line(5, "opart", "c1", 28, 5)
    s.List(5, { { "c1", 455, 15 } })
    Shows(s, "You have 15 (15 on the AH)", "5 of 20 (25%)", "5 less in the list")
    s.Mail(10, 5)
    s.Out(15)
    Shows(s, "You have 15 (15 on the AH)", "5 of 20 (25%)", "their mail")
end)

H.test("units: gone from the list while the AddOn was off: sold until the mailbox shows no sale", function()
    local s = Session(1)
    s.Look(500)
    s.Post(400, "a1")
    s.Line(20, "osold", "a1", 399)
    s.List(20, {})
    Shows(s, nil, "1 of 1 (100%)", "gone before it could run out")
    s.Look(5, 1)
    Shows(s, "You have 1 (1 in the mail)", "0 of 1 (0%)", "it was cancelled")
end)

H.test("units: sold while you were offline, the mailbox opened before the AH: the mails take the units off the old list", function()
    local s = Session(3)
    for i = 1, 3 do s.Post(300, "a" .. i) end
    s.List(290, { { "a1", 470 }, { "a2", 470 }, { "a3", 470 } })
    s.Mail(200)
    s.Mail(100)
    s.Out(1)
    Shows(s, "You have 1 (1 on the AH)", "2 of 3 (67%)", "2 of 3 sold")
    s.Mail(50)
    s.Out(0)
    Shows(s, nil, "3 of 3 (100%)", "all sold")
    -- a mail read beside a sale whose own mail is still unread
    s = Session(3)
    for i = 1, 3 do s.Post(300, "a" .. i) end
    s.List(290, { { "a1", 470 }, { "a2", 470 }, { "a3", 470 } })
    s.Mail(200)
    s.Out(2)
    s.Word(5, "nsold", "a3")
    Shows(s, "You have 1 (1 on the AH)", "2 of 3 (67%)", "one by its mail, one by the AH's word")
end)

H.test("units: a mail goes to the sale the AH told before one only guessed from a list", function()
    local s = Session(2)
    s.Post(400, "a1")
    s.Line(150, "osold", "a1", 399)
    s.Post(140, "b1")
    s.List(130, { { "b1", 470 } })
    s.Word(120, "nsold", "b1")
    s.Mail(120)
    s.Out(1)
    s.Look(5)
    Shows(s, nil, "1 of 1 (100%)", "b1's mail is b1's, a1 was no sale")
end)

H.test("units: a part of a stack sold away from the AH leaves with its mail", function()
    local s = Session(20)
    s.Post(300, "c1", 20, "2", "c")
    s.List(290, { { "c1", 470, 20 } })
    s.Word(100, "nsold", "c1")
    s.Mail(100, 5)
    s.Out(15)
    Shows(s, "You have 15 (15 on the AH)", "5 of 20 (25%)", "5 of 20")
end)

H.test("units: the rest of a stack that ran out while you were offline is not sold by the word on its first part", function()
    local s = Session(20)
    s.Look(800)
    s.Post(700, "c1", 20, "2", "c")
    s.Word(650, "nsold", "c1")
    s.Line(649, "osold", "c1", 699, 5, 590)
    s.Line(30, "ogone", "c1", 649, 15)
    s.List(30, {})
    Shows(s, "You have 15 (15 sold or in the mail)", "5 of 20 (25%)", "the rest ran out")
    s.Look(10, 15)
    s.Mail(650, 5)
    s.Out(15)
    Shows(s, "You have 15 (15 in the mail)", "5 of 20 (25%)", "seen in the mailbox")
    -- listed again and cancelled
    s.Look(9, 0)
    s.Post(8, "c2", 15, "2", "c")
    s.List(5, { { "c2", 475, 15 } })
    s.Line(2, "ocancel", "c2", 5, 15)
    s.List(5, {})
    Shows(s, "You have 15 (15 in the mail)", "5 of 20 (25%)", "no phantom sale")
end)

H.test("units: the last unit of a stack stays on the AH when the rest sold in the minute of the list", function()
    local s = Session(5)
    s.Look(60)
    s.Post(30, "c1", 5, "2", "c")
    s.Word(10, "nsold", "c1")
    s.Line(10, "osold", "c1", 29, 4, -50)
    s.List(10, { { "c1", 460, 1 }, { "c1", 60, 4, true } })
    Shows(s, "You have 1 (1 on the AH)", "4 of 5 (80%)", "4 of 5 sold")
end)

H.test("units: a list tells of the posts it was asked for after, an incomplete one of none", function()
    local s = Session(2)
    s.Look(100)
    s.Post(60, "a1")
    s.Post(20, "b1")
    s.List(10, { { "a1", 430 } }, { q = 50 })
    Shows(s, "You have 2 (2 on the AH)", "0 of 2 (0%)", "posted after the list was asked for")
    s.List(10, { { "a1", 430 } }, { q = 10 })
    Shows(s, "You have 2 (1 on the AH, 1 sold or in the mail)", "0 of 2 (0%)", "asked for after it: over")
    -- 5 auctions of one post run, the list came with 2 of them
    s = Session(5)
    s.Look(100)
    s.Post(60, "a1", 5)
    s.List(10, { { "a1", 430 }, { "a2", 430 } }, { full = 0 })
    for i = 3, 5 do s.Line(10, "osold", "a" .. i, 50) end
    Shows(s, "You have 5 (5 on the AH)", "0 of 5 (0%)", "the 3 missing ones still run")
end)

H.test("units: an auction ends once, also when an incomplete list lacked it before", function()
    local s = Session(5)
    s.Look(200)
    s.Post(100, "a1", 5)
    s.Line(80, "osold", "a3", 90)
    s.Word(50, "nsold", "a3")
    s.Line(49, "osold", "a3", 70, 1, 10)
    s.List(49, { { "a1", 430 }, { "a2", 430 }, { "a4", 430 }, { "a5", 430 }, { "a3", 50, 1, true } })
    Shows(s, "You have 4 (4 on the AH)", "1 of 5 (20%)", "sold once")
    s.Mail(50)
    s.Out(4)
    s.Line(5, "ocancel", "a4", 49)
    s.List(49, { { "a1", 430 }, { "a2", 430 }, { "a5", 430 } })
    Shows(s, "You have 4 (3 on the AH, 1 in the mail)", "1 of 5 (20%)", "its mail read, another one cancelled")
    -- gone twice, the word told the end
    s = Session(2)
    s.Look(200)
    s.Post(100, "a1", 2)
    s.Line(80, "osold", "a2", 90)
    s.Word(50, "nsold", "a2")
    s.Line(20, "osold", "a2", 70)
    s.List(20, { { "a1", 400 } })
    s.Mail(50)
    s.Out(1)
    Shows(s, "You have 1 (1 on the AH)", "1 of 2 (50%)", "two lines, one sale")
end)

H.test("units: an auction an incomplete list lacked sells hours later, once, at the time of the AH's word", function()
    local s = Session(5)
    s.Look(500)
    s.Post(400, "a1", 5)
    s.Line(200, "osold", "a3", 395)
    s.List(200, { { "a1", 280 }, { "a2", 280 }, { "a4", 280 }, { "a5", 280 } }, { full = 0 })
    s.Word(40, "nsold", "a3")
    Shows(s, "You have 4 (4 on the AH)", "1 of 5 (20%)", "its mail unread")
    s.Mail(40)
    s.Out(4)
    Shows(s, "You have 4 (4 on the AH)", "1 of 5 (20%)", "its mail read")
    s.List(5, { { "a1", 85 }, { "a2", 85 }, { "a4", 85 }, { "a5", 85 } })
    Shows(s, "You have 4 (4 on the AH)", "1 of 5 (20%)", "a complete list")
end)

H.test("units: a cancel an incomplete list made up is none once the auction runs, sells or expires after it", function()
    local s = Session(5)
    s.Look(200)
    s.Post(100, "a1", 5)
    s.Line(94, "ocancel", "a3", 95)
    s.List(90, { { "a1", 470 }, { "a2", 470 }, { "a3", 470 }, { "a4", 470 }, { "a5", 470 } })
    Shows(s, "You have 5 (5 on the AH)", "0 of 5 (0%)", "a complete list has it")
    s.Word(85, "nsold", "a3")
    Shows(s, "You have 4 (4 on the AH)", "1 of 5 (20%)", "the AH says it sold")
    s.Line(20, "osold", "a3", 90)
    s.List(20, { { "a1", 400 }, { "a2", 400 }, { "a4", 400 }, { "a5", 400 } })
    Shows(s, "You have 4 (4 on the AH)", "1 of 5 (20%)", "the next list lacks it")
    s.Mail(85)
    s.Out(4)
    Shows(s, "You have 4 (4 on the AH)", "1 of 5 (20%)", "its mail read")
    s.Line(15, "ocancel", "a4", 20)
    s.Word(10, "nexpired", "a4")
    s.List(15, { { "a1", 395 }, { "a2", 395 }, { "a5", 395 } })
    Shows(s, "You have 4 (3 on the AH, 1 in the mail)", "1 of 5 (20%)", "another one expired: back once")
    -- a stack: cancelled by an incomplete list, sold in parts after it
    s = Session(20)
    s.Look(200)
    s.Post(100, "c1", 20, "2", "c")
    s.Line(80, "ocancel", "c1", 90, 20)
    s.Line(40, "osold", "c1", 70, 5, 10)
    s.Line(20, "osold", "c1", 40, 15, -10)
    s.List(20, { { "c1", 30, 15, true } })
    s.Mail(40, 5)
    s.Out(15)
    Shows(s, nil, "20 of 20 (100%)", "all sold")
end)

H.test("units: a real cancel stays one, also when a part of the stack had sold before it", function()
    local s = Session(20)
    s.Look(200)
    s.Post(100, "c1", 20, "2", "c")
    s.Word(35, "nsold", "c1")
    s.Line(30, "ocancel", "c1", 90, 15)
    s.Line(29, "osold", "c1", 90, 5, -20)
    s.List(29, { { "c1", 50, 5, true } })
    Shows(s, "You have 15 (15 in the mail)", "5 of 20 (25%)", "15 cancelled, 5 sold")
    -- an incomplete list lacked the sold row, the next one logs it again
    s.Line(10, "osold", "c1", 20, 5, -20)
    s.List(10, { { "c1", 30, 5, true } })
    Shows(s, "You have 15 (15 in the mail)", "5 of 20 (25%)", "the sold row logged twice")
    -- the same with a rest that ran out while you were away
    s = Session(20)
    s.Look(800)
    s.Post(520, "c1", 20, "2", "c")
    s.Line(30, "ogone", "c1", 60, 15)
    s.Line(30, "osold", "c1", 60, 5, -15)
    s.Line(10, "osold", "c1", 20, 5, -15)
    s.List(10, { { "c1", 25, 5, true } })
    Shows(s, "You have 15 (15 sold or in the mail)", "5 of 20 (25%)", "the rest ran out, the sold row logged twice")
end)

H.test("units: a post no list ever held is over when a later list lacks it, sold or in the mail until you look", function()
    local s = Session(3)
    s.Look(1500)
    s.Post(700, nil, 3)
    Shows(s, "You have 3 (3 sold or in the mail)", "0 of 3 (0%)", "before the AH opens")
    s.List(5, {}, { q = 5 })
    Shows(s, "You have 3 (3 sold or in the mail)", "0 of 3 (0%)", "the new list does not have them")
    s.Look(1, 2)
    s.Mail(400)
    s.Out(2)
    Shows(s, "You have 2 (2 in the mail)", "1 of 3 (33%)", "one had sold")
end)

H.test("units: the AH's word on a stack posted without its auction ID tells no amount", function()
    local s = Session(20)
    s.Look(200)
    s.Post(100, nil, 20, "2", "c")
    s.Word(50, "nsold", "c1")
    Shows(s, "You have 20 (20 on the AH)", "0 of 20 (0%)", "a part of it sold")
    s.Mail(50, 5)
    s.Out(15)
    Shows(s, "You have 15 (15 on the AH)", "5 of 20 (25%)", "its mail tells how many")
    s.Word(5, "nexpired", "c1")
    Shows(s, "You have 15 (15 in the mail)", "5 of 20 (25%)", "the rest expired")
end)

H.test("units: an auction without a buyout is one unit of its post, as one with it", function()
    local s = Session(4)
    s.Post(30, "b1", 4, "2", "b")
    s.Word(20, "nsold", "b2")
    s.Word(10, "nexpired", "b1")
    Shows(s, "You have 3 (2 on the AH, 1 in the mail)", "1 of 4 (25%)", "one sold, one expired")
end)

H.test("units: what the out book holds and nothing explains is not yours after a complete look", function()
    local s = Session(4)
    s.Post(3000, "a1", 4)
    s.Look(10)
    Shows(s, nil, nil, "4 units left behind in the out book")
end)

H.test("units: the last 30 days, this character's own; more than one in the bags counts as for sale", function()
    local s = Session(1, 2)
    s.Post(10, "a1")
    s.Mail(29 * 1440)
    s.Mail(31 * 1440)
    s.Mail(100, 1, "Bee")
    s.Post(10, "b1", 5, "2", "i", "Bee")
    Shows(s, "You have 3 (1 on the AH)", "1 of 4 (25%)", "one sale of Ada's in 30 days")
    H.eq(s.FM.SoldLine("999"), nil, "an item never posted: no line")
end)

H.test("units: the item tooltip's cache is emptied by a sale", function()
    local s = Session(2)
    s.Post(30, "a1")
    s.Post(30, "a2")
    local Hook
    s.env.Enum = { TooltipDataType = { Item = 0 } }
    s.env.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) Hook = fn end }
    local lines, Cleared
    local tip = { AddLine = function(_, text) lines[#lines + 1] = text end, AddDoubleLine = function(_, text) lines[#lines + 1] = text end,
        HookScript = function(_, script, fn) if script == "OnTooltipCleared" then Cleared = fn end end }
    s.env.GameTooltip = tip
    s.FM.HookTooltips()
    local function Hover()
        lines = {}
        Cleared(tip)
        Hook(tip, { id = tonumber(KEY) })
        local once = #lines
        Hook(tip, { id = tonumber(KEY) })
        H.eq(#lines, once, "a second call for the same item adds nothing")
        return table.concat(lines, "\n")
    end
    H.eq(Hover():find("You have 2 (2 on the AH)", 1, true) ~= nil, true, "before")
    s.Word(0, "nsold", "a1")
    H.eq(Hover():find("You have 1 (1 on the AH)", 1, true) ~= nil, true, "in the same second")
    local fields = {}
    for field in pairs(tip) do fields[#fields + 1] = field end
    table.sort(fields)
    H.same(fields, { "AddDoubleLine", "AddLine", "HookScript" }, "no field of ours on Blizzard's tooltip (FRV-908)")
end)
