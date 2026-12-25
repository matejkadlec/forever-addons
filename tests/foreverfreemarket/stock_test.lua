-- ForeverFreeMarket trade/Sources.lua (FRV-98): your bank as the Picks plan counts it, and the plan following changes of
-- your bags and bank.
-- Rules:
--   * the bank part of FM.Owned: while the bank is open, its slots as read on every item move; closed, the client's
--     count (GetItemCount with - without the bank) when it counts the bank then (some item of the last reading shows
--     in it), else the last reading (this session's, or R.bank as saved when the bank last closed: after a relog);
--     with no reading at all, or one without any item (a read before the bank's containers loaded), the client's count
--   * a change of what you hold counts once, 2 s after the last BAG_UPDATE_DELAYED (or bank slot change): several
--     events in a row are one change, a move that changes no unit (sorting) none (FM.stockVersion); in combat (arrows,
--     reagents) the look waits for its end: the fight is one change
--   * what another of your characters mailed to you (R.sent) is yours before the mailbox is opened, and once after a look
--     showed it (FRV-907)
--   * the numbers (FRV-673): with Auto-refresh on a change is data for a new pass only when it changes the units of an
--     item they read, over your bags, bank and mail together (FM.DataMoved "stock"); off, nothing is computed. The plan
--     keeps the version it was made with, Refresh's tooltip compares them

local H = require("harness")
local F = require("fixtures")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "scan/Ledger.lua", "trade/Sources.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua" }
local LEATHER = 4234
local BANK_TAB = 6 -- Enum.BagIndex.CharacterBankTab_1

-- Your bags (container 0) and bank (the first bank tab) hold `bags` and `bank` Heavy Leather; the client's
-- GetItemCount counts `api` of them in the bank (what it can see of it while the bank is closed)
local function Load(state)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    env.clock = FM.EPOCH + 1000 * 60
    env.Enum = { BagIndex = { CharacterBankTab_1 = 6, CharacterBankTab_2 = 7, CharacterBankTab_3 = 8, CharacterBankTab_4 = 9,
        CharacterBankTab_5 = 10, CharacterBankTab_6 = 11, CharacterBankTab_7 = 12, CharacterBankTab_8 = 13, CharacterBankTab_9 = 14 } }
    env.C_Container = {
        GetContainerNumSlots = function(bag) return (bag == 0 or bag == BANK_TAB) and 1 or 0 end,
        GetContainerItemInfo = function(bag)
            local n = bag == 0 and state.bags or bag == BANK_TAB and state.bank or 0
            if n <= 0 then return nil end
            return { itemID = LEATHER, stackCount = n, isBound = false }
        end,
    }
    env.C_Item = { GetItemCount = function(id, bank)
        if id ~= LEATHER then return 0 end
        return state.bags + (bank and state.api or 0)
    end }
    return FM, env
end

local function Units(FM)
    return (FM.Owned(tostring(LEATHER)))
end

H.test("stock: without any reading of your bank the client's count is the bank", function()
    local state = { bags = 5, bank = 200, api = 200 }
    local FM = Load(state)
    H.eq(Units(FM), 205, "bags and bank as the client counts them")
    H.eq(FM.BankCountSource(), "none", "no reading yet")
end)

H.test("stock: the open bank counts its slots, the closed one the client's count when it sees the bank", function()
    local state = { bags = 5, bank = 200, api = 200 }
    local FM, env = Load(state)
    env.FireEvent("BANKFRAME_OPENED")
    H.eq(Units(FM), 205, "open: its slots")
    H.eq(FM.BankCountSource(), "open", "counted from the open bank")
    state.bank, state.api, state.bags = 100, 100, 105 -- 100 taken out
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.eq(Units(FM), 205, "read again right after the move")
    H.eq(select(3, FM.Owned(tostring(LEATHER))), 105, "105 in the bags")
    env.FireEvent("BANKFRAME_CLOSED")
    H.eq(Units(FM), 205, "closed: the client sees the bank, its count")
    H.eq(FM.BankCountSource(), "client", "counted by the client")
    state.api = 60 -- the client's bank count moved while the bank was closed (crafted from it): the client knows
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.eq(Units(FM), 165, "the client's count")
end)

H.test("stock: a client that does not count the closed bank leaves the last reading, also after a relog", function()
    local state = { bags = 0, bank = 203, api = 203 }
    local FM, env = Load(state)
    env.FireEvent("BANKFRAME_OPENED")
    env.FireEvent("BANKFRAME_CLOSED")
    state.api = 0 -- the client counts nothing of the closed bank
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.eq(Units(FM), 203, "the reading of the open bank this session")
    H.eq(FM.BankCountSource(), "session", "counted from this session's reading")
    -- a relog: what scan/Worth.lua saved when the bank closed is the reading
    local saved = FM.db
    FM, env = Load(state)
    FM.db = saved
    FM.R().bank[FM.PlayerName()] = FM.Stamp(env.clock - 3600) .. "|" .. B(LEATHER) .. ":" .. B(203) .. ":" .. B(203)
    H.eq(Units(FM), 203, "after a relog: the saved reading")
    H.eq(FM.BankCountSource(), "saved", "counted from the saved reading")
    state.api = 203 -- the same client counting the bank after all
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.eq(FM.BankCountSource(), "client", "asked again after a change")
end)

-- The table's numbers as a pass leaves them; FM.RequestPass only counts and stores the versions it planned with
local function Planned(FM, counter)
    local r = FM.R()
    r.last = { t = 1000, fp = {} }
    FM.RequestPass = function()
        counter.n = counter.n + 1
        FM.trade = { t = 1000, listingsVersion = FM.listingsVersion or 0, stockVersion = FM.stockVersion, pickStock = FM.stockVersion }
    end
    FM.trade = { t = 1000, listingsVersion = FM.listingsVersion or 0, stockVersion = FM.stockVersion, pickStock = FM.stockVersion }
end

-- Bag events, then the 2 s timers run out
local function Moves(env, n)
    for _ = 1, n do env.FireEvent("BAG_UPDATE_DELAYED") end
    env.FlushTimers()
end

-- FRV-455: a change of your bags counts once, 2 s after the last of its events: the open table shows the plan's progress,
-- Refresh's tooltip names the change. Units of an item no row reads compute nothing, with Auto-refresh on too
H.test("stock: Auto-refresh on, a change of your bags counts once, 2 s after its last event; units no row reads compute nothing", function()
    local state = { bags = 5, bank = 0, api = 0 }
    local FM, env = Load(state)
    H.AutoRefresh(FM, true)
    local shown, refreshes = true, 0
    FM.TableShown = function() return shown end
    FM.StickyShown = function() return true end
    FM.RefreshTable = function() refreshes = refreshes + 1 end
    Moves(env, 1) -- the first look at your bags
    local computes = { n = 0 }
    Planned(FM, computes)
    local version, planned = FM.stockVersion, FM.trade.pickStock
    refreshes = 0
    state.bags = 105 -- 100 taken out of the mail: three bag events
    Moves(env, 3)
    H.eq(FM.stockVersion, version + 1, "one change")
    H.same({ computes.n, refreshes }, { 0, 1 }, "nothing computed: the open table shows it once")
    Moves(env, 2) -- sorted, nothing changed
    H.same({ computes.n, refreshes }, { 0, 1 }, "nothing without a change")
    FM.EnsureTrade()
    H.eq(computes.n, 0, "the table's tick computes nothing either")
    H.eq(FM.trade.pickStock ~= FM.stockVersion and FM.trade.pickStock == planned, true, "Refresh's tooltip sees the change")
    -- the table closed, a sticky window open: nothing either
    shown = false
    state.bags = 50
    Moves(env, 1)
    FM.EnsureTrade()
    H.same({ computes.n, refreshes }, { 0, 1 }, "a sticky window alone: nothing")
    -- new AH data: a pass of its own, which the scan asks for (FRV-721), not the table's tick
    FM.R().last = { t = 2000, fp = {} }
    FM.EnsureTrade()
    H.eq(computes.n, 0, "a newer snapshot alone: nothing")
    FM.OnDeepScanSaved("scan")
    H.eq(computes.n, 1, "a saved deep scan: a pass")
end)

H.test("stock: units of an item the numbers read are a change of the data, once for a settled look (FRV-673)", function()
    local state = { bags = 5, bank = 10, api = 10 }
    local FM, env = Load(state)
    local moved = {}
    FM.DataMoved = function(why) moved[#moved + 1] = why end
    Planned(FM, { n = 0 })
    env.FireEvent("BANKFRAME_OPENED")
    Moves(env, 1)
    H.same(moved, {}, "the first look at your bags and bank")
    state.bags = 6
    Moves(env, 1)
    H.same(moved, {}, "leather that no row reads")
    -- a craft that needs it
    FM.trade.crafts = { { key = "15407", craft = { reagents = { { key = tostring(LEATHER), n = 2 } } } } }
    FM.trade = { t = 1000, crafts = FM.trade.crafts }
    state.bags = 26
    Moves(env, 3)
    H.same(moved, { "stock" }, "20 more of a material: told once")
    state.bags, state.bank = 6, 30
    Moves(env, 2)
    H.same(moved, { "stock" }, "put into the bank: you hold as many")
    state.bags = 5
    Moves(env, 1)
    H.same(moved, { "stock", "stock" }, "one used up")
    -- a purchase logged already: the look that finds it tells nothing new
    FM.StockBought(tostring(LEATHER), 4)
    state.bags = 9
    Moves(env, 1)
    H.same(moved, { "stock", "stock" }, "the units of a purchase you made")
end)

H.test("stock: the settled look tells the pool a change (FM.PoolUpdate) from bag events that moved no unit (FM.PoolSettled)", function()
    local state = { bags = 5, bank = 0, api = 0 }
    local FM, env = Load(state)
    local updates, settled = 0, 0
    FM.PoolUpdate = function() updates = updates + 1 end
    FM.PoolSettled = function() settled = settled + 1 end
    Moves(env, 1) -- the first look at your bags
    H.same({ updates, settled }, { 1, 0 }, "the first look is a change")
    Moves(env, 2) -- an item put into another slot: two bag events, the same units
    H.same({ updates, settled }, { 1, 1 }, "no unit moved: the pool is told so, once for the settled look")
    state.bags = 25
    Moves(env, 1)
    H.same({ updates, settled }, { 2, 1 }, "units came: the pool looks")
    Moves(env, 1)
    H.same({ updates, settled }, { 2, 2 }, "and the next event without a change is told again")
end)

H.test("stock: Auto-refresh off, a change of your bags or bank computes nothing, the plan keeps its version", function()
    local state = { bags = 5, bank = 0, api = 0 }
    local FM, env = Load(state)
    H.eq(FM.AutoRefresh(), false, "off by default")
    FM.TableShown = function() return true end
    Moves(env, 1)
    local computes = { n = 0 }
    Planned(FM, computes)
    local planned = FM.trade.pickStock
    state.bags = 25 -- you bought 20 for pick #1
    Moves(env, 1)
    H.eq(computes.n, 0, "the plan stays")
    FM.EnsureTrade()
    H.eq(computes.n, 0, "the table's tick or opening computes nothing either")
    H.eq(FM.trade.pickStock, planned, "made with the stock before")
    H.eq(FM.stockVersion ~= planned, true, "Refresh's tooltip sees the change")
end)

H.test("stock: in combat the look waits for the end of the fight, which counts as one change", function()
    local state = { bags = 200, bank = 0, api = 0 }
    local FM, env = Load(state)
    H.AutoRefresh(FM, true)
    FM.TableShown = function() return true end
    Moves(env, 1)
    local computes = { n = 0 }
    Planned(FM, computes)
    local version = FM.stockVersion
    local fighting = true
    env.InCombatLockdown = function() return fighting end
    for _ = 1, 5 do -- Auto Shot: an arrow at a time, the 2 s settle between shots
        state.bags = state.bags - 1
        Moves(env, 1)
    end
    H.eq(computes.n, 0, "no pass during the fight")
    H.eq(FM.stockVersion, version, "no change counted yet")
    fighting = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    env.FlushTimers()
    H.eq(FM.stockVersion, version + 1, "the fight is one change")
    H.eq(computes.n, 0, "no new plan after it either (FRV-455)")
    env.FireEvent("PLAYER_REGEN_ENABLED")
    env.FlushTimers()
    H.eq(FM.stockVersion, version + 1, "a fight without a change of your bags counts nothing")
end)

H.test("stock: a saved bank reading without any item leaves the bank to the client's count", function()
    local state = { bags = 0, bank = 200, api = 200 }
    local FM, env = Load(state)
    FM.R().bank[FM.PlayerName()] = FM.Stamp(env.clock - 3600) .. "|" -- read before the bank's containers loaded
    H.eq(Units(FM), 200, "the client counts the 200 in the bank")
    H.eq(FM.BankCountSource(), "client", "counted by the client")
    state.api = 0 -- a client that cannot see the closed bank: 0 either way
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.eq(Units(FM), 0, "nothing known of the bank")
end)

---------------------------------------------------------------- mail from your other characters (FRV-907)

H.test("stock: what an alt mailed to you counts as yours before you open the mailbox, once after (FRV-907)", function()
    local state = { bags = 5, bank = 0, api = 0 }
    local FM, env = Load(state)
    local r, me, now = FM.R(), FM.PlayerName(), env.clock
    local key = tostring(LEATHER)
    local function Mail(t, n) return FM.Stamp(t) .. "|" .. B(LEATHER) .. ":" .. B(n) end
    local function Mailbox(t, n, whole)
        r.mailbox[me] = FM.Stamp(t) .. "|0|" .. (n > 0 and B(LEATHER) .. ":" .. B(n) or "")
        r.mailboxFull = { [me] = whole and t or nil }
        FM.mailboxReadAt = nil
    end
    H.same({ FM.InMail(key) }, { 0, 0, 0 }, "nothing in the mail")
    -- no look into the mailbox yet
    r.sent = { [me] = { Mail(now - 31 * 86400, 7), Mail(now - 600, 40) } }
    H.same({ FM.InMail(key) }, { 40, 40, 0 }, "on its way; a mail older than 30 days went back")
    H.eq(FM.StockKnown(), true, "and all of it is known")
    -- a look an hour ago that showed all mail, the alt's mail after it (also in the look's own minute)
    Mailbox(now - 3600, 3, true)
    r.sent[me] = { Mail(now - 3600, 2), Mail(now - 600, 40) }
    H.same({ FM.InMail(key) }, { 45, 45, 3 }, "3 in the mailbox, 42 on their way")
    -- one more mail comes on the same list
    r.sent[me][3] = Mail(now - 60, 1)
    H.eq((FM.InMail(key)), 46, "read again when the list grew")
    -- the look at them ends the list (scan/Worth.lua SaveMailbox)
    Mailbox(now, 46, true)
    r.sent[me] = nil
    H.same({ FM.InMail(key) }, { 46, 46, 46 }, "in the mailbox, once")
    -- a look that showed only a part of the mail keeps the list: mail of before it does not count twice
    Mailbox(now - 300, 40, false)
    r.sent[me] = { Mail(now - 600, 40), Mail(now - 60, 5) }
    H.same({ FM.InMail(key) }, { 45, 45, 40 }, "40 shown, 5 sent after the look")
    H.eq(FM.StockKnown(), false, "more may wait")
end)

H.test("stock: mail to another of your characters is not yours, nor counted by both (FRV-907)", function()
    local FM, env = Load({ bags = 5, bank = 0, api = 0 })
    FM.R().sent = { Alt = { FM.Stamp(env.clock - 600) .. "|" .. B(LEATHER) .. ":" .. B(40) } }
    H.same({ FM.InMail(tostring(LEATHER)) }, { 0, 0, 0 }, "the alt's")
end)
