local _, FM = ...

-- What changes the plan shown without a pass: the amounts you set, the picks you add or remove, and the light pass
local TC = FM.TradeCalc

local type = type
local pairs = pairs
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local table_concat = table.concat

local Minutes, FpView, PlanView = TC.Minutes, TC.FpView, TC.PlanView
local FollowLater = TC.FollowLater
local PLAN_STEP, ROW_FIELDS = TC.PLAN_STEP, TC.ROW_FIELDS
local RunDones = TC.RunDones

---------------------------------------------------------------- amounts you set (FRV-154, FRV-188)

-- The picks of the plan shown with what each still has to buy (FM.PickBuysLeft), and the items you removed from it with
-- nothing: what the sniper follows within the plan (FM.SnipeFollowPlan with changed = true)
local function ShownBuysLeft(trade)
    local list = {}
    for _, p in ipairs(trade.picks or {}) do
        -- (nothing for one that made room for yours, FRV-1146, unless you sent it since, set its amount or accepted it)
        local none = p.madeRoom and not (p.madeRoom.sent or p.amountSet or p.frozen)
        list[#list + 1] = { key = p.key, buys = not none and FM.PickBuysLeft and FM.PickBuysLeft(p) or {},
            shop = not none and FM.VendorNeeds and FM.VendorNeeds(p) or nil }
    end
    for key in pairs(type(trade.pickRemoved) == "table" and trade.pickRemoved or {}) do
        list[#list + 1] = { key = key, buys = {} }
    end
    for key in pairs(FM.HiddenPicks and FM.HiddenPicks() or {}) do -- and those you hid for a time (FRV-627)
        list[#list + 1] = { key = key, buys = {} }
    end
    return list
end

-- What a pick made again after an edit starts from (FRV-188): the plan's own moment (its time, its reads of your bags,
-- bank and listings, its budget and gold, what it carried over: what you bought and crafted since stays progress), with
-- the latest scan's prices. A craft pick of the plan shown with progress since it (crafts, or purchases of its
-- materials) is carried with its target (keep: review round 1 of PR 90, a pick you started keeps what it bought and
-- crafted, its gold share no longer cuts it; dropped or cut, its purchases went to another pick of the same material)
local function ReplanContext(trade, r, view)
    local asOf = trade.pickNow
    if type(asOf) ~= "number" then -- a plan made before 1.57: the time of its picks (a frozen one's is older, FRV-404)
        for _, p in ipairs(trade.picks) do asOf = asOf or (not p.frozen and p.planAt or nil) end
        asOf = asOf or trade.pickAt
    end
    local carry = {}
    for key, c in pairs(type(trade.pickCarry) == "table" and trade.pickCarry or {}) do carry[key] = c end
    for _, p in ipairs(trade.picks) do
        if not p.amountSet and not p.extra and not p.frozen and type(p.target) == "number" and type(p.since) == "number" then
            local crafted = FM.PickProgress and FM.PickProgress(p) or 0
            local bought = false
            for _, b in ipairs(type(p.buys) == "table" and p.buys or {}) do
                if (b.ah or 0) > 0 and FM.UnitsBought and FM.UnitsBought(p, b.key) > 0 then bought = true end
            end
            if crafted > 0 or bought then
                carry[p.key] = { target = p.target, since = p.since, held = p.heldOwn or 0, keep = true, sure = p.sure, char = FM.PickMaker(p) }
            end
        end
    end
    local now = FM.Now()
    return { view = view or PlanView(r.last), sources = FM.sources or FM.BuildSources(), now = now, nowMinutes = Minutes(now),
        carry = next(carry) and carry or nil, set = FM.SetPickList and FM.SetPickList() or nil, owned = trade.pickOwned,
        frozen = FM.FrozenPickList and FM.FrozenPickList() or nil, -- your frozen picks keep their places (FRV-404)
        asOf = asOf, funds = trade.pickFunds, removed = trade.pickRemoved, listed = trade.pickListed, soldBack = trade.pickSoldBack,
        frozenTook = trade.pickFrozenTook, -- what its frozen picks took of your units and the listings (FRV-1033)
        -- an edit keeps the plan's count, like its budget and moment (FRV-268): only a new plan chooses it anew
        dynamic = trade.pickDynamic == true, slots = trade.pickSlots,
        countWhy = trade.pickDynamic == true and trade.pickCountWhy or nil,
        minSlots = trade.pickDynamic == true and trade.pickMinSlots or nil,
        -- and its Picks formula (FRV-368; a plan of before 1.103 was ordered by score per gold)
        formula = trade.pickFormula or "ppg" }
end

-- A pick out of the plan shown (FRV-188: a pick out of scope that is no pick now, one you removed): the ranks after it
-- move up
local function RemoveShown(trade, key)
    for i = #(trade.picks or {}), 1, -1 do
        if trade.picks[i].key == key then table.remove(trade.picks, i) end
    end
    FM.NumberPicks(trade) -- one in the plan (completed, FRV-626) leaves the plan's numbers too
end

-- The picks of the plan shown before those out of scope: their ranks start after it
local function PlanLast(trade)
    local n = 0
    for _, p in ipairs(trade.picks or {}) do
        if not p.extra then n = n + 1 end
    end
    return n
end

---------------------------------------------------------------- the plan keeps to its budget (FRV-1146)
-- What you do to the plan shown (an amount, a pick added or pulled in, a new target) can take it over its budget. Then the
-- plan's own picks make room, the last one first, until the rest fits: each goes to the head of "Also good, but out of
-- scope" as it is, with a note that says for what. Yours stay (frozen, accepted, completed, with your number), and one that
-- needs no gold, as it would free none. Once an edit frees gold, those that fit come back to their places, the first one
-- first. The gold still free waits for the next plan, as when a pick leaves.
--   * p.madeRoom = { above = the pick over it, key = yours it made room for, sent = you sent it to the sniper since }
--   * While a pick is made again they stand in their places, so it takes nothing of what they were planned with: they come
--     back as they were
--   * What an AH search does to a flip (FRV-1124) or a craft (FRV-1211) is no edit of yours: it moves no pick, the next plan
--     evens it out
local ROOM_FREE, ROOM_OVER = "the gold of a pick that made room is free", "the picks need more than the budget"
local FLIP_OVER = "a pick needs more gold at the AH's prices now"

-- Whether the plan shown needs more gold than its budget
local function Over(trade) return (trade.pickNeed or 0) > (tonumber(trade.pickBudget) or math.huge) + 0.5 end

-- A pick of yours: it never makes room
local function Yours(p) return (p.frozen or p.amountSet or p.done) and true or false end

-- The place of the last pick of the plan's own that needs gold, nil: none
local function LastOwn(trade)
    local links = FM.PlanLinks(trade)
    for i = PlanLast(trade), 1, -1 do
        local p = trade.picks[i]
        if not Yours(p) and FM.LinkedTotals(p, links) > 0.5 then return i end
    end
    return nil
end

-- The pick at a place of the plan makes room
local function MakeRoom(trade, i)
    local last, p = PlanLast(trade), trade.picks[i]
    if not p.madeRoom then
        p.reasons = type(p.reasons) == "table" and p.reasons or {}
        table.insert(p.reasons, 1, { "n", "", FM.COLOR.GREY }) -- (its text: RoomNotes)
        p.outNotes = 1
    end
    p.madeRoom = { above = i > 1 and trade.picks[i - 1].key or nil, key = p.madeRoom and p.madeRoom.key, sent = p.madeRoom and p.madeRoom.sent }
    p.extra = true
    table.remove(trade.picks, i)
    table.insert(trade.picks, last, p)
end

-- One that made room stands in its place of the plan again: under the pick that was over it, or under the next one over
-- that when it made room too
local function ToPlace(trade, p)
    local place, above = 1, p.madeRoom.above
    for _ = 1, #trade.picks do
        if not above then break end
        local out
        for i, q in ipairs(trade.picks) do
            if q.key == above then
                if q.extra then out = q.madeRoom or {} else place = i + 1 end
            end
        end
        above = out and out.above
    end
    for i, q in ipairs(trade.picks) do
        if q == p then table.remove(trade.picks, i) break end
    end
    p.extra = nil
    table.insert(trade.picks, place, p)
end

-- Those that made room, in their order; key: without this one. One whose amount you set since stays out with your number,
-- and one you accepted while a pass ran is yours: SyncHeld takes it into the plan (FM.PlaceFrozen)
local function MadeRoom(trade, key)
    local list = {}
    for _, p in ipairs(trade.picks) do
        if p.extra and p.madeRoom and p.key ~= key and not (p.amountSet or p.frozen) then list[#list + 1] = p end
    end
    return list
end

-- Why each of them is out of scope: "made room for your 10 Turtle Scale Helm", the pick of yours that was edited then,
-- without it the last of yours that needs gold. edited: the key of the one edited now
local function RoomNotes(trade, edited)
    local links, yours, last = FM.PlanLinks(trade), {}, nil
    for _, p in ipairs(trade.picks) do
        if not p.extra and Yours(p) and not p.done then
            yours[p.key] = p
            if FM.LinkedTotals(p, links) > 0.5 then last = p end
        end
    end
    for _, p in ipairs(MadeRoom(trade)) do
        local q = yours[p.madeRoom.key] or yours[edited] or last
        p.madeRoom.key = q and q.key or nil
        local n = q and (q.amountSet and q.amountWant or q.amount)
        p.reasons[1][2] = "Not in the plan: made room for " .. (q and "your " .. (type(n) == "number" and FM.FormatCount(n) .. " " or "")
            .. tostring(FM.GetName(q.key) or q.key) or "the picks you chose") .. "."
    end
end

-- What waits for the next plan because of the room, never in place of another reason: it goes once it no longer holds
local function RoomWait(trade)
    local why = trade.pickWait
    if why ~= nil and why ~= ROOM_FREE and why ~= ROOM_OVER and why ~= FLIP_OVER then return end
    local want = Over(trade) and (LastOwn(trade) and FLIP_OVER or ROOM_OVER) or MadeRoom(trade)[1] and ROOM_FREE or nil
    if want ~= why then trade.pickWait, trade.pickWaitOf = want, nil end
end

-- Before an edit of the plan shown (key: the pick it is of): those that made room stand in their places again. Returns what
-- RoomClose needs
local function RoomOpen(trade, key)
    local list = MadeRoom(trade, key)
    local room = { slots = trade.pickSlots, key = key, list = list }
    if list[1] then
        FM.PlanTotals(trade) -- (only what this edit frees counts below)
        room.need = trade.pickNeed
        for _, p in ipairs(list) do ToPlace(trade, p) end
        FM.NumberPicks(trade)
    end
    return room
end

-- After it: they are out again, then more make room or those that fit come back. key: the pick edited (nil: as RoomOpen
-- had it); still: nothing was changed, or not by you. Returns whether another pick left the plan or came back
local function RoomClose(trade, room, still, key)
    local moved = false
    if room.list[1] then
        for i = PlanLast(trade), 1, -1 do
            if trade.picks[i].madeRoom then MakeRoom(trade, i) end
        end
        trade.pickSlots = room.slots
        FM.NumberPicks(trade)
    end
    if not still and Over(trade) then
        local own = LastOwn(trade)
        while own and Over(trade) do
            MakeRoom(trade, own)
            FM.NumberPicks(trade)
            own, moved = LastOwn(trade), true
        end
    elseif not still and room.need and trade.pickNeed < room.need - 0.5 then
        -- (what you bought since the plan changes nothing here: its budget and what its picks need are both as of the plan)
        for _, p in ipairs(MadeRoom(trade)) do
            ToPlace(trade, p)
            FM.NumberPicks(trade)
            if Over(trade) then
                for i, q in ipairs(trade.picks) do
                    if q == p then MakeRoom(trade, i) break end
                end
                FM.NumberPicks(trade)
            else
                table.remove(p.reasons, 1)
                p.madeRoom, p.outNotes, moved = nil, nil, true
            end
        end
    end
    RoomNotes(trade, key or room.key)
    return moved
end

-- The sniper follows picks (as FM.SnipeFollowPlan takes them)
local function Follow(trade, picks, changed)
    if not (trade.pickAt and FM.SnipeFollowPlan) then return end
    local ok, e = pcall(FM.SnipeFollowPlan, picks, trade.pickAt, changed)
    if not ok and geterrorhandler then geterrorhandler()(e) end
end

-- You sent a pick to the sniper yourself (scan/sniper/List.lua): it buys for one that made room again
function FM.PickSniped(key)
    for _, p in ipairs(FM.trade and FM.trade.picks or {}) do
        if p.key == key and p.madeRoom then p.madeRoom.sent = true end
    end
end

-- A pick you unfroze is the plan's own again: it counts in the number of picks at once (FRV-1018), and makes room when
-- your picks alone need more than the budget
function FM.PlanUnfrozen()
    local trade = FM.trade
    FM.CountPicks(trade)
    if type(trade.pickSlots) == "number" then trade.pickSlots = math_max(trade.pickSlots, trade.pickPlan) end
    if not Over(trade) then return end
    local moved = RoomClose(trade, RoomOpen(trade))
    RoomWait(trade)
    if not moved then return end
    trade.pickEdit = (trade.pickEdit or 0) + 1
    Follow(trade, ShownBuysLeft(trade), true)
end

-- What came while a pass ran, put right in a plan that is held (FRV-646), no pick of it planned again: a pick you hid or
-- ignored leaves it, one whose frozen copy ended too, and one you froze or added that it does not have takes its place; so
-- does one of yours whose crafting station can be placed now, or not any more (FRV-1215, FM.CampLook)
local function SyncHeld(trade, r, view)
    local hidden = FM.HiddenPicks and FM.HiddenPicks() or {}
    local room, placed = RoomOpen(trade), nil
    local changed, shown = false, {}
    for i = #trade.picks, 1, -1 do
        local p = trade.picks[i]
        if hidden[p.key] or FM.IsExcluded(p.key) or p.frozen and not FM.FrozenPickEntry(p.key) then
            RemoveShown(trade, p.key)
            changed = true
        else
            shown[p.key] = p
        end
    end
    changed = FM.CampLeave(trade) or changed
    local moved = FM.CampMoved(trade.picks)
    local function Wants(key) return not hidden[key] and not FM.IsExcluded(key) end
    for _, e in ipairs(FM.FrozenPickList and FM.FrozenPickList() or {}) do
        local p = shown[e.key]
        if Wants(e.key) and (moved[e.key] ~= nil or not (p and p.frozen and not p.extra)) then
            changed = FM.PlaceFrozen(trade, ReplanContext(trade, r, view), e.key) ~= nil or changed
            shown[e.key], placed = {}, e.key
        end
    end
    for _, e in ipairs(FM.SetPickList and FM.SetPickList() or {}) do
        if Wants(e.key) and (not shown[e.key] or moved[e.key] ~= nil and shown[e.key].amountSet) and not (trade.pickRemoved and trade.pickRemoved[e.key]) then
            changed, placed = FM.RemakePick(trade, ReplanContext(trade, r, view), e.key, e) ~= nil or changed, e.key
        end
    end
    RoomClose(trade, room, not changed, placed)
    if not changed then return end
    RoomWait(trade)
    trade.pickEdit = (trade.pickEdit or 0) + 1
    Follow(trade, ShownBuysLeft(trade), true)
    if FM.RefreshTable then FM.RefreshTable() end
end

-- A pick of the plan shown made again after what you did to it (FRV-188, FRV-646): its row alone (FM.RemakePick, with
-- your number or, emptied, its own; a frozen one as its saved copy has it, FM.PlaceFrozen), as of the plan's own moment
-- (ReplanContext). The other picks keep their numbers, with Auto-refresh on too (FRV-673: what you change starts no plan);
-- its time (pickAt) stays, the sniper's trace and the sticky tooltips go by it. It counts the edit (pickEdit), lets the
-- sniper follow the picks with what each still has to buy (FM.PickBuysLeft) and draws the table. A pick that is none
-- now by its own numbers leaves the list. edited: its key; nil: only what came while a pass ran is put right
-- (SyncHeld). view: the scan's (the latest, as for every pass; a test gives its own). extra: the pick is out of scope
-- (review round 1 of PR 90): the sniper follows it only. place: the number it gets ("Add item to Picks...": the first).
-- pin: one of FM.PlanPin's, a flip's new number that is not yours (FRV-1124); still: another change an AH search made. Then
-- no pick makes room (RoomClose). Returns true, or false and why
function FM.ReplanPicks(edited, view, extra, place, pin, still)
    if TC.running then return false, FM.BusyText() end
    local trade = FM.trade
    if not (trade and trade.picks and FM.ComputePicks) then return false, "there is no plan" end
    local r = FM.R()
    if not (r.last and r.last.t and type(r.last.fp) == "table") then return false, "there is no scan" end
    if FM.PruneSetPicks then FM.PruneSetPicks(true) end
    if not edited then
        SyncHeld(trade, r, view)
        return true
    end
    local room = RoomOpen(trade, edited)
    local ctx = ReplanContext(trade, r, view)
    local frozen, pick, why = FM.FrozenPickEntry and FM.FrozenPickEntry(edited), nil, nil
    if frozen then
        pick = FM.PlaceFrozen(trade, ctx, edited)
        if not pick then
            RoomClose(trade, room, true)
            return false, "an error stopped it"
        end
    else
        local entry = pin or FM.SetPickEntry(edited)
        ctx.place = place
        -- your number taken back on a pick with crafts of its own: they stay, of the plan's own total (FRV-652)
        if not entry then
            for _, p in ipairs(trade.picks) do
                if p.key == edited and p.amountSet and type(p.planAmount) == "number" and type(p.since) == "number"
                    and (FM.PickProgress(p) or 0) > 0 then
                    ctx.carry = ctx.carry or {}
                    ctx.carry[edited] = { target = p.planAmount, since = p.since, held = p.heldOwn or 0, keep = true, sure = p.sure, char = FM.PickMaker(p) }
                end
            end
        end
        pick, why = FM.RemakePick(trade, ctx, edited, entry)
        if not pick and entry then
            RoomClose(trade, room, true)
            return false, why
        end
        if not pick then
            -- one of the plan never leaves silently: the summary names it and why (FRV-282)
            if not extra then
                for _, p in ipairs(trade.picks) do
                    if p.key == edited and not p.extra then
                        trade.pickLeft = trade.pickLeft or {}
                        table.insert(trade.pickLeft, { key = edited, why = why })
                    end
                end
            end
            if trade.pickWhy then trade.pickWhy[edited] = why end
            RemoveShown(trade, edited)
            if not extra and FM.PlanWait then FM.PlanWait("the gold of a pick that left is free") end
        end
    end
    -- one that joined the plan or grew past its budget: the plan's own make room (FRV-1146)
    local moved = RoomClose(trade, room, pin ~= nil or still)
    RoomWait(trade)
    -- one of yours that needs another crafting station than the rest: the next plan goes by yours (FRV-952)
    if pick and not pick.extra and FM.PlanWait and select(2, FM.CampTaken(trade.picks)) then
        FM.PlanWait(FM.CAMP_CLASH)
    end
    trade.pickEdit = (trade.pickEdit or 0) + 1
    -- one of the plan shares its purchases with the others: the sniper follows them all
    local all = moved or not extra or pick and not pick.extra
    Follow(trade, all and ShownBuysLeft(trade) or { { key = edited, buys = pick and FM.PickBuysLeft(pick) or {},
        shop = pick and FM.VendorNeeds and FM.VendorNeeds(pick) or nil } }, all and true or edited)
    if FM.RefreshTable then FM.RefreshTable() end
    return true
end

---------------------------------------------------------------- the light pass (FRV-768)
-- Your mail, bags, a purchase or a craft (HOLDINGS) change what you hold, not what is worth doing. So the plan shown is held:
-- its picks, their order and numbers stay, and it is read again from what you hold now: where each pick's units come from
-- (use yours, in the mail, at another character, buy, craft the rest), its steps, Invest, Expected, price to list at, the
-- summary line, then the picks out of scope. The planner does it by its own rules (FM.PlanPass with ctx.light in
-- trade/picks/Plan.lua): each pick of the plan gets its own number as if you had set it, for this one time (nothing of it is
-- saved, no pick shows as edited), your frozen and accepted picks and your set picks are as in every plan.
-- It computes no row and is no pass for the table: no loader, nothing is refused meanwhile, the plan stays as shown until
-- it is done, the frames share the time as every sliced work (FM.FRAME_BUDGET).
--   * another such trigger, or a change of the plan shown (an amount, a pick frozen, hidden or added), while it runs: it
--     starts again
--   * a pass that starts meanwhile: it gives way, its cause is owed again until a plan reads it (FM.PassOwed)
--   * it ends in a new plan (FM.RequestPass with newPlan) by one of four rules (Breaks; /ffm perf keeps its letter, FRV-769):
--       c  a pick then has fewer units than the plan gave it, or is none any more without being completed
--       g  the plan's own picks need more than the budget
--       r  room for another pick: the budget the plan leaves unused grew by ROOM of a pick's share since the plan was made
--          (gold collected, a pick sold, materials that came for free; never by what you bought, Room)
--       n  something new: units of an item came or left since the last pass, and a row outside the plan that is of it or needs
--          it now is a pick with the gold the plan leaves, for a free place or better than the weakest pick (Changed, the
--          planner's last look in trade/picks/Plan.lua)
do
    -- (both sizes are a first guess, measured on the maintainer's data in FRV-766)
    local ROOM = 1  -- of one pick's share (the budget over the plan's number of picks, both as it was made)
    local BEATS = 1 -- times the rate of the weakest pick, by the Picks formula in use
    local STARTS = 3 -- how often a change of the plan shown starts it again; then a new plan is made, which nothing disturbs
    -- where a pick's own number can come from (pick.from); a Stock pick is held as it is
    local FROM = { craft = true, learn = true, vendor = true, flip = true }
    -- What it makes anew of trade.PICK_FIELDS; the others are the held plan's: what it was made from and with, why it has
    -- so many picks (and pickLevels: no recipe to level for is judged)
    local NEW = { "picks", "pickNow", "pickOwned", "pickListed", "pickFunds", "pickBudget", "pickGold", "pickProfit", "pickNeed",
        "pickDeposits", "pickExpected", "pickFrozenNeed", "pickLinked", "pickFrozenTook", "pickPlan", "pickRank",
        "pickExtra" }
    -- The one that runs: { cause, timing, dones, starts = how often it started since the last trigger, token = its work that
    -- counts }, nil: none
    local light

    function FM.LightBusy() return light ~= nil end

    -- A pass starts (ComputeTrade): the light pass that runs gives way. Returns what was to run after it
    function FM.StopLight()
        local run = light
        if not run then return {} end
        light = nil
        FM.PassOwed(run.cause)
        FM.TimingDone(run.timing, "lxo")
        return run.dones
    end

    -- What the plan shown rests on of all its rows were made of (FM.RowsSignature), besides the settings: the market's data,
    -- as this character. The rest would make other rows and is none of a held plan's, as a light pass computes no row: a vendor
    -- or trainer you visited, your standing and its turn-ins (Learn's), your skill, an item's late data, your auctions (the
    -- planner reads them itself), the step of the time. It stays in the signature: the next pass that makes a plan computes the
    -- rows anew for it
    -- After a Cancel the plan is read from the snapshot it was made with, also with a newer one there (FRV-1208): that one waits
    -- for Refresh and none of its data (NEWER) counts
    local MARKET = { "realm", "last", "t", "char", "data" }
    local NEWER = { last = true, t = true, data = true }

    -- (second: why not, a word of FM.TIMING_LIGHT)
    local function SameMarket(trade)
        local was, is = trade.rowsOf, FM.RowsSignature()
        for i, names in ipairs({ MARKET, FM.ROW_SETTINGS }) do
            for _, name in ipairs(names) do
                if was[name] ~= is[name] and not (TC.stopped and NEWER[name]) then return false, i == 1 and "market" or "setting" end
            end
        end
        return FM.Now() >= (trade.rowsAt or 0), "later"
    end

    -- Whether a light pass can hold the plan shown: it was made on the rows shown, from the market's data of now, nothing
    -- waits for the next plan (FM.PlanWaits), and it has every pick you froze or set, as you did. If not, second: the check that
    -- said no, a word of FM.TIMING_LIGHT for the record (FRV-866)
    function FM.LightStands()
        local trade = FM.trade
        if TC.running or type(trade) ~= "table" or trade.empty or trade.err or trade.rowless or type(trade.picks) ~= "table" then
            return false, "plan"
        end
        if PlanLast(trade) < 1 then return false, "plan" end
        if not trade.pickRows or trade.pickRows ~= trade.rowsOf then return false, "rows" end
        if FM.PlanWaits(true) then return false, "waits" end
        local same, no = SameMarket(trade)
        if not same then return false, no end
        local shown, hidden, inPlan = {}, FM.HiddenPicks(), false
        for _, p in ipairs(trade.picks) do
            inPlan = inPlan or not (p.extra or p.waits)
            if p.hiddenNow or hidden[p.key] or p.frozen and not FM.FrozenPickEntry(p.key)
                or not p.frozen and p.kind ~= "stock" and not FROM[p.from] then
                return false, "pick"
            end
            shown[p.key] = p
        end
        if not inPlan then return false, "pick" end -- (all of it waits for a crafting station, FRV-1215)
        local function Out(key) return hidden[key] or FM.IsExcluded(key) or trade.pickRemoved and trade.pickRemoved[key] end
        for _, e in ipairs(FM.FrozenPickList()) do
            local p = shown[e.key]
            if not Out(e.key) and not (p and p.frozen and not p.extra) then return false, "pick" end
        end
        for _, e in ipairs(FM.SetPickList()) do
            local p = shown[e.key]
            if not Out(e.key) and not (p and (p.frozen or p.amountSet)) then return false, "pick" end
        end
        return true
    end

    -- The plan shown as its result depends on it, in one text: what is another one after an edit, a pick frozen, accepted,
    -- cut or hidden
    local function Stamp(trade)
        local list = { tostring(trade.picks), tostring(trade.pickEdit) }
        local function Add(...)
            for i = 1, select("#", ...) do list[#list + 1] = tostring((select(i, ...))) end
        end
        for _, p in ipairs(trade.picks) do Add(p, p.frozen, p.hiddenNow, p.gone, p.amount, p.waits and true) end
        for _, e in ipairs(FM.FrozenPickList()) do Add(e.key, e.pos, e.pick.amount, e.pick.boughtAt, e.pick.doneAt) end
        for _, e in ipairs(FM.SetPickList()) do Add(e.key, e.pos, e.n, e.at) end
        return table_concat(list, " ")
    end

    -- What a plan leaves unused, for a later light pass (FM.PlanMade): its moment, your gold, what its picks need, the rest of
    -- its budget and one pick's share of it
    local function Unused(out)
        local budget = out.pickBudget or 0
        return { now = out.pickNow, gold = out.pickGold, need = out.pickNeed, left = math.max(0, budget - (out.pickNeed or 0)),
            share = budget / math.max(1, out.pickSlots or 1) }
    end

    -- A new plan is there (ComputeTrade), units: yours when it began. Both are no fields of the plan (PICK_FIELDS): like
    -- pickRows they are for the light passes on it, and one shown with other rows or after a login gets none
    function FM.PlanMade(out, units)
        out.pickRows, out.pickUnused, out.pickUnits = out.rowsOf, Unused(out), units
    end

    -- Whether the budget the plan leaves unused grew by ROOM since it was made. What you bought since is counted as still in
    -- your gold and still needed: a purchase for a pick takes all of its price off what the plan needs, but only the Invest
    -- part of it off the budget. AH purchases are in the log; at a vendor it is what your gold and the need both fell by
    local function Room(trade, out)
        local was = trade.pickUnused
        if not was then return false end
        local bought = FM.SpentSince(was.now) - FM.SpentSince(out.pickNow) -- (out.pickGold counts those since its own start)
        bought = math.max(0, bought, math.min(was.need - out.pickNeed, was.gold - out.pickGold))
        local left = FM.PicksBudget(out.pickGold + bought).budget - (out.pickNeed + bought)
        return left - was.left >= math.max(1, ROOM * was.share)
    end

    -- The items of the rows outside the plan that are of an item whose units changed since the last pass, or need it as a
    -- material: { [key] = true }
    local function Changed(trade, units)
        local was, moved, rows = trade.pickUnits, {}, {}
        if not (was and units) then return rows end
        for _, pair in ipairs({ { units, was }, { was, units } }) do
            for id, n in pairs(pair[1]) do
                if n ~= (pair[2][id] or 0) then moved[tostring(id)] = true end
            end
        end
        if not next(moved) then return rows end
        for _, list in ipairs({ trade.crafts or {}, trade.vendor or {}, trade.flips or {} }) do
            for _, row in ipairs(list) do
                local mine = moved[row.key]
                for _, g in ipairs(not mine and row.craft and row.craft.reagents or {}) do mine = mine or moved[g.key] end
                if mine then rows[row.key] = true end
            end
        end
        for _, p in ipairs(trade.picks) do
            if not p.extra then rows[p.key] = nil end
        end
        return rows
    end

    -- What the planner reads the plan again from (FM.PlanPass): its count, formula and share as the plan had them, your
    -- gold, bags, listings and prices of now; units: yours now
    local function Context(trade, now, units)
        local last, place = PlanLast(trade), {}
        local set, only, stock, after, own = {}, {}, {}, {}, {}
        for i, p in ipairs(trade.picks) do place[p.key] = i end
        for _, e in ipairs(FM.SetPickList()) do
            local i = place[e.key]
            local p = i and trade.picks[i]
            if p then
                e.was, e.extra, e.pos = p, p.extra, p.extra and i - last or i
                set[#set + 1] = e
                own[e.key] = true
            end
        end
        local frozen = FM.FrozenPickList()
        for _, e in ipairs(frozen) do
            e.pos = place[e.key] or e.pos
            only[e.key], own[e.key] = true, true
        end
        for i, p in ipairs(trade.picks) do
            if own[p.key] then
                -- yours: as in every plan
            elseif p.extra then
                only[p.key], after[p.key] = true, p.outAfter
            elseif p.kind == "stock" then
                only[p.key] = true
                stock[#stock + 1] = { key = p.key, pos = i, was = p }
            else
                set[#set + 1] = FM.PlanPin(p, i, trade.pickNow or trade.pickAt or now)
            end
        end
        table.sort(set, function(a, b)
            if (a.extra or false) ~= (b.extra or false) then return not a.extra end
            return a.pos < b.pos
        end)
        return { view = PlanView(trade.rowsOf.last), sources = trade.rowsOf.sources, now = now, nowMinutes = Minutes(now), carry = trade.pickCarry,
            set = set, frozen = frozen, removed = trade.pickRemoved, beforePicks = false, soldBack = trade.pickSoldBack,
            dynamic = trade.pickDynamic == true, slots = trade.pickSlots, countWhy = trade.pickCountWhy,
            minSlots = trade.pickMinSlots, formula = trade.pickFormula,
            light = { only = only, stock = stock, after = after, share = trade.pickShare, places = trade.pickPlaces,
                changed = Changed(trade, units), beats = BEATS } }
    end

    -- Why the plan cannot be held as it was read again (out; light: the planner's last look), the letter of the rule; nil: it is
    local function Breaks(trade, out, light)
        if next(out.pickSetDropped) then return "c" end
        local has, over = {}, (out.pickNeed or 0) > (tonumber(out.pickBudget) or math.huge) + 0.5
        for _, p in ipairs(out.picks) do
            if not p.extra then has[p.key] = true end
            -- (more than the budget for your own picks alone is none of the plan's: a new one gives them the same)
            if over and not (p.extra or p.frozen or p.amountSet) and (p.invest or 0) > 0 then return "g" end
        end
        for _, p in ipairs(trade.picks) do
            if not p.extra and not has[p.key] then
                local done, target = FM.PickGoal(p)
                if not (done and target >= 1 and done >= target) then return "c" end
            end
        end
        if Room(trade, out) then return "r" end
        return light.new and "n" or nil
    end

    -- The plan read again is the one shown now: the same plan (its time, pickAt, stays; the sniper's trace goes by it)
    local function Show(trade, out, only)
        for _, field in ipairs(NEW) do trade[field] = out[field] end
        local why = {}
        for key, text in pairs(trade.pickWhy or {}) do why[key] = text end
        for key in pairs(only) do why[key] = out.pickWhy[key] end
        for key in pairs(out.pickRank) do why[key] = nil end
        trade.pickWhy = why
        trade.pickUnits = out.pickUnits
        trade.pickStock, trade.pickListings, trade.pickMoved = out.stockVersion, out.listingsVersion, out.movedReal
        for _, field in ipairs({ "stockVersion", "listingsVersion", "nowMinutes", "moved", "movedReal" }) do trade[field] = out[field] end
        trade.pickEdit = (trade.pickEdit or 0) + 1
        FM.LinksStale()
        FollowLater(trade)
        if trade.pickAt and FM.SnipeFollowPlan then
            local ok, err = pcall(FM.SnipeFollowPlan, ShownBuysLeft(trade), trade.pickAt, true, true)
            if not ok and geterrorhandler then geterrorhandler()(err) end
        end
        if FM.RefreshTable then FM.RefreshTable() end
    end

    -- A new plan in its place, for the same cause; why: the letter of the rule that asks for it (Breaks), nil: it could not
    -- be read again
    local function NewPlan(run, why)
        light = nil
        FM.TimingDone(run.timing, "lx" .. (why or ""))
        local dones = run.dones
        local function After() RunDones(dones) end
        if not FM.RequestPass(run.cause, After, true) then After() end
    end

    local function Start(run)
        local stands, no = FM.LightStands()
        if run.starts >= STARTS or not stands then
            FM.TimingNote(run.timing, "light", no or "again")
            return NewPlan(run)
        end
        local trade, now, token = FM.trade, FM.Now(), {}
        run.starts, run.token = run.starts + 1, token
        local function Alive() return light == run and run.token == token end
        if not FM.sources and FM.BuildSources then
            -- dropped since (a skill-up, a vendor's other reaction to you): the planner asks for them. A frame of their own
            FM.TimingStep(run.timing, 1)
            local built, why = pcall(FM.BuildSources)
            if not built then
                if geterrorhandler then geterrorhandler()(why) end
                return NewPlan(run)
            end
            return FM.NextFrame(function() Start(run) end, run.timing, Alive)
        end
        FM.TimingStep(run.timing, PLAN_STEP + 2)
        local out = { t = trade.t, listingsVersion = FM.listingsVersion or 0, stockVersion = FM.stockVersion or 0, nowMinutes = Minutes(now) }
        for _, field in ipairs(ROW_FIELDS) do out[field] = trade[field] end
        out.moved, out.movedReal = FM.DataSeen(true, true)
        out.pickUnits = FM.UnitsHeld()
        local stamp, ctx = Stamp(trade), Context(trade, now, out.pickUnits)
        ctx.timing, ctx.alive = run.timing, Alive
        local ok, err = pcall(FM.ComputePicks, out, ctx, function(failed)
            if not Alive() then return end
            if failed then return NewPlan(run) end
            if FM.trade ~= trade or Stamp(trade) ~= stamp or not FM.LightStands() then
                return FM.NextFrame(function() Start(run) end, run.timing, Alive)
            end
            local why = Breaks(trade, out, ctx.light)
            if TC.stopped and (why == "r" or why == "n") then why = nil end -- (another pick waits for Refresh, FRV-1208)
            if why then return NewPlan(run, why) end
            light = nil
            FM.TimingStep(run.timing, #FM.TIMING_STEPS)
            Show(trade, out, ctx.light.only)
            RunDones(run.dones)
            FM.TimingDone(run.timing, "l")
            FM.FlipsJudged() -- on the AH searches it was read again from (FRV-1124)
            FM.DataAfterPass()
        end)
        if not ok then
            if geterrorhandler then geterrorhandler()(err) end
            if Alive() then NewPlan(run) end
        end
    end

    -- A light pass for a trigger of what you hold, or the one that runs starts again for it (FM.RequestPass asks). Returns
    -- whether there is one: the plan shown can be held; if not, second: why (FM.LightStands)
    function FM.LightPass(cause, onDone)
        local stands, no = FM.LightStands()
        if not stands then return false, no end
        local run = light
        if run then
            FM.TimingNote(run.timing, "again", cause)
        else
            run = { dones = {}, timing = FM.TimingStart("pass", cause, (FM.TableShown and FM.TableShown() and "w" or "")
                .. (FM.AutoRefresh() and "a" or "")) }
            light = run
        end
        run.cause, run.starts, run.dones[#run.dones + 1] = cause, 0, onDone
        local opened = FM.TimingIn(run.timing)
        Start(run)
        if opened then FM.TimingOut(run.timing) end
        return true
    end
end

-- The plan's own total of an item for a number you set (FRV-652): the one kept with your number before (old, the set
-- pick's entry), else the one its pick shown keeps (your number without an entry: Keep edits off, then unfrozen) or
-- has; nil for one the plan never had a number for (a Stock pick's amount is what you hold), and never another kind's (a
-- craft's 15 is not its flip's)
local function PlanAmount(old, pick, from)
    local function Same(e) return e and (e.from == "learn" and "craft" or e.from) == (from == "learn" and "craft" or from) end
    if Same(old) then return tonumber(old.planAmount) end
    if not Same(pick) then return nil end
    if pick.amountSet then return tonumber(pick.planAmount) end
    if pick.kind == "stock" then return nil end
    return tonumber(pick.target) or tonumber(pick.amount)
end

-- An amount you set in the Picks tab's Amount column (FRV-154, FRV-188): that pick becomes a set pick (your number,
-- saved for this character, FM.SaveSetPick in trade/picks/Progress.lua) and its row is made again (FM.ReplanPicks); amount nil
-- gives the item back to the plan (its own number). view: the listings an AH search changed (trade/PickCut.lua): no edit of yours, so no
-- pick makes room for it. Returns true, or false and why
function FM.SetPickAmount(key, amount, view)
    if TC.running then return false, FM.BusyText() end
    local trade = FM.trade
    if not (trade and trade.picks and FM.SaveSetPick) then return false, "there is no plan" end
    local pick
    for _, p in ipairs(trade.picks) do
        if p.key == key then pick = p end
    end
    if not pick then return false, "it is not in the plan shown" end
    if amount ~= nil and FM.CutSoon then FM.CutSoon() end -- (what the AH has too few of for it, FRV-1211)
    -- a frozen or accepted pick (FRV-626): its target, its progress kept (trade/PickState.lua)
    if pick.frozen then return FM.SetFrozenAmount(key, amount, nil, view) end
    local old = FM.SetPickEntry(key)
    if amount == nil then
        if not (old or pick.amountSet) then return false, "it has the plan's number" end
        FM.SaveSetPick(key, nil)
        local ok, why = FM.ReplanPicks(key, nil, pick.extra)
        if not ok then FM.SaveSetPick(key, old) end
        return ok, why
    end
    if not (pick.amountEdit and pick.from) then return false, "its amount cannot be set" end
    amount = tonumber(amount)
    if not amount or amount ~= amount or amount < 1 then return false, "the amount is a whole number from 1" end
    local now = FM.Now()
    FM.SaveSetPick(key, { n = math_floor(amount), from = pick.from, extra = pick.extra and true or nil,
        -- its place in its section: in the plan, or among the picks out of scope
        pos = pick.extra and math_max(1, (pick.rank or 1) - PlanLast(trade)) or (pick.rank or 1),
        -- a number set again keeps where it counts from (your number is all of it); a new one counts a craft's crafts
        -- from its plan, a flip's purchases and a vendor resell's units from now
        since = old and old.since or type(pick.since) == "number" and pick.since or pick.planAt or trade.pickNow or now, at = old and old.at or now,
        held = old and old.held or pick.heldOwn or 0,
        held0 = old and old.held0 or (FM.Owned and tonumber((FM.Owned(key))) or 0), got = old and old.got or 0,
        gotPlan = old and old.gotPlan or nil, -- what a vendor resell had when the plan kept it (review round 3 of PR 90)
        planAmount = PlanAmount(old, pick, pick.from),
        char = FM.PickMaker(pick), -- another character's recipe: its crafts count toward your number (FRV-892)
        crafter = old and old.crafter or nil, -- (the character of the Level up route it was added from, FRV-1305)
        -- a pick of "Add item to Picks..." keeps its max prices, its Edit pick... (review round 1 of PR 155) and when it
        -- was confirmed (FRV-386: a number typed is no Confirm)
        added = old and old.added or nil, prices = old and old.prices or nil, addedAt = old and old.addedAt or nil })
    local ok, why = FM.ReplanPicks(key, view, pick.extra, nil, nil, view ~= nil)
    if not ok then
        FM.SaveSetPick(key, old) -- nothing changed
        return false, why
    end
    return true
end

-- "Add item to Picks..." and "Snipe materials..." (FRV-381, FRV-382, ui/AddPick.lua): the pick an item would be with
-- your number (n nil: the plan's own), as of now: the latest scan's prices, your bags, bank and listings now, the budget
-- of the plan shown (FM.PreviewPick in trade/picks/Remake.lua). from: "craft", "learn", "flip" or "vendor"; prices: your max
-- prices by material. view: the scan's (a test gives its own); crafter: whose recipe it is (a Level up route's character, nil:
-- any); kept: your units that are spoken for, by key (FM.SentKept). Returns FM.PreviewPick's result, or nil and why
function FM.PickPreview(key, from, n, prices, view, crafter, kept)
    if TC.running then return nil, FM.BusyText() end
    local trade = FM.trade
    if not (type(trade) == "table" and not trade.empty and FM.PreviewPick) then
        return nil, "the marketplace has no numbers yet"
    end
    local ctx, why = FM.PicksNow(trade, view)
    if not ctx then return nil, why end
    ctx.crafter, ctx.kept = crafter, kept
    return FM.PreviewPick(trade, ctx, key, from, n, prices)
end

-- What one pick judged as of now starts from (FM.PreviewPick, FM.RemakeFrozen): the latest scan's prices, your bags,
-- bank and listings now, the budget and the way of the plan shown; nil and why without a scan
function FM.PicksNow(trade, view)
    local r = FM.R()
    if not view and not (r.last and r.last.t and type(r.last.fp) == "table") then return nil, "there is no scan" end
    local now = FM.Now()
    return { view = view or FpView(r.last), sources = FM.sources or FM.BuildSources(), now = now, nowMinutes = Minutes(now),
        funds = trade.picks and trade.pickFunds or nil, dynamic = trade.pickDynamic == true,
        slots = trade.pickDynamic == true and trade.pickSlots or nil, formula = trade.pickFormula }
end

-- "Add item to Picks..." confirmed (FRV-381): your number of an item as a set pick (FRV-188) with your max prices
-- (prices by material, nil: none) and added = true ("Edit pick..." on Picks). It takes the first place, also a pick
-- the plan already shows: the dialog priced it as the plan's first pick, so it buys what the dialog showed (the
-- cheapest listings, all your units); the plan's last picks make room for it (FM.ReplanPicks, RoomClose). held: the units
-- of yours a craft lists with it (the dialog's). crafter: the character of the Level up route it is added from (FRV-1305). With
-- no plan shown yet it waits for the next one, which has it (FRV-721). Returns true, or false and why
function FM.AddSetPick(key, from, n, prices, held, crafter)
    if TC.running then return false, FM.BusyText() end
    if not (FM.SaveSetPick and FM.SetPickEntry) then return false, "there is no plan" end
    if type(key) ~= "string" or not (from == "craft" or from == "learn" or from == "flip" or from == "vendor") then
        return false, "it can be no pick"
    end
    n = tonumber(n)
    if not n or n ~= n or n < 1 or n >= math.huge then return false, "the amount is a whole number from 1" end
    -- a frozen plan of the item (FRV-404) stays until you unfreeze it
    if FM.FrozenPickEntry and FM.FrozenPickEntry(key) then return false, "its plan is frozen, unfreeze it first" end
    local trade = FM.trade
    local plan = type(trade) == "table" and trade.picks and true or false
    -- no plan shown yet: the new one keeps your number only with Keep edits on
    if not plan and not FM.PicksLockManual() then return false, "\"Keep edits\" is off on the Picks tab: a new plan would drop it" end
    local old = FM.SetPickEntry(key)
    local now = FM.Now()
    local caps
    for k, v in pairs(type(prices) == "table" and prices or {}) do
        v = tonumber(v)
        if type(k) == "string" and v and v == v and v >= 1 and v < math.huge then
            caps = caps or {}
            caps[k] = math_floor(v)
        end
    end
    local shown
    for _, p in ipairs(plan and trade.picks or {}) do
        if p.key == key then shown = p end
    end
    FM.SaveSetPick(key, { n = math_floor(n), from = from, added = true, prices = caps, planAmount = PlanAmount(old, shown, from),
        -- first: the dialog priced it as the plan's first pick, so it takes its gold and materials first
        pos = 1,
        -- a pick you edit keeps where it counts from; a new one counts from now
        since = old and old.since or now, at = old and old.at or now,
        -- every Confirm is now: among the added picks at one place the newest Confirm comes first (FRV-386), also an
        -- edit of an older one, whose at stays for counting its progress
        addedAt = now,
        held = math_max(0, math_floor(tonumber(held) or (old and old.held) or 0)),
        held0 = old and old.held0 or (FM.Owned and tonumber((FM.Owned(key))) or 0), got = old and old.got or 0,
        gotPlan = old and old.gotPlan or nil, char = old and old.char or nil, crafter = crafter or old and old.crafter or nil })
    if not plan then
        FM.PicksSyncLater(key) -- a plan saved at logout does not have it: it joins that one once it shows
        if FM.RefreshTable then FM.RefreshTable() end
        return true
    end
    -- an item you removed from this plan (Remove from Picks) comes back (review round 1 of PR 155)
    local before = trade.pickRemoved
    if type(before) == "table" and before[key] then
        local removed = {}
        for k in pairs(before) do
            if k ~= key then removed[k] = true end
        end
        trade.pickRemoved = removed
    end
    local ok, why = FM.ReplanPicks(key, nil, nil, 1)
    if not ok then
        FM.SaveSetPick(key, old) -- nothing changed
        trade.pickRemoved = before
        return false, why
    end
    return true
end

-- "Remove from Picks" (the row menu of a set pick, FRV-188): your number goes and the pick leaves the plan shown, the
-- others stay; a later new plan may choose the item again by itself (Ignore keeps it out for good).
-- Returns true, or false and why
function FM.RemoveSetPick(key)
    if TC.running then return false, FM.BusyText() end
    local trade = FM.trade
    if not (trade and trade.picks and FM.SaveSetPick) then return false, "there is no plan" end
    if FM.FrozenPickEntry and FM.FrozenPickEntry(key) then return false, "its plan is frozen, unfreeze it first" end -- FRV-404
    local old = FM.SetPickEntry(key)
    if not old then return false, "only a pick whose amount you set can be removed" end
    FM.SaveSetPick(key, nil)
    FM.TakeOutPick(key, not old.extra, "removed from Picks by you")
    return true
end

-- A pick out of the plan shown until a new plan (Remove from Picks, Mark as completed): it leaves the list, the other
-- picks stay; frees: it took gold of the plan, which waits for the next one; why: what took it out, for its tooltip
function FM.TakeOutPick(key, frees, why)
    local trade = FM.trade
    if frees then FM.PlanWait("the gold of a pick that left is free") end
    local removed = {}
    for k in pairs(type(trade.pickRemoved) == "table" and trade.pickRemoved or {}) do removed[k] = true end
    removed[key] = true
    trade.pickRemoved = removed
    if type(trade.pickWhy) == "table" then trade.pickWhy[key] = why .. ": a new plan may choose it again" end
    FM.DropShownPick(key)
end

-- A pick out of the list shown at once, the plan not made again: the sniper buys nothing more for it. Those that made room
-- and fit now come back (FRV-1146)
function FM.DropShownPick(key)
    local trade = FM.trade
    local room = RoomOpen(trade, key)
    RemoveShown(trade, key)
    local moved = RoomClose(trade, room)
    RoomWait(trade)
    trade.pickEdit = (trade.pickEdit or 0) + 1
    local list = moved and ShownBuysLeft(trade) or {}
    list[#list + 1] = { key = key, buys = {} }
    Follow(trade, list, moved or key)
    if FM.RefreshTable then FM.RefreshTable() end
end

-- A purchase by hand at the AH (any window but the sniper's, trade/Cost.lua) of an item the sniper buys for picks
-- (FRV-189): the traced picks of the plan shown follow it at once, each with what its steps line still has to buy
-- (FM.PickBuysLeft: the plan's units less the purchases since the plan, shared over its picks in their order), not only
-- at the next new plan. The sniper's own purchases are in that count and in its own: the follow starts its trace count
-- again from there (FM.SnipeFollowPlan), so none is counted twice, and it never gives a pick more than you sent (Capped:
-- a click fills a short one, FRV-608). Your own number of the item (not a pick's) stays yours. clicked: the pick (its key)
-- you clicked, which gets its units at its own price also where one with a lower price had them (FRV-927)
function FM.SnipeFollowShown(key, clicked)
    local trade = FM.trade
    if not (trade and trade.picks and trade.pickAt and FM.SnipeFollowPlan and FM.PickBuysLeft) then return end
    if not (FM.IsSniped and FM.IsSniped(key) and FM.SnipeTrace and FM.SnipeTrace(key)) then return end
    FM.SnipeFollowPlan(ShownBuysLeft(trade), trade.pickAt, true, nil, clicked)
    if FM.RefreshTable then FM.RefreshTable() end
end

-- Your bags, bank or mail changed (trade/sources/Owned.lua, the settled look; FRV-739): the traced picks of the plan shown buy
-- again what is gone of theirs, and no more of it once it is back. Nothing while something of yours may not be read
function FM.SnipeFollowStock()
    local trade = FM.trade
    if not (trade and trade.picks and trade.pickAt and FM.SnipeFollowPlan and FM.SnipeTracing and FM.SnipeTracing()) then return end
    if FM.StockKnown and not FM.StockKnown() then return end
    FM.LinksStale()
    FM.SnipeFollowPlan(ShownBuysLeft(trade), trade.pickAt, true)
end
