local _, FM = ...

-- What you hold right now, of this character and of all of them (FM.WorthNow)
local WP = FM.WorthParts

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local table_concat = table.concat
local table_sort = table.sort

local IsNumber, EachEntry, RULE, Auctions = WP.IsNumber, WP.EachEntry, WP.RULE, WP.Auctions
local Same, AddLog, AddVersions, Names, Until, FirstChange = WP.Same, WP.AddLog, WP.AddVersions, WP.Names, WP.Until, WP.FirstChange

local SENT_KEEP = 30 * 86400 -- mail lives 30 days: one of your characters' mails older than this is gone
local OTHERS_KEEP = 300 -- seconds the reading of your other characters is kept (their auctions run out with time)

-- AH purchases of a character after since (its last mailbox reading, or its login without one): still in the mail.
-- A line without a character (before 1.15.5) is its writer's (FM.BuyOwner, FRV-230).
-- named: only the purchases known to be its own (a character that is not logged in: a line nobody can be named for
-- would wait in the mail of every one of them)
local function InTransit(r, char, since, add, named)
    for i = #(r.buys or {}), 1, -1 do
        local t, key, qty, who = r.buys[i]:match("^(%d+),([^,]+),(%d+),%d+,?([^,]*)$")
        t, qty = tonumber(t), tonumber(qty)
        if not t or t <= since then break end
        who = FM.BuyOwner(r, t, who)
        if who == char or (who == "" and not named) then add(key, qty) end
    end
end

-- Auctions over your faction's Auction House and, once you listed there, the neutral ones (FRV-896, FM.Ledgers); the list a
-- reading names (notes.list) stays your faction's
local function AllAuctions(r, char, now, mailT, add, look, notes)
    local money, list = 0, nil
    for i, ledger in ipairs(FM.Ledgers(r)) do
        money = money + Auctions(ledger, char, now, mailT, add, look, notes)
        if notes and i == 1 then list = notes.list end
    end
    if notes then notes.list = list end
    return money
end

-- The units of a saved reading "t|id:all:free,..." (bags, bank, account bank): the free ones where it keeps them.
-- Returns whether there is a reading
local function AddReading(text, add)
    if type(text) ~= "string" then return false end
    EachEntry(text:match("|(.*)$"), function(id, all, free) add(tostring(id), free or all) end)
    return true
end

-- The units of a saved mailbox "t|money|id:count,...". Returns when it was read and whether there is a reading
local function AddMailbox(text, add)
    if type(text) ~= "string" then return nil, false end
    local stamp, _, list = text:match("^(%w*)|(%w*)|(.*)$")
    EachEntry(list, function(id, count) add(tostring(id), count) end)
    return FM.Unstamp(stamp), true
end

-- The items your other characters mailed to char and its mailbox has not shown yet (R.sent, FRV-37): a line stays
-- until char reads its whole mailbox (SaveMailbox), or the mail has expired
local function AddSent(r, char, now, add)
    local list = type(r.sent) == "table" and r.sent[char]
    for _, line in ipairs(type(list) == "table" and list or {}) do
        local stamp, items = line:match("^(%w+)|(.*)$")
        local t = FM.Unstamp(stamp)
        if t and now - t < SENT_KEEP then
            Until(t + SENT_KEEP)
            EachEntry(items, function(id, count) add(tostring(id), count) end)
        end
    end
end

-- What your other characters of this realm and faction hold, from their saved records (FRV-37): the units in
-- their bags, bank and mailbox, their purchases and your mail still on the way to them and their auctions; the
-- deposits and sold money of those auctions, and their sales on the way (sold = { { key, qty, money }, ... }); and
-- which readings each one has ("h" bags, "b" bank, "m" mailbox).
-- Their records only change while they are logged in (mail you send them aside: FM.WorthOthersChanged) and their
-- auctions run out with time, so one reading is kept for a few minutes.
local others
local function Others(r, me, now)
    local c = others
    if c and c.r == r and c.me == me and c.version == FM.dataVersion and now >= c.at and now - c.at < OTHERS_KEEP then
        return c
    end
    local units, flags, money = {}, {}, 0
    local function add(key, n) units[key] = (units[key] or 0) + n end
    local notes = { deposits = 0, sold = {}, running = {} }
    local chars = {}
    for _, field in ipairs({ "chars", "charInfo", "bags", "bank", "mailbox", "owned" }) do
        for key in pairs(type(r[field]) == "table" and r[field] or {}) do
            if key ~= me then chars[key] = true end
        end
    end
    for char in pairs(chars) do
        local seen = ""
        if AddReading(type(r.bags) == "table" and r.bags[char], add) then seen = seen .. "h" end
        if AddReading(type(r.bank) == "table" and r.bank[char], add) then seen = seen .. "b" end
        local mailT, read = AddMailbox(type(r.mailbox) == "table" and r.mailbox[char], add)
        if read then seen = seen .. "m" end
        flags[char] = seen
        -- without a mailbox reading nothing tells what still waits in its mail
        if mailT then InTransit(r, char, mailT, add, true) end
        AddSent(r, char, now, add)
        -- its last look into the mailbox, else when it was last seen (its mail came after that)
        local info = type(r.charInfo) == "table" and r.charInfo[char]
        local look = mailT or (type(info) == "table" and type(info.seen) == "number" and info.seen) or now
        money = money + AllAuctions(r, char, now, mailT, add, look, notes)
    end
    others = { r = r, me = me, version = FM.dataVersion, at = now, units = units, flags = flags, money = money,
        sold = notes.sold, running = notes.running }
    return others
end

-- The saved records of another character changed in this session (mail sent to it): read them again
function FM.WorthOthersChanged()
    others = nil
end

-- A short hash of what a reading of all characters saw: every character's readings and the account bank
local function SawAll(me, seen, flags, account)
    local parts = { me .. "=" .. seen }
    for char, s in pairs(flags) do parts[#parts + 1] = char .. "=" .. s end
    table_sort(parts)
    if account then parts[#parts + 1] = "+a" end
    return FM.Hash(table_concat(parts, ";"))
end

-- Your gold, what you hold from the AH (see the top) and what that saw ("h" + "b" bank, "m" mailbox, "c" = counted
-- at cost, FRV-106) right now, then the same of all your characters together and the hash of what that saw (FRV-37);
-- nil while the gold can't be read.
-- What you hold: of every item with lots (trade/Basis.lua: bought on the AH, or crafted from what you bought, and
-- not sold since), the units you really hold (bags, bank, mailbox, purchases still in the mail, your auctions), at
-- most the lots' units, at what the newest of them cost; plus your running auctions' deposits and the money of sold
-- auctions on its way.
-- detail = true (FM.HeldBreakdown): a sixth value says what the two sums are made of, { own = part, all = part },
-- part = { items = { { key, units = counted, have = held in all, lots = units the logs say you hold, value,
-- where = { place = units } }, ... }, deposits, sold = { { key, qty, money }, ... }, total }; all.othersSold = the
-- other characters' sales on the way, the same way (their money is in all.others); running = the auctions still
-- running with their prices, { { key, qty, unit, deposit, commodity, post }, ... } (FRV-473, Auctions). Read only: the
-- next reading may be the same one
local function Read(r, char, now, rest)
    local units, seen = {}, "h"
    local where = {} -- key -> { place = units }
    local place = "bags"
    local function add(key, n, at)
        units[key] = (units[key] or 0) + n
        local w = where[key]
        if not w then
            w = {}
            where[key] = w
        end
        local p = at or place
        w[p] = (w[p] or 0) + n
    end
    local function addIndex(index)
        for id, e in pairs(index) do add(tostring(id), e.free or e.all) end
    end
    if FM.BagIndex then addIndex(FM.BagIndex()) end
    -- the bank: as scanned this session (open now or earlier), else as last seen
    place = "bank"
    local index, scanned
    if FM.BankIndex then index, scanned = FM.BankIndex() end
    local bank = type(r.bank) == "table" and r.bank[char]
    if scanned then
        addIndex(index)
        seen = seen .. "b"
    elseif AddReading(bank, add) then
        seen = seen .. "b"
    end
    place = "mail"
    local mailT, read = AddMailbox(type(r.mailbox) == "table" and r.mailbox[char], add)
    if read then seen = seen .. "m" end
    -- what all characters saw is told without the rule: the others' records carry none, and the hash must be the
    -- same whoever is logged in
    local places = seen
    seen = seen .. RULE
    InTransit(r, char, mailT or FM.loginAt or now, add)
    local notes = { deposits = 0, sold = {}, running = {} }
    local money = AllAuctions(r, char, now, mailT, add, nil, notes)
    local parts = { own = { items = {} }, all = { items = {} } }
    -- what you hold set against your lots (trade/Basis.lua)
    local function Sum(book, held, part, places)
        if not book then return 0 end
        local sum, items = FM.LotsHeld(book.lots, book.Recipe, held)
        for _, item in ipairs(items) do item.where = places(item.key) end
        part.items = items
        return sum
    end
    local held = money + Sum(FM.BasisBook and FM.BasisBook(r, char), units, parts.own,
        function(key) return where[key] or {} end)
    -- all your characters together: this one live, the others as saved, mail between them that the receiver's
    -- mailbox reading hasn't seen yet, and the account bank
    local allUnits = {}
    local function addAll(key, n) allUnits[key] = (allUnits[key] or 0) + n end
    for key, n in pairs(units) do addAll(key, n) end
    for key, n in pairs(rest.units) do addAll(key, n) end
    AddSent(r, char, now, addAll)
    local account = AddReading(r.accountBank, addAll)
    local all = money + rest.money + Sum(FM.BasisBook and FM.BasisBook(r, nil), allUnits, parts.all,
        function(key)
            -- this character's places, the rest with your other characters (their bags, bank, mail, auctions)
            local w = {}
            for p, u in pairs(where[key] or {}) do w[p] = u end
            local elsewhere = allUnits[key] - (units[key] or 0)
            if elsewhere > 0 then w.others = elsewhere end
            return w
        end)
    parts.own.deposits, parts.own.sold, parts.own.total = notes.deposits, notes.sold, math_floor(held + 0.5)
    -- the other characters' auctions: their deposits and sold money in one sum
    parts.all.deposits, parts.all.sold, parts.all.total = notes.deposits, notes.sold, math_floor(all + 0.5)
    parts.all.others, parts.all.othersSold = rest.money, rest.sold
    parts.own.units, parts.all.units = units, allUnits
    -- the list of this character's auctions the reading was made from (FRV-470)
    parts.own.list, parts.all.list = notes.list, notes.list
    -- the auctions still running with their prices (FRV-473): this character's, and every character's
    parts.own.running = notes.running
    local running = {}
    for _, e in ipairs(notes.running) do running[#running + 1] = e end
    for _, e in ipairs(rest.running or {}) do running[#running + 1] = e end
    parts.all.running = running
    return { math_floor(held + 0.5), seen, math_floor(all + 0.5), SawAll(char, places, rest.flags, account), parts }
end

-- What a reading is made of, its gold aside (FRV-868): bags, bank, mailbox and mail as read, your auctions, the logs, the
-- lots, what your other characters hold. The bags, the bank's scan, the books and the others' reading are new tables when they
-- change. An input that is missing here shows an old number: whatever a reading reads belongs in it
local function Inputs(r, char, rest)
    local function Of(field)
        return type(r[field]) == "table" and r[field][char] or false
    end
    local index, scanned
    if FM.BankIndex then index, scanned = FM.BankIndex() end
    local key = { r, char, rest, FM.BagIndex and FM.BagIndex() or false, index or false, scanned or false,
        Of("bank"), Of("mailbox"), r.accountBank or false, FM.loginAt or false, FM.itemsVersion or 0,
        FM.BasisBook and FM.BasisBook(r, char) or false, FM.BasisBook and FM.BasisBook(r, nil) or false, (select(2, Names(r))) }
    AddVersions(key)
    AddLog(key, Of("sent"))
    for _, name in ipairs({ "buys", "invoices", "posts", "events" }) do AddLog(key, r[name]) end
    local function AddOwned(owned)
        owned = type(owned) == "table" and owned or {}
        for _, field in ipairs({ "t", "q", "full", "v", "list" }) do key[#key + 1] = owned[field] or false end
    end
    AddOwned(Of("owned"))
    local neutral = FM.NeutralBucket()
    if neutral then
        AddLog(key, neutral.posts)
        AddLog(key, neutral.events)
        AddOwned(type(neutral.owned) == "table" and neutral.owned[char])
    end
    return key
end

-- The last reading, kept while what it is made of stands (Inputs) and no auction, post or mail of it ran out (Until): the
-- Profit tab asks for it at each draw. None is kept while a post's deposit waits for its item's data
local kept -- { key, at, till, answer }
function FM.WorthNow(detail)
    local gold = GetMoney and GetMoney()
    if not IsNumber(gold) then return nil end
    local r = FM.R()
    local char = FM.PlayerName()
    local now = FM.Now()
    local rest = Others(r, char, now)
    local key = Inputs(r, char, rest)
    local a
    if kept and now >= kept.at and now < kept.till and Same(kept.key, key) then
        a = kept.answer
    else
        FirstChange()
        a = Read(r, char, now, rest)
        local till = FirstChange()
        kept = not (FM.DepositsPending and FM.DepositsPending()) and { key = key, at = now, till = till, answer = a } or nil
    end
    return gold, a[1], a[2], a[3], a[4], detail and a[5] or nil
end
