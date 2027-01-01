local _, FM = ...

-- What to do for a pick, step by step (FRV-1213): one list with a state for each step, which the pick's row ("Next: ...",
-- ui/table/PicksRow.lua) and its tooltip ("What to do", ui/PickTips.lua) both read, so the two never disagree. Worked out from the
-- plan and what you did since whenever it is asked for, nothing of it is saved: a pick frozen by an earlier version has it too.
--
-- A craft: learn its recipe > buy (a step for the AH, one per vendor) > what other picks make for it > mail it from your other
-- characters > take it from the mailbox > craft its materials, the ones others need first, each after its station > place its
-- station > craft > wait for its price > list. A flip or a vendor flip: buy > take > list. A Stock pick: list.
-- A step is done by what you did, not by the one before it: the first one that is not done is the next.

local ipairs = ipairs
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local pairs = pairs
local string_format = string.format
local table_sort = table.sort
local tonumber = tonumber
local tostring = tostring
local type = type

local EMPTY = {}
local MAKES = { craft = true, wait = true, learn = true }
local SPLIT = "|cFF999999  >  |r" -- between two steps of one station (trade/Stations.lua)

local function Int(n)
    n = tonumber(n)
    return n and n > 0 and math_floor(n + 1e-9) or 0
end

local function Name(key) return tostring(FM.GetName(key)) end
local function Count(n) return FM.FormatCount(n) end
local function Upper(text) return text:sub(1, 1):upper() .. text:sub(2) end

-- "80 Heavy Leather", "80 Heavy Leather and 2 more": a list of { key, n }, the first one named
local function Some(list)
    return Count(list[1].n) .. " " .. Name(list[1].key) .. (list[2] and string_format(" and %d more", #list - 1) or "")
end

local function New()
    local steps = {}
    -- hint: only in the tooltip, behind the step; note: in the row too (grey)
    function steps.Add(id, text, done, hint, note)
        if type(text) ~= "string" or text == "" then return end
        steps[#steps + 1] = { id = id, text = Upper(text), done = done and true or false, hint = hint, note = note ~= "" and note or nil }
        return steps[#steps]
    end
    return steps
end

---------------------------------------------------------------- the mailbox

-- What of a pick's materials waits in the mail: { { key, n }, ... } the most units first, and whether all it has waits there.
-- What lies in the bags and the bank goes to the picks before it first, as the plan hands out your stock
local function InMail(pick, now)
    if not (now and FM.InMail and FM.Owned) then return EMPTY, false end
    local function Has(materials)
        local has = {}
        for _, line in ipairs(materials and materials.lines or EMPTY) do has[line.key] = (has[line.key] or 0) + line.have end
        return has
    end
    local mine, list, whole = Has(now), {}, now.whole
    local before = {}
    for _, p in ipairs(not pick.extra and FM.PlanLinks and FM.PlanLinks().order or EMPTY) do
        if p == pick then break end
        for key, n in pairs(Has(FM.PickMaterials(p))) do before[key] = (before[key] or 0) + n end
    end
    for key, n in pairs(mine) do
        local mail = n > 0 and Int((FM.InMail(key))) or 0
        if mail > 0 then
            local out = Int((FM.Owned(key)))
            local taken = before[key] or 0
            local there = math_min(n, math_max(0, out - taken))
            mail = math_min(n - there, math_max(0, mail - math_max(0, taken - out)))
            if mail > 0 then list[#list + 1] = { key = key, n = mail } end
            whole = whole and mail >= n
        elseif n > 0 then
            whole = false
        end
    end
    table_sort(list, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.key < b.key
    end)
    return list, whole
end

-- "Take the materials from the mailbox", "Take 80 Heavy Leather and 2 more from the mailbox"; while the mailbox was not read this
-- session "Look in the mailbox for ...": what waits there is only known as of the last visit
local function MailText(list, whole)
    local what = whole and "the materials" or Some(list)
    return string_format(FM.mailboxReadAt and "take %s from the mailbox" or "look in the mailbox for %s", what)
end

-- Whether some of a pick's materials came by mail: its plan had them there, or it bought them at the AH
local function CameByMail(pick)
    for _, m in pairs(type(pick.mats) == "table" and pick.mats or EMPTY) do
        if type(m) == "table" and Int(m.mail) > 0 then return true end
    end
    for _, b in ipairs(type(pick.buys) == "table" and pick.buys or EMPTY) do
        if Int(b.ah) > 0 and FM.UnitsBought and FM.UnitsBought(pick, b.key) > 0 then return true end
    end
    return false
end

---------------------------------------------------------------- buying

-- What the sniper does for a pick with an item it buys up to top: "buys" it, has it "paused", or has it at a lower price ("low":
-- the plan pays more for it since, FRV-1211; a click sends top or more); nil: it does not have it for this pick
local function Sniped(pick, key, top)
    for _, e in ipairs(FM.SnipeTrace and FM.IsSniped and FM.IsSniped(key) and FM.SnipeTrace(key) or EMPTY) do
        if e.mine and e.pick == pick.key and Int(e.left) > 0 then
            if FM.SnipePaused(key) then return "paused" end
            return (e.price or 0) >= math_floor(tonumber(top) or 0) and "buys" or "low"
        end
    end
    return nil
end

-- "(Shift+LMB sends them to the sniper)", "(the sniper buys them)", "(paused in the sniper)", "(Shift+LMB sets the new price in
-- the sniper)"; nil when that click is not bound
local function SnipeHint(pick, list)
    local has, n, all = {}, 0, true
    for _, e in ipairs(list) do
        local how = Sniped(pick, e.key, e.top)
        if how then has[how] = true else all = false end
        n = n + e.n
    end
    local it = n == 1 and "it" or "them"
    if all and not has.low then return has.paused and "(paused in the sniper)" or "(the sniper buys " .. it .. ")" end
    local keys = FM.GuideKeys and FM.GuideKeys("pick.snipe")
    if not keys then return nil end
    return string_format(all and "(%s sets the new price in the sniper)" or "(%s sends %s to the sniper)", keys, it)
end

-- Where a tool a pick's plan buys is by now: "here" or "mail", and its item; nil: still to buy. Any of its items will do, as for
-- the plan (trade/sources/CraftStations.lua FM.CraftRequirements), which keeps them with the pick
local function ToolAt(pick, name)
    if pick.char and pick.char ~= FM.PlayerName() then return nil end
    local of = pick.toolItems or (FM.KnownCraft(pick.key) or EMPTY).toolItems -- (a pick frozen by an earlier version has none)
    local items = type(of) == "table" and of[name] or EMPTY
    local mailed
    for _, id in ipairs(items) do
        local key = tostring(id)
        if FM.Owned and Int((FM.Owned(key))) > 0 then return "here", key end
        if FM.InMail and Int((FM.InMail(key))) > 0 then mailed = mailed or key end
    end
    return mailed and "mail" or nil, mailed
end

-- The tools a pick's plan buys (not its stations)
local function ToolsOf(pick) return pick.buyTools or pick.toolsToBuy or EMPTY end
FM.PickTools, FM.PickToolAt = ToolsOf, ToolAt -- (for trade/Api.lua)

-- The buy steps of a craft pick: the AH's, then one per vendor, the biggest purchase named; "Buy the materials", done, once
-- nothing is left to buy. Nothing when its plan buys nothing (all of it is yours or your other picks make it)
local function Buys(pick, steps, made)
    local ah, vendors, any, bought = {}, {}, { ah = false, vendor = false }, false
    local purchases = FM.PickPurchases and FM.PickPurchases(pick)
    for _, e in ipairs(purchases or EMPTY) do
        bought = bought or Int(e.bought) > 0
        if not made and Int(e.ah) > 0 then ah[#ah + 1] = { key = e.key, n = Int(e.ah), top = e.top } end
        if not made and Int(e.vendor) > 0 then
            local npc, zone = FM.PickVendorOf(pick, e.key)
            local at = npc or ""
            local v = vendors[at]
            if not v then
                v = { npc = npc, zone = zone }
                vendors[at], vendors[#vendors + 1] = v, v
            end
            v[#v + 1] = { key = e.key, n = Int(e.vendor) }
        end
    end
    for _, e in ipairs(type(pick.purchases) == "table" and pick.purchases or EMPTY) do
        any.ah, any.vendor = any.ah or Int(e.ah) > 0, any.vendor or Int(e.vendor) > 0
    end
    if not purchases and not made and pick.buyStep and type(pick.steps) == "table" then -- (a plan without a time: as planned)
        steps.Add("buy", pick.steps[pick.buyStep])
        return
    end
    local got, lacks = {}, {}
    for _, name in ipairs(ToolsOf(pick)) do
        local to = ToolAt(pick, name) and got or lacks
        to[#to + 1] = name
    end
    if got[1] then steps.Add("buy", "buy " .. table.concat(got, ", "), true) end
    if lacks[1] and not made then steps.Add("buy", "buy " .. table.concat(lacks, ", ")) end
    if not (ah[1] or vendors[1]) then
        if bought or made and (any.ah or any.vendor) then steps.Add("buy", "buy the materials", true) end
        return
    end
    if ah[1] then
        steps.Add("buy", string_format("buy %s on the AH", Some(ah)), false, SnipeHint(pick, ah))
    elseif any.ah and bought then
        steps.Add("buy", "buy the materials on the AH", true)
    end
    if not vendors[1] and any.vendor and bought then steps.Add("buy", "buy the materials at the vendor", true) end
    for _, v in ipairs(vendors) do
        local shared = FM.VendorSharedText and FM.VendorSharedText(pick, v[1].key) or ""
        -- the sniper buys all of them in the vendor's place (FRV-1319)
        local sniped = FM.VendorSniped and "buys" or nil
        for _, e in ipairs(sniped and v or EMPTY) do
            local how = FM.VendorSniped(pick, e.key)
            sniped = how and sniped and (how == "paused" and how or sniped) or nil
        end
        steps.Add("buy", string_format("buy %s %s%s%s at %s%s", Count(v[1].n), Name(v[1].key), shared,
            v[2] and string_format(" and %d more", #v - 1) or "", v.npc or "a vendor", v.zone and " (" .. v.zone .. ")" or ""), false,
            sniped and (sniped == "paused" and "(paused in the sniper)" or "(the sniper buys " .. (v[2] and "them" or v[1].n == 1 and "it" or "them") .. ")"))
    end
end

---------------------------------------------------------------- crafting

-- " (ready in 37 min)": the camp features' shared cooldown of the character that places a station, "" while there is none
local function ReadyText(pick)
    local left = FM.CampCooldownLeft and FM.CampCooldownLeft(pick.char)
    if not left or left <= 0 then return "" end
    return string_format(" (ready in %d min)", math_ceil(left / 60))
end

-- The camp stations a pick's plan names, by their names, each with its steps ({ s, name, how, steps = { text, ... }, stands,
-- places })
local function Stations(pick)
    local list = {}
    for _, e in ipairs(FM.PickStationList and FM.PickStationList(pick) or EMPTY) do
        e.texts = {}
        local text, at = e.text or "", 1
        while true do
            local from, to = text:find(SPLIT, at, true)
            e.texts[#e.texts + 1] = text:sub(at, from and from - 1 or nil)
            if not from then break end
            at = to + 1
        end
        list[e.name], list[#list + 1] = e, e
    end
    return list
end

-- The steps of a station: placed already: done
local function AddStation(pick, steps, e, made)
    if e.told then return end
    e.told = true
    if e.stands or made then
        steps.Add("station", (e.own and "place your " or "use a ") .. e.name, true)
        return
    end
    for i, text in ipairs(e.texts) do
        steps.Add("station", text .. (i == #e.texts and e.places and ReadyText(pick) or ""))
    end
end

-- Which of a pick's stations a crafted material needs
local function StationOf(stations, key)
    for _, e in ipairs(stations) do
        if e.s.mat == key or type(e.s.crafts) == "table" and e.s.crafts[key] then return e end
    end
    local craft = FM.KnownCraft(key)
    for _, s in ipairs(craft and type(craft.stations) == "table" and craft.stations or EMPTY) do
        if stations[s.name] then return stations[s.name] end
    end
    return nil
end

-- The crafted materials of a pick, the ones others need first: { { key, n = still to craft, planned }, ... }. now: nil also while
-- nothing tells what it takes (a saved plan before the first pass, a recipe to learn you learned): then the craft log tells
local function Crafted(pick, now)
    local list, seen = {}, {}
    local function Add(key, n)
        local m = type(pick.mats) == "table" and pick.mats[key]
        if seen[key] then return end
        seen[key] = true
        list[#list + 1] = { key = key, n = n, planned = math_max(n, type(m) == "table" and Int(m.craft) or 0) }
    end
    for _, e in ipairs(now and FM.PickCraftsOpen(now) or EMPTY) do Add(e.key, e.n) end
    -- (those that are made: before the rest, in one order)
    local done = {}
    for key, m in pairs(type(pick.mats) == "table" and pick.mats or EMPTY) do
        if type(m) == "table" and Int(m.craft) > 0 and not seen[key] then done[#done + 1] = key end
    end
    table_sort(done)
    for i = #done, 1, -1 do
        local planned = Int(pick.mats[done[i]].craft)
        table.insert(list, 1, { key = done[i], n = now and 0 or FM.CraftsLeft and FM.CraftsLeft(pick, done[i]) or planned, planned = planned })
    end
    return list
end

local function Crafts(pick, steps, now, made)
    local stations = Stations(pick)
    for _, c in ipairs(Crafted(pick, now)) do
        local e, at = StationOf(stations, c.key), ""
        if e and c.n > 0 and not made then
            -- its own one is named here; one to get first, or one the pick's own craft needs too, has its step before it
            if not e.s.mat or not e.own then AddStation(pick, steps, e) end
            at = e.own and " at your " .. e.name .. (e.s.mat and not e.stands and ReadyText(pick) or "") or " at the " .. e.name
            e.told = true
        elseif e and e.s.mat then
            e.told = true
        end
        local more = c.n > 0 and c.n < c.planned
        steps.Add("material", string_format("craft %s%s %s%s", Count(c.n > 0 and not made and c.n or c.planned), more and not made and " more" or "", Name(c.key), at),
            made or c.n <= 0)
    end
    for _, e in ipairs(stations) do
        if not e.s.mat then AddStation(pick, steps, e, made) end
    end
end

-- "Craft 10 Barbaric Bracers", "Craft 6 more Barbaric Bracers (+20%)", done: "Craft 10 Barbaric Bracers"
local function Make(pick, steps)
    local text, done = FM.PickMakeStep(pick)
    if not text then text = type(pick.steps) == "table" and pick.steps[pick.makeStep] or nil end
    if not text then return end
    local crafted, target = FM.PickProgress(pick)
    if done then
        text = "craft " .. Count(math_max(crafted, target)) .. " " .. Name(pick.key)
    else
        local n, more, rest = text:match("^make (%S+)( ?m?o?r?e?)(.*)$")
        if n then text = string_format("craft %s%s %s%s", n, more == " more" and more or "", Name(pick.key), more == " more" and rest or more .. rest) end
    end
    steps.Add("make", text, done)
end

---------------------------------------------------------------- listing

-- Its list step, "List 10 at 1g 48s for 8h", what it keeps for your other picks before it; done once so many were listed since
local function List(pick, steps, text, able)
    local keep, list
    if FM.PickListStep then keep, list = FM.PickListStep(pick, text) end
    if keep then
        steps.Add("keep", keep)
        text = list
    end
    if text == "list 0" then return end
    local units = math_max(0, Int(pick.listUnits) - (keep and FM.KeptUnits(pick) or 0))
    if units > 0 then text = text:gsub("^list at ", "list " .. Count(units):gsub("%%", "%%%%") .. " at ", 1) end
    local since = tonumber(pick.planAt) or tonumber(pick.goalFrom) or tonumber(pick.frozenAt)
    local posted = able and units > 0 and since and FM.PostedSince and FM.PostedSince(pick.key, since, pick.char) or 0
    if posted > 0 and posted < units then
        text = text:gsub("^list your %S+ ", "list " .. Count(units - posted) .. " more ", 1):gsub("^list %S+ at ", "list " .. Count(units - posted) .. " more at ", 1)
    end
    steps.Add("list", text, posted > 0 and posted >= units)
end

---------------------------------------------------------------- each kind

local function MakerSteps(pick, steps)
    local plan = type(pick.steps) == "table" and pick.steps or EMPTY
    local made = FM.PickDone and FM.PickDone(pick) or false
    local _, _, left = FM.PickProgress(pick)
    made = pick.kind ~= "learn" and made or left ~= nil and left <= 0
    local first = pick.useStep or pick.takeStep or pick.mailStep or pick.buyStep or pick.stationStep or pick.makeStep or #plan + 1
    -- its recipe, and its station's Blueprint
    for i = 1, first - 1 do
        local done = made
        if pick.kind == "learn" and i == 1 and not pick.learnStep then
            done = done or (FM.PickGoal(pick)) == 1
        else
            for _, s in ipairs(type(pick.stations) == "table" and pick.stations or EMPTY) do
                local craft = s.how == "blueprint" and FM.KnownCraft(s.key)
                done = done or craft and craft.learned == true
            end
        end
        if i ~= pick.learnStep then steps.Add("learn", FM.PickLearnText(pick, i, plan[i]), done) end
    end
    local now = not made and FM.PickMaterials(pick) or nil
    local me = FM.PlayerName()
    local other = pick.char ~= nil and pick.char ~= me
    -- one out of scope whose units of yours the plan's picks use (FRV-133)
    if pick.extra and pick.useStep and type(plan[pick.useStep]) == "string" and plan[pick.useStep]:find("(used by", 1, true) then
        steps.Add("use", plan[pick.useStep], made)
    end
    Buys(pick, steps, made)
    for _, l in ipairs(not made and FM.LinksOf and FM.LinksOf(pick) or EMPTY) do
        if not l.stock and l.todo > 0 and l.from then
            steps.Add("link", string_format("make %s %s with pick #%d first", Count(l.todo), Name(l.key), l.from.rank or 0))
        end
    end
    if other then
        -- (nobody here sees that character's bags and mail: as planned)
        for _, i in ipairs({ pick.takeStep or 0, pick.mailStep or 0 }) do
            if plan[i] then steps.Add("mail", plan[i], made) end
        end
    else
        local away, names = {}, nil
        for _, line in ipairs(now and now.lines or EMPTY) do
            if line.chars > 0 then away[#away + 1], names = { key = line.key, n = line.chars }, names or line.charNames end
        end
        if away[1] then steps.Add("mail", string_format("mail %s from %s to %s", Some(away), names or "your other characters", tostring(me))) end
        local mail, whole = InMail(pick, now)
        for _, name in ipairs(made and EMPTY or ToolsOf(pick)) do
            local at, key = ToolAt(pick, name)
            if at == "mail" then
                if not mail[1] then mail = {} end -- (it can be the shared empty list)
                mail[#mail + 1], whole = { key = key, n = 1 }, false
            end
        end
        if mail[1] then
            steps.Add("mail", MailText(mail, whole))
        elseif (now or made) and CameByMail(pick) then -- (without now nobody knows what still waits there)
            steps.Add("mail", "take the materials from the mailbox", true)
        end
    end
    -- a recipe out of reach is learned once its materials are there (FRV-1305)
    if pick.learnStep then steps.Add("learn", FM.PickLearnText(pick, pick.learnStep, plan[pick.learnStep]), made or (FM.PickGoal(pick)) == 1) end
    Crafts(pick, steps, now, made)
    Make(pick, steps)
    for i = (pick.makeStep or #plan) + 1, #plan do
        if type(plan[i]) == "string" and plan[i]:find("^list ") then
            List(pick, steps, plan[i], made)
        else
            steps.Add("wait", plan[i])
        end
    end
end

-- An AH flip and a vendor flip: what is left of its number, its units out of the mailbox, the listing
local function FlipSteps(pick, steps)
    local plan = type(pick.steps) == "table" and pick.steps or EMPTY
    local done, target = FM.PickGoal(pick)
    done, target = done or 0, target or 0
    local left, whole = math_max(0, target - done), target > 0 and done >= target
    local bought = done > 0 and " more" or ""
    if whole then
        steps.Add("buy", "buy " .. Count(math_max(done, target)), true)
    elseif pick.kind == "vendor" then
        steps.Add("buy", string_format("buy %s%s %s", Count(left), bought, FM.PicksAtVendor(pick.key, pick.unitCost, pick.offer, nil, pick.unitCost)))
    elseif not pick.noFlip and not pick.gone then
        local top = type(pick.buys) == "table" and pick.buys[1] and pick.buys[1].top
        steps.Add("buy", left > 0 and top and string_format("buy %s%s up to %s on the AH", Count(left), bought, (FM.MoneyShort or FM.FormatMoney)(top)) or plan[1], false,
            SnipeHint(pick, { { key = pick.key, n = left, top = top } }), FM.FlipBuyNote and FM.FlipBuyNote(pick):gsub("^ ", ""))
    end
    local mail = pick.kind == "flip" and done > 0 and FM.InMail and math_min(done, Int((FM.InMail(pick.key)))) or 0
    if mail > 0 then
        steps.Add("mail", MailText({ { key = pick.key, n = mail } }, false))
    elseif pick.kind == "flip" and whole then
        steps.Add("mail", string_format("take %s from the mailbox", done == 1 and "it" or "them"), true)
    end
    for i = 2, #plan do
        if type(plan[i]) == "string" and plan[i]:find("^list ") then
            if not (pick.noFlip or pick.gone) or done > 0 then List(pick, steps, plan[i], done > 0) end
        else
            steps.Add("wait", plan[i])
        end
    end
end

-- The steps of a pick in their order: { { id = "learn", "buy", "link", "mail", "material", "station", "make", "wait", "keep", "list",
-- text = "Craft 3 Cured Heavy Hide", done, hint = what the tooltip adds, note = what both add in grey }, ..., next = the number of
-- the first one that is not done (nil: all are) }
function FM.PickSteps(pick)
    local steps = New()
    if type(pick) ~= "table" then return steps end
    if MAKES[pick.kind] and pick.makeStep then
        MakerSteps(pick, steps)
    elseif pick.kind == "flip" or pick.kind == "vendor" then
        FlipSteps(pick, steps)
    else
        -- a Stock pick, a recipe to level for: as planned
        local done = FM.PickDone and FM.PickDone(pick) or false
        for _, text in ipairs(type(pick.steps) == "table" and pick.steps or EMPTY) do
            if type(text) == "string" and text:find("^list ") then List(pick, steps, text, true) else steps.Add("wait", text, done) end
        end
    end
    -- what comes before a craft that is made is over, whatever became of it
    for i = #steps, 1, -1 do
        if steps[i].id == "make" and steps[i].done then
            for k = 1, i do steps[k].done = true end
            break
        end
    end
    for i, step in ipairs(steps) do
        if not step.done then
            steps.next = i
            break
        end
    end
    return steps
end

-- Whether something is left to buy among a pick's steps
function FM.PickBuying(steps)
    for _, step in ipairs(steps) do
        if step.id == "buy" and not step.done then return true end
    end
    return false
end

-- At most `most` lines of a pick's steps for its tooltip: { { text, state = "done", "next" or "later", hint, note }, ... }. When
-- there are more, the first done ones become one line ("3 steps done"), then the last ones one ("+2 steps")
function FM.PickStepLines(steps, most)
    local lines = {}
    local over = #steps - most
    local done = (steps.next or #steps + 1) - 1
    local from = 1
    if over > 0 and done > 1 then
        local n = math_min(done, over + 1)
        lines[1] = { text = string_format("%d steps done", n), state = "done" }
        from, over = n + 1, over - n + 1
    end
    local to = over > 0 and #steps - over - 1 or #steps
    for i = from, to do
        local s = steps[i]
        lines[#lines + 1] = { text = s.text, state = s.done and "done" or i == steps.next and "next" or "later", hint = s.hint, note = s.note }
    end
    if to < #steps then lines[#lines + 1] = { text = string_format("+%d steps", #steps - to), state = "later" } end
    return lines
end

-- The row's text of the steps: "Next: take the materials from the mailbox  >  craft 3 Cured Heavy Hide  >  +3 steps"; "" when all
-- are done. after: what goes behind the first one (the warning about its materials); sep: between two
function FM.PickNextText(steps, after, sep)
    local list = {}
    for i = steps.next or #steps + 1, #steps do
        if not steps[i].done then list[#list + 1] = steps[i] end
    end
    if not list[1] then return "" end
    local function Lower(s) return s.text:sub(1, 1):lower() .. s.text:sub(2) .. (s.note and " |cFF9D9D9D" .. s.note .. "|r" or "") end
    local text = "Next: " .. Lower(list[1]) .. (after or "")
    if list[2] then text = text .. sep .. Lower(list[2]) end
    if #list > 2 then text = text .. sep .. string_format("+%d step%s", #list - 2, #list == 3 and "" or "s") end
    return text
end
