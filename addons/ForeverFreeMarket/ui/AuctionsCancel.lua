local _, FM = ...

-- Cancelling your auctions from Cancelling (FRV-51, on FRV-136's tab, ui/Auctions.lua): a ban icon in the Cancel
-- column of each running row and a bar above the list with Undercut scan and Cancel undercut, over it what all your
-- auctions bring (FRV-1127). Its frames, texts and
-- clicks are FM fields here (the marketplace's files in ui/table/ have only the lines that call them). Loaded after
-- ui/Auctions.lua, before ui/table/. Only the idea of Auctionator's Cancelling tab, none of its code (All Rights
-- Reserved).
--   * The ban icon (a row's): C_AuctionHouse.CancelAuction(auctionID) from that click only (HasRestrictions: a click,
--     never in combat), never from a timer or an event; one auction per click, and only the auction its row had when
--     the mouse button went down (FRV-315: after a redraw before the release it cancels nothing and chat says so).
--     C_AuctionHouse.CanCancelAuction must say yes. A bid on it (GetCancelCost above 0, what the AH charges for the
--     cancel) asks once more: the icon turns orange, chat names the charge, and a second click on that auction within
--     ARM_WAIT seconds (its icon, or Cancel undercut while that auction is its next) cancels, at that charge only: the charge
--     is read again at the click, and another one asks anew. Only an auction of the
--     last read of your auctions (its ID is the AH's; a post since the read is listed from its post until the read that
--     follows it, a moment later at the AH)
--   * Cancel undercut (N): one click cancels one auction, the first row of the list as shown (its search and sort) that
--     FM.AuctionsUndercut takes (running, of the read, undercut by a view of the last 5 minutes) and has no cancel on its
--     way; each click the next one, until none is left. N counts exactly these: the shown rows it would still take. How
--     many it leaves alone because their Yes is older is on the button too ("2, 3 old"), and in its tooltip (FRV-1040)
--   * A click calls CancelAuction at once, whether the AH's message throttle is busy or not (FRV-1007), as
--     Blizzard's own Cancel button does; the client keeps the message until the AH takes it (the throttle's QUEUED, then
--     SENT). It keeps one: while it keeps a click's message (FM.AHClickWaits, scan/AHClicks.lua) the next click sends nothing,
--     it would drop that one, and chat says to click again in a moment (FRV-1041). A call the client does not take at all (no
--     throttle event with it) is no cancel: chat says so, the icon is red again. Cancels do
--     not wait for each other's answer: each auction has its own on its way. How long the last one waited, for the throttle
--     and for its answer, is in Cancel undercut's tooltip
--   * A cancel is on its way until its outcome is known (FRV-1039), and only two things tell it: AUCTION_CANCELED with its
--     auction's ID, however late, or a list of your auctions asked for after the click (scan/OpenCancels.lua): it lacks the
--     auction, or still has it, then it can be cancelled again and chat says so. Until then a click on it sends nothing more
--   * No answer in CANCEL_WAIT seconds, an error of the AH, a message it dropped (DROPPED): none of these names an auction, so
--     none ends a cancel. Chat says what came, "no answer yet" and the like, and your auctions are asked for again (and every
--     CANCEL_WAIT seconds more while no list comes). The AH's window closing ends none either: the next visit's list tells
--   * A kept message counts as sent at the next SENT only when no other request went out since and none was kept before it
--     (scan/AHTraffic.lua hears every one); else it is not known whether it went or was dropped, and the list tells
--   * Background searches (Undercut scan, the flip check, Buying's Check all) step aside while a cancel is on its way, at
--     most CANCEL_WAIT seconds, and for CLICK_QUIET seconds after a click here (not one on a grey icon or on the dots), then
--     go on (FM.AuctionsCancelling, scan/SearchQueue.lua)
--   * A row's icon has one look per state: red it can be cancelled, orange a bid's second click waits, yellow dots its
--     cancel is on its way, the whole row dimmed with "Cancelled" once it is cancelled (until it leaves the list), grey it
--     cannot be cancelled (combat, the visit's opening, not read yet, the AH says no: the tooltip says which)
--   * After a click on a ban icon, and when a cancel's answer comes (also one of Cancel undercut), the table keeps its
--     rows where they are while the pointer is over the list (FM.AuctionsHold, ui/table/Render.lua FM.RefreshTable): a
--     cancelled auction's row would leave and the rows under it move up, so the next click would hit another auction.
--     The table draws once the pointer leaves the list
--   * Undercut scan: searches each item of your running auctions once through the queue the sniper and the Sell tab
--     share (scan/SearchQueue.lua), one after another, its progress on its button ("Undercut scan 3/9"); each answer
--     is a fresh full view for Undercut and Ahead (scan/Search.lua FM.live; per "of the ..." variant for gear). It
--     starts by itself once per AH visit, after the visit's first read of your auctions (scan/Ledger.lua); a click
--     starts it again, a click while it runs stops it. Its last result is in its tooltip
--   * A visit's opening (FRV-1007, the maintainer's in-game feedback of 25 Dec 2026): from the AH's opening until the scan
--     that starts by itself is through, stopped or has nothing to do, the icons and Cancel undercut stay grey, their
--     tooltips say why; then they turn red, once: no later scan, search or busy throttle greys them. An opening that comes no
--     further for OPEN_WAIT seconds (no read, no answer) ends too; Auctionator's own scan holds those seconds back, for
--     OTHER_SCAN seconds of the visit at most (its flag can stay set, FRV-1094), so nothing stays grey for good
--   * Away from the AH and in combat the icons and Cancel undercut are disabled; their tooltips say why. A click that
--     cannot cancel says why in chat
--   * AUCTION_CANCELED(auctionID): scan/Ledger.lua tells the cancel from a sale and an expiry, which fire it too
--     (FM.AuctionsCancelAnswer): it is logged there and the row leaves the tab, the units come back by mail (Blizzard writes
--     "Auction canceled." in chat)

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local math_max = math.max
local math_min = math.min
local string_format = string.format

local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"
local GREY = "|cFF9D9D9D"
local WHITE = "|cFFFFFFFF"

local ARM_WAIT = 10     -- seconds a bid's "click again" waits for its second click
local CANCEL_WAIT = 15  -- seconds without an answer to a cancel until your auctions are asked for again
local CLICK_QUIET = 1.5 -- seconds after a click here in which no background search goes out (the next click may follow)
local TICK = 0.2        -- Undercut scan's steps, the cancels' wait and the throttle's watch
local OPEN_WAIT = 30    -- seconds the visit's opening may come no further (a deep scan's time apart, ours or Auctionator's) before it counts as over
local OTHER_SCAN = 180  -- seconds of a visit in which Auctionator's scan holds OPEN_WAIT back (one takes about 100)
local ANSWER_WAIT = 1.5 -- seconds the scan's end waits for answers to be stored (scan/Search.lua: up to 0.6 s later)
local REDRAW = 1        -- the buttons' states while the bar shows (the count's views grow old, a bid's second click runs out)
local TOTAL_GAP = 16    -- px between the search box and the text of what your auctions bring
local ICON = 16         -- the ban icon's size
local ICON_RIGHT = -27  -- its center in the Cancel column (54 wide, at the row's right end)
local CIRCLE_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- The ban icon's colors: red, orange while a bid's second click waits, grey while it cannot cancel; the words in its place
-- while its cancel is on its way and once it is cancelled, and how dim a cancelled row is
local ICON_RGB = { on = { 0.9, 0.15, 0.15 }, armed = { 1, 0.6, 0.2 }, off = { 0.45, 0.45, 0.45 } }
local ICON_TEXT = { wait = "|cFFFFE01A. . .|r", done = GREY .. "Cancelled|r" }
local DIM = 0.45

-- pending = the cancels without an outcome yet (aid -> { id, key, name, units, at, from = when its wait for an answer began,
-- queued = the throttle was busy: the client keeps its message, sent = seconds until the message went out, lost = whether the
-- kept message went out or was dropped is not known, late = its time ran out or an error came: your auctions are asked for,
-- ready = seconds until the throttle was ready again }); call = the auction of the last CancelAuction and callAt = its time
-- (CallNow), calling = the one whose call is being made; kept = how many messages the client keeps; asked = when your auctions
-- were asked for because of a cancel; unsure = the auctions a list still had after their cancel, until the next click on them
-- or the next visit (aid -> what the icon's tooltip says); clicked = the last press here; armed = a cancel of an auction with a bid waiting for its second
-- click ({ aid, cost, at }); scan = the Undercut scan's run ({ keys, i, t = [id] = from when an answer of it counts }); scanned = its last result ({ at, items, undercut,
-- stopped }, without undercut when the AH closed in the middle); last = the last answered cancel's timing ({ answer, ready,
-- waited = seconds it waited for the throttle });
-- auto = when this AH visit opened, until its Undercut scan started; opening = the visit's opening is not through: when it
-- last came further (GetTime), else nil; openedAt = when the visit began (GetTime); bar = its frames; icons = the rows' ban icons; done =
-- the auctions cancelled this AH visit (aid -> its pending entry, or true); hold = a ban icon was clicked or a cancel
-- answered, and the pointer is still over the list: the table keeps its rows where they are (held = a redraw waits for the
-- pointer to leave the list)
local S = { pending = {}, call = nil, callAt = nil, calling = nil, kept = 0, asked = nil, unsure = {}, clicked = nil, armed = nil, scan = nil, scanned = nil,
    last = nil, auto = nil, opening = nil, bar = nil, icons = {}, done = {}, hold = nil, held = nil }
FM.auctionsCancelState = S -- for the tests

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

local function Name(key)
    return FM.GetName(key)
end

-- The AH's number of an auction from its saved ID (base36, scan/Ledger.lua)
local function AuctionID(aid)
    local id = type(aid) == "string" and FM.Dec(aid) or nil
    return IsNumber(id) and id or nil
end

local function ThrottleReady()
    local ah = C_AuctionHouse
    if not (ah and ah.IsThrottledMessageSystemReady) then return true end
    local ok, ready = pcall(ah.IsThrottledMessageSystemReady)
    return ok and not FM.IsSecret(ready) and ready ~= false
end

-- Why nothing may be cancelled now (nil: it may)
local function Blocked()
    if not FM.ahOpen then return "Open the Auction House: cancelling works only there." end
    if InCombatLockdown and InCombatLockdown() then return "Not in combat: it waits for the end of the fight." end
    if S.opening then
        local c = S.scan
        if not c then return "Your auctions are being read, then the Undercut scan checks them: you can cancel once it is through." end
        return string_format("The Undercut scan checks your auctions (%d of %d): you can cancel once it is through, or once a click on its button stops it.",
            math_min(c.i, #c.keys), #c.keys)
    end
    return nil
end
FM.AuctionsCancelBlocked = Blocked -- for the tests

-- What the AH charges to cancel an auction (someone has bid on it), 0 without a bid; nil away from the AH or when
-- the client cannot tell (ui/Auctions.lua's tooltip names it)
function FM.AuctionsCancelCost(aid)
    local id = AuctionID(aid)
    local ah = C_AuctionHouse
    if not (id and FM.ahOpen and ah and ah.GetCancelCost) then return nil end
    local ok, cost = pcall(ah.GetCancelCost, id)
    if ok and IsNumber(cost) and cost >= 0 then return cost end
    return nil
end

-- Why this auction cannot be cancelled, whatever the AH's state (nil: it can)
local function RowCannot(row)
    if not (row and row.state == "run" and row.aid) then return "Only a running auction can be cancelled." end
    if not row.read then
        return "Posted since the last read of your auctions: it can be cancelled once the AH lists it, a moment later at the AH."
    end
    local p = S.pending[row.aid]
    if p then
        return "Already cancelling" .. (p.late and ": no answer yet, your auctions are read again to see." or ": its cancel is on its way.")
    end
    if S.done[row.aid] then return "Cancelled: the row leaves the list when the pointer leaves it." end
    return nil
end

-- Why the open AH does not take a cancel of this row (nil: it does)
local function Refused(row)
    local id = AuctionID(row.aid)
    local ah = C_AuctionHouse
    if not (id and ah and ah.CancelAuction) then return "The client cannot cancel it." end
    if ah.CanCancelAuction then
        local ok, can = pcall(ah.CanCancelAuction, id)
        if not ok or FM.IsSecret(can) or can ~= true then
            return "The AH does not let you cancel it now: it may have sold or ended, or your auctions are not read yet."
        end
    end
    return nil
end

-- Why this row cannot be cancelled now (nil: it can)
local function RowBlocked(row)
    return RowCannot(row) or Blocked() or Refused(row)
end
FM.AuctionsRowBlocked = RowBlocked -- for the tests

-- A second click armed for this auction, still in time
local function Armed(aid)
    local a = S.armed
    return a ~= nil and a.aid == aid and GetTime() - a.at < ARM_WAIT
end

-- The client did not take the call of a cancel (scan/AHClicks.lua): there is none, its auction can be cancelled again at once
local function NotTaken(aid)
    local p = S.pending[aid]
    S.pending[aid] = nil
    FM.RecordWait("cancel", "nottaken", p.key, p.id)
    FM.CancelNotSent(aid)
    FM.PrintError((p.name or Name(p.key)) .. ": " .. FM.AH_NOT_TAKEN)
    FM.AuctionsCancelUpdate()
end

-- Cancels one auction from a click (its ban icon, or Cancel undercut); a bid on it asks once more. Chat says why
-- nothing went. true when the cancel went to the AH
local function CancelRow(row)
    local why = RowBlocked(row)
    if why then
        FM.PrintError(why)
        return false
    end
    local cost = FM.AuctionsCancelCost(row.aid)
    local told = Armed(row.aid) and S.armed.cost or nil
    if cost and cost > 0 and told ~= cost then
        S.armed = { aid = row.aid, cost = cost, at = GetTime() }
        FM.Print((told and "Another bid on " or "Someone has bid on ") .. (row.name or Name(row.key)) .. ": the AH charges " .. FM.FormatMoney(cost)
            .. (told and " now, not " .. FM.FormatMoney(told) .. "," or "") .. " to cancel it. Click again within " .. ARM_WAIT .. " seconds to cancel it.")
        return false
    end
    if FM.AHClickWaits() then
        FM.Print(FM.AH_LAST_CLICK)
        return false
    end
    S.armed, S.unsure[row.aid] = nil, nil
    local id, now, mark = AuctionID(row.aid), GetTime(), FM.AHTrafficMark()
    -- on its way before the call: the throttle's events come within it (they are synchronous)
    local p = { id = id, key = row.key, name = row.name, units = row.units, at = now, from = now }
    S.pending[row.aid] = p
    S.call, S.callAt, S.calling = row.aid, now, row.aid
    FM.RecordWait("cancel", "begin", row.key, id)
    local readings = FM.ClickReadings(row.key)
    local ok, err = pcall(C_AuctionHouse.CancelAuction, id)
    S.calling = nil
    if not ok then
        S.pending[row.aid] = nil
        FM.RecordWait("cancel", "error", row.key, id)
        FM.CancelNotSent(row.aid)
        FM.PrintError("Failed to cancel " .. (row.name or Name(row.key)) .. ": " .. tostring(err))
        return false
    end
    if FM.AHCallTaken(mark) then
        FM.LogClick("x", row.key, id, true, readings)
    else
        -- (the frame's end decides: a cancel forgotten by mistake would count as a sale)
        C_Timer.After(0, function()
            local taken = FM.AHCallTaken(mark)
            FM.LogClick("x", row.key, id, taken, readings)
            if S.pending[row.aid] == p and not taken then NotTaken(row.aid) end
        end)
    end
    return true
end

-- The undercut auctions Cancel undercut leaves alone
local function OldText(n)
    return string_format("%d older than 5 minutes: scan first.", n)
end

-- Whether a search narrows the list shown: Cancel undercut takes, and counts, only the rows it shows
local function Searched()
    local view = FM.AHPageView and FM.AHPageView("auctions")
    return type(view) == "table" and type(view.search) == "table" and view.search.auctions ~= nil
end

-- The auction Cancel undercut takes now (the first of the list as shown that FM.AuctionsUndercut takes, has no cancel on
-- its way and the AH lets go), else nil and why there is none; third value how many of them there are, fourth how many more
-- are undercut by a view too old to act on (FRV-1040). list: the rows to look at, for what the button says; a click gives none,
-- its rows are made now (FRV-1035, FRV-1221)
local function NextUndercut(list)
    list = list or FM.TableRowsOf and FM.TableRowsOf("auctions", nil, FM.AHPageView and FM.AHPageView("auctions")) or nil
    if not list then list = (FM.AuctionsRows()) end
    local first
    local n, old, pending, unknown, untold, refused = 0, 0, 0, 0, 0, 0
    for _, row in ipairs(list) do
        if FM.AuctionsUndercut(row) then
            if S.pending[row.aid] then
                pending = pending + 1
            elseif not S.done[row.aid] then
                if FM.ahOpen and Refused(row) then
                    refused = refused + 1
                else
                    first, n = first or row, n + 1
                end
            end
        elseif row.state == "run" and row.read then
            if row.undercut and row.old then old = old + 1 end
            if row.untold then
                untold = untold + 1 -- (no scan tells more, FRV-1142)
            elseif row.undercut == nil then
                unknown = unknown + 1
            end
        end
    end
    if first then return first, nil, n, old end
    if pending > 0 then return nil, "Already cancelling: the cancels of your undercut auctions are on their way.", 0, old end
    local shown = Searched() and " of the auctions shown" or " of your running auctions"
    if refused > 0 then
        return nil, string_format("Nothing to cancel: the AH does not let you cancel the undercut ones%s now (%d).", shown, refused), 0, old
    elseif old > 0 then
        return nil, "Nothing to cancel: " .. OldText(old), 0, old
    elseif unknown > 0 then
        return nil, string_format("Nothing to cancel: none%s is known to be undercut, Undercut of %d is \"?\" (Undercut scan first).",
            shown, unknown), 0
    elseif untold > 0 then
        return nil, string_format("Nothing to cancel: none%s is known to be undercut; of %d the AH does not tell whether others at the same price sell first.",
            shown, untold), 0
    end
    return nil, "Nothing to cancel: none" .. shown .. " is undercut (by the views of the AH you have).", 0
end
FM.AuctionsNextUndercut = NextUndercut -- for the tests

---------------------------------------------------------------- Undercut scan

-- The "of the ..." a row's search asks for (FRV-759), nil for the whole item
local function RowBonus(row)
    return row.variants and row.bonus ~= "" and row.bonus or nil
end

local function RowId(row)
    return row.key .. "|" .. (RowBonus(row) or "")
end

-- The items of your running auctions, once each, each "of the ..." of one apart: { { key, bonus, id }, ... }
local function ScanKeys()
    local keys, seen = {}, {}
    for _, row in ipairs((FM.AuctionsRows())) do
        local id = row.state == "run" and RowId(row)
        if id and not seen[id] then
            seen[id] = true
            keys[#keys + 1] = { key = row.key, bonus = RowBonus(row), id = id }
        end
    end
    return keys
end

-- Whether a search of this item, or of this variant, went out at or after t and was answered: a full answer, or the first batch of a
-- longer one (FM.LiveAnswer, core/Store.lua)
local function AnsweredSince(key, bonus, t)
    local _, at = FM.LiveAnswer(key, bonus, 0)
    return at ~= nil and at >= t
end

-- The scan ended (stopped: why, nil when it went through): its result for the tooltip. items = the items asked whose
-- answer gives every auction of them its Undercut and Ahead; short = the items whose answer came as the first batch of
-- a longer one that ends under the price of an auction of theirs (Ahead counts that batch only, FRV-315); missed = the
-- items asked that got no answer (the queue gave them up): both keep the view they had, their names are in the lists
local function ScanEnded(stopped)
    local c = S.scan
    S.scan, S.opening = nil, nil
    if not c then return end
    local asked, n = {}, math_min(c.i, #c.keys)
    if not FM.ahOpen then
        -- the page is gone with the AH: no rows are made and nothing is drawn (FRV-1221). An item whose answer was a first
        -- batch does not count as read in full, what your auctions say of it is not looked at
        local items = 0
        for i = 1, n do
            local key = c.keys[i]
            local answer = AnsweredSince(key.key, key.bonus, c.t[key.id]) and FM.LiveAnswer(key.key, key.bonus, 0)
            if answer and not answer.partial then items = items + 1 end
        end
        S.scanned = { at = FM.Now(), items = items, of = #c.keys, stopped = stopped }
        return
    end
    for i = 1, n do asked[c.keys[i].id] = true end
    local undercut, short, missed, named = 0, {}, {}, {}
    for _, row in ipairs((FM.AuctionsRows())) do
        if row.state == "run" then
            if row.undercut then undercut = undercut + 1 end
            local id = RowId(row)
            if asked[id] and not named[id] then
                local into = not AnsweredSince(row.key, RowBonus(row), c.t[id]) and missed or row.firstBatch and short
                if into then
                    named[id] = true
                    into[#into + 1] = RowBonus(row) and row.name or Name(row.key)
                end
            end
        end
    end
    S.scanned = { at = FM.Now(), items = n - #short - #missed, of = #c.keys, undercut = undercut, stopped = stopped,
        short = short, missed = missed }
    if FM.AuctionsChanged then FM.AuctionsChanged() end
end

-- Undercut scan's next step: once the item asked last is answered (or the queue gave it up), the next one is asked;
-- after the last the scan ends
local function Step()
    local c = S.scan
    if not c then return false end
    if not FM.ahOpen then
        ScanEnded("the Auction House closed")
        return true
    end
    -- queued or on its way: the queue sends it when the sniper, a deep scan, combat and the throttle let it ("reading":
    -- answered, the next one may go)
    local state = c.i > 0 and FM.SearchRequestState and FM.SearchRequestState(c.keys[c.i].key, "undercut", c.keys[c.i].bonus)
    if state and state ~= "reading" then return false end
    if c.i >= #c.keys then
        -- the queue's wait ends at the answer's event, scan/Search.lua stores the answer up to 0.6 s later: the
        -- result waits for every item asked to be stored, at most ANSWER_WAIT seconds (review round 1 of PR 132)
        c.doneAt = c.doneAt or GetTime()
        if GetTime() - c.doneAt < ANSWER_WAIT then
            for i = 1, c.i do
                if not AnsweredSince(c.keys[i].key, c.keys[i].bonus, c.t[c.keys[i].id]) then return false end
            end
        end
        ScanEnded(nil)
        return true
    end
    -- background work of the queue (FRV-728): the rows you look at on Buy and Sell go first
    c.i = c.i + 1
    local key, bonus = c.keys[c.i].key, c.keys[c.i].bonus
    local kind, told = FM.SearchKind(key, nil, bonus ~= nil)
    local id = c.keys[c.i].id
    c.t[id] = FM.Now()
    if not (FM.SearchRequest and FM.SearchRequest(key, kind, "undercut", nil, told, nil, bonus)) then
        ScanEnded("the search queue did not take " .. Name(key))
    else
        c.t[id] = math_min(c.t[id], FM.SearchAskTime(key, bonus)) -- (another asker's search on its way is this one's too)
    end
    return true
end
FM.AuctionsScanStep = Step -- for the tests

-- Starts Undercut scan (false: the AH is closed or nothing runs)
local function StartScan()
    if not FM.ahOpen then return false end
    local keys = ScanKeys()
    if #keys == 0 then return false end
    S.scan = { keys = keys, i = 0, t = {} }
    if S.opening then S.opening = GetTime() end
    Step()
    return true
end

local function ScanClicked()
    S.auto = nil
    if S.scan then
        ScanEnded("you stopped it")
    elseif not StartScan() then -- (during the visit's opening this scan stands in for the one that starts by itself)
        S.opening = nil
        FM.PrintError(FM.ahOpen and "Nothing to scan: none of your auctions runs." or "Open the Auction House: Undercut scan works only there.")
    end
end

-- The pointer is over a row of Cancelling (the rows lie one under the other, no gap between them); the rows of the
-- marketplace have such an icon too, never shown
local function ListHovered()
    if not (FM.AHPageShown and FM.AHPageShown() == "auctions") then return false end
    local page = FM.AHPageView("auctions")
    for _, icon in ipairs(S.icons) do
        local b = icon:GetParent()
        if b and b.tableView == page and b:IsVisible() and b:IsMouseOver() then return true end
    end
    return false
end

-- Whether the table's redraw waits (ui/table/Render.lua FM.RefreshTable): after a click on a ban icon or a cancel's answer,
-- while the pointer is over the list. Tick draws it once the pointer has left
function FM.AuctionsHold()
    if not S.hold then return false end
    if ListHovered() then
        S.held = true
        return true
    end
    S.hold, S.held = nil, nil
    return false
end

-- This AH visit's first read of your auctions is in (scan/Ledger.lua writes R.owned at OWNED_AUCTIONS_UPDATED)
local function VisitRead()
    local snap = FM.HouseR().owned[FM.PlayerName()]
    return type(snap) == "table" and IsNumber(snap.t) and S.auto ~= nil and math_max(snap.t, snap.part or 0) >= S.auto
end

---------------------------------------------------------------- the icons and buttons

-- A ban icon's look from its row's state: "on", "armed", "wait" (its cancel is on its way), "done" (cancelled: the whole row
-- dimmed) or "off". same: only when its look is another one now (its row was drawn with it)
local function SetIcon(icon, same)
    local row = icon.row
    local state = S.done[row.aid] and "done" or S.pending[row.aid] and "wait" or RowBlocked(row) and "off"
        or Armed(row.aid) and "armed" or "on"
    if same and icon.state == state then return end
    icon.state = state
    local rgb, text = ICON_RGB[state], ICON_TEXT[state]
    for _, t in ipairs(icon.paint) do
        if rgb then t:SetVertexColor(rgb[1], rgb[2], rgb[3], 1) end
        t:SetShown(rgb ~= nil)
    end
    icon.hole:SetShown(rgb ~= nil)
    icon.text:SetText(text or "")
    icon.glow:SetShown(rgb ~= nil)
    icon:SetEnabled(state == "on" or state == "armed" or state == "wait") -- (a click on the dots says what they mean)
    icon:GetParent():SetAlpha(state == "done" and DIM or 1)
end

-- A button of the bar says this and can be clicked or not; drawn only when that is new
local function SetButton(button, text, on)
    if button.says == text and button.on == on then return end
    button.says, button.on = text, on
    FM.RecordSaid(button == S.bar.scan and "auctions.scan" or "auctions.button", text)
    button:SetText(text)
    button:SetEnabled(on)
end

-- The bar's buttons and the shown rows' icons. Once a second and at each event that may change them: it counts from the kept
-- rows and draws only what is new (FRV-1221)
local function Update()
    local bar = S.bar
    if not (bar and bar:IsVisible()) then return end
    local c = S.scan
    SetButton(bar.scan, c and string_format("Undercut scan %d/%d", math_min(c.i, #c.keys), #c.keys) or "Undercut scan",
        c ~= nil or FM.ahOpen == true)
    local row, _, n, old = NextUndercut(FM.AuctionsShown())
    local text
    if row and Armed(row.aid) then
        text = "Cancel for " .. FM.FormatMoney(S.armed.cost) .. "?"
    else
        local parts = { n > 0 and tostring(n) or nil }
        if (old or 0) > 0 then parts[#parts + 1] = old .. " old" end
        text = "Cancel undercut" .. (parts[1] and " (" .. table.concat(parts, ", ") .. ")" or "")
    end
    SetButton(bar.next, text, Blocked() == nil and row ~= nil)
    for _, icon in ipairs(S.icons) do
        if icon.row and icon:IsShown() then SetIcon(icon, true) end
    end
end
FM.AuctionsCancelUpdate = Update -- for the tests

local function NextClicked()
    S.clicked = GetTime()
    local row, why = NextUndercut()
    if row then
        CancelRow(row)
    else
        S.armed = nil
        FM.PrintError(why)
    end
    Update()
end
FM.AuctionsNextClicked = NextClicked -- for the tests

-- The press on a ban icon: the auction of its row then (FRV-315). A redraw before the release (an Undercut scan's
-- answer, Time left's tick, another cancel's answer) can put another row under the icon, and the click must not
-- cancel that one
local function RowPressed(icon, button)
    -- (a grey icon and the dots cancel nothing: a press there must not hold back the searches, FM.AuctionsCancelling)
    if icon.state == "on" or icon.state == "armed" then S.clicked = GetTime() end
    icon.pressed = (button == nil or button == "LeftButton") and icon.row and icon.row.aid or nil
end
FM.AuctionsRowPressed = RowPressed -- for the tests

local function RowClicked(icon)
    -- the rows stay where they are while the pointer stays over the list: a cancelled auction's row would leave and the
    -- rows under it move up, so the next click would hit another auction than the one it aimed at
    S.hold = true
    local aid = icon.pressed
    FM.RecordClick("auctions", "Cancel (icon)", icon.state == "on" or icon.state == "armed", "LeftButton", icon.row and icon.row.key, AuctionID(aid))
    icon.pressed = nil
    if not (aid and icon.row and icon.row.aid == aid) then
        -- the list changed between the press and the release: the auction under the icon now is not the one pressed
        FM.PrintError("The list changed under the pointer: nothing was cancelled. Click again.")
        Update()
        return
    end
    CancelRow(icon.row)
    Update()
end
FM.AuctionsRowClicked = RowClicked -- for the tests

local function Tip(widget, title, lines)
    FM.TableTipHook(widget, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title)
        for _, line in ipairs(lines(self)) do GameTooltip:AddLine(line, 1, 1, 1, true) end
        GameTooltip:Show()
    end, "shift")
end

-- A round texture of the icon: a white square under the round portrait mask (ui/Chart.lua's dots)
local function Circle(icon, size, sublevel)
    local t = icon:CreateTexture(nil, "ARTWORK", nil, sublevel)
    t:SetTexture("Interface\\Buttons\\WHITE8X8")
    t:SetSize(size, size)
    t:SetPoint("CENTER", icon, "CENTER", 0, 0)
    local mask = icon:CreateMaskTexture()
    mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(t)
    t:AddMaskTexture(mask)
    return t
end

-- The ban icon of a row of the table (b: its row button), in the Cancel column at its right end: a ring with a
-- slash from top left to bottom right, drawn from plain textures and a line
function FM.AuctionsCreateRowButton(b)
    local icon = CreateFrame("Button", nil, b)
    icon:SetSize(ICON, ICON)
    icon:SetPoint("CENTER", b, "RIGHT", ICON_RIGHT, 0)
    icon:SetMotionScriptsWhileDisabled(true)
    icon:SetScript("OnMouseDown", RowPressed)
    icon:SetScript("OnClick", RowClicked) -- guide: auctions.cancel
    local ring = Circle(icon, ICON, 0)
    local hole = Circle(icon, ICON - 5, 1)
    hole:SetVertexColor(0.08, 0.08, 0.08, 0.9)
    local slash = icon:CreateLine(nil, "ARTWORK", nil, 2)
    slash:SetThickness(2.5)
    slash:SetColorTexture(1, 1, 1, 1)
    slash:SetStartPoint("CENTER", icon, -4, 4)
    slash:SetEndPoint("CENTER", icon, 4, -4)
    icon.paint, icon.hole = { ring, slash }, hole
    icon.text = icon:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall") -- in the icon's place (ICON_TEXT)
    icon.text:SetPoint("CENTER", icon, "CENTER", 0, 0)
    icon.text:SetWidth(-2 * ICON_RIGHT) -- the column's
    icon.text:SetWordWrap(false)
    local glow = icon:CreateTexture(nil, "HIGHLIGHT")
    glow:SetTexture("Interface\\Buttons\\WHITE8X8")
    glow:SetAllPoints(ring)
    glow:SetVertexColor(1, 1, 1, 0.25)
    local mask = icon:CreateMaskTexture()
    mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(ring)
    glow:AddMaskTexture(mask)
    icon.glow = glow
    Tip(icon, "Cancel", function(self)
        local row = self.row
        local lines = { "Cancels this auction at the AH, from this click. The deposit is not returned; the units come back by mail." }
        local cost = row and row.aid and FM.AuctionsCancelCost(row.aid)
        if cost and cost > 0 then
            lines[#lines + 1] = ORANGE .. "Someone has bid on it: the AH charges " .. FM.FormatMoney(cost)
                .. " to cancel it. The first click asks (the icon turns orange), a second click cancels.|r"
        end
        if row and row.aid and S.unsure[row.aid] then lines[#lines + 1] = ORANGE .. S.unsure[row.aid] .. "|r" end
        local why = row and RowBlocked(row)
        if why then lines[#lines + 1] = RED .. why .. "|r" end
        return lines
    end)
    icon:Hide()
    b.cancel = icon
    S.icons[#S.icons + 1] = icon
    return icon
end

-- A row of the table drawn: its ban icon on a running auction of the Auctions tab (row: nil on another tab)
function FM.AuctionsShowRowButton(b, row)
    local icon = b.cancel
    if not icon then return end
    if not (row and row.state == "run" and row.aid) then
        icon.row = nil
        icon:Hide()
        b:SetAlpha(1) -- (the frame may have shown a cancelled one)
        return
    end
    icon.row = row
    SetIcon(icon)
    icon:Show()
end

local function Ago(t)
    local s = math.max(0, FM.Now() - t)
    if s < 60 then return "just now" end
    if s < 3600 then return math.floor(s / 60) .. " min ago" end
    return math.floor(s / 3600) .. " h ago"
end

local function Seconds(s)
    return string_format("%.1f s", s)
end

-- Item names for a tooltip line: the first three, then how many more
local function Names(names)
    local text = table.concat(names, ", ", 1, math_min(#names, 3))
    if #names > 3 then text = text .. " and " .. (#names - 3) .. " more" end
    return text
end

-- "Total on AH: 317g 5s 6c (incoming 84g 17s 5c)" at the right end of the search box's row (geo.totalY its middle, geo.totalFrom
-- the box's right end), over Cancel undercut: the sums of every auction, whatever the search box hides (FM.AuctionsRows)
local function CreateTotal(bar, f, geo)
    local zone = CreateFrame("Frame", nil, bar)
    zone:SetPoint("RIGHT", f, "TOPLEFT", geo.x + geo.w, geo.totalY)
    zone:SetHeight(20)
    zone:EnableMouse(true)
    zone:SetMouseClickEnabled(false)
    zone.text = zone:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    zone.text:SetPoint("RIGHT", zone, "RIGHT", 0, 0)
    zone.text:SetJustifyH("RIGHT")
    zone.room = geo.x + geo.w - geo.totalFrom - TOTAL_GAP
    FM.TableTip(zone, function(self)
        local info = FM.AuctionsSummary()
        if not info then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:AddLine("Total on AH")
        GameTooltip:AddLine(string_format("%s auction%s running (%s unit%s), %d sold.", FM.FormatCount(info.running), info.running == 1 and "" or "s",
            FM.FormatCount(info.units), info.units == 1 and "" or "s", info.sold), 1, 1, 1, true)
        if info.sold > 0 then
            GameTooltip:AddLine("Still on its way: " .. FM.FormatMoney(info.soldMoney - info.mailMoney), 1, 1, 1, true)
            GameTooltip:AddLine("In your mailbox: " .. FM.FormatMoney(info.mailMoney), 1, 1, 1, true)
        end
        GameTooltip:AddLine("The total is before the AH's 5% cut. Incoming, the money of your sold auctions until you open your mailbox, is after it.",
            0.6, 0.6, 0.6, true)
        FM.AddCutText(GameTooltip, self.text)
        GameTooltip:Show()
    end, "hover")
    return zone
end

-- Drawn with the list; hidden until your auctions were read once
local function ShowTotal(zone)
    local info = FM.AuctionsSummary()
    local known = info ~= nil and info.readT ~= nil
    zone:SetShown(known)
    if not known then return end
    local text = "Total on AH: " .. FM.FormatMoney(info.value)
    if info.sold > 0 then text = text .. GREY .. " (incoming |r" .. FM.FormatMoney(info.soldMoney) .. GREY .. ")|r" end
    zone:SetWidth(FM.FitText(zone.text, text, zone.room))
    FM.TableTipAgain(zone)
end

-- The bar above the list (geo: x, y of its middle left in the table frame, w; CreateTotal's): Undercut scan at the left,
-- Cancel undercut at the right
function FM.AuctionsCreateBar(f, geo)
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("LEFT", f, "TOPLEFT", geo.x, geo.y)
    bar:SetSize(geo.w, 22)

    local scan = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    scan:SetSize(150, 22)
    scan:SetPoint("LEFT", bar, "LEFT", 0, 0)
    scan:SetMotionScriptsWhileDisabled(true)
    scan:SetScript("OnClick", function() -- guide: auctions.scan
        ScanClicked()
        Update()
    end)
    bar.scan = scan

    local nextButton = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    nextButton:SetSize(170, 22)
    nextButton:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
    nextButton:SetMotionScriptsWhileDisabled(true)
    nextButton:SetScript("OnClick", NextClicked) -- guide: auctions.cancelNext
    bar.next = nextButton
    bar.total = CreateTotal(bar, f, geo)

    Tip(scan, "Undercut scan", function()
        local lines = { "Searches each item of your running auctions once at the AH, one after another through the search queue the sniper shares, so Undercut and Ahead are fresh. "
            .. (FM.GetSettings().undercutOnOpen
                and "It runs by itself once each time you open the AH, after it read your auctions; a click runs it again, a click while it runs stops it."
                or "A click runs it, a click while it runs stops it. By itself it does not run: Undercut scan when the AH opens is off in Settings > General.") }
        local done = S.scanned
        if done then
            lines[#lines + 1] = WHITE .. "Last scan " .. Ago(done.at) .. ": " .. done.items .. " of " .. done.of
                .. (done.of == 1 and " item" or " items") .. " in full"
                .. (done.undercut and ", " .. done.undercut .. " of your auctions undercut" or "")
                .. (done.stopped and (" (stopped: " .. done.stopped .. ")") or "") .. ".|r"
            -- the items whose view is not whole (FRV-315)
            if done.short and #done.short > 0 then
                lines[#lines + 1] = ORANGE .. "Only the first part of the AH's answer came for " .. Names(done.short)
                    .. ": Ahead counts its cheapest listings only, more may lie under your price.|r"
            end
            if done.missed and #done.missed > 0 then
                lines[#lines + 1] = ORANGE .. "No answer for " .. Names(done.missed)
                    .. ": Undercut and Ahead are from an older view.|r"
            end
        end
        if not S.scan and not FM.ahOpen then lines[#lines + 1] = RED .. "Open the Auction House: it works only there.|r" end
        return lines
    end)
    Tip(nextButton, "Cancel undercut", function()
        local lines = { "Cancels your undercut auctions one per click: the first row of the list as shown that is undercut (by a view of the last 5 minutes), then the next, until none is left. The number counts them. A bid on one asks once more. The deposit is not returned." }
        if Searched() then lines[#lines + 1] = ORANGE .. "A search is on: only the rows it shows are counted and cancelled.|r" end
        local why = Blocked()
        if why then
            lines[#lines + 1] = RED .. why .. "|r"
        else
            local row, none, _, old = NextUndercut()
            if row then
                lines[#lines + 1] = WHITE .. "Next: " .. (row.name or Name(row.key)) .. " x" .. FM.FormatCount(row.units) .. " at "
                    .. FM.FormatMoney(row.unit) .. "|r"
                if old > 0 then lines[#lines + 1] = ORANGE .. OldText(old) .. "|r" end
            else
                lines[#lines + 1] = ORANGE .. none .. "|r"
            end
        end
        local last = S.last
        if last then
            lines[#lines + 1] = GREY .. "Last cancel: " .. (last.waited and ("it waited " .. Seconds(last.waited)
                .. " for the busy AH, ") or "") .. "the AH answered in " .. Seconds(last.answer)
                .. (last.ready and ("; its message throttle was ready again after " .. Seconds(last.ready)) or "") .. ".|r"
        end
        local hint = FM.AHKeyHint and FM.AHKeyHint()
        if hint then lines[#lines + 1] = GREY .. hint .. "|r" end
        return lines
    end)
    bar:Hide()
    S.bar = bar
    return bar
end

-- The page was drawn (ui/table/Render.lua): the bar with it
function FM.AuctionsShowBar()
    if not S.bar then return end
    S.bar:Show()
    FM.AuctionsDrawn()
    ShowTotal(S.bar.total)
    Update()
end

---------------------------------------------------------------- events

-- The throttle ready again after a cancel went: the time it took, for the tooltip
local function WatchThrottle()
    local now
    for _, p in pairs(S.pending) do
        if not p.ready then
            now = now or (ThrottleReady() and GetTime() or false)
            if now then p.ready = now - p.at end
        end
    end
end

-- The cancel of this auction went through
local function CancelDone(aid)
    local p = S.pending[aid]
    S.pending[aid] = nil
    if not p then return end
    FM.RecordWait("cancel", "cancelled", p.key, p.id)
    WatchThrottle()
    S.done[aid] = p
    -- the messages go out one after another: the others' wait for an answer begins again
    for _, other in pairs(S.pending) do other.from = GetTime() end
    -- its row leaves the list: not under the pointer (a cancel of Cancel undercut, or one answered after the
    -- pointer came back to the list); FM.AuctionsHold lets the redraw through at once when it is elsewhere
    S.hold = true
    S.last = { answer = GetTime() - p.at, ready = p.ready, waited = p.queued and p.sent or nil }
    Update()
end

-- Your auctions are asked for: the list tells what became of the cancels that got no answer
local function AskList()
    S.asked = GetTime()
    FM.AskOwned()
end

-- The Cancel undercut button, nil before the page is made (the action key presses it, ui/ah/ActionKey.lua)
function FM.AuctionsNextButton()
    return S.bar and S.bar.next
end

-- The game blocked the call of the newest cancel: that one is known, its auction can be cancelled again at once
function FM.AuctionsCancelDropped()
    local aid, at
    for a, p in pairs(S.pending) do
        if not at or p.at > at then aid, at = a, p.at end
    end
    if not aid then return end
    local p = S.pending[aid]
    S.pending[aid] = nil
    FM.RecordWait("cancel", "blocked", p.key, p.id)
    FM.CancelNotSent(aid)
    FM.PrintError("Failed to cancel " .. (p.name or Name(p.key)) .. ": the game blocked the call.")
    Update()
end

-- The items of the cancels that `which` takes, marked as without an answer (how: the record's word for it); nil when there is none
local function NoAnswer(how, which)
    local list
    for _, p in pairs(S.pending) do
        if which(p) then
            p.late = true
            FM.RecordWait("cancel", how, p.key, p.id)
            list = list or {}
            list[#list + 1] = p.name or Name(p.key)
        end
    end
    return list
end

-- Whether background searches step aside for the clicks here (scan/SearchQueue.lua)
function FM.AuctionsCancelling()
    local now = GetTime()
    if S.clicked and now - S.clicked < CLICK_QUIET then return true end
    for _, p in pairs(S.pending) do
        if not p.late and now - p.from < CANCEL_WAIT then return true end
    end
    return false
end

-- An AUCTION_CANCELED of an auction of yours, as scan/Ledger.lua reads it: your cancel, or (cancel false) a sale or an
-- expiry, which fires that event too, also for a part of a stack that runs on (FRV-826). A sale whose word came after the
-- event was taken for the cancel a moment ago
function FM.AuctionsCancelAnswer(aid, cancel)
    if cancel then
        if S.pending[aid] then
            CancelDone(aid)
        elseif S.unsure[aid] then
            S.unsure[aid], S.done[aid], S.hold = nil, true, true -- a list still had it, it went through after all
            Update()
        end
        return
    end
    local p = S.done[aid]
    S.done[aid] = nil
    if type(p) == "table" then
        p.from, S.pending[aid] = GetTime(), p -- the cancel is still on its way
    end
    p = S.pending[aid]
    if p and p.units == 1 then
        S.pending[aid] = nil
        FM.RecordWait("cancel", "sold", p.key, p.id)
        FM.Print((p.name or Name(p.key)) .. " sold or ended before its cancel.")
    end
    Update()
end

-- A list of your auctions asked for after the click told what became of these cancels (scan/OpenCancels.lua): aid -> "listed"
-- (it is still there), "ocancel", "ogone" (its mail tells) or "osold"
function FM.AuctionsCancelsRead(told)
    local listed, sold = {}, {}
    for aid, how in pairs(told) do
        local p = S.pending[aid]
        if p and (how == "ocancel" or how == "ogone") then
            CancelDone(aid)
        elseif p then
            S.pending[aid] = nil
            FM.RecordWait("cancel", how == "listed" and "listed" or "sold", p.key, p.id)
            local into = how == "listed" and listed or sold
            into[#into + 1] = p.name or Name(p.key)
            if how == "listed" then
                S.unsure[aid] = "It is still in your auctions: its last cancel has not gone through. You can cancel it again."
            end
        end
    end
    if sold[1] then FM.Print(Names(sold) .. " sold before " .. (sold[2] and "their cancels." or "its cancel.")) end
    if listed[1] then
        FM.Print(Names(listed) .. (listed[2] and " are" or " is") .. " still in your auctions: "
            .. (listed[2] and "their cancels have not gone through. You can cancel them again." or "its cancel has not gone through. You can cancel it again."))
    end
    Update()
end

-- The cancel whose call was made in this frame (GetTime stays the same within one): the throttle's events that tell what
-- became of its message come with the call
local function CallNow()
    return S.callAt == GetTime() and S.pending[S.call] or nil
end

-- The client keeps a message: the throttle is busy. Behind another one it cannot be told whose turn the next SENT is
FM.On("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED", function()
    local p = CallNow()
    if p and not p.sent then
        p.queued = true
        p.lost = S.kept > 0 or nil
    end
    S.kept = S.kept + 1
end)

-- Any request of anybody after a cancel whose message the client keeps: what is sent or dropped next may be either
if FM.OnAHRequest then
    FM.OnAHRequest(function()
        for aid, p in pairs(S.pending) do
            if p.queued and not p.sent and aid ~= S.calling then p.lost = true end
        end
    end)
end

-- A message went out: that of the cancel just called, or the one kept when it can be no other
FM.On("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", function()
    S.kept = math_max(0, S.kept - 1)
    local p = CallNow()
    if not p or p.queued or p.sent then
        p = nil
        for _, other in pairs(S.pending) do
            if other.queued and not other.sent and not other.lost then p = other end
        end
    end
    if p then p.sent, p.from = GetTime() - p.at, GetTime() end
end)

-- The AH dropped a message, it does not say which: a cancel not known to be sent may be it
FM.On("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
    S.kept = math_max(0, S.kept - 1)
    local names = NoAnswer("dropped", function(p) return not p.sent and not p.late end)
    if not names then return end
    FM.Print("The AH dropped a message, maybe the cancel of " .. Names(names) .. ": your auctions are read again to see.")
    AskList()
    Update()
end)

-- An error names no request: it may be about a cancel or about anything else
FM.On("AUCTION_HOUSE_SHOW_ERROR", function(err)
    local names = NoAnswer("refused", function(p) return (p.sent or not p.queued) and not p.late end)
    if not names then return end
    local text
    if AuctionHouseUtil and AuctionHouseUtil.GetErrorText then
        local ok, value = pcall(AuctionHouseUtil.GetErrorText, err)
        if ok and type(value) == "string" and not FM.IsSecret(value) and value ~= "" then text = value:gsub("%.$", "") end
    end
    FM.Print("The AH says: " .. (text or "an error") .. ". Maybe about the cancel of " .. Names(names)
        .. ": your auctions are read again to see.")
    AskList()
    Update()
end)

-- The clock of Tick (below) runs only while the AH is open: a cancel without an outcome waits for its event or the next visit
local clock = CreateFrame("Frame")
clock:Hide()

-- A new visit: its Undercut scan starts once the visit's first read of your auctions is in (Tick), unless "Undercut scan
-- when the AH opens" is off (FRV-596): then only the button starts one. The cancels of the last visit without an outcome wait
-- for that read
FM.On("AUCTION_HOUSE_SHOW", function()
    S.auto = FM.GetSettings().undercutOnOpen and FM.Now() or nil
    S.openedAt = GetTime()
    S.opening = S.auto and S.openedAt or nil
    S.done, S.unsure, S.kept = {}, {}, 0
    for _, p in pairs(S.pending) do p.late, p.from = true, GetTime() end
    clock:Show()
    Update()
end)

FM.On("AUCTION_HOUSE_CLOSED", function()
    if S.scan then ScanEnded("the Auction House closed") end
    S.armed, S.auto, S.opening = nil, nil, nil
    S.hold, S.held = nil, nil -- (the page opens with new rows)
    clock:Hide()
    Update()
end)

FM.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
    S.kept = 0 -- (it never comes while a message waits: docs/forever-api-notes.md, Throttle)
    WatchThrottle()
    Update()
end)

for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    FM.On(event, Update)
end

-- Undercut scan's start and steps, the cancels' wait and the throttle's watch (every TICK), the buttons' states once a
-- second while the bar shows
local function Tick()
    local opening = S.opening
    if S.auto and not S.scan and FM.ahOpen and VisitRead() then
        S.auto = nil
        -- (nothing starts when it was switched off since the visit began, or when none of your auctions runs)
        if not (FM.GetSettings().undercutOnOpen and StartScan()) then S.opening = nil end
    end
    local changed = Step()
    WatchThrottle()
    local now = GetTime()
    if S.opening then
        -- (a deep scan holds the searches back, Auctionator's own scan the read of your auctions: scan/Ledger.lua)
        local other = (FM.aucScanRunning or FM.aucReplicateRunning) and now - S.openedAt < OTHER_SCAN
        if changed or FM.SearchDeepScanBusy and FM.SearchDeepScanBusy() or other then
            S.opening = now
        elseif now - S.opening >= OPEN_WAIT then
            S.opening = nil
        end
    end
    changed = changed or opening ~= nil and S.opening == nil
    if FM.ahOpen then
        local names = NoAnswer("noanswer", function(p) return not p.late and now - p.from > CANCEL_WAIT end)
        if names then
            FM.Print("No answer yet to the cancel of " .. Names(names) .. ": your auctions are read again to see.")
            changed = true
        end
        -- a cancel without an answer and no list since: asked for again
        local ask = names ~= nil
        for _, p in pairs(S.pending) do
            ask = ask or p.late and now - math_max(p.from, S.asked or 0) > CANCEL_WAIT
        end
        if ask then AskList() end
    end
    -- the pointer left the list after a ban icon's click: the redraw that waited
    if S.hold and not ListHovered() then
        local held = S.held
        S.hold, S.held = nil, nil
        if held and FM.RefreshTable then FM.RefreshTable() end
    end
    S.since = (S.since or 0) + TICK
    if changed or S.since >= REDRAW then
        S.since = 0
        Update()
    end
end
FM.AuctionsCancelTick = Tick -- for the tests

local elapsed = 0
clock:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < TICK then return end
    elapsed = 0
    Tick()
end)
