local _, FM = ...

-- What you own: bags, bank, gear and mail, and the changes of it
local TS = FM.TradeSources

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber

---------------------------------------------------------------- what you own
-- C_Item.GetItemCount counts what you wear too, and soulbound items can't go to the AH. So bags are read
-- slot by slot (not bound = sellable). The bank (FRV-98): while it is open, its slots as read on every item move;
-- closed, GetItemCount with - without the bank when the client counts the bank then (some item of the last reading
-- shows in it: whether it does on Forever is not verified in game, so it is asked, never assumed), else that last
-- reading (this session's, or R.bank as saved when the bank last closed; its contents change only while it is
-- open); with no reading at all, or one without any item, GetItemCount. Sellable units of the bank: the reading's, else the item's bind type
-- (bind on pickup, quest = unsellable). Without the container API (old clients) GetItemCount is all there is.

local bagIndex          -- [itemID] = { all = units in bags, free = units not bound }
local bankIndex = {}    -- [itemID] = { all, free } from the last time the bank was open

-- One slot: its item ID, units, whether it is bound and its item link (FRV-206: the gear you own)
local function ContainerSlot(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if ok and type(info) == "table" then return info.itemID, info.stackCount or 1, info.isBound, info.hyperlink end
        return nil
    end
    if GetContainerItemInfo then
        local ok, _, count, _, _, _, _, link, _, _, id, bound = pcall(GetContainerItemInfo, bag, slot)
        if ok and id then return id, count or 1, bound, link end
    end
    return nil
end

local function SlotCount(bag)
    local f = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    if not f then return 0 end
    local ok, n = pcall(f, bag)
    return (ok and type(n) == "number") and n or 0
end

local function HasContainerAPI()
    return (C_Container and C_Container.GetContainerItemInfo) or GetContainerItemInfo
end

-- The gear of the containers as "key/variant" -> true (FRV-206): weapons and armor (FM.IsGear), each with the variant
-- of its link (FM.GearVariant: its suffix); gear = the set to fill, isGear = the answers per item ID so far
local function AddGear(gear, isGear, id, link)
    if FM.IsSecret(id) or type(id) ~= "number" then return end
    local yes = isGear[id]
    if yes == nil then
        yes = FM.IsGear(id)
        isGear[id] = yes
    end
    if not yes or FM.IsSecret(link) or type(link) ~= "string" then return end
    gear[id .. "/" .. FM.GearVariant(link)] = true
end

-- [itemID] = { all, free } of the containers; with gear (a table) their gear goes into it too (AddGear)
local function Scan(bags, gear)
    local index = {}
    local isGear = gear and {}
    for _, bag in ipairs(bags) do
        for slot = 1, SlotCount(bag) do
            local id, count, bound, link = ContainerSlot(bag, slot)
            if id then
                local e = index[id]
                if not e then
                    e = { all = 0, free = 0 }
                    index[id] = e
                end
                e.all = e.all + count
                if not bound then e.free = e.free + count end
                if gear then AddGear(gear, isGear, id, link) end
            end
        end
    end
    return index
end

local function BagIDs()
    local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    local list = {}
    for bag = 0, last do list[#list + 1] = bag end
    return list
end

-- Every slot of your bags that holds an item, in bag order (FRV-50, the Sell tab posts from them):
-- { bag, slot, id, count, bound, link }; empty without the container API
function FM.BagSlots()
    local out = {}
    if not HasContainerAPI() then return out end
    for _, bag in ipairs(BagIDs()) do
        for slot = 1, SlotCount(bag) do
            local id, count, bound, link = ContainerSlot(bag, slot)
            if id then out[#out + 1] = { bag = bag, slot = slot, id = id, count = count, bound = bound, link = link } end
        end
    end
    return out
end

-- Bank containers: Forever uses retail's bank tabs (Enum.BagIndex.CharacterBankTab_1..9 = 6..14; -1 is the
-- keyring there), older clients the bank container -1 plus bank bags
local function BankIDs()
    local list, seen = {}, {}
    local function add(id)
        if id and not seen[id] then
            seen[id] = true
            list[#list + 1] = id
        end
    end
    local index = Enum and Enum.BagIndex
    if index and index.CharacterBankTab_1 then
        for i = 1, 9 do add(index["CharacterBankTab_" .. i]) end
    else
        add(BANK_CONTAINER or -1)
        local first = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) + 1
        for bag = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do add(bag) end
    end
    return list
end

-- fresh: read the bags again even when a reading of them is cached (scan/Characters.lua at login, FRV-73)
local function BagIndex(fresh)
    if fresh or not bagIndex then bagIndex = Scan(BagIDs()) end
    return bagIndex
end
FM.BagIndex = BagIndex -- [itemID] = { all, free } of your bags (trade/Cost.lua measures deposits of them)
FM.ScanContainers = Scan -- [itemID] = { all, free } of the given containers (scan/Characters.lua: the account bank)

local bankOpen = false
local bankScanned = false
local apiBank -- whether GetItemCount counts the closed bank: nil = not asked since the last change
local bankGear, bankGearAt -- the bank's gear as read this session ("key/variant" -> true, a new table at each read)
local function ScanBank()
    if bankOpen then
        local gear = {}
        bankIndex = Scan(BankIDs(), gear)
        bankScanned = true
        bankGear, bankGearAt = gear, FM.Now()
    end
end
-- [itemID] = { all, free } of the bank, and whether it was scanned this session (scan/Worth.lua keeps it)
FM.BankIndex = function() return bankIndex, bankScanned end

---------------------------------------------------------------- the gear you own (FRV-206, the Upgrades tab)
-- Saved as "t|key/variant,key/variant,..." (t = FM.Stamp, the variant FM.GearVariant's, "" for a plain item): the
-- character's bank in R.gearBank[char], written as the bank closes from its last reading while open, like R.bank
-- (scan/Worth.lua); the account bank in R.accountGear (scan/Characters.lua, at each read while the bank is open). The
-- bags are read live and need nothing saved.

-- "key/variant" -> true as one string, sorted (the same reading gives the same text)
function FM.EncodeGear(gear)
    local list = {}
    for entry in pairs(gear or {}) do list[#list + 1] = entry end
    table.sort(list)
    return table.concat(list, ",")
end

-- A saved reading -> { { key, variant }, ... } and its time; nil for none or one that does not parse
function FM.DecodeGear(text)
    if type(text) ~= "string" then return nil end
    local stamp, body = text:match("^([0-9a-z]*)|(.*)$")
    local at = stamp and FM.Unstamp(stamp)
    if not at then return nil end
    local list = {}
    for key, variant in body:gmatch("(%d+)/([%d:]*)") do list[#list + 1] = { key = key, variant = variant } end
    return list, at
end

-- The gear in your bags now: "key/variant" -> true, the same table until a bag changes. A read that finds no item at
-- all may come before the bags loaded (FRV-73): it is read again next time
local bagGear
local NO_GEAR = {} -- the answer while the bags read empty (the same table, so the Upgrades rows stay; never written)
function FM.BagGear()
    if bagGear then return bagGear end
    local gear = {}
    if next(Scan(BagIDs(), gear)) == nil then return NO_GEAR end
    bagGear = gear
    return gear
end

-- A saved reading as "key/variant" -> true, parsed once per text: the same table while the text stays (kind: "bank"
-- or "account", the newest text of each is kept)
local decoded = {}
local function SavedGear(kind, text)
    local d = decoded[kind]
    if not d or d.text ~= text then
        local list, at = FM.DecodeGear(text)
        d = { text = text, at = at }
        if list then
            d.gear = {}
            for _, e in ipairs(list) do d.gear[e.key .. "/" .. e.variant] = true end
        end
        decoded[kind] = d
    end
    return d.gear, d.at
end

-- The gear in your bank: "key/variant" -> true, when it was read and whether the bank is open now (live while it is
-- open, else this session's last reading, else the saved one); nil without any reading
function FM.BankGear()
    if bankGear then return bankGear, bankGearAt, bankOpen end
    local r = FM.realm or (FM.R and FM.R())
    local gear, at = SavedGear("bank", r and type(r.gearBank) == "table" and r.gearBank[FM.PlayerName()] or nil)
    return gear, at, false
end

-- The gear in the account bank as last read (scan/Characters.lua) and when; nil without a reading
function FM.AccountGear()
    local r = FM.realm or (FM.R and FM.R())
    return SavedGear("account", r and r.accountGear or nil)
end

local function GetCount(id, bank)
    if not (C_Item and C_Item.GetItemCount) then return 0 end
    local ok, n = pcall(C_Item.GetItemCount, id, bank)
    return (ok and type(n) == "number" and not FM.IsSecret(n)) and n or 0
end

-- This character's bank as saved when it last closed (R.bank, scan/Worth.lua: "t|id:all:free,..."), parsed once
-- per saved text: [itemID] = { all, free }, and when it was read
local savedText, savedBank, savedAt
local function SavedBank()
    local r = FM.realm or (FM.R and FM.R())
    local text = r and type(r.bank) == "table" and r.bank[FM.PlayerName()] or nil
    if text ~= savedText then
        savedText, savedBank, savedAt = text, nil, nil
        if type(text) == "string" then
            local stamp, body = text:match("^([^|]*)|(.*)$")
            savedBank, savedAt = {}, FM.Unstamp(stamp)
            for id, all, free in (body or ""):gmatch("([^:,]+):([^:,]+):([^:,]+)") do
                local i, a, f = FM.Dec(id), FM.Dec(all), FM.Dec(free)
                if i and a then savedBank[i] = { all = a, free = f or 0 } end
            end
        end
    end
    return savedBank, savedAt
end

-- The last reading of your bank: this session's scan (live while it is open), else the saved one; nil without any
local function BankReading()
    if bankScanned then return bankIndex, bankOpen and "open" or "session" end
    local saved = SavedBank()
    if saved then return saved, "saved" end
    return nil
end

-- Whether GetItemCount counts your bank while it is closed: some item of the last reading shows in its bank part
-- (asked again after every bag or bank change). An empty reading has nothing to ask with and may be a read before the
-- bank's containers loaded (FRV-73 saw that for bags): the client's count then, which is 0 for a bank that is empty
-- or that the client cannot see
local function ApiSeesBank()
    if apiBank == nil then
        apiBank = false
        local any = false
        local reading = BankReading()
        for id, e in pairs(reading or {}) do
            if (e.all or 0) > 0 then
                any = true
                if GetCount(id, true) - GetCount(id, false) > 0 then
                    apiBank = true
                    break
                end
            end
        end
        if not any then apiBank = true end
    end
    return apiBank
end

-- How the bank part of your stock is counted right now (/ffm item says it): "open" (the bank is open: its slots),
-- "client" (closed: the client's count), "session" / "saved" (closed: the last reading, the client does not count
-- the bank), "none" (no reading: the client's count); with the time of a saved reading
function FM.BankCountSource()
    if bankOpen and bankScanned then return "open" end
    local reading, how = BankReading()
    if not reading then return "none" end
    if ApiSeesBank() then return "client" end
    return how, how == "saved" and select(2, SavedBank()) or nil
end

FM.On("BAG_UPDATE_DELAYED", function()
    bagIndex = nil
    bagGear = nil
    apiBank = nil
    ScanBank()
end)
FM.On("BANKFRAME_OPENED", function()
    bankOpen = true
    apiBank = nil
    ScanBank()
end)
FM.On("BANKFRAME_CLOSED", function()
    bankOpen = false
    apiBank = nil
    -- the bank's gear as last read while it was open (never a reading as it closes: its containers may be gone)
    if bankGear then
        local r = FM.R()
        if type(r.gearBank) ~= "table" then r.gearBank = {} end
        r.gearBank[FM.PlayerName()] = FM.Stamp(bankGearAt) .. "|" .. FM.EncodeGear(bankGear)
    end
end)
FM.On("PLAYERBANKSLOTS_CHANGED", function()
    apiBank = nil
    ScanBank()
end)

-- Bind on pickup (1) and quest items (4) never go to the AH
local function NeverSellable(id)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not getInfo then return false end
    local ok, _, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(getInfo, id)
    return ok and (bindType == 1 or bindType == 4) or false
end

-- Bind on pickup and quest items never go to the AH, so they get no AH price either
function FM.NeverSellable(key)
    local id = FM.ItemIDFromKey(key)
    return (id and NeverSellable(id)) or false
end

-- Units you own: usable (bags + bank, not what you wear), sellable (of those, not soulbound), sellable in bags, all in
-- bags (Picks says where its materials come from, FRV-90)
function FM.Owned(key)
    local id = FM.ItemIDFromKey(key)
    if not id then return 0, 0, 0, 0 end
    if not HasContainerAPI() then
        local total = GetCount(id, true)
        local bags = GetCount(id, false)
        if NeverSellable(id) then return total, 0, 0, bags end
        return total, total, bags, bags
    end
    local b = BagIndex()[id]
    local bagAll, bagFree = b and b.all or 0, b and b.free or 0
    local reading = BankReading()
    local seen = reading and reading[id]
    local bankAll, bankFree
    if reading and ((bankOpen and bankScanned) or not ApiSeesBank()) then
        -- the bank open (its slots now), or closed while the client does not count it: the last reading
        bankAll, bankFree = seen and seen.all or 0, seen and seen.free or 0
    else
        bankAll = math.max(0, GetCount(id, true) - GetCount(id, false))
        if seen and seen.all == bankAll then
            bankFree = seen.free
        else
            bankFree = NeverSellable(id) and 0 or bankAll
        end
    end
    return bagAll + bankAll, bagFree + bankFree, bagFree, bagAll
end

-- The units of every item in your bags and bank, by item key (the bank as read this session, else as last seen):
-- what your pools are set against (trade/Pool.lua, FRV-88)
function FM.StockUnits()
    local units = {}
    local function add(index)
        for id, e in pairs(index or {}) do
            local key = tostring(id)
            units[key] = (units[key] or 0) + (e.all or 0)
        end
    end
    add(BagIndex())
    -- bags that read empty: their containers are not loaded (FRV-73); nothing is told then
    if next(units) == nil then return units end
    add((BankReading()))
    return units
end

---------------------------------------------------------------- your mail (FRV-309)
-- What waits in your mail is yours to a Picks plan, as your bags and bank are: the logged-in character's mailbox as
-- last seen (scan/Worth.lua reads it at every MAIL_INBOX_UPDATE; cash on delivery mail is not yours until paid and
-- never counts) plus its AH purchases after that look (the purchase log, trade/Cost.lua: they wait in the mail;
-- without any reading the purchases since login, as scan/Worth.lua counts them) and what your other characters mailed
-- to it (R.sent, FRV-907: until 1.224 those units were in nobody's stock until the mailbox was opened, and a plan made
-- before bought them again). A mail taken out leaves the reading
-- at the MAIL_INBOX_UPDATE that comes with it while its units enter your bags, so no unit counts in both; a purchase
-- counts once, on its way, until a look finds it in the mailbox.
local MAIL_LIFE = 30 * 86400 -- a purchase older than a mail's life is no longer on its way
local mailMemo -- the last read and what it was read from

-- { [item ID] = { units in the mailbox reading, units bought or mailed to you since it } }, read again when one changes
local function MailIndex()
    local r = FM.R()
    local char = FM.PlayerName()
    local text = type(r.mailbox) == "table" and r.mailbox[char] or nil
    if type(text) ~= "string" then text = nil end
    local buys = type(r.buys) == "table" and r.buys or nil
    local n = buys and #buys or 0
    local last = buys and buys[n] or nil
    local lateText = type(r.mailboxLate) == "table" and r.mailboxLate[char] or nil
    local sent = type(r.sent) == "table" and type(r.sent[char]) == "table" and r.sent[char] or nil
    local sentN = sent and #sent or 0
    local m = mailMemo
    if m and m.r == r and m.char == char and m.text == text and m.lateText == lateText and m.n == n and m.last == last
        and m.sent == sent and m.sentN == sentN
        and m.readAt == FM.mailboxReadAt and m.loginAt == FM.loginAt then
        return m.units
    end
    local units = {}
    local function add(id, slot, count)
        local u = units[id]
        if not u then
            u = { 0, 0 }
            units[id] = u
        end
        u[slot] = u[slot] + count
    end
    local since
    if text then
        local stamp, _, list = text:match("^(%w*)|(%w*)|(.*)$")
        since = FM.Unstamp(stamp)
        for entry in (list or ""):gmatch("[^,]+") do
            local id, count = entry:match("^(%w+):(%w+)$")
            id, count = FM.Dec(id), FM.Dec(count)
            if id and count and count > 0 then add(id, 1, count) end
        end
        -- the second the reading was made, not only its minute
        local second, late = tostring(lateText or ""):match("^(%w+)|(.*)$")
        local exact = FM.mailboxReadAt or second and FM.Dec(second)
        if since and type(exact) == "number" and exact >= since and exact < since + 60 then since = exact end
        -- and what was bought before it whose mail it does not hold yet (scan/Worth.lua, FRV-739)
        for at, id, count in (late or ""):gmatch("(%w+):(%w+):(%w+)") do
            at, id, count = FM.Dec(at), FM.Dec(id), FM.Dec(count)
            if at and id and count and since and at <= since and FM.Now() - at <= MAIL_LIFE then add(id, 2, count) end
        end
    end
    local now = FM.Now()
    -- a look at the whole mailbox ends these lines (scan/Worth.lua SaveMailbox): one that is left came after it. After a
    -- look that showed only a part of the mail, those of before it may be in the reading: they do not count twice
    local part = text and not (type(r.mailboxFull) == "table" and r.mailboxFull[char])
    for _, line in ipairs(sent or {}) do
        local stamp, items = line:match("^(%w+)|(.*)$")
        local t = FM.Unstamp(stamp)
        if t and now - t < MAIL_LIFE and not (part and since and t <= since) then
            for id, count in items:gmatch("(%w+):(%w+)") do
                id, count = FM.Dec(id), FM.Dec(count)
                if id and count and count > 0 then add(id, 2, count) end
            end
        end
    end
    since = since or FM.loginAt
    if type(since) == "number" and buys then
        -- newest last: the walk ends at the first purchase made before the look
        for i = n, 1, -1 do
            local t, key, qty, who = buys[i]:match("^(%d+),([^,]+),(%d+),%d+,?([^,]*)$")
            t, qty = tonumber(t), tonumber(qty)
            if not t or t <= since or now - t > MAIL_LIFE then break end
            local id = FM.ItemIDFromKey(key)
            -- a line without a character is its writer's (FM.BuyOwner, FRV-230)
            who = FM.BuyOwner(r, t, who)
            if id and qty and qty > 0 and (who == char or who == "") then add(id, 2, qty) end
        end
    end
    -- whether these are all (FM.StockKnown): the last look showed every mail, or no look and no purchase before the login
    local whole = true
    if text then
        whole = type(r.mailboxFull) == "table" and r.mailboxFull[char] ~= nil
    else
        for i = n, 1, -1 do
            local t, who = tonumber(buys[i]:match("^(%d+),")), buys[i]:match("^%d+,[^,]+,%d+,%d+,?([^,]*)$")
            if not t or FM.Now() - t > MAIL_LIFE then break end
            who = who and FM.BuyOwner(r, t, who)
            if t <= (tonumber(since) or 0) and (who == char or who == "") then
                whole = false
                break
            end
        end
    end
    mailMemo = { r = r, char = char, text = text, lateText = lateText, n = n, last = last, sent = sent, sentN = sentN, readAt = FM.mailboxReadAt,
        loginAt = FM.loginAt, units = units, whole = whole }
    return units
end

-- Units of an item waiting in your mail (FRV-309): all (the mailbox as last seen, the AH purchases since and the mail your
-- other characters sent), the
-- sellable ones (bind on pickup and quest items never go to the AH) and of all, the ones the mailbox reading showed
function FM.InMail(key)
    local id = FM.ItemIDFromKey(key)
    if not id then return 0, 0, 0 end
    local ok, units = pcall(MailIndex)
    local u = ok and units[id]
    if not u then return 0, 0, 0 end
    local all = u[1] + u[2]
    return all, NeverSellable(id) and 0 or all, u[1]
end

-- Whether FM.Owned and FM.InMail count all this character has (FRV-739): not right after a login, as its bags are not
-- loaded and read empty (FRV-73); not while the inbox held more mail than it showed at the last look, nor, when nobody ever
-- looked, with purchases of before this login
function FM.StockKnown()
    if HasContainerAPI() and next(BagIndex()) == nil then return false end
    MailIndex()
    return mailMemo == nil or mailMemo.whole
end

-- The tables FM.Owned and FM.InMail read your bags, bank and mail from: a new one each time their units may have
-- changed, never one written into, so a work over several frames (a plan, FRV-570) sees by them whether to look again
function FM.StockTables()
    return BagIndex(), (BankReading()), MailIndex()
end

-- The mail's units in one text, "id:units" in ID order: a look into the mailbox or a purchase on its way changes what
-- a plan holds (FRV-309)
local function MailSignature()
    local units = MailIndex()
    local ids = {}
    for id in pairs(units) do ids[#ids + 1] = id end
    table.sort(ids)
    local parts = {}
    for i, id in ipairs(ids) do parts[i] = id .. ":" .. (units[id][1] + units[id][2]) end
    return table.concat(parts, ",")
end

---------------------------------------------------------------- changes of what you hold (FRV-98)
-- FM.stockVersion counts the changes of your bags and bank (what FM.Owned reads) and of your mail (FM.InMail,
-- FRV-309): STOCK_SETTLE seconds after the last BAG_UPDATE_DELAYED, bank slot change or MAIL_INBOX_UPDATE, their
-- units are compared with the last look, and a change counts once (moving items within your bags does not; a
-- purchase on its way counts at the next look); in combat the look waits for its end. The plan stores the version
-- it was made with (trade/calc/), and Refresh's tooltip says your bags, bank or mail changed. FM.stockBase: the
-- version of the session's first look (nil before it).
-- A change counts for the plan (its trigger, FRV-721) only when the units of an item the numbers read changed, over the bags, the bank
-- and the mail together (FRV-673: loot, food and arrows start none, nor does a mail taken out).
local STOCK_SETTLE = 2
FM.stockVersion = 0
local stockSig    -- the units of the last look
local stockMailSig -- the mail's units at the last look (FRV-309)
local stockWait = 0 -- counts the events: only the check of the last one runs

-- Your bags' and bank's units in one text: "id:all:free" per item in ID order, bags then bank
local function StockSignature()
    local parts = {}
    local function add(index, mark)
        local ids = {}
        for id in pairs(index or {}) do ids[#ids + 1] = id end
        table.sort(ids)
        parts[#parts + 1] = mark
        for _, id in ipairs(ids) do
            local e = index[id]
            parts[#parts + 1] = id .. ":" .. (e.all or 0) .. ":" .. (e.free or 0)
        end
    end
    add(BagIndex(), "b")
    add(BankReading(), "k")
    return table.concat(parts, ",")
end

local heldUnits -- item ID -> your units in bags, bank and mail together at the last look

local function HeldUnits()
    local bags = BagIndex()
    if next(bags) == nil then return nil end -- not loaded yet
    local units = {}
    for _, index in ipairs({ bags, (BankReading()) or {} }) do
        for id, e in pairs(index) do units[id] = (units[id] or 0) + (e.all or 0) end
    end
    for id, u in pairs(MailIndex()) do units[id] = (units[id] or 0) + u[1] + u[2] end
    return units
end

-- Your units by item ID as they are now, nil while the bags are not loaded: which came or left between two passes (FRV-769)
function FM.UnitsHeld()
    local ok, units = pcall(HeldUnits)
    return ok and units or nil
end

-- The items whose units the numbers shown read: what your recipes make and need, the resells, the flips and the picks
local readsOf, reads
local function StockReads()
    local trade = FM.trade
    if type(trade) ~= "table" then return {} end
    if readsOf == trade and reads then return reads end
    readsOf, reads = trade, {}
    for _, list in ipairs({ trade.crafts or {}, trade.learn or {}, trade.vendor or {}, trade.flips or {}, trade.picks or {} }) do
        for _, row in ipairs(list) do
            reads[row.key or ""] = true
            for _, g in ipairs(type(row.craft) == "table" and row.craft.reagents or {}) do reads[g.key] = true end
            for _, b in ipairs(type(row.buys) == "table" and row.buys or {}) do reads[b.key or ""] = true end
            for _, s in ipairs(type(row.stations) == "table" and row.stations or {}) do -- FRV-740, FRV-1064
                reads[s.key or ""] = true
                for _, key in ipairs(FM.StationKeys and FM.StationKeys(s, false, row) or {}) do reads[key] = true end
            end
        end
    end
    return reads
end

-- Whether units of an item the numbers read came or left since the last look
local function ReadUnitsMoved()
    local ok, now = pcall(HeldUnits)
    if not ok or not now then return false end
    local before = heldUnits
    heldUnits = now
    if not before then return false end -- the session's first look
    local keys = StockReads()
    for _, pair in ipairs({ { now, before }, { before, now } }) do
        for id, n in pairs(pair[1]) do
            if n ~= (pair[2][id] or 0) and keys[tostring(id)] then return true end
        end
    end
    return false
end

-- An AH purchase is on its way: the look that finds it in your mail tells nothing new (trade/Cost.lua, FM.LogPurchase)
function FM.StockBought(key, qty)
    local id = FM.ItemIDFromKey(key)
    if heldUnits and id then heldUnits[id] = (heldUnits[id] or 0) + qty end
end

-- The settled look: a change counts, and the open table shows the plan's progress
function FM.CheckStock()
    local ok, sig = pcall(StockSignature)
    if not ok then return false end
    local gold = FM.goldMoved
    FM.goldMoved = nil
    local unitsMoved = ReadUnitsMoved()
    -- your mail (FRV-309): a change of it alone moves the plan, never your pools (they follow your bags and bank)
    local mailOk, mailSig = pcall(MailSignature)
    local mailMoved = mailOk and mailSig ~= stockMailSig
    -- at the mailbox (or just after it) a change is your mail's (FRV-721): what you take out counted before and moves no
    -- unit, but makes a new plan where you ticked that trigger
    local atMail = FM.MailOpen ~= nil and FM.MailOpen()
    if FM.DataMoved and (unitsMoved or atMail and mailMoved and stockMailSig ~= nil and FM.AutoTrigger("mail")) then
        FM.DataMoved(atMail and "mail" or "stock")
    elseif FM.DataMoved and gold and FM.AutoTrigger("stock") then
        -- gold alone (FRV-769): the plan has more or less to spend; where the trigger is not ticked nothing waits for it
        FM.DataMoved("stock")
    end
    local first = stockSig == nil
    if mailOk then stockMailSig = mailSig end
    if sig == stockSig then
        -- no unit came or left: a bag event at the mailbox explains no later rise (trade/Pool.lua)
        if FM.PoolSettled then FM.PoolSettled() end
        if not mailMoved then return false end
    else
        stockSig = sig
        -- your pools follow what you hold (FRV-88, trade/Pool.lua): what came in, at what it cost; what left
        if FM.PoolUpdate then
            local done, err = pcall(FM.PoolUpdate)
            if not done and geterrorhandler then geterrorhandler()(err) end
        end
        -- a vendor resell whose amount you set counts the units you bought of it (FRV-188, trade/picks/Progress.lua)
        if FM.SetPicksStock then
            local done, err = pcall(FM.SetPicksStock)
            if not done and geterrorhandler then geterrorhandler()(err) end
        end
    end
    FM.stockVersion = FM.stockVersion + 1
    if first then
        -- the session's first look finds what was there: a plan shown before it saw no change of it (FRV-633)
        FM.stockBase = FM.stockVersion
        if FM.trade and FM.trade.pickStock == FM.stockVersion - 1 then FM.trade.pickStock = FM.stockVersion end
    end
    if not first and FM.CutSoon then FM.CutSoon() end -- (a craft pick's amount can go by it, FRV-1211)
    if not first and FM.SnipeFollowStock then
        -- the sniper buys again what is gone of a pick's units (FRV-739, trade/calc/)
        local done, err = pcall(FM.SnipeFollowStock)
        if not done and geterrorhandler then geterrorhandler()(err) end
    end
    if FM.trade and not FM.trade.empty and FM.TableAnyShown() and FM.RefreshTable then
        -- the plan stays, its craft picks' Make and make step show what you crafted since (FRV-104)
        FM.RefreshTable()
    end
    return true
end

-- In combat every arrow, reagent or potion used changes your bags: the look waits for the end of the fight, which
-- counts as one change (else a Hunter's Auto Shot would start a pass every shot or two)
local stockAfterCombat = false
local function StockMoved()
    stockWait = stockWait + 1
    local mine = stockWait
    C_Timer.After(STOCK_SETTLE, function()
        if mine ~= stockWait then return end -- a later event waits for its own
        if InCombatLockdown and InCombatLockdown() then
            stockAfterCombat = true
            return
        end
        FM.CheckStock()
    end)
end
FM.On("BAG_UPDATE_DELAYED", StockMoved)
-- Gold that came or left by a vendor sale, a repair, a quest reward, loot, a trade (scan/Ledger.lua): looked at with your bags
-- (FM.goldMoved: since their last look)
function FM.GoldMoved()
    FM.goldMoved = true
    StockMoved()
end
FM.On("PLAYERBANKSLOTS_CHANGED", StockMoved)
-- a look into the mailbox (FRV-309): scan/Worth.lua saves it 1 s after the event, the look comes after that
FM.On("MAIL_INBOX_UPDATE", StockMoved)
FM.On("PLAYER_REGEN_ENABLED", function()
    if not stockAfterCombat then return end
    stockAfterCombat = false
    StockMoved()
end)
