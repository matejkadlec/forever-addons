local H = require("harness")

-- ForeverEnhancedMailbox's pure logic (Core.lua, FRV-178): which mail and slot the next step takes (top down, slot
-- 16 to 1, COD, GM and secret mail left alone, the free bag slots rule), what a step's answer means, a target that
-- does not empty in two tries, what waits in the inbox, and the texts (money, the chat line of a run, the Shift+click
-- hint). The expected lines are the ticket's own examples. Since 1.1: the kind of a mail and the kinds switched on
-- (FRV-348), stacks topped up at the free slots limit (FRV-349), waiting for the next inbox list (FRV-350).

local ns = H.LoadAddon("addons/ForeverEnhancedMailbox", { "Locale.lua", "Core.lua" })

-- A mail as ns.ReadMail gives it: items = { { slot, itemID, count, name } }, listed slot 16 down to 1
local function Mail(index, fields)
    local mail = { index = index, sender = fields.sender or "Auction House", subject = fields.subject or "Mail " .. index,
        money = fields.money or 0, cod = fields.cod or 0, isGM = fields.gm == true, unsafe = fields.unsafe,
        kind = fields.kind, items = {}, slots = {} }
    local list = fields.items or {}
    table.sort(list, function(a, b) return a[1] > b[1] end)
    for _, entry in ipairs(list) do
        local item = { slot = entry[1], itemID = entry[2], count = entry[3] or 1, name = entry[4] or ("Item " .. entry[2]) }
        mail.items[#mail.items + 1] = item
        mail.slots[item.slot] = item
    end
    mail.itemCount = #mail.items
    return mail
end

local function Snapshot(mails, total)
    return { shown = #mails, total = total or #mails, mails = mails }
end

-- A chat line without its color codes
local function Plain(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

--------------------------------------------------------------------------------
-- Texts
--------------------------------------------------------------------------------

H.test("money reads as gold, silver and copper without the parts that are 0", function()
    H.eq(ns.FormatMoney(123456), "12g 34s 56c", "all three")
    H.eq(ns.FormatMoney(31000), "3g 10s", "no copper")
    H.eq(ns.FormatMoney(10000), "1g", "gold only")
    H.eq(ns.FormatMoney(56), "56c", "copper only")
    H.eq(ns.FormatMoney(0), "0c", "nothing")
end)

H.test("Keep free bag slots takes a whole number from 0 to 20", function()
    H.eq(ns.CleanKeep(0), 0, "0")
    H.eq(ns.CleanKeep(20), 20, "20")
    H.eq(ns.CleanKeep("4"), 4, "typed 4")
    H.eq(ns.CleanKeep(21), nil, "21")
    H.eq(ns.CleanKeep(-1), nil, "-1")
    H.eq(ns.CleanKeep(2.5), nil, "2.5")
    H.eq(ns.CleanKeep("x"), nil, "text")
    H.eq(ns.CleanKeep("-3"), nil, "typed -3")
    H.eq(ns.CleanKeep(nil), nil, "nil")
end)

H.test("the modified click is named as the player reads it, none when no key is set", function()
    H.eq(ns.ModifierText("SHIFT"), "Shift", "Shift")
    H.eq(ns.ModifierText("ALT-CTRL"), "Alt+Ctrl", "two keys")
    H.eq(ns.ModifierText("NONE"), nil, "NONE")
    H.eq(ns.ModifierText(""), nil, "empty")
    H.eq(ns.ModifierText(nil), nil, "nil")
end)

H.test("the hint: Shift+click on a mail with money or items, how to pay on a COD mail, nothing on a letter", function()
    local text, kind = ns.HintLine({ money = 500, cod = 0, itemCount = 0 }, "Shift")
    H.eq(text, "Shift+click: take everything in this mail", "money")
    H.eq(kind, "take", "kind")
    H.eq((ns.HintLine({ money = 0, cod = 0, itemCount = 2 }, "Shift")), "Shift+click: take everything in this mail",
        "items")
    text, kind = ns.HintLine({ money = 0, cod = 2500, itemCount = 1 }, "Shift")
    H.eq(text, "COD: open the mail to pay", "COD")
    H.eq(kind, "cod", "COD kind")
    H.eq((ns.HintLine({ money = 0, cod = 0, itemCount = nil }, "Shift")), nil, "a letter")
    H.eq((ns.HintLine({ money = 500, cod = 0 }, nil)), nil, "no modifier set")
    H.eq((ns.HintLine({ cod = 2500 }, nil)), "COD: open the mail to pay", "COD without a modifier")
end)

--------------------------------------------------------------------------------
-- The next step
--------------------------------------------------------------------------------

H.test("Collect gold takes the first mail with money from the top, passing COD, GM and secret mail", function()
    local snapshot = Snapshot({
        Mail(1, { cod = 5000, money = 0, items = { { 1, 2589 } } }),
        Mail(2, { gm = true, money = 900 }),
        Mail(3, { unsafe = true, money = 700 }),
        Mail(4, { money = 0, items = { { 1, 2589 } } }),
        Mail(5, { money = 1200 }),
        Mail(6, { money = 3000 })
    })
    local run = ns.NewRun("gold")
    local step = ns.NextStep(snapshot, "gold", run)
    H.eq(step.action, "money", "action")
    H.eq(step.index, 5, "first mail with money that may be touched")
    H.eq(step.key, ns.MoneyKey(snapshot.mails[5]), "key")
    H.eq(ns.NextStep(Snapshot({ snapshot.mails[1], snapshot.mails[2], snapshot.mails[4] }), "gold", run).action,
        "done", "nothing left to take")
end)

H.test("Collect items takes the highest slot of the first mail with items, passing COD, GM and secret mail", function()
    local snapshot = Snapshot({
        Mail(1, { cod = 5000, items = { { 1, 2589 } } }),
        Mail(2, { gm = true, items = { { 1, 2589 } } }),
        Mail(3, { unsafe = true, items = { { 1, 2589 } } }),
        Mail(4, { money = 500 }),
        Mail(5, { items = { { 2, 2592, 20 }, { 7, 4306, 5 }, { 1, 2589, 10 } } })
    })
    local step = ns.NextStep(snapshot, "items", ns.NewRun("items"), 10, 0)
    H.eq(step.action, "item", "action")
    H.eq(step.index, 5, "mail")
    H.eq(step.slot, 7, "highest slot first")
    H.eq(step.item.itemID, 4306, "item")
end)

H.test("an item is taken only while the free bag slots are above Keep free bag slots", function()
    local snapshot = Snapshot({ Mail(1, { items = { { 1, 2589 } } }) })
    local run = ns.NewRun("items")
    H.eq(ns.NextStep(snapshot, "items", run, 5, 4).action, "item", "5 free, keep 4")
    H.eq(ns.NextStep(snapshot, "items", run, 4, 4).action, "bags", "4 free, keep 4")
    H.eq(ns.NextStep(snapshot, "items", run, 1, 0).action, "item", "1 free, keep 0")
    H.eq(ns.NextStep(snapshot, "items", run, 0, 0).action, "bags", "bags full")
    H.eq(ns.NextStep(snapshot, "items", run, nil, 0).action, "bags", "free slots unknown")
    H.eq(ns.NextStep(Snapshot({ Mail(1, { money = 100 }) }), "items", run, 0, 0).action, "done",
        "no item left: done, not the bags")
end)

H.test("an item whose MAIL_FAILED came and a skipped target are passed over for the rest of the run", function()
    local snapshot = Snapshot({
        Mail(1, { items = { { 1, 18154 } } }),
        Mail(2, { items = { { 1, 18154 }, { 2, 2589 } } })
    })
    local run = ns.NewRun("items")
    run.failed[18154] = true
    local step = ns.NextStep(snapshot, "items", run, 10, 0)
    H.eq(step.index, 2, "mail 1 holds only the failed item")
    H.eq(step.slot, 2, "the other item of mail 2")
    run.skip[ns.ItemKey(snapshot.mails[2], snapshot.mails[2].slots[2])] = 1
    H.eq(ns.NextStep(snapshot, "items", run, 10, 0).action, "done", "nothing else")
end)

--------------------------------------------------------------------------------
-- The answer to a step
--------------------------------------------------------------------------------

local function Last(kind, mail, slot)
    local item = slot and mail.slots[slot]
    return { kind = kind, index = mail.index, slot = slot, money = mail.money, itemID = item and item.itemID,
        count = item and item.count, sender = mail.sender, subject = mail.subject, shown = 3,
        key = kind == "money" and ns.MoneyKey(mail) or ns.ItemKey(mail, item) }
end

H.test("a money take: success when the money left the mail, the mail left or the game said so", function()
    local mail = Mail(2, { money = 5000 })
    local last = Last("money", mail)
    H.eq(ns.Outcome(last, mail, 3, {}), "noeffect", "still there")
    H.eq(ns.Outcome(last, mail, 3, { moneyDelta = 5000 }), "success", "your money rose")
    H.eq(ns.Outcome(last, Mail(2, { money = 0 }), 3, {}), "success", "the money is gone")
    H.eq(ns.Outcome(last, mail, 2, {}), "success", "a mail left the inbox")
    H.eq(ns.Outcome(last, nil, 3, {}), "success", "no mail at the index")
    H.eq(ns.Outcome(last, Mail(2, { money = 5000, subject = "Other" }), 3, {}), "success", "another mail")
    H.eq(ns.Outcome(last, mail, 3, { success = true }), "success", "MAIL_SUCCESS")
    H.eq(ns.Outcome(last, Mail(2, { money = 0 }), 2, { failed = true }), "failed", "MAIL_FAILED wins")
end)

H.test("an item take: success when the slot changed or emptied, failed on MAIL_FAILED", function()
    local mail = Mail(1, { items = { { 3, 2589, 20 } } })
    local last = Last("item", mail, 3)
    H.eq(ns.Outcome(last, mail, 3, {}), "noeffect", "still there")
    H.eq(ns.Outcome(last, Mail(1, {}), 3, {}), "success", "slot empty")
    H.eq(ns.Outcome(last, Mail(1, { items = { { 3, 2589, 5 } } }), 3, {}), "success", "another stack")
    H.eq(ns.Outcome(last, mail, 2, {}), "success", "the mail left")
    H.eq(ns.Outcome(last, mail, 3, { success = true }), "success", "MAIL_SUCCESS")
    H.eq(ns.Outcome(last, mail, 3, { failed = true }), "failed", "MAIL_FAILED")
end)

H.test("the run counts what it took and from how many mails; an emptied mail makes the next one new", function()
    local run = ns.NewRun("items")
    local a = Mail(1, { sender = "Auction House", subject = "Auction won: Linen Cloth", items = { { 1, 2589 }, { 2, 2589 } } })
    ns.RecordOutcome(run, Last("item", a, 2), "success", false)
    ns.RecordOutcome(run, Last("item", a, 1), "success", true)
    H.eq(run.items, 2, "items")
    H.eq(run.mails, 1, "two items of one mail")
    -- the same sender and subject at the same index after the first mail left: another mail
    local b = Mail(1, { sender = "Auction House", subject = "Auction won: Linen Cloth", items = { { 1, 2589 } } })
    ns.RecordOutcome(run, Last("item", b, 1), "success", true)
    H.eq(run.mails, 2, "the next identical mail")
    local gold = ns.NewRun("gold")
    ns.RecordOutcome(gold, Last("money", Mail(1, { money = 5000 })), "success", true)
    ns.RecordOutcome(gold, Last("money", Mail(1, { money = 2500, subject = "Auction successful: Wool Cloth" })),
        "success", false)
    H.eq(gold.gold, 7500, "gold")
    H.eq(gold.mails, 2, "mails")
end)

H.test("a target still there after two answers is skipped, never tried a third time", function()
    local run = ns.NewRun("gold")
    local stuck = Mail(1, { money = 5000 })
    local snapshot = Snapshot({ stuck, Mail(2, { money = 100 }) })
    ns.RecordOutcome(run, Last("money", stuck), "noeffect", false)
    H.eq(ns.NextStep(snapshot, "gold", run).index, 1, "one try: again")
    ns.RecordOutcome(run, Last("money", stuck), "noeffect", false)
    H.eq(ns.NextStep(snapshot, "gold", run).index, 2, "two tries: the next mail")
    H.eq(ns.Waiting(snapshot, "gold", run).failed, 1, "counted as not taken")
end)

H.test("a take that works clears its tries: identical mails each get two tries of their own", function()
    local run = ns.NewRun("gold")
    -- eight identical AH sale mails share one key (review round 1)
    local function Sale(index) return Mail(index, { subject = "Auction successful: Linen Cloth", money = 5000 }) end
    ns.RecordOutcome(run, Last("money", Sale(1)), "noeffect", false)
    ns.RecordOutcome(run, Last("money", Sale(1)), "success", true)
    ns.RecordOutcome(run, Last("money", Sale(1)), "noeffect", false)
    local snapshot = Snapshot({ Sale(1), Sale(2), Sale(3) })
    H.eq(ns.NextStep(snapshot, "gold", run).index, 1, "one try in a row: the mail is tried again")
    H.eq(ns.Waiting(snapshot, "gold", run).failed, 0, "none skipped")
end)

H.test("a stuck mail among identical ones: only it is passed over, the ones below it are taken", function()
    local run = ns.NewRun("gold")
    local function Sale(index) return Mail(index, { subject = "Auction successful: Linen Cloth", money = 5000 }) end
    ns.RecordOutcome(run, Last("money", Sale(1)), "noeffect", false)
    ns.RecordOutcome(run, Last("money", Sale(1)), "noeffect", false)
    local snapshot = Snapshot({ Sale(1), Sale(2), Sale(3) })
    H.eq(ns.NextStep(snapshot, "gold", run).index, 2, "the next identical mail")
    H.same(ns.Waiting(snapshot, "gold", run), { amount = 10000, mails = 2, cod = 0, gm = 0, off = 0, failed = 1,
        needSlot = 0 }, "waiting")
    -- the second identical mail stuck too: both passed over
    ns.RecordOutcome(run, Last("money", Sale(2)), "noeffect", false)
    ns.RecordOutcome(run, Last("money", Sale(2)), "noeffect", false)
    H.eq(ns.NextStep(snapshot, "gold", run).index, 3, "the third")
    -- an item mail the same way: the stuck stack, then the identical one below it
    local items = ns.NewRun("items")
    local function Won(index) return Mail(index, { subject = "Auction won: Linen Cloth", items = { { 1, 2589, 20 } } }) end
    ns.RecordOutcome(items, Last("item", Won(1), 1), "noeffect", false)
    ns.RecordOutcome(items, Last("item", Won(1), 1), "noeffect", false)
    H.eq(ns.NextStep(Snapshot({ Won(1), Won(2) }), "items", items, 10, 0).index, 2, "the identical won mail")
end)

H.test("an item of a MAIL_FAILED is marked failed by the event's item, else the step's", function()
    local run = ns.NewRun("items")
    local mail = Mail(1, { items = { { 1, 18154 } } })
    ns.RecordOutcome(run, Last("item", mail, 1), "failed", false, nil)
    H.eq(run.failed[18154], true, "the step's item")
    ns.RecordOutcome(run, Last("item", mail, 1), "failed", false, 999)
    H.eq(run.failed[999], true, "the event's item")
    H.eq(run.items, 0, "nothing counted")
end)

--------------------------------------------------------------------------------
-- What waits
--------------------------------------------------------------------------------

H.test("what waits: the gold and the items of mails that may be touched, COD and GM mail counted apart", function()
    local snapshot = Snapshot({
        Mail(1, { money = 5000, items = { { 1, 2589 } } }),
        Mail(2, { cod = 3000, items = { { 1, 2589 }, { 2, 2592 } } }),
        Mail(3, { gm = true, money = 100, items = { { 1, 2589 } } }),
        Mail(4, { money = 2500 }),
        Mail(5, { unsafe = true, money = 900, items = { { 1, 2589 } } })
    })
    H.same(ns.Waiting(snapshot, "gold"), { amount = 7500, mails = 2, cod = 0, gm = 1, off = 0, failed = 0, needSlot = 0 },
        "gold")
    H.same(ns.Waiting(snapshot, "items"), { amount = 1, mails = 1, cod = 1, gm = 1, off = 0, failed = 0, needSlot = 1 },
        "items")
end)

--------------------------------------------------------------------------------
-- The kind of a mail and the kinds switched on (FRV-348)
--------------------------------------------------------------------------------

-- The subjects of the English client (GlobalStrings), as ForeverEnhancedMailbox.lua builds them from its globals
local PATTERNS = {
    sold = ns.PatternFromFormat("Auction successful: %s"),
    won = ns.PatternFromFormat("Auction won: %s"),
    expired = ns.PatternFromFormat("Auction expired: %s"),
    cancelled = ns.PatternFromFormat("Auction cancelled: %s"),
    outbid = ns.PatternFromFormat("Outbid on %s")
}

-- Kinds with only the ones named on
local function Only(...)
    local kinds = {}
    for _, kind in ipairs(ns.KINDS) do kinds[kind] = false end
    for i = 1, select("#", ...) do kinds[(select(i, ...))] = true end
    return kinds
end

H.test("a subject format becomes a pattern of its subjects, its signs escaped", function()
    H.eq(ns.PatternFromFormat("Auction expired: %s"), "^Auction expired: (.+)$", "expired")
    H.eq(ns.PatternFromFormat("50% off (%s)."), "^50%% off %((.+)%)%.$", "signs")
    H.eq(ns.PatternFromFormat("No value"), nil, "no %s")
    H.eq(ns.PatternFromFormat(nil), nil, "the client has no such text")
    H.eq(("Auction expired: Linen Cloth (20)"):match(PATTERNS.expired), "Linen Cloth (20)", "a stack's count")
end)

H.test("the kind of a mail: the invoice type first, then the subject, other mail for everything else", function()
    H.eq(ns.KindOf("seller", "Auction successful: Linen Cloth", PATTERNS), "sold", "a sale")
    H.eq(ns.KindOf("seller_temp_invoice", "Sale Pending: Linen Cloth", PATTERNS), "sold", "a pending sale")
    H.eq(ns.KindOf("buyer", "Auction won: Linen Cloth", PATTERNS), "won", "a win")
    H.eq(ns.KindOf(nil, "Auction expired: Linen Cloth", PATTERNS), "expired", "expired")
    H.eq(ns.KindOf(nil, "Auction cancelled: Wool Cloth", PATTERNS), "cancelled", "cancelled")
    H.eq(ns.KindOf(nil, "Outbid on Silk Cloth", PATTERNS), "outbid", "outbid")
    H.eq(ns.KindOf(nil, "Hello from your alt", PATTERNS), "other", "other mail")
    H.eq(ns.KindOf(nil, "Auction successful: Linen Cloth", PATTERNS), "sold", "a sale without its invoice type")
    H.eq(ns.KindOf(nil, "Auction won: Linen Cloth", PATTERNS), "won", "a win without its invoice type")
    H.eq(ns.KindOf("something else", "Auction expired: Linen Cloth", PATTERNS), "expired", "another invoice type")
    H.eq(ns.KindOf(nil, nil, PATTERNS), "other", "a secret subject (read as nil)")
    H.eq(ns.KindOf(nil, "Auction expired: Linen Cloth", {}), "other", "the client has no such subject")
    H.eq(ns.KindOf(nil, "Auction expired: Linen Cloth", nil), "other", "no patterns")
end)

H.test("the kinds are cleaned: every kind a boolean, a broken value on", function()
    H.same(ns.CleanKinds(nil), { sold = true, won = true, expired = true, cancelled = true, outbid = true,
        other = true }, "defaults")
    H.same(ns.CleanKinds({ won = false, expired = "no", other = false, extra = false }), { sold = true, won = false,
        expired = true, cancelled = true, outbid = true, other = false }, "kept and repaired")
    H.same(ns.CleanKinds("all"), ns.CleanKinds(nil), "not a table")
end)

H.test("a run takes only from the kinds switched on: the gold of sales, the items of expired auctions", function()
    local snapshot = Snapshot({
        Mail(1, { kind = "outbid", subject = "Outbid on Silk Cloth", money = 900 }),
        Mail(2, { kind = "won", items = { { 1, 2589, 20 } } }),
        Mail(3, { kind = "sold", money = 5000 }),
        Mail(4, { kind = "expired", items = { { 1, 2592, 20 } } }),
        Mail(5, { kind = "other", sender = "Alt", money = 100, items = { { 1, 4306 } } }),
        Mail(6, { kind = "sold", money = 0 }),
        Mail(7, { money = 300 })
    })
    local gold = ns.NewRun("gold")
    gold.kinds = Only("sold")
    H.eq(ns.NextStep(snapshot, "gold", gold).index, 3, "the sale")
    H.same(ns.Waiting(snapshot, "gold", gold), { amount = 5000, mails = 1, cod = 0, gm = 0, off = 3, failed = 0,
        needSlot = 0 }, "gold: the outbid refund, the alt's money and a mail without a kind are off")
    H.eq(ns.NextStep(Snapshot({ snapshot.mails[1], snapshot.mails[5], snapshot.mails[6] }), "gold", gold).action,
        "done", "the sale taken: done")
    local items = ns.NewRun("items")
    items.kinds = Only("expired")
    local step = ns.NextStep(snapshot, "items", items, 10, 0)
    H.eq(step.index, 4, "the expired auction")
    H.same(ns.Waiting(snapshot, "items", items), { amount = 1, mails = 1, cod = 0, gm = 0, off = 2, failed = 0,
        needSlot = 1 }, "items: the won auction and the alt's mail are off")
    -- the kinds given to Waiting directly (the menu), and a mail without a kind counted as other mail
    H.eq(ns.Waiting(snapshot, "gold", nil, Only("other")).amount, 400, "other mail")
    H.eq(ns.Waiting(snapshot, "gold", nil, nil).amount, 6300, "no kinds: every mail")
end)

H.test("COD, GM and secret mail of a kind switched off are counted as before, not as switched off", function()
    local snapshot = Snapshot({
        Mail(1, { kind = "other", cod = 500, items = { { 1, 2589 } } }),
        Mail(2, { kind = "other", gm = true, items = { { 1, 2589 } } }),
        Mail(3, { kind = "other", unsafe = true, items = { { 1, 2589 } } })
    })
    H.same(ns.Waiting(snapshot, "items", nil, Only("sold")), { amount = 0, mails = 0, cod = 1, gm = 1, off = 0,
        failed = 0, needSlot = 0 }, "waiting")
end)

--------------------------------------------------------------------------------
-- Stacks topped up at the free slots limit (FRV-349)
--------------------------------------------------------------------------------

H.test("at the free slots limit an attachment that fits whole into one stack you carry is still taken", function()
    local snapshot = Snapshot({
        Mail(1, { items = { { 1, 2589, 15 } } }),
        Mail(2, { items = { { 1, 2592, 8 } } }),
        Mail(3, { items = { { 1, 4306, 5 } } })
    })
    local run = ns.NewRun("items")
    local step = ns.NextStep(snapshot, "items", run, 4, 4, { [2589] = 15 })
    H.eq(step.action, "item", "fits in one stack")
    H.eq(step.index, 1, "the linen")
    H.eq(step.topUp, true, "a top-up")
    -- two wool stacks with room 5 each: the room of one stack counts, not both added up
    H.eq(ns.NextStep(snapshot, "items", run, 4, 4, { [2589] = 14, [2592] = 5 }).action, "bags",
        "fits only across two stacks")
    H.eq(ns.NextStep(snapshot, "items", run, 0, 0, {}).action, "bags", "no stack carried")
    -- a unique item: its stack of 1 has no room
    H.eq(ns.NextStep(Snapshot({ Mail(1, { items = { { 1, 18154, 1 } } }) }), "items", run, 0, 0, { [18154] = 0 }).action,
        "bags", "a unique item")
    H.eq(ns.NextStep(snapshot, "items", run, 4, 4, nil).action, "bags", "the rule off: as in 1.0")
    -- past an attachment that does not fit to one further down that does
    local further = ns.NextStep(snapshot, "items", run, 4, 4, { [4306] = 20 })
    H.eq(further.index, 3, "the silk further down")
    -- below the limit nothing changes
    local below = ns.NextStep(snapshot, "items", run, 5, 4, { [4306] = 20 })
    H.eq(below.index, 1, "the first item")
    H.eq(below.topUp, nil, "not a top-up")
    -- what waits: the items that fit into no stack need a slot
    H.eq(ns.Waiting(snapshot, "items", run, nil, { [2589] = 15, [2592] = 5 }).needSlot, 2, "two need a slot")
    H.eq(ns.Waiting(snapshot, "items", run).needSlot, 3, "no room read: all of them")
end)

--------------------------------------------------------------------------------
-- Waiting for the next inbox list (FRV-350)
--------------------------------------------------------------------------------

H.test("a run waits for the next list only with the option on, more mail on the server and room in the inbox", function()
    H.eq(ns.ShouldWait({ shown = 40, total = 140 }, true), true, "40 of 140")
    H.eq(ns.ShouldWait({ shown = 40, total = 140 }, false), false, "the option off")
    H.eq(ns.ShouldWait({ shown = 40, total = 40 }, true), false, "nothing more on the server")
    H.eq(ns.ShouldWait({ shown = 100, total = 140 }, true), false, "the inbox shows all it can")
    H.eq(ns.WaitSeconds(false, 27), 27, "the game's seconds")
    H.eq(ns.WaitSeconds(false, 26.2), 27, "rounded up")
    H.eq(ns.WaitSeconds(true, 0), 2, "allowed now: a short wait for Blizzard's own request")
    H.eq(ns.WaitSeconds(false, nil), 60, "no readable seconds")
    H.eq(ns.WaitSeconds(true, nil), 2, "allowed, no seconds")
end)

H.test("a waiting run goes on with a new list, ends, times out, and asks for the list once after the wait", function()
    local wait = { start = 100, seconds = 27, shown = 0, checked = false }
    local done = { action = "done" }
    local inbox = { shown = 0, total = 40 }
    H.eq(ns.WaitNext(wait, 101, { shown = 40, total = 40 }, { action = "money" }, false), "resume", "a step")
    H.eq(ns.WaitNext(wait, 101, { shown = 40, total = 40 }, { action = "bags" }, false), "bags", "bags at the limit")
    H.eq(ns.WaitNext(wait, 101, { shown = 40, total = 80 }, done, false), "end", "a new list without anything to take")
    H.eq(ns.WaitNext(wait, 101, { shown = 0, total = 0 }, done, false), "end", "nothing more on the server")
    H.eq(ns.WaitNext(wait, 110, inbox, done, false), "wait", "within the wait")
    H.eq(ns.WaitNext(wait, 110, inbox, done, true), "wait", "within the wait, allowed")
    H.eq(ns.WaitNext(wait, 127, inbox, done, false), "wait", "the wait is over, the game says no")
    H.eq(ns.WaitNext(wait, 127, inbox, done, true), "check", "the wait is over, the game says yes")
    wait.checked = true
    H.eq(ns.WaitNext(wait, 130, inbox, done, true), "wait", "once per wait")
    H.eq(ns.WaitNext(wait, 141.9, inbox, done, true), "wait", "just before the timeout")
    H.eq(ns.WaitNext(wait, 142, inbox, done, true), "timeout", "the wait and 15 s")
end)

--------------------------------------------------------------------------------
-- The chat line
--------------------------------------------------------------------------------

local function Line(info)
    info.left = info.left or {}
    for _, key in ipairs({ "amount", "mails", "cod", "gm", "failed" }) do
        info.left[key] = info.left[key] or 0
    end
    return Plain(ns.SummaryLine(info))
end

H.test("the chat lines of the ticket", function()
    H.eq(Line({ mode = "gold", gold = 123456, mails = 9, startMails = 9 }), "Collected 12g 34s 56c from 9 mails.",
        "gold")
    H.eq(Line({ mode = "items", items = 18, mails = 7, startMails = 7, left = { cod = 2 } }),
        "Collected 18 items from 7 mails, 2 COD mails skipped.", "items with COD")
    H.eq(Line({ mode = "items", items = 11, mails = 4, startMails = 7, reason = "bags", free = 4, keep = 4,
        left = { amount = 9, mails = 3 } }),
        "Collected 11 items from 4 mails, stopped with 4 bag slots free: 9 items in 3 mails are left.", "bags")
    H.eq(Line({ mode = "gold", gold = 31000, mails = 2, startMails = 9, reason = "the mailbox closed" }),
        "Collected 3g 10s from 2 of 9 mails, stopped: the mailbox closed.", "stopped")
    H.eq(Line({ mode = "items", items = 3, mails = 2, startMails = 2, left = { failed = 1 } }),
        "Collected 3 items from 2 mails. 1 item could not be taken.", "a failed item")
    H.eq(Line({ mode = "gold", gold = 0, mails = 0 }), "Nothing to collect.", "nothing")
end)

H.test("more chat lines: full bags, nothing collected, one of each, GM mail, money not taken, the server's rest", function()
    H.eq(Line({ mode = "items", items = 0, mails = 0, startMails = 1, reason = "bags", free = 0, keep = 0,
        left = { amount = 1, mails = 1 } }), "Nothing collected, stopped, your bags are full: 1 item in 1 mail is left.",
        "full bags at once")
    H.eq(Line({ mode = "items", items = 1, mails = 1, startMails = 2, reason = "bags", free = 1, keep = 1,
        left = { amount = 2, mails = 1 } }),
        "Collected 1 item from 1 mail, stopped with 1 bag slot free: 2 items in 1 mail are left.", "one of each")
    H.eq(Line({ mode = "gold", gold = 100, mails = 1, startMails = 1, left = { gm = 1, cod = 1 } }),
        "Collected 1s from 1 mail, 1 COD mail skipped, 1 GM mail skipped.", "skipped mail")
    H.eq(Line({ mode = "gold", gold = 100, mails = 1, startMails = 2, left = { failed = 1 } }),
        "Collected 1s from 1 mail. The money of 1 mail could not be taken.", "money not taken")
    H.eq(Line({ mode = "items", items = 0, mails = 0, startMails = 0, left = { cod = 1 } }),
        "Nothing to collect, 1 COD mail skipped.", "only COD")
    H.eq(Line({ mode = "gold", gold = 10000, mails = 1, startMails = 1, shown = 100, total = 125 }),
        "Collected 1g from 1 mail. 25 more mails wait on the server.", "server")
    H.eq(Line({ mode = "gold", gold = 10000, mails = 1, startMails = 1, shown = 100, total = 101 }),
        "Collected 1g from 1 mail. 1 more mail waits on the server.", "one on the server")
    H.eq(Line({ mode = "gold", gold = 0, mails = 0, startMails = 3, reason = "you stopped it" }),
        "Nothing collected, stopped: you stopped it.", "stopped before the first answer")
    H.eq(Line({ mode = "gold", gold = 0, mails = 0, startMails = 3, reason = "you stopped it", unanswered = true }),
        "Nothing collected, stopped: you stopped it. The server had not answered for the last mail yet.",
        "a take without its answer")
end)

H.test("the chat line names the mails of kinds switched off", function()
    H.eq(Line({ mode = "gold", gold = 50000, mails = 3, startMails = 3, left = { off = 5 } }),
        "Collected 5g from 3 mails, 5 mails of kinds you switched off left.", "five")
    H.eq(Line({ mode = "items", items = 0, mails = 0, startMails = 0, left = { off = 1, cod = 1 } }),
        "Nothing to collect, 1 COD mail skipped, 1 mail of a kind you switched off left.", "one, with COD")
end)

H.test("the chat line with the stack rule: items into stacks, what needs a slot, the safety net", function()
    H.eq(Line({ mode = "items", items = 11, stacked = 2, mails = 4, startMails = 7, reason = "bags", free = 4, keep = 4,
        stacks = true, left = { amount = 9, mails = 3, needSlot = 9 } }),
        "Collected 11 items (2 into stacks you carry) from 4 mails, stopped with 4 bag slots free: 9 items in 3 mails "
            .. "are left, none of them fits into a stack you carry.", "none fit")
    H.eq(Line({ mode = "items", items = 3, mails = 2, startMails = 2, reason = "bags", free = 0, keep = 0,
        stacks = true, left = { amount = 9, mails = 3, needSlot = 7 } }),
        "Collected 3 items from 2 mails, stopped, your bags are full: 9 items in 3 mails are left, 7 of them need a "
            .. "free slot.", "some fit")
    H.eq(Line({ mode = "items", items = 3, mails = 2, startMails = 2, reason = "bags", free = 0, keep = 0,
        stacks = true, left = { amount = 2, mails = 1, needSlot = 1 } }),
        "Collected 3 items from 2 mails, stopped, your bags are full: 2 items in 1 mail are left, 1 of them needs a "
            .. "free slot.", "one needs a slot")
    H.eq(Line({ mode = "items", items = 0, mails = 0, startMails = 1, reason = "bags", free = 0, keep = 0,
        stacks = true, left = { amount = 1, mails = 1, needSlot = 1 } }),
        "Nothing collected, stopped, your bags are full: 1 item in 1 mail is left, it fits into no stack you carry.",
        "one item")
    H.eq(Line({ mode = "items", items = 6, stacked = 1, mails = 3, startMails = 5, reason = "bags", free = 3, keep = 4,
        stacks = true, netted = true, left = { amount = 4, mails = 2, needSlot = 3 } }),
        "Collected 6 items (1 into stacks you carry) from 3 mails, stacks were not topped up as expected: stopped at "
            .. "the limit, 4 items in 2 mails are left.", "the safety net")
    H.eq(Line({ mode = "items", items = 11, mails = 4, startMails = 7, reason = "bags", free = 4, keep = 4,
        left = { amount = 9, mails = 3, needSlot = 9 } }),
        "Collected 11 items from 4 mails, stopped with 4 bag slots free: 9 items in 3 mails are left.",
        "the rule off: as in 1.0")
end)

H.test("one chat line across inbox lists, and the line of a run that waits for the next list", function()
    H.eq(Line({ mode = "gold", gold = 520000, mails = 140, startMails = 140, lists = 2 }),
        "Collected 52g from 140 mails in 2 inbox lists.", "two lists")
    H.eq(Line({ mode = "gold", gold = 30000, mails = 2, startMails = 9, lists = 2, reason = "the inbox did not refresh",
        shown = 0, total = 40 }),
        "Collected 3g from 2 of 9 mails in 2 inbox lists, stopped: the inbox did not refresh. 40 more mails wait on the "
            .. "server.", "stopped while waiting")
    H.eq(Line({ mode = "gold", gold = 30000, mails = 2, startMails = 2, lists = 1 }), "Collected 3g from 2 mails.",
        "one list: not named")
    H.eq(Plain(ns.WaitLine(40, 27, "/fem")), "40 more mails on the server: waiting 27 s for the inbox to refresh (stop "
        .. "with the arrow or /fem stop).", "the wait")
    H.eq(Plain(ns.WaitLine(1, 2, "/fem")), "1 more mail on the server: waiting 2 s for the inbox to refresh (stop with "
        .. "the arrow or /fem stop).", "one mail")
end)

H.test("the chat line's values are orange in yellow text", function()
    local line = ns.SummaryLine({ mode = "gold", gold = 31000, mails = 2, startMails = 9,
        left = { amount = 0, mails = 0, cod = 0, gm = 0, failed = 0 } })
    H.eq(line, "Collected |cFFFF80003g 10s|cFFFFFF00 from |cFFFF80002|cFFFFFF00 mails.", "colors")
end)

H.test("every shown text is a string", function()
    for key, value in pairs(ns.L) do
        H.eq(type(value), "string", key)
    end
end)
