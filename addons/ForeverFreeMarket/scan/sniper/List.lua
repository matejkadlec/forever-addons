local _, FM = ...

-- What changes the sniped items: added, updated, paused and removed in the window, sent from the marketplace's table or as a
-- pick's whole plan, and following a new plan
local SN = FM.SniperScan

local type = type
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_min = math.min
local math_max = math.max
local string_format = string.format
local table_concat = table.concat
local table_remove = table.remove

local MAX_UNITS, S, Refresh, Name, ChatLine = SN.MAX_UNITS, SN.S, SN.Refresh, SN.Name, SN.ChatLine
local IsNumber, Data, IndexOf, Copper, ItemPrice = SN.IsNumber, SN.Data, SN.IndexOf, SN.Copper, SN.ItemPrice
local Left, Paused, UnitsRequired, NeedsUnits = SN.Left, SN.Paused, SN.UnitsRequired, SN.NeedsUnits
local WatchFollows = SN.WatchFollows
local TraceId, TraceEntry, TraceList, MyTrace, Priced = SN.TraceId, SN.TraceEntry, SN.TraceList, SN.MyTrace, SN.Priced
local TracedNow, ClearTrace, NewTraceId, Retrace = SN.TracedNow, SN.ClearTrace, SN.NewTraceId, SN.Retrace
local Topped = SN.Topped

---------------------------------------------------------------- list

-- "item" = sold per auction (cannot be sniped), "commodity", or "unknown" until the client knows the item
local function Kind(key)
    if S.kind[key] then return S.kind[key] end
    local itemID = FM.ItemIDFromKey(key)
    local api = C_Item and C_Item.GetItemMaxStackSizeByID
    if not (itemID and api) then return "unknown" end
    local ok, stack = pcall(api, itemID)
    if not ok or not IsNumber(stack) then
        FM.LoadItemData(itemID)
        return "unknown"
    end
    if stack <= 1 then return "item" end -- the AH sells unstackable items per auction
    return "commodity"
end
FM.SnipeKind = Kind

-- Two functions of later files (Buying.lua, Hits.lua), under their own names
local function CancelBuy(reason, result) return SN.CancelBuy(reason, result) end
local function Evaluate(itemID) return SN.Evaluate(itemID) end

-- Results of an item the client already holds (Blizzard's Buy page, an earlier search): evaluated right away.
-- An old result is safe: the server's quote is checked against it before any gold leaves.
-- Not after a purchase the server refused (S.stale): they still show the units it did not have, the next answer decides
local function EvaluateHeld(key)
    local itemID = FM.ItemIDFromKey(key)
    local ah = C_AuctionHouse
    if not (S.active and itemID and not S.stale[key] and ah and ah.GetNumCommoditySearchResults) then return end
    local ok, n = pcall(ah.GetNumCommoditySearchResults, itemID)
    if ok and IsNumber(n) and n > 0 then Evaluate(itemID) end
end

-- What was learned of an item's offers besides its answer goes (a new price, a pause, the item out of the list): the
-- units just bought (FRV-613), the note of a refused quote (FRV-614) and the picture both belong to
local function Forget(key)
    S.shadow[key], S.picture[key] = nil, nil
    FM.SnipeNoteForget(key)
end

-- Add or update a snipe. units: nil keeps the item's "buy at most" (a new price only), false or 0 removes it (no
-- limit but the budget), a number N sets "buy at most N". What it bought stays counted (FRV-128: 190 of 200 bought,
-- 300 set = 190 of 300), unless reset (the window's Refresh, FRV-153: the count from 0 with the number kept) or the
-- item is added to the list (again): then the count starts at 0, and the picks it was sniped for are forgotten
-- (FRV-143)
local function Set(key, price, units, reset)
    price = tonumber(price)
    if type(key) ~= "string" or not FM.ItemIDFromKey(key) or not price or price ~= price or price < 1 then return false end
    local s = Data()
    if not s then return false end
    local saved = s.saved[key]
    if type(saved) ~= "table" then saved = {} end
    if saved.p ~= math_floor(price) then
        Forget(key) -- another price takes the answers as they are
        for _, t in ipairs(TraceList(saved)) do saved.picks[t.id].p = t.p end -- a pick saved without a price keeps this one
    end
    saved.p = math_floor(price)
    if units ~= nil then
        units = tonumber(units)
        if units and units == units and units >= 1 then
            saved.n = math_min(MAX_UNITS, math_floor(units))
        else
            saved.n = nil
        end
    end
    s.saved[key] = saved
    local added = not IndexOf(s.list, key)
    if added then
        s.list[#s.list + 1] = key
        saved.paused = nil -- an item added to the list snipes; one already in it keeps its pause
    end
    S.fails[key] = nil -- a changed snipe tries again: its last failure is said again (FRV-373)
    if reset or added then
        saved.got, saved.paid = 0, 0
        S.countSet[key] = (S.countSet[key] or 0) + 1
        ClearTrace(saved)
    end
    S.hits[key] = nil -- an old hit was sized for the old price
    if S.buy and S.buy.key == key and S.buy.stage ~= "confirm" then CancelBuy() end
    EvaluateHeld(key) -- the new price may already have offers in the results the client holds
    Refresh()
    WatchFollows(key) -- the add row, the table and a pick's several buys all come here (FRV-306)
    return true
end

-- The same from the window or /ffm: a number set by hand is yours, the picks the item was sniped for are forgotten
-- (FRV-143); a new price with the same number keeps them, and is the price of all their units; the price the window shows
-- (the highest one) is no new one, each pick keeps its own (FRV-927; an item added again has no picks, all its units are
-- bought at the price given). While max units are required (FRV-506) an item is
-- never left without a number: false and "units" for an empty number (units false or 0, or nil for an item without one)
function FM.SnipeSet(key, price, units, reset)
    local saved, shown = FM.SnipeSaved(key), FM.SnipePrice(key)
    if UnitsRequired() then
        local n = tonumber(units)
        if units == nil then n = saved and tonumber(saved.n) end
        if not (n and n == n and n >= 1) then return false, "units" end
    end
    if saved and units ~= nil then
        local n = tonumber(units)
        n = (n and n == n and n >= 1) and math_min(MAX_UNITS, math_floor(n)) or nil
        if n ~= tonumber(saved.n) then ClearTrace(saved) end
    end
    if saved and type(saved.picks) == "table" and Copper(price) and not reset and FM.IsSniped(key) then
        if Copper(price) == shown then price = saved.p else Priced.One(saved, Copper(price)) end
    end
    return Set(key, price, units, reset)
end

-- One item out of the list: its hit and what was seen of it go, a purchase of it that is not confirmed yet is
-- cancelled (a confirmed one only the server's answer ends). Its saved price, number and count stay for next time (the
-- count and the picks it was sniped for start again when it is added again). Returns whether it was in the list
local function Remove(s, key)
    local i = IndexOf(s.list, key)
    -- (what it was sent for with a craft's materials goes on without it, FRV-1305)
    if i and (Left(key) or 0) > 0 and FM.SentDrop then FM.SentDrop(key) end
    if i then table_remove(s.list, i) end
    S.hits[key] = nil
    S.seen[key] = nil
    Forget(key)
    if S.buy and S.buy.key == key and S.buy.stage ~= "confirm" then CancelBuy() end
    return i ~= nil
end

function FM.SnipeRemove(key)
    local s = Data()
    if not s then return end
    Remove(s, key)
    Refresh()
    WatchFollows(key)
end

-- Whether a listed item goes with the window's Clear done / Clear paused / Clear all (FRV-223): "done" = its Bought now
-- reached its limit, "paused" = paused, nil = every item; an item both done and paused goes with either
local function Clears(key, which)
    if which == "done" then
        local left = Left(key)
        return left ~= nil and left <= 0
    end
    if which == "paused" then return Paused(key) end
    return true
end

-- How many listed items Clear done / Clear paused / Clear all would remove (FRV-223)
function FM.SnipeClearCount(which)
    local n = 0
    for _, key in ipairs(FM.SnipeList()) do
        if Clears(key, which) then n = n + 1 end
    end
    return n
end

-- The window's Clear buttons (FRV-171, FRV-223): the items they take leave the list as with their row's x (which = nil:
-- every item, paused ones too; "done"; "paused"). The day's gold and units (Bought today) stay, and so do each item's
-- buyout and number for when it is added again. Returns how many items it stopped sniping
function FM.SnipeClear(which)
    local s = Data()
    if not s then return 0 end
    local n = 0
    for i = #s.list, 1, -1 do
        local key = s.list[i]
        if Clears(key, which) and Remove(s, key) then
            n = n + 1
            WatchFollows(key)
        end
    end
    Refresh()
    return n
end

-- Pause (on) or resume a sniped item (FRV-101, the window's pause button). Pausing takes its hit and stops a purchase
-- of it that is not confirmed yet (a confirmed one only the server's answer ends); resuming looks at the results the
-- client already holds, so an offer at its price shows without waiting for its next search. Returns true when done
function FM.SnipeSetPaused(key, on)
    local saved = FM.IsSniped(key) and FM.SnipeSaved(key)
    if not saved then return false end
    saved.paused = on and true or nil
    S.fails[key] = nil -- the item's last failure (FRV-373) is said again
    Forget(key)
    if on then
        S.hits[key] = nil
        if S.seen[key] then S.seen[key].short = nil end
        if S.buy and S.buy.key == key and S.buy.stage ~= "confirm" then CancelBuy() end
    else
        EvaluateHeld(key)
    end
    Refresh()
    WatchFollows(key)
    return true
end

-- "Every sniped item needs max units" switched (FRV-506, the settings page and its Defaults): an item that now waits for its
-- number loses its hit and a purchase of it that is not confirmed yet; one that no longer waits looks at the results the
-- client holds. Switched on, a saved "Add it without max units" stays saved (FRV-586; it was rewritten until 1.163):
-- FM.SnipeNoPlanMode reads it as the Amount dialog while the requirement is on, and switched off it is back
function FM.SnipeUnitsRuleChanged()
    for _, key in ipairs(FM.SnipeList()) do
        if (Left(key)) == nil then
            if NeedsUnits(key) then
                S.hits[key] = nil
                if S.seen[key] then S.seen[key].short = nil end
                if S.buy and S.buy.key == key and S.buy.stage ~= "confirm" then CancelBuy() end
            else
                EvaluateHeld(key)
            end
            WatchFollows(key)
        end
    end
    Refresh()
end

-- One snipe from the market table (FRV-128, the maintainer's rule after review round 2): true and the units added to
-- the item's limit, or false and why ("price", "auction"). mode "add" (Shift+click, the row menu's Snipe) adds the
-- units to the limit the item has and keeps what was bought (two picks needing one material sum up); an item in the
-- list without a limit gets its Bought now plus the units (review round 3: left unlimited it would buy far more than
-- the pick at the pick's price); mode "restart" (Shift+right-click) sets the limit to the units and starts the count
-- at 0. An item added to the list (again) gets the units and starts at 0 either way. units nil keeps the limit of an
-- item in the list; one that is not has none, also when it was sniped before (FRV-608). restarted[key] = true once a
-- restart in this call reset it: the same material again adds to it.
-- trace = { pick = the pick's item key, at = its plan's time } (FRV-143): the pick is remembered with its units and
-- the logged-in character (FRV-169). For a pick the item is traced for already, units = what the sniper shall still buy
-- for it (FRV-608, ui/table/Tooltips.lua ClickUnits; 0 = nothing more): what its entry has less is added (Topped; its
-- units of an older plan are replaced, "updated"), and nothing when it has them (true, nil, 0, "again", or "price" when
-- only the price is new). The same pick of another character is left alone and this one adds as a pick of its own. While
-- max units are required (FRV-506) an item that would be left without a number is refused (false, "units"), unless
-- bare: added for its number to be typed in the window.
-- price (FRV-927): a pick's is for its own units, the other picks and your part keep theirs; units without a pick are your
-- part, theirs is the item's; a price without units is for every unit of the item, as one typed in the window
local function AddFromTable(key, price, units, mode, restarted, trace, bare)
    price = tonumber(price)
    if type(key) ~= "string" or not price or price < 1 then return false, "price" end
    if Kind(key) == "item" then return false, "auction" end
    units = tonumber(units)
    if units and units ~= units then units = nil end
    units = units and math_floor(units)
    local sniped = FM.IsSniped(key)
    local n -- the limit it has: only an item in the list has one (FRV-608)
    if sniped then _, n = Left(key) end
    local reset = mode == "restart" and not (restarted and restarted[key])
    local saved = FM.SnipeSaved(key)
    -- this character's entry of the pick (FRV-169): the same pick sent by another character is a pick of its own
    local me = FM.PlayerName()
    local traced = trace and units and sniped and not reset and saved and MyTrace((TracedNow(saved)), trace.pick, me) or nil
    -- a vendor's material for a craft that is no pick (FRV-1319): each send adds to the last one's units
    local loose = trace and FM.ShopTraceOf and FM.ShopTraceOf(trace.pick) == ""
    if traced and loose then units = units + traced.left end
    local lost = trace and type(trace.lost) == "table" and trace.lost[key] or nil -- (of the units: those it buys again, FRV-739)
    -- the item's price beside a pick: your part's, the pick's where nothing of the limit is yours
    local ofItem = price
    if trace and n and not reset and saved then
        local _, sum = TracedNow(saved)
        if n - math_max(0, math_floor(tonumber(saved.got) or 0)) > sum then ofItem = ItemPrice(key) or price end
    end
    if traced and traced.at == trace.at and units <= traced.left then
        -- nothing short (FRV-608): nothing is added; a new "up to" price of the plan is set, the limit, the count and
        -- the picks stay (review round 4)
        saved.picks[traced.id].lost = (lost or 0) > 0 and lost or nil
        if math_floor(price) ~= traced.p then
            Forget(key)
            Topped(saved, traced.id, traced.left, trace.at, lost, math_floor(price))
            if not Set(key, ofItem, nil) then return false, "price" end
            return true, nil, 0, "price"
        end
        return true, nil, 0, "again"
    end
    if units and units < 1 then units = nil end
    if trace and not units then trace, ofItem = nil, price end -- a pick without units: nothing to trace
    local limit, added, how = units, nil, nil
    if units and traced then
        if traced.p ~= math_floor(price) then Forget(key) end
        limit, added = Topped(saved, traced.id, units, trace.at, lost, math_floor(price))
        if traced.at ~= trace.at and not loose then how = "updated" end
    elseif units and sniped and not reset then
        limit, added = (n or (saved and math_max(0, math_floor(tonumber(saved.got) or 0)) or 0)) + units, units
    end
    -- no units and no number of its own: it would buy what the budget allows (FRV-506)
    if not limit and not n and not bare and UnitsRequired() then return false, "units" end
    -- an item added to the list without units does not get the number it had before (FRV-608)
    if limit == nil and not sniped then limit = false end
    if not trace and not units and sniped and not reset then Priced.One(saved, math_floor(price)) end
    if not Set(key, ofItem, limit, reset) then return false, "price" end
    if reset and restarted then restarted[key] = true end
    saved = FM.SnipeSaved(key)
    if trace and saved and not traced then
        local id = TraceId(trace.pick, me)
        if sniped and not reset then
            -- one more pick: its units are still to buy from now, the picks traced before keep what is left of theirs
            local list, _, ceil, rights = TracedNow(saved)
            local picks, p = {}, math_floor(price)
            for _, t in ipairs(list) do picks[t.id] = Priced.Kept(t) end
            picks[id] = TraceEntry(id, trace.pick, units, trace.at, me, units, lost, p)
            rights[p] = (rights[p] or 0) + units
            Priced.Write(saved, picks, (list[1] and ceil or 0) + units, rights) -- the ceiling grows by what this pick is sent with
            if not list[1] then saved.traceId = NewTraceId() end
            -- Set looked at what the client holds before this pick was there: again with its units and price (the hit it may
            -- have made stays until then, so an offer sounds once); a price the item did not have takes the answers as they are
            local known = saved.p == p
            for _, t in ipairs(list) do known = known or t.p == p end
            if not known then Forget(key) end
            EvaluateHeld(key)
        else
            -- a new item, or its count started again: this pick alone (FM.SnipeFromPlan sends a traced pick's
            -- material once, a material listed twice summed up)
            Priced.Write(saved, { [id] = TraceEntry(id, trace.pick, units, trace.at, me, units, lost, math_floor(price)) }, units, {})
            saved.traceId = NewTraceId()
        end
    end
    return true, nil, added, how
end

-- "144 Heavy Leather up to 2s 75c", "Heavy Leather up to 2s 75c (37 / 144 bought)" for the chat, "8 Rune Thread up to 44s
-- for 5 and 60s for 3" with picks of several prices (FM.SnipePriceText, FRV-927), the real count also
-- when it is above the number ("(150 / 60 bought, done)"); added: "40 added" to the limit (FRV-128), restarted:
-- "count started again", how: "already sniped for this plan" ("again") or "updated to the new plan" (FRV-143);
-- "(paused)" after it while the item is paused in the window (FRV-101), and a note while it waits for its max units
-- (FRV-506)
local HOW_TEXT = { again = "already sniped for this plan", updated = "updated to the new plan",
    price = "this plan's price, no units added" }
local function Describe(key, added, restarted, how)
    local text = Name(key) .. " up to " .. FM.SnipePriceText(key)
    local left, n = Left(key)
    local saved = FM.SnipeSaved(key)
    local got = saved and math_max(0, math_floor(tonumber(saved.got) or 0)) or 0
    local notes = {}
    if n and got > 0 then
        notes[#notes + 1] = string_format("%s / %s bought%s", FM.FormatCount(got), FM.FormatCount(n), left <= 0 and ", done" or "")
    elseif n then
        text = FM.FormatCount(n) .. " " .. text
    end
    if added and added > 0 then notes[#notes + 1] = FM.FormatCount(added) .. " added" end
    if restarted then notes[#notes + 1] = "count started again" end
    if how and HOW_TEXT[how] then notes[#notes + 1] = HOW_TEXT[how] end
    if notes[1] then text = text .. " (" .. table_concat(notes, ", ") .. ")" end
    if Paused(key) then text = text .. " (paused)" end
    if NeedsUnits(key) then text = text .. " (no max units yet: it buys nothing until you set them in the sniper window)" end
    return text
end

-- The window opens with the item loaded when the AH is open; away from it the snipes wait for the window there
local function OpenAt(key)
    if FM.ahOpen and FM.ShowSnipe then FM.ShowSnipe(key) end
    EvaluateHeld(key) -- the window may have started sniping only now, after SnipeSet
end

-- The end of a pick's chat line (FRV-608): its AH purchases the click left out, bought in full since the plan (trace.bought
-- = { { key, units }, ... }, ui/table/Tooltips.lua SnipeTargets): "; bought since the plan: 64 Turtle Scale, 8 Heavy
-- Silken Thread". Without it a click named only the rest, as if the bought ones had never been sent. Then the crafting
-- stations it left out because the sniper has one (trace.shared, FRV-740), last what a station the pick crafts needs from a
-- vendor (trace.vendor, FM.StationVendorText, FRV-1064)
local function BoughtText(trace)
    local list = trace and type(trace.bought) == "table" and trace.bought or {}
    local parts, text = {}, ""
    for i, b in ipairs(list) do parts[i] = FM.FormatCount(b.units) .. " " .. Name(b.key) end
    if parts[1] then text = "; bought since the plan: " .. table_concat(parts, ", ") end
    for _, s in ipairs(trace and type(trace.shared) == "table" and trace.shared or {}) do
        text = text .. "; " .. Name(s.key) .. " not added: " .. (s.mats and "its materials are in the sniper already"
            or s.paused and "in the sniper already, paused" or "the sniper already buys one")
    end
    return text .. (trace and trace.vendor or "")
end

-- An item sent without a plan (FRV-506): no units, no number of its own (an item that is not in the list has none, also
-- when it was sniped before: FRV-608), and a key and a price the sniper takes (else AddFromTable says why it cannot)
local function WithoutPlan(key, price, units)
    local u = tonumber(units)
    if u and u == u and u >= 1 then return false end
    price = tonumber(price)
    if type(key) ~= "string" or not FM.ItemIDFromKey(key) or not price or price < 1 or Kind(key) == "item" then return false end
    return not FM.IsSniped(key) or (Left(key)) == nil
end

-- " (Shift+RMB starts the count again)" after a click that added nothing: that click as it is bound now, nothing
-- while it is not (FRV-709)
local function RestartNote(text)
    local keys = FM.GuideKeys("row.snipeRestart")
    return keys and (" (" .. keys .. " " .. text .. ")") or ""
end

-- The market table (Shift-click, the row menu): snipe this item at the table's price. units = the plan's number
-- ("buy at most"), nil keeps the number of an item in the list; mode "add" (default: adds the units to the item's limit,
-- what was bought stays counted) or "restart" (the limit is the units, the count starts at 0), FRV-128; trace as
-- AddFromTable's (FRV-143: a pick, its units what the sniper shall still buy for it: FRV-608), with .name for the chat
-- and .bought (BoughtText); resume: a snipe of the item paused in the window snipes again once it is added (a
-- watch's "Snipe at", FRV-149). An item without a plan (FRV-506: no units, no number) goes by FM.SnipeNoPlanMode: the
-- Amount dialog asks for its number (nothing is added now: false, "ask"; its Enter comes back here with the number),
-- or it is added and the sniper window opens with its max units focused, or (requirement off) it is added as it is
function FM.SnipeFromTable(key, price, units, mode, trace, resume)
    -- the sniper off (FRV-253): the table's Shift+click and its row menu say so, nothing is added
    if FM.SniperEnabled and not FM.SniperEnabled() then
        FM.PrintPartOff("sniper")
        return false
    end
    local bare = false
    if WithoutPlan(key, price, units) then
        local noPlan = FM.SnipeNoPlanMode()
        if noPlan == "dialog" and FM.SnipeAskAmount then
            FM.SnipeAskAmount(key, math_floor(tonumber(price)), mode, resume)
            return false, "ask"
        end
        bare = noPlan == "focus"
    end
    local restarted = {}
    local ok, why, added, how = AddFromTable(key, price, units, mode, restarted, trace, bare)
    if not ok then
        if why == "auction" then
            FM.PrintError("Failed to snipe " .. Name(key) .. ": only stackable items (commodities) can be sniped.")
        elseif why == "units" then
            FM.PrintError("Failed to snipe " .. Name(key) .. ": it has no max units (Settings > Sniper: Every sniped item needs max units).")
        else
            FM.PrintError("Failed to snipe: the marketplace has no buy price for it.")
        end
        return false
    end
    if resume and Paused(key) then FM.SnipeSetPaused(key, false) end
    if how == "again" then
        FM.Print("Already sniping " .. Describe(key) .. (trace.name and (" for " .. trace.name) or "")
            .. " with this plan: nothing added" .. RestartNote("starts the count again") .. BoughtText(trace))
    else
        FM.Print("Sniping " .. Describe(key, added, restarted[key], how) .. (trace and trace.name and (" for " .. trace.name) or "")
            .. BoughtText(trace))
    end
    if bare and FM.ShowSnipe then
        -- its number is typed in the window (FRV-506), also away from the AH
        FM.ShowSnipe(key, "units")
        EvaluateHeld(key)
    else
        OpenAt(key)
    end
    WatchFollows(key)
    return true
end

-- A pick of the market table (FRV-44): snipe every AH purchase of its plan, each at its "up to" price with its units.
-- buys = { { key, price, units }, ... }, the biggest spend first; mode as FM.SnipeFromTable (a material listed twice
-- sums up, also after a restart); one chat line names each item once, the window opens with mainKey loaded (the AH
-- open). trace = { pick = the pick's item key, at = its plan's time, bought } (FRV-143): the picks each item is sniped
-- for are remembered; a pick sent again adds what it is short of (AddFromTable, FRV-608), and when that is nothing for
-- every item its chat line says so. bought: the purchases the line names as bought since the plan (BoughtText). Without a
-- trace a purchase for a crafting station (its camp, FM.StationTrace, FRV-1064) is remembered as that station's. items: the
-- number of items the buys are the materials for (FRV-1233, FM.SnipeSend): the chat line says so, also for one material
function FM.SnipeFromPlan(name, buys, mainKey, mode, trace, items)
    -- the sniper off (FRV-253): a pick of several materials is refused too, nothing is added (review round 1 of PR 108)
    if FM.SniperEnabled and not FM.SniperEnabled() then
        FM.PrintPartOff("sniper")
        return false
    end
    if trace then
        -- a traced pick sends each material once: one listed twice sums up, at the dearer price
        -- (what it needs from a vendor apart, at its own price: FRV-1319)
        local merged, byKey = {}, {}
        for _, b in ipairs(type(buys) == "table" and buys or {}) do
            local id = b.key .. (b.shop or "")
            local m = byKey[id]
            if m then
                m.units = (m.units or 0) + (b.units or 0)
                if (b.price or 0) > (m.price or 0) then m.price = b.price end
            else
                m = { key = b.key, price = b.price, units = b.units, shop = b.shop }
                byKey[id] = m
                merged[#merged + 1] = m
            end
        end
        buys = merged
        trace = { pick = trace.pick, at = trace.at, name = name, bought = trace.bought, lost = trace.lost,
            shared = trace.shared, vendor = trace.vendor }
        if FM.PickSniped then FM.PickSniped(trace.pick) end
    end
    -- whose units a purchase is: the pick's, its vendor share's or a crafting station's
    local function TraceOf(b)
        local id = b.shop or not trace and b.camp
        if not id then return trace end
        return { pick = id, at = trace and trace.at, name = name, bought = trace and trace.bought, shared = trace and trace.shared,
            vendor = trace and trace.vendor }
    end
    local noun = items and "material" or "item"
    if items then name = FM.FormatCount(items) .. " " .. tostring(name) end
    if type(buys) ~= "table" or #buys <= (items and 0 or 1) then
        local b = type(buys) == "table" and buys[1]
        return b and FM.SnipeFromTable(b.key, b.price, b.units, mode, TraceOf(b)) or false
    end
    local order, addedOf, before, skipped, first, restarted, hows, bare = {}, {}, {}, {}, nil, {}, {}, {}
    for _, b in ipairs(buys) do
        if before[b.key] == nil then before[b.key] = FM.IsSniped(b.key) end
        local ok, why, more, how = AddFromTable(b.key, b.price, b.units, mode, restarted, TraceOf(b))
        if ok then
            if addedOf[b.key] == nil then order[#order + 1] = b.key end
            addedOf[b.key] = (addedOf[b.key] or 0) + (more or 0)
            if addedOf[b.key] == more or hows[b.key] == "again" then hows[b.key] = how end -- (its vendor share after it)
            first = first or b.key
        elseif why == "auction" then
            skipped[#skipped + 1] = Name(b.key)
        elseif why == "units" then
            bare[#bare + 1] = Name(b.key) -- a purchase without units while max units are required (FRV-506)
        end
    end
    -- "40 added" only for an item that was in the list before this click and kept its count
    local added = {}
    for i, key in ipairs(order) do
        added[i] = Describe(key, before[key] and not restarted[key] and addedOf[key] or nil, restarted[key], hows[key])
    end
    local sold = #skipped > 0 and ("sold per auction, can't be sniped: " .. table_concat(skipped, ", ")) or nil
    if bare[1] then
        local none = "no max units, not added: " .. table_concat(bare, ", ")
        sold = sold and (sold .. "; " .. none) or none
    end
    if not first then
        FM.PrintError("Failed to snipe for " .. tostring(name) .. ": " .. (sold or "the plan buys nothing at the AH") .. ".")
        return false
    end
    -- the pick is in the sniper already with all it still has to buy: nothing was added (FRV-143, FRV-608)
    local again = true
    for _, key in ipairs(order) do
        if hows[key] ~= "again" then again = false end
    end
    if again then
        local list = {}
        for i, key in ipairs(order) do list[i] = Describe(key) end
        FM.Print(string_format("Already sniping %d %s%s for %s with this plan, nothing added: %s%s%s", #list, noun, #list == 1 and "" or "s",
            tostring(name), table_concat(list, ", "), RestartNote("starts the counts again"), BoughtText(trace)))
    else
        FM.Print(string_format("Sniping %d %s%s for %s: %s", #added, noun, #added == 1 and "" or "s", tostring(name),
            table_concat(added, ", ")) .. BoughtText(trace) .. (sold and ("; " .. sold) or ""))
    end
    OpenAt(FM.IsSniped(mainKey) and mainKey or first)
    for _, b in ipairs(buys) do
        if b.key ~= mainKey and FM.IsSniped(b.key) then EvaluateHeld(b.key) end
    end
    return true
end

-- A new Picks plan (trade/calc/, after Refresh or an automatic plan with the lock off; FRV-143): every sniped item
-- traced for a pick of an older plan follows the new one. A pick in it gets the units its plan still has to buy of the
-- item at the AH (FM.PickBuysLeft: less what was bought while the plan was made, FRV-608), the item's picks together
-- never more than they still had to buy (Capped: the follow buys nothing you did not click for, so it may leave a pick
-- short; a Shift+click on the pick adds the rest, FRV-608); a pick in it that no longer buys the item at the AH none. A
-- pick the plan does not show stays as it was, and so does your part of the limit. Only the units follow: each pick's
-- price stays the one you sniped it at (a Shift+click on the pick sets the new plan's), and its units are bought at no more
-- (Priced.Follow, FRV-927; free: a pick you clicked whose units another pick of a lower price has gets them at its own).
-- picks = the plan's picks (also those out of scope), at = its time.
-- One chat line names the items whose limit changed; an item nothing is left to buy for and nothing was bought of
-- leaves the list (its saved price and number stay, as after the window's X). Only the picks of the logged-in character
-- follow (FRV-169: the plan counts its bags, bank, gold and recipes; a pick another character sent keeps its units and
-- keeps its item in the list); a pick saved before 1.46 without a character follows as before. changed = the key of a
-- pick whose amount you set in the table (FRV-154), or true for every pick of the plan shown (FRV-188: the plan made
-- again around your amounts keeps its time; FRV-189: a purchase by hand), each given what it still has to buy
-- (FM.PickBuysLeft): it follows within the plan it was sent for too, and it stays traced for every item it was sniped
-- for, at 0 where it has nothing to buy now: bought in full, or covered by your stock at the lower number (review rounds
-- 5 and 6 of PR 69; a new plan drops a pick that no longer buys an item, but an amount can be taken back within the
-- same plan). That holds while
-- the item stays in the list. An item nothing was bought of, which no other pick and no number of yours needs, has
-- no limit left (0 is no limit, Left), so it leaves the list here too and the chat names it; only the items in the
-- list are followed, so its number put back does not bring it back: a Shift+click on the pick sends it again (review
-- round 7). A frozen pick in a new plan (FRV-404: its units are still its own older plan's) gives what it still has to
-- buy (FM.PickBuysLeft), never its plan's units again.
-- Units of a pick's that are gone from your bags (sold, used by another craft; FRV-739: b.lost of its purchases) are bought
-- again on top of what you clicked for, and no more once they are back (Retrace): FM.SnipeFollowStock, after your bags changed.
-- The materials of a crafting station (b.mat, FRV-1064) only get fewer: a pick's units beyond its own purchases, no more than
-- are missing; a station used up has them bought again only by the next click. Those "Snipe materials..." sent have an entry
-- of their own (FM.StationTrace), which follows the pick they were sent for, or the one whose station it shares, the same way
-- and ends once the station is there.
-- reread = true: the plan shown was read again from what you hold (a light pass, FRV-768): units bought again are among a
-- pick's purchases from then on and no longer named lost, which does not mean that they are back
function FM.SnipeFollowPlan(picks, at, changed, reread, free)
    local s = Data()
    if not s or type(at) ~= "number" then return end
    local plan, lostOf, matsOf, campsOf, shopOf = {}, {}, {}, {}, {}
    for _, p in ipairs(type(picks) == "table" and picks or {}) do
        if type(p) == "table" and type(p.key) == "string" then
            local units, lost, mats, camps = {}, {}, {}, {}
            -- a pick of the plan knows when it was planned; the lists of an edit (trade/calc/Light.lua ShownBuysLeft) hold
            -- what is still to buy already
            local planned = p.frozen or type(p.planAt) == "number" or type(p.buysAt) == "number"
            local buys = planned and FM.PickBuysLeft and FM.PickBuysLeft(p) or p.buys
            for _, b in ipairs(type(buys) == "table" and buys or {}) do
                local of = b.mat and mats or units
                if type(b.key) == "string" and IsNumber(b.ah) and b.ah > 0 then of[b.key] = (of[b.key] or 0) + b.ah end
                if b.mat and type(b.key) == "string" and IsNumber(b.ah) then
                    camps[b.mat] = camps[b.mat] or {}
                    camps[b.mat][b.key] = (camps[b.mat][b.key] or 0) + b.ah
                end
                if type(b.key) == "string" and IsNumber(b.lost) then lost[b.key] = (lost[b.key] or 0) + b.lost end
            end
            -- what it needs from a vendor (FRV-1319, trade/VendorSnipe.lua), also for the station it crafts
            local shop = p.shop or planned and FM.VendorNeeds and FM.VendorNeeds(p) or nil
            for station, list in pairs(shop and shop.camps or {}) do
                camps[station] = camps[station] or {}
                for key, n in pairs(list) do camps[station][key] = (camps[station][key] or 0) + n end
            end
            plan[p.key], lostOf[p.key], matsOf[p.key], campsOf[p.key], shopOf[p.key] = units, lost, mats, camps, shop and shop.units or {}
        end
    end
    local keys = {}
    for i, key in ipairs(s.list) do keys[i] = key end -- a copy: an item may leave the list on the way
    local me = FM.PlayerName()
    local changes, removed = {}, {}
    for _, key in ipairs(keys) do
        local saved = s.saved[key]
        local shares, keep, lost, follow = {}, {}, {}, false
        local traced, wants = TracedNow(saved), {} -- wants: of the vendor shares
        for _, t in ipairs(traced) do
            local shop = FM.ShopTraceOf and FM.ShopTraceOf(t.pick)
            -- only a pick this plan has (review round 1: a filter or profession you only look at keeps the others),
            -- and only one this character sent (FRV-169)
            local within = changed == true or t.pick == changed
            if (t.char == nil or t.char == me) and (t.at ~= at or within) and plan[t.pick] then
                follow = true
                local own = plan[t.pick][key] or 0
                shares[t.id] = own + math_min(matsOf[t.pick][key] or 0, math_max(0, t.left - own))
                lost[t.id] = lostOf[t.pick][key]
                if within then keep[t.id] = true end
            elseif (t.char == nil or t.char == me) and shop then
                if shop == "" then
                    shares[t.id] = FM.ShopLooseLeft(key, t.left)
                    follow = follow or shares[t.id] < t.left
                elseif shopOf[shop] then
                    follow, wants[t.id], keep[t.id] = true, shopOf[shop][key] or 0, changed ~= nil or nil
                end
            elseif (t.char == nil or t.char == me) and FM.StationTraceLeft then
                local most = FM.StationTraceLeft(t.pick, key, campsOf)
                if most then follow, shares[t.id] = true, math_min(most, t.left) end
            end
        end
        if next(wants) then
            for id, n in pairs(FM.ShopShares(traced, wants)) do shares[id] = n end
        end
        if follow then
            local before, was = Left(key), FM.SnipePriceText(key)
            local limit = Retrace(saved, shares, at, keep, lost, changed ~= nil and not reread, free, FM.SnipeInFlight(key) > 0)
            if limit < 1 then
                FM.SnipeRemove(key) -- no pick needs it and nothing was bought: it leaves the list
                removed[#removed + 1] = Name(key)
            else
                saved.n = limit
                local after = Left(key)
                if after ~= before or FM.SnipePriceText(key) ~= was then
                    S.hits[key] = nil -- it was sized for the old limit (a purchase on its way is checked again at its quote)
                    EvaluateHeld(key)
                end
                if after ~= before then
                    changes[#changes + 1] = string_format("%s %s left (was %s)", Name(key), FM.FormatCount(after or 0),
                        FM.FormatCount(before or 0))
                end
            end
        end
    end
    if changes[1] or removed[1] then
        -- (within the plan shown: an amount you set, a purchase by hand, FRV-154, FRV-188, FRV-189)
        ChatLine((changed ~= nil and "The sniper follows the plan: " or "The sniper follows the new plan: ") .. table_concat(changes, ", ")
            .. (removed[1] and ((changes[1] and "; " or "") .. "no pick needs " .. table_concat(removed, ", ") .. " any more, removed") or ""))
        Refresh()
    end
end

-- An AH search gave a flip pick you sniped more units (FRV-1124, trade/picks/Flip.lua): the sniper buys those too, at the price you
-- sniped the pick at. more = these units, left = all the pick still has to buy. An item that left the list stays out
function FM.SnipeGrow(key, more, left)
    local saved = FM.IsSniped(key) and FM.SnipeSaved(key)
    local t = saved and MyTrace((TracedNow(saved)), key, FM.PlayerName())
    local units = t and math_min(left, t.left + more) or 0
    if not t or units <= t.left then return end
    local before = Left(key)
    saved.n = Topped(saved, t.id, units, t.at, t.lost, t.p)
    S.hits[key] = nil -- it was sized for the old limit
    EvaluateHeld(key)
    ChatLine(string_format("The sniper follows the plan: %s %s left (was %s), an AH search shows more of it.", Name(key),
        FM.FormatCount(Left(key) or 0), FM.FormatCount(before or 0)))
    Refresh()
end

-- Handed on to the files after this one
SN.Kind = Kind
