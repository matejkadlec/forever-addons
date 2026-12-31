local _, FM = ...

-- The Buying tab's price checks: what is asked for in the search queue and when (Drive), and what another tab shows here
-- (what the files of ui/buy/ share: its first one, Rows.lua)

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring

local BP = FM.BuyParts
local QUEUE_KEEP, RECHECK, U, Settings, ListId = BP.QUEUE_KEEP, BP.RECHECK, BP.U, BP.Settings, BP.ListId
local SearchText, SetSearchText, UpdateBar, Shown = BP.SearchText, BP.SetSearchText, BP.UpdateBar, BP.Shown
local Refresh, AskId, Searched, PriceOf, WholeShown = BP.Refresh, BP.AskId, BP.Searched, BP.PriceOf, BP.WholeShown
local Select, Touch = BP.Select, BP.Touch
local SelectedRow = BP.SelectedRow

local LIST_AGAIN = 2 -- seconds between two searches of the selected item that only bring its list back

---------------------------------------------------------------- the queue

-- Asks the search queue for an item for the tab (selected: the selected row, which somebody waits for; else in the
-- background). anew: the last answer does not count as the check; bonus: of a row of one variant
local function Ask(key, selected, anew, bonus)
    if not (type(key) == "string" and FM.ahOpen and FM.SearchRequest) then return false end
    if not selected and FM.SearchRequestState(key, "buy", bonus) then return false end
    local kind, told = FM.SearchKind(key, nil, bonus ~= nil)
    -- (the first batch of a longer list the row is priced from stays until the new answer comes, as on Selling: FRV-1040)
    local shown, at = Searched(key, bonus)
    if not FM.SearchRequest(key, kind, "buy", selected, told, anew, bonus) then return false end
    local since = FM.SearchAskTime(key, bonus)
    U.askedT[AskId(key, bonus)] = shown and shown.partial and at < since and at or since
    return true
end

-- The tab's requests leave the search queue (background: Check all's only); their items count as never asked, unless an
-- answer came since
local function DropRequests(background)
    U.all, U.allSent = nil, nil
    if FM.SearchRequestDrop then FM.SearchRequestDrop("buy", background) end
    for id, t in pairs(U.askedT) do
        local key, bonus = id:match("^([^|]+)|?(.*)$")
        bonus = bonus ~= "" and bonus or nil
        local _, at = Searched(key, bonus)
        if not (at and at >= t) and not FM.SearchRequestState(key, "buy", bonus) then U.askedT[id] = nil end
    end
end

-- The selected row is checked, unless its live price is younger than a minute; always while it is not clear what the last
-- purchase of the item did (Recheck goes on then), while the client's list is another item's, or anew
local function CheckSelected(anew)
    local row = SelectedRow()
    if not row then return end
    local p, at = PriceOf(row.key, row.bonus)
    U.tried, U.first = { id = row.id, of = FM.HouseR().last }, nil
    local undecided = FM.PurchaseUndecided(row.key) ~= nil
    local lost = at ~= nil and p.kind == "i" and not FM.ListShows(row.key, row.bonus) -- (the client's list is another item's)
    -- a list from before your purchase, post or cancel. An auction bought is off it by its ID: Buy does not wait for a new one
    local old = at and FM.ListingsOld(row.key, row.bonus, p)
    old = old ~= nil and old ~= false and not (old == "purchase" and p.kind == "i")
    if at and FM.Now() - at < FM.PRICE_FRESH and not (undecided or lost or old or anew) then return end
    U.recheckAt = undecided and GetTime() + RECHECK or nil
    if Ask(row.key, true, undecided or lost or old or anew, row.bonus) then U.first = { id = row.id, at = at, since = GetTime() } end
end

-- Whether the selected row lost its live price since its check: a newer snapshot came (a deep scan, the feed), so it is
-- checked once more. Never twice for one snapshot, also when the AH does not answer
local function PriceLost()
    local tried, last = U.tried, FM.HouseR().last
    if not tried or tried.id ~= U.selected or tried.of == last then return false end
    local row = SelectedRow()
    if not row then return false end
    tried.of = last
    local _, at = PriceOf(row.key, row.bonus)
    return at == nil
end

-- Where an item is in Check all (FM.BuyCheckAllNext): its check ended, or any search answered it, since the click; one that
-- waits tells what for
local function AllState(id)
    local all = U.all
    local key, bonus = all.asks[id].key, all.asks[id].bonus
    local state, why = FM.SearchRequestState(key, "buy", bonus)
    if state then
        if state == "queued" and why ~= "answer" and why ~= "throttle" then all.waits = all.waits or FM.SearchRequestText(key, "buy", bonus) end
        return "running"
    end
    local ended = FM.SearchRequestEnded(key, "buy", bonus)
    if ended and ended.at >= all.at then return "done" end
    local _, liveT = Searched(key, bonus)
    return liveT and liveT >= all.t and "done" or nil
end

-- Check all goes on: its next items into the search queue; over once every one had its check, or with another list
local function DriveAll()
    local all = U.all
    if all.list ~= ListId() then return DropRequests(true) end
    local waited = all.waits
    all.waits = nil
    local free = QUEUE_KEEP - FM.SearchRequestCount("buy")
    local ids, left = FM.BuyCheckAllNext(all.keys, U.asks, AllState, free)
    for _, id in ipairs(ids) do Ask(all.asks[id].key, false, nil, all.asks[id].bonus) end
    if left == 0 then U.all = nil end
    if left == 0 or all.waits ~= waited then Refresh() end
end

-- Whether a check of the selected item somebody waits for is not over (one in the background may wait for the tab itself)
local function Waits(bonus)
    local state = FM.SearchRequestState(U.selKey, "buy", bonus)
    return state ~= nil and (state == "sent" or state == "reading" or FM.SearchRequestAsked(U.selKey, "buy", bonus))
end

-- The selected row's item is checked until it is clear what its last purchase did (FM.PurchaseUndecided): from the moment a
-- list can tell, every RECHECK seconds (sooner after a click by which nothing was asked). The variant that
-- was clicked is asked for when the row is of another one
local function Recheck()
    local m = U.selKey and FM.PurchaseUndecided(U.selKey)
    local now = GetTime()
    if not m or now < m.at or (U.recheckAt and now < U.recheckAt) then return end
    local untaken = m.how == "nottaken" or m.how == "unknown"
    local bonus = untaken and FM.ListBonus(m.key, m.p.variant) or U.selBonus and m.bonus or nil
    if Waits(bonus) then return end
    if Ask(U.selKey, true, true, bonus) then U.recheckAt = now + (untaken and LIST_AGAIN or RECHECK) end
end

-- The client's list is another item's while Buy or Bid is for an auction (U.lost, DrawBar): the row is searched again at once,
-- while the tab keeps the list (FM.ListHeldBy). Up to stays: nobody asked for a new price
local function KeepList()
    local lost, now = U.lost, GetTime()
    if not lost or lost.key ~= U.selKey or U.sent or FM.ListHeldBy() ~= "buy" then return end
    if FM.PurchasePending() or FM.PurchaseUndecided(lost.key) or Waits(U.selBonus) or Waits(lost.bonus) then return end
    if U.listAt and now - U.listAt < (FM.SearchRequestFailed(lost.key, "buy", lost.bonus) and RECHECK or LIST_AGAIN) then return end
    local _, at = PriceOf(U.selKey, U.selBonus)
    if Ask(lost.key, true, true, lost.bonus) then
        U.listAt = now
        U.first = { id = U.selected, at = at, since = now, ask = lost.bonus, quiet = true }
    end
end

-- The selected row's list is from before something you did to the item (a purchase anywhere, a post, a cancel): it is asked
-- for again at once, and a few times more while no answer comes (FM.TouchedDue). What a purchase of the tab asks for itself
-- (U.again) goes first
local function AskTouched()
    local key, bonus = U.selKey, U.selBonus
    if not key or U.again[AskId(key, bonus)] or FM.PurchasePending() or FM.PurchaseUndecided(key)
        or FM.SearchRequestState(key, "buy", bonus) then return end
    local p, at = PriceOf(key, bonus)
    if at and FM.TouchedDue(key, bonus, p) then Ask(key, true, true, bonus) end
end

-- Every half second while the tab shows at the AH: what you asked for goes into the search queue (the row another tab
-- sent, Check all) and the item of a purchase; hidden, its requests that have not gone out leave the queue, and a price
-- that waits for your second click is given up. Nothing starts by time (FRV-729)
local function Drive()
    local shown = FM.ahOpen and Shown()
    if not shown then
        if U.shown then
            U.resume = U.sent or U.first ~= nil
            DropRequests()
            FM.PurchaseStop()
        end
        U.shown, U.sent, U.first, U.again = false, nil, nil, {}
        return
    end
    if not (U.shown or U.all) then Touch() end
    U.shown = true
    if U.resume or PriceLost() then U.resume, U.sent = nil, true end
    if U.sent then
        U.sent = nil
        CheckSelected()
        UpdateBar()
    end
    for id, again in pairs(U.again) do
        -- (the answer the tab has does not count: it lists what was bought or could not be)
        if GetTime() >= again.at and not FM.SearchRequestState(again.key, "buy", again.bonus) then
            U.again[id] = nil
            Ask(again.key, again.key == U.selKey and again.bonus == U.selBonus, true, again.bonus)
        end
    end
    BP.NameListings()
    BP.KeepLoaded()
    AskTouched()
    Recheck()
    KeepList()
    if U.allSent then FM.BuyCheckAll() end
    if U.all then DriveAll() end
    -- a search's answer on All items is scrolled to its end, and the AH has more
    local T = FM.TableUI
    if ListId() == "search" and not WholeShown() and FM.BuyBrowseState(SearchText()) == "more" and T.ListAtEnd and T.ListAtEnd({ id = "buy" }, U.page) then
        FM.BuyBrowseMore()
    end
end
FM.BuyDrive = Drive -- for the tests

-- Check all (its button; Favorites' "Search all at the AH"): every row of the list shown once; while it runs: stops it
function FM.BuyCheckAll()
    U.allSent = nil
    if U.all then
        DropRequests(true)
    elseif not WholeShown() then -- (thousands of searches)
        local keys, seen = {}, {}
        for _, row in ipairs(U.rows) do
            local id = AskId(row.key, row.bonus)
            if not seen[id] then
                seen[id] = { key = row.key, bonus = row.bonus }
                keys[#keys + 1] = id
            end
        end
        if not (keys[1] and FM.ahOpen) then return end
        FM.ListRelease("buy") -- (your own click: these searches go first)
        U.all = { keys = keys, asks = seen, at = GetTime(), t = FM.Now(), list = ListId() }
        DriveAll()
    end
    UpdateBar()
    Refresh()
end

-- A list chosen, a search or a selection sent: the tab's waiting requests go, it starts from its first row
local function ListChanged()
    DropRequests()
    Select(nil)
    if FM.TableFromTop then FM.TableFromTop("buy") end
    Refresh()
end

local function SetList(id)
    if not FM.BuyListName(id) then return end
    Settings().buyList = id
    -- another list than All items: the search box empties (its text would show All items again)
    if id ~= "search" then SetSearchText(nil) end
    ListChanged()
end
FM.BuySetList = SetList

-- What you type on the bar for a row of a named list is kept with the list (FRV-500): field "need" or "upTo"
local function KeepWithList(field, value)
    local row = SelectedRow()
    if not (row and row.saved) then return end
    FM.BuyListSet(row.saved, field, value)
    Refresh()
end

-- A row was clicked: it is the bar's and the panel's row; at the AH it is checked unless it was within a minute
function FM.BuySelect(row)
    if not (row and row.key) then return end
    Touch()
    Select(row)
    local form, pending = U.form, FM.PurchasePending()
    if form and not form.upToSet and not (pending and pending.id_row == row.id) then
        form.held, form.upTo = nil, nil -- clicked again: the cheapest price now (not in the middle of its purchase)
    end
    U.said, U.pausedAt, U.sent = nil, nil, nil
    local deaf = FM.PurchaseDeaf(row.key)
    FM.PurchaseHear(row.key)
    CheckSelected(deaf)
    Refresh()
end

function FM.BuyIsSelected(row)
    return row ~= nil and row.id ~= nil and row.id == U.selected
end

-- Why the tab cannot show now: "hidden" (FM.BuyTabOn: Settings > Tabs) or "closed" (the AH), nil when it can
local function CannotShow()
    if not FM.BuyTabOn() then return "hidden" end
    if not FM.ahOpen then return "closed" end
    return nil
end

-- The tab opened on one of its lists from its first row, the search box empty
local function ShowOn(listId)
    Touch()
    Settings().buyList = listId
    SetSearchText(nil)
    Select(nil)
    U.said = nil
    DropRequests()
    if FM.TableFromTop then FM.TableFromTop("buy") end
    FM.OpenTable("buy") -- selects its tab in the Auction House window
end

-- A row's shopping list as the Selection list, the tab shown (a click on the row, its menu's "Show on Buying tab"). Returns
-- false and why ("hidden", "closed") when it cannot show
function FM.BuyShowSelection(title, keys, pick)
    local why = CannotShow()
    if why then return false, why end
    FM.BuySetSelection(title, keys, pick)
    U.want = "selection"
    ShowOn("selection")
    return true
end

-- A pick's group of the Plan list, its first row with something to buy selected (a click on the pick, FRV-503). Returns
-- false and why ("hidden", "closed", "none": the plan shown has no AH purchase of it, as one out of its scope)
function FM.BuyShowPlan(key)
    local why = CannotShow()
    if why then return false, why end
    local id = "pick:" .. tostring(key)
    for _, group in ipairs(FM.BuyGroups("plan")) do
        if group.id == id then
            U.want = id
            ShowOn("plan")
            return true
        end
    end
    return false, "none"
end

-- One of the tab's lists as it is; checkAll: with Check all (Favorites' "Search all at the AH")
function FM.BuyShowList(id, checkAll)
    local why = CannotShow()
    if why then return false, why end
    ShowOn(id)
    U.allSent = checkAll
    return true
end

-- The tab keeps the client's list while it shows an item sold per auction that a click can buy
FM.ListHolder("buy", function()
    local key = U.selKey
    return key ~= nil and Shown() and not (FM.PurchaseBlocked() or FM.PurchaseDeaf(key))
        and (U.selBonus ~= nil or FM.SearchKind(key) == "i")
end)

-- Another item was searched: Buy goes off, and the row is searched again while the tab keeps the list
FM.OnListTaken(function()
    if not (U.selKey and Shown()) then return end
    UpdateBar()
    KeepList()
end)

-- Handed on to the files after this one
BP.Ask, BP.Drive, BP.SetList, BP.KeepWithList, BP.CannotShow = Ask, Drive, SetList, KeepWithList, CannotShow
BP.ShowOn, BP.Recheck, BP.KeepList = ShowOn, Recheck, KeepList
