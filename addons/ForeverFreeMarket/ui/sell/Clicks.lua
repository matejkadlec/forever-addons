local _, FM = ...

-- What a click does on Selling: a row, a line of the listings panel, Post and Confirm; the check of a row's price
-- (what the files of ui/sell/ share: the first of these, Rows.lua)

local type = type
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local math_min = math.min

local SP = FM.SellParts
local RED, ORANGE, PAGE_WAIT, Page, Shows, S, Name = SP.RED, SP.ORANGE, SP.PAGE_WAIT, SP.Page, SP.Shows, SP.S, SP.Name
local IdOf, Held, Stack, Location, Kind, AskedSince, FreshAge = SP.IdOf, SP.Held, SP.Stack, SP.Location, SP.Kind, SP.AskedSince, SP.FreshAge
local Hours, RowOf, Holds, MaxUnits, TakesBid, StartCheck, Note = SP.Hours, SP.RowOf, SP.Holds, SP.MaxUnits, SP.TakesBid, SP.StartCheck, SP.Note
local ConfirmStillHolds, PostState, PriceUnder, UpdateBar = SP.ConfirmStillHolds, SP.PostState, SP.PriceUnder, SP.UpdateBar
local BUSY, Turn, YesTexts = SP.BUSY, SP.Turn, SP.YesTexts

-- Why the click that just came did nothing: the bar says it before anything else, for a moment. color: orange without one
local function Word(text, color)
    S.word = text and { text = text, color = color, at = GetTime() } or nil
    if text then UpdateBar() end
end

-- Your last click on Selling (GetTime), now while you type in its bar: the tab's Post is kept free for the next one
-- (scan/OwnedList.lua)
local clickedAt = 0
local function Clicked() clickedAt = GetTime() end
function FM.SellClickedAt()
    local bar, money = S.bar, FM.MoneyInput
    if bar and bar:IsVisible() and (bar.units:HasFocus() or money and money.Focused(bar.price)) then Clicked() end
    return clickedAt
end

-- Asks the AH for the listings of a row's item now (through the queue the sniper shares); anew: a new search, also when the
-- price is fresh (Refresh)
local function Check(id, anew)
    local h = Held(id)
    if not (h and FM.ahOpen and FM.SearchRequest) then return end
    local key, loc = h.key, Location(id)
    -- (the first batch the row is priced from stays until the new answer comes)
    local since, part = AskedSince(key), FM.livePartial and FM.livePartial[key]
    local keep = anew and since and part and part.t >= since and FreshAge(id, true) ~= nil
    -- the AH's own key of the bag item, which its search asks for (FRV-744); a variant's is the only one the AH answers
    -- (FRV-759)
    local bonus = h.variants and h.bonus or nil
    S.asked, S.await = { key = key, t = keep and part.t or FM.Now() }, nil
    StartCheck(id, key, bonus)
    local kind, told = FM.SearchKind(key, loc)
    local ah = C_AuctionHouse
    if loc and ah and ah.GetItemKeyFromItem and FM.LearnItemKey then
        local ok, itemKey = pcall(ah.GetItemKeyFromItem, loc)
        if ok then FM.LearnItemKey(itemKey, h.bonus) end
    end
    FM.SearchRequest(key, kind, "sell", true, told, anew and not FM.SearchRequestState(key, "sell", bonus), bonus) -- the row looked at goes first (FRV-97)
    S.asked.t = math_min(S.asked.t, FM.SearchAskTime(key, bonus)) -- (another asker's search on its way is this one's too)
end

-- Another row is the bar's: its form, and what waited for the old one, start again
local function Choose(id, keepNote)
    Clicked()
    if S.selected == id then return end
    S.selected = id
    local waited = S.confirm
    S.form, S.armed, S.confirm, S.await, S.shown, S.movedAt, S.check, S.word, S.yes = nil, nil, nil, nil, nil, nil, nil, nil, nil
    if keepNote then return end
    Note(waited and "The post of " .. waited.name .. " waited for Confirm: it was not made." or nil, ORANGE)
end

-- A row was clicked (its id): it is the post bar's row; at the AH its price is checked (a search) unless it is fresh. With
-- Refresh and the next row after a post the only ways a check of the tab starts (FRV-729)
function FM.SellSelect(id)
    Choose(id)
    if not FreshAge(id) then Check(id) end
    if FM.RefreshTable then FM.RefreshTable(Page()) else UpdateBar() end
end

-- Whether the list has the row of an id now; one removed from Selling counts: it is asked for by hand
local function Listed(id)
    S.probe = id
    local there = false
    for _, row in ipairs(FM.TableRowsOf("sell", nil, Page()) or {}) do there = there or row.id == id end
    S.probe = nil
    return there
end

-- Whether a row removed from Selling (FRV-1342) shows all the same: you right-clicked the item in your bags (S.opened, its key),
-- and no other row was selected since
function FM.SellOpened(row)
    return row.id == S.probe or S.opened == row.key and row.id == S.selected
end

-- An item of your bags was given to the AH's Sell page (FRV-733): its row is the bar's, as after a click on it, whether the
-- tab shows or not. Blizzard's page searches the item itself, so its answer prices the row; when none came in PAGE_WAIT
-- seconds the tab checks it, as long as it shows. An item without a row in the table (it can't be sold, or is filtered out)
-- selects nothing. back: Selling comes to the front in place of Blizzard's page (FRV-808, FRV-1231), with the item's row also
-- when its search hid it; without it nothing opens or switches
function FM.SellSelectLink(link, back)
    local key = FM.KeyFromLink(link)
    if not key or not (FM.MarketEnabled() and FM.TableRowsOf) then return false end
    local id = IdOf(key, link)
    if not Listed(id) then
        -- the search typed on Selling hides it: the item asked for wins over it
        local page = back and Page()
        if not (page and page.search.sell) then return false end
        local typed = page.search.sell
        page.search.sell = nil
        if not Listed(id) then
            page.search.sell = typed
            return false
        end
    end
    S.opened = FM.SellRemoved(key) and key or nil
    Choose(id)
    if not FreshAge(id) then
        local await = { id = id }
        S.asked, S.await = { key = key, t = FM.Now(), page = true }, await
        local h = Held(id)
        StartCheck(id, key, h and h.variants and h.bonus or nil, true)
        C_Timer.After(PAGE_WAIT, function()
            if S.await ~= await then return end
            S.await = nil
            if not FreshAge(id) then
                -- (away from the page: the check waits until it shows, FM.SellShowBar)
                if Shows() then Check(id) elseif S.check then S.check.late = true end
            end
            UpdateBar()
        end)
    end
    if back then FM.AHTabSelect("sell") end
    if Shows() then
        FM.RefreshTable(Page())
        FM.TableShowRow(id, Page())
    end
    return true
end

-- A click on a line of the listings panel: the bar's price, as if typed. Not while a post waits for its Confirm: the bar says so
function FM.SellLineClick(line)
    Clicked()
    local form, row = S.form, RowOf(S.selected)
    if not (line and form and row and form.id == row.id) then return false end
    if S.confirm then
        Word("The price stays while the post waits for Confirm. Another row drops that post.")
        return false
    end
    local price = PriceUnder(row, line)
    if not price then return false end
    -- (somebody else's price, not one you typed: under what the units cost you it is asked about, FRV-1232)
    form.price, form.priceSet, form.typed, S.armed = price, true, nil, nil
    -- a box being typed into would keep its old number
    for _, box in ipairs(FM.MoneyInput and S.bar and FM.MoneyInput.Boxes(S.bar.price) or {}) do box:ClearFocus() end
    UpdateBar()
    return true
end

-- What a click on a line of the panel does, or why it does nothing; short: without what a click does (Shift is not held)
function FM.SellLineTip(line, short)
    local row = RowOf(S.selected)
    if line.ghost then return "The AH lists it but did not find it at your clicks on Buying: no price goes by it." end
    local price = row and PriceUnder(row, line)
    if not price then return "Other \"of the ...\" variants of this item: not what this row sells." end
    if short then return nil end
    if line.state == "own" then return FM.GuideHint("sell.listing", "list at your own price") end
    return FM.GuideHint("sell.listing", price == line.unit and "list at this price" or nil)
end

function FM.SellIsSelected(row)
    return row ~= nil and row.id ~= nil and row.id == S.selected
end

-- The row after a post's: the next one in the list as shown (its search and sort) that has units to post and a price (one the
-- price rule names none for is posted only when you select it, FRV-1024), else the one before
-- it, else its own when some of it is left, else the first of the list; it is searched at once. Never one removed from Selling
-- (FRV-1342). list: the rows it is the next one of, as shown without one
local function SelectNext(id, list)
    list = list or FM.TableRowsOf and FM.TableRowsOf("sell", nil, Page()) or {}
    local at = 0
    for i, row in ipairs(list) do
        if row.id == id then at = i end
    end
    local nextID
    for _, row in ipairs({ list[at + 1] or false, list[at - 1] or false, list[at] or false, unpack(list) }) do
        if row and not row.why and not FM.SellRemoved(row.key) and row.units > FM.SellOnWay(row.id) then
            nextID = row.id
            break
        end
    end
    S.selected, S.form, S.armed, S.await, S.shown, S.movedAt, S.check, S.yes = nextID, nil, nil, nil, nil, nil, nil, nil
    if S.selected and not FreshAge(S.selected) then Check(S.selected) end
end

-- Items were put on Selling's list (the row menu, its dialog): the bar's row, when it is one of them, gives way to the next
-- (list: the rows shown before)
local function Grew(list)
    local id = S.selected
    local key = id and id:match("^[^/]+")
    if not key or not FM.SellRemoved(key) then return end
    local waited = S.confirm
    S.opened, S.confirm, S.word = nil, nil, nil
    if Shows() then SelectNext(id, list) else S.selected, S.form = nil, nil end
    if waited then Note("The post of " .. waited.name .. " waited for Confirm: it was not made.", ORANGE) end
end
function FM.SellListGrew() Grew(S.before) end

-- "Remove from Selling tab" in a row's menu (FRV-1342): its item leaves Selling, all its "of the ..." variants with it
function FM.SellRemove(row)
    Clicked()
    S.before = FM.TableRowsOf("sell", nil, Page())
    FM.ItemListAdd("sell", row.key)
    S.before = nil
    FM.Print(Name(row.key) .. " removed from Selling. Show ignored brings it back.")
end

-- Your yes in the window of Check price (ui/sell/Ask.lua) is the bar's from now on: its button posts exactly that, once
-- (FRV-1326). blocked: the game did not let the window's own click post it
local function Agree(yes, blocked)
    yes.blocked = blocked
    S.yes, S.armed = yes, nil
    Turn() -- (a double click on Confirm does not post it)
    local _, line = YesTexts(yes)
    Word(line)
end

-- The client did not take the call of a post (scan/AHClicks.lua): nothing was asked, its row can be posted again at once
local function NotTaken(post)
    FM.SellNotTaken(post)
    S.sentAt = nil
    if S.selected == post.id and S.form and S.form.id == post.id then
        S.form.units = post.units -- (the bar had taken them off as on their way)
        if post.yes then
            S.yes, post.yes.blocked = post.yes, nil
            Turn()
        end
    end
    if FM.RefreshTable then FM.RefreshTable() end
    UpdateBar()
end

-- The call of a post went out: the bar goes on to the next row at once, your bags tell what becomes of it. mark: the AH's
-- events before the call. While none of them told yet that the client took it, the row stays the bar's until the next frame:
-- then it was not taken. readings: what the client had loaded before the call (R.clickLog, scan/AHClicks.lua)
local function Sent(post, mark, readings)
    S.sentAt, S.confirm = GetTime(), nil
    FM.SellSent(post)
    if FM.AHCallTaken(mark) then
        FM.LogClick("p", post.key, nil, true, readings)
        SelectNext(post.id)
    else
        C_Timer.After(0, function()
            local taken = post.gone or FM.AHCallTaken(mark)
            FM.LogClick("p", post.key, nil, taken, readings)
            if not taken then return NotTaken(post) end
            if S.selected ~= post.id then return end
            SelectNext(post.id)
            UpdateBar()
        end)
    end
    if C_Timer and C_Timer.After then C_Timer.After(FM.SELL_SENT_WAIT, function() FM.SellUpdateBar() end) end
    if FM.RefreshTable then FM.RefreshTable() end
    UpdateBar()
end

-- Blizzard's popup for a post warning: its Accept would confirm only Blizzard's own pending post, so ours never shows it
local function HideBlizzardWarning()
    if StaticPopup_Hide then pcall(StaticPopup_Hide, "AUCTION_HOUSE_POST_WARNING") end
    local ahFrame = _G.AuctionHouseFrame
    if type(ahFrame) == "table" and type(ahFrame.SetDialogOverlayShown) == "function" then
        pcall(ahFrame.SetDialogOverlayShown, ahFrame, false)
    end
end

-- The game blocks a call it does not count as a click's, with an event inside the call; the call then returns as if nothing
-- was wrong (docs/forever-api-notes.md). S.posting: the name of the item whose call runs
local function OnBlocked(addon)
    if addon == FM.ADDON_FULL_NAME and S.posting then S.blocked = true end
end
FM.On("ADDON_ACTION_BLOCKED", OnBlocked)
FM.On("ADDON_ACTION_FORBIDDEN", OnBlocked)

-- Whether the game blocked the call of a post that just ran. One the client sent or kept is out, whatever else was blocked
-- meanwhile: it must not be offered again
local function WasBlocked(mark)
    local blocked = S.blocked
    S.blocked = nil
    return blocked and not (FM.AHEventSince(mark, "s") or FM.AHEventSince(mark, "q")) or false
end

-- Posts what the bar holds: from the click on Post, or on Confirm of the window that asks about its price (ui/sell/Ask.lua:
-- yes = what it shows)
local SendPost

-- The button's click (a hardware event: PostCommodity / PostItem and their confirms are HasRestrictions)
local function PostClicked()
    Clicked()
    local kind, _, why, color = PostState()
    -- the button looked enabled, or it changed under the pointer: said, never nothing
    if kind == "off" then return Word(why:find(BUSY, 1, true) and FM.AH_BUSY_CLICK or why, color) end
    if kind == "check" then return Word("Not posted: change the price, or right-click Check price.") end
    S.word = nil
    local id = S.selected
    if kind == "armed" then
        local form = S.form
        S.armed = { id = id, price = form.price, units = form.units, duration = form.duration,
            bid = TakesBid(Kind(form.key, Location(id))) and form.bid or nil, at = GetTime() }
        Turn() -- (a double click does not answer it)
        UpdateBar()
        return
    end
    local ah = C_AuctionHouse
    if kind == "confirm" then
        -- the stack the post was made for, still in its slot with its units (the bags may have changed)
        if not ConfirmStillHolds() then
            UpdateBar()
            return
        end
        local c = S.confirm
        local fn = c.kind == "c" and ah.ConfirmPostCommodity or ah.ConfirmPostItem
        local mark, readings = FM.AHTrafficMark(), FM.ClickReadings(c.key, c.link)
        S.posting, S.blocked = c.name, nil
        local ok, err = pcall(fn, unpack(c.args, 1, c.n))
        S.posting = nil
        if WasBlocked(mark) then
            FM.LogClick("p", c.key, nil, false, readings)
            FM.PostNotSent(c.logged)
            S.confirm, S.yes = nil, c.yes
            Note("Failed to post " .. c.name .. ": the game blocked the click.", RED)
            UpdateBar()
            return
        end
        if not ok then
            S.confirm = nil
            Note("Failed to confirm the post: " .. tostring(err), RED)
            UpdateBar()
            return
        end
        HideBlizzardWarning()
        Sent(c, mark, readings)
        return
    end
    SendPost()
end
FM.SellPostClicked = PostClicked -- for the tests

-- Nothing is drawn, shown, hidden or switched on or off before the call: the game did not take Confirm's click for one while
-- its window closed first (FRV-1326)
function SendPost(yes)
    local id, ah = S.selected, C_AuctionHouse
    local held, form = Held(id), S.form
    local key, loc = held.key, Location(id)
    local name = held.name or Name(key)
    if not loc then
        Note("Failed to post " .. name .. ": it is no longer in your bags.", RED)
        UpdateBar()
        return
    end
    local okValid, valid = pcall(ah.IsSellItemValid, loc, false)
    if not (okValid and valid) then
        Note("Failed to post " .. name .. ": the AH does not take it.", RED)
        UpdateBar()
        return
    end
    -- the slot read before the bags last changed may hold another item now (review round 4)
    local stack = Stack(held)
    local variantLink = held.variants and form.link or nil
    if not (stack and Holds(loc, key, nil, variantLink, stack.bag, stack.slot)) then
        S.holdings = nil
        Note("Your bags changed: click Post again.", ORANGE)
        UpdateBar()
        return
    end
    local itemKind = Kind(key, loc)
    local units = math_min(form.units, MaxUnits(id, loc))
    local bid = TakesBid(itemKind) and form.bid or nil
    local args, n, fn
    if itemKind == "c" then
        args, n, fn = { loc, form.duration, units, form.price }, 4, ah.PostCommodity
    else
        args, n, fn = { loc, form.duration, units, bid, form.price }, 5, ah.PostItem
    end
    S.armed = nil
    local mark, readings = FM.AHTrafficMark(), FM.ClickReadings(key, variantLink)
    local logged = FM.PostLogged()
    S.posting, S.blocked = name, nil -- the warning event may come during the call itself
    local ok, needs = pcall(fn, unpack(args, 1, n))
    S.posting = nil
    logged = FM.PostLogged() ~= logged and FM.PostLogged() or nil -- (the log's own hook ran within the call, blocked or not)
    if WasBlocked(mark) then
        FM.LogClick("p", key, nil, false, readings)
        FM.PostNotSent(logged)
        if yes then
            S.askBlocked = true -- until /reload Confirm hands its yes to the bar without this call
            return Agree(yes, true)
        end
        Note("Failed to post " .. name .. ": the game blocked the click.", RED)
        UpdateBar()
        return
    end
    if not ok then
        Note("Failed to post " .. name .. ": " .. tostring(needs), RED)
        UpdateBar()
        return
    end
    local post = { id = id, key = key, bonus = held.variants and held.bonus or nil, name = name, link = variantLink,
        bag = stack.bag, slot = stack.slot, kind = itemKind, args = args, n = n, units = units, price = form.price,
        duration = form.duration, hours = Hours(form.duration), bid = bid, yes = yes or S.yes, logged = logged }
    S.yes = nil -- (it was for one post)
    if not needs then return Sent(post, mark, readings) end
    S.confirm = post -- the next click confirms it; Blizzard's popup for it is hidden when it comes
    Turn() -- (a double click does not confirm it)
    HideBlizzardWarning()
    UpdateBar()
end

-- The Post button, nil before the page is made (the action key presses it, ui/ah/ActionKey.lua)
function FM.SellPostButton()
    return S.bar and S.bar.post
end

-- The game named the call of the post that just went only after it: nothing of it did, and its row is the bar's again
function FM.SellPostBlocked()
    local p = FM.SellNotSent()
    if not p then return end
    S.sentAt = nil
    Choose(p.id, true)
    if FM.RefreshTable then FM.RefreshTable() end
    UpdateBar()
end

-- Handed on to the files after this one
SP.Check, SP.PostClicked, SP.HideBlizzardWarning, SP.SendPost, SP.Clicked, SP.Word, SP.Agree = Check, PostClicked, HideBlizzardWarning, SendPost, Clicked, Word, Agree
