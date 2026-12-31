local _, FM = ...

-- What your AH logs say since a moment (FRV-1217; until 1.248.3 in trade/Performance.lua): the purchases, the AH mails, the
-- posts and what vendors took and gave, of one character or of all of them together. The Profit tab (trade/Performance.lua)
-- and the books of what your units cost (trade/Basis.lua) are worked out from the same lists.

local type = type
local ipairs = ipairs
local pairs = pairs
local tonumber = tonumber
local math_min = math.min
local math_abs = math.abs
local table_insert = table.insert

local Dec = FM.Dec

local MAIL_MATCH = 12 * 3600 -- a won auction's mail matches a logged purchase this close to it

-- pause (every function below; FM.BasisBookAhead, FRV-1217): called between two entries, where the work may wait for the
-- next frame; true says that a log changed meanwhile, and the work is given up (nil)

-- Your purchases since from (R.buys "t,key,qty,total,char"), of char or without one of all your characters:
-- key -> { { t, qty, total, who, ref }, ... } and all of them. A line without a character (before 1.15.5) is its
-- writer's (FM.BuyOwner, core/Store.lua, FRV-230: until 1.63 it counted for every character, so a character made
-- later showed the first one's old purchases as a loss); who = that character, ref = the character field as the line
-- has it, which an own-gear mark of the purchase names (FM.GearRef)
local function Purchases(r, char, from, pause)
    local byKey, all = {}, {}
    for index, line in ipairs(type(r.buys) == "table" and r.buys or {}) do
        if pause and pause() then return nil end
        local t, key, qty, total, ref = line:match("^(%d+),([^,]+),(%d+),(%d+),?([^,]*)$")
        t, qty, total = tonumber(t), tonumber(qty), tonumber(total)
        if t and t >= from and qty and qty > 0 and total then
            local who = FM.BuyOwner(r, t, ref)
            if who == "" or not char or who == char then
                -- id: the line, the same in every view (FM.OwnUse)
                local b = { t = t, key = key, qty = qty, total = total, who = who, ref = ref, id = "b" .. index }
                byKey[key] = byKey[key] or {}
                byKey[key][#byKey[key] + 1] = b
                all[#all + 1] = b
            end
        end
    end
    return byKey, all
end

-- Your posts since from, of char or without one of all your characters, by character and item:
-- who -> key -> { { t, qty, unit = the price, duration, kind, aid = the auction ID }, ... } (an expired mail belongs to a post of its own character)
local function PostsOf(r, char, from, byChar, pause)
    for index, line in ipairs(type(r.posts) == "table" and r.posts or {}) do
        if pause and pause() then return end
        local f = FM.Split(line, ",")
        if f[2] and f[3] and (not char and FM.LedgerHas(r, f[2]) or f[2] == char) then
            local t = FM.Unstamp(f[1])
            if t and t >= from then
                byChar[f[2]] = byChar[f[2]] or {}
                local byKey = byChar[f[2]]
                byKey[f[3]] = byKey[f[3]] or {}
                local list = byKey[f[3]]
                -- known: what the post or your sale mails say its deposit was (FRV-226, trade/Cost.lua)
                list[#list + 1] = { t = t, qty = Dec(f[4]) or 1, unit = Dec(f[5]), duration = tonumber(f[6]), kind = f[7], aid = f[8],
                    known = FM.PostDepositKnown and FM.PostDepositKnown(r, index) or nil }
            end
        end
    end
end

-- At your faction's Auction House, then at the neutral ones (FRV-896)
local function Posts(r, char, from, pause)
    local byChar = {}
    for _, ledger in ipairs(FM.Ledgers(r)) do PostsOf(ledger, char, from, byChar, pause) end
    return byChar
end

-- What the tab counts of your AH logs since cover, of char or (char = nil) of all your characters together: the
-- purchases (R.buys; own gear, FRV-93, taken out), your AH mails (a won auction that is no logged purchase's mail is
-- a purchase too: won), your posts with their deposits, the own-gear marks to take back in what you held (fixes), and
-- what you sold to and bought from vendors (vendor = { sales, buys }, FRV-469: { t, key, qty, money, who, name }).
-- trade/Basis.lua works out what your units cost from the same lists
local function Intake(r, char, cover, pause)
    local all = char == nil
    local nameKeys = (FM.KeptNameKeys or FM.NameKeys)(r)
    local buysByKey, buys = Purchases(r, char, cover, pause)
    local posts = Posts(r, char, cover, pause)
    if not buys then return nil end
    -- mail money counts when you read the mail (before 1.15.13: when it was sent): until then the readings still
    -- hold the auction or its sold money, and a won item isn't in your bags yet
    local invoices = {}
    for index, line in ipairs(type(r.invoices) == "table" and r.invoices or {}) do
        if pause and pause() then return nil end
        local f = FM.Split(line, ",")
        local sent = FM.Unstamp(f[1])
        local t = FM.Unstamp(f[11]) or sent
        if f[2] and (all or f[2] == char) and t and t >= cover then
            -- key: the mail's item, nil while its name tells none (FM.MailKey: a variant's mail is its item's, FRV-929)
            invoices[#invoices + 1] = { t = t, sent = sent, stamp = f[1], who = f[2], kind = f[3], name = f[4] or "?",
                key = FM.MailKey(nameKeys, f[4]), id = "i" .. index,
                qty = Dec(f[6]) or 1, money = Dec(f[7]) or 0, deposit = Dec(f[9]) or 0, cut = Dec(f[10]) or 0 }
        end
    end
    -- own gear (FRV-93, scan/worth/): the units of a purchase one of your characters equipped leave the tab (its
    -- money, Bought, the cost of a later sale); Own takes them off a purchase of qty units, fixes keeps
    -- their marks for what you held (Build). Purchases with the same ref share its marks in order
    local gear = FM.OwnGear and FM.OwnGear(r) or {}
    local fixes = {}
    local function Own(ref, item, qty, arrival, who)
        local e = gear[ref .. "|" .. item]
        if not e or e.units <= 0 then return 0 end
        local n = math_min(qty, e.units)
        e.units = e.units - n
        if not e.fixed then
            e.fixed = true
            fixes[#fixes + 1] = { arrival = arrival, who = who, marks = e.list }
        end
        return n
    end
    -- won auctions from your mail; a commodity purchase is in the purchase log already (its mail is skipped)
    for _, inv in ipairs(invoices) do
        if pause and pause() then return nil end
        if inv.kind == "buyer" then
            for _, b in ipairs(inv.key and buysByKey[inv.key] or {}) do
                if not b.mailed and b.qty == inv.qty and (b.who == "" or b.who == inv.who)
                    and math_abs(b.t - inv.sent) <= MAIL_MATCH then
                    b.mailed, inv.logged = true, true
                    break
                end
            end
        end
    end
    -- a purchase of more than 16 stacks came as several mails (FM.SplitMails, core/Store.lua; FRV-113): its line takes
    -- them, until 1.40.6 each counted as a won auction and the purchase twice
    local open = {} -- key -> the buyer mails no line took
    for _, inv in ipairs(invoices) do
        local key = inv.kind == "buyer" and not inv.logged and inv.key
        if key then
            open[key] = open[key] or {}
            table_insert(open[key], inv)
        end
    end
    for key, list in pairs(open) do
        for _, b in ipairs(buysByKey[key] or {}) do
            if not b.mailed then
                local candidates = {}
                for _, inv in ipairs(list) do
                    if not inv.logged and (b.who == "" or b.who == inv.who) then candidates[#candidates + 1] = inv end
                end
                local parts = FM.SplitMails(candidates, b.qty, b.t)
                if parts then
                    b.mailed = true
                    for _, inv in ipairs(parts) do inv.logged = true end
                end
            end
        end
    end
    for _, inv in ipairs(invoices) do
        if inv.kind == "buyer" then
            local key = inv.key
            local logged = inv.logged
            local own = not logged and inv.stamp and Own(FM.GearRef("i", inv.stamp, inv.who), inv.name, inv.qty, inv.t, inv.who) or 0
            if own > 0 then
                inv.money = inv.money * (inv.qty - own) / inv.qty
                inv.qty = inv.qty - own
            end
            if not logged and inv.qty > 0 then
                inv.won = true
                if key then
                    -- taken (mailed), so the next won auction's mail of the item can't take it for a logged purchase
                    -- and drop out (FRV-75)
                    buysByKey[key] = buysByKey[key] or {}
                    table_insert(buysByKey[key], { t = inv.sent, qty = inv.qty, total = inv.money, who = inv.who, mailed = true })
                end
            end
        end
    end
    -- own gear of the purchase log (after the mails found their purchases: they match its full quantity)
    for _, b in ipairs(buys) do
        local own = Own(FM.GearRef("b", b.t, b.ref), b.key, b.qty, b.t, b.who)
        if own > 0 then
            b.total = b.total * (b.qty - own) / b.qty
            b.qty = b.qty - own
        end
    end
    -- the deposit paid at each post (it comes back with the sale)
    for _, byKey in pairs(posts) do
        for key, list in pairs(byKey) do
            for _, post in ipairs(list) do
                if pause and pause() then return nil end
                post.deposit = FM.PostDeposit and FM.PostDeposit(key, post.qty, post.duration, post.kind, post.known, post.t) or 0
            end
        end
    end
    -- vendors (FRV-469, scan/Vendor.lua)
    local vendor = { sales = {}, buys = {} }
    for _, line in ipairs(type(r.vendor) == "table" and r.vendor or {}) do
        if pause and pause() then return nil end
        local e = FM.ParseVendorLine and FM.ParseVendorLine(line)
        if e and e.qty > 0 and e.t >= cover and (all or e.who == char) then
            e.name = FM.GetName and FM.GetName(e.key) or e.key
            local list = e.kind == "s" and vendor.sales or vendor.buys
            list[#list + 1] = e
        end
    end
    return { cover = cover, nameKeys = nameKeys, buys = buys, posts = posts, invoices = invoices, fixes = fixes,
        vendor = vendor }
end
FM.PerfIntake = Intake
