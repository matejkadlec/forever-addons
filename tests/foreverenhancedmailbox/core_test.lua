local H = require("harness")

-- ForeverEnhancedMailbox's pure logic (Core.lua, FRV-178): which mail and slot the next step takes (top down, slot
-- 16 to 1, COD, GM and secret mail left alone, the free bag slots rule), what a step's answer means, a target that
-- was not taken, what waits in the inbox, and the texts (money, the chat line of a run, the Shift+click
-- hint). The expected lines are the ticket's own examples. Since 1.1: the type of a mail and the types switched on
-- (FRV-348), stacks topped up at the free slots limit (FRV-349), waiting for the next inbox list (FRV-350).
-- Since 1.5.6 (FRV-932): what was not taken is tried again, what shows late is counted, why a mail was left.

local ns = H.LoadAddon("addons/ForeverEnhancedMailbox", { "Locale.lua", "Core.lua" })

-- A mail as ns.ReadMail gives it: items = { { slot, itemID, count, name } }, listed slot 16 down to 1
local function Mail(index, fields)
    local mail = { index = index, place = index, sender = fields.sender or "Auction House", subject = fields.subject or "Mail " .. index,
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
    return ns.AddPlaces({ shown = #mails, total = total or #mails, mails = mails })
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

H.test("a skipped target is passed over for this pass, the same item in another mail is not", function()
    local snapshot = Snapshot({
        Mail(1, { items = { { 1, 18154 } } }),
        Mail(2, { items = { { 1, 18154 }, { 2, 2589 } } })
    })
    local run = ns.NewRun("items")
    run.skip[ns.ItemKey(snapshot.mails[1], snapshot.mails[1].slots[1])] = 1
    run.skip[ns.ItemKey(snapshot.mails[2], snapshot.mails[2].slots[2])] = 1
    local step = ns.NextStep(snapshot, "items", run, 10, 0)
    H.eq(step.index, 2, "mail 2")
    H.eq(step.slot, 1, "holds the item mail 1 could not give")
    run.skip[ns.ItemKey(snapshot.mails[2], snapshot.mails[2].slots[1])] = 1
    H.eq(ns.NextStep(snapshot, "items", run, 10, 0).action, "done", "nothing else")
    ns.NextPass(run)
    H.eq(ns.NextStep(snapshot, "items", run, 10, 0).index, 1, "the next pass tries everything again")
end)

--------------------------------------------------------------------------------
-- The answer to a step
--------------------------------------------------------------------------------

local function Last(kind, mail, slot)
    local item = slot and mail.slots[slot]
    return { kind = kind, index = mail.index, slot = slot, money = mail.money, itemID = item and item.itemID,
        count = item and item.count, sender = mail.sender, subject = mail.subject, holding = 3,
        place = mail.place, listed = { count = 1, unread = 0 }, at = 0,
        key = kind == "money" and ns.MoneyKey(mail) or ns.ItemKey(mail, item) }
end

-- The targets an inbox of these mails lists
local function Targets(...)
    return ns.ListTargets(Snapshot({ ... }))
end

-- ns.Outcome with the inbox showing a number of mails that hold something, these at the top
local function Outcome(last, mails, shown, signals)
    local snapshot = Snapshot(mails)
    snapshot.shown, snapshot.full = shown, {}
    for place = 1, shown do snapshot.full[place] = mails[place] or {} end
    return ns.Outcome(last, ns.ListTargets(snapshot), snapshot, signals)
end

H.test("a money take: success when the inbox lists it no more, late when only the game says so", function()
    local mail = Mail(2, { money = 5000 })
    -- (the mail at the index of the take is what the inbox shows there)
    local first = Mail(1, { money = 1 })
    local last = Last("money", mail)
    H.eq(Outcome(last, { first, mail }, 3, {}), "noeffect", "still there")
    H.eq(Outcome(last, { first, mail }, 3, { moneyDelta = 5000 }), "late", "your money rose, the mail still lists it")
    H.eq(Outcome(last, { first, mail }, 3, { success = true }), "late", "MAIL_SUCCESS, the same")
    H.eq(Outcome(last, { first, Mail(2, { money = 0 }) }, 3, {}), "success", "the money is gone")
    H.eq(Outcome(last, { first }, 2, {}), "success", "the mail left")
    H.eq(Outcome(last, { first, Mail(2, { money = 5000, subject = "Other" }) }, 3, {}), "success", "another mail")
    H.eq(Outcome(last, { first, mail }, 3, { failed = true }), "failed", "MAIL_FAILED")
    H.eq(Outcome(last, { first, Mail(2, { money = 0 }) }, 2, { failed = true }), "success", "gone is gone")
    -- an identical mail came with a new list: the target is listed as often as before
    H.eq(Outcome(last, { first, mail }, 4, { success = true }), "success", "more mails shown")
    -- no mail shown while the server holds more: the last one left, or the list is in transit
    local transit = { shown = 0, total = 40, mails = {} }
    H.eq(ns.ListTargets(transit), nil, "nothing can be told")
    H.eq(ns.Outcome(last, nil, transit, {}), "noeffect", "three mails gone at once: in transit")
    H.eq(ns.Outcome(last, nil, transit, { success = true }), "success", "MAIL_SUCCESS")
    last.holding = 1
    H.eq(ns.Outcome(last, nil, transit, {}), "success", "the last mail that held something")
end)

H.test("an earlier take that shows late is not the answer to the current one", function()
    local run = ns.NewRun("items")
    local a, b = Mail(1, { items = { { 1, 2589 } } }), Mail(2, { items = { { 1, 2592 } } })
    local first, second = Last("item", a, 1), Last("item", b, 1)
    ns.RecordOutcome(run, first, "noeffect", false)
    local before = Snapshot({ a, b })
    H.eq(ns.OthersLeft(run, ns.ListTargets(before), second.key), false, "both listed")
    local up = Mail(1, { subject = "Mail 2", items = { { 1, 2592 } } })
    local after = Snapshot({ up })
    local targets = ns.ListTargets(after)
    H.eq(ns.OthersLeft(run, targets, second.key), true, "the first left")
    H.eq(ns.OthersLeft(run, targets, first.key), false, "its own take is not another one")
    H.eq(ns.OthersLeft(run, nil, second.key), false, "a list in transit")
    second.moved = true
    H.eq(ns.Outcome(second, targets, after, { success = true }), "late", "the second is still listed")
end)

H.test("an answer that names another item is not the answer to this take", function()
    local item = Last("item", Mail(1, { items = { { 1, 2589 } } }), 1)
    local money = Last("money", Mail(1, { money = 100 }))
    H.eq(ns.IsAnswerTo(item, 2589), true, "its item")
    H.eq(ns.IsAnswerTo(item, 2592), false, "another item")
    H.eq(ns.IsAnswerTo(item, nil), true, "no item named")
    H.eq(ns.IsAnswerTo(money, nil), true, "money")
    H.eq(ns.IsAnswerTo(money, 0), true, "money, 0")
    H.eq(ns.IsAnswerTo(money, 2589), false, "an item's answer is not the money's")
end)

H.test("an item take: success when the inbox lists one less of it, failed on MAIL_FAILED", function()
    local mail = Mail(1, { items = { { 3, 2589, 20 } } })
    local last = Last("item", mail, 3)
    H.eq(Outcome(last, { mail }, 3, {}), "noeffect", "still there")
    H.eq(Outcome(last, { Mail(1, {}) }, 3, {}), "success", "slot empty")
    H.eq(Outcome(last, { Mail(1, { items = { { 3, 2589, 5 } } }) }, 3, {}), "success", "another stack")
    H.eq(Outcome(last, { mail }, 3, { success = true }), "late", "MAIL_SUCCESS before the inbox shows it")
    H.eq(Outcome(last, { mail }, 3, { failed = true }), "failed", "MAIL_FAILED")
    -- the game lists the attachment for a moment as not readable: that is not taken
    local unread = Mail(1, {})
    unread.itemCount, unread.unread = 1, 1
    H.eq(Outcome(last, { unread }, 3, {}), "noeffect", "not readable is not gone")
    H.eq(Outcome(last, { unread }, 3, { success = true }), "late", "taken, says the game")
    -- another attachment of the same mails becomes readable: nothing left
    last.listed = { count = 1, unread = 1 }
    H.eq(Outcome(last, { mail }, 3, {}), "noeffect", "one more readable is not one less")
    -- two identical mails: one of them left, whichever index it had
    last.listed = { count = 2, unread = 0 }
    H.eq(Outcome(last, { mail, Mail(2, { subject = "Mail 1", items = { { 3, 2589, 20 } } }) }, 3, {}), "noeffect",
        "both listed")
    H.eq(Outcome(last, { mail }, 3, {}), "success", "one listed")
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

H.test("a target that was not taken is passed over for this pass and tried again in the next ones, with a limit",
    function()
    local run = ns.NewRun("gold")
    local stuck = Mail(1, { money = 5000 })
    local snapshot = Snapshot({ stuck, Mail(2, { money = 100 }) })
    ns.RecordOutcome(run, Last("money", stuck), "noeffect", false)
    H.eq(ns.NextStep(snapshot, "gold", run).index, 2, "the next mail first")
    H.eq(ns.Waiting(snapshot, "gold", run).failed, 1, "counted as not taken")
    ns.RecordOutcome(run, Last("money", snapshot.mails[2]), "success", true)
    local alone = Snapshot({ stuck })
    local waits = {}
    while true do
        H.eq(ns.NextStep(alone, "gold", run).action, "done", "nothing else in this pass")
        local wait = ns.RetryWait(run, alone, 10, 0)
        if not wait then break end
        waits[#waits + 1] = wait
        H.eq(#waits <= #ns.RETRY_WAITS, true, "the passes end")
        ns.NextPass(run)
        H.eq(ns.NextStep(alone, "gold", run).index, 1, "tried again")
        ns.RecordOutcome(run, Last("money", stuck), "noeffect", false)
    end
    H.same(waits, ns.RETRY_WAITS, "every wait once")
    -- a take that worked gives what is left its passes again
    ns.RecordOutcome(run, Last("money", Mail(2, { money = 7 })), "success", true)
    H.eq(ns.RetryWait(run, alone, 10, 0), ns.RETRY_WAITS[1], "from the first wait on")
end)

H.test("no next pass when nothing was left, and none for items while the bags are at the limit", function()
    local run = ns.NewRun("items")
    local mail = Mail(1, { items = { { 1, 2589 } } })
    H.eq(ns.RetryWait(run, Snapshot({}), 10, 0), nil, "an empty inbox")
    ns.RecordOutcome(run, Last("item", mail, 1), "failed", false)
    H.eq(ns.RetryWait(run, Snapshot({ mail }), 10, 0), ns.RETRY_WAITS[1], "room for it")
    local wait, atLimit = ns.RetryWait(run, Snapshot({ mail }), 5, 5)
    H.eq(wait, nil, "no free slot: no pass")
    H.eq(atLimit, true, "the limit is why")
    run.kinds = ns.CleanKinds({ other = false })
    H.eq(ns.RetryWait(run, Snapshot({ mail }), 10, 0), nil, "a mail type switched off is not tried again")
end)

H.test("attachments that cannot be read are waited for, never nothing left, and do not end in a loop", function()
    local mail = Mail(1, {})
    mail.itemCount, mail.unread = 2, 2
    local snapshot = Snapshot({ mail })
    local run = ns.NewRun("items")
    H.eq(ns.NextStep(snapshot, "items", run, 10, 0).action, "done", "nothing this pass can take")
    H.eq(ns.Unread(snapshot, "items", run), 2, "two attachments")
    H.eq(ns.Waiting(snapshot, "items", run).unread, 2, "said at the end of the run")
    H.eq(ns.Waiting(snapshot, "items").amount, 2, "the menu counts what the header says")
    H.eq(ns.Waiting(snapshot, "gold").amount, 0, "no gold")
    H.eq(ns.Unread(snapshot, "gold", run), 0, "nothing for a gold run")
    local passes = 0
    while ns.RetryWait(run, snapshot, 10, 0) do
        ns.NextPass(run)
        passes = passes + 1
        H.eq(passes <= #ns.RETRY_WAITS, true, "a limit")
    end
    H.eq(passes, #ns.RETRY_WAITS, "all the passes")
    -- COD mail is not waited for
    local cod = Mail(1, { cod = 500 })
    cod.itemCount, cod.unread = 1, 1
    H.eq(ns.RetryWait(ns.NewRun("items"), Snapshot({ cod }), 10, 0), nil, "COD")
    H.eq(ns.Waiting(Snapshot({ cod }), "items").cod, 1, "counted as COD")
end)

H.test("an attachment without its item yet waits for its name, and is taken as it is in the last pass", function()
    local mail = Mail(1, { items = { { 1, 2589 }, { 2, 2592 } } })
    mail.items[1].itemID, mail.items[2].itemID = nil, nil
    local snapshot = Snapshot({ mail })
    local run = ns.NewRun("items")
    for _ = 1, #ns.RETRY_WAITS do
        H.eq(ns.NextStep(snapshot, "items", run, 10, 0).action, "done", "not yet")
        H.eq(ns.Waiting(snapshot, "items", run).unread, 2, "not readable")
        ns.NextPass(run)
    end
    H.eq(ns.NextStep(snapshot, "items", run, 10, 0).slot, 2, "the last pass takes it")
    ns.RecordOutcome(run, Last("item", mail, 2), "success", false)
    H.eq(ns.NextStep(snapshot, "items", run, 10, 0).action, "item", "the others without waiting again")
end)

H.test("a take that showed late is counted, and no identical mail is passed over in its place", function()
    local run = ns.NewRun("gold")
    -- eight identical AH sale mails share one key
    local function Sale(index) return Mail(index, { subject = "Auction successful: Linen Cloth", money = 5000 }) end
    local last = Last("money", Sale(1))
    last.listed = { count = 3, unread = 0 }
    ns.RecordOutcome(run, last, "noeffect", false)
    H.eq(#ns.CountLate(run, Targets(Sale(1), Sale(2), Sale(3)), nil, 0), 0, "all three listed")
    H.eq(ns.NextStep(Snapshot({ Sale(1), Sale(2), Sale(3) }), "gold", run).index, 2, "the first is passed over")
    local gone = ns.CountLate(run, Targets(Sale(1), Sale(2)), nil, 1)
    H.eq(#gone, 1, "one left the inbox since")
    H.eq(run.gold, 5000, "its gold is counted")
    H.eq(run.mails, 1, "its mail too")
    H.eq(ns.NextStep(Snapshot({ Sale(1), Sale(2) }), "gold", run).index, 1, "none of the two is passed over")
    H.eq(#ns.CountLate(run, Targets(Sale(1), Sale(2)), nil, 0), 0, "counted once")
    -- one of them taken in the usual way is not counted a second time
    local next = Last("money", Sale(1))
    next.listed = { count = 2, unread = 0 }
    ns.RecordOutcome(run, next, "success", true)
    H.eq(#ns.CountLate(run, Targets(Sale(1)), nil, 0), 0, "the take that worked")
    H.eq(run.gold, 10000, "two sales")
    H.eq(#ns.CountLate(run, nil, nil, 0), 0, "a list in transit tells nothing")
end)

H.test("a stuck mail among identical ones: only it is passed over, the ones below it are taken", function()
    local run = ns.NewRun("gold")
    local function Sale(index) return Mail(index, { subject = "Auction successful: Linen Cloth", money = 5000 }) end
    ns.RecordOutcome(run, Last("money", Sale(1)), "noeffect", false)
    local snapshot = Snapshot({ Sale(1), Sale(2), Sale(3) })
    H.eq(ns.NextStep(snapshot, "gold", run).index, 2, "the next identical mail")
    H.same(ns.Waiting(snapshot, "gold", run), { amount = 10000, mails = 2, cod = 0, gm = 0, off = 0, failed = 1, refused = 0, unread = 0,
        needSlot = 0 }, "waiting")
    -- the second identical mail stuck too: both passed over
    ns.RecordOutcome(run, Last("money", Sale(2)), "noeffect", false)
    H.eq(ns.NextStep(snapshot, "gold", run).index, 3, "the third")
    -- an item mail the same way: the stuck stack, then the identical one below it
    local items = ns.NewRun("items")
    local function Won(index) return Mail(index, { subject = "Auction won: Linen Cloth", items = { { 1, 2589, 20 } } }) end
    ns.RecordOutcome(items, Last("item", Won(1), 1), "noeffect", false)
    H.eq(ns.NextStep(Snapshot({ Won(1), Won(2) }), "items", items, 10, 0).index, 2, "the identical won mail")
end)

H.test("a refusal leaves only its own mail, in every pass", function()
    local run = ns.NewRun("items")
    local function Hat(index) return Mail(index, { subject = "Auction expired: Hat", items = { { 1, 10044 } } }) end
    local snapshot = Snapshot({ Hat(1), Hat(2), Hat(3) })
    for pass = 0, 1 do
        for index = 1, 3 do
            H.eq(ns.NextStep(snapshot, "items", run, 10, 0).index, index, "pass " .. pass .. ": the next mail with it")
            ns.RecordOutcome(run, Last("item", Hat(index), 1), "failed", false)
        end
        H.eq(run.items, 0, "nothing counted")
        H.eq(ns.NextStep(snapshot, "items", run, 10, 0).action, "done", "all three tried")
        H.eq(ns.Waiting(snapshot, "items", run).refused, 3, "all three refused")
        H.eq(ns.LeftCounts(snapshot, run)[ns.ItemKey(snapshot.mails[1], snapshot.mails[1].items[1])], 3,
            "all three left")
        ns.NextPass(run)
    end
end)

H.test("why a run left a mail: refused, no effect, not loaded, the bags, another mail type, another collection", function()
    local unread = Mail(5, { kind = "won" })
    unread.itemCount, unread.unread = 3, 3
    local snapshot = Snapshot({
        Mail(1, { kind = "won", items = { { 1, 18154 } } }),
        Mail(2, { kind = "won", money = 500, items = { { 1, 2589 } } }),
        Mail(3, { kind = "won", cod = 100, items = { { 1, 2589 } } }),
        Mail(4, { kind = "other", items = { { 1, 2589 } } }),
        unread, Mail(6, { kind = "won" }), Mail(7, { kind = "won", items = { { 2, 4306 } } })
    })
    local run = ns.NewRun("items")
    run.kinds = ns.CleanKinds({ other = false })
    ns.RecordOutcome(run, Last("item", snapshot.mails[1], 1), "failed", false)
    ns.RecordOutcome(run, Last("item", snapshot.mails[2], 1), "noeffect", false)
    local texts = {}
    for _, entry in ipairs(ns.WhyLeft(snapshot, run, "no room")) do
        texts[#texts + 1] = entry.mail.index .. " " .. entry.why
    end
    H.same(texts, {
        "1 slot 1: the server refused it",
        "2 money: not taken by this kind of collection, slot 1: taking it had no effect",
        "4 mail type switched off",
        "5 3 of 3 items: not loaded by the game yet",
        "7 slot 2: no room"
    }, "the reasons; COD and empty mail have none")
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
    H.same(ns.Waiting(snapshot, "gold"), { amount = 7500, mails = 2, cod = 0, gm = 1, off = 0, failed = 0,
        refused = 0, unread = 0, needSlot = 0 },
        "gold")
    H.same(ns.Waiting(snapshot, "items"), { amount = 1, mails = 1, cod = 1, gm = 1, off = 0, failed = 0,
        refused = 0, unread = 0, needSlot = 1 },
        "items")
end)

--------------------------------------------------------------------------------
-- The type of a mail ("kind" in the code) and the types switched on (FRV-348)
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

H.test("a run takes only from the mail types switched on: the gold of sales, the items of expired auctions", function()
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
    H.same(ns.Waiting(snapshot, "gold", gold), { amount = 5000, mails = 1, cod = 0, gm = 0, off = 3, failed = 0, refused = 0, unread = 0,
        needSlot = 0 }, "gold: the outbid refund, the alt's money and a mail without a kind are off")
    H.eq(ns.NextStep(Snapshot({ snapshot.mails[1], snapshot.mails[5], snapshot.mails[6] }), "gold", gold).action,
        "done", "the sale taken: done")
    local items = ns.NewRun("items")
    items.kinds = Only("expired")
    local step = ns.NextStep(snapshot, "items", items, 10, 0)
    H.eq(step.index, 4, "the expired auction")
    H.same(ns.Waiting(snapshot, "items", items), { amount = 1, mails = 1, cod = 0, gm = 0, off = 2, failed = 0, refused = 0, unread = 0,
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
        failed = 0, refused = 0, unread = 0, needSlot = 0 }, "waiting")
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
        "Collected 3 items from 2 mails. 1 item could not be taken: taking had no effect.", "no effect")
    H.eq(Line({ mode = "items", items = 3, mails = 2, startMails = 2, left = { failed = 3, refused = 2, unread = 1 } }),
        "Collected 3 items from 2 mails. 2 items could not be taken: the server refused (for example a unique item you "
        .. "already carry). 1 item could not be taken: taking had no effect. 1 item could not be taken: the game has not "
        .. "loaded what is in the mail yet.", "how many and why")
    H.eq(Line({ mode = "items", items = 0, mails = 0, left = { unread = 4 } }), "Nothing collected. 4 items could not be "
        .. "taken: the game has not loaded what is in the mail yet.", "never nothing to collect")
    H.eq(Line({ mode = "items", items = 5, mails = 5, startMails = 9, reason = "you stopped it",
        left = { amount = 4, mails = 3 } }),
        "Collected 5 items from 5 of 9 mails, stopped: you stopped it, 4 items in 3 mails are left.", "stopped with items left")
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
        "Collected 1s from 1 mail. The money of 1 mail could not be taken: taking had no effect.", "money not taken")
    H.eq(Line({ mode = "gold", gold = 100, mails = 1, startMails = 2, left = { failed = 1, refused = 1 } }),
        "Collected 1s from 1 mail. The money of 1 mail could not be taken: the server refused.", "money refused")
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

H.test("the chat line names the mails of mail types switched off", function()
    H.eq(Line({ mode = "gold", gold = 50000, mails = 3, startMails = 3, left = { off = 5 } }),
        "Collected 5g from 3 mails, 5 mails of mail types you switched off left.", "five")
    H.eq(Line({ mode = "items", items = 0, mails = 0, startMails = 0, left = { off = 1, cod = 1 } }),
        "Nothing to collect, 1 COD mail skipped, 1 mail of a mail type you switched off left.", "one, with COD")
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

--------------------------------------------------------------------------------
-- Collect gold and items (FRV-351)
--------------------------------------------------------------------------------

-- Run the steps of a mode on a snapshot, taking what each step names (an item takes a free slot): the steps as
-- "m<index>" and "i<index>:<slot>", then the last action ("done" or "bags")
local function Steps(snapshot, mode, run, free, keep)
    local steps = {}
    for _ = 1, 50 do
        local step = ns.NextStep(snapshot, mode, run, free, keep)
        if step.action == "money" then
            steps[#steps + 1] = "m" .. step.index
            step.mail.money = 0
        elseif step.action == "item" then
            steps[#steps + 1] = "i" .. step.index .. ":" .. step.slot
            for i, item in ipairs(step.mail.items) do
                if item == step.item then table.remove(step.mail.items, i) break end
            end
            step.mail.slots[step.slot] = nil
            step.mail.itemCount = #step.mail.items
            free = free and free - 1
        else
            steps[#steps + 1] = step.action
            return table.concat(steps, " ")
        end
    end
    error("the steps never end")
end

-- An inbox for Collect gold and items: gold and two items, a COD mail, an item, a GM's gold, gold alone
local function BothInbox()
    return Snapshot({
        Mail(1, { money = 100, items = { { 1, 2589 }, { 5, 2592 } } }),
        Mail(2, { cod = 500, items = { { 1, 4306 } } }),
        Mail(3, { items = { { 3, 4338 } } }),
        Mail(4, { money = 777, gm = true }),
        Mail(5, { money = 200 })
    })
end

H.test("Collect gold and items: per mail its money first, then its items from slot 16 down, from the top down", function()
    H.eq(Steps(BothInbox(), "all", ns.NewRun("all"), 10, 0), "m1 i1:5 i1:1 i3:3 m5 done", "the steps")
    -- the modes of 1.0 are as they were
    H.eq(Steps(BothInbox(), "gold", ns.NewRun("gold")), "m1 m5 done", "gold")
    H.eq(Steps(BothInbox(), "items", ns.NewRun("items"), 10, 0), "i1:5 i1:1 i3:3 done", "items")
end)

H.test("Collect gold and items at the free slots limit: the money of the mails below is still taken, then it stops", function()
    H.eq(Steps(BothInbox(), "all", ns.NewRun("all"), 5, 4), "m1 i1:5 m5 bags", "keep 4 with 5 free")
    H.eq(Steps(BothInbox(), "all", ns.NewRun("all"), 0, 0), "m1 m5 bags", "full bags: all the gold")
    -- gold alone needs no slot: full bags end the run as done
    H.eq(Steps(Snapshot({ Mail(1, { money = 100 }), Mail(2, { money = 300 }) }), "all", ns.NewRun("all"), 0, 0),
        "m1 m2 done", "only gold")
end)

H.test("Collect gold and items takes only from the mail types switched on", function()
    local snapshot = Snapshot({
        Mail(1, { kind = "sold", money = 5000 }),
        Mail(2, { kind = "expired", items = { { 1, 2592 } } }),
        Mail(3, { kind = "other", money = 300, items = { { 2, 4306 } } })
    })
    local run = ns.NewRun("all")
    run.kinds = ns.CleanKinds({ sold = false })
    H.same(ns.Waiting(snapshot, "all", run), { amount = 0, mails = 2, cod = 0, gm = 0, off = 1, failed = 0,
        refused = 0, unread = 0, needSlot = 2,
        gold = 300, items = 2, itemMails = 2, failedMoney = 0, failedItems = 0,
        refusedMoney = 0, refusedItems = 0 }, "what waits")
    H.eq(Steps(snapshot, "all", run, 10, 0), "i2:1 m3 i3:2 done", "the steps")
end)

H.test("what waits for Collect gold and items: the gold, the items and their mails, COD and GM apart, what was skipped",
    function()
    local snapshot = BothInbox()
    H.same(ns.Waiting(snapshot, "all"), { amount = 0, mails = 3, cod = 1, gm = 1, off = 0, failed = 0,
        refused = 0, unread = 0, needSlot = 3,
        gold = 300, items = 3, itemMails = 2, failedMoney = 0, failedItems = 0,
        refusedMoney = 0, refusedItems = 0 }, "all of it")
    local run = ns.NewRun("all")
    run.skip[ns.MoneyKey(snapshot.mails[5])] = 1
    local refused = ns.ItemKey(snapshot.mails[1], snapshot.mails[1].slots[5])
    run.skip[refused], run.why[refused] = 1, "failed"
    H.same(ns.Waiting(snapshot, "all", run, nil, { [2589] = 5 }), { amount = 0, mails = 2, cod = 1, gm = 1, off = 0,
        failed = 0, refused = 0, unread = 0, needSlot = 1, gold = 100, items = 2, itemMails = 2,
        failedMoney = 1, failedItems = 1, refusedMoney = 0, refusedItems = 1 },
        "a skipped money and a failed item; one item fits a stack")
end)

H.test("the chat lines of Collect gold and items and of Collect selected", function()
    H.eq(Line({ mode = "all", gold = 123456, items = 18, mails = 9, startMails = 9 }),
        "Collected 12g 34s 56c and 18 items from 9 mails.", "the ticket's line")
    H.eq(Line({ mode = "all", gold = 123456, items = 18, mails = 9, startMails = 12, reason = "bags", free = 4, keep = 4,
        left = { items = 9, itemMails = 3, mails = 3, needSlot = 9 } }),
        "Collected 12g 34s 56c and 18 items from 9 mails, stopped with 4 bag slots free: 9 items in 3 mails are left.",
        "at the limit")
    H.eq(Line({ mode = "all", gold = 50000, items = 0, mails = 2, startMails = 2 }), "Collected 5g from 2 mails.",
        "only gold")
    H.eq(Line({ mode = "all", gold = 0, items = 4, stacked = 1, mails = 2, startMails = 2, left = { cod = 1 } }),
        "Collected 4 items (1 into stacks you carry) from 2 mails, 1 COD mail skipped.", "only items")
    H.eq(Line({ mode = "all", gold = 100, items = 3, mails = 2, startMails = 3,
        left = { failedMoney = 1, failedItems = 2, refusedItems = 1 } }),
        "Collected 1s and 3 items from 2 mails. The money of 1 mail could not be taken: taking had no effect. 1 item could "
        .. "not be taken: the server refused (for example a unique item you already carry). 1 item could not be taken: "
        .. "taking had no effect.", "what could not be taken")
    H.eq(Line({ mode = "selected", gold = 30000, items = 6, mails = 4, startMails = 4 }),
        "Collected 3g and 6 items from 4 selected mails.", "selected")
    H.eq(Line({ mode = "selected", gold = 30000, items = 6, mails = 2, startMails = 4, reason = "you stopped it" }),
        "Collected 3g and 6 items from 2 of 4 selected mails, stopped: you stopped it.", "selected, stopped")
    H.eq(Line({ mode = "selected", gold = 0, items = 1, mails = 1, startMails = 2, reason = "bags", free = 0, keep = 0,
        left = { items = 2, itemMails = 1 } }),
        "Collected 1 item from 1 selected mail, stopped, your bags are full: 2 items in 1 selected mail are left.",
        "selected, full bags")
end)

--------------------------------------------------------------------------------
-- The selection (FRV-352)
--------------------------------------------------------------------------------

-- A mail with what the selection reads: days left and the first item's link (the lowest slot)
local function Selectable(index, fields)
    local mail = Mail(index, fields)
    mail.daysLeft = fields.days or 29.5
    local first = mail.items[#mail.items]
    mail.firstLink = first and ("item:" .. first.itemID) or nil
    mail.firstQuantity = first and first.count or nil
    return mail
end

-- The index of each entry's mail, in the order of the selection
local function Matched(selection, mails)
    local indexOf = {}
    for mail, entry in pairs(ns.MatchSelection(selection, mails)) do indexOf[entry] = mail.index end
    local out = {}
    for i, entry in ipairs(selection) do out[i] = indexOf[entry] or "none" end
    return out
end

H.test("a mail can be selected unless it is COD, from a GM, unreadable or empty", function()
    H.eq(ns.SelectBlock(Selectable(1, { money = 100 })), nil, "gold")
    H.eq(ns.SelectBlock(Selectable(1, { items = { { 1, 2589 } } })), nil, "an item")
    H.eq(ns.SelectBlock(Selectable(1, { cod = 500, items = { { 1, 2589 } } })), "cod", "COD")
    H.eq(ns.SelectBlock(Selectable(1, { gm = true, money = 100 })), "gm", "GM")
    H.eq(ns.SelectBlock(Selectable(1, { unsafe = true, money = 100 })), "unread", "secret")
    local noDays = Selectable(1, { money = 100 })
    noDays.daysLeft = nil
    H.eq(ns.SelectBlock(noDays), "unread", "no days left")
    H.eq(ns.SelectBlock(Selectable(1, {})), "empty", "a letter")
end)

H.test("the identity is the header: a selection follows its mail when mails above it leave and the page turns", function()
    local mails = {
        Selectable(1, { subject = "A", money = 100 }),
        Selectable(2, { subject = "B", items = { { 1, 2589, 20 } } }),
        Selectable(3, { subject = "C", money = 300, items = { { 2, 4306 }, { 4, 4338 } } })
    }
    H.same(ns.Identity(mails[3]), { sender = "Auction House", subject = "C", money = 300, cod = 0, itemCount = 2,
        firstLink = "item:4306", firstQuantity = 1, daysLeft = 29.5, place = 3 }, "the identity")
    local selection = { ns.Identity(mails[2]), ns.Identity(mails[3]) }
    H.same(Matched(selection, mails), { 2, 3 }, "matched")
    -- A was taken by hand: B and C move up
    local after = { mails[2], mails[3] }
    mails[2].index, mails[3].index = 1, 2
    mails[2].place, mails[3].place = 1, 2
    H.same(Matched(selection, after), { 1, 2 }, "the same mails at their new indexes")
    -- the index only breaks a tie: a page turn shows other rows, the same list
    ns.PruneSelection(selection, after)
    H.eq(#selection, 2, "both stay")
    H.eq(after[1].selected, selection[1], "the mail is marked with its entry")
end)

H.test("a mail whose identity matches no mail drops out: taken, changed, emptied, or its days left too far off", function()
    local a = Selectable(1, { subject = "A", money = 100 })
    local b = Selectable(2, { subject = "B", money = 200, items = { { 1, 2589 } } })
    local c = Selectable(3, { subject = "C", items = { { 1, 4306 } } })
    local d = Selectable(4, { subject = "D", money = 400 })
    local selection = { ns.Identity(a), ns.Identity(b), ns.Identity(c), ns.Identity(d) }
    -- A left the inbox, B's gold was taken by hand, C was emptied (a letter stays), D's days left moved 11 minutes
    b.money = 0
    c.items, c.slots, c.itemCount, c.firstLink = {}, {}, 0, nil
    d.daysLeft = 29.5 - 660 / 86400
    ns.PruneSelection(selection, { b, c, d })
    H.eq(#selection, 0, "all four drop out")
    -- days left that moved 9 minutes (the next inbox list): still that mail, and the entry takes the new value
    local e = Selectable(1, { subject = "E", money = 500 })
    selection = { ns.Identity(e) }
    e.daysLeft = 29.5 - 540 / 86400
    ns.PruneSelection(selection, { e })
    H.eq(#selection, 1, "it stays")
    H.eq(selection[1].daysLeft, e.daysLeft, "with the new days left")
end)

H.test("two identical mails: the entry takes the one whose days left are nearest, never both", function()
    local early = Selectable(1, { subject = "Auction won: Linen Cloth", items = { { 1, 2589, 20 } }, days = 29.90 })
    local late = Selectable(2, { subject = "Auction won: Linen Cloth", items = { { 1, 2589, 20 } }, days = 29.902 })
    local selection = { ns.Identity(late) }
    H.same(Matched(selection, { early, late }), { 2 }, "the later one")
    selection = { ns.Identity(late), ns.Identity(early) }
    H.same(Matched(selection, { early, late }), { 2, 1 }, "both, each its own")
    -- mails identical down to days left within the drift cannot be told apart: either is that mail
    selection = { ns.Identity(late) }
    H.same(Matched(selection, { early }), { 1 }, "within the drift an identical mail is the same mail")
    selection = { ns.Identity(Selectable(9, { subject = "Auction won: Linen Cloth", items = { { 1, 2589, 20 } },
        days = 29.0 })) }
    H.same(Matched(selection, { early }), { "none" }, "a day apart: not that mail")
end)

-- A take of this entry's mail that worked: whether the entry stays. mails: the inbox after it; last: { kind, place,
-- holding = the mails that held something before it }
local function Follow(selection, entry, mails, last)
    last.entry = entry
    last.empties = (entry.money > 0 and 1 or 0) + entry.itemCount == 1
    return ns.FollowSelected(selection, last, Snapshot(mails))
end

H.test("after a take of a selected run the entry follows its mail, and leaves once it is empty or gone", function()
    local above = Selectable(1, { subject = "Above", money = 5 })
    local mail = Selectable(2, { money = 300, items = { { 3, 4306 }, { 1, 2589 } } })
    local selection = { ns.Identity(mail) }
    local entry = selection[1]
    -- the money: the mail now holds its two items
    mail.money = 0
    H.eq(Follow(selection, entry, { above, mail }, { kind = "money", place = 2, holding = 2 }), true,
        "follows the money take")
    H.eq(entry.money, 0, "without the money")
    -- an item, while the mail above it was emptied by hand: one item less, one place up
    mail.items, mail.itemCount = { mail.items[2] }, 1
    H.eq(Follow(selection, entry, { mail }, { kind = "item", place = 2, holding = 2 }), true, "one up")
    H.eq(entry.itemCount, 1, "one item")
    H.eq(entry.place, 1, "its new place")
    -- the last item: the mail is empty, and the identical mail that moved up is not taken for it
    local twin = Selectable(1, { items = { { 1, 2589 } } })
    H.eq(Follow(selection, entry, { twin }, { kind = "item", place = 1, holding = 2 }), false, "gone")
    H.eq(#selection, 0, "left the selection")
    -- emptied but kept (a letter): it leaves the selection too
    local letter = Selectable(1, { money = 100 })
    selection = { ns.Identity(letter) }
    letter.money = 0
    H.eq(Follow(selection, selection[1], { letter }, { kind = "money", place = 1, holding = 1 }), false, "empty")
    H.eq(#selection, 0, "left the selection")
end)

H.test("an empty row has no place: it stays or leaves, the places of the mails do not move", function()
    local a, b = Selectable(1, { money = 5 }), Selectable(3, { items = { { 1, 2589 } } })
    local empty = Selectable(2, {})
    local snapshot = Snapshot({ a, empty, b })
    H.eq(#snapshot.full, 2, "two mails hold something")
    H.eq(b.place, 2, "with the empty row above")
    H.eq(Snapshot({ a, b }).full[2], b, "without it")
    H.eq(Snapshot({ a, Selectable(2, { unsafe = true }), b }).full[3], b, "a mail that cannot be read has one")
    -- the row of a mail emptied before leaves: not the answer to the open take of another mail
    local last = Last("item", b, 1)
    last.entry, last.empties, last.holding = ns.Identity(b), true, 2
    snapshot = Snapshot({ a, b })
    H.eq(ns.Outcome(last, ns.ListTargets(snapshot), snapshot, { failed = true }), "failed", "refused stays refused")
    H.eq(ns.Outcome(last, ns.ListTargets(snapshot), snapshot, {}), "noeffect", "no answer stays none")
    snapshot = Snapshot({ a, Selectable(2, {}) })
    H.eq(ns.Outcome(last, ns.ListTargets(snapshot), snapshot, {}), "success", "its own mail emptied, the row still there")
end)

H.test("Collect selected takes only the selected mails, everything in them, whatever their kind", function()
    local snapshot = Snapshot({
        Selectable(1, { kind = "sold", money = 5000 }),
        Selectable(2, { kind = "expired", money = 50, items = { { 1, 2592 }, { 4, 2589 } } }),
        Selectable(3, { kind = "other", money = 300, items = { { 2, 4306 } } })
    })
    local selection = { ns.Identity(snapshot.mails[2]), ns.Identity(snapshot.mails[3]) }
    ns.PruneSelection(selection, snapshot.mails)
    local run = ns.NewRun("selected")
    run.kinds = ns.CleanKinds({ expired = false, other = false })
    H.same(ns.Waiting(snapshot, "selected", run), { amount = 0, mails = 2, cod = 0, gm = 0, off = 0, failed = 0,
        refused = 0, unread = 0, needSlot = 3, gold = 350, items = 3, itemMails = 2, failedMoney = 0, failedItems = 0,
        refusedMoney = 0, refusedItems = 0 }, "what waits")
    H.eq(Steps(snapshot, "selected", run, 10, 0), "m2 i2:4 i2:1 m3 i3:2 done", "the kinds off do not count")
    -- nothing selected: nothing to take
    H.eq(Steps(Snapshot({ Selectable(1, { money = 100 }) }), "selected", ns.NewRun("selected"), 10, 0), "done",
        "no mail selected")
end)

H.test("a tie of days left: the entry stays on the mail it was, the lower of two twins too (review round 1)", function()
    local function Twin(index, count)
        return Selectable(index, { subject = "Auction won: Linen Cloth", items = { { 1, 2589, count } }, days = 29.9 })
    end
    -- ticking the lower of two mails identical down to their days left selects that one, not the one above
    local mails = { Twin(1, 20), Twin(2, 20) }
    local selection = { ns.Identity(mails[2]) }
    H.same(Matched(selection, mails), { 2 }, "the lower twin")
    ns.PruneSelection(selection, mails)
    H.eq(selection[1].place, 2, "the entry keeps its place")
    H.same(Matched(selection, { Twin(1, 20), Twin(2, 20) }), { 2 }, "and stays on it at the next read")
    -- the first item's count is part of the identity: a stack of 20 is not the mail with a stack of 5
    selection = { ns.Identity(Twin(2, 5)) }
    H.same(Matched(selection, { Twin(1, 20), Twin(2, 5) }), { 2 }, "the first item's count tells them apart")
    H.same(Matched(selection, { Twin(1, 20) }), { "none" }, "and the other one is not it")
end)

H.test("a selected run never moves over to an unselected twin above it once their contents meet (review round 1)",
    function()
        local function Won(index, slots)
            local items = {}
            for slot = 1, slots do items[#items + 1] = { slot, 2589, 5 } end
            return Selectable(index, { subject = "Auction won: Linen Cloth", items = items, days = 29.9 })
        end
        -- Q (5 stacks, not selected) above P (6 stacks, selected); one item take from P leaves it like Q
        local snapshot = Snapshot({ Won(1, 5), Won(2, 6) })
        local selection = { ns.Identity(snapshot.mails[2]) }
        ns.PruneSelection(selection, snapshot.mails)
        local entry = selection[1]
        local after = Snapshot({ Won(1, 5), Won(2, 5) })
        H.eq(Follow(selection, entry, after.mails, { kind = "item", place = 2, holding = 2 }), true, "followed")
        ns.PruneSelection(selection, after.mails)
        H.eq(after.mails[2].selected, entry, "the entry stays on P")
        H.eq(after.mails[1].selected, nil, "Q stays unselected")
        local run = ns.NewRun("selected")
        local step = ns.NextStep(after, "selected", run, 10, 0)
        H.eq(step.index, 2, "the next take is from P")
    end)

H.test("a run's emptied mail leaves the inbox: the entries below it move up one and stay off the unselected twin "
    .. "(FRV-363)", function()
    local function Won(index)
        return Selectable(index, { subject = "Auction won: Linen Cloth", items = { { 1, 2589, 20 } }, days = 29.9 })
    end
    -- X (money only, selected) above T1 (selected) and T2 (not selected, identical to T1 down to its days left)
    local x = Selectable(1, { subject = "Gold", money = 500 })
    local before = Snapshot({ x, Won(2), Won(3) })
    local selection = { ns.Identity(before.mails[1]), ns.Identity(before.mails[2]) }
    ns.PruneSelection(selection, before.mails)
    local xEntry, t1Entry = selection[1], selection[2]
    H.eq(t1Entry.place, 2, "T1's entry at 2")
    -- X's money taken: the server removed X, so T1 and T2 moved up one
    local after = Snapshot({ Won(1), Won(2) })
    H.eq(Follow(selection, xEntry, after.mails, { kind = "money", place = 1, holding = 3 }), false,
        "X left the selection")
    H.eq(t1Entry.place, 1, "T1's entry moved up with its mail")
    ns.PruneSelection(selection, after.mails)
    H.eq(after.mails[1].selected, t1Entry, "the entry stays on T1")
    H.eq(after.mails[2].selected, nil, "T2 stays unselected")
    H.eq(ns.NextStep(after, "selected", ns.NewRun("selected"), 10, 0).index, 1, "the next take is from T1")
    -- the taken mail still at its place (another mail was emptied by hand below it): nothing moves
    local y = Selectable(1, { subject = "Gold", money = 500, items = { { 1, 2589 } } })
    local z = Selectable(3, { subject = "Z", money = 100 })
    selection = { ns.Identity(y), ns.Identity(z) }
    y.money = 0
    H.eq(Follow(selection, selection[1], { y, z }, { kind = "money", place = 1, holding = 3 }), true, "the mail stayed")
    H.eq(selection[2].place, 3, "the entry below kept its place")
end)

H.test("Collect selected: while a take's effect is open only that one is tried, then it is given up for the others",
    function()
    local function Won(index)
        return Selectable(index, { subject = "Auction won: Linen Cloth", items = { { 1, 2589, 20 } }, days = 29.9 })
    end
    -- (the first is no twin of the third: another stack)
    local snapshot = Snapshot({ Selectable(1, { subject = "Auction won: Linen Cloth", items = { { 1, 2589, 10 } }, days = 29.9 }),
        Won(2), Won(3), Selectable(4, { subject = "Gold", money = 500 }) })
    local selection = { ns.Identity(snapshot.mails[1]), ns.Identity(snapshot.mails[3]), ns.Identity(snapshot.mails[4]) }
    ns.PruneSelection(selection, snapshot.mails)
    local run = ns.NewRun("selected")
    local function Answer(outcome)
        local step = ns.NextStep(snapshot, "selected", run, 10, 0)
        local last = Last(step.action, step.mail, step.slot)
        last.entry, last.listed = step.mail.selected, { count = 3, unread = 0 }
        ns.RecordOutcome(run, last, outcome, false)
        return step.index
    end
    H.eq(Answer("failed"), 1, "the first, refused")
    H.eq(Answer("noeffect"), 3, "a refusal does not hold the others back")
    for pass = 1, #ns.RETRY_WAITS do
        H.eq(ns.NextStep(snapshot, "selected", run, 10, 0).action, "done", "nothing else meanwhile")
        H.eq(ns.RetryWait(run, snapshot, 10, 0), ns.RETRY_WAITS[pass], "the next pass")
        ns.NextPass(run)
        H.eq(Answer("noeffect"), 3, "only the open one")
    end
    H.eq(Answer("failed"), 1, "given up: now the first again")
    H.eq(ns.NextStep(snapshot, "selected", run, 10, 0).index, 4, "and the others")
    snapshot.mails[4].money = 0
    local passes = 0
    while ns.RetryWait(run, snapshot, 10, 0) do
        ns.NextPass(run)
        passes = passes + 1
        H.eq(Answer("failed"), 1, "never the one given up")
        H.eq(passes <= #ns.RETRY_WAITS, true, "a limit")
    end
    H.eq(ns.Waiting(snapshot, "selected", run).failedItems, 2, "both are left")
    H.eq(ns.Waiting(snapshot, "selected", run).refusedItems, 1, "one of them refused")
end)

H.test("a list in transit: no mail shown while the server holds some", function()
    H.eq(ns.InTransit(Snapshot({}, 30)), true, "in transit")
    H.eq(ns.InTransit(Snapshot({}, 0)), false, "an empty mailbox")
    H.eq(ns.InTransit(Snapshot({ Selectable(1, { money = 1 }) }, 30)), false, "a list shown")
end)

--------------------------------------------------------------------------------
-- Clamps, normal bags and row colors (1.3)
--------------------------------------------------------------------------------

H.test("a number outside a range becomes the nearest end", function()
    H.eq(ns.ClampNumber(0, 1, 29), 1, "0 -> 1")
    H.eq(ns.ClampNumber(30, 1, 29), 29, "30 -> 29")
    H.eq(ns.ClampNumber("0", 1, 29), 1, "typed 0")
    H.eq(ns.ClampNumber("30", 1, 29), 29, "typed 30")
    H.eq(ns.ClampNumber("-4", 1, 20), 1, "typed -4")
    H.eq(ns.ClampNumber(" 7 ", 1, 20), 7, "typed 7 with spaces")
    H.eq(ns.ClampNumber(1, 1, 20), 1, "the lowest")
    H.eq(ns.ClampNumber(20, 1, 20), 20, "the highest")
    H.eq(ns.ClampNumber(21, 1, 20), 20, "21 -> 20")
    for _, value in ipairs({ "", "abc", "3.5", 3.5, 0 / 0, true }) do
        H.eq(ns.ClampNumber(value, 1, 20), nil, "no whole number: " .. tostring(value))
    end
    H.eq(ns.ClampNumber(nil, 1, 20), nil, "nil")
end)

H.test("only a bag that holds any item is a normal bag", function()
    H.eq(ns.IsNormalBag(0), true, "the backpack (no item), or an unknown bag of family 0")
    H.eq(ns.IsNormalBag(0, 1, 0), true, "a normal bag")
    H.eq(ns.IsNormalBag(0, 1, 11), false, "a reagent bag with the family of a normal one")
    H.eq(ns.IsNormalBag(0, 11, 2), false, "a quiver with the family of a normal bag")
    H.eq(ns.IsNormalBag(1, 11, 2), false, "a quiver")
    H.eq(ns.IsNormalBag(2, 11, 3), false, "an ammo pouch")
    H.eq(ns.IsNormalBag(4, 1, 1), false, "a soul bag")
    H.eq(ns.IsNormalBag(32, 1, 2), false, "a herb bag")
    H.eq(ns.IsNormalBag(2048, 1, 0), false, "a special family on a container")
    H.eq(ns.IsNormalBag(nil), false, "no bag in the slot, or a hidden family")
end)

H.test("a mail's color band by its days left and the warning threshold", function()
    H.eq(ns.ExpiryBand(29.5, 3), "green", "new")
    H.eq(ns.ExpiryBand(3, 3), "green", "the threshold itself")
    H.eq(ns.ExpiryBand(2.99, 3), "orange", "just under it")
    H.eq(ns.ExpiryBand(1, 3), "orange", "one day")
    H.eq(ns.ExpiryBand(0.99, 3), "red", "less than one day")
    H.eq(ns.ExpiryBand(0, 3), "red", "none")
    H.eq(ns.ExpiryBand(1, 1), "green", "a threshold of 1 day: no orange")
    H.eq(ns.ExpiryBand(28.9, 29), "orange", "a threshold of 29 days")
    H.eq(ns.ExpiryBand(nil, 3), nil, "unknown")
    local settings = { rowColors = true, rowColorsExpiring = false, expireDays = 3 }
    H.eq(ns.RowBand(10, settings), "green", "every mail")
    settings.rowColorsExpiring = true
    H.eq(ns.RowBand(10, settings), nil, "only expiring ones: no green")
    H.eq(ns.RowBand(2, settings), "orange", "orange stays")
    H.eq(ns.RowBand(0.5, settings), "red", "red stays")
    settings.rowColors = false
    H.eq(ns.RowBand(0.5, settings), nil, "off")
end)

--------------------------------------------------------------------------------
-- A new inbox list while a run goes (FRV-995)
--------------------------------------------------------------------------------

-- A reading of mails given as { subject, money, items = { itemID, ... } (from slot 1), days = seconds before 29 days }
local function Reading(list, total)
    local mails = {}
    for i, fields in ipairs(list) do
        local items = {}
        for slot, itemID in ipairs(fields.items or {}) do items[slot] = { slot, itemID } end
        mails[i] = Mail(i, { subject = fields[1], money = fields[2], items = items })
        mails[i].daysLeft = 29 - (fields.days or 0) / 86400
        mails[i].firstLink = items[1] and "item:" .. fields.items[1] or nil
    end
    return Snapshot(mails, total)
end

-- A run with an open take: the item at a slot (money without one) of a reading's mail
local function OpenTake(reading, index, slot)
    local run, mail = ns.NewRun("all"), reading.mails[index]
    local item = slot and mail.slots[slot]
    run.last = { kind = item and "item" or "money", index = index, slot = slot, place = mail.place, holding = #reading.full,
        key = item and ns.ItemKey(mail, item) or ns.MoneyKey(mail), money = mail.money, itemID = item and item.itemID,
        count = item and item.count, sender = mail.sender, subject = mail.subject,
        empties = (mail.money > 0 and 1 or 0) + mail.itemCount == 1 }
    run.last.listed = ns.Listed(ns.ListTargets(reading), run.last)
    run.fullBefore = #reading.full
    return run
end

local A, B, C = { "A", 100 }, { "B", 100 }, { "C", 100 }

H.test("a reading without new mail is no new list: nothing changed, a mail emptied, one taken by hand", function()
    local before = Reading({ A, B, C }, 5)
    for name, now in pairs({ same = Reading({ A, B, C }, 5), emptied = Reading({ B, C }, 4),
        row = Reading({ { "A", 0 }, B, C }, 5), more = Reading({ A, B, C }, 6) }) do
        local run = OpenTake(before, 1)
        H.eq(ns.NewList(run, before, now, nil, true), nil, name)
        H.eq(run.last.place, 1, name .. ": place")
        H.eq(run.last.holding, 3, name .. ": holding")
    end
end)

H.test("a new list above or below: the places, the mails that hold something and the listed targets move over", function()
    -- B's money taken, two new mails (one with nothing in it), one of them B's twin
    local before = Reading({ A, B, C }, 5)
    for name, case in pairs({ below = { list = { A, C, { "B", 100, days = 9 }, { "Letter", 0 } }, place = 2 },
        above = { list = { { "B", 100, days = -9 }, { "Letter", 0 }, A, C }, place = 3 } }) do
        local run = OpenTake(before, 2)
        run.gave = { { place = 1, group = "a" } }
        local now = Reading(case.list, 4)
        local new = ns.NewList(run, before, now, nil, true)
        H.eq(#new.fresh, 2, name .. ": the new mails")
        H.eq(new.unclear, nil, name .. ": clear")
        H.eq(run.last.place, case.place, name .. ": the take's place")
        H.eq(run.gave[1].place, case.place - 1, name .. ": the place of a mail that gave")
        H.eq(run.last.holding, 4, name .. ": holding")
        H.eq(run.fullBefore, 4, name .. ": before the emptied one")
        H.eq(run.last.listed.count, 2, name .. ": the twin is listed too")
        H.eq(ns.Outcome(run.last, ns.ListTargets(now), now, {}), "success", name .. ": the take worked")
    end
end)

H.test("exactly one new mail while the taken one leaves: as many shown as before, one less on the server", function()
    local before = Reading({ A, A, A }, 4)
    local now = Reading({ A, A, A }, 3)
    local run = OpenTake(before, 1)
    local new = ns.NewList(run, before, now, nil, true)
    H.eq(#new.fresh, 1, "one new mail")
    H.eq(run.last.listed.count, 4, "of four alike")
    H.eq(ns.Outcome(run.last, ns.ListTargets(now), now, { success = true }), "success", "one of them is gone")
    -- the same without a take that worked: nothing is gone
    run = OpenTake(before, 1)
    now = Reading({ A, A, A, A }, 4)
    ns.NewList(run, before, now, nil, false)
    H.eq(ns.Outcome(run.last, ns.ListTargets(now), now, {}), "noeffect", "no effect")
end)

H.test("an earlier take without effect: its mail may be gone in the new list, and is still counted as late", function()
    local before = Reading({ { "Hat", 0, items = { 7 } }, { "Hat", 0, items = { 7 } }, C }, 4)
    local run = OpenTake(before, 1, 1)
    ns.RecordOutcome(run, run.last, "noeffect")
    run.last = nil
    local now = Reading({ { "Hat", 0, items = { 7 }, days = -60 }, { "Hat", 0, items = { 7 } }, C }, 3)
    local new = ns.NewList(run, before, now, nil, false)
    H.eq(#new.fresh, 1, "one new mail")
    H.eq(#ns.CountLate(run, ns.ListTargets(now), now, 1), 1, "counted")
    H.eq(run.items, 1, "one item")
end)

H.test("the selection moves with the list: places and days left, also when only the days left stepped", function()
    local before = Reading({ A, { "A", 100, days = 10 }, C })
    local entry = ns.Identity(before.mails[2])
    local run = ns.NewRun("selected")
    -- 50 s later, a twin of the ticked mail above
    local now = Reading({ { "A", 100, days = 12 }, { "A", 100, days = 50 }, { "A", 100, days = 60 }, { "C", 100, days = 50 } })
    local new = ns.NewList(run, before, now, { entry }, false)
    H.eq(new.unclear, nil, "clear by the days left")
    H.eq(entry.place, 3, "place")
    local selection = { entry }
    H.eq(ns.PruneSelection(selection, now.mails)[now.mails[3]], entry, "still the ticked mail, not the twin with nearer days left")
    now = Reading({ { "A", 100, days = 50 }, { "A", 100, days = 60 }, { "C", 100, days = 50 } })
    entry = ns.Identity(before.mails[2])
    H.eq(ns.NewList(run, before, now, { entry }, false), nil, "no new mail")
    H.eq(entry.place, 2, "the same place")
    H.eq(math.abs(entry.daysLeft - now.mails[2].daysLeft) < 1e-9, true, "the days left of its mail")
end)

H.test("a new list that fits in two ways is unclear, unless none of the mails before is left", function()
    local before = Reading({ A }, 2)
    H.eq(ns.NewList(ns.NewRun("selected"), before, Reading({ A, A }), {}, false).unclear, true, "a twin above or below")
    H.eq(ns.NewList(ns.NewRun("selected"), before, Reading({ A, B }), {}, false).unclear, nil, "another mail")
    local run = OpenTake(before, 1)
    H.eq(ns.NewList(run, before, Reading({ B, C }), {}, true).unclear, nil, "the one before was emptied")
    H.eq(run.last.place, 1, "it had the first place")
end)

H.test("a ticked mail taken by hand while a lookalike comes: the tick does not move to it", function()
    -- the same header but the days left, 14 days apart, and one like it a moment apart
    for name, days in pairs({ long = 14 * 86400, short = 300, newer = -300 }) do
        local before = Reading({ A, B }, 3)
        local entry = ns.Identity(before.mails[1])
        local run, now = ns.NewRun("selected"), Reading({ { "A", 100, days = days }, { "B", 100, days = 60 } })
        local new = ns.NewList(run, before, now, { entry }, false)
        H.eq(new == nil or new.unclear, true, name .. ": the run takes nothing more")
        H.eq(entry.daysLeft, 29, name .. ": the days left stay")
    end
end)

H.test("a name or a link the client tells only in the new list is no other mail", function()
    local before, now = Reading({ { "Hat", 0, items = { 7 } }, B }, 3), Reading({ C, { "Hat", 0, items = { 7 } }, B })
    before.mails[1].firstLink, before.mails[1].sender = nil, nil
    local run = OpenTake(before, 2)
    H.eq(#ns.NewList(run, before, now, nil, false).fresh, 1, "one new mail")
    H.eq(run.last.place, 3, "place")
end)

H.test("a new mail that looks like the ticked one after its take, which the inbox still lists: unclear", function()
    local before = Reading({ { "A", 100, items = { 7 } } }, 2)
    local now = Reading({ { "A", 100, items = { 7 }, days = 30 }, { "A", 0, items = { 7 }, days = 60 } })
    for name, worked in pairs({ confirmed = true, not_yet = false }) do
        H.eq(ns.NewList(OpenTake(before, 1), before, now, {}, worked).unclear, true, name)
    end
end)

H.test("a new list that pushes the lowest mails out: they are no sign of a take, nothing is remembered of them", function()
    local X, D = { "B", 100, days = 7000 }, { "D", 100 }
    -- A's money taken, two new mails, X (it looks like B) and D pushed out
    local before = Reading({ A, B, C, { "E", 100 }, X, D }, 8)
    local now = Reading({ { "New", 100, days = -9 }, { "A", 100, days = -9 }, { "B", 100, days = 60 }, { "C", 100, days = 60 },
        { "E", 100, days = 60 } }, 9)
    local run = OpenTake(before, 1)
    run.gave = { { place = 2, group = "b" }, { place = 5, group = "x" } }
    local kept, gone = ns.Identity(before.mails[3]), ns.Identity(before.mails[5])
    local selection = { kept, gone }
    local new = ns.NewList(run, before, now, selection, true)
    H.eq(#new.fresh, 2, "the new mails")
    H.eq(#new.out, 1, "the mail pushed out that gave nothing yet")
    H.eq(new.unclear, nil, "clear")
    H.eq(new.lost, true, "a selected one is lost")
    H.eq(#selection, 1, "and no longer selected")
    H.eq(selection[1], kept, "the other one stays")
    H.eq(kept.place, 5, "its place")
    H.eq(run.gave[1].place, 4, "the place of a mail that gave")
    H.eq(run.gave[2].place, 7, "that of one pushed out: it comes back below the five shown ones and D's place before it")
    H.eq(run.last.place, 3, "the take's place")
    H.eq(run.last.holding, 6, "holding: six, two came, two went")
    H.eq(ns.Outcome(run.last, ns.ListTargets(now), now, {}), "success", "the target left by the take")
end)

H.test("a mail that a take emptied is not read as pushed out while the server holds no more than before", function()
    -- the lowest mail, two new ones on top; the take open without a word of the game, confirmed, or held as late
    local before = Reading({ A, B, C, { "D", 100 } }, 6)
    local now = Reading({ { "New", 100, days = -9 }, { "New", 100, days = -8 }, { "A", 100, days = 60 }, { "B", 100, days = 60 },
        { "C", 100, days = 60 } }, 7)
    for name, worked in pairs({ open = false, confirmed = true, late = false }) do
        local run, entry = OpenTake(before, 4), ns.Identity(before.mails[4])
        local take = run.last
        take.entry = entry
        if name == "late" then run.hold, run.last = { last = take, why = "late", tries = 1 }, nil end
        local selection = { entry }
        local new = ns.NewList(run, before, now, selection, worked)
        H.eq(#new.fresh, 2, name .. ": two new mails")
        H.eq(#new.out, 0, name .. ": none pushed out")
        H.eq(new.lost, nil, name .. ": none lost")
        H.eq(#selection, 1, name .. ": still selected")
        if name == "late" then
            H.eq(#ns.CountLate(run, ns.ListTargets(now), now, 1), 1, "late: counted")
        else
            H.eq(ns.Outcome(run.last, ns.ListTargets(now), now, { success = worked }), "success", name .. ": it worked")
        end
    end
    -- the server holds one more: the mail was pushed out, unless the game confirmed the take
    now.total = 8
    for name, worked in pairs({ open = false, confirmed = true }) do
        local new = ns.NewList(OpenTake(before, 4), before, now, {}, worked)
        H.eq(#new.out, worked and 0 or 1, name .. ": pushed out")
    end
end)

H.test("a held take the game confirmed is counted when a new list pushes its mail out (FRV-1027)", function()
    -- the lowest mail holds gold and an item: its gold was taken, the inbox still lists it
    local before = Reading({ A, B, C, { "D", 100, items = { 7 } } }, 6)
    local now = Reading({ { "New", 100, days = -9 }, { "New", 100, days = -8 }, { "A", 100, days = 60 }, { "B", 100, days = 60 },
        { "C", 100, days = 60 } }, 8)
    for name, case in pairs({ confirmed = { "late" }, refused_since = { "late", "failed" }, no_word = { "noeffect" },
        tried_again = { "late", open = true } }) do
        local run, entry = OpenTake(before, 4), ns.Identity(before.mails[4])
        run.last.entry = entry
        for _, outcome in ipairs(case) do ns.RecordOutcome(run, run.last, outcome) end
        if not case.open then
            run.last = nil
        else
            -- the next try of the same take is open
            run.last = OpenTake(before, 4).last
            run.last.entry = entry
        end
        local new = ns.NewList(run, before, now, { entry }, false)
        H.eq(new.lost, true, name .. ": the ticked mail is lost")
        local targets = ns.ListTargets(now)
        if case.open then
            H.eq(ns.Outcome(run.last, targets, now, {}), "success", name .. ": it worked")
            ns.RecordOutcome(run, run.last, "success", false)
        end
        ns.CountLate(run, targets, now, 0)
        H.eq(run.gold, name == "no_word" and 0 or 100, name .. ": gold")
        H.eq(run.mails, name == "no_word" and 0 or 1, name .. ": mails")
        H.eq(run.hold, nil, name .. ": nothing is held any more")
    end
end)

H.test("a held take of a mail that gave something before counts that mail once when it is pushed out (FRV-1027)", function()
    local before = Reading({ A, B, C, { "D", 100, items = { 7, 8 } } }, 6)
    local held = Reading({ A, B, C, { "D", 0, items = { 7, 8 } } }, 6)
    local now = Reading({ { "New", 100, days = -9 }, { "New", 100, days = -8 }, { "A", 100, days = 60 }, { "B", 100, days = 60 },
        { "C", 100, days = 60 } }, 8)
    local run, entry = OpenTake(before, 4), ns.Identity(held.mails[4])
    run.last.entry = entry
    ns.RecordOutcome(run, run.last, "success", false)
    run.last = OpenTake(held, 4, 1).last
    run.last.entry = entry
    ns.RecordOutcome(run, run.last, "late")
    run.last = nil
    ns.NewList(run, held, now, { entry }, false)
    local gone = ns.CountLate(run, ns.ListTargets(now), now, 0)
    H.eq(#gone, 1, "the item came")
    H.eq(gone[1].place, 6, "its place moved with the new mails above it")
    H.same({ run.gold, run.items, run.mails }, { 100, 1, 1 }, "gold, items, mails")
end)

H.test("another try is open when a new list pushes out the mail of a take the game confirmed: it counts once (FRV-1027)", function()
    local before = Reading({ A, B, C, { "D", 100, items = { 7 } } }, 6)
    local now = Reading({ { "New", 100, days = -9 }, { "New", 100, days = -8 }, { "A", 100, days = 60 }, { "B", 100, days = 60 },
        { "C", 100, days = 60 } }, 8)
    for _, outcome in ipairs({ "noeffect", "failed", "late", "success" }) do
        local run = OpenTake(before, 4)
        ns.RecordOutcome(run, run.last, "late")
        run.last = OpenTake(before, 4).last
        ns.NewList(run, before, now, nil, false)
        ns.RecordOutcome(run, run.last, outcome, false)
        ns.CountLate(run, ns.ListTargets(now), now, 0)
        ns.CountConfirmed(run, now)
        H.same({ run.gold, run.mails }, { 100, 1 }, outcome)
    end
end)

H.test("Collect selected: a take given up after all its tries counts when the game confirmed it (FRV-1027)", function()
    local hat = { "Hat", 0, items = { 7 } }
    for name, case in pairs({ late = { "late", "late", "late", "late", items = 1 }, refused_since = { "late", "failed", "failed", "failed",
        items = 1 }, no_word = { "noeffect", "noeffect", "noeffect", "noeffect", items = 0 } }) do
        local before = Reading({ hat, A, B })
        local run, entry = OpenTake(before, 1, 1), ns.Identity(before.mails[1])
        for _, outcome in ipairs({ case[1], case[2], case[3], case[4] }) do
            run.last = OpenTake(before, 1, 1).last
            run.last.entry = entry
            ns.RecordOutcome(run, run.last, outcome)
        end
        run.last = nil
        H.eq(run.hold, nil, name .. ": given up")
        H.same({ run.items, run.mails }, { case.items, case.items }, name .. ": items, mails")
        H.eq(ns.Unanswered(run), name == "no_word", name .. ": without a word")
        -- a mail below it that gave something moves up when the mail given up leaves in the end
        run.gave[#run.gave + 1] = { place = 3, group = "other" }
        local after = Reading({ A, B })
        ns.OwnedLeft(run, ns.ListTargets(after), after, { entry })
        ns.CountLate(run, ns.ListTargets(after), after, 0)
        -- (one without a word counts now that it left)
        H.same({ run.items, run.mails }, { 1, 1 }, name .. ": counted once")
        H.eq(ns.Unanswered(run), false, name .. ": answered")
        if case.items == 1 then
            H.same(run.gave, { { place = 2, group = "other" } }, name .. ": the places")
            H.eq(#ns.CountConfirmed(run, after), 1, name .. ": still told at the end (what topped up a stack)")
        end
        local still = Reading({ hat, A, B })
        run.owned[1] = case.items == 1 and OpenTake(still, 1, 1).last or nil
        if run.owned[1] then run.owned[1].counted = true end
        ns.CountConfirmed(run, still)
        H.eq(run.items, 1, name .. ": nor again at the end")
        H.eq(#still.full, 3 - case.items, name .. ": not among the mails left")
    end
end)

H.test("Collect selected: after a give-up the identical mails are left alone, also one not read yet, others are not (FRV-1027)", function()
    local function Won(index, itemID, slot)
        return Selectable(index, { subject = "Auction won: Linen Cloth", items = { { slot or 1, itemID, 20 } }, days = 29.9 })
    end
    for name, case in pairs({ identical = { Won(2, 2589), "done" }, not_read = { Won(2, 2589), "done", unread = true }, another_item = { Won(2, 2592), "item" },
        another_slot = { Won(2, 2589, 2), "item", unread = true } }) do
        local snapshot = Snapshot({ Won(1, 2589), case[1] })
        local selection = { ns.Identity(snapshot.mails[1]), ns.Identity(snapshot.mails[2]) }
        ns.PruneSelection(selection, snapshot.mails)
        if case.unread then snapshot.mails[2].items[1].itemID = nil end
        local run = ns.NewRun("selected")
        run.asTheyAre = true
        for _ = 0, #ns.RETRY_WAITS do
            local step = ns.NextStep(snapshot, "selected", run, 10, 0)
            H.eq(step.index, 1, name .. ": the first")
            local last = Last(step.action, step.mail, step.slot)
            last.entry, last.listed = step.mail.selected, { count = 2, unread = 0 }
            ns.RecordOutcome(run, last, "noeffect", false)
            ns.ClearPass(run)
        end
        H.eq(#run.owned, 1, name .. ": given up")
        H.eq(ns.NextStep(snapshot, "selected", run, 10, 0).action, case[2], name)
    end
end)

H.test("takes left open by a run: a mail like theirs that leaves costs the ticks, what is ticked later stays (FRV-1048)", function()
    local function Hat(index, days) return Selectable(index, { subject = "Hat", money = 100, days = days }) end
    local function Look(...) return Snapshot({ ... }).mails end
    local open, take = {}, { sender = "Auction House", subject = "Hat", at = 100 }
    ns.KeepOpenTakes(open, { { take, { sender = "Auction House", subject = "Left", at = 100, left = true } }, { take } }, Look(Hat(1, 20), Hat(2, 20)))
    H.eq(ns.OpenSeconds(open, 115), 45, "a minute after the call")
    local mails = Look(Hat(1, 20), Hat(2, 20))
    local selection = { ns.Identity(mails[1]) }
    H.same(ns.Lookalikes(selection, mails), { ["Auction House\001Hat"] = true }, "the other one looks like it")
    ns.WatchOpenTakes(open, selection, mails, 115)
    H.eq(#selection, 1, "nothing changed: the tick stays")
    -- another list: the ticks go, the take is still open
    ns.WatchOpenTakes(open, selection, Look(Hat(1, 19.9), Hat(2, 19.9)), 116)
    H.eq(#selection, 0, "the days left stepped")
    H.eq(ns.OpenSeconds(open, 116), 44, "still open")
    -- its mail left: it is answered, a tick made after that is none of its business
    mails = Look(Hat(1, 19.9))
    selection[1] = ns.Identity(mails[1])
    H.same(ns.Lookalikes(selection, mails), {}, "nothing looks like the only one")
    ns.WatchOpenTakes(open, selection, mails, 117)
    H.eq(#selection, 0, "ticked before the mail left")
    H.eq(ns.OpenSeconds(open, 117), nil, "answered")
    -- one that never shows is forgotten after its time
    ns.KeepOpenTakes(open, { { take } }, mails)
    ns.WatchOpenTakes(open, selection, mails, 160)
    H.eq(next(open), nil, "over")
    -- the end of a run: what it took itself answers no earlier take, each target counts once, never more than are listed
    local first, second = {}, {}
    local function Take(entry, at)
        return { sender = "Auction House", subject = "Hat", key = "hat", place = 1, entry = entry, at = at or 200 }
    end
    ns.KeepOpenTakes(open, { { Take(first) }, { Take(first, 205), Take(second) } }, Look(Hat(1, 20), Hat(2, 20), Hat(3, 20), Hat(4, 20)))
    H.eq(open["Auction House\001Hat"].takes, 2, "another try of the first counts once")
    H.eq(ns.OpenSeconds(open, 205), 60, "a minute after the newest try")
    ns.WatchOpenTakes(open, nil, Look(Hat(1, 20), Hat(2, 20)), 201, { ["Auction House\001Hat"] = 1 })
    H.eq(open["Auction House\001Hat"].takes, 1, "two left, one of them by the run")
    ns.KeepOpenTakes(open, { { Take(first), Take(second) } }, Look(Hat(1, 20), Hat(2, 20)))
    H.eq(open["Auction House\001Hat"].takes, 2, "two listed, so no third is open")
end)

H.test("takes left open by a run of another mode: two identical mails are two, whatever places the end leaves them (FRV-1048)", function()
    local function Hat(index) return Selectable(index, { subject = "Hat", money = 0, items = { { 1, 5, 1 } }, days = 20 }) end
    local snapshot = Snapshot({ Hat(1), Hat(2), Hat(3), Hat(4) })
    local run, open = ns.NewRun("items"), {}
    for place = 1, 2 do
        local mail = snapshot.mails[place]
        run.steps = run.steps + 1
        ns.RecordOutcome(run, { kind = "item", key = ns.ItemKey(mail, mail.items[1]), sender = mail.sender, subject = mail.subject, index = place,
            place = place, slot = 1, itemID = 5, count = 1, holding = 4, empties = true, at = 100 + place, mailItems = 1,
            listed = { count = 4, unread = 0 } }, place == 1 and "late" or "noeffect")
    end
    -- the first one was confirmed: it is counted, and the mails below it move up one
    local counted = ns.CountConfirmed(run, snapshot)
    H.eq(#counted, 1, "confirmed")
    H.eq(run.open[1].place, counted[1].place, "both stand at the same place now")
    ns.KeepOpenTakes(open, { run.owned, run.open, counted }, Snapshot({ Hat(1), Hat(2), Hat(3), Hat(4) }).mails)
    H.eq(open["Auction House\001Hat"].takes, 2, "both may still leave")
end)

H.test("a take that worked closes its own open try, not that of the identical mail that moves up to its place (FRV-1048)", function()
    local run = ns.NewRun("items")
    local function Take(place, at)
        return { kind = "item", key = "hat", sender = "Auction House", subject = "Hat", index = place, place = place, slot = 1, itemID = 5, count = 1,
            holding = 3, empties = true, at = at, listed = { count = 3, unread = 0 } }
    end
    -- both are open, the lower one first
    local lower, upper = Take(2, 100), Take(1, 101)
    ns.RecordOutcome(run, lower, "noeffect")
    ns.RecordOutcome(run, upper, "noeffect")
    ns.RecordOutcome(run, Take(1, 105), "success", true)
    H.eq(#run.open, 1, "one is left open")
    H.eq(run.open[1] == lower, true, "the other mail's")
    H.eq(lower.place, 1, "which moved up")
end)

H.test("Collect selected: an item named only after its take is still in the mail, given up or not, until it leaves (FRV-1027)", function()
    for tries = 1, #ns.RETRY_WAITS + 1 do
        local mails = {}
        for i = 1, 2 do mails[i] = Selectable(i, { subject = "Auction won: Linen Cloth", items = { { 1, 2589, 20 } }, days = 29.9 }) end
        local snapshot = Snapshot(mails)
        local selection = { ns.Identity(mails[1]) }
        ns.PruneSelection(selection, mails)
        mails[1].items[1].itemID = nil
        local run, last = ns.NewRun("selected"), nil
        run.asTheyAre = true
        for _ = 1, tries do
            local step = ns.NextStep(snapshot, "selected", run, 10, 0)
            last = Last(step.action, step.mail, step.slot)
            last.entry, last.place, last.holding, last.empties = step.mail.selected, 1, 2, true
            last.listed = ns.Listed(ns.ListTargets(snapshot), last)
            ns.RecordOutcome(run, last, "noeffect", false)
            ns.ClearPass(run)
        end
        local scene = tries .. " tries"
        H.eq(#run.owned, tries == #ns.RETRY_WAITS + 1 and 1 or 0, scene .. ": given up")
        mails[1].items[1].itemID = 2589
        ns.OwnedLeft(run, ns.ListTargets(snapshot), snapshot, selection)
        H.eq(ns.Outcome(last, ns.ListTargets(snapshot), snapshot, {}), "noeffect", scene .. ": the open take")
        H.same({ run.items, #selection }, { 0, 1 }, scene .. ": named, not collected")
        local after = Snapshot({ mails[2] })
        H.eq(ns.Outcome(last, ns.ListTargets(after), after, {}), "success", scene .. ": it left")
        ns.OwnedLeft(run, ns.ListTargets(after), after, selection)
        H.same({ run.items, #selection }, #run.owned == 1 and { 1, 0 } or { 0, 1 }, scene .. ": counted once it left")
    end
end)

H.test("Collect selected: a confirmed take whose item is named only after it counts once and is not left (FRV-1027)", function()
    for _, tries in ipairs({ 1, #ns.RETRY_WAITS + 1 }) do
        local mails = {}
        for i = 1, 2 do mails[i] = Selectable(i, { subject = "Auction won: Linen Cloth", items = { { 1, 2589, 20 } }, days = 29.9 }) end
        local snapshot = Snapshot(mails)
        local selection = { ns.Identity(mails[1]) }
        ns.PruneSelection(selection, mails)
        ns.AddPlaces(snapshot)
        mails[1].items[1].itemID = nil
        local run = ns.NewRun("selected")
        run.asTheyAre = true
        for _ = 1, tries do
            local step = ns.NextStep(snapshot, "selected", run, 10, 0)
            local last = Last(step.action, step.mail, step.slot)
            last.entry, last.place, last.holding, last.empties, last.confirmed = step.mail.selected, 1, 2, true, true
            last.listed = ns.Listed(ns.ListTargets(snapshot), last)
            ns.RecordOutcome(run, last, "late", false)
            ns.ClearPass(run)
        end
        mails[1].items[1].itemID = 2589
        ns.OwnedLeft(run, ns.ListTargets(snapshot), snapshot, selection)
        local counted = ns.CountConfirmed(run, snapshot)
        H.same({ run.items, #counted, #snapshot.full }, { 1, 1, 1 }, tries .. " tries: counted, handed back, mails still full")
    end
end)

H.test("a mail pushed out after a take without effect is not counted, one the take emptied is (FRV-1027)", function()
    local before = Reading({ A, B, C, { "D", 100 } }, 6)
    -- the server holds one more than before (the mail was pushed out) or not (the take emptied it)
    for name, case in pairs({ pushed = { "noeffect", 8, 0 }, emptied = { "noeffect", 7, 100 }, confirmed = { "late", 8, 100 } }) do
        local now = Reading({ { "New", 100, days = -9 }, { "New", 100, days = -8 }, { "A", 100, days = 60 },
            { "B", 100, days = 60 }, { "C", 100, days = 60 } }, case[2])
        local run = OpenTake(before, 4)
        ns.RecordOutcome(run, run.last, case[1])
        run.last = nil
        local new = ns.NewList(run, before, now, nil, false)
        H.eq(#new.fresh, 2, name .. ": two new mails")
        H.eq(#new.out, name == "pushed" and 1 or 0, name .. ": pushed out")
        ns.CountLate(run, ns.ListTargets(now), now, 1)
        H.eq(run.gold, case[3], name .. ": gold")
    end
end)

H.test("two identical mails, one take without effect: only one of the two missing at the end may be its answer (FRV-1027)", function()
    local before = Reading({ A, B, C, { "D", 100 }, { "D", 100 } }, 7)
    local now = Reading({ { "New", 100, days = -9 }, { "New", 100, days = -8 }, { "A", 100, days = 60 }, { "B", 100, days = 60 },
        { "C", 100, days = 60 } }, 8)
    -- one was pushed out (the server holds one more), the other one emptied
    local run = OpenTake(before, 4)
    ns.RecordOutcome(run, run.last, "noeffect")
    run.last = nil
    ns.NewList(run, before, now, nil, false)
    ns.CountLate(run, ns.ListTargets(now), now, 1)
    H.eq(run.gold, 100, "once")
end)

H.test("the end of a run counts what the game confirmed and the inbox still lists, once (FRV-1027)", function()
    local before = Reading({ A, { "Hat", 0, items = { 7 } }, C })
    for name, case in pairs({ confirmed = { { "late" }, 1 }, refused_since = { { "late", "failed" }, 1 },
        twice = { { "late", "late" }, 1 }, no_word = { { "noeffect" }, 0 } }) do
        local now = Reading({ A, { "Hat", 0, items = { 7 } }, C })
        local run = OpenTake(before, 2, 1)
        for _, outcome in ipairs(case[1]) do
            local last = OpenTake(before, 2, 1).last
            ns.RecordOutcome(run, last, outcome)
        end
        H.eq(#ns.CountConfirmed(run, now), case[2], name .. ": takes")
        H.eq(run.items, case[2], name .. ": items")
        H.eq(#now.full, 3 - case[2], name .. ": no longer among the mails left")
        H.eq(#run.open, 1 - case[2], name .. ": still open")
    end
    -- of identical mails its disappearance was counted as another one's take: not again
    local run = OpenTake(before, 2, 1)
    ns.RecordOutcome(run, run.last, "late")
    H.eq(#ns.CountConfirmed(run, Reading({ A, C })), 0, "no longer listed")
end)

-- The ticks over a run of another mode (FRV-1060). list: as Reading takes it, ticked: indexes in it
local function Ticked(list, ticked)
    local reading, selection = Reading(list), {}
    for _, index in ipairs(ticked) do selection[#selection + 1] = ns.Identity(reading.mails[index]) end
    ns.PruneSelection(selection, reading.mails)
    return selection, ns.NoteTicks(reading.mails)
end

-- The indexes ticked after the run, with what the inbox lists then
local function TickedAfter(selection, ticks, list, took)
    local reading, indexes = Reading(list), {}
    ns.FollowTicks(selection, ticks, reading.mails, took or {})
    ns.PruneSelection(selection, reading.mails)
    for _, mail in ipairs(reading.mails) do
        if mail.selected then indexes[#indexes + 1] = mail.index end
    end
    return indexes
end

H.test("a run of another mode ended: the ticks of what it took go, the others stay on their own mail (FRV-1060)", function()
    -- (the sender and subject, as run.took keeps them)
    local function Key(subject) return "Auction House\001" .. subject end
    local X, T = { "X", 100 }, { "Twin", 100 }
    local selection, ticks = Ticked({ T, T, T, X }, { 2, 4 })
    H.same(TickedAfter(selection, ticks, { T, T, X }, { [Key("Twin")] = 1 }), { 3 }, "one twin taken: no twin is ticked, X is")
    selection, ticks = Ticked({ X, X, X, T, T, T }, { 4, 6 })
    H.same(TickedAfter(selection, ticks, { T, T, T }, { [Key("X")] = 3 }), { 1, 3 }, "three above them taken")
    selection, ticks = Ticked({ T, T, T }, { 1 })
    H.same(TickedAfter(selection, ticks, { X, { "Twin", 100, days = 90 }, { "Twin", 100, days = 90 }, { "Twin", 100, days = 90 } }),
        { 2 }, "a new list with another mail above")
    selection, ticks = Ticked({ T, T, X }, { 1 })
    H.same(TickedAfter(selection, ticks, { T, X }), {}, "a twin taken by hand")
    selection, ticks = Ticked({ T, T, X }, { 1, 2 })
    H.same(TickedAfter(selection, ticks, { T, X }), { 1 }, "a twin taken by hand, both were ticked")
    selection, ticks = Ticked({ X, T, T }, { 2 })
    H.same(TickedAfter(selection, ticks, { X, { "Twin", 100, days = -30 }, { "Twin", 100, days = 90 } }), {},
        "a new list brought a twin and pushed one out")
    selection, ticks = Ticked({ X, T }, { 2 })
    H.same(TickedAfter(selection, ticks, { { "Twin", 100, days = -30 }, X, T }), {}, "a new list brought the first twin")
    selection, ticks = Ticked({ T, T }, { 2 })
    H.same(TickedAfter(selection, ticks, { T, T }), { 2 }, "nothing happened")
    H.same(TickedAfter({}, {}, { T, T }, { [Key("Twin")] = 1 }), {}, "nothing ticked")
end)

H.test("a selected mail lost to a new list is named in the line, whatever ended the run", function()
    local line = Plain(ns.SummaryLine({ mode = "selected", gold = 100, items = 0, mails = 1, startMails = 2, reason = "bags", free = 5,
        keep = 5, left = { items = 3, itemMails = 1 }, shown = 4, total = 4, lost = true }))
    H.eq(line, "Collected 1s from 1 selected mail, stopped with 5 bag slots free: 3 items in 1 selected mail are left. A new "
        .. "inbox list came in which not every selected mail could be told for sure.", "bag limit")
end)

H.test("few mails that look like the ones before do not prove that the others were pushed out", function()
    local before = Reading({ A, B, C, { "D", 100 } }, 6)
    local new = ns.NewList(OpenTake(before, 2), before, Reading({ { "E", 100, days = -9 }, { "F", 100, days = -9 }, { "G", 100, days = -9 },
        { "A", 100, days = 60 } }, 9), {}, true)
    H.eq(new.fresh, nil, "not known which are new")
    H.eq(new.unclear, true, "unclear")
end)

H.test("a new list without more mails or fewer on the server that does not fit: unclear, not overlooked", function()
    -- only the days left tell that it is new; C was taken by hand
    local before = Reading({ A, B, C }, 5)
    local now = Reading({ { "New", 100, days = -9 }, { "A", 100, days = 60 }, { "B", 100, days = 90 } }, 5)
    H.eq(ns.NewList(OpenTake(before, 1), before, now, {}, false).unclear, true, "unclear")
end)

H.test("a new list of lookalikes that hides the new ones, as many as before: unclear", function()
    -- three sales alike but for their time: two new on top, the last two pushed out
    local before = Reading({ { "A", 100 }, { "A", 100, days = 200 }, { "A", 100, days = 500 } }, 4)
    local now = Reading({ { "A", 100, days = -900 }, { "A", 100, days = -300 }, { "A", 100, days = 90 } }, 6)
    H.eq(ns.NewList(ns.NewRun("selected"), before, now, {}, false).unclear, true, "unclear")
end)

H.test("a new list that does not fit the one before: the confirmed take counts, the places are forgotten", function()
    local before = Reading({ A, B, C }, 5)
    -- A's money taken, C taken by hand, two new mails
    local now = Reading({ B, { "D", 100 }, { "E", 100 } }, 3)
    local run = OpenTake(before, 1)
    run.gave = { { place = 3, group = "c" } }
    local new = ns.NewList(run, before, now, nil, true)
    H.eq(new.fresh, nil, "not known which are new")
    H.eq(new.unclear, true, "unclear")
    H.eq(#run.gave, 0, "no place kept")
    H.eq(ns.Outcome(run.last, ns.ListTargets(now), now, {}), "success", "the game had confirmed it")
    run = OpenTake(before, 1)
    ns.NewList(run, before, now, nil, false)
    H.eq(ns.Outcome(run.last, ns.ListTargets(now), now, {}), "noeffect", "not without a word of the game")
    H.eq(ns.Outcome(run.last, ns.ListTargets(now), now, { failed = true }), "failed", "refused")
end)
