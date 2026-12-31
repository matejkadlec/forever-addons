local _, FM = ...

-- Your bank and mailbox as last seen, and the purchases whose mail has not come yet
local WP = FM.WorthParts

local Enc, Dec = FM.Enc, FM.Dec
local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local table_concat = table.concat

local IsNumber, EMPTY_LIST = WP.IsNumber, WP.EMPTY_LIST

---------------------------------------------------------------- bank and mailbox

local function SaveBank()
    local index, scanned
    if FM.BankIndex then index, scanned = FM.BankIndex() end
    if not scanned or type(index) ~= "table" then return end -- an empty bank is saved too
    local parts = {}
    for id, e in pairs(index) do parts[#parts + 1] = Enc(id) .. ":" .. Enc(e.all) .. ":" .. Enc(e.free) end
    local r = FM.R()
    if type(r.bank) ~= "table" then r.bank = {} end
    r.bank[FM.PlayerName()] = FM.Stamp() .. "|" .. table_concat(parts, ",")
end

-- What you bought and the mailbox reading does not hold yet (FRV-739): the mail of a purchase takes a moment, and a mailbox
-- opened again soon still shows the list of the visit before (C_Mail.CanCheckInbox), also while you take mail out of it.
-- Such a purchase stays on its way, and FM.InMail counts it beside the reading, until a list held its mail (NoteArrived) or
-- one came that is ARRIVE_SECONDS newer than it
local ARRIVE_SECONDS = 60 -- as trade/Pool.lua's
local SENT_SLACK = 5 -- how much earlier than its purchase a mail's sent time may read (the mail clock is a second or two off)
local arrived = {} -- the purchases ("t:id:n") whose mail a list held since the last reading

-- The logged-in character's AH purchases after a second and up to another, the newest first:
-- { { t, id, n, line = "t:id:n" }, ... }
local function Purchases(from, to)
    local r, char, list = FM.R(), FM.PlayerName(), {}
    local buys = type(r.buys) == "table" and r.buys or EMPTY_LIST
    for i = #buys, 1, -1 do -- newest last
        local t, key, n, who = tostring(buys[i]):match("^(%d+),([^,]+),(%d+),%d+,?([^,]*)$")
        t, n = tonumber(t), tonumber(n)
        if not t or t <= from then break end
        local id = FM.ItemIDFromKey(key)
        -- a line without a character is its writer's (FM.BuyOwner, FRV-230)
        who = FM.BuyOwner(r, t, who)
        if id and n and t <= to and (who == char or who == "") then
            list[#list + 1] = { t = t, id = id, n = n, line = table_concat({ Enc(t), Enc(id), Enc(n) }, ":") }
        end
    end
    return list
end

-- The units in the mail at an inbox index: { [item ID] = units }, nil for none. Cash on delivery mail isn't yours until paid
local function MailUnits(i)
    local _, _, _, _, _, cod, _, itemCount = GetInboxHeaderInfo(i)
    if not (IsNumber(itemCount) and itemCount > 0) or IsNumber(cod) and cod > 0 then return nil end
    local units = {}
    for a = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
        local _, id, _, count = GetInboxItem(i, a)
        if IsNumber(id) and IsNumber(count) then units[id] = (units[id] or 0) + count end
    end
    return units
end

-- An inbox list as it comes, before anything is taken out of it: which of the last purchases' mails it holds. Each purchase
-- takes a mail of its own with its units, the newest first; those left over have arrived when the mails left over hold
-- exactly their units (one purchase in several mails)
local function NoteArrived()
    if not (GetInboxNumItems and GetInboxHeaderInfo and GetInboxItem and FM.InboxListTime) then return end
    local at = FM.InboxListTime()
    local bought = at and Purchases(at - ARRIVE_SECONDS, at) or EMPTY_LIST
    if not bought[1] then return end
    local mails = {}
    for i = 1, (GetInboxNumItems()) do
        local _, _, _, _, _, _, daysLeft = GetInboxHeaderInfo(i)
        local units = IsNumber(daysLeft) and MailUnits(i)
        if units then mails[#mails + 1] = { sent = at - (30 - daysLeft) * 86400, units = units } end
    end
    local rest = {} -- by item: the purchases without a mail, their units and the time of the oldest
    for _, b in ipairs(bought) do
        local mail
        for _, m in ipairs(mails) do
            if not mail and m.units[b.id] == b.n and m.sent >= b.t - SENT_SLACK then mail = m end
        end
        if mail then
            mail.units[b.id], arrived[b.line] = nil, true
        else
            local e = rest[b.id] or { n = 0 }
            rest[b.id] = e
            e[#e + 1], e.n, e.t = b, e.n + b.n, b.t
        end
    end
    for id, e in pairs(rest) do
        local n = 0
        for _, m in ipairs(mails) do
            if m.sent >= e.t - SENT_SLACK then n = n + (m.units[id] or 0) end
        end
        for _, b in ipairs(n == e.n and e or EMPTY_LIST) do arrived[b.line] = true end
    end
end

-- The purchases on their way after a reading made now, in R.mailboxLate's form: those no list held by the reading before
-- (what was bought before that one and is not in its part is known to have arrived) nor since. They count from the list the
-- client holds, not from now
local function StillComing(saved, now)
    local before, list = tostring(saved or ""):match("^(%w+)|(.*)$")
    before = before and Dec(before) or 0
    local late, out = {}, {}
    for line in (list or ""):gmatch("[^,]+") do late[line] = true end
    for _, b in ipairs(Purchases((FM.InboxListTime and FM.InboxListTime() or now) - ARRIVE_SECONDS, now)) do
        if not arrived[b.line] and (b.t > before or late[b.line]) then out[#out + 1] = b.line end
    end
    return Enc(now) .. "|" .. table_concat(out, ",")
end

-- Money and attachments still in the mailbox (cash on delivery mail isn't yours until paid). open = the
-- MAIL_INBOX_UPDATE it follows came while the mailbox was open (the server's answer to its look)
local function SaveMailbox(open)
    if not (GetInboxNumItems and GetInboxHeaderInfo and GetInboxItem) then return end
    local money, counts = 0, {}
    for i = 1, GetInboxNumItems() do
        local _, _, _, _, cash = GetInboxHeaderInfo(i)
        if IsNumber(cash) then money = money + cash end
        for id, count in pairs(MailUnits(i) or EMPTY_LIST) do counts[id] = (counts[id] or 0) + count end
    end
    local parts = {}
    for id, count in pairs(counts) do parts[#parts + 1] = Enc(id) .. ":" .. Enc(count) end
    local r = FM.R()
    if type(r.mailbox) ~= "table" then r.mailbox = {} end
    local char = FM.PlayerName()
    local now = FM.Now()
    r.mailbox[char] = FM.Stamp(now) .. "|" .. Enc(money) .. "|" .. table_concat(parts, ",")
    -- the second of this reading (the saved one keeps its minute): a purchase after it is still on its way (FM.InMail,
    -- trade/sources/Owned.lua, FRV-309)
    FM.mailboxReadAt = now
    -- mail from your other characters is in this reading now (or taken out of it), so it is no longer on its way;
    -- an inbox that holds more mail than it shows may not show it yet and keeps it counted
    local shown, total = GetInboxNumItems()
    if type(r.sent) == "table" and not (IsNumber(shown) and IsNumber(total) and total > shown) then r.sent[char] = nil end
    -- a reading of all the mail the server holds tells the item cost pool which purchases have left it (FRV-397)
    if type(r.mailboxFull) ~= "table" then r.mailboxFull = {} end
    local all = open and IsNumber(shown) and IsNumber(total) and total <= shown
    r.mailboxFull[char] = all and now or nil
    NoteArrived() -- (again: a mail's items may come a moment after the list)
    if type(r.mailboxLate) ~= "table" then r.mailboxLate = {} end
    r.mailboxLate[char], arrived = StillComing(r.mailboxLate[char], now), {}
    -- and which waiting purchases' mail it holds in full (trade/Pool.lua)
    if all and FM.PoolMailRead then FM.PoolMailRead(now, counts) end
end

-- Handed on to scan/WorthTimes.lua
WP.SaveBank, WP.SaveMailbox, WP.NoteArrived = SaveBank, SaveMailbox, NoteArrived
