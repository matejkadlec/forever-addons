local _, FM = ...

-- A pick's tooltip, its first lines and its materials: how many crafts there is everything for, what the AH cannot give
-- (FRV-1211), what to do next step by step (FRV-1213, trade/PickSteps.lua) and what it has of each material. The columns are
-- those of ui/MaterialTips.lua, the order of the sections ui/table/Tooltips.lua PickTooltip

local type = type
local ipairs = ipairs
local pairs = pairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format

local GREY = "|cFF9D9D9D"
local GREEN = "|cFF33FF66"
local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"
local WHITE = "|cFFFFFFFF"
local BRIGHT = "|cFFFFF468" -- the next step

local MOST_STEPS = 8 -- the lines of "What to do"
-- The game's own icons (verified in wow-ui-source, forever): the tick of a ready check, the arrow of a chat menu
local MARK = { done = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t", next = "|TInterface\\ChatFrame\\ChatFrameExpandArrow:12:12|t" }
local MARK_WIDTH, MARK_GAP = 12, 4

local SRC_LABEL = { vendor = "vendor", ah = "AH", last = "last seen" }

local Pad, Header, Note, Count, Times = FM.TipPad, FM.TipHeader, FM.TipNote, FM.TipCount, FM.TipTimes

-- ui/table/Base.lua's formatting, read when a tooltip is built (it loads first)
local function Money(copper, color, digits) return FM.MoneyShort(copper, color, digits) end
local function Name(key) return FM.GetName(key) end

---------------------------------------------------------------- what the AH cannot give

-- The warning of a pick whose materials the AH has too few of (FM.PickLimit, trade/PickCut.lua), short for its row: "Heavy Hide
-- for 7 only", "no Heavy Hide"; nil without one. The second value: its color, orange once the amount follows it
function FM.PickLimitText(pick)
    local l = FM.PickLimit and FM.PickLimit(pick)
    if not l then return nil end
    if l.plain then return string_format("only %s of %s listed at its price", Count(l.listed), Count(l.left)), RED end
    local color = l.from and ORANGE or RED
    if l.units <= 0 or l.listed == 0 then return "no " .. Name(l.key), color end
    return string_format("%s for %s only", Name(l.key), Count(l.units)), color
end

-- The same in the tooltip, one line; full (Shift held): with the numbers it goes by
local function LimitLine(tt, pick)
    local l = FM.PickLimit and FM.PickLimit(pick)
    if not l then return end
    local text
    if l.plain then
        text = string_format("The AH has only %s of the %s %s it still buys at a price that still pays.", Count(l.listed), Count(l.left), Name(l.key))
    elseif l.units <= 0 or l.listed == 0 then
        text = string_format("The AH has no %s at a price that still pays.", Name(l.key))
    else
        text = string_format("The AH has %s for only %s%s %s at a price that still pays.", Name(l.key), Count(l.units),
            l.own and " of your " .. Count(l.of) or "", (l.own and l.of or l.units) == 1 and "craft" or "crafts")
    end
    local grey = {}
    if l.from then grey[1] = string_format("Changed from %s to %s.", Count(l.from), Count(l.to)) end
    local view = FM.TipView(tt)
    if view and view.full and (l.left or 0) > 0 and l.listed then
        grey[#grey + 1] = string_format("(needs %s more, %s listed%s)", Count(l.left), Count(l.listed),
            type(l.top) == "number" and " up to " .. Money(l.top) or "")
    end
    Note(tt, text .. (grey[1] and "|r " .. GREY .. table.concat(grey, " ") or ""), l.from and ORANGE or RED)
end

---------------------------------------------------------------- the first lines and what to do

-- Below a pick's kind: "Completed." or "Accepted, plan frozen 27.12. 18:40 (right-click: Unfreeze this plan)" (FRV-404, FRV-547,
-- FRV-626), "You can make 8 of 10 now. Missing: ...", what the AH cannot give, what it holds beyond its crafts
function FM.TipPickHead(tt, pick)
    if pick.frozen and FM.PickDone and FM.PickDone(pick) then
        local hides = FM.GuideKeys("pick.done") -- nil: that click is not bound (FRV-709)
        Note(tt, "Completed." .. (hides and (" " .. hides .. " hides it.") or ""), GREEN)
    elseif pick.frozen then
        local at = type(pick.accepted) == "number" and pick.accepted or pick.frozenAt
        Note(tt, (pick.accepted and "Accepted, plan frozen" or "Frozen") .. (type(at) == "number" and (" " .. FM.FormatDate(at, true) .. date(" %H:%M", at)) or "")
            .. " (right-click: Unfreeze this plan)", FM.COLOR.BLUE)
    end
    local text, whole = nil, false
    if FM.PickCanMakeText then text, whole = FM.PickCanMakeText(pick) end
    if text then Note(tt, text, whole and GREEN or WHITE) end
    LimitLine(tt, pick)
    local over = FM.PickOverText and FM.PickOverText(pick)
    if over then Note(tt, over) end
end

-- "What to do": the steps with those done ticked off, the next one bright
function FM.TipPickSteps(tt, pick)
    local steps = FM.PickSteps and FM.PickSteps(pick)
    if not (steps and steps[1]) or FM.PickDone and FM.PickDone(pick) and not steps.next then return end
    FM.TipSection(tt, "steps")
    Header(tt, "What to do")
    for _, s in ipairs(FM.PickStepLines(steps, MOST_STEPS)) do
        local color = s.state == "done" and GREY or s.state == "next" and BRIGHT or WHITE
        local text = s.state == "done" and s.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or s.text:gsub("|r", "|r" .. color)
        local more = s.state ~= "done" and ((s.hint and " " .. s.hint or "") .. (s.note and " " .. s.note or "")) or ""
        tt:AddLine((MARK[s.state] or Pad(MARK_WIDTH)) .. Pad(MARK_GAP) .. color .. text .. "|r" .. (more ~= "" and GREY .. more .. "|r" or ""),
            1, 1, 1, true)
    end
end

-- Whether "What to do" says when the pick's station is ready
local function StepsReady(tt, pick)
    local view = FM.TipView(tt)
    if view and view.on and view.on.steps == false then return false end
    for _, s in ipairs(FM.PickSteps and FM.PickSteps(pick) or {}) do
        if not s.done and s.text:find("(ready in ", 1, true) then return true end
    end
    return false
end

-- The lines of a pick's plan as its tooltip shows them (FM.CampReasons), without the note of its camp features' cooldown when
-- "What to do" has it in the step it stops
function FM.TipPickReasons(tt, pick)
    -- (those of its crafting station as of now, FRV-1215; who teaches its recipe as well, FRV-1321)
    local reasons = FM.PickLearnReasons(pick, FM.CampReasons(pick))
    if not StepsReady(tt, pick) then return reasons end
    local list = {}
    for _, r in ipairs(reasons) do
        if not (r.camp and type(r[2]) == "string" and r[2]:find("on cooldown for", 1, true)) then list[#list + 1] = r end
    end
    return list
end

---------------------------------------------------------------- the materials

-- Where the units of yours a pick's plan counts with come from (trade/picks/Candidates.lua MaterialPlan), and what is bought and
-- made for it since: "your 20", "your 14 (bags and bank), from the mailbox 6, bought 100", "none of your 100 (pick #1 uses 100)";
-- nil for none. now: its line (FM.PickMaterials). left: { gone = the units that are not there any more (FRV-739), from = what your
-- other picks make for it (FRV-722) }
local function OriginText(e, now, left)
    if type(e) ~= "table" then e = {} end
    local gone = left and left.gone
    if gone and gone.stock > 0 then
        local rest, n = {}, gone.stock
        for k, v in pairs(e) do rest[k] = v end
        for _, field in ipairs({ "stock", "mail", "chars" }) do
            local of = math_min(n, rest[field] or 0)
            rest[field], n = (rest[field] or 0) - of, n - of
        end
        e = rest
    end
    -- units of yours an earlier pick uses (FRV-98), so the number does not read as all you hold: "pick #1 uses 120"
    local taken
    if e.taken and e.taken[1] then
        local by = {}
        for i, t in ipairs(e.taken) do by[i] = string_format("pick #%d %s%s", t.rank, i == 1 and "uses " or "", Count(t.n)) end
        taken = table.concat(by, ", ")
    end
    local of = taken and string_format("of your %s, %s", Count(e.own or 0), taken) or nil
    local bits = {}
    local mail, chars = (e.mail or 0) > 0, (e.chars or 0) > 0
    if (e.stock or 0) > 0 then
        local where = (e.where and e.where ~= "bags") and e.where or nil
        -- the earlier picks' share goes with the last of your units the line names
        local note = (of and not mail and not chars) and of or nil
        note = where and note and (where .. "; " .. note) or where or note
        bits[#bits + 1] = "your " .. Count(e.stock) .. (note and (" (" .. note .. ")") or "")
    end
    if mail then bits[#bits + 1] = "from the mailbox " .. Count(e.mail) .. ((of and not chars) and (" (" .. of .. ")") or "") end
    -- the units on your other characters, by their names (FRV-11): "from Bankalt and Miner 25"
    if chars then bits[#bits + 1] = "from " .. (e.charNames or "your other characters") .. " " .. Count(e.chars) .. (of and (" (" .. of .. ")") or "") end
    if taken and not bits[1] and (e.own or 0) > 0 then bits[1] = string_format("none of your %s (%s)", Count(e.own), taken) end
    for _, l in ipairs(left and left.from or {}) do bits[#bits + 1] = Count(l.n) .. " " .. FM.LinkSource(l) end
    if (now.bought or 0) > 0 then bits[#bits + 1] = "bought " .. Count(now.bought) end
    if (now.yours or 0) > 0 then bits[#bits + 1] = Count(now.yours) .. " of yours" end -- in place of buying them (FRV-1212)
    return bits[1] and table.concat(bits, ", ") or nil
end

-- A pick's notes under a material line: why the plan buys one it could craft (FRV-78, FRV-69), or how much dearer
-- buying what it crafts would have been. extended: Extended Materials tooltip (FRV-546); off, only the notes that
-- explain the dearer way (no units left to craft it, the recipe, its cooldown, its crafting station, no price)
local function PlanNotes(m, e, notes, extended, gone)
    if gone and gone.lost > 0 then
        notes[#notes + 1] = { string_format("%s of yours %s gone (used, sold or another pick has %s): bought again", Count(gone.lost),
            gone.lost == 1 and "is" or "are", gone.lost == 1 and "it" or "them"), ORANGE }
    end
    if gone and gone.gone > gone.lost then
        local n = gone.gone - gone.lost
        notes[#notes + 1] = { string_format("%s of yours went into another pick's crafts, which buys or makes %s again", Count(n), n == 1 and "it" or "them") }
    end
    local buy = m.src == "craft" and m.buy or m
    local ref = extended and buy and FM.RefNote(buy) or ""
    if ref ~= "" then notes[#notes + 1] = { (ref:gsub("^ %((.*)%)$", "%1")) } end
    if type(e) ~= "table" then return end
    local why = e.buyWhy
    if type(why) == "table" and why.at then
        -- not where it only repeats the line's own "(craft price X)" (FRV-547): kept where the units it bought would
        -- cost another price to craft, or where it adds the crafting time buying saves
        local craft = m.src == "craft" and m or m.craftAlt
        local premium = extended and FM.BuyPremiumText(why.at, why.vs, why.secs, true)
        local saves = premium and type(why.secs) == "number" and why.secs > 0
        local other = not (craft and type(craft.unit) == "number" and math_floor(craft.unit + 0.5) == math_floor(why.at + 0.5))
        if extended and (other or saves) then
            notes[#notes + 1] = { "bought: crafting costs " .. Money(why.at) .. GREY .. " each" .. (premium and (", " .. premium) or "") }
        end
    elseif type(why) == "table" and why.missing then
        notes[#notes + 1] = { "bought: no " .. Name(why.missing) .. " left to craft it" }
    elseif type(why) == "table" and type(why.cooldown) == "string" then
        -- its recipe's cooldown (FRV-520): ready later, or the plan's one cast is another pick's or run's
        notes[#notes + 1] = { "bought: " .. why.cooldown }
    elseif type(why) == "table" and type(why.station) == "string" then
        -- the crafting station its recipe needs (FRV-1003): none its character can place now, or no time left there
        notes[#notes + 1] = { "bought: " .. why.station }
    elseif e.noCraft == "recipe not learned" then
        notes[#notes + 1] = { "bought: recipe not learned" }
    elseif type(e.noCraft) == "table" and e.noCraft.missing then
        notes[#notes + 1] = { "bought: no price for " .. Name(e.noCraft.missing) }
    end
    local made = e.craftWhy
    local premium = extended and type(made) == "table" and FM.BuyPremiumText(made.at, made.vs)
    if premium then notes[#notes + 1] = { "crafted: " .. premium } end
end

-- What a unit of a line costs the plan, and what else it could cost: a crafted one its craft price ("AH 19s"), a bought one its
-- buy price ("AH; craft price 14s 95c", "vendor, -5%")
local function PriceOf(m, e, line)
    local craft = m.src == "craft" and m or m.craftAlt
    local buy = m.src == "craft" and m.buy or m
    local crafted = craft and (line.craft > 0 or type(e) == "table" and (e.craft or 0) > 0)
    local src = buy and (SRC_LABEL[buy.src] or buy.src) or nil
    if src and buy.src == "ah" and buy.atVendor then src = src .. " and vendor" end
    if src and buy.src == "ah" and buy.approx then src = src .. " *" end
    if crafted then return craft.unit, "crafted" .. (buy and buy.unit and "; " .. (src or "to buy") .. " " .. Money(buy.unit) .. GREY or "") end
    local unit = buy and buy.unit
    if type(e) == "table" and (e.vendor or 0) > 0 and e.vendorUnit then
        if (e.ah or 0) <= 0 then unit, src = e.vendorUnit, "vendor" end
        if e.barterPct then src = src .. string_format(", -%d%% at the vendor", e.barterPct) end -- (your Bartering, FRV-477)
    end
    return unit, (src or "no price") .. (craft and craft.unit and "; craft price " .. Money(craft.unit) .. GREY or "")
end

-- "17/20", green when all is there, red when the AH cannot give what is missing, else orange
local function HaveText(line, limit)
    local color = line.have >= line.need and GREEN or limit and limit.key == line.key and (not limit.left or limit.left > limit.listed) and RED or ORANGE
    return color .. Count(line.have) .. "/" .. Count(line.need) .. "|r"
end

-- Materials for the crafts left of a craft pick (FRV-1211): a line each, what it has and needs, the price of a unit and what is
-- still to do about it; under one the plan crafts itself its own materials. With Extended Materials tooltip (FRV-546) the grey
-- notes too: how many a craft takes, the source and where the units come from, why it buys or crafts, the nearest vendors
function FM.TipPickMaterials(tt, row, pick)
    local now = FM.PickMaterials and FM.PickMaterials(pick)
    if not now then return end -- (all is made)
    local view = FM.TipView(tt)
    local extended = not view or view.materialNotes
    FM.TipSection(tt, "materials")
    Header(tt, string_format("Materials for %s %s", Count(now.runs), now.runs == 1 and "craft" or "crafts"))
    local links = {}
    for _, l in ipairs(FM.LinksOf and FM.LinksOf(pick) or {}) do
        if not l.stock then
            links[l.key] = links[l.key] or {}
            table.insert(links[l.key], l)
        end
    end
    local lines, vendors, limit = {}, FM.TipVendorPrices(tt, extended), FM.PickLimit and FM.PickLimit(pick)
    for _, line in ipairs(now.lines) do
        local m, e = line.part, pick.mats[line.key]
        local left = { gone = FM.MissingUnits and FM.MissingUnits(pick, line.key), from = links[line.key] }
        local unit, src = PriceOf(m, e, line)
        local notes = {}
        if extended then
            local origin = OriginText(e, line, left)
            notes[1] = { string_format("%s per craft, %s%s", Times(line.n):gsub(" ?x$", ""), src, origin and "; " .. origin or "") }
        end
        for _, note in ipairs(FM.VendorNotes and FM.VendorNotes(pick, line.key, extended and line.vendor > 0) or {}) do notes[#notes + 1] = note end
        PlanNotes(m, e, notes, extended, left.gone)
        lines[#lines + 1] = { depth = line.depth, icon = FM.TableItemIcon and FM.TableItemIcon(line.key), name = WHITE .. Name(line.key) .. "|r",
            have = HaveText(line, limit), price = Money(unit), plan = FM.PickLineTodo(pick, line, now.runs), notes = notes }
        local buy = m.src == "craft" and m.buy or m
        vendors.Add(m, buy and (buy.src == "vendor" or buy.atVendor) or type(e) == "table" and (e.vendor or 0) > 0)
    end
    FM.TipMaterialColumns(tt, lines)
    vendors.Write()
end
