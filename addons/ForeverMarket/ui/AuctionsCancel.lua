local _, FM = ...

-- Cancelling your auctions from the Auctions tab (FRV-51, on FRV-136's tab, ui/Auctions.lua): a Cancel button in each
-- running row and a bar above the list with Check now and Cancel next undercut. Its frames, texts and clicks are FM
-- fields here (ui/Table.lua's main chunk is at Lua 5.1's 200 locals; it has only the lines that call them). Loaded
-- after ui/Auctions.lua, before ui/Table.lua. Only the idea of Auctionator's Cancelling tab, none of its code (All
-- Rights Reserved).
--   * Cancel (a row's button): C_AuctionHouse.CancelAuction(auctionID) from that click only (HasRestrictions: a click,
--     never in combat), never from a timer or an event; one auction per click, one cancel on its way at a time.
--     C_AuctionHouse.CanCancelAuction must say yes. A bid on it (GetCancelCost above 0, what the AH charges for the
--     cancel) asks once more: the button reads Confirm, the bar "Cancel for <cost>?", and a second click within
--     ARM_WAIT seconds cancels. Only an auction of the last read of your auctions (its ID is the AH's; a post since
--     the read is listed from its post until the read that follows it, a moment later at the AH)
--   * Cancel next undercut: one click cancels one auction, the first row of the list as shown (its search and sort)
--     that FM.AuctionsSlow takes: running, of the read, undercut by a view younger than an hour, and too slow to sell
--     in its time (Sells in, ui/Auctions.lua). A row that sells in time, or whose rate or time left is not known, is
--     left; so is one whose view is older (Check now first). A bid asks once more as above
--   * Check now: searches each item of your running auctions once through the queue the sniper and the Sell tab share
--     (scan/SearchQueue.lua), one after another, its progress next to it ("3 / 9"); each answer is a fresh full view
--     for Undercut and Ahead (scan/Search.lua FM.live). Items whose "of the ..." variants share their listings are
--     left out (their Undercut cannot be told). A second click stops it
--   * Away from the AH, in combat and while the AH's message throttle is not ready the buttons are disabled; their
--     tooltips and the bar's line say why
--   * AUCTION_CANCELED(auctionID) ends the cancel: scan/Ledger.lua logs it and the row leaves the tab, the units come
--     back by mail. An error of the AH or no answer in CANCEL_WAIT seconds ends it and says why

local type = type
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local math_min = math.min
local string_format = string.format

local GREY = "|cFF9D9D9D"
local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"
local GREEN = "|cFF33FF66"
local WHITE = "|cFFFFFFFF"

local ARM_WAIT = 10     -- seconds a "Cancel for <cost>?" waits for its second click
local CANCEL_WAIT = 15  -- seconds a cancel waits for the AH's answer
local NOTE_TIME = 8     -- seconds a message stays on the bar
local TICK = 0.2        -- Check now's steps and the cancel's wait
local REDRAW = 1        -- the buttons' states while the bar shows (the throttle has no event when it gets busy)

-- cancel = the cancel on its way ({ aid, id, key, units, at }); armed = a cancel of an auction with a bid waiting for
-- its second click ({ aid, cost, at, by = "row" or "next" }); check = Check now's run ({ keys, i }); note = the bar's
-- message ({ text, color, at }); bar = its frames; buttons = the rows' Cancel buttons
local S = { cancel = nil, armed = nil, check = nil, note = nil, bar = nil, buttons = {} }
FM.auctionsCancelState = S -- for the tests

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

local function Name(key)
    return FM.GetName(key)
end

local function Note(text, color)
    S.note = text and { text = text, color = color or WHITE, at = GetTime() } or nil
end

-- The AH's number of an auction from its saved ID (base36, scan/Ledger.lua)
local function AuctionID(aid)
    local id = type(aid) == "string" and FM.Dec(aid) or nil
    return IsNumber(id) and id or nil
end

-- Why nothing may go to the AH now (nil: it may)
local function Blocked()
    if not FM.ahOpen then return "Open the Auction House: cancelling and checking work only there." end
    if InCombatLockdown and InCombatLockdown() then return "Not in combat: it waits for the end of the fight." end
    local ah = C_AuctionHouse
    if ah and ah.IsThrottledMessageSystemReady then
        local ok, ready = pcall(ah.IsThrottledMessageSystemReady)
        if ok and (FM.IsSecret(ready) or ready == false) then return "The AH is busy (its message throttle): a moment." end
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

-- Why this row cannot be cancelled now (nil: it can)
local function RowBlocked(row)
    if not (row and row.state == "run" and row.aid) then return "Only a running auction can be cancelled." end
    if not row.read then
        return "Posted since the last read of your auctions: it can be cancelled once the AH lists it, a moment later at the AH."
    end
    local why = Blocked()
    if why then return why end
    if S.cancel then return "A cancel is on its way: one at a time." end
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
FM.AuctionsRowBlocked = RowBlocked -- for the tests

-- A second click armed for this auction and this button, still in time
local function Armed(aid, by)
    local a = S.armed
    return a ~= nil and a.aid == aid and a.by == by and GetTime() - a.at < ARM_WAIT
end

-- Cancels one auction from a click (by "row": its button, "next": Cancel next undercut); a bid on it asks once more.
-- true when the cancel went to the AH
local function CancelRow(row, by)
    local why = RowBlocked(row)
    if why then
        Note(why, ORANGE)
        return false
    end
    local cost = FM.AuctionsCancelCost(row.aid)
    if cost and cost > 0 and not Armed(row.aid, by) then
        S.armed = { aid = row.aid, cost = cost, at = GetTime(), by = by }
        Note("Someone has bid on " .. Name(row.key) .. ": the AH charges " .. FM.FormatMoney(cost) .. " to cancel it. Click "
            .. (by == "row" and "Confirm" or "again") .. " to cancel it.", ORANGE)
        return false
    end
    S.armed = nil
    local id = AuctionID(row.aid)
    local ok, err = pcall(C_AuctionHouse.CancelAuction, id)
    if not ok then
        Note("Failed to cancel " .. Name(row.key) .. ": " .. tostring(err), RED)
        return false
    end
    S.cancel = { aid = row.aid, id = id, key = row.key, units = row.units, at = GetTime() }
    Note("Cancelling " .. Name(row.key) .. " x" .. FM.FormatCount(row.units) .. "...", WHITE)
    return true
end

-- The auction Cancel next undercut takes now (the first of the list as shown that FM.AuctionsSlow takes), else nil and
-- why there is none
local function NextUndercut()
    local list = FM.TableRowsOf and FM.TableRowsOf("auctions") or nil
    if not list then list = (FM.AuctionsRows()) end
    local undercut, inTime, unknown, old = 0, 0, 0, 0
    for _, row in ipairs(list) do
        if FM.AuctionsSlow(row) then return row, nil end
        if row.state == "run" and row.undercut and row.read then
            undercut = undercut + 1
            if row.old then
                old = old + 1
            elseif row.inTime then
                inTime = inTime + 1
            else
                unknown = unknown + 1
            end
        end
    end
    if undercut == 0 then return nil, "None of your running auctions is undercut (by the views of the AH you have)." end
    if undercut == 1 then
        return nil, "Nothing to cancel: your one undercut auction " .. (inTime == 1 and "still sells in its time" or
            unknown == 1 and "has no known rate of sales or time left" or "has a view over an hour old (Check now first)") .. "."
    end
    local parts = {}
    if inTime > 0 then parts[#parts + 1] = inTime .. (inTime == 1 and " still sells in its time" or " still sell in their time") end
    if unknown > 0 then parts[#parts + 1] = unknown .. " without a known rate of sales or time left" end
    if old > 0 then parts[#parts + 1] = old .. " with a view over an hour old (Check now first)" end
    return nil, string_format("Nothing to cancel: of your %d undercut auctions, %s.", undercut, table.concat(parts, ", "))
end
FM.AuctionsNextUndercut = NextUndercut -- for the tests

---------------------------------------------------------------- Check now

-- The items of your running auctions, once each (not those whose "of the ..." variants share their listings)
local function CheckKeys()
    local keys, seen = {}, {}
    for _, row in ipairs((FM.AuctionsRows())) do
        if row.state == "run" and not row.variants and not seen[row.key] then
            seen[row.key] = true
            keys[#keys + 1] = row.key
        end
    end
    return keys
end

-- Check now's next step: once the item asked last is answered (or the queue gave it up), the next one is asked;
-- after the last the run ends and says what it found
local function Step()
    local c = S.check
    if not c then return false end
    if not FM.ahOpen then
        S.check = nil
        Note("Check now stopped: the Auction House closed.", ORANGE)
        return true
    end
    -- queued or on its way: the queue sends it when the sniper, a deep scan and the throttle let it
    if c.i > 0 and FM.SearchRequestState and FM.SearchRequestState(c.keys[c.i]) then return false end
    if c.i >= #c.keys then
        S.check = nil
        local undercut, slow = 0, 0
        for _, row in ipairs((FM.AuctionsRows())) do
            if row.state == "run" and row.undercut then undercut = undercut + 1 end
            if FM.AuctionsSlow(row) then slow = slow + 1 end
        end
        Note(string_format("Checked %d %s at the AH: %d of your auctions undercut, %d of them too slow to sell in time.",
            #c.keys, #c.keys == 1 and "item" or "items", undercut, slow), GREEN)
        if FM.AuctionsChanged then FM.AuctionsChanged() end
        return true
    end
    c.i = c.i + 1
    local key = c.keys[c.i]
    if not (FM.SearchRequest and FM.SearchRequest(key, (FM.ItemStacks and FM.ItemStacks(key)) and "c" or "i")) then
        S.check = nil
        Note("Check now stopped: the search queue did not take " .. Name(key) .. ".", ORANGE)
    end
    return true
end
FM.AuctionsCheckStep = Step -- for the tests

local function CheckClicked()
    if S.check then
        S.check = nil
        Note("Check now stopped.", ORANGE)
        return
    end
    local why = Blocked()
    if why then
        Note(why, ORANGE)
        return
    end
    local keys = CheckKeys()
    if #keys == 0 then
        Note("Nothing to check: no running auction of an item whose listings can be told apart.", ORANGE)
        return
    end
    S.check = { keys = keys, i = 0 }
    Note(nil)
    Step()
end

---------------------------------------------------------------- the buttons

-- A row button's text and state from its row
local function SetRowButton(button)
    local row = button.row
    button:SetText(Armed(row.aid, "row") and "Confirm" or "Cancel")
    button:SetEnabled(RowBlocked(row) == nil)
end

-- The bar's buttons, progress and line, and the shown rows' buttons
local function Update()
    local bar = S.bar
    if not (bar and bar:IsShown()) then return end
    local why = Blocked()
    local c = S.check
    if c then
        bar.check:SetText("Stop")
        bar.check:SetEnabled(true)
        bar.progress:SetText(string_format("%d / %d", math_min(c.i, #c.keys), #c.keys))
    else
        bar.check:SetText("Check now")
        bar.check:SetEnabled(why == nil)
        bar.progress:SetText("")
    end
    local armed = S.armed
    if armed and armed.by == "next" and Armed(armed.aid, "next") then
        bar.next:SetText("Cancel for " .. FM.FormatMoney(armed.cost) .. "?")
    else
        local info = FM.AuctionsSummary and FM.AuctionsSummary()
        local slow = info and info.slow or 0
        bar.next:SetText(slow > 0 and string_format("Cancel next undercut (%d)", slow) or "Cancel next undercut")
    end
    bar.next:SetEnabled(why == nil and not S.cancel)
    local note = S.note
    if note and GetTime() - note.at < NOTE_TIME then
        bar.line:SetText(note.color .. note.text .. "|r")
    else
        S.note = nil
        bar.line:SetText(GREY .. (why or (S.cancel and ("Cancelling " .. Name(S.cancel.key) .. "...")) or
            "Cancel next undercut cancels one undercut auction too slow to sell in its time per click.") .. "|r")
    end
    for _, button in ipairs(S.buttons) do
        if button.row and button:IsShown() then SetRowButton(button) end
    end
end
FM.AuctionsCancelUpdate = Update -- for the tests

local function NextClicked()
    local row, why = NextUndercut()
    if row then
        CancelRow(row, "next")
    else
        S.armed = nil
        Note(why, ORANGE)
    end
    Update()
end
FM.AuctionsNextClicked = NextClicked -- for the tests

local function RowClicked(button)
    CancelRow(button.row, "row")
    Update()
end
FM.AuctionsRowClicked = RowClicked -- for the tests

local function Text(parent)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function Tip(widget, title, lines)
    FM.TableTipHook(widget, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title)
        for _, line in ipairs(lines(self)) do GameTooltip:AddLine(line, 1, 1, 1, true) end
        GameTooltip:Show()
    end, "hover")
end

-- The Cancel button of a row of the table (b: its row button), in the Cancel column at its right end
function FM.AuctionsCreateRowButton(b)
    local button = CreateFrame("Button", nil, b, "UIPanelButtonTemplate")
    button:SetSize(62, 18)
    button:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    button:SetText("Cancel")
    button:SetMotionScriptsWhileDisabled(true)
    button:SetScript("OnClick", RowClicked)
    Tip(button, "Cancel", function(self)
        local row = self.row
        local lines = { "Cancels this auction at the AH, from this click. The deposit is not returned; the units come back by mail." }
        local cost = row and row.aid and FM.AuctionsCancelCost(row.aid)
        if cost and cost > 0 then
            lines[#lines + 1] = ORANGE .. "Someone has bid on it: the AH charges " .. FM.FormatMoney(cost) .. " to cancel it. A second click (Confirm) cancels.|r"
        end
        local why = RowBlocked(row)
        if why then lines[#lines + 1] = RED .. why .. "|r" end
        return lines
    end)
    button:Hide()
    b.cancel = button
    S.buttons[#S.buttons + 1] = button
    return button
end

-- A row of the table drawn: its Cancel button on a running auction of the Auctions tab (row: nil on another tab)
function FM.AuctionsShowRowButton(b, row)
    local button = b.cancel
    if not button then return end
    if not (row and row.state == "run" and row.aid) then
        button.row = nil
        button:Hide()
        return
    end
    button.row = row
    SetRowButton(button)
    button:Show()
end

-- The bar above the list (geo: x, y of its middle left in the table frame, w): Check now with its progress, the line
-- of the last action or why the buttons are off, Cancel next undercut at the right
function FM.AuctionsCreateBar(f, geo)
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("LEFT", f, "TOPLEFT", geo.x, geo.y)
    bar:SetSize(geo.w, 22)

    local check = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    check:SetSize(100, 22)
    check:SetPoint("LEFT", bar, "LEFT", 0, 0)
    check:SetMotionScriptsWhileDisabled(true)
    check:SetScript("OnClick", function()
        CheckClicked()
        Update()
    end)
    bar.check = check
    bar.progress = Text(bar)
    bar.progress:SetPoint("LEFT", check, "RIGHT", 8, 0)
    bar.progress:SetWidth(54)

    local nextButton = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    nextButton:SetSize(200, 22)
    nextButton:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
    nextButton:SetMotionScriptsWhileDisabled(true)
    nextButton:SetScript("OnClick", NextClicked)
    bar.next = nextButton

    bar.line = Text(bar)
    bar.line:SetPoint("LEFT", bar.progress, "RIGHT", 6, 0)
    bar.line:SetPoint("RIGHT", nextButton, "LEFT", -10, 0)

    Tip(check, "Check now", function()
        local lines = { "Searches each item of your running auctions once at the AH, one after another through the search queue the sniper shares, so Undercut and Ahead are fresh without a deep scan. Its progress shows next to it; a second click stops it. Items whose \"of the ...\" variants share their listings are left out." }
        local why = not S.check and Blocked()
        if why then lines[#lines + 1] = RED .. why .. "|r" end
        return lines
    end)
    Tip(nextButton, "Cancel next undercut", function()
        local lines = { "Cancels one auction per click: the first row of the list as shown that is undercut (by a view younger than an hour) and too slow to sell in its time (Sells in: Ahead and its units at the rate the item sold lately, longer than its time left). Rows that still sell in time, or whose rate or time left is not known, are left. A bid on it asks once more. The deposit is not returned." }
        local why = Blocked() or (S.cancel and "A cancel is on its way: one at a time.")
        if why then
            lines[#lines + 1] = RED .. why .. "|r"
        else
            local row, none = NextUndercut()
            if row then
                lines[#lines + 1] = WHITE .. "Next: " .. Name(row.key) .. " x" .. FM.FormatCount(row.units) .. " at "
                    .. FM.FormatMoney(row.unit) .. "|r"
            else
                lines[#lines + 1] = ORANGE .. none .. "|r"
            end
        end
        return lines
    end)
    bar:Hide()
    S.bar = bar
    return bar
end

-- The bar shows on the Auctions tab only
function FM.AuctionsShowBar(f, on)
    local bar = S.bar
    if not bar then return end
    bar:SetShown(on and true or false)
    if on then Update() end
end

---------------------------------------------------------------- events

-- The cancel on its way ended (ok, or why not)
local function CancelEnded(ok, why)
    local c = S.cancel
    S.cancel = nil
    if not c then return end
    if ok then
        Note("Cancelled " .. Name(c.key) .. " x" .. FM.FormatCount(c.units) .. ": the units come back by mail.", GREEN)
    else
        Note("Failed to cancel " .. Name(c.key) .. ": " .. why, RED)
    end
    Update()
end

FM.On("AUCTION_CANCELED", function(auctionID)
    local c = S.cancel
    if c and IsNumber(auctionID) and auctionID == c.id then CancelEnded(true) end
end)

FM.On("AUCTION_HOUSE_SHOW_ERROR", function(err)
    if not S.cancel then return end
    local text
    if AuctionHouseUtil and AuctionHouseUtil.GetErrorText then
        local ok, value = pcall(AuctionHouseUtil.GetErrorText, err)
        if ok and type(value) == "string" and not FM.IsSecret(value) then text = value end
    end
    CancelEnded(false, text or "the AH said no.")
end)

FM.On("AUCTION_HOUSE_CLOSED", function()
    if S.cancel then CancelEnded(false, "the Auction House closed before it answered.") end
    if S.check then
        S.check = nil
        Note("Check now stopped: the Auction House closed.", ORANGE)
    end
    S.armed = nil
    Update()
end)

for _, event in ipairs({ "AUCTION_HOUSE_SHOW", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" }) do
    FM.On(event, Update)
end

-- Check now's steps and the cancel's wait (every TICK), the buttons' states once a second while the bar shows
local function Tick()
    local changed = Step()
    if S.cancel and GetTime() - S.cancel.at > CANCEL_WAIT then
        CancelEnded(false, "no answer from the AH in " .. CANCEL_WAIT .. " seconds.")
    end
    S.since = (S.since or 0) + TICK
    if changed or S.since >= REDRAW then
        S.since = 0
        Update()
    end
end
FM.AuctionsCancelTick = Tick -- for the tests

local elapsed = 0
local clock = CreateFrame("Frame")
clock:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < TICK then return end
    elapsed = 0
    Tick()
end)
