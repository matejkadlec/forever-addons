-- What a character holds, for the market of passmarket.lua (FRV-767): its bags, its inbox, its gold, its AH purchases and
-- its crafts, changed the way the client tells the AddOn. Each event ends with the pass its trigger makes (every trigger
-- of Auto-refresh ticked, "Your auctions" not). Used by the tests of what a trigger's pass computes (holdingsplan_test.lua,
-- lightplan_test.lua).
--   * the realm's scan log holds every record's scan, so the rows' time moves in steps (FM.RowsStep)
--   * a pattern of Timbermaw Hold needs Honored: its recipe is the one row that reads what you hold (its turn-ins)
local H = require("harness")
local F = require("fixtures")
local M = require("passmarket")

local W = {}
W.POUCH, W.MIGHT = "273050", "2005"
local HEARTHSTONE = 6948

W.FILES = {}
for _, file in ipairs(M.FILES) do
    W.FILES[#W.FILES + 1] = file
    if file == "scan/Ledger.lua" then W.FILES[#W.FILES + 1] = "scan/Worth.lua" end
    if file == "trade/Sources.lua" then W.FILES[#W.FILES + 1] = "trade/RepRouteData.lua" end
end
for _, file in ipairs({ "trade/Crafts.lua", "trade/Pool.lua" }) do W.FILES[#W.FILES + 1] = file end

-- What an event starts runs to its end: its own looks (a second after it, then the ten the changes settle), then the pass
function W.Settle(w)
    for _ = 1, 5 do w.env.FlushTimers() end
    M.Settle(w.FM, w.env)
end

-- The inbox and the bags as the client gives them
local function Client(w, env)
    local slots = {}
    function w.Rebuild()
        slots = {}
        local ids = {}
        for id, n in pairs(w.bags) do if n > 0 then ids[#ids + 1] = id end end
        table.sort(ids)
        for i, id in ipairs(ids) do slots[i] = { itemID = id, stackCount = w.bags[id], isBound = id == HEARTHSTONE } end
    end
    env.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and #slots or 0 end,
        GetContainerItemInfo = function(bag, slot) return bag == 0 and slots[slot] or nil end,
        GetContainerItemLink = function() return nil end,
    }
    env.C_Item.GetItemCount = function(id) return w.bags[id] or 0 end
    env.GetMoney = function() return w.gold end
    env.Constants = env.Constants or {}
    env.Constants.CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " " }
    env.GetInboxNumItems = function() return #w.mails, #w.mails end
    env.GetInboxHeaderInfo = function(i)
        local m = w.mails[i]
        if m then return nil, nil, m.sender or "Auction House", m.subject or "Auction won", m.money or 0, 0, 30, m.id and 1 or nil end
    end
    env.GetInboxItem = function(i, a)
        local m = w.mails[i]
        if m and m.id and a == 1 then return "item", m.id, nil, m.n end
    end
end

-- The market with its first plan (Refresh), the marketplace open; files: more than W.FILES; bags: { [key] = units } more in
-- the bags
function W.Load(files, bags)
    local FM, env = M.Load(files or W.FILES)
    local ms = 0
    env.debugprofilestop = function() -- a clock for the timing (core/Timing.lua): which steps ran
        ms = ms + 1
        return ms
    end
    local w = { FM = FM, env = env, bags = { [HEARTHSTONE] = 1, [7392] = 25 }, mails = {}, coming = {}, gold = 400000 }
    for key, n in pairs(bags or {}) do w.bags[tonumber(key)] = n end
    Client(w, env)
    local r = FM.R()
    -- the pattern behind Timbermaw Hold - Honored, its turn-ins on the AH
    env.C_Reputation = { GetNumFactions = function() return 1 end }
    local function Hold()
        return { name = "Timbermaw Hold", factionID = 576, reaction = 5, currentStanding = 4900, currentReactionThreshold = 3000,
            nextReactionThreshold = 9000, isHeader = false, isCollapsed = false, isHeaderWithRep = false }
    end
    env.C_Reputation.GetFactionDataByIndex, env.C_Reputation.GetFactionDataByID = Hold, function(id) return id == 576 and Hold() or nil end
    env.ForeverArtisanLeatherworkingDB.chars["Tester--0000000A"].recipes["Might"] = { id = 6, itemId = tonumber(W.MIGHT),
        learned = false, reagents = { { id = 7392, n = 1 } } }
    local lines = { "Pattern: Might", "Use: Teaches you how to craft Might.", "Requires Leatherworking (100)", "Requires Timbermaw Hold - Honored" }
    local items = env.ForeverArtisanContactsDB.entries.v1.items
    items[#items + 1] = { itemId = 15754, type = "Recipe", name = "Pattern: Might", priceCopper = 9000, requires = { lines[3], lines[4] }, tooltip = lines }
    for key, like in pairs({ [W.MIGHT] = M.VEST, [W.POUCH] = M.LEATHER }) do
        r.items[key] = { d = r.items[like].d }
        r.names[key] = "Item " .. key
        r.last.fp[key] = r.last.fp[like]
    end
    -- the scans the records are of
    local scans = {}
    for stamp in r.items[M.LEATHER].d:gmatch("(r[^,;]+),[^;]*") do scans[#scans + 1] = stamp .. ",fm" end
    r.scans = scans
    FM.TableShown = function() return true end
    FM.GetSettings().tableAutoAuctions = false -- "Your auctions": not ticked
    w.Rebuild()
    FM.loginAt = env.clock -- (what is bought from here on is on its way until the mailbox shows it)
    env.FireEvent("BAG_UPDATE_DELAYED") -- the session's first look at the bags
    env.clock = env.clock + 300 -- the snapshot is 5 minutes old
    FM.RequestPass("refresh")
    W.Settle(w)
    return w
end

local function Bags(w)
    w.Rebuild()
    w.env.FireEvent("BAG_UPDATE_DELAYED")
end

local function Take(w, id, n)
    n = math.min(n, w.bags[id] or 0)
    w.bags[id] = (w.bags[id] or 0) - n
    return n
end

-- An AH purchase of n units: the gold leaves, its mail is on its way
function W.Buy(w, key, n, unit)
    w.gold = w.gold - n * unit
    w.FM.LogPurchase(key, n, n * unit)
    w.coming[#w.coming + 1] = { id = tonumber(key), n = n }
    w.env.clock = w.env.clock + 10 -- (the seconds the changes settle: a purchase of a plan's own second counts as its progress)
    W.Settle(w)
end

-- The mailbox opens with what is on its way; mail: one more in it ({ id, n } from another character, { money } of a sale)
function W.Mailbox(w, mail)
    for _, m in ipairs(w.coming) do w.mails[#w.mails + 1] = m end
    w.coming = {}
    if mail then w.mails[#w.mails + 1] = mail end
    w.env.FireEvent("MAIL_SHOW")
    if mail and mail.money then -- the sale's invoice, logged when it is read (scan/Ledger.lua)
        local sales = w.FM.R().invoices
        sales[#sales + 1] = w.FM.Stamp(w.env.clock) .. ",Tester,seller,Item " .. M.BELT .. ",Buyer," .. F.Base36(1) .. ","
            .. F.Base36(mail.money) .. "," .. F.Base36(mail.money) .. ",1,1," .. w.FM.Stamp(w.env.clock)
        w.FM.DataMoved("mail")
    end
    w.env.FireEvent("MAIL_INBOX_UPDATE")
    W.Settle(w)
end

-- Every mail's units and gold into the bags, the mailbox closed
function W.TakeMail(w)
    w.env.FireEvent("MAIL_SHOW")
    for _, m in ipairs(w.mails) do
        if m.id then w.bags[m.id] = (w.bags[m.id] or 0) + m.n end
        w.gold = w.gold + (m.money or 0)
    end
    w.mails = {}
    w.env.FireEvent("PLAYER_MONEY")
    w.env.FireEvent("MAIL_INBOX_UPDATE")
    Bags(w)
    W.Settle(w)
    w.env.FireEvent("MAIL_CLOSED")
    W.Settle(w)
    w.env.clock = w.env.clock + 5 -- (a look right after it would still count as the mail's)
end

-- n units looted (n < 0: sold to a vendor, traded away)
function W.Loot(w, key, n)
    local id = tonumber(key)
    if n < 0 then Take(w, id, -n) else w.bags[id] = (w.bags[id] or 0) + n end
    Bags(w)
    W.Settle(w)
end

-- runs crafts of an item, as many as the materials in the bags allow: the craft log's line, then the bags. How many it made
function W.Craft(w, key, runs)
    local craft = w.FM.Sources().byKey[key]
    for _, g in ipairs(craft.reagents) do runs = math.min(runs, math.floor((w.bags[tonumber(g.key)] or 0) / g.n)) end
    if runs < 1 then return 0 end
    local parts = {}
    for i, g in ipairs(craft.reagents) do
        parts[i] = string.format("%s:%d::%d", g.key, g.n * runs, w.bags[tonumber(g.key)])
        Take(w, tonumber(g.key), g.n * runs)
    end
    local id = tonumber(key)
    w.bags[id] = (w.bags[id] or 0) + runs
    local crafts = w.FM.R().crafts
    if type(crafts) ~= "table" then
        crafts = {}
        w.FM.R().crafts = crafts
    end
    crafts[#crafts + 1] = string.format("%d,%s,%d,%d,Tester,%d,%s", w.env.clock, key, runs, runs, 1, table.concat(parts, "/"))
    Bags(w) -- (their look comes first and joins the craft's burst)
    w.FM.DataMoved("craft")
    if w.FM.PickCrafted then w.FM.PickCrafted(key) end
    W.Settle(w)
    return runs
end

-- The timing record of the last pass: its cause, its first step and its flags
function W.LastPass(w)
    local record = w.FM.TimingLast("pass")
    local first
    for _, s in ipairs(record.steps) do first = math.min(first or s[1], s[1]) end
    return { why = record.why, first = first, flags = record.flags, record = record }
end

-- The steps of every pick as its row's tooltip says them
function W.Steps(w)
    local out = {}
    for _, p in ipairs(w.FM.trade.picks or {}) do
        local steps = {}
        for _, reason in ipairs(p.reasons or {}) do steps[#steps + 1] = tostring(reason[2]) .. "=" .. tostring(reason[3]) end
        out[#out + 1] = p.key .. ": " .. table.concat(steps, " | ")
    end
    return table.concat(out, "\n")
end

-- A random sequence of its own, the same for a seed: next(n) = 1 .. n
function W.Random(seed)
    local state = seed * 7919 + 17
    return function(n)
        state = (state * 1103515245 + 12345) % 2147483648
        return math.floor(state / 65536) % n + 1
    end
end

-- What happens beside a plan and changes nothing it rests on, only what its rows were made of: { name, fn(w) } each
W.ASIDE = {
    { "a vendor visited", function(w) w.FM.ReadMerchant() w.env.FireEvent("MERCHANT_CLOSED") end },
    { "a trainer visited", function(w) w.env.FireEvent("TRAINER_SHOW") w.env.FireEvent("TRAINER_CLOSED") end },
    { "reputation gained", function(w) w.env.FireEvent("UPDATE_FACTION") end },
    { "turn-ins of a reputation route", function(w) W.Loot(w, W.POUCH, 5) end },
    { "a skill-up", function(w) w.FM.sources = nil end }, -- (its trigger not ticked)
    { "an item's data that came late", function(w) w.FM.itemsVersion = w.FM.itemsVersion + 1 end },
    { "4 hours", function(w) w.env.clock = w.env.clock + 4 * 3600 end },
}

-- One random event, the same for the same numbers: { name, fn(w) }
function W.Event(next)
    local kind, n = next(10), next(40)
    local mats = { M.LEATHER, M.CURED, M.THREAD, M.CLOTH, M.SPICE }
    local mat, made = mats[next(#mats)], ({ M.BELT, M.VEST, M.CURED })[next(3)]
    if kind <= 2 then return { "buy " .. n .. " x " .. mat, function(w) W.Buy(w, mat, n, 170) end } end
    if kind == 3 then return { "mailbox", function(w) W.Mailbox(w) end } end
    if kind == 4 then return { "mail taken", function(w) W.TakeMail(w) end } end
    if kind == 5 then
        return { n .. " x " .. mat .. " from an alt", function(w) W.Mailbox(w, { id = tonumber(mat), n = n, sender = "Bankalt", subject = "for you" }) end }
    end
    if kind == 6 then return { "a sale mail", function(w) W.Mailbox(w, { money = n * 100, subject = "Auction successful" }) end } end
    if kind == 7 then return { "loot " .. n .. " x " .. mat, function(w) W.Loot(w, mat, n) end } end
    if kind == 8 then return { n .. " x " .. mat .. " gone", function(w) W.Loot(w, mat, -n) end } end
    return { "craft " .. n .. " x " .. made, function(w) W.Craft(w, made, n) end }
end

return W
