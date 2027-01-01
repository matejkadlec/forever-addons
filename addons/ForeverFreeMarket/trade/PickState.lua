local _, FM = ...

-- What happens to a pick of the plan shown: freezing and accepting it, its progress to its goal, completed and hidden
-- picks, and the plan made again in place for what came while a pass ran or after a search. The plan itself is
-- trade/picks/'s; the saved tables are its too (R.setPicks, R.frozenPicks), but R.hiddenPicks is this file's.
--
-- Accepted picks (FRV-626): a pick you act on (Add plan to sniper, Snipe materials..., a click that searches it at the
-- AH, Show on Buy tab, a purchase of what it buys, a craft of its product, its recipe learned, its item bought from the
-- vendor, a Stock pick's units listed) is accepted: frozen as by "Freeze this plan" (FRV-404: its target stays while the
-- rest of the plan updates) with pick.accepted = when, and its Amount shows its progress, "3/10" (FM.PickGoal). It is
-- completed at its target (FM.PickDone): then it takes no gold and no place of the plan, and leaves at the next new plan
-- ("Hide completed plans automatically", tablePicksHideDone) or when you hide it (FM.CompletePick).
-- A frozen pick's own fields: frozen, frozenAt, frozenNo (FM.NextFrozenNo), frozenT (the scan it shows),
-- frozenBought (units bought for it before boughtAt, until 1.166 before frozenAt, by item; boughtIn: in which times;
-- FM.KeepShares, FM.SyncPauses), boughtOut (the auctions among them, { key, t, n } each: an item sold per auction is
-- in no purchase log), accepted, menuFrozen (accepted after you froze it from the menu: a flip's amount stays, FRV-1124),
-- doneAt (first seen completed), goalBase (a flip's units done before what its buys now count), goalStart (when its count began)

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local math_max, math_min = math.max, math.min
local math_ceil = math.ceil
local math_floor = math.floor
local table_sort = table.sort
local table_remove = table.remove
local string_format = string.format

local EMPTY = {}

local function Busy()
    return FM.TradeBusy ~= nil and FM.TradeBusy() == true
end

-- The pick of an item in the plan shown (in it or out of scope), nil when there is none
local function Shown(key)
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
        if p.key == key then return p end
    end
    return nil
end

local function Refresh()
    if FM.RefreshTable then FM.RefreshTable() end
end

local function Name(key)
    return tostring(FM.GetName(key))
end

---------------------------------------------------------------- a pick's progress to its goal (FRV-626)

-- The recipe of a pick to learn is known now (by the character who learns it)
local function Known(pick)
    local sources = FM.Sources and FM.Sources()
    if type(sources) ~= "table" then return false end
    local mine = type(sources.byChar) == "table" and sources.byChar[pick.char or sources.me or FM.PlayerName()]
    local craft = type(mine) == "table" and mine[pick.key] or (not mine and sources.byKey and sources.byKey[pick.key]) or nil
    return type(craft) == "table" and craft.learned == true
end

-- How far a pick is: the units of its goal done and its target. The goal of each kind:
--   * Craft and sell, Craft and wait: the units of its product crafted since its plan (FRV-104, FM.PickProgress)
--   * Learn: its recipe learned (0 or 1 of 1); Level for: the same, one you know that waits for its station: a craft
--   * AH flip: its units bought at the AH; Vendor flip: its units bought from the vendor
--   * Stock, Stock wait: the units of it listed at the AH since its plan
-- The units can be more than the target; nil for a pick without an amount
function FM.PickGoal(pick)
    if type(pick) ~= "table" then return nil end
    if pick.kind == "level" and pick.learned then
        local from = tonumber(pick.goalFrom) or tonumber(pick.frozenAt)
        return from and FM.CraftedSince and FM.CraftedSince(pick.key, from, nil, true, pick.char) > 0 and 1 or 0, 1
    end
    if pick.kind == "learn" or pick.kind == "level" then return Known(pick) and 1 or 0, 1 end
    local target = tonumber(pick.amount)
    if not target then return nil end
    if pick.kind == "craft" or pick.kind == "wait" then
        local crafted, own = FM.PickProgress(pick)
        if crafted then return crafted, own end
        return 0, target
    end
    if pick.kind == "flip" then
        if pick.frozen then return (tonumber(pick.goalBase) or 0) + FM.FrozenFlipBought(pick, pick.key), target end
        local left = 0
        for _, b in ipairs(FM.PickBuysLeft(pick, true)) do
            if b.key == pick.key then left = left + b.ah end
        end
        return math_max(0, target - left), target
    end
    local since = tonumber(pick.goalFrom) or tonumber(pick.frozenAt)
    if not since then return 0, target end
    if pick.kind == "vendor" then
        return FM.VendorFlipBase(pick) + FM.VendorFlipBought(pick), target
    end
    return FM.PostedSince and FM.PostedSince(pick.key, since, pick.char) or 0, target
end

-- What the units of a pick's progress are, after "3 of 10" (the Amount tooltip)
FM.PICK_GOAL_TEXT = { craft = "crafted", wait = "crafted", learn = "recipe learned", level = "recipe ready to craft",
    flip = "bought at the AH", vendor = "bought from the vendor", stock = "listed at the AH" }

-- A frozen or accepted pick that reached its target
function FM.PickDone(pick)
    if type(pick) ~= "table" or not pick.frozen then return false end
    local done, target = FM.PickGoal(pick)
    return done ~= nil and target >= 1 and done >= target
end

---------------------------------------------------------------- the plan shown put right, soon
-- What has to change the plan shown while a pass runs (it waits for its end: trade/calc/Pass.lua calls FM.PicksSettle), and
-- the flips a search shows gone (FRV-625), a second after it: a purchase of yours then is no "gone" (its event and its
-- log line come with the search's). Only the rows concerned change (FRV-646, with Auto-refresh on too since FRV-673): a
-- flip that is gone leaves or shrinks, a pick you hid leaves, one you froze or added takes its place. The other picks
-- stay until the next plan

local todo = { plan = false, gone = {}, waiting = false, wait = nil }
local GONE_SETTLE = 1

-- "buy 10 up to 2s" with another number
local function Renumber(step, n)
    return (step:gsub("^(%l+) %S+", "%1 " .. FM.FormatCount(n), 1))
end

-- A frozen or accepted flip cut to what it has and what is still listed for it: have = the units it has and the search
-- shows, need = those its plan buys. Nothing left of it and nothing bought: it ends and the chat says so. Returns
-- whether anything changed
local function CutFlip(shown, have, need)
    local entry = FM.FrozenPickEntry(shown.key)
    local cut = math_floor((need or 0) - (have or 0))
    if not entry or cut < 1 then return false end
    local target = (tonumber(shown.amount) or 0) - cut
    if target < 1 then
        FM.SaveFrozenPick(shown.key, nil)
        FM.SaveSetPick(shown.key, nil) -- your number ends with it
        FM.Print(Name(shown.key) .. ": its cheap listings are gone from the AH, it left the plan.")
        return true
    end
    for _, p in ipairs({ shown, entry.pick }) do
        local was = math_max(1, tonumber(p.listUnits) or 1)
        local share = math_max(0, was - cut) / was
        local planned = 0
        for _, b in ipairs(type(p.buys) == "table" and p.buys or EMPTY) do
            if b.key == p.key then
                planned = planned + (b.ah or 0)
                b.ah = math_max(0, (b.ah or 0) - cut)
            end
        end
        local off = planned > 0 and (tonumber(p.invest) or 0) * math_min(cut, planned) / planned or 0
        p.invest, p.frozenNeed = (tonumber(p.invest) or 0) - off, p.frozenNeed and math_max(0, p.frozenNeed - off)
        p.amount, p.listUnits, p.batch = target, math_max(0, was - cut), math_max(0, (tonumber(p.batch) or was) - cut)
        if p.amountSet then p.amountWant, p.amountNote, p.amountWhy = target, nil, nil end
        for _, field in ipairs({ "expected", "deposit", "worst", "score", "brings" }) do
            if type(p[field]) == "number" then p[field] = p[field] * share end
        end
        -- (what a Dip was planned with: a later count of its depth starts from it, FRV-831)
        local plan = type(p.dip) == "table" and p.dip.plan
        if plan then plan.expected, plan.score = plan.expected * share, plan.score * share end
        for i, step in ipairs(type(p.steps) == "table" and p.steps or EMPTY) do
            if i == 1 then
                p.steps[i] = Renumber(step, math_max(0, planned - cut))
            elseif step:find("^list %d") then
                p.steps[i] = Renumber(step, p.listUnits)
            end
        end
        p.gone, p.liveState, p.more, p.noFlip, p.grown = nil, "confirmed", nil, nil, (p.grown or 0) > cut and p.grown - cut or nil
        if type(p.reasons) == "table" then
            table.insert(p.reasons, 1, { "n", "Cut to " .. FM.FormatCount(target) .. ": an AH search showed the rest of its cheap listings gone.", FM.COLOR.ORANGE })
        end
    end
    local set = FM.SetPickEntry(shown.key)
    if set then set.n = target end
    FM.FlipFollowed(shown.key) -- its gold and the units the sniper buys for it (FRV-1124)
    return true
end

local function Settle()
    local plan, gone, wait = todo.plan, todo.gone, todo.wait
    if not plan and next(gone) == nil and not wait then return end
    local trade = FM.trade
    if not (type(trade) == "table" and type(trade.picks) == "table") then
        todo.gone = {} -- (what you froze or added waits for the plan)
        return
    end
    todo.plan, todo.gone, todo.wait = false, {}, nil
    if wait then trade.pickWait = wait end
    if todo.added and type(trade.pickRemoved) == "table" then
        local removed = {}
        for key in pairs(trade.pickRemoved) do
            if not todo.added[key] then removed[key] = true end
        end
        trade.pickRemoved = removed
    end
    todo.added = nil
    local again = {}
    for _, pick in ipairs(trade.picks) do
        if pick.kind == "flip" and gone[pick.key] and not pick.hiddenNow then
            local state, _, have, need = FM.FlipLiveState(pick)
            if state ~= "gone" then
                FM.FlipSearched(pick.key) -- you bought them, or they are back
            elseif pick.frozen then
                plan = CutFlip(pick, have, need) or plan
            else
                again[#again + 1] = pick.key
            end
        end
    end
    if plan then FM.ReplanPicks() end
    for _, key in ipairs(again) do
        -- that pick alone; a number you set on it ends with its listings
        local shown = Shown(key) -- nil: it left the plan meanwhile (an item you ignored)
        local extra = shown and shown.extra
        if shown and not FM.FlipLower(shown) and FM.SetPickEntry(key) then
            FM.SaveSetPick(key, nil)
            FM.ReplanPicks(key, nil, extra)
        end
    end
    if next(gone) ~= nil then FM.FlipsJudged() end -- (what is listed then can still be more than it buys, FRV-1124)
end

-- The plan shown follows what waits for it: at a pass's end (atEnd, trade/calc/; what waits for its second waits
-- on) or once its second is over. False while a pass runs: its end calls again
function FM.PicksSettle(atEnd)
    if Busy() or (atEnd and todo.waiting) then return false end
    local ok, err = pcall(Settle)
    if not ok and geterrorhandler then geterrorhandler()(err) end
    return ok
end

-- A search shows a flip pick's units gone, or too few of them (FRV-625, FM.FlipSearched)
function FM.PickGone(key)
    todo.gone[key] = true
    if todo.waiting then return end
    todo.waiting = true
    C_Timer.After(GONE_SETTLE, function()
        todo.waiting = false
        FM.PicksSettle()
    end)
end

-- The plan shown is put right: now, or after the pass that runs
local function SyncNow()
    if Busy() then
        todo.plan = true
        return true
    end
    return FM.ReplanPicks()
end

---------------------------------------------------------------- a change that waits for the next plan (FRV-646, FRV-673, FRV-721)
-- A changed input of the plan is saved and changes no row: the next plan has it (FM.NextPlanText: Refresh, or with
-- Auto-refresh on a ticked trigger). What waits is read, not counted: the settings a plan made now would read
-- (FM.PlanSettings) are others than those the plan shown was made with (trade.pickSettings), so a setting put back waits for
-- nothing. What no setting tells (a hidden pick that is back, the gold of one you hid) is noted in trade.pickWait. Both
-- are saved with the plan

-- Something other than a setting changed what a new plan would have; why: the start of the summary's note. key: a pick
-- you hid whose return undoes it (PicksBack), kept only while nothing else waits
function FM.PlanWait(why, key)
    local trade = FM.trade
    if Busy() then
        if not FM.PlanAhead() then todo.wait = why end -- (the pass that runs makes FM.trade anew)
    elseif type(trade) == "table" and trade.picks then
        trade.pickWaitOf = trade.pickWait == nil and key or nil
        trade.pickWait = why
    end
end

local SETTINGS = "settings changed"

-- What makes the next plan and computes the tabs, in a text: "Refresh"; with Auto-refresh on "a deep scan or Refresh", its
-- ticked triggers (FM.ShownAutoTriggers) by name, more than two as one
function FM.NextPlanText()
    local names = {}
    for _, trigger in ipairs(FM.ShownAutoTriggers()) do
        if trigger.next and FM.AutoTrigger(trigger.why[1]) then names[#names + 1] = trigger.next end -- (none: it makes no plan)
    end
    if #names > 2 then return "an Auto-refresh trigger or Refresh" end
    names[#names + 1] = "Refresh"
    return table.concat(names, " or ")
end

-- A newer scan than the numbers shown (t: theirs) waits for the next plan as well, and a recipe you learned since (recipes:
-- their FM.recipesVersion, nil: they read none), which Craft and Learn would not show else
local function NewerData(t, recipes)
    local last = FM.R().last
    if type(t) == "number" and type(last) == "table" and type(last.t) == "number" and last.t > t then return "newer AH data" end
    return recipes and recipes ~= (FM.recipesVersion or 0) and "your recipes changed" or nil
end

-- What waits for the next plan, for the summary line and the glow of Refresh; nil: nothing, or the new plan is being made.
-- held: only what no plan can be held with (FM.LightStands), so not what waits since its trigger was unticked (FRV-921)
function FM.PlanWaits(held)
    local trade = FM.trade
    if type(trade) ~= "table" or trade.empty or trade.err or FM.PlanPending() then return FM.CancelWaits() end
    if not trade.picks then return FM.NO_PLAN end
    if FM.PlanInputsMoved() then return SETTINGS end
    return trade.pickWait or not (held and FM.Cancelled()) and NewerData(trade.pickT, trade.pickRecipes) or not held and (FM.DataWaits() or FM.CancelWaits()) or nil
end

-- Picks without a plan (FRV-721: nothing makes one by itself): the glow's reason, then the empty list's text
FM.NO_PLAN = "no plan yet"
function FM.NoPlanText()
    local old = FM.SavedPlanOutdated and FM.SavedPlanOutdated()
    return "No plan yet" .. (old and ": the one you had was made by another version of Forever Free Market." or ".")
        .. " Press Refresh to make one" .. (FM.NextPlanText() ~= "Refresh" and ", or wait for " .. FM.NextPlanText():gsub(" or Refresh$", "") or "") .. "."
end

-- Whether Picks has numbers but no plan (that of another version is not shown, nothing made one yet)
function FM.PlanMissing()
    local trade = FM.trade
    return type(trade) == "table" and not (trade.empty or trade.err or trade.picks) and not FM.PlanPending()
end

-- Whether the settings a plan made now would read are others than those the plan shown was made with
function FM.PlanInputsMoved()
    local trade = FM.trade
    return type(trade) == "table" and trade.picks ~= nil and trade.pickSettings ~= nil
        and trade.pickSettings ~= FM.PlanSettings()
end

-- The same for any tab (an entry of the marketplace's tabs): what its numbers do not have yet, so Refresh glows on it
-- (FRV-673). A row filter, a search and a sort wait for nothing: they show and hide rows that are there
function FM.TabWaits(tab)
    if tab.picks then return FM.PlanWaits() end
    if tab.farm then return FM.FarmWaits and FM.FarmWaits() or FM.CancelWaits(tab) end -- (a computing you cancelled, FRV-1208)
    if tab.upgrades then return FM.UpgradesWaits and FM.UpgradesWaits(tab) or nil end
    if tab.database then return FM.DatabaseWaits and FM.DatabaseWaits() or nil end
    -- Craft, Flip, Learn, Level up, and the Watchlist, Favorites and Ignored lists of Items: the pass of trade/calc/
    if not (tab.crafts or tab.learn or tab.levelUp or tab.id == "flips" or tab.watch or tab.favs) then return nil end
    local trade = FM.trade
    if type(trade) ~= "table" or trade.empty or trade.busy then return FM.CancelWaits(tab) end
    if FM.RowSettingsChanged() then return SETTINGS end
    if tab.levelUp and FM.LevelWaits and FM.LevelWaits() then return select(2, FM.LevelWaits()) or SETTINGS end
    return NewerData(trade.t, (tab.crafts or tab.learn or tab.levelUp) and trade.recipesVersion or nil) or FM.CancelWaits(tab)
end

-- Whether what a tab shows is being computed now (Upgrades takes a changed filter into the scoring that runs)
function FM.TabBusy(tab)
    if tab.upgrades then return false end
    if tab.farm then return FM.FarmBusy and FM.FarmBusy() or false end
    if tab.database then return FM.DatabaseBusy and FM.DatabaseBusy() or false end
    return FM.TradeBusy() and true or false
end

-- The plan shown next gets what your frozen and added picks say (Settle), also key, which an earlier session took out of it
function FM.PicksSyncLater(key)
    todo.plan = true
    todo.added = todo.added or {}
    todo.added[key] = true
end

-- What a pick of yours does to the rest of the plan, for tooltips and chat: away ("goes"): the gold of one that leaves
function FM.PickEditText(away)
    return away and "its gold waits for the next plan (" .. FM.NextPlanText() .. ")"
        or "the plan's last picks make room if your budget needs it, the others stay as planned until " .. FM.NextPlanText()
end

-- An item you ignore leaves the plan shown at once, as it leaves every tab
function FM.PicksHeldSync()
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
        if FM.IsExcluded(p.key) then
            FM.PlanWait("an item you ignored left")
            SyncNow()
            return
        end
    end
end

---------------------------------------------------------------- freezing and accepting (FRV-404, FRV-626, FRV-627)

-- The fields freezing sets on a pick
local FROZEN_FIELDS = { "frozen", "frozenAt", "frozenNo", "frozenT", "frozenBought", "boughtAt", "boughtIn", "boughtOut", "accepted", "menuFrozen", "goalBase", "goalStart", "doneAt" }

-- The saved copy of a pick that is frozen now
local function FrozenOf(trade, pick, now, accept)
    -- what its plan had given it of each AH purchase until now (review round 1 of PR 164): it keeps that, so its steps
    -- and the picks before it stay as shown, and the purchases from now on are its own first (FM.FrozenBoughtFor). The
    -- picks frozen before it keep theirs, too (FRV-626). Saved: only purchases the server answered (FRV-608)
    FM.KeepShares()
    local bought, spans = pick.frozenBought, pick.boughtIn -- (one you unfroze in this plan: KeepShares counted it)
    if not pick.boughtAt then bought, spans = FM.ShareNow(pick, nil, now) end
    local own = 0
    for _, b in ipairs(type(pick.buys) == "table" and pick.buys or EMPTY) do
        if b.key == pick.key then own = own + (b.ah or 0) end
    end
    local copy = FM.FrozenCopy(pick)
    -- when, and from which scan (the status icon reads a newer one's price, like a held plan's)
    copy.frozen, copy.frozenAt, copy.frozenT, copy.frozenBought = true, now, trade.pickT, FM.FrozenCopy(bought)
    copy.accepted, copy.menuFrozen, copy.boughtAt, copy.boughtIn, copy.doneAt = accept and now or nil, nil, now, FM.FrozenCopy(spans), nil
    copy.frozenNo = FM.NextFrozenNo()
    if pick.kind == "flip" then
        copy.goalBase = math_max(0, (tonumber(pick.amount) or 0) - own)
        copy.goalStart = pick.goalStart or pick.buysAt or pick.seenAt
        -- the auctions bought out for it until now, the one that accepts it too: the first ones are an older flip's of the
        -- item (FM.FlipBoughtFor does not count them) or off its buys already (buysOff), those over its amount nobody's
        if not pick.boughtAt and FM.ItemBuyouts and type(pick.buysAt) == "number" then
            local list, left = FM.ItemBuyouts(pick.key, pick.buysAt), type(bought) == "table" and tonumber(bought[pick.key]) or 0
            local skip = (tonumber(pick.buysOff) or 0) - FM.FlipBoughtFor(pick, pick.key, true)
            for _, e in ipairs(list) do skip = skip + e.n end
            for _, e in ipairs(list) do
                local older = math_max(0, math_min(e.n, skip))
                skip = skip - older
                e.n = math_min(e.n - older, left)
                left = left - e.n
            end
            copy.boughtOut = list[1] and list or nil
        end
    elseif pick.kind == "vendor" then
        copy.goalBase = FM.VendorFlipBase(pick)
    end
    -- out of scope: why it was not in the plan is over
    if pick.extra then
        for _ = 1, type(copy.reasons) == "table" and tonumber(copy.outNotes) or 0 do table_remove(copy.reasons, 1) end
        copy.extra, copy.outNotes, copy.ownNotes, copy.madeRoom, copy.campLater = nil, nil, nil, nil, nil
    end
    -- completed by what made you accept it (its recipe learned, its last unit bought): it takes nothing from now on
    if FM.PickDone(copy) then copy.doneAt, copy.boughtIn.done = now, true end
    return copy
end

-- "Freeze this plan" (FRV-404, the Picks row menu): a pick of the plan shown stays exactly as it is shown while the
-- other picks keep updating; saved for this character (FM.SaveFrozenPick in trade/picks/Frozen.lua: a copy of the pick and its
-- place), so every later plan puts it back in its place and it survives /reload. One out of scope joins the plan as its
-- last pick (FRV-627), the plan's own make room for it (FRV-1146). accept: you acted on it (FRV-626,
-- FM.AcceptPick), also while a pass runs (the plan takes it in once that is done). Returns true, or false and why
function FM.FreezePick(key, accept)
    local busy = Busy()
    if busy and not accept then return false, FM.BusyText() end
    local trade = FM.trade
    if not (type(trade) == "table" and trade.picks and FM.SaveFrozenPick and FM.FrozenCopy) then return false, "there is no plan" end
    local pick = Shown(key)
    if not pick then return false, "it is not in the plan shown" end
    if pick.frozen then return false, "its plan is frozen already" end
    local now = FM.Now()
    local copy = FrozenOf(trade, pick, now, accept)
    if pick.extra then
        local last = 0
        for _, p in ipairs(trade.picks) do
            if not p.extra then last = last + 1 end
        end
        FM.SaveFrozenPick(key, { pick = copy, pos = last + 1, at = now })
        local ok, why
        if busy then ok, why = SyncNow() else ok, why = FM.ReplanPicks(key) end
        if not ok then
            FM.SaveFrozenPick(key, nil)
            return false, why
        end
        if busy then
            -- until the pass that runs is done it stays where it is shown, but takes its purchases already
            local shown = FM.FrozenCopy(copy)
            for _, field in ipairs(FROZEN_FIELDS) do pick[field] = shown[field] end
        end
        FM.Print(FM.CampAccepted(Shown(key)) or Name(key) .. ": in the plan now" .. (accept and ", you acted on it." or ", its plan frozen.")
            .. " Right-click it > Unfreeze this plan gives it back.")
        return true
    end
    FM.SaveFrozenPick(key, { pick = copy, pos = pick.rank or 1, at = now })
    local shown = FM.FrozenCopy(copy)
    for _, field in ipairs(FROZEN_FIELDS) do pick[field] = shown[field] end
    pick.frozenPos = pick.rank or 1
    if busy then todo.plan = true end -- the pass that runs does not know it
    if not accept then
        FM.Print(Name(key) .. ": plan frozen, it no longer updates. Right-click it > Unfreeze this plan to plan it again.")
    end
    Refresh()
    return true
end

-- "Unfreeze this plan" (FRV-404), also of an accepted pick: the pick updates with the plan again, its progress kept (a
-- craft carries its target and crafts over, what you bought is yours to use or list). It stays as shown until the next
-- plan. Returns true, or false and why
function FM.UnfreezePick(key)
    if Busy() then return false, FM.BusyText() end
    if not (FM.FrozenPickEntry and FM.FrozenPickEntry(key)) then return false, "its plan is not frozen" end
    FM.KeepShares()
    FM.SaveFrozenPick(key, nil)
    local pick = Shown(key)
    if pick then
        -- until then it keeps what was bought for it (FM.KeepShares has just counted that) and nothing of a pick that left
        -- before
        local got, at, spans, out = pick.frozenBought, pick.boughtAt, pick.boughtIn, pick.boughtOut
        for _, field in ipairs(FROZEN_FIELDS) do
            if field ~= "goalStart" then pick[field] = nil end
        end
        if at then pick.frozenBought, pick.boughtAt, pick.boughtIn, pick.boughtOut = got, at, spans, out end
        pick.needLeft = pick.frozenNeed or pick.needLeft -- (the plan's totals: what was bought for it is not to pay again)
        pick.frozenPos, pick.frozenNeed, pick.frozenSpent, pick.frozenShort, pick.done = nil, nil, nil, nil, nil
        FM.PlanUnfrozen()
    end
    FM.Print(Name(key) .. ": plan unfrozen, it updates with the next plan.")
    Refresh()
    return true
end

-- The first time a pick is seen completed: later purchases of what it bought are other picks' (FM.FrozenBoughtFor). By
-- its saved copy: one out of scope joins the plan as a new pick
local function NoteDone(key)
    local entry = FM.FrozenPickEntry(key)
    if not entry or entry.pick.doneAt or not FM.PickDone(entry.pick) then return end
    entry.pick.doneAt = FM.Now()
    local pick = Shown(key)
    if pick and pick.frozen then pick.doneAt = entry.pick.doneAt end
end

-- You acted on a pick of the plan shown (FRV-626): it is accepted, in the plan or out of scope (it joins the plan, or waits
-- for its crafting station, FRV-1215).
-- Returns whether it is accepted now
function FM.AcceptPick(key)
    local pick = Shown(key)
    if not pick or pick.hiddenNow then return false end
    local entry = FM.FrozenPickEntry(key)
    if not entry then
        return (FM.FreezePick(key, true))
    end
    if not entry.pick.accepted then
        entry.pick.accepted, entry.pick.menuFrozen = FM.Now(), true -- (it was frozen from the menu, its amount stays, FRV-1124)
        pick.accepted, pick.menuFrozen = entry.pick.accepted, true
        Refresh()
    end
    NoteDone(key)
    return true
end

-- An event's handler must go on whatever happens here
local function Safe(fn)
    return function(...)
        local ok, res = pcall(fn, ...)
        if ok then return res end
        if geterrorhandler then geterrorhandler()(res) end
        return nil
    end
end

-- The pick an event is about: the first of the plan shown that test() takes, one in the plan before one out of scope
local function FirstPick(test)
    local outside
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
        if not p.hiddenNow and test(p) then
            if not p.extra then return p end
            outside = outside or p
        end
    end
    return outside
end

-- What a pick still has to buy of an item at the AH, as FM.PickBuysLeft counts it (that one item alone: every purchase
-- asks it of every pick), with what it buys again (FRV-739) by these links (those of what is saved); nil when it buys none
-- of it there
local function LeftOf(p, key, links)
    local n
    for _, b in ipairs(type(p.buys) == "table" and p.buys or EMPTY) do
        if b.key == key then
            n = (n or 0) + (FM.PickDone(p) and 0 or math_max(0, (b.ah or 0) - FM.UnitsBought(p, key, true)))
        end
    end
    for _, s in ipairs(type(p.stations) == "table" and p.kind ~= "level" and p.stations or EMPTY) do -- its station (FRV-740)
        if s.how == "buy" and s.key == key then n = (n or 0) + (FM.PickDone(p) and 0 or FM.StationToBuy(p, s, true)) end
    end
    local mats = FM.StationMatLeft(p, key) -- what the station it crafts still needs (FRV-1064)
    if mats > 0 then n = (n or 0) + mats end
    local lost = p.kind ~= "flip" and not FM.PickDone(p) and FM.LostUnits(p, key, links) or 0
    return lost > 0 and not FM.PickRebuy(p, key).vendor and (n or 0) + lost or n
end

-- Before a purchase goes into the log (FM.LogPurchase): what each pick shown still has to buy of the item
FM.PickMark = Safe(function(key)
    FM.SyncPauses()
    local mark, links = {}, FM.PlanLinks(nil, true)
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
        mark[p] = LeftOf(p, key, links)
    end
    return mark
end)

-- A purchase at the AH (FRV-626): the picks of the plan it was for are accepted, those that have less left to buy than
-- before it (mark), as the plan shares its purchases. auction = the units of one auction bought out, which no log
-- keeps: the first pick that buys the item gets them, and a frozen one keeps them saved (frozenBought). A pick out of
-- scope only when no pick of the plan buys the item and it is its own (a flip)
FM.PickBought = Safe(function(key, mark, auction)
    local hit, links = {}, FM.PlanLinks(nil, true)
    if auction then
        local pick = FirstPick(function(p) return p.frozen and (LeftOf(p, key, links) or 0) > 0 end)
            or FirstPick(function(p) return not p.frozen and LeftOf(p, key, links) ~= nil and (not p.extra or p.key == key) end)
        if not pick then return end
        -- (a flip that is frozen only now has them in its count already, FrozenOf; a craft's count and that of a flip
        -- you unfroze read the log alone)
        local add = pick.frozen or pick.boughtAt or pick.kind ~= "flip"
        if not FM.AcceptPick(pick.key) then return end
        local entry = FM.FrozenPickEntry(pick.key)
        for _, p in ipairs(add and { pick, entry and entry.pick } or EMPTY) do
            p.frozenBought = type(p.frozenBought) == "table" and p.frozenBought or {}
            p.frozenBought[key] = (tonumber(p.frozenBought[key]) or 0) + auction
            p.boughtOut = type(p.boughtOut) == "table" and p.boughtOut or {}
            p.boughtOut[#p.boughtOut + 1] = { key = key, t = FM.Now(), n = auction }
        end
        hit[1] = pick
    else
        for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
            if (p.frozen or not p.extra) and mark and mark[p] and (LeftOf(p, key, links) or 0) < mark[p] then hit[#hit + 1] = p end
        end
        if not hit[1] then
            hit[1] = FirstPick(function(p) return p.extra and p.key == key and LeftOf(p, key, links) ~= nil end)
        end
        for _, p in ipairs(hit) do FM.AcceptPick(p.key) end
    end
    for _, p in ipairs(hit) do NoteDone(p.key) end
    if hit[1] then Refresh() end
end)

-- The pick of an item and kind is accepted and shows what it did. Not another character's (FRV-892): what you craft or
-- post is no progress of it
local function Acted(key, kinds)
    local me = FM.PlayerName()
    local pick = FirstPick(function(p) return p.key == key and kinds[p.kind] and (p.char or me) == me end)
    if pick and FM.AcceptPick(key) then Refresh() end
end

local CRAFTS, VENDOR, STOCK = { craft = true, wait = true, level = true }, { vendor = true }, { stock = true }

-- A craft went into the log (trade/Crafts.lua), an item was bought from a vendor (scan/Vendor.lua), an auction was
-- posted (scan/Ledger.lua: a Stock pick lists what you hold)

-- Whom the crafts of a batch were for (FRV-739): the hides cured for Devilsaur Leggings, which cure their own, are no
-- progress of the hides' own pick, and do not accept it when it is out of scope. A pick that crafts the item for itself
-- comes before one out of scope, and before one you did not freeze or accept when it is frozen or accepted itself; else
-- the item's own pick comes first, as it shows its count. Saved with the batch (FM.SaveCraftsFor), as the crafts go on.
-- Returns whether crafts are left for the item's own pick
local function ShareCrafts(key, at)
    local char, crafts = FM.PlayerName(), FM.R().crafts
    local own = FirstPick(function(p) return p.key == key and CRAFTS[p.kind] and (p.char or char) == char end)
    if not (own and at and FM.SaveCraftsFor and FM.PlanLinks) then return true end
    local units, left
    for i = #crafts, 1, -1 do
        local t, k, n, runs, who = crafts[i]:match("^(%d+),([^,]+),(%d+),(%d+),([^,]*),")
        if t and tonumber(t) < at then break end
        if t and tonumber(t) == at and k == key and who == char then units, left = tonumber(n), tonumber(runs) end
    end
    if not left or left <= 0 then return true end
    local makes = math_max(1, FM.SureMakesOf(key) or math_floor(units / left))
    local was, now, there = FM.CraftsFor(key, at, char) or EMPTY, {}, {}
    local links = FM.PlanLinks()
    for _, e in ipairs(links.SelfCrafters and links.SelfCrafters(key, at) or EMPTY) do
        local p = e.p
        there[p.key] = true
        if e.need > 0 and (own.extra or was[p.key] or p.frozen and not own.frozen) then
            local n = math_min(left, math_ceil(e.need / makes))
            if n > 0 then now[p.key], left = n, left - n end
        end
    end
    -- (one that is completed or gone meanwhile keeps what was made for it)
    for who, n in pairs(was) do
        if not there[who] and left > 0 then now[who], left = math_min(n, left), math_max(0, left - n) end
    end
    FM.SaveCraftsFor(key, at, char, now)
    FM.LinksStale()
    return left > 0
end

FM.PickCrafted = Safe(function(key, at)
    if ShareCrafts(key, at) then Acted(key, CRAFTS) else Refresh() end
end)
FM.PicksBeforeVendor = Safe(function() FM.SyncPauses() end) -- (before the purchase goes into the log, as FM.PickMark)
FM.PickVendorBought = Safe(function(key)
    Acted(key, VENDOR)
    -- the steps of the picks that buy it there as a material follow (FRV-634, trade/PickSteps.lua)
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
        for _, e in ipairs(type(p.purchases) == "table" and p.purchases or EMPTY) do
            if e.key == key and (e.vendor or 0) > 0 then return Refresh() end
        end
    end
end)
FM.PickPosted = Safe(function(key) Acted(key, STOCK) end)

-- Your recipes changed (trade/sources/): the picks whose recipe is known now
FM.PicksLearned = Safe(function()
    local known = {}
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
        if (p.kind == "learn" or p.kind == "level" and not p.learned) and Known(p) then known[#known + 1] = p.key end
    end
    for _, key in ipairs(known) do FM.AcceptPick(key) end
end)

-- "Change total amount" and "Reset total amount" of a frozen or accepted pick (FM.SetPickAmount): your number is its new
-- target, its progress stays, so a number under what is done already counts as that (FRV-652); amount nil: the plan's own
-- total back, the one it had before your number (pick.planAmount; a pick the plan never had a number for, one you added:
-- the number the plan gives it now, on top of what it did). The pick is made again as of now for what is left
-- (FM.RemakeFrozen), the other picks stay; a target it reached already just completes it. Your number is kept as the set
-- pick's too, so Unfreeze gives the pick back with it. own: a flip's or a craft's new total (FRV-1124, FRV-1211; amount nil), view: the listings it goes by. Returns true, or false and why
function FM.SetFrozenAmount(key, amount, own, view)
    if Busy() then return false, FM.BusyText() end
    local trade, pick, entry = FM.trade, Shown(key), FM.FrozenPickEntry(key)
    if not (pick and entry) then return false, "it is not in the plan shown" end
    if not (pick.amountEdit and pick.from) then return false, "its amount cannot be set" end
    local set = FM.SetPickEntry(key)
    local reset = amount == nil
    if reset and not (own or pick.amountSet or set) then return false, "it has the plan's number" end
    -- the plan's own total, before your number
    local plan
    if pick.amountSet then
        plan = tonumber(pick.planAmount)
    elseif pick.kind ~= "learn" then
        plan = pick.cut and pick.cut.of or select(2, FM.PickGoal(pick)) -- (before the AH had too little for it, FRV-1211)
    end
    -- your max prices: the number you set with them goes with a new plan (Keep edits off), the accepted pick stays
    local prices = set and set.prices or type(pick.ownPrices) == "table" and pick.ownPrices or nil
    if amount ~= nil then
        amount = tonumber(amount)
        if not amount or amount ~= amount or amount < 1 then return false, "the amount is a whole number from 1" end
        amount = math_floor(amount)
    end
    local done = pick.kind ~= "learn" and math_floor((FM.PickGoal(pick))) or 0 -- (a recipe's amount is crafts after it)
    local now = FM.Now()
    local copy, again
    if reset then
        amount = own or plan
    elseif amount < done then
        amount = done
        FM.Print(string_format("%s: %s are done already, so that is its total.", Name(key), FM.FormatCount(done)))
    end
    if amount and amount <= done then
        copy = FM.FrozenCopy(entry.pick)
        copy.amount, copy.amountSet, copy.amountWant, copy.amountNote, copy.amountWhy = amount, true, amount, nil, nil
        if reset then copy.amountSet, copy.amountWant, copy.ownPrices = nil, nil, nil end
        if type(copy.target) == "number" then copy.target = amount end
        copy.pinN, copy.cut = nil, nil -- (FRV-768, FRV-1211)
    else
        local ctx, why = FM.PicksNow(trade, view)
        if not ctx then return false, why end
        ctx.frozen = FM.FrozenPickList()
        local made, target = FM.RemakeFrozen(trade, ctx, pick, done, amount, not reset and prices or nil, reset)
        if not made or own and pick.kind == "flip" and (tonumber(made.amount) or 0) <= (plan or 0) then return false, target end
        -- fewer than the plan's total can be made or bought now: said, the pick goes by what it reaches
        if reset and not own and plan and (tonumber(made.amount) or plan) < plan then
            FM.Print(string_format("%s: the plan's %s cannot be reached now, its total is %s.", Name(key), FM.FormatCount(plan),
                FM.FormatCount(made.amount)))
        end
        copy, again = FM.FrozenCopy(made), true
        -- its purchases count from now
        copy.frozen, copy.frozenAt, copy.frozenT, copy.frozenBought = true, now, trade.t or trade.pickT, {}
        if copy.kind == "flip" or copy.kind == "vendor" then copy.goalBase = done end
        if copy.kind == "vendor" then copy.frozenBought[FM.VendorKey(key)] = 0 end
        -- (one of this very second is in `done` already, or in what it had)
        copy.boughtAt, copy.boughtIn, copy.frozenNo = now, { skip = FM.ShareSkip(copy, now) }, FM.NextFrozenNo()
        copy.accepted, copy.menuFrozen, copy.goalStart = entry.pick.accepted, entry.pick.menuFrozen, entry.pick.goalStart
    end
    copy.planAmount = not reset and plan or nil
    -- a target it reached already: completed now
    copy.doneAt, copy.done = not again and (entry.pick.doneAt or now) or nil, nil
    local spent = trade.pickSpent
    if again then
        -- what was bought for it until now is in its new plan's materials (or done): no other pick's
        local moved = {}
        if copy.kind ~= "flip" and copy.kind ~= "vendor" then
            -- a craft's of this very second are not (its stock is as of now): they count for its new target
            local before = FM.PickBuysLeft(pick, true, now)
            for i, b in ipairs(FM.PickBuysLeft(pick, true)) do
                local n = math_max(0, before[i].ah - b.ah)
                if n > 0 and not b.station then moved[b.key] = n end -- (a station is no material, FRV-740)
            end
            copy.frozenBought = FM.FrozenCopy(moved)
            copy.boughtIn[1] = { at = now, to = now, n = FM.FrozenCopy(moved), skip = FM.FrozenCopy(copy.boughtIn.skip.n) }
        end
        FM.KeepShares()
        FM.SpendShare(pick, moved)
    end
    FM.SaveFrozenPick(key, { pick = copy, pos = entry.pos, at = entry.at })
    FM.SaveSetPick(key, not reset and { n = amount, from = pick.from, pos = entry.pos, since = copy.since or (set and set.since) or now,
        at = copy.goalStart or (set and set.at) or now, char = copy.char, crafter = set and set.crafter, held = set and set.held or pick.heldOwn or 0,
        held0 = set and set.held0 or (FM.Owned and tonumber((FM.Owned(key))) or 0), got = done, planAmount = plan,
        added = set and set.added or nil, prices = prices and FM.FrozenCopy(prices) or nil, addedAt = set and set.addedAt or nil } or nil)
    local ok, why = FM.ReplanPicks(key, nil, nil, nil, nil, (own or view) ~= nil)
    if not ok then
        FM.SaveFrozenPick(key, entry)
        FM.SaveSetPick(key, set)
        trade.pickSpent = spent
        return false, why
    end
    return true
end

-- "Mark as completed" (the Picks row menu) and Shift+click on a completed pick (FRV-626): the pick leaves the plan
-- shown, with its frozen plan and your number; a later new plan may choose its item again. The others stay; the gold of
-- one that still took some of the plan's waits for the next plan. Returns true, or false and why
function FM.CompletePick(key)
    if Busy() then return false, FM.BusyText() end
    local pick = Shown(key)
    if not pick then return false, "it is not in the plan shown" end
    local frozen = FM.FrozenPickEntry(key)
    local frees = not (pick.extra or FM.PickDone(pick))
    -- what was bought for it stays its own (one you unfroze, too: a vendor's material accepts no pick, FRV-634)
    if frozen or pick.boughtAt then FM.KeepShares() end
    FM.SpendShare(pick)
    FM.SaveFrozenPick(key, nil)
    FM.SaveSetPick(key, nil)
    FM.TakeOutPick(key, frees, "marked as completed by you")
    return true
end

---------------------------------------------------------------- picks you hid for a time (FRV-627)
-- "Hide plan from Picks" (the Picks row menu, every kind of pick): the item is no pick until its time is over ("Hide
-- plan for", tablePicksHideMinutes); its gold waits for the next plan, and after its time so does the item. A frozen
-- pick or one with your number waits with its progress and takes its place again by itself. Per realm and faction:
-- R.hiddenPicks[key] = { t = when hidden, till = until when }. Until 1.166 only a flip could be hidden (FRV-193: 24 hours
-- or until its listings changed, { t, top, levels }): such an entry counts as hidden for the default time

FM.HIDE_PICK_MINUTES = { 15, 30, 60, 120, 240, 480, 960, 1440 }
local HIDE_DEFAULT = 120

-- "Hide plan for" in minutes, one of the list
function FM.HidePickMinutes()
    local minutes = FM.GetSettings().tablePicksHideMinutes
    for _, m in ipairs(FM.HIDE_PICK_MINUTES) do
        if m == minutes then return m end
    end
    return HIDE_DEFAULT
end

-- "15 minutes", "1 hour", "2 hours"
function FM.HideTimeText(minutes)
    if minutes < 60 then return minutes .. " minutes" end
    local hours = minutes / 60
    return string_format("%d hour%s", hours, hours == 1 and "" or "s")
end

-- The picks hidden now, [key] = { t, till }
function FM.HiddenPicks(now)
    local r = FM.R()
    local out = {}
    now = now or FM.Now()
    for key, e in pairs(type(r) == "table" and type(r.hiddenPicks) == "table" and r.hiddenPicks or EMPTY) do
        if type(key) == "string" and type(e) == "table" and type(e.t) == "number" then
            local till = type(e.till) == "number" and e.till or e.t + HIDE_DEFAULT * 60
            if now < till then out[key] = { t = e.t, till = till } end
        end
    end
    return out
end

-- Drops the entries whose time is over, and malformed ones (at load, FM.R; and when a time is over)
function FM.PruneHiddenPicks(r, now)
    if type(r) ~= "table" or r.hiddenPicks == nil then return end
    now = now or FM.Now()
    for key, e in pairs(type(r.hiddenPicks) == "table" and r.hiddenPicks or EMPTY) do
        local till = type(e) == "table" and type(e.t) == "number" and (type(e.till) == "number" and e.till or e.t + HIDE_DEFAULT * 60)
        if not till or now >= till then r.hiddenPicks[key] = nil end
    end
    if type(r.hiddenPicks) ~= "table" or next(r.hiddenPicks) == nil then r.hiddenPicks = nil end
end

-- Why an item is no pick of the plan shown, for its tooltip, until the next plan finds its own reasons
local function WhyNot(key, why)
    local trade = FM.trade
    if type(trade) == "table" and type(trade.pickWhy) == "table" then trade.pickWhy[key] = why end
end

-- Hidden picks (keys) are over: one you froze or whose amount you set takes its place again, the plan's other picks stay
-- (FRV-646); any other comes with the next plan
local function PicksBack(keys)
    local trade = FM.trade
    for key in pairs(keys) do
        if not (FM.FrozenPickEntry(key) or FM.SetPickEntry(key)) then
            FM.PlanWait("a hidden pick is back")
            WhyNot(key, "back from hiding, the next plan looks at it")
        elseif type(trade) == "table" and trade.pickWaitOf == key then
            trade.pickWait, trade.pickWaitOf = nil, nil -- as before you hid it
        end
    end
    return SyncNow()
end

-- The next end of a hidden pick's time: it is back then (PicksBack)
local hideEnd
function FM.HideTimer()
    local first
    for _, e in pairs(FM.HiddenPicks()) do
        if not first or e.till < first then first = e.till end
    end
    if not first or first == hideEnd then return end
    hideEnd = first
    C_Timer.After(first - FM.Now() + 1, function()
        if hideEnd ~= first then return end -- an earlier one was hidden since
        hideEnd = nil
        if FM.Now() < first then return end
        local r, over = FM.R(), {}
        for key in pairs(type(r) == "table" and type(r.hiddenPicks) == "table" and r.hiddenPicks or EMPTY) do over[key] = true end
        FM.PruneHiddenPicks(r)
        for key in pairs(type(r) == "table" and type(r.hiddenPicks) == "table" and r.hiddenPicks or EMPTY) do over[key] = nil end
        if type(FM.trade) == "table" and FM.trade.picks and (not FM.MarketEnabled or FM.MarketEnabled()) then PicksBack(over) end
        Refresh()
        FM.HideTimer()
    end)
end

-- Hides a pick of the plan shown: true, or false and why
function FM.HidePick(key)
    local r = FM.R()
    if type(r) ~= "table" then return false, "no data for this realm yet" end
    local pick = Shown(key)
    if not pick then return false, "it is not in the plan shown" end
    local minutes, now = FM.HidePickMinutes(), FM.Now()
    if type(r.hiddenPicks) ~= "table" then r.hiddenPicks = {} end
    r.hiddenPicks[key] = { t = now, till = now + minutes * 60 }
    FM.SyncPauses()
    FM.HideTimer()
    pick.hiddenNow = true -- BuildRows leaves it out until the plan shown is without it
    FM.Print(Name(key) .. ": hidden from Picks for " .. FM.HideTimeText(minutes) .. ".")
    -- (one that took nothing of the plan frees nothing)
    if not (pick.extra or FM.PickDone(pick)) then FM.PlanWait("the gold of a pick that left is free", key) end
    if Busy() then
        SyncNow()
        Refresh()
    else
        WhyNot(key, "hidden from Picks by you until " .. date("%H:%M", r.hiddenPicks[key].till))
        FM.DropShownPick(key)
    end
    return true
end

-- Shows one hidden pick again (FRV-218: Items > Ignored, its row, right-click > Show this pick again): the next plan may
-- pick its item again. Returns whether it was hidden
function FM.UnhidePick(key)
    local r = FM.R()
    if not (r and type(r.hiddenPicks) == "table" and type(key) == "string" and r.hiddenPicks[key] ~= nil) then return false end
    r.hiddenPicks[key] = nil
    if next(r.hiddenPicks) == nil then r.hiddenPicks = nil end
    FM.SyncPauses()
    PicksBack({ [key] = true })
    return true
end

-- Shows every hidden pick again (a click on the Picks footer's "n hidden"): how many still counted
function FM.ShowHiddenPicks()
    local n, hidden = 0, FM.HiddenPicks()
    for _ in pairs(hidden) do n = n + 1 end
    local r = FM.R()
    if r then r.hiddenPicks = nil end
    FM.SyncPauses()
    PicksBack(hidden)
    return n
end

---------------------------------------------------------------- the plan over a /reload and a restart (FRV-633, FRV-721)
-- The plan shown is the one you work on: it is saved at logout (a /reload is one, too) and the next session shows it again
-- as it was, with its time, its amounts, your frozen and accepted picks and the sniper's trace: at the first opening of
-- the marketplace at once (FM.ShowSavedPlan; its rows follow, FM.LinkPlanRows), or with the pass after login
-- (FM.RestorePlan). Until 1.170 it was in memory only and the first view of every session made a new one. Per character:
-- R.savedPlans[character] = { v = the AddOn's version, t = the newest snapshot at logout, was = what the plan reads of the
-- realm's saved data then (SavedState), hidden = the picks hidden then, moved = whether the data had changed since the
-- plan (FM.DataUnread), stock, recipes = whether your bags or recipes had, plan = FM.PICK_FIELDS (with its settings) }.
-- The plan stands whatever changed: a changed setting, another character's doings and newer AH data wait for the next plan,
-- as in a session (FM.PlanWaits). Only another AddOn version, whose picks may have other fields, does not take it over;
-- Picks then says so and waits for Refresh. The trigger "Game reload or login" makes a new one, from the saved one, unless
-- nothing the plan reads changed since it was made (FM.SavedPlanStands): neither by another character or in your gold
-- (compared at login, before this session changes any of it) nor by you

-- The settings a plan reads, beside those of its rows (FM.ROW_SETTINGS); Picks' own filters and rarities and the items
-- you ignore are read by name. One more there needs its name here: a test reads them all (savedplan_test.lua)
FM.PLAN_SETTINGS = { "excluded", "tableChar", "tableInvestAmount", "tableInvestLogic", "tableInvestManual", "tableInvestPct",
    "tableInvestPctOn", "tableInvestPicks", "tableListedCountOn", "tableListedShare24On", "tableListedShare8On",
    "tableListedValueOn", "tablePicksDynamic", "tablePicksFormula", "tablePicksOverGold", "tableProf", "tableProfitAmount",
    "tableProfitLogic", "tableProfitManual", "tableProfitPct", "tableProfitPctOn", "tableListedLogic" }

-- A value as one number: the same for equal values, tables by their sorted keys
local function Sum(value, sum)
    if type(value) == "table" then
        local keys = {}
        for k in pairs(value) do keys[#keys + 1] = k end
        table_sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        sum = (sum * 33 + 1) % 4294967291
        for _, k in ipairs(keys) do sum = Sum(value[k], Sum(k, sum)) end
        return (sum * 33 + 2) % 4294967291
    end
    local text = tostring(value)
    for i = 1, #text do sum = (sum * 33 + text:byte(i)) % 4294967291 end
    return (sum * 33 + 3) % 4294967291
end

-- The settings a plan made now would read, by name
local function Inputs()
    local s, read = FM.GetSettings(), {}
    for _, list in ipairs({ FM.ROW_SETTINGS or EMPTY, FM.PLAN_SETTINGS }) do
        for _, key in ipairs(list) do read[key] = s[key] end
    end
    read.tableFilters = FM.TableFilters("picks")
    read.tableRarities = type(s.tableRarities) == "table" and s.tableRarities.picks or nil
    if type(read.excluded) == "table" and next(read.excluded) == nil then read.excluded = nil end
    return read
end

-- The same as one number
function FM.PlanSettings()
    return Sum(Inputs(), 0)
end

-- What you set on a tab beside the plan's inputs, as one number (FM.FollowTabInputs): its filters and rarities, and what
-- its own computing reads
function FM.TabInputs(tab)
    local s, id = FM.GetSettings(), tab.listOf or tab.id
    local read = { type(s.tableFilters) == "table" and s.tableFilters[id] or false,
        type(s.tableRarities) == "table" and s.tableRarities[id] or false }
    if tab.farm then read[3] = FM.FarmPlayersOn and FM.FarmPlayersOn() and true or false end
    if tab.upgrades then read[3] = FM.UpgradesInputs and FM.UpgradesInputs(tab) or false end
    if tab.levelUp then read[3] = FM.LevelInputs and FM.LevelInputs() or false end
    if tab.database then read[3] = FM.DatabaseTypedRange and FM.DatabaseTypedRange() or false end
    return Sum(read, 0)
end

-- A copy of them for the plan made with them (trade.pickInputs): one of its picks judged alone reads it
-- (FM.WithPlanInputs, around those functions of trade/picks/Remake.lua), so a change that waits for the next plan is not half applied. Not the items you ignore: those
-- count at once
function FM.PlanInputs()
    local read = Inputs()
    read.excluded = nil
    read.tableFilters, read.tableRarities = { picks = read.tableFilters }, { picks = read.tableRarities }
    return FM.FrozenCopy(read)
end

local pinned -- their names
function FM.WithPlanInputs(trade, fn, ...)
    if not (type(trade) == "table" and type(trade.pickInputs) == "table") then return fn(...) end
    if not pinned then
        pinned = { tableFilters = true, tableRarities = true }
        for _, list in ipairs({ FM.ROW_SETTINGS or EMPTY, FM.PLAN_SETTINGS }) do
            for _, key in ipairs(list) do pinned[key] = key ~= "excluded" or nil end
        end
    end
    return FM.WithSettings(trade.pickInputs, pinned, fn, ...)
end

-- What every character of the realm saved of what a plan reads: the last line of each log (purchases, crafts, sales,
-- posts, vendor, auction events), what they hold and have listed, and this character's gold. Read at login and at logout
local LOGS = { "buys", "crafts", "invoices", "posts", "vendor", "events" }
local function SavedState(r)
    local state = {}
    for _, log in ipairs(LOGS) do
        state[log] = type(r[log]) == "table" and r[log][#r[log]] or ""
    end
    for _, place in ipairs({ "bags", "bank", "mailbox" }) do
        -- "<when read>|<units>"
        for char, text in pairs(type(r[place]) == "table" and r[place] or EMPTY) do
            state[place .. tostring(char)] = type(text) == "string" and text:match("|(.*)$") or nil
        end
    end
    state.accountBank = type(r.accountBank) == "string" and r.accountBank:match("|(.*)$") or nil
    for char, own in pairs(type(r.owned) == "table" and r.owned or EMPTY) do
        local list = {}
        -- "<auction>:<item>:<units>:..." each, the rest moves with its time
        for entry in (type(own) == "table" and type(own.list) == "string" and own.list or ""):gmatch("[^,]+") do
            list[#list + 1] = entry:match("^[^:]*:[^:]*:[^:]*") or entry
        end
        table_sort(list)
        state["owned" .. tostring(char)] = table.concat(list, ",")
    end
    local gold = type(r.goldLast) == "table" and r.goldLast[FM.PlayerName()]
    state.gold = type(gold) == "table" and gold.copper or nil
    return Sum(state, 0)
end

-- The saved plan of this character that may still stand: from its login until a pass took it (nil: none)
local waiting
local elsewhere = false -- what it reads changed outside of its session
local outdated = false  -- there is one of another AddOn version

FM.On("PLAYER_LOGIN", function()
    local r, me = FM.R(), FM.PlayerName()
    local saved = type(r) == "table" and type(r.savedPlans) == "table" and r.savedPlans[me]
    local plan = type(saved) == "table" and type(saved.plan) == "table"
    waiting = plan and saved.v == FM.GetVersion() and saved or nil
    outdated = plan and not waiting
    elsewhere = waiting ~= nil and (waiting.elsewhere == true or waiting.was ~= SavedState(r))
end)

-- Whether this character's plan was saved by another version of the AddOn
function FM.SavedPlanOutdated() return outdated end

-- The plan shown goes into the saved data, also while a new one is being made; one this session never showed stays saved.
-- After the other files' logout handlers (they read the bags, the gold and an open post once more: the .toc has them first)
FM.On("PLAYER_LOGOUT", function()
    local r, me = FM.R(), FM.PlayerName()
    if type(r) ~= "table" then return end
    local trade, saved = FM.trade, nil
    if type(trade) == "table" and not trade.err and type(trade.picks) == "table" and trade.picks[1] and type(r.last) == "table" then
        saved = { v = FM.GetVersion(), t = r.last.t, hidden = {}, plan = {},
            moved = FM.DataUnread() or nil, stock = trade.pickStock ~= (FM.stockVersion or 0) or nil,
            recipes = trade.pickRecipes ~= (FM.recipesVersion or 0) or nil }
        for key in pairs(FM.HiddenPicks()) do saved.hidden[key] = true end
        for _, field in ipairs(FM.PICK_FIELDS) do
            if field ~= "picks" then saved.plan[field] = FM.FrozenCopy(trade[field]) end
        end
        saved.plan.picks = {}
        for i, p in ipairs(trade.picks) do saved.plan.picks[i] = FM.FrozenCopy(p) end
    elseif waiting and (type(r.last) == "table" or FM.PackReading and FM.PackReading()) then -- (its prices may be the pack's: FRV-1225)
        saved = waiting
        saved.elsewhere, saved.moved = elsewhere or nil, saved.moved or FM.DataUnread() or nil
    end
    if saved then saved.was = SavedState(r) end
    r.savedPlans = type(r.savedPlans) == "table" and r.savedPlans or {}
    r.savedPlans[me] = saved
    if next(r.savedPlans) == nil then r.savedPlans = nil end
end)

-- The row of this pass a pick's tooltip reads: of its item, from its tab, of its character
local function RowOf(out, p)
    local from = p.from or p.kind
    local lists = from == "vendor" and { out.vendor, out.setRows } or from == "flip" and { out.flips, out.setRows }
        or { out.crafts, out.learn }
    local found
    for i = 1, 2 do
        for _, row in ipairs(lists[i] or EMPTY) do
            if row.key == p.key and (not row.setFrom or row.setFrom == from) then
                if not row.craft then return row end
                found = found or row
                local own = FM.CrafterRows and FM.CrafterRows(row, p.char or FM.PlayerName())[1]
                if own then return own end
            end
        end
    end
    return found
end

FM.PickRowOf = RowOf

-- The session shows a plan, the saved one or a new one: the saved copy is over
function FM.DropSavedPlan()
    waiting = nil
    local r = FM.R()
    if type(r) ~= "table" or type(r.savedPlans) ~= "table" then return end
    r.savedPlans[FM.PlayerName()] = nil
    if next(r.savedPlans) == nil then r.savedPlans = nil end
end

-- The saved plan goes into out (a pass's result with its rows, trade/calc/, or FM.ShowSavedPlan's without). Returns
-- whether there is one. A pass may start again and ask once more
function FM.RestorePlan(out)
    local saved = waiting
    if not saved then return false end
    -- your frozen picks are saved on their own: the plan has the same ones
    local frozen = {}
    for _, e in ipairs(FM.FrozenPickList()) do frozen[e.key] = e.pick end
    local picks = {}
    for i, p in ipairs(saved.plan.picks) do
        picks[i] = FM.FrozenCopy(p)
        if p.frozen then
            local own = frozen[p.key]
            if not own then return false end
            -- what was bought for it since is counted there (FM.SyncPauses)
            for _, field in ipairs(FROZEN_FIELDS) do picks[i][field] = FM.FrozenCopy(own[field]) end
            frozen[p.key] = nil
        end
    end
    local hidden = FM.HiddenPicks()
    for key in pairs(frozen) do
        if not hidden[key] and not saved.hidden[key] then return false end
    end
    for _, field in ipairs(FM.PICK_FIELDS) do out[field] = FM.FrozenCopy(saved.plan[field]) end
    out.picks = picks
    for _, p in ipairs(picks) do p.row = RowOf(out, p) end
    -- the counters start again with each session ("since this plan" in Refresh's tooltip)
    out.pickListings = 0
    out.pickStock = (saved.stock or elsewhere) and -1 or (FM.stockBase or FM.stockVersion or 0)
    out.pickRecipes = saved.recipes and -1 or 0
    out.pickMoved = (saved.moved or elsewhere) and -1 or 0
    -- the time of a pick you hid ended meanwhile: it is back, as it would have been then (PicksBack)
    for key in pairs(saved.hidden) do
        if not hidden[key] then
            todo.plan = true
            if not (FM.FrozenPickEntry(key) or FM.SetPickEntry(key)) then out.pickWait = "a hidden pick is back" end
        end
    end
    FM.HideTimer() -- and of one still hidden when it ends, as after a new plan (FM.ComputePicks)
    return true
end

-- Whether nothing the saved plan reads changed since it was made, for the pass after login (out: its result)
function FM.SavedPlanStands(out)
    return waiting ~= nil and not elsewhere and not waiting.moved and waiting.t == out.t and waiting.plan.pickT == out.t
        and (out.movedReal or 0) == 0
end

-- The marketplace opens and this session has no numbers yet: the saved plan shows at once (FRV-721), the other tabs' rows
-- follow from the pass that starts now (rowless until then). Returns whether it shows
function FM.ShowSavedPlan()
    local last, now = FM.R().last, FM.Now()
    if not waiting or type(FM.trade) == "table" and FM.trade.picks or type(last) ~= "table" then return false end
    local out = { rowless = true, t = last.t, at = now, nowMinutes = math_floor((now - FM.EPOCH) / 60),
        listingsVersion = FM.listingsVersion or 0, stockVersion = FM.stockVersion or 0, recipesVersion = FM.recipesVersion or 0,
        crafts = {}, past = {}, learn = {}, vendor = {}, flips = {}, setRows = {} }
    local ok, restored = pcall(FM.RestorePlan, out)
    if not ok and geterrorhandler then geterrorhandler()(restored) end
    if not (ok and restored) then return false end
    FM.trade = out
    return true
end

-- The picks shown before their rows were there get them (out: the result of the pass that made them)
function FM.LinkPlanRows(out)
    for _, p in ipairs(out.picks or EMPTY) do p.row = p.row or RowOf(out, p) end
end
