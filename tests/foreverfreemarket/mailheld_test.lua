-- ForeverFreeMarket trade/Sources.lua (FRV-309): what waits in your mail is yours to a Picks plan (FM.InMail), the way
-- your bags and bank are (FM.Owned). The plan's side (its use and take steps, the tooltip's material lines) is in
-- picks_test.lua.
-- Rules:
--   * the logged-in character's mailbox as last seen (scan/Worth.lua reads it at MAIL_INBOX_UPDATE): its attachments,
--     a cash on delivery mail not until it is paid
--   * plus its AH purchases after that look (the purchase log: they wait in the mail), counted once: a purchase made
--     before the look is in the reading, one made after it is on its way until the next look; without any reading,
--     the purchases since login. Another character's purchases are its own
--   * a mail taken out leaves the reading while its units enter your bags: bags and mail together count them once
--   * a look into the mailbox that changes the mail is a change of what you hold (FM.stockVersion: the plan follows)
--     but not of your pools (they follow your bags and bank: FM.PoolSettled, not FM.PoolUpdate)

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "scan/Ledger.lua", "scan/Worth.lua", "trade/Sources.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua",
    "trade/Picks.lua" }
local LEATHER = 4234 -- Heavy Leather
local HIDE = 4235 -- Heavy Hide

-- A session: state.bags[id] = units in the bags (container 0, one slot per item), state.inbox = { { items = {
-- [id] = units }, cod = copper }, ... } the mails the inbox shows
local function Load(state)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 1000 * 60
    env.GetMoney = function() return 100000 end
    env.Enum = { BagIndex = { CharacterBankTab_1 = 6 } }
    local slots = {}
    env.C_Container = {
        GetContainerNumSlots = function(bag)
            if bag ~= 0 then return 0 end
            slots = {}
            for id, n in pairs(state.bags) do
                if n > 0 then slots[#slots + 1] = { itemID = id, stackCount = n, isBound = false } end
            end
            table.sort(slots, function(a, b) return a.itemID < b.itemID end)
            return math.max(1, #slots)
        end,
        GetContainerItemInfo = function(bag, slot) return bag == 0 and slots[slot] or nil end,
    }
    env.C_Item = { GetItemCount = function(id) return state.bags[id] or 0 end }
    env.GetInboxNumItems = function() return #state.inbox, #state.inbox end
    env.GetInboxHeaderInfo = function(i)
        local mail = state.inbox[i]
        local count = 0
        for _ in pairs(mail.items) do count = count + 1 end
        local days = 30 - ((state.at or env.clock) - (mail.sent or state.at or env.clock)) / 86400
        return nil, nil, "Auction House", "Auction won", 0, mail.cod or 0, days, count > 0 and count or nil
    end
    -- the server sends a list: what is new in it was sent just now
    env.NewList = function()
        state.at = env.clock
        for _, mail in ipairs(state.inbox) do mail.sent = mail.sent or env.clock end
    end
    env.GetInboxItem = function(i, a)
        local ids = {}
        for id in pairs(state.inbox[i].items) do ids[#ids + 1] = id end
        table.sort(ids)
        local id = ids[a]
        if not id then return nil end
        return "Item", id, nil, state.inbox[i].items[id]
    end
    env.GetInboxInvoiceInfo = function() end
    env.GetInboxText = function() end
    return FM, env
end

-- A purchase of the logged-in character (or of `who`) at t into the log, as trade/Cost.lua writes it
local function Buy(FM, t, id, qty, who)
    local r = FM.R()
    r.buys = r.buys or {}
    r.buys[#r.buys + 1] = string.format("%d,%d,%d,%d,%s", t, id, qty, qty * 100, who or FM.PlayerName())
end

-- A look into the mailbox: the list comes, scan/Worth.lua saves it, the settled look follows
local function Look(env)
    env.NewList()
    env.FireEvent("MAIL_SHOW")
    env.FireEvent("MAIL_INBOX_UPDATE")
    env.FlushTimers()
end

local function Held(FM, id)
    local key = tostring(id)
    return (FM.Owned(key)) + (FM.InMail(key))
end

H.test("mail: the mailbox as last seen counts, a cash on delivery mail does not", function()
    local state = { bags = { [6948] = 1 }, inbox = { { items = { [LEATHER] = 90 } }, { items = { [HIDE] = 20 }, cod = 5000 } } }
    local FM, env = Load(state)
    H.eq(FM.InMail(tostring(LEATHER)), 0, "no look yet, nothing bought: nothing in the mail")
    Look(env)
    H.same({ FM.InMail(tostring(LEATHER)) }, { 90, 90, 90 }, "90 in the mailbox: all, sellable, as seen in it")
    H.eq(FM.InMail(tostring(HIDE)), 0, "the cash on delivery mail is not yours until paid")
    env.FireEvent("MAIL_CLOSED")
    env.clock = env.clock + 3600
    H.eq(FM.InMail(tostring(LEATHER)), 90, "the reading stays after the mailbox closed")
end)

H.test("mail: AH purchases after the look wait in the mail, counted once when the next look finds them", function()
    local state = { bags = { [6948] = 1 }, inbox = { { items = { [LEATHER] = 90 } } } }
    local FM, env = Load(state)
    Buy(FM, env.clock + 5, HIDE, 10) -- bought 25 s before the look, in its minute: its mail is in the reading below
    state.inbox[2] = { items = { [HIDE] = 10 } }
    env.clock = env.clock + 30 -- the look, 30 s into its minute (the saved reading keeps the minute)
    Look(env)
    H.eq(FM.InMail(tostring(HIDE)), 10, "the purchase before the look: in the reading, not counted again")
    env.clock = env.clock + 10
    Buy(FM, env.clock, LEATHER, 126) -- the same minute as the look, after it: on its way
    Buy(FM, env.clock + 600, HIDE, 5, "Bob") -- another character's purchase
    env.clock = env.clock + 900
    H.same({ FM.InMail(tostring(LEATHER)) }, { 216, 216, 90 }, "90 in the mailbox and 126 on their way")
    H.eq(FM.InMail(tostring(HIDE)), 10, "Bob's purchase waits in Bob's mail")
    -- the next look finds the 126 in the mailbox: they are no longer on their way
    state.inbox[3] = { items = { [LEATHER] = 126 } }
    Look(env)
    H.same({ FM.InMail(tostring(LEATHER)) }, { 216, 216, 216 }, "all 216 in the mailbox now, counted once")
end)

H.test("mail: without a look into the mailbox, the purchases since login wait in it", function()
    local state = { bags = { [6948] = 1 }, inbox = {} }
    local FM, env = Load(state)
    FM.loginAt = env.clock
    Buy(FM, env.clock - 60, LEATHER, 40) -- before login: nothing tells where those are
    Buy(FM, env.clock + 60, LEATHER, 90)
    env.clock = env.clock + 120
    H.eq(FM.InMail(tostring(LEATHER)), 90, "the 90 bought since login")
end)

H.test("mail: a mail taken out moves its units into the bags, counted once", function()
    local state = { bags = { [6948] = 1 }, inbox = { { items = { [LEATHER] = 90 } } } }
    local FM, env = Load(state)
    Look(env)
    H.eq(Held(FM, LEATHER), 90, "90 in the mailbox, none in the bags")
    -- taken out: the attachment leaves the inbox, the units enter the bags
    state.inbox = {}
    state.bags[LEATHER] = 90
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FireEvent("MAIL_INBOX_UPDATE")
    env.FlushTimers()
    H.same({ (FM.Owned(tostring(LEATHER))), (FM.InMail(tostring(LEATHER))) }, { 90, 0 }, "90 in the bags, none in the mail")
    H.eq(Held(FM, LEATHER), 90, "counted once")
end)

H.test("mail: a look that changes the mail moves the plan's stock version, never the pools", function()
    local state = { bags = { [6948] = 1 }, inbox = {} }
    local FM, env = Load(state)
    local updates, settled = 0, 0
    FM.PoolUpdate = function() updates = updates + 1 end
    FM.PoolSettled = function() settled = settled + 1 end
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FlushTimers() -- the first look at your bags
    H.same({ updates, settled }, { 1, 0 }, "the first look is a change")
    local version = FM.stockVersion
    Look(env) -- an empty mailbox: nothing changed
    H.eq(FM.stockVersion, version, "the same mail: no change")
    state.inbox[1] = { items = { [LEATHER] = 90 } }
    env.FireEvent("MAIL_INBOX_UPDATE")
    env.FlushTimers()
    H.eq(FM.stockVersion, version + 1, "90 Heavy Leather found in the mailbox: the plan follows")
    H.eq(updates, 1, "the pools follow your bags and bank only")
    -- a purchase on its way counts at the next look, whatever brought it
    env.clock = env.clock + 60
    Buy(FM, env.clock, HIDE, 10)
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FlushTimers()
    H.eq(FM.stockVersion, version + 2, "the purchase is a change of what you hold")
    H.eq(updates, 1, "and none of your pools")
end)
