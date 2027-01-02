local _, FM = ...

-- Learn's "Level up" list (FRV-539): the route from a character's skill in the profession chosen to a target skill
-- (trade/Leveling.lua), a few rows per span of it: its recipe and the next best ones, each with a box (FRV-1339,
-- trade/LevelSpans.lua, ui/LevelTicks.lua). Learn's dropdown right of the search box chooses between its
-- recipes and this list, as Items' dropdown chooses its lists (FRV-328); ui/table/Tabs.lua shows its table
-- (TAB_BY_ID.levelup). The profession and the character are Learn's two dropdowns' (the profession Level up's own choice,
-- FRV-1260); left of them stands the mode the
-- route is picked by (Profitable, Cheapest, Balanced, Fastest; FRV-629), right of the list's dropdown Filters (a set of
-- its own, FRV-1322, ui/Filters.lua) and Target skill. A rank to train has a row of its own (FRV-1307, trade/Ranks.lua).
-- Loaded before ui/table/Base.lua (its columns are read by ui/table/Tabs.lua); the table's helpers
-- (FM.TableUI) are read when a cell is drawn

local type = type
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_ceil = math.ceil
local math_min = math.min
local math_max = math.max
local string_format = string.format
local string_lower = string.lower
local string_find = string.find
local table_sort = table.sort
local table_concat = table.concat

local GREY = "|cFF9D9D9D"
local WHITE = "|cFFFFFFFF"
local LABEL = "|cFFB0B0B0"
local HEAD = "|cFFFFD100"
local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"
local BLUE = FM.COLOR and FM.COLOR.BLUE or "|cFF66CCFF"

local function Money(copper)
    if type(copper) ~= "number" then return GREY .. "-|r" end
    return FM.MoneyShort(copper)
end

-- A result: green with + when it earns, red with - when it costs (the table's PPG cells)
local function Result(copper)
    if type(copper) ~= "number" then return GREY .. "-|r" end
    return FM.P1gText(copper)
end

local function Count(n)
    if type(n) ~= "number" then return GREY .. "-|r" end
    if n > 0 and n < 1 then return "<1" end
    return FM.FormatCount(math_floor(n + 0.5))
end

-- "45 s", "12 min", "1.5 h"
local function Duration(seconds)
    if type(seconds) ~= "number" then return GREY .. "?|r" end
    if seconds < 60 then return string_format("%d s", math_floor(seconds + 0.5)) end
    if seconds < 3600 then return string_format("%d min", math_floor(seconds / 60 + 0.5)) end
    return string_format("%.1f h", seconds / 3600)
end
FM.LevelDuration = Duration -- for the tests

local function Name(key)
    local T = FM.TableUI
    return T and T.Name and T.Name(key) or (FM.GetName and FM.GetName(key)) or tostring(key)
end

local function NoCoords(where)
    return ((where or "?"):gsub("%s*%([%d%.]+, [%d%.]+%)$", ""))
end

---------------------------------------------------------------- Learn's list

local LISTS = { "learn", "levelup" }
local LIST_OK = { learn = true, levelup = true }

-- The list Learn shows: "learn" (its recipes) or "levelup" (settings.tableLearnList, account-wide like Items' list)
function FM.TableLearnList()
    local list = FM.GetSettings().tableLearnList
    return LIST_OK[list] and list or "learn"
end

-- Shows a list on Learn; true when it changed
function FM.SetTableLearnList(list)
    if not LIST_OK[list] or FM.TableLearnList() == list then return false end
    FM.GetSettings().tableLearnList = list
    return true
end

local LIST_TIP = {
    learn = { "Recipes to learn", "Every recipe you can learn, one row each with what it costs and earns." },
    levelup = { "Level up", "The route from the skill in the profession chosen (the dropdowns in this row) to Target skill: which recipe to craft from which skill to which, how many crafts it takes on average, what the materials cost and what the products bring back. The dropdown left of the profession says how the route is picked: Profitable, Cheapest, Balanced or Fastest. A recipe you know costs nothing to learn; one you would buy counts once." },
}

local function ListLabel(list)
    return list == "levelup" and "Level up" or "Recipes"
end

---------------------------------------------------------------- the route of the choices

-- A profession as its character has it (an entry of FM.sources.profs): the character dropdown's one, with "All
-- characters" the first that has it: the logged-in one, then the higher skill, then the name (FRV-622)
local function EntryOf(sources, char, value)
    local best
    for _, p in ipairs(sources and sources.profs or {}) do
        if p.value == value and (char == FM.CHAR_ALL or p.char == char) then
            local better = not best
            if best and not best.current then
                local a, b = p.skill or 0, best.skill or 0
                better = p.current or a > b or (a == b and tostring(p.char) < tostring(best.char))
            end
            if better then best = p end
        end
    end
    return best
end

-- The profession the route is for (FRV-1260), one of those the character chosen has, so there always is one while it has
-- any: the one chosen on Level up last (settings.levelUpProf), else the one the other tabs are filtered to
-- (settings.tableProf), else the first of the dropdown under Target skill, else the first. One it picks by itself is not
-- saved anywhere. nil: the character has none (NoProfText says why)
local function ChosenProf()
    local settings = FM.GetSettings()
    local char = FM.TableChar(settings)
    local sources = FM.sources or (FM.Sources and FM.Sources())
    local choices = FM.ProfessionChoices(sources, char)
    for _, value in ipairs({ settings.levelUpProf or false, FM.TableProf(settings) or false }) do
        local p = value and EntryOf(sources, char, value)
        if p then return p end
    end
    local target = FM.LevelUpTarget()
    for _, c in ipairs(choices) do
        local p = EntryOf(sources, char, c.value)
        if p and (p.skill or 0) < target then return p end
    end
    return choices[1] and EntryOf(sources, char, choices[1].value) or nil
end
FM.LevelUpProf = ChosenProf

-- A profession chosen in the dropdown on Level up: its own, the other tabs keep theirs. True when the one shown changed
function FM.SetLevelUpProf(value)
    local shown = ChosenProf()
    FM.GetSettings().levelUpProf = value
    if shown and shown.value == value then return false end
    if FM.TableFiltersChanged then FM.TableFiltersChanged("levelup") end
    return true
end

-- Target skill (settings.levelUpTarget, the profession's cap by default); "Sell products to vendors only" of the filters
-- ("Vendor only" in the filter row until 1.275; settings.levelUpVendorOnly); the other filters (the tab's set
-- "levelup", core/TabFilters.lua) as FM.LevelCandidate reads them, with the settings' lengths of a stretch (FRV-1338)
function FM.LevelUpTarget()
    local n = tonumber(FM.GetSettings().levelUpTarget)
    if not n then return FM.PROFESSION_MAX_SKILL end
    return math_max(1, math_min(FM.PROFESSION_MAX_SKILL, math_floor(n)))
end

function FM.LevelUpVendorOnly()
    return FM.GetSettings().levelUpVendorOnly == true
end

local function Length(key) return FM.SettingClamp(key, FM.GetSettings()[key] or FM.DEFAULTS[key]) end

function FM.LevelUpFilters()
    local set = FM.TableFilters("levelup")
    return { vendor = set.levelVendor, trainer = set.levelTrainer, ah = set.levelAH, craftOver = set.levelCraftOver,
        learnOver = set.levelLearnOver, min = Length("levelUpMin"), usual = Length("levelUpUsual"),
        usualLow = Length("levelUpUsualLow") }
end

-- The modes as their dropdown shows them (FRV-629), in the order of FM.LEVEL_MODES (trade/Leveling.lua)
FM.LEVEL_MODES_UI = {
    name = { profitable = "Profitable", cheapest = "Cheapest", balanced = "Balanced", fastest = "Fastest" },
    line = {
        profitable = "Only stretches that earn gold after the recipe's price, with the most gold in total. Where no recipe does, the list says so.",
        cheapest = "The most gold left at the end, or the least spent. Equal routes: the one with less crafting time.",
        balanced = "Between Fastest and Cheapest: it gives up about the same share of Fastest's time as of Cheapest's gold.",
        fastest = "The least crafting time, whatever it costs. Equal routes: the one that leaves more gold.",
    },
    tip = "How the route picks its recipes. Switching back to a mode you looked at before is instant.",
}

-- The mode the route is picked by (settings.levelUpMode; an unknown saved value reads as Cheapest)
function FM.LevelUpMode()
    local mode = FM.GetSettings().levelUpMode
    return FM.LEVEL_MODES_UI.name[mode] and mode or "cheapest"
end

-- A mode chosen: saved, the list drawn again from its first row; returns whether anything changed
function FM.SetLevelUpMode(mode)
    if not FM.LEVEL_MODES_UI.name[mode] or FM.LevelUpMode() == mode then return false end
    FM.GetSettings().levelUpMode = mode
    if FM.TableFiltersChanged then FM.TableFiltersChanged("levelup") end
    if FM.RefreshSettingsPanel then FM.RefreshSettingsPanel() end -- the same choice on an open settings page (FRV-1341)
    return true
end

-- Sell products to vendors only, from the settings page (its Learn tab, FRV-1341) as from the filters: off saves nothing
function FM.SetLevelUpVendorOnly(on)
    FM.GetSettings().levelUpVendorOnly = on and true or nil
    if FM.TableFiltersChanged then FM.TableFiltersChanged("levelup") end
end

-- What the route shown is made for: the choices when the marketplace's pass last ran ({ trade = its numbers, p = the
-- profession's entry, target, vendorOnly, mode, filters, level = its character's then }). Another choice waits for the
-- next pass (FRV-673: new data or Refresh) unless the trigger "Filters changed" takes it (FRV-765, FM.FollowTabInputs), only a mode whose route is there already shows at once
local held

-- The route shown last ({ route, p, mode }), and a Cancel (trade/calc/Cancel.lua, FRV-1208): stopped = { trade = the numbers it was
-- for }. No search starts for them until Refresh or a changed choice (FM.LevelRelease); that route stays meanwhile
local lastShown, stopped

local function SameBut(a, b, mode)
    return a.p.char == b.p.char and a.p.value == b.p.value and a.target == b.target and a.vendorOnly == b.vendorOnly
        and FM.LevelFiltersKey(a.filters) == FM.LevelFiltersKey(b.filters) and (mode or a.mode == b.mode)
end

-- What the route goes by that moved since a's choices though no choice did, of the same character alone (another one
-- chosen is a choice): its level (FRV-1322; one not known now says nothing), the profession's cap, by a rank trained
-- (FRV-1307)
local function LevelMoved(a, b) return a.p.char == b.p.char and b.level ~= nil and a.level ~= b.level end
local function CapMoved(a, b)
    return a.p.char == b.p.char and a.p.value == b.p.value and (a.p.max or 0) ~= (b.p.max or 0)
end

-- The choices the route is for now, or nil without a profession; second: the dropdowns and boxes say something else, or
-- the level moved while its trigger "Level, gear and farming" is not ticked, or the cap and no pass came for it (third:
-- which, when it is all that waits)
local function Choices()
    local p = ChosenProf()
    if not p then return nil end
    local trade = FM.trade
    local now = { trade = trade, p = p, target = FM.LevelUpTarget(), vendorOnly = FM.LevelUpVendorOnly(), mode = FM.LevelUpMode(),
        filters = FM.LevelUpFilters(), level = FM.ProfessionCharLevel(p) }
    if type(trade) ~= "table" or trade.empty or trade.busy then return now, false end
    if not held or held.trade ~= trade then held = now end
    if LevelMoved(held, now) and FM.AutoTrigger("level") and not FM.LevelStopped() then held.level = now.level end
    local moved = LevelMoved(held, now) and "your level changed" or CapMoved(held, now) and "your skill changed" or nil
    if SameBut(held, now) then return held, moved ~= nil, moved end
    if SameBut(held, now, true) and FM.LevelRouteKept(now.mode) then
        held.mode = now.mode
        return held, moved ~= nil, moved
    end
    return held, true
end

-- Whether a choice, a new level or a trained rank waits for the next pass (FM.TabWaits); second: what, when it is no choice
function FM.LevelWaits()
    local choices, waits, why = Choices()
    return choices ~= nil and waits, why
end

-- A new level: the list follows or says that it waits (the client tells the level a moment after the event)
FM.On("PLAYER_LEVEL_UP", function()
    C_Timer.After(1, function()
        if FM.RefreshTable then FM.RefreshTable() end
    end)
end)

-- The choices now (FM.TabInputs), and the route made for them from now on (FM.TableFollow, FRV-765): its search is its
-- own, no pass is needed for it
function FM.LevelInputs()
    local p = ChosenProf()
    return { FM.LevelUpTarget(), FM.LevelUpVendorOnly(), FM.LevelUpMode(), p and p.char or false, p and p.value or false,
        FM.LevelFiltersKey(FM.LevelUpFilters()) }
end
function FM.LevelRelease()
    held, stopped = nil, nil
end

function FM.LevelStopped()
    return stopped ~= nil and stopped.trade == FM.trade
end

-- Cancel over the pass on this list: the route's search does not start behind it; over the search itself: it ends (false:
-- none runs)
function FM.HoldLevelRoute()
    FM.LevelRouteStop()
    stopped = { trade = FM.trade }
end
function FM.CancelLevelRoute()
    if not FM.LevelBusy() then return false end
    FM.HoldLevelRoute()
    FM.HoldInputs(function(id) return id == "levelup" end)
    if FM.RefreshTable then FM.RefreshTable() end
    return true
end

-- The route shown: route, profession entry (nil: the character has none), why there is no route ("busy": being worked out,
-- "stopped": you cancelled it), the mode it is for
local function Route()
    local choices = Choices()
    if not choices then return nil, nil, nil, FM.LevelUpMode() end
    if not FM.LevelRoute then return nil, choices.p, "busy", choices.mode end
    local trade = FM.trade
    local hold = FM.LevelStopped() or FM.Cancelled ~= nil and FM.Cancelled() and (type(trade) ~= "table" or trade.rowless)
    local route, why = FM.LevelRoute(choices.p, choices.target, choices.vendorOnly, choices.mode, hold, choices.filters,
        choices.level)
    if route then
        lastShown = { route = route, p = choices.p, mode = choices.mode }
    elseif hold then
        if FM.LevelStopped() and lastShown then return lastShown.route, lastShown.p, nil, lastShown.mode end
        why = "stopped"
    end
    return route, choices.p, why, choices.mode
end
FM.LevelUpRoute = Route

---------------------------------------------------------------- the columns

-- How a stretch's recipe is learned: "known", "Trainer Name 1s 20c", "a Blacksmithing trainer, not opened yet", "Pattern
-- on the AH 2g"
local function LearnText(st)
    local c = st.cand
    if not c then return "" end
    local way = c.way or {}
    if c.craft and c.craft.learned then return "known" end
    -- who is the nearest now, at its own price (FRV-1321); the route itself counts with the one of when it was made
    local route = way.route and FM.LearnFrom(c.craft, way.route) or {}
    if way.unknown then return NoCoords(route.where) .. ", not opened yet, price not known" end
    local where = way.ah and "Pattern on the AH" or NoCoords(route.where or route.kind)
    if st.recipe and st.recipe > 0 then
        return where .. " " .. (route.approx and "~" or "") .. Money(route ~= way.route and route.price or st.recipe)
    end
    if c.learnCost > 0 and (st.crafts or 0) > 0 then return where .. ", bought above" end -- (no craft: not bought at all)
    return where
end
FM.LevelLearnText = LearnText -- for the tests

-- Where a rank is trained and its price (FRV-1307): "Lilyssia, Stormwind City 50s", "a Tailoring trainer 50s", "book:
-- Expert Cookbook, Wulan, Desolace 1g", "quest: Dirge Quikcleave, Gadgetzan, Tanaris"; second: the price there, third and
-- fourth: why that trainer and a nearer one not opened yet (the nearest as of now, FM.RankNow, FRV-1321)
local function RankWhere(row)
    local rank = row.stretch.rank
    local place, cost, why, maybe = FM.RankNow(rank)
    place = place and NoCoords(place)
    if rank.kind == "book" then return "book: " .. rank.book .. (place and ", " .. place or ""), cost end
    if rank.kind == "quest" then return place and "quest: " .. place or "quest", cost end
    return place or (string_find(row.prof, "^[AEIOU]") and "an " or "a ") .. row.prof .. " trainer", cost, why, maybe
end

-- "Expert Tailoring needs level 20 (you are 18)"
local function RankLow(rank, who, level)
    return string_format("%s needs level %d (%s %d)", rank.title, rank.level, who, level)
end

-- A rank's row: red while the character's level is too low, orange once its skill stands at the cap, else light blue
local function RankCell(row)
    local rank = row.stretch.rank
    if rank.stop then return RED .. RankLow(rank, row.who, row.level) .. "|r" .. GREY .. "  the route ends here|r" end
    local color = rank.low and RED or row.skill >= rank.at and ORANGE or BLUE
    local low = rank.low and string_format("  needs level %d, %s %d", rank.level, row.who, row.level) or ""
    local where, cost = RankWhere(row)
    return color .. "Train " .. rank.title .. low .. "|r" .. GREY .. "  " .. where .. (cost and " " .. Money(cost) or "") .. "|r"
end

-- The skill a stretch's recipe is learned at while it is not known: the skill, whether it is an estimate; nil when known
local function LearnSkill(st)
    local c = st.cand
    if not c or c.craft and c.craft.learned or type(c.way) ~= "table" or type(c.way.req) ~= "number" then return nil end
    return c.way.req, c.way.route ~= nil and c.way.route.est == true
end

local function RecipeCell(row)
    local st = row.stretch
    if st.rank then return RankCell(row) end
    if st.gap then
        local filters = (row.leftOut or 0) > 0 and " with your filters|r" or "|r"
        if row.mode == "profitable" then
            return GREY .. string_format("No profitable run from %d to %d", st.from, st.to) .. filters
        end
        return GREY .. "no recipe gives a point here" .. filters
    end
    local T = FM.TableUI
    local icon = T and T.IconText and T.IconText(row.key) or ""
    local color = T and T.QualityColor and T.QualityColor(row.key) or WHITE
    local marks = FM.TableNameMarks and FM.TableNameMarks(row) or ""
    local need, est = LearnSkill(st)
    return icon .. color .. Name(row.key) .. "|r" .. marks .. GREY .. "  "
        .. (need and string_format("from %d%s  ", need, est and "*" or "") or "") .. LearnText(st) .. "|r"
end

-- Where the products go: "AH", "vendor" or "disenchant" (FRV-550), or "AH, " and one of these
local function BackWhere(st)
    local ah = (st.sold or 0) > 0
    local vendor = (st.vendorUnits or 0) > 0.0001
    local rest = st.disenchant and "disenchant" or "vendor"
    if ah and vendor then return "AH, " .. rest end
    return ah and "AH" or rest
end

local function BackCell(row)
    local st = row.stretch
    if st.gap then return "" end
    return Money(st.back) .. GREY .. " " .. BackWhere(st) .. "|r"
end

-- A stretch's or the route's crafting time, "~" before an estimate (a recipe whose cast time is not known)
local function TimeText(t)
    return (t.secondsEst and GREY .. "~|r" or "") .. Duration(t.seconds)
end

local SKILL_TIP = "Skill: the span from this skill to that one, and under it the recipes you can craft there, the best first (Settings > Learn: how many, and how long a span is). The box of a row puts its recipe on the route; several ticked craft an equal part each, the dimmed rows show what they would be alone. A span with no recipe that gives a point (on Profitable: none that earns gold) is listed too. A single number is a rank to train: past it crafts give no skill until you have it."
local RECIPE_TIP = "Recipe: what to craft, then the skill you can learn it at (a \"*\": estimated), where you learn it and what it costs (known: nothing; a recipe bought for an earlier stretch counts there). A trainer you have not opened yet has no price: its skill is estimated."
local CRAFTS_TIP = "Crafts: how many crafts the stretch takes on average, the sum of 1 / the chance of a point at each skill, an equal part of it where several recipes are ticked (a recipe's chance falls from yellow to gray). The Legacy perk Working Overtime raises the chance, an estimate."
local MATS_TIP = "Materials: what its crafts' materials cost, each at the cheapest of the AH, a vendor and crafting it, as on Craft."
local BACK_TIP = "Comes back: what the products bring. One that really sells on the AH counts at its price there after the cut: a stacking product from 30 bought a day, gear from 8, at most half a day's buyers per recipe. The rest goes to a vendor, or is disenchanted where one of your characters can and that gives more (an estimate). With the filter Sell products to vendors only, everything goes to a vendor."
local RESULT_TIP = "Result: comes back - materials - the recipe's price; of a rank to train what it costs. Green earns, red costs."
local TIME_TIP = "Time: the crafts' casting time (plus half a second each), and 3 minutes for each recipe to learn from a trainer or vendor, without buying materials. ~: an estimate, the recipe's casting time is not known, so the usual one of the profession counts."

-- Where a row stands on the route: a rank right before the stretch that starts at its cap
local function Place(row) return row.stretch.from - (row.stretch.rank and 0.5 or 0) end

FM.LEVEL_COLUMNS = {
    { title = "Skill", tip = SKILL_TIP, width = 114, align = "LEFT",
        text = function(r)
            if r.stretch.rank then return tostring(r.stretch.from) end
            if r.more then return "" end -- a further recipe of the span above
            return string_format("%d - %d", r.stretch.from, r.stretch.to)
        end,
        sort = Place, asc = true },
    { title = "Recipe", tip = RECIPE_TIP, width = 300, align = "LEFT", fill = true, text = RecipeCell,
        sort = function(r) return r.key and Name(r.key) or "" end },
    { title = "Crafts", tip = CRAFTS_TIP, width = 70, text = function(r) return r.stretch.gap and "" or Count(r.stretch.crafts) end,
        sort = function(r) return r.stretch.crafts end },
    { title = "Materials", tip = MATS_TIP, width = 100, text = function(r) return r.stretch.gap and "" or Money(r.stretch.materials) end,
        sort = function(r) return r.stretch.materials end },
    { title = "Comes back", tip = BACK_TIP, width = 165, text = BackCell, sort = function(r) return r.stretch.back end },
    { title = "Result", tip = RESULT_TIP, width = 100, text = function(r) return r.stretch.gap and not r.stretch.result and "" or Result(r.stretch.result) end,
        sort = function(r) return r.stretch.result end },
    { title = "Time", tip = TIME_TIP, width = 70,
        text = function(r) return r.stretch.gap and "" or TimeText(r.stretch) end,
        sort = function(r) return r.stretch.seconds end },
}

---------------------------------------------------------------- the rows

-- How many recipes the filters left out that would give a point somewhere on a stretch
local function LeftOut(route, st)
    local n = 0
    for _, left in ipairs(route.left or {}) do
        if left.lo < st.to and left.gray > st.from then n = n + 1 end
    end
    return n
end

-- The rows of the route shown, one per option of each span (FRV-1339), its search (a recipe's name: the whole span; a
-- span without a recipe and a rank only without one) and its sort (the spans by what is ticked on them) applied;
-- lookup: unsorted, without the search (a sticky window's row, FRV-80). A rank's row (FRV-1307) is a stretch without a
-- recipe of no length, with the rank
function FM.LevelUpTabRows(needle, levels, columns, lookup)
    local route, p, _, mode = Route()
    local out = {}
    if not route then return out end
    local function AddRank(rank)
        if needle and not lookup then return end
        out[#out + 1] = { stretch = { from = rank.at, to = rank.at, gap = true, rank = rank,
            result = not rank.stop and rank.cost and -rank.cost or nil }, levelUp = true, mode = mode, prof = p.name,
            iconTexture = FM.ProfessionIcon and FM.ProfessionIcon(p.name), skill = p.skill or 0, level = route.level, who = p.current and "you are" or tostring(p.char) .. " is" }
    end
    local ranks, next = route.ranks or {}, 1
    FM.LevelOptions(route, FM.LevelUpOptions(), mode)
    -- a span's rows stay together: groups = { { its rows, head = the row it is sorted by (what is ticked on it) }, ... }
    local groups = {}
    for _, span in ipairs(route.stretches) do
        while ranks[next] and ranks[next].at <= span.from do
            AddRank(ranks[next])
            next = next + 1
        end
        local group = { head = { stretch = span, key = FM.LevelShares(span)[1] and FM.LevelShares(span)[1].key } }
        local keep = not needle or lookup
        for i, option in ipairs(span.options or { { st = span } }) do
            local st = option.st
            group[i] = { key = st.key, stretch = st, levelUp = true, mode = mode, src = st.cand and st.cand.row or nil,
                crafts = st.crafts, makes = st.cand and st.cand.craft and (st.cand.craft.makes or 1) or 1,
                leftOut = st.gap and LeftOut(route, st) or nil, ticked = option.ticked, more = i > 1 or nil, span = not span.gap and span or nil,
                route = route, of = p }
            keep = keep or st.key ~= nil and string_find(string_lower(Name(st.key)), needle, 1, true) ~= nil
        end
        if keep then groups[#groups + 1] = group end
    end
    for i = next, #ranks do AddRank(ranks[i]) end -- where the route ends
    for _, row in ipairs(out) do groups[#groups + 1] = { row, head = row } end -- (the ranks)
    if not lookup then
        for _, group in ipairs(groups) do
            for k, level in ipairs(levels or {}) do group["v" .. k] = columns[level.col].sort(group.head) end
        end
    end
    table_sort(groups, function(a, b)
        for k, level in ipairs(not lookup and levels or {}) do
            local x, y = a["v" .. k], b["v" .. k]
            if x ~= nil or y ~= nil then
                if x == nil then return false end
                if y == nil then return true end
                if type(x) ~= type(y) then x, y = tostring(x), tostring(y) end
                if x ~= y then
                    if level.desc then return x > y end
                    return x < y
                end
            end
        end
        return Place(a.head) < Place(b.head)
    end)
    local rows = {}
    for _, group in ipairs(groups) do
        for _, row in ipairs(group) do rows[#rows + 1] = row end
    end
    return rows
end

-- One sticky window per stretch: its recipe and where it starts
function FM.LevelUpRowId(row)
    return "levelup:" .. tostring(row.key or row.stretch.rank and "rank" or "gap") .. ":" .. tostring(row.stretch.from)
end

-- What "Add item to Picks..." asks for: the items the stretch's crafts make; nil when none is left for it (more recipes
-- ticked than crafts)
function FM.LevelUpAmount(row)
    if type(row) ~= "table" or type(row.crafts) ~= "number" or row.crafts <= 0 then return nil end
    return math_max(1, math_ceil(row.crafts - 1e-6)) * (row.makes or 1)
end

-- Whose recipe a stretch's is (the character the route is for) and what it is added as, "craft" or "learn": its row can be
-- another character's, who knows the recipe already (FRV-1305). nil without a stretch's recipe
function FM.LevelUpCrafter(row)
    local craft = type(row) == "table" and type(row.stretch) == "table" and row.stretch.craft
    if type(craft) ~= "table" then return nil end
    return craft.char or FM.PlayerName(), craft.learned and "craft" or "learn"
end

---------------------------------------------------------------- the texts

-- Why there is no profession to level (FRV-1260): its recipes were never read (their windows not opened on that character
-- yet), or the character chosen has none
local function NoProfText()
    local char = FM.TableChar()
    local all = char == FM.CHAR_ALL
    local name = tostring(char)
    for _, c in ipairs(all and {} or FM.CharacterChoices()) do
        if c.key == char then name = FM.CharacterLabel(c) end
    end
    local windows = {}
    for i, u in ipairs(FM.ProfessionsUnread(FM.sources or FM.Sources(), char)) do
        windows[i] = all and u.prof .. " on " .. FM.CharacterLabel({ name = u.char, class = u.class }) or u.prof
    end
    if windows[1] then
        if all then return "Recipes not read yet: open each profession's window once, " .. table_concat(windows, ", ") .. "." end
        return string_format("Recipes of %s not read yet: open the profession's window once on that character (%s).", name,
            table_concat(windows, ", "))
    end
    -- the logged-in character: ForeverArtisan has nothing of it yet, or none of its profession modules is loaded
    local missing = (all or char == FM.PlayerName()) and FM.RecipesMissing and FM.RecipesMissing()
    if missing and missing ~= "none" then return FM.RECIPES_MISSING_TEXT[missing] end
    if all then return "None of your characters has a crafting profession yet." end
    return name .. " has no crafting profession yet."
end

-- "Working Overtime 3/5" when the character has it
local function PerkText(route)
    local rank = route and route.rank or 0
    if rank and rank > 0 then return string_format("Working Overtime %d/5", rank) end
    return nil
end

-- The line above the header: "Blacksmithing 1 - 300 (Cheapest): materials 12g, comes back 4g, recipes 2g, result -10g,
-- time 1.2 h" ("ranks 5g" after the recipes while there are some to train), on Profitable the points no profitable recipe covers too; short: without the three sums behind
-- the result (a line too long for the window); while it is worked out, what it waits for; without a profession nothing
-- (the list says why)
function FM.LevelUpSummary(short)
    local route, p, why, mode = Route()
    if not p then return "" end
    local who = p.name
    if not p.current then who = who .. " of " .. FM.CharacterLabel({ name = p.char, class = p.class }) end
    if not route then return GREY .. who .. (why == "stopped" and ": the route is not computed yet|r" or ": working out the route...|r") end
    local t = route.total
    local ranks = route.ranks or {}
    local last = ranks[#ranks]
    if not route.stretches[1] then
        if last and last.stop then return who .. ": " .. RankLow(last, p.current and "you are" or tostring(p.char) .. " is", route.level) .. "." end
        return string_format("%s: your skill %d is at Target skill %d already.", who, p.skill or 0, route.to)
    end
    local text = string_format("%s %d - %d (%s):  ", who, route.from, route.to, FM.LEVEL_MODES_UI.name[mode])
    if not short then
        text = text .. string_format("materials %s  ·  comes back %s  ·  recipes %s  ·  ", Money(t.materials), Money(t.back),
            Money(t.recipes))
        if route.training and route.training > 0 then text = text .. "ranks " .. Money(route.training) .. "  ·  " end
    end
    text = text .. string_format("result %s  ·  time %s", Result(t.result - (route.training or 0)), TimeText(t))
    if mode == "profitable" and t.gaps > 0 then
        text = text .. string_format("  ·  %d point%s without a profitable recipe", t.gaps, t.gaps == 1 and "" or "s")
    end
    if route.vendorOnly then text = text .. GREY .. "  ·  vendor only|r" end
    return text
end

-- Why the list is empty (nil while it has rows); search: the search box's text
function FM.LevelUpEmptyText(search)
    local route, p, why = Route()
    if not p then return NoProfText() end
    if not route then return why == "busy" and "Working out the route..." or why == "stopped" and FM.NOT_COMPUTED or nil end
    if not route.stretches[1] and not (route.ranks and route.ranks[1]) then
        return string_format("Your %s is %d, at Target skill %d already: raise Target skill.", p.name, p.skill or 0, route.to)
    end
    if search and search ~= "" then return string_format("No recipe of the route matches \"%s\".", search) end
    return nil
end

-- What the footer counts: "1-18 of 20 rows  ·  6 spans, 18 options"; with one option per span "1-12 of 12 stretches", with
-- a rank to train among the rows "stretches and ranks"
function FM.LevelUpFooterNoun(count)
    local route = Route()
    if route and FM.LevelUpOptions() > 1 then
        local spans, options = 0, 0
        for _, span in ipairs(route.stretches) do
            if not span.gap then spans, options = spans + 1, options + #(span.options or { span }) end
        end
        return string_format(" row%s  ·  %d span%s, %d option%s", count == 1 and "" or "s", spans, spans == 1 and "" or "s",
            options, options == 1 and "" or "s")
    end
    if route and route.ranks and route.ranks[1] then return " stretches and ranks" end
    return count == 1 and " stretch" or " stretches"
end

-- The footer's note after that: Working Overtime's estimate, the route's recipes whose price is not known yet, how many
-- recipes the filters left out
function FM.LevelUpFooterNote()
    local route = Route()
    local text = ""
    local perk = PerkText(route)
    if perk then text = text .. "  ·  chance with " .. perk .. " (estimate)" end
    local unknown = 0
    for _, span in ipairs(route and route.stretches or {}) do
        for _, st in ipairs(FM.LevelShares(span)) do
            if st.learnUnknown then unknown = unknown + 1 end
        end
    end
    if unknown > 0 then
        text = text .. string_format("  ·  %d recipe%s from trainers not opened yet, not priced", unknown, unknown == 1 and "" or "s")
    end
    local left = route and route.left and #route.left or 0
    if left > 0 then text = text .. string_format("  ·  %d recipe%s left out by filters", left, left == 1 and "" or "s") end
    -- a recipe you ticked that is no candidate now (FRV-1339)
    local lost = route and route.lost and route.lost[1]
    if lost then
        text = text .. ORANGE .. string_format("  ·  your choice %s (%d - %d)%s is not possible now", lost.key and Name(lost.key) or "",
            lost.from, lost.to, route.lost[2] and " and " .. #route.lost - 1 .. " more" or "") .. "|r"
    end
    return text
end

-- A rank's tooltip (FRV-1307): what it asks for, where it is, what it costs, and until when it can wait
function FM.LevelUpRankLines(tip, row, Line, Note)
    local rank = row.stretch.rank
    tip:AddLine(WHITE .. "Train " .. rank.title .. "|r")
    Line("From", string_format("%s %d", row.prof, rank.skill) .. (rank.level and string_format(" and level %d", rank.level) or ""))
    local where, cost, why, maybe = RankWhere(row)
    Line("Where", where)
    if why then Note(why) end
    if maybe then Note(maybe) end
    if cost then
        Line("Cost", Money(cost) .. (rank.usual and GREY .. "  the usual price|r" or ""))
    elseif rank.kind == "quest" then
        Note("What the quest asks for is not counted.")
    end
    if rank.low then tip:AddLine(RED .. RankLow(rank, row.who, row.level) .. "|r", 1, 1, 1, true) end
    if rank.stop then
        Note("The route ends here. The filter Learn over character level shows it up to Target skill.")
    else
        Note((rank.skill < rank.at and "You can do it on the way: until" or "Until")
            .. string_format(" then crafts past %d give no skill.", rank.at))
    end
end

-- "215   (you have 205)" behind the profession's name: the skill the recipe is learned at, red until the character has it
local function NeedText(craft, need, est)
    local who = FM.CraftOtherChar and FM.CraftOtherChar(craft)
    local skill = tonumber(craft.skillNow)
    return (skill and skill >= need and WHITE or RED) .. string_format("%s %d|r", craft.profName or craft.prof or "skill", need)
        .. (est and GREY .. "*|r" or "") .. (skill and GREY .. string_format("   (%s %d)|r", who and who .. " has" or "you have", skill) or "")
end

-- "orange 215, yellow 230, green 245, gray 260", each in its color; nil when none is known
local function ColorsText(craft, need)
    local bits = {}
    for i, point in ipairs(FM.SkillUpPoints(craft, need)) do
        bits[i] = FM.SKILL_UP_COLORS[point[1]] .. string_format("%s %d|r", string_lower(FM.SKILL_UP_NAMES[point[1]]), point[2])
    end
    return bits[1] and table_concat(bits, ", ") or nil
end

-- The row tooltip: the skill the recipe needs, its colors, the stretch with the chance at its start and end (FRV-1340), what
-- one craft takes with each material's source, where the products go, the numbers of the stretch
function FM.LevelUpTooltipLines(tip, row)
    local st = row.stretch
    local function Header(text)
        tip:AddLine(" ")
        tip:AddLine(HEAD .. text .. "|r")
    end
    local function Line(label, value)
        tip:AddLine(LABEL .. label .. ":|r  " .. (value or ""), 1, 1, 1, true)
    end
    local function Note(text)
        tip:AddLine(GREY .. text .. "|r", 1, 1, 1, true)
    end
    if st.rank then return FM.LevelUpRankLines(tip, row, Line, Note) end
    if st.gap then
        tip:AddLine(string_format("Skill %d - %d", st.from, st.to))
        if row.leftOut > 0 then
            Note(string_format("Your filters leave out %d recipe%s that would give points here (the Filters button).", row.leftOut,
                row.leftOut == 1 and "" or "s"))
        end
        if row.mode == "profitable" then
            Note("No recipe you know or can learn earns gold here after its price in a run that fits the route. One that does may have all its AH buyers used up by other stretches, or get fewer crafts here than Min. crafts per item (Settings > Learn). Cheapest shows what loses the least here.")
            return
        end
        Note("No recipe you know or can learn gives a skill point here: a recipe from a trainer you have not opened yet, a pattern not on the AH or a quest may. Recipes with a cooldown (transmutes, Mooncloth) are never on a route.")
        return
    end
    local T = FM.TableUI
    local c = st.cand
    tip:AddLine((T and T.IconText and T.IconText(row.key) or "") .. (T and T.QualityColor and T.QualityColor(row.key) or WHITE)
        .. Name(row.key) .. "|r")
    local need, est = LearnSkill(st)
    if need then Line("Needs", NeedText(c.craft, need, est)) else tip:AddLine("Known", 1, 1, 1) end
    local colors = ColorsText(c.craft, need)
    if colors then Line("Colors", colors) end
    Line("This stretch", string_format("%d - %d, %s craft%s on average", st.from, st.to, Count(st.crafts), Count(st.crafts) == "1" and "" or "s"))
    if row.ticked == false then
        Note("Not ticked: what it would be alone on this span.")
    elseif row.span and row.span.shares then
        Note(string_format("An equal part of the span: %d recipes are ticked.", #row.span.shares))
    end
    Line("Chance", string_format("%d%% at %d, %d%% at %d", math_floor(st.chanceFrom * 100 + 0.5), st.from,
        math_floor(st.chanceTo * 100 + 0.5), st.to - 1))
    local route = Route()
    local perk = PerkText(route)
    if perk then
        Note(string_format("Your %s adds %d points to each chance, counted in: an estimate, not seen in game yet.", perk,
            math_floor(route.bonus * 100 + 0.5)))
    end
    if need then Line("Learn", LearnText(st)) end
    -- why that trainer or vendor (FRV-1321)
    local way = not c.craft.learned and c.way and c.way.route
    local why, maybe = way and FM.LearnNearText(c.craft, way), way and FM.LearnMaybe(c.craft, way)
    if why then Note(why) end
    if maybe then Note(maybe) end
    Header("One craft")
    local src = row.src or {}
    local labels = { vendor = "vendor", ah = "AH", last = "last seen", craft = "crafted" }
    for _, m in ipairs(type(src.parts) == "table" and src.parts or {}) do
        local how = m.atVendor and "AH and vendor" or labels[m.src] or tostring(m.src or "?")
        Line(Name(m.key), string_format("%s x %s", FM.FormatCount(m.n or 0), Money(m.unit)) .. GREY .. "  " .. how .. "|r")
    end
    Line("Materials", Money(c.cost))
    -- its crafting stations (FRV-740, trade/Stations.lua)
    for _, l in ipairs(FM.CraftStationTexts and FM.CraftStationTexts(c.craft) or {}) do Line("Station", (l[2] or WHITE) .. l[1] .. "|r") end
    Header("The products")
    local units = (st.crafts or 0) * (c.makes or 1)
    local sold = st.sold or 0
    if sold > 0 then
        Line("AH", string_format("%s at %s after the cut", Count(sold), Money(c.ahNet))
            .. GREY .. string_format("  at most half of %s bought a day|r", Count(c.buyersDay)))
    end
    if st.disenchant and st.vendorUnits and st.vendorUnits > 0.0001 then
        Line("Disenchant", string_format("%s at ~%s", Count(st.vendorUnits), Money(st.disenchant))
            .. GREY .. string_format("  a vendor pays %s|r", c.vendorKnown and Money(c.vendor) .. GREY or "?"))
    elseif st.vendorUnits and st.vendorUnits > 0.0001 then
        Line("Vendor", string_format("%s at %s", Count(st.vendorUnits), c.vendorKnown and Money(c.vendor) or (GREY .. "not known|r")))
    end
    if type(c.buyersDay) == "number" and not c.ahNet and not FM.LevelUpVendorOnly() then
        Note(string_format("The AH would pay more than a vendor, but only %s are bought there a day: too few to count on.", Count(c.buyersDay)))
    end
    if units <= 0 then Note("Nothing to sell.") end
    if FM.LevelUpVendorOnly() then Note("Products go to vendors only (your filter): nothing goes to the AH.") end
    Header("This stretch")
    Line("Materials", Money(st.materials))
    Line("Comes back", Money(st.back))
    Line("Recipe", st.learnUnknown and (GREY .. "not known yet|r") or Money(st.recipe))
    Line("Result", Result(st.result))
    Line("Time", TimeText(st) .. (st.secondsEst and GREY .. "  its casting time is not known: the usual one of the profession|r" or ""))
    if st.trip then Note(string_format("%s of it to learn the recipe, an estimate.", Duration(st.trip))) end
end

---------------------------------------------------------------- the filter row

-- A tooltip on a control (shown while Shift is held with the window's setting, FM.TableTipHook / FM.TableTip)
local function Tip(frame, title, text, hook)
    local show = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title)
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end
    if hook then FM.TableTipHook(frame, show, "shift") else FM.TableTip(frame, show, "shift") end
end

local TARGET_TIP = FM.RowChoice({ tabs = { "levelup" }, label = "Target skill", tip = "The skill the route ends at: 1 to 300, the profession's cap by default. Enter or click elsewhere to apply, Esc keeps the saved value." }).tip -- (FRV-1354)

-- The mode dropdown left of the profession's (FRV-629): the four modes, each with its tooltip; as wide as the longest
local function ModeDropdown(f)
    local UI = FM.LEVEL_MODES_UI
    local dd = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    dd:SetWidth(100)
    local names = {}
    for _, mode in ipairs(FM.LEVEL_MODES or {}) do names[#names + 1] = UI.name[mode] end
    local T = FM.TableUI
    if T and T.FitDropdown then T.FitDropdown(dd, names, 90) end
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(mode) return FM.LevelUpMode() == mode end
            local function SetSelected(mode) FM.SetLevelUpMode(mode) end
            for _, mode in ipairs(FM.LEVEL_MODES or {}) do
                local radio = root:CreateRadio(UI.name[mode], IsSelected, SetSelected, mode)
                if radio and radio.SetTooltip then
                    radio:SetTooltip(function(tooltip)
                        tooltip:AddLine(UI.name[mode])
                        tooltip:AddLine(UI.line[mode], 1, 1, 1, true)
                    end)
                end
            end
        end)
        if dd.SetSelectionText then dd:SetSelectionText(function() return UI.name[FM.LevelUpMode()] end) end
    end
    FM.TableTipHook(dd, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Route")
        GameTooltip:AddLine(UI.tip, 1, 1, 1, true)
        for _, mode in ipairs(FM.LEVEL_MODES or {}) do
            GameTooltip:AddLine(HEAD .. UI.name[mode] .. ":|r " .. UI.line[mode], 1, 1, 1, true)
        end
        GameTooltip:AddLine(FM.FILTER_OWN, 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end, "shift") -- a dropdown
    dd:Hide()
    return dd
end

-- Learn's list dropdown, the mode dropdown and Target skill (ui/table/Frame.lua CreateTable calls it once)
local LIST = FM.RowChoice({ tabs = { "learn", "levelup" }, label = "List",
    tip = "What Learn lists: Recipes, every recipe you can learn, or Level up, a route of recipes to a skill. Each keeps its own search text and sort." })
function FM.LevelUpCreate(f)
    local dd = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    dd:SetWidth(110)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(list) return FM.TableLearnList() == list end
            local function SetSelected(list)
                if FM.SetTableLearnList(list) and FM.TableLearnListChanged then FM.TableLearnListChanged() end
            end
            for _, list in ipairs(LISTS) do
                local radio = root:CreateRadio(ListLabel(list), IsSelected, SetSelected, list)
                if radio and radio.SetTooltip then
                    radio:SetTooltip(function(tooltip)
                        tooltip:AddLine(LIST_TIP[list][1])
                        tooltip:AddLine(LIST_TIP[list][2], 1, 1, 1, true)
                    end)
                end
            end
        end)
        dd:SetSelectionText(function() return ListLabel(FM.TableLearnList()) end)
    end
    Tip(dd, LIST.label, LIST.tip, true)
    dd:Hide()
    f.learnList = dd
    f.levelMode = ModeDropdown(f)
    local w = {}
    w.label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.label:SetText("Target skill")
    w.target = FM.NumberBox(f, 3)
    w.target:HookScript("OnEditFocusLost", function(self)
        if self.restore then
            self.restore = nil
        else
            local n = tonumber(self:GetText() or "")
            local s = FM.GetSettings()
            local value = n and math_max(1, math_min(FM.PROFESSION_MAX_SKILL, math_floor(n))) or nil
            if value == FM.PROFESSION_MAX_SKILL then value = nil end
            if value ~= s.levelUpTarget then
                s.levelUpTarget = value
                if FM.TableFiltersChanged then FM.TableFiltersChanged("levelup") end
            end
        end
        self:SetText(tostring(FM.LevelUpTarget()))
    end)
    w.target:SetScript("OnEscapePressed", function(self)
        self.restore = true
        self:ClearFocus()
    end)
    Tip(w.target, "Target skill", TARGET_TIP, true)
    f.levelUp = w
    FM.LevelUpShow(f, nil)
    return dd
end

-- Shown with the tab: the list dropdown on Learn and on Level up, the mode and Target skill on Level up, with the saved
-- values (not in a box you type in)
function FM.LevelUpShow(f, tab)
    local w = f and f.levelUp
    if not w then return end
    local learn = tab ~= nil and (tab.learn or tab.levelUp) and true or false
    local level = tab ~= nil and tab.levelUp and true or false
    f.learnList:SetShown(learn)
    if learn then FM.MenuFollow(f.learnList) end
    f.levelMode:SetShown(level)
    if level then FM.MenuFollow(f.levelMode) end -- the mode's name
    w.label:SetShown(level)
    w.target:SetShown(level)
    if not level then return end
    if not w.target:HasFocus() then w.target:SetText(tostring(FM.LevelUpTarget())) end
end

-- Target skill right of the Filters button (ui/table/FilterRow.lua LayoutFilters, which places that right of the list
-- dropdown and the mode with the other dropdowns at the right end); returns its box while it shows
function FM.LevelUpLayout(f)
    local w = f and f.levelUp
    if not w then return nil end
    w.label:ClearAllPoints()
    w.label:SetPoint("LEFT", f.filtersButton or f.learnList, "RIGHT", 14, 0)
    w.target:ClearAllPoints()
    w.target:SetPoint("LEFT", w.label, "RIGHT", 10, 0)
    return w.target:IsShown() and w.target or nil
end
