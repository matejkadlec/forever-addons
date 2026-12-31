local _, FM = ...

-- The purchase log (R.buys, trade/Cost.lua) against your AH mail: every commodity purchase sends a "buyer" mail with its units
-- and what the AH took. Each read of the inbox sets the lines whose mails say less than their quote (FM.BuysPaid, FRV-914);
-- the log as it was until 1.36 was mended once per realm bucket (FM.RepairBuys)

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor

-- Lines of the log were set where they stand: its length and newest line can be the same as before, so what reads the log once
-- per change of it asks for this number too (FM.LastBought, trade/Cost.lua, FRV-1226)
local function LinesSet() FM.buysVersion = (FM.buysVersion or 0) + 1 end

---------------------------------------------------------------- the repair of the log (FRV-102)
-- Once per realm bucket (r.buysRepair): the log as it was until 1.36 (see the top of this file) is mended from your AH
-- mail. Every commodity purchase sends a "buyer" mail with its units and the real total, several for more than 16
-- stacks (R.invoices, scan/Ledger.lua; core/Realm.lua runs FM.RepairMailLog first, so a mail logged twice until 1.37
-- counts once):
--   1. a line gets the total of its purchase's mail: the same character, item, units, sent within 15 minutes of the
--      line (the nearest one not taken yet); a line no such mail takes gets the mails of a purchase that came as
--      several (FM.SplitMails, 1.40.6, FRV-113: until then each of them was added as a purchase of its own in 2)
--   2. a mail of an item the log holds lines of, with no line, sent after the log's first line: the purchase that was
--      never logged (its quote was over 20 s old), added as a line at the mail's time
--   3. a line without a mail (not read yet, or gone) of an item the sniper buys, above its sniper price per unit: that
--      price (an upper bound: the sniper never pays more)
-- A line without a character (before 1.15.5) takes a mail of any character, as the Profit tab matches it. Then the
-- craft log follows (FM.RepairCraftBasis, trade/Crafts.lua). r.buysRepaired = { t, fixed, added, capped, crafts } says
-- what it did; a chat line too
-- 2 since 1.36.5: a bucket the first version (1.36.3, a build of the same pull request in the maintainer's game) left
-- at 1 gets what that version missed (RepairAfterFirst)
-- 3 since 1.40.6 (FRV-113): a bucket at 1 or 2 loses the copies the repair made (DropCopies)
local BUYS_REPAIR = 3
FM.BUYS_REPAIR = BUYS_REPAIR -- the test of FRV-437 marks a bucket one above it
local REPAIR_MATCH = 15 * 60

-- The buyer mails by "char|item name|units", and the same mails by "item name|units" for a line without a character
-- (before 1.15.5: it counts for every character, as trade/Performance.lua matches it): { { sent, money, qty }, ... };
-- the same mails by "char|item name" and "item name" (any units) for a purchase that came as several
local function MailsOf(r)
    local out, anyChar, byItem, anyItem = {}, {}, {}, {}
    local function add(map, k, m)
        map[k] = map[k] or {}
        table.insert(map[k], m)
    end
    for _, line in ipairs(type(r.invoices) == "table" and r.invoices or {}) do
        local f = FM.Split(line, ",")
        local sent = f[3] == "buyer" and f[2] and f[4] and FM.Unstamp(f[1])
        local qty, money = FM.Dec(f[6]), FM.Dec(f[7])
        if sent and qty and money and money > 0 then
            local m = { sent = sent, money = money, char = f[2], qty = qty }
            add(out, f[2] .. "|" .. f[4] .. "|" .. qty, m)
            add(anyChar, f[4] .. "|" .. qty, m)
            add(byItem, f[2] .. "|" .. f[4], m)
            add(anyItem, f[4], m)
        end
    end
    return out, anyChar, byItem, anyItem
end

-- The mails not taken yet of a list
local function Untaken(list)
    local out = {}
    for _, m in ipairs(list or {}) do
        if not m.taken then out[#out + 1] = m end
    end
    return out
end

-- The nearest mail not taken yet within REPAIR_MATCH of t, or nil
local function NearestMail(list, t)
    local best, gap
    for _, m in ipairs(list or {}) do
        local d = math.abs(m.sent - t)
        if not m.taken and d <= REPAIR_MATCH and (not gap or d < gap) then best, gap = m, d end
    end
    return best
end

-- A bucket the first version of the repair (1.36.3) already mended: it matched only lines with a character, so a line
-- without one (before 1.15.5) kept its total and its mail was added as a second line, at the mail's exact minute and
-- total under the mail's character. Now such a line takes that mail's total and the added copy goes. The craft log
-- stays as it is (the totals it was worked out from are gone); a backup from before 1.36.3 gets the whole repair
local function RepairAfterFirst(r)
    local buys = type(r.buys) == "table" and r.buys or nil
    if not buys or #buys == 0 then return nil end
    local names = type(r.names) == "table" and r.names or {}
    local _, anyChar = MailsOf(r)
    local lines, exact = {}, {}
    for i, line in ipairs(buys) do
        local t, key, qty, total, who = line:match("^(%d+),([^,]+),(%d+),(%d+),?([^,]*)$")
        local l = { raw = line, t = tonumber(t), key = key, qty = tonumber(qty), total = tonumber(total), who = who }
        lines[i] = l
        if l.t and l.who ~= "" then
            local k = l.t .. "|" .. key .. "|" .. qty .. "|" .. who
            exact[k] = exact[k] or {}
            table.insert(exact[k], l)
        end
    end
    local fixed, dropped = 0, 0
    for _, l in ipairs(lines) do
        local name = l.t and l.who == "" and names[l.key]
        local m = name and NearestMail(anyChar[name .. "|" .. l.qty], l.t)
        if m then
            m.taken = true
            if m.money ~= l.total then
                l.total, l.changed = m.money, true
                fixed = fixed + 1
            end
            for _, d in ipairs(exact[m.sent .. "|" .. l.key .. "|" .. l.qty .. "|" .. m.char] or {}) do
                if not d.drop and d.total == m.money then
                    d.drop = true
                    dropped = dropped + 1
                    break
                end
            end
        end
    end
    local out = {}
    for _, l in ipairs(lines) do
        if not l.drop then
            out[#out + 1] = l.changed and string.format("%d,%s,%d,%d,", l.t, l.key, l.qty, math_floor(l.total + 0.5)) or l.raw
        end
    end
    for i = 1, math.max(#buys, #out) do buys[i] = out[i] end
    LinesSet()
    local result = { t = FM.Now(), fixed = fixed, dropped = dropped, after = 1 }
    r.buysRepaired = result
    if fixed + dropped > 0 and C_Timer and FM.Print then
        C_Timer.After(5, function()
            FM.Print(string.format("Purchase log repaired again: %d old purchases priced from your AH mail, %d copies of them removed. The material cost of your crafts stays as 1.36.3 left it.",
                fixed, dropped))
        end)
    end
    return result
end

-- 3 (1.40.6, FRV-113): the copies the repair made in a bucket it mended (at 1 or 2). Its step 2 took a buyer mail
-- without a line for a purchase never logged, but
--   (a) a mail logged twice until 1.37 (FRV-106) had two lines in R.invoices: the second got a purchase line of its
--       own next to the purchase's line; FM.RepairMailLog removed that mail since, the copy stayed
--   (b) a purchase that came as several mails (FM.SplitMails) got a line per mail next to its own line, which no mail
--       of its units took (the mails hold the right totals)
-- A line the repair added sits on its mail's sent minute (a logged purchase has its second) and is no newer than the
-- repair (`before`, r.buysRepaired.t). The logged purchases take their mails first, then the added lines (the nearest
-- one not taken of the same character, item and units within 15 minutes). Dropped:
--   (a) an added line that has no mail left, when another line of the same character, item, units and total lies
--       within 15 minutes of it (the purchase it copied)
--   (b) a line without a mail whose units two or more added lines of the same character and item, each on its own
--       mail's minute and within 2 minutes of it, add up to
-- On the maintainer's saved variables of 2026-11-22 22:49: 6 lines, 6g 15s 30c. r.buysCopies = { t, dropped, total
-- (their copper), mails = how many were (b) }; a chat line too. Returns how many lines went
local function DropCopies(r, before)
    local buys = type(r.buys) == "table" and r.buys or nil
    if not buys or #buys == 0 or not before then return 0 end
    local names = type(r.names) == "table" and r.names or {}
    local mails, anyChar = MailsOf(r)
    local lines, byKey = {}, {}
    for i, line in ipairs(buys) do
        local t, key, qty, total, who = line:match("^(%d+),([^,]+),(%d+),(%d+),?([^,]*)$")
        t, qty, total = tonumber(t), tonumber(qty), tonumber(total)
        if t and qty and total then
            local l = { i = i, t = t, key = key, qty = qty, total = total, who = who, added = t % 60 == 0 and t <= before }
            lines[#lines + 1] = l
            byKey[key] = byKey[key] or {}
            table.insert(byKey[key], l)
        end
    end
    local function MailList(l)
        local name = names[l.key]
        if not name then return nil end
        if l.who ~= "" then return mails[l.who .. "|" .. name .. "|" .. l.qty] end
        return anyChar[name .. "|" .. l.qty]
    end
    -- the logged purchases take their mails first, then the lines the repair added
    for pass = 1, 2 do
        for _, l in ipairs(lines) do
            if l.added == (pass == 2) then
                local m = NearestMail(MailList(l), l.t)
                if m then m.taken, l.mail = true, m end
            end
        end
    end
    local drop, split = {}, 0
    -- (a) a copy of a mail logged twice
    for _, l in ipairs(lines) do
        if l.added and not l.mail then
            for _, o in ipairs(byKey[l.key]) do
                if o ~= l and not drop[o.i] and o.who == l.who and o.qty == l.qty and o.total == l.total
                    and math.abs(o.t - l.t) <= REPAIR_MATCH then
                    drop[l.i] = true
                    break
                end
            end
        end
    end
    -- (b) a purchase whose mails were added as lines of their own
    for _, l in ipairs(lines) do
        if not l.mail and not drop[l.i] then
            local parts = {}
            for _, o in ipairs(byKey[l.key]) do
                if o.added and o.mail and o.mail.sent == o.t and not o.part and not drop[o.i] and o.who == l.who then
                    parts[#parts + 1] = { qty = o.qty, sent = o.t, line = o }
                end
            end
            local taken = FM.SplitMails(parts, l.qty, l.t)
            if taken then
                for _, p in ipairs(taken) do p.line.part = true end
                drop[l.i] = true
                split = split + 1
            end
        end
    end
    local out, dropped, total = {}, 0, 0
    for i, line in ipairs(buys) do
        if drop[i] then
            dropped = dropped + 1
            total = total + (tonumber(line:match("^%d+,[^,]+,%d+,(%d+)")) or 0)
        else
            out[#out + 1] = line
        end
    end
    if dropped == 0 then return 0 end
    for i = 1, math.max(#buys, #out) do buys[i] = out[i] end
    LinesSet()
    r.buysCopies = { t = FM.Now(), dropped = dropped, total = total, mails = split }
    if C_Timer and FM.Print then
        C_Timer.After(5, function()
            FM.Print(string.format("Purchase log repaired: %d purchases that stood in it twice removed, %s: %d copies of an AH mail that was logged twice, %d purchases that came as several mails.",
                dropped, FM.FormatMoney(total), dropped - split, split))
        end)
    end
    return dropped
end

function FM.RepairBuys(r)
    if type(r) ~= "table" or (type(r.buysRepair) == "number" and r.buysRepair >= BUYS_REPAIR) then return nil end
    local was = r.buysRepair
    r.buysRepair = BUYS_REPAIR
    if was == 1 or was == 2 then
        -- the time of the repair that mended it: the lines it added are no newer. A bucket it marked with an empty log
        -- has no r.buysRepaired: it added nothing, and every line since is a logged purchase (review round 2)
        local before = type(r.buysRepaired) == "table" and tonumber(r.buysRepaired.t) or nil
        local result = was == 1 and RepairAfterFirst(r) or nil
        DropCopies(r, before)
        return result
    end
    local buys = type(r.buys) == "table" and r.buys or nil
    if not buys or #buys == 0 then return nil end
    local names = type(r.names) == "table" and r.names or {}
    local mails, anyChar, byItem, anyItem = MailsOf(r)
    local saved = type(r.snipe) == "table" and type(r.snipe.saved) == "table" and r.snipe.saved or {}
    local lines, hasLines, first = {}, {}, nil
    for _, line in ipairs(buys) do
        local t, key, qty, total, who = line:match("^(%d+),([^,]+),(%d+),(%d+),?([^,]*)$")
        t, qty, total = tonumber(t), tonumber(qty), tonumber(total)
        if t and qty and total then
            lines[#lines + 1] = { t = t, key = key, qty = qty, total = total, who = who }
            hasLines[key] = true
            if not first or t < first then first = t end
        else
            lines[#lines + 1] = { raw = line, t = tonumber(line:match("^(%d+),")) or 0 } -- kept as it is
        end
    end
    local fixed, added, capped = 0, 0, 0
    -- 1. each line its purchase's mail
    for _, l in ipairs(lines) do
        local name = l.key and names[l.key]
        local list = name and (l.who ~= "" and mails[l.who .. "|" .. name .. "|" .. l.qty] or (l.who == "" and anyChar[name .. "|" .. l.qty]))
        local best = list and NearestMail(list, l.t)
        if best then
            best.taken = true
            l.mailed = true
            if best.money ~= l.total then
                l.total = best.money
                fixed = fixed + 1
            end
        end
    end
    -- a line no mail of its units took: the mails of a purchase that came as several (FRV-113)
    for _, l in ipairs(lines) do
        local name = not l.raw and not l.mailed and names[l.key]
        local list = name and (l.who ~= "" and byItem[l.who .. "|" .. name] or (l.who == "" and anyItem[name]))
        local parts = list and FM.SplitMails(Untaken(list), l.qty, l.t)
        if parts then
            local money = 0
            for _, m in ipairs(parts) do
                m.taken = true
                money = money + m.money
            end
            l.mailed = true
            if money ~= l.total then
                l.total = money
                fixed = fixed + 1
            end
        end
    end
    -- 2. the purchases that have a mail and no line
    local keyOf = {}
    for key, name in pairs(names) do
        if hasLines[key] or not keyOf[name] then keyOf[name] = key end
    end
    for k, list in pairs(mails) do
        local who, name, qty = k:match("^(.-)|(.*)|(%d+)$")
        local key = name and keyOf[name]
        if key and hasLines[key] then
            for _, m in ipairs(list) do
                if not m.taken and m.sent >= first then
                    m.taken = true
                    lines[#lines + 1] = { t = m.sent, key = key, qty = tonumber(qty), total = m.money, who = who, mailed = true }
                    added = added + 1
                end
            end
        end
    end
    -- 3. a line without a mail: at most the sniper's price
    for _, l in ipairs(lines) do
        local price = l.key and not l.raw and not l.mailed and type(saved[l.key]) == "table" and tonumber(saved[l.key].p)
        if price and price > 0 and l.total > price * l.qty then
            l.total = price * l.qty
            capped = capped + 1
        end
    end
    -- the log in time order again (added lines between the others; equal times keep their order)
    local order = {}
    for i in ipairs(lines) do order[i] = i end
    table.sort(order, function(a, b)
        local ta, tb = lines[a].t, lines[b].t
        if ta ~= tb then return ta < tb end
        return a < b
    end)
    local old = {}
    for i, line in ipairs(buys) do old[i] = line end
    for i, index in ipairs(order) do
        local l = lines[index]
        buys[i] = l.raw or string.format("%d,%s,%d,%d,%s", l.t, l.key, l.qty, math_floor(l.total + 0.5), l.who or "")
    end
    LinesSet()
    -- the crafts made from those purchases recorded their materials' basis from the old log (trade/Crafts.lua)
    local crafts = 0
    if fixed + added + capped > 0 and FM.RepairCraftBasis then crafts = FM.RepairCraftBasis(r, old) or 0 end
    local result = { t = FM.Now(), fixed = fixed, added = added, capped = capped, crafts = crafts }
    r.buysRepaired = result
    if fixed + added + capped > 0 and C_Timer and FM.Print then
        C_Timer.After(5, function()
            FM.Print(string.format("Purchase log repaired: %d totals from your AH mail, %d purchases added that were never logged, %d capped at your sniper price, %d crafts' material cost worked out again.",
                fixed, added, capped, crafts))
        end)
    end
    return result
end

---------------------------------------------------------------- what the AH took (FRV-914)
-- A purchase is logged at its quote (FM.LogPurchase), but the server fills it with the cheapest units it has when the confirm
-- arrives: units listed cheaper in between make it take less, and only the won mail says so. Then its line gets the mail's
-- total, and so do its units on their way into your pool (FM.PoolPaid). A line is set only where its mails are sure:
--   1. a purchase whose mail, or mails (FM.SplitMails), add up to its own total has them, and its line stays
--   2. of what is left, a line is set to a mail of exactly its units for less than its total, when that is the only such mail
--      near it and no other purchase near that mail can have it: none of the same units, and none of more units without a mail
--      of its own, which it could be a part of (FRV-1214: two purchases of one item within minutes, both for less)
--   3. then a line is set when it is the only purchase of the item near it without its mails, and the mails near it that no
--      purchase has hold exactly its units, for less than its total
-- Everything else stays at its quote until a later read logs another mail of the item: the rest of a purchase's mails can be
-- behind the ones the inbox shows. A line never goes up: no mail in the maintainer's log was dearer than its quote
local PAID_MATCH = 4 * 60 -- a purchase's mail is sent within this of its line
local PAID_SPAN = 3600 -- the lines and mails looked at around the mails a read logged; the lines set lie within half of it

-- lines = { { t, qty, total }, ... }, mails = { { sent, qty, money }, ... }: those of one item and character. Returns the
-- lines whose mails say less, each with what they say as its `paid`
local function PaidLess(lines, mails)
    for _, l in ipairs(lines) do
        local best, gap
        for _, m in ipairs(mails) do
            local d = math.abs(m.sent - l.t)
            if not m.taken and m.qty == l.qty and m.money == l.total and d <= PAID_MATCH and (not gap or d < gap) then
                best, gap = m, d
            end
        end
        if best then best.taken, l.mailed = true, true end
    end
    for _, l in ipairs(lines) do
        local parts = not l.mailed and FM.SplitMails(Untaken(mails), l.qty, l.t) or {}
        local money = 0
        for _, m in ipairs(parts) do money = money + m.money end
        if money == l.total then
            l.mailed = true
            for _, m in ipairs(parts) do m.taken = true end
        end
    end
    local less = {}
    -- the only mail no purchase has that holds exactly a line's units for less, near it; nil without one or with several
    local function OwnMail(l)
        local own
        for _, m in ipairs(mails) do
            if not m.taken and m.qty == l.qty and m.money > 0 and m.money < l.total and math.abs(m.sent - l.t) <= PAID_MATCH then
                if own then return nil end
                own = m
            end
        end
        return own
    end
    for _, l in ipairs(lines) do
        local m = not l.mailed and OwnMail(l) or nil
        for _, o in ipairs(m and lines or {}) do
            if o ~= l and not o.mailed and math.abs(o.t - m.sent) <= PAID_MATCH
                and (o.qty == l.qty or o.qty > l.qty and not OwnMail(o)) then
                m = nil
                break
            end
        end
        if m then
            m.taken, l.mailed, l.paid = true, true, m.money
            less[#less + 1] = l
        end
    end
    for _, l in ipairs(lines) do
        local alone, qty, money = not l.mailed, 0, 0
        for _, o in ipairs(lines) do
            -- (a mail near both could be either's)
            if o ~= l and not o.mailed and math.abs(o.t - l.t) <= 2 * PAID_MATCH then alone = false end
        end
        for _, m in ipairs(mails) do
            if not m.taken and math.abs(m.sent - l.t) <= PAID_MATCH then qty, money = qty + m.qty, money + m.money end
        end
        if alone and qty == l.qty and money > 0 and money < l.total then
            l.paid = money
            less[#less + 1] = l
        end
    end
    return less
end

-- After a read of the inbox: logged = the mails it logged (scan/Ledger.lua: { sent, list, record }), which are in R.invoices
-- by now. Returns how many lines it set
function FM.BuysPaid(logged)
    local r, char = FM.R(), FM.PlayerName()
    local buys = type(r.buys) == "table" and r.buys or {}
    local first, last
    local keyOf = {} -- the won mails' names -> their item's key
    for _, mail in ipairs(logged) do
        if mail.list == "invoices" and mail.record[2] == "buyer" then
            first, last = math.min(first or mail.sent, mail.sent), math.max(last or mail.sent, mail.sent)
            keyOf[mail.record[3]] = true
        end
    end
    if not first or #buys == 0 then return 0 end
    local nameKeys, items = (FM.KeptNameKeys or FM.NameKeys)(r), {}
    for name in pairs(keyOf) do
        local key = FM.MailKey(nameKeys, name)
        keyOf[name] = key
        if key then items[key] = { lines = {}, mails = {} } end
    end
    for i = #buys, 1, -1 do -- newest last
        local t, key, qty, total, who = buys[i]:match("^(%d+),([^,]+),(%d+),(%d+),?([^,]*)$")
        t = tonumber(t)
        if t and t < first - PAID_SPAN then break end
        local item = t and t <= last + PAID_SPAN and who == char and items[key]
        if item then
            table.insert(item.lines, { i = i, t = t, key = key, qty = tonumber(qty), total = tonumber(total) })
        end
    end
    for _, line in ipairs(FM.ReadLog(r.invoices, math_floor((first - PAID_SPAN - FM.EPOCH) / 60))) do
        local f = line.f
        local item = f[3] == "buyer" and f[2] == char and items[keyOf[f[4]]]
        local qty, money = FM.Dec(f[6]), FM.Dec(f[7])
        if item and qty and money then
            table.insert(item.mails, { sent = FM.EPOCH + line.t * 60, qty = qty, money = money })
        end
    end
    local set = 0
    for key, item in pairs(items) do
        for _, l in ipairs(PaidLess(item.lines, item.mails)) do
            if l.t >= first - PAID_SPAN / 2 and l.t <= last + PAID_SPAN / 2 then
                buys[l.i] = string.format("%d,%s,%d,%d,%s", l.t, key, l.qty, l.paid, char)
                if FM.PoolPaid then FM.PoolPaid(key, l.t, l.paid / l.total) end
                set = set + 1
            end
        end
    end
    if set > 0 then LinesSet() end
    return set
end
