local _, FM = ...

-- Picks' budget row and plan summary with their tooltips, a pick's steps line and its Amount (FRV-154, FRV-626)
local T = FM.TableUI

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local string_format = string.format

local GREY, RED, ORANGE, Money, P1g, Name = T.GREY, T.RED, T.ORANGE, T.Money, T.P1g, T.Name
local BLUE, GREEN = FM.COLOR.BLUE, FM.COLOR.GREEN
local Settings = T.Settings

-- The plan's budget (FRV-95): "75% of your gold = 12g 40s", "20g (set manually)", "16g 53s (20g set manually, capped
-- at your gold)"; short (the summary line): "16g 53s (capped at your gold)" (at 90% of it until 1.75, FRV-250). Both checked (FRV-126):
-- "12g 40s: 75% of your gold = 12g 40s and 20g set manually, the smaller one"; short "12g 40s (75% and 20g, the smaller)"
local function BudgetText(funds, short)
    if funds.mode == "both" then
        local larger = funds.logic == "either"
        local join, which = larger and "or" or "and", larger and "larger" or "smaller"
        if short then
            return string_format("%s (%d%% %s %s, the %s)", Money(funds.budget), funds.pct or 0, join, Money(funds.amount), which)
        end
        return string_format("%s: %d%% of your gold = %s %s %s set manually%s, the %s one", Money(funds.budget), funds.pct or 0,
            Money(funds.pctBudget), join, Money(funds.amount),
            (funds.manualBudget or 0) < (funds.amount or 0) and (" (capped at " .. Money(funds.manualBudget) .. ")") or "", which)
    end
    if funds.mode == "manual" then
        if funds.capped then
            if short then return Money(funds.budget) .. " (capped at your gold)" end
            return Money(funds.budget) .. " (" .. Money(funds.amount) .. " set manually, capped at your gold)"
        end
        return Money(funds.budget) .. " (set manually)"
    end
    return string_format("%d%% of your gold = %s", funds.pct or 0, Money(funds.budget))
end

-- Whose gold the plan counts (FRV-36): "16g 53s", "412g (3 characters)"
local function GoldText(funds)
    local n = funds.chars and #funds.chars or 1
    return Money(funds.gold) .. ((funds.all and n > 1) and string_format(" (%d characters)", n) or "")
end

-- Why the plan has fewer picks than "Picks [Y]" (FRV-133, trade.pickShort from trade/picks/Kept.lua)
local SHORT_TEXT = { earn = "nothing else earns enough after these", budget = "the budget ends here",
    none = "no other candidate", diversity = "Crafting diversity is full",
    station = "the crafts left need a station you cannot place now" }
local SHORT_TIP = {
    -- FRV-364: the Picks filter Crafting diversity kept a good craft of a new item out (also a dynamic count's reason)
    diversity = "Crafting diversity (Picks filters) allows only so many different crafted items of yours on the AH at once, the plan's new crafts included. A good craft of an item you do not list yet stays out; its row under \"Also good, but out of scope\" says why. Crafts of items you already list, crafts whose materials you hold (they buy nothing), Stock, vendor resells and flips are not limited.",
    -- FRV-952: each good candidate left needs another station than the plan's, or any while the cooldown runs
    station = "Your camp features share a cooldown of 1 hour, so a plan needs at most one crafting station that a character has to place. A good craft that needs another one, or any while the cooldown runs, stays out; its row under \"Also good, but out of scope\" says why.",
    earn = "The plan is greedy: each next pick is judged after the picks before it took their materials (your stock, the cheaper AH units) and gold. Every good candidate left is no pick then; its row under \"Also good, but out of scope\" says why.",
    budget = "The plan's gold is used up, or every good candidate left needs more than the share it would get.",
    none = "No other candidate is a pick with these parameters.",
}

-- A dynamic count (FRV-268, trade.pickDynamic): why the plan has this many picks (trade.pickCountWhy from
-- FM.PicksCount, or FRV-133's codes when the plan itself found fewer than the count), the line's text and its tooltip;
-- the Picks input's tooltip while it is greyed
FM.PICKS_COUNT_UI = {
    text = { all = "every good candidate is in", gold = "they use the budget", small = "one more would add under 5%",
        spread = "spread, not all into one pick", most = "the most a plan has",
        time = "one more would cost more time than it earns" },
    tip = {
        all = "Every candidate that is a pick with these parameters is in the plan.",
        gold = "These picks take the plan's gold. One more pick would only take gold from them: the plan would not earn more.",
        small = "Gold is left, but the next candidate would add under 5% of the plan's expected profit: too small for a place. It is listed under \"Also good, but out of scope\".",
        spread = "One pick could take most of the budget. The gold is spread over up to 3 picks while the others earn about half as much per gold or more: no single item decides the plan.",
        most = "A plan has at most 12 picks.",
        -- the Picks formula's count (FRV-368)
        time = "One more pick would add less to the plan's profit than to its time. Optimized profit takes a pick that raises the profit by more than half of what it adds to the time (in percent), Maximize PPH one that raises it by more than all of it. Maximize PPG does not count time.",
    },
    slotsTip = { "The plan chooses the number of picks.", "To set it yourself, turn off \"Let the plan choose",
        "the number of picks\" in Settings > Picks." },
}
-- The line's and the tooltip's text for a reason code (nil: none to name)
function FM.PICKS_COUNT_UI.Text(why, n)
    if why == "gold" and n == 1 then return "it uses the budget" end
    return FM.PICKS_COUNT_UI.text[why] or SHORT_TEXT[why]
end
function FM.PICKS_COUNT_UI.Tip(why)
    return FM.PICKS_COUNT_UI.tip[why] or SHORT_TIP[why]
end
-- The Picks input's tooltip kind (FM.TableTip): "hover" while the count is dynamic (its three lines, no Shift: it is
-- greyed), else "shift" with its own tooltip
function FM.PICKS_COUNT_UI.Kind()
    return FM.PicksDynamic and FM.PicksDynamic() and "hover" or "shift"
end
FM.TablePicksTipKind = FM.PICKS_COUNT_UI.Kind -- for the tests
-- FRV-282: the picks of the plan before that this plan dropped (trade.pickLeft): how many, and why in one line for the
-- summary's tooltip: "1 pick left the plan: Scroll: Sthenic Lunate, its cheap listings are gone: ...", "3 picks left
-- the plan: <their reason>", or "each for its own reason" (the lines under it name them)
function FM.PICKS_COUNT_UI.Left(trade)
    local left = type(trade) == "table" and type(trade.pickLeft) == "table" and trade.pickLeft or nil
    if not (left and left[1]) then return 0, nil end
    local n, same = #left, left[1].why
    for _, e in ipairs(left) do
        if e.why ~= same then same = nil break end
    end
    local head = string_format("%d pick%s left the plan", n, n == 1 and "" or "s")
    if n == 1 then return n, string_format("%s: %s, %s", head, FM.GetName(left[1].key) or left[1].key, tostring(left[1].why)) end
    return n, head .. ": " .. (same or "each for its own reason")
end
-- The plan's picks that took the gold of its empty places (FRV-243, trade.pickWide.got): how many, for the line; second:
-- those that took the gold its picks left once every place was filled (FRV-751, trade.pickWide.more; of got too)
function FM.PICKS_COUNT_UI.Wide(trade)
    local wide = type(trade.pickWide) == "table" and trade.pickWide or {}
    local n, more = 0, 0
    for key in pairs(wide.got or {}) do
        if wide.more and wide.more[key] then more = more + 1 else n = n + 1 end
    end
    return n, more
end
-- The summary tooltip's line of such a pick: what it took, and the share (one pick's) that did not pay for it
function FM.PICKS_COUNT_UI.WideText(wide, key, share)
    local name, gold = FM.GetName(key) or key, wide.more and wide.more[key]
    if gold then
        return string_format("%s got %s of the gold the other picks leave: one pick's share (%s) did not pay for it.", name,
            Money(gold), Money(share))
    end
    return string_format("%s took the gold of the empty places: one pick's share (%s) did not pay for it.", name, Money(share))
end

-- A time in words (FRV-417): "40 minutes", "1 hour", "1 hour 10 minutes"
local function MinutesText(m)
    m = math_floor((tonumber(m) or 0) + 0.5)
    local h, rest = math_floor(m / 60), m % 60
    local hours = h > 0 and string_format("%d hour%s", h, h == 1 and "" or "s") or nil
    local minutes = (rest > 0 or not hours) and string_format("%d minute%s", rest, rest == 1 and "" or "s") or nil
    return hours and minutes and (hours .. " " .. minutes) or hours or minutes
end

-- The scans a sales rate can count so far (FM.ScanCover): "2 scans over 40 minutes", "1 scan so far", "no scan in the
-- last 3 days"
local function ScansText(n, cover)
    if n == 0 then return "no scan in the last 3 days" end
    local scans = string_format("%d scan%s", n, n == 1 and "" or "s")
    if cover <= 0 then return scans .. " so far" end
    return scans .. " over " .. MinutesText(cover)
end

-- Why a plan has no pick at all (FRV-417, FRV-402), the first reason that applies: "recipes" (no character's recipes
-- read, the pass has no learned craft and Exclude crafting is off: what Craft says; FRV-447: Picks plans every
-- character's crafts and flips, so an alt without professions gets the reasons below), "scans" (the scans do not cover the 2 hours a sales rate needs yet), "budget" (the plan's
-- gold buys no good candidate), "diversity" (Crafting diversity kept every good craft out), "station" (each needs a crafting
-- station you cannot place now, FRV-952), "earn" (each good candidate
-- is no pick after all, its row says why); else no reason to name. Returns { code, short = the summary line's "(...)",
-- text = the empty list's line, head and tip = the reason in the summary's tooltip }; the list's line points at the
-- summary only when its tooltip has more to say (a reason, picks that left the plan, candidates judged with the gold of
-- the empty places)
local EMPTY_LINE = "No pick fits these parameters now"
local EMPTY_HOVER = EMPTY_LINE .. ": hover the line above for why."
function FM.PICKS_COUNT_UI.Empty(trade)
    trade = type(trade) == "table" and trade or {}
    if (trade.pickPlan or 0) > 0 then return { text = EMPTY_HOVER } end -- picks the list does not show: the line names them
    -- recipes are an input of the plan only with Exclude crafting off, and any character's do (trade.crafts: the crafts
    -- of every character the pass read). Only a learned one counts (FRV-461): trade.crafts also holds the recipes that
    -- can be learned now (a trainer's, a vendor's or the AH's pattern), which a character with no recipe read has too
    local crafts = false
    for _, row in ipairs(type(trade.crafts) == "table" and trade.crafts or {}) do
        if type(row) == "table" and row.learned then
            crafts = true
            break
        end
    end
    local filters = FM.TableFilters and FM.TableFilters("picks")
    local noCraft = type(filters) == "table" and filters.noCraft
    local missing = not crafts and not noCraft and FM.RecipesMissing and FM.RecipesMissing()
    local text = missing and FM.RECIPES_MISSING_TEXT and FM.RECIPES_MISSING_TEXT[missing]
    if text then
        return { code = "recipes", short = "no recipes read", text = text, head = "No pick: no recipes read", tip = text }
    end
    local n, cover, need
    if FM.ScanCover then n, cover, need = FM.ScanCover() end
    if n and cover < need and not FM.pack then -- (the Market Data has the sales of its days, FRV-817)
        local scans = ScansText(n, cover)
        return { code = "scans", short = "too few scans yet",
            text = string_format("Too few scans yet: %s; sales rates need scans over about %s, each at most 8 hours after the one before. Picks fill in as more scans come in.",
                scans, MinutesText(need)),
            head = "No pick: too few scans yet",
            tip = string_format("Picks are planned from sales rates. An item's sales rate needs scans over about %s of the last 3 days, each at most 8 hours after the one before. Yours: %s.",
                MinutesText(need), scans) }
    end
    local short = trade.pickShort
    if short == "budget" then
        local funds = trade.pickFunds
        local budget = funds and string_format(" Budget: %s; your gold: %s.", BudgetText(funds), GoldText(funds)) or ""
        return { code = "budget", short = "the budget is too small",
            text = "The budget is too small for any pick." .. budget .. " Raise Invest in the row above, or come back with more gold.",
            head = "No pick: the budget is too small",
            tip = "Every good candidate needs more gold than the budget gives it. Raise Invest in the row above, or come back with more gold." }
    end
    if short == "diversity" or short == "station" then
        return { code = short, short = SHORT_TEXT[short],
            text = EMPTY_LINE .. ": " .. SHORT_TEXT[short] .. " (hover the line above for why).",
            head = "No pick: " .. SHORT_TEXT[short], tip = SHORT_TIP[short] }
    end
    if short == "earn" then
        return { code = "earn", text = EMPTY_HOVER, head = EMPTY_LINE,
            tip = "Every good candidate is no pick with these parameters: its row under \"Also good, but out of scope\" says why." }
    end
    -- no reason to name: the line's tooltip may still name picks that left the plan (FRV-282) or candidates judged with
    -- the gold of the empty places (FRV-243)
    local wide = type(trade.pickWide) == "table" and trade.pickWide or nil
    local more = FM.PICKS_COUNT_UI.Left(trade) > 0 or FM.PICKS_COUNT_UI.Wide(trade) > 0
        or (wide ~= nil and type(wide.no) == "table" and next(wide.no) ~= nil)
    return { text = more and EMPTY_HOVER or (EMPTY_LINE .. ".") }
end
-- The Picks input as the setting wants it: greyed with the plan's number of picks (empty without a plan) while the
-- count is dynamic, its cover over it carrying the tooltip (a disabled edit box may get no OnEnter); else yours
function FM.PICKS_COUNT_UI.Refresh(frame, s)
    local box, cover = frame.slots, frame.slotsCover
    if FM.PicksDynamic and FM.PicksDynamic() then
        if box:HasFocus() then box:ClearFocus() end
        local trade = FM.trade
        box:SetText(trade and trade.picks and tostring(trade.pickPlan or 0) or "")
        box:SetEnabled(false)
        box:SetAlpha(0.45)
        if cover then cover:Show() end
    else
        box:SetEnabled(true)
        box:SetAlpha(1)
        if cover then cover:Hide() end
        if not box:HasFocus() then box:SetText(tostring(s.tableInvestPicks or 3)) end
    end
end

-- Picks, above the header: "Gold: 16g 53s  ·  Budget: 75% of your gold = 12g 40s  ·  Profit: 10%:   3 of 5 picks
-- (nothing else earns enough after these)  ·  needs 9g 80s  ·  expected +1g 64s" (a plan made before 1.35 has no
-- budget: "Plan for your 10g 22s"; one before FRV-126 no Profit; a plan that fills its slots: "5 picks"). The line
-- has the window's width to itself (FRV-221); when a plan was made is in its tooltip, no longer in the line.
-- short = for a line that is still too long: the budget as "Budget: 12g 40s (75%)"
-- A change that waits comes first, in grey: "settings changed: Refresh to plan again" (FRV-646)
local MadeRoom
local function PickSummary(short)
    local trade = FM.trade
    if not (trade and trade.picks and trade.pickGold) then return "" end
    local waits = FM.PlanWaits and FM.PlanWaits()
    waits = waits and (GREY .. (FM.CancelText(nil, waits) or waits .. ": Refresh to plan again."):gsub("%.$", "") .. "|r") or ""
    local n = trade.pickPlan or 0
    local sep = GREY .. "  ·  |r"
    local funds = trade.pickFunds
    local profit = (trade.pickProfit and FM.PicksProfitText) and (sep .. "Profit: " .. FM.PicksProfitText(trade.pickProfit, nil, "pick")) or ""
    -- your own picks together can need more than the budget (FRV-188, your choice): said in orange right after it, where
    -- a line too long for the window does not cut it off
    local over = FM.PlanOverBudget(trade) and (ORANGE .. " over budget|r") or ""
    local budget = funds and ((short and funds.mode ~= "manual" and funds.mode ~= "both")
        and string_format("%s (%d%%)", Money(funds.budget), funds.pct or 0) or BudgetText(funds, true))
    local text = (waits ~= "" and (waits .. sep) or "") .. (funds and ("Gold: " .. GoldText(funds) .. sep .. "Budget: " .. budget .. over)
        or ("Plan for your " .. Money(trade.pickGold) .. over)) .. profit .. ":   "
    -- FRV-282: picks the plan before had and this one dropped, never silently (why: the tooltip)
    local nLeft = FM.PICKS_COUNT_UI.Left(trade)
    local leftText = nLeft > 0 and (sep .. ORANGE .. string_format("%d left the plan", nLeft) .. "|r") or ""
    if n == 0 then
        -- why, when a reason applies (FRV-417, FRV-402): "no pick fits these parameters now (too few scans yet)"
        local why = FM.PICKS_COUNT_UI.Empty(trade).short
        return text .. GREY .. "no pick fits these parameters now" .. (why and (" (" .. why .. ")") or "") .. "|r" .. leftText
    end
    local count = string_format("%d pick%s", n, n == 1 and "" or "s")
    -- FRV-243: picks that took the gold of the empty places, FRV-751: those that took what the others leave, named in
    -- the tooltip
    local wide, more = FM.PICKS_COUNT_UI.Wide(trade)
    wide = (wide > 0 and string_format("; %d with the empty places' gold", wide) or "")
        .. (more > 0 and string_format("; %d more with the gold left", more) or "")
    if trade.pickDynamic then
        -- a dynamic count (FRV-268): "N picks (why)", never "n of Y"
        local why = FM.PICKS_COUNT_UI.Text(trade.pickCountWhy, n)
        if why then count = count .. GREY .. " (" .. why .. wide .. ")|r" end
    elseif trade.pickShort and trade.pickSlots and n < trade.pickSlots then
        count = string_format("%d of %d picks", n, trade.pickSlots) .. GREY .. " (" .. (SHORT_TEXT[trade.pickShort] or trade.pickShort) .. wide .. ")|r"
    end
    local out = MadeRoom(trade) -- picks out of the plan since it was made say more than why it had that many (FRV-1146)
    if out > 0 then count = string_format("%d pick%s", n, n == 1 and "" or "s") .. GREY .. string_format(" (%d made room for yours)", out) .. "|r" end
    return text .. count .. sep .. "needs " .. Money(trade.pickNeed) .. sep .. "expected " .. P1g(trade.pickExpected) .. leftText
end
FM.TablePickSummary = PickSummary -- for the tests

-- The minimum profit in a tooltip (FRV-126, FRV-635): "Minimum profit: at least 10% per item or 1g per pick, the lower one"
local function ProfitTooltip(rule)
    if not (rule and FM.PicksProfitText) then return end
    GameTooltip:AddDoubleLine("Minimum profit", FM.PicksProfitText(rule, nil, "line"), 1, 0.82, 0, 1, 1, 1)
end

-- The Invest pair's values snapped to the most (FRV-250): a % typed above 100 (999 with Allow picks budget over current
-- gold) is the most, an amount typed above your gold is your gold; each shows in orange until the next change of its
-- box, an amount also while it is above your gold now (the plan caps it)
FM.TABLE_SNAP_LINE = "At most 100% of your gold: tick 'Allow a budget over your gold' on the settings' Picks tab (" .. FM.SLASH_COMMAND .. " options) for more."

-- The most an amount set by hand may be: your gold as the plan counts it, nil with Allow a budget over your gold
function FM.TableBudgetGold()
    if not FM.PicksGold or Settings().tablePicksOverGold == true then return nil end
    return math_floor(tonumber((FM.PicksGold(FM.TableFilters("picks").allGold))) or 0)
end

-- Whether a pair's % ("pct") or amount ("amount") shows snapped
function FM.TableBudgetSnapped(w, which)
    if not (w and w.snaps) then return false end
    local s = Settings()
    if which == "pct" then
        return w.pctSnapped ~= nil and tonumber(s[w.pctKey]) == w.pctSnapped and FM.PicksPctMax and FM.PicksPctMax() == w.pctSnapped
    end
    local amount = tonumber(s[w.amountKey]) or 0
    if w.amountSnapped ~= nil and amount == w.amountSnapped and s.tablePicksOverGold ~= true then return true end
    local gold = FM.TableBudgetGold()
    return gold ~= nil and s.tableInvestManual == true and amount > gold
end

-- A budget box's text color: orange while snapped (the AddOns' warning color, ORANGE), else white
function FM.TableBudgetColor(w, which)
    if FM.TableBudgetSnapped(w, which) then return 1, 0.6, 0.2 end
    return 1, 1, 1
end

-- The budget in a tooltip (the summary line and the budget row): which budget, whose gold, each character's with
-- the age of its reading (FRV-36, FRV-95). funds: the plan's (nil: what a plan would use now)
local function BudgetTooltip(funds, title)
    if not funds and FM.PicksGold and FM.PicksBudget then
        local gold, chars = FM.PicksGold(FM.TableFilters("picks").allGold)
        funds = FM.PicksBudget(gold, Settings())
        funds.chars, funds.all = chars, FM.TableFilters("picks").allGold and true or false
    end
    if title then GameTooltip:AddLine(title) end
    if not funds then return end
    GameTooltip:AddDoubleLine("Budget", BudgetText(funds), 1, 0.82, 0, 1, 1, 1)
    if funds.mode == "both" then
        -- both boxes checked (FRV-126): the settings' Invest logic (tableInvestLogic) combined them
        GameTooltip:AddLine(funds.logic == "either" and "Both checked, the larger budget (settings, Picks tab): the plan stays within one of the two."
            or "Both checked, the smaller budget (settings, Picks tab): the plan stays within both.", 0.6, 0.6, 0.6, true)
    end
    if funds.capped then
        GameTooltip:AddLine("The amount set is more than your gold: the plan uses your gold. Allow a budget over your gold (settings, Picks tab) lifts the cap.", 1, 0.6, 0.2, true)
    elseif funds.over and funds.budget > funds.cap then
        GameTooltip:AddLine("Allow a budget over your gold is on: the plan is sized as if you had this gold.", 1, 0.6, 0.2, true)
    end
    GameTooltip:AddDoubleLine(funds.all and "Gold of all characters" or "Your gold", Money(funds.gold), 1, 0.82, 0, 1, 1, 1)
    if funds.all then
        for _, c in ipairs(funds.chars or {}) do
            local when = c.current and "now" or (FM.ReadingAge and FM.ReadingAge(c.t) or "?")
            local name = FM.CharacterLabel and FM.CharacterLabel(c) or c.name or c.key
            GameTooltip:AddDoubleLine("  " .. name .. GREY .. "  " .. when .. "|r", Money(c.copper), 1, 1, 1, 1, 1, 1)
        end
        if #(funds.chars or {}) > 1 then
            GameTooltip:AddLine("Gold of another character has to be mailed to this one before you can spend it.", 0.6, 0.6, 0.6, true)
        end
    end
end

-- What came after the plan, for Refresh's tooltip: "A newer snapshot and 2 posts", nil when nothing did
local function SincePlan()
    local trade = FM.trade
    if not (trade and trade.pickAt) then return nil end
    local r = FM.R()
    local bits = {}
    if r.last and r.last.t and trade.pickT and r.last.t > trade.pickT then bits[#bits + 1] = "a newer snapshot" end
    local posts = FM.PostsSince(trade.pickAt)
    if posts > 0 then bits[#bits + 1] = string_format("%d post%s", posts, posts == 1 and "" or "s") end
    for _, snap in pairs(r.owned) do
        if type(snap) == "table" and snap.t and snap.t > trade.pickAt then
            bits[#bits + 1] = "your auctions read again"
            break
        end
    end
    -- your bags, bank or mail changed since (FRV-98, FRV-309, FM.stockVersion in trade/sources/Owned.lua): Refresh plans with them
    if trade.pickStock and (FM.stockVersion or 0) ~= trade.pickStock then bits[#bits + 1] = "a change in your bags, bank or mail" end
    -- a recipe learned since (FRV-208, FM.recipesVersion in trade/sources/Changes.lua)
    if trade.pickRecipes and (FM.recipesVersion or 0) ~= trade.pickRecipes then bits[#bits + 1] = "a recipe you learned" end
    if #bits == 0 then return nil end
    local text = #bits == 1 and bits[1] or (table.concat(bits, ", ", 1, #bits - 1) .. " and " .. bits[#bits])
    return string.upper(text:sub(1, 1)) .. text:sub(2)
end

-- What a frozen plan can no longer carry out (FRV-404, trade/picks/Frozen.lua FM.FrozenTake): its AH purchases with fewer
-- units listed at its "up to" price than it still buys. long: a line each for its tooltip; else the steps line's note
function FM.FrozenShortText(p, long)
    local short = FM.FrozenShortNow(p) -- less what your other picks make for it (FRV-722)
    if not short then return nil end
    if long then
        local lines = {}
        for i, s in ipairs(short) do
            lines[i] = string_format("The AH lists only %s of the %s %s it still buys%s: it can no longer be carried out as planned.",
                FM.FormatCount(s.listed or 0), FM.FormatCount(s.left or 0), Name(s.key),
                type(s.top) == "number" and (" up to " .. FM.FormatMoney(s.top)) or "")
        end
        return lines
    end
    local s = short[1]
    return string_format("only %s of %s listed at its price", FM.FormatCount(s.listed or 0), FM.FormatCount(s.left or 0))
        .. (short[2] and string_format(", +%d more", #short - 1) or "")
end

-- A pick's steps in one line: "Buy 144 Heavy Leather up to 2s 75c (+3 more)  >  make 12  >  list at 1g 09s for 24h";
-- the make step follows your crafts (FRV-104: "make 31 more"), and once the target is made ("made 51") it and the
-- steps before it are grey: the listing is next. A frozen plan (FRV-404) starts with "Frozen:" in light blue; a pick
-- that shares a crafting station it would not pay for alone (FRV-407) with "Only do with Pick #2." in orange; a
-- completed one (FRV-626) with "Completed" in green and the click that hides it. Linked picks (FRV-722): "use 1 Refined
-- Deeprock Salt you make (pick #1)" before the buy step, "keep 1 for pick #2 (Devilsaur Leggings)  >  list 0" at the end
local function StepsText(p)
    local completed = FM.PickDone and FM.PickDone(p)
    local hides = completed and FM.GuideKeys("pick.done") -- nil: that click is not bound (FRV-709)
    -- the picks it needs for its crafting station as they are now (FRV-779, trade/Stations.lua)
    local onlyWith = p.onlyWith
    if FM.PickOnlyWith then onlyWith = FM.PickOnlyWith(p) end
    local frozen = (completed and (hides and (GREEN .. "Completed|r " .. GREY .. "(" .. hides .. " hides it):|r ") or (GREEN .. "Completed:|r "))
        or p.frozen and (BLUE .. "Frozen:|r ") or "") .. (onlyWith and (ORANGE .. onlyWith .. "|r ") or "")
    -- a flip pick whose cheap listings an AH search found gone (FRV-214): it leaves, or shrinks to what is left, a
    -- second later (FRV-625, FM.PicksSettle)
    if p.gone and not completed then
        return frozen .. GREY .. "Gone: an AH search at " .. date("%H:%M", p.gone) .. " no longer shows its cheap listings.|r"
    end
    -- one of whose units some would stay under its price (FRV-1124, FM.FlipsJudged): it buys none
    if p.noFlip and not completed then return frozen .. ORANGE .. FM.FlipNoneText(p) .. "|r" end
    -- one that needs another crafting station than the plan: from when it can be made (FRV-1215)
    local later = (p.waits or p.campLater) and FM.CampLater(p)
    if later then frozen = frozen .. ORANGE .. later .. "|r " end
    local steps = p.steps or {}
    local parts = {}
    local makeText, made, buyText, bought
    if p.makeStep and FM.PickMakeStep then makeText, made = FM.PickMakeStep(p) end
    -- the buy step follows your AH purchases since the plan (review round 1: "buy 31 more ...")
    -- (one that buys again what is gone has a buy step its plan did not, FRV-739)
    if FM.PickBuyStep then buyText, bought = FM.PickBuyStep(p) end
    local function Add(step, done)
        if #parts == 0 and not p.char and (not p.frozen or onlyWith or later) then step = string.upper(step:sub(1, 1)) .. step:sub(2) end
        parts[#parts + 1] = done and (GREY .. step .. "|r") or step
    end
    local use = FM.PickLinkStep and FM.PickLinkStep(p)
    local useAt = p.buyStep or p.stationStep or p.makeStep or 1
    -- your units as they are there now (FRV-739): the steps that name them in place of the planned ones
    local stock = FM.PickStockSteps and FM.PickStockSteps(p)
    local stockAt = p.useStep or p.takeStep or p.mailStep
    for i, step in ipairs(steps) do
        if stock and i == stockAt then
            for _, mode in ipairs({ "use", "take", "mail" }) do
                if stock[mode] then Add(stock[mode]) end
            end
        end
        if stock and (i == p.useStep or i == p.takeStep or i == p.mailStep) then step = "" end
        if use and i == useAt then Add(use) end
        if not p.buyStep and i == (p.stationStep or p.makeStep) and buyText and buyText ~= "" then Add(buyText) end
        -- its crafting stations as they are now (FRV-740, trade/Stations.lua)
        if i == p.stationStep and FM.PickStationStep then step = FM.PickStationStep(p) or step end
        if i == p.makeStep and makeText then step = makeText end
        if i == p.buyStep and buyText then step = buyText end
        -- a vendor flip's: the nearest vendor as of the last plan pass (FRV-650)
        if i == 1 and p.kind == "vendor" and FM.VendorFlipStep then step = FM.VendorFlipStep(p) end
        -- fewer than the amount you set (FRV-154): what is short, in red behind the step it is about (FRV-187: the
        -- market cannot give it; your minimum profit no longer cuts it, FRV-188: the status icon warns instead)
        if i == p.amountStep and p.amountNote then
            step = step .. RED .. " (" .. p.amountNote .. ")|r"
        end
        -- a frozen plan the AH can no longer serve (FRV-404): what is short, in red behind its buy step
        if i == (p.buyStep or 1) and p.frozenShort then
            local note = FM.FrozenShortText(p)
            if note then step = step .. RED .. " (" .. note .. ")|r" end
        end
        -- a flip's buy: "(not confirmed yet)" until an AH search confirms it, "(confirmed 18:52)" (FRV-214)
        if i == 1 and p.kind == "flip" and FM.FlipBuyNote then step = step .. GREY .. FM.FlipBuyNote(p) .. "|r" end
        if i == #steps and FM.PickListStep then
            local keep, list = FM.PickListStep(p, step)
            if keep then
                Add(keep)
                step = list
            end
        end
        -- (a completed flip's buy is done too; nothing to buy at all, its materials come from your other picks: no step)
        if step ~= "" then
            Add(step, (made and i <= p.makeStep) or (bought and i == p.buyStep)
                or (completed and i == 1 and (p.kind == "flip" or p.kind == "vendor")))
        end
    end
    -- another character's recipe (FRV-12): the steps are done on it, "On Bankalt: buy ...  >  make ...  >  list ..."
    local on = p.char and ((p.frozen and "on " or "On ")
        .. (FM.CharacterLabel and FM.CharacterLabel({ name = p.char, class = p.charClass }) or p.char) .. ": ") or ""
    return frozen .. on .. table.concat(parts, GREY .. "  >  |r")
end
FM.PickStepsText = StepsText -- for the tests

-- short: no section, the red line at the end of the plan's (FRV-627): it needs more than all the gold it counts. Over the
-- budget alone the line is orange and has its own words (FM.PlanEndLine, FRV-1245)
-- over: the plan's heading while it needs more than its budget (FRV-739)
local SECTION_TEXT = { plan = "Plan, fitting parameters", over = "Plan, over your budget", extra = "Also good, but out of scope",
    short = "You don't have enough gold for this plan!" }

-- Whether the plan shown needs more gold than its budget: the summary's "over budget" and the heading, which then does not
-- call it fitting (FRV-739). After an edit only when your own picks alone do: the plan's make room (FRV-1146)
function FM.PlanOverBudget(trade)
    local need, budget = trade and trade.pickNeed, trade and trade.pickBudget
    return type(need) == "number" and type(budget) == "number" and need > budget + 0.5
end

-- Whether it needs more than its budget and than all the gold it was made with: the summary's "Gold", with what was spent on
-- it since, never the purse of now (FRV-1245). A budget over your gold (FRV-250) that it keeps to is your choice: no
function FM.PlanOverGold(trade)
    local gold = trade and trade.pickGold
    return FM.PlanOverBudget(trade) and type(gold) == "number" and trade.pickNeed > gold + 0.5
end

-- The budget you planned with, short: "80%", "100g", the one of both that counts (funds.used); nil: not known
local function PlannedText(funds)
    if type(funds) ~= "table" then return nil end
    if (funds.mode == "both" and funds.used or funds.mode) == "manual" then
        -- (without the colors of its coins, which would end the line's, and without empty silver or copper)
        return (Money(funds.budget):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub(" 00[sc]$", ""))
    end
    return type(funds.pct) == "number" and string_format("%d%%", funds.pct) or nil
end

-- The line at the end of a plan over its budget (FRV-627, FRV-1245): its section and its own words; nil: no line
--   * over all the gold it counts: "short", in red
--   * over the budget only, which is your choice: "scope", in orange, the gold it uses in % rounded up, so it is never
--     shown as the % you planned
--   * a plan that does not know its gold: none, neither can be told
function FM.PlanEndLine(trade)
    if FM.PlanOverGold(trade) then return "short" end
    if not (FM.PlanOverBudget(trade) and type(trade.pickGold) == "number") then return nil end
    local planned = PlannedText(trade.pickFunds)
    local used = math_min(100, math_ceil(trade.pickNeed * 100 / trade.pickGold - 1e-9))
    local pct = planned and tonumber(planned:match("^(%d+)%%$"))
    if pct then used = math_max(used, pct + 1) end
    return "scope", string_format("Over the budget's scope: Using %d%% of your gold", used)
        .. (planned and " (" .. planned .. " planned)" or "")
end

-- How many picks of the plan shown made room for yours (FRV-1146, trade/calc/Light.lua)
function MadeRoom(trade)
    local n = 0
    for _, p in ipairs(type(trade.picks) == "table" and trade.picks or {}) do
        if p.extra and p.madeRoom then n = n + 1 end
    end
    return n
end

-- The summary's tooltip on the budget (FRV-188, FRV-1146): your picks need more than it, or the plan's made room for them
function FM.PlanBudgetTip(tt, trade)
    if FM.PlanOverBudget(trade) then
        tt:AddLine("Over budget: your own picks (frozen, accepted or with your amount) need more than the budget (your choice).", 1, 0.6, 0.2, true)
    end
    local n = MadeRoom(trade)
    if n > 0 then
        tt:AddLine(string_format("%d pick%s made room for yours: under \"Also good, but out of scope\" now. Those that fit come back when "
            .. "you lower or reset your amount.", n, n == 1 and "" or "s"), 1, 1, 1, true)
    end
end

-- Whether a pick of yours is over the budget: your own picks need more than it, counted up to this one, the frozen and
-- accepted ones first, as a plan takes them. Worked out from the plan shown, so it goes once they fit (FRV-1146)
local function OverBudget(pick)
    local trade = FM.trade
    if type(trade) ~= "table" or type(trade.picks) ~= "table" or not FM.PlanOverBudget(trade) then return false end
    local links, sum = FM.PlanLinks(trade), 0
    for _, frozen in ipairs({ true, false }) do
        for _, p in ipairs(trade.picks) do
            if not (p.extra or p.done) and (p.frozen or p.amountSet) and (p.frozen and true or false) == frozen then
                local need = FM.LinkedTotals(p, links)
                sum = sum + need
                if p == pick then return need > 0 and sum > trade.pickBudget + 0.5 end
            end
        end
    end
    return false
end

---------------------------------------------------------------- a pick's Amount (FRV-154, in place since FRV-626)

-- The progress a pick's Amount shows before its target, "8/15": the units done and its goal, on an accepted pick and on
-- one that did something for it already; nil while the row shows the target alone
function FM.AmountProgress(pick)
    if type(pick) ~= "table" or not FM.PickGoal then return nil end
    local done, goal = FM.PickGoal(pick)
    if done and (pick.accepted or done > 0) then return done, goal end
    return nil
end

-- What a pick's Amount shows (FRV-187) and how: the plan's number ("plan", white), a number you set that the
-- pick makes or buys ("set", light blue), a number you set that the market cannot give ("unmet", red: your number,
-- while Invest, Expected, the steps, Ctrl+click and the sniper go by what it really makes or buys, pick.amount; a set
-- pick's amount counts what it did since you set it, FRV-188), or one your own picks have no budget for ("over", red:
-- FRV-381, OverBudget)
function FM.AmountShown(pick)
    if type(pick) ~= "table" or type(pick.amount) ~= "number" then return nil end
    if pick.amountSet and pick.amountNote and type(pick.amountWant) == "number" then
        return pick.amountWant, "unmet"
    end
    if pick.amountSet and OverBudget(pick) then return pick.amount, "over" end
    if pick.amountSet then return pick.amount, "set" end
    -- a pick whose progress counts on over a new plan (one you unfroze): its whole target, not what it still makes
    local done, goal = FM.AmountProgress(pick)
    return done and goal or pick.amount, "plan"
end

-- The Amount cell: the target, "10"; on an accepted pick, and on one that did something for it already, its progress,
-- "3/10" (FRV-626, FM.PickGoal in trade/PickState.lua). In the color of FM.AmountShown; a recipe to learn counts 1
local AMOUNT_TEXT = { set = BLUE, unmet = RED, over = RED }
function FM.AmountCell(pick)
    local target, how = FM.AmountShown(pick)
    local done, goal
    if FM.PickGoal then done, goal = FM.PickGoal(pick) end
    if (not target and pick.kind == "learn") or (pick.accepted and (not target or pick.kind == "learn")) then target = goal end
    if not target then return GREY .. "-|r" end
    local text = FM.FormatCount(target)
    if FM.AmountProgress(pick) then
        text = FM.FormatCount(math.min(math_floor(done), target)) .. "/" .. text
    end
    local color = AMOUNT_TEXT[how or "plan"]
    return color and (color .. text .. "|r") or text
end

-- What a text left in a pick's Amount input asks for: "set" and the whole number (1 or more, another than the pick
-- shows), "plan" (emptied on a pick whose amount you set: the plan's number back), or nil: the number shown stays. On a
-- frozen or accepted pick it is its new target (FRV-626)
function FM.AmountAsked(pick, text)
    if type(pick) ~= "table" or not pick.amountEdit then return nil end
    text = tostring(text or ""):match("^%s*(.-)%s*$")
    if text == "" then return pick.amountSet and "plan" or nil end
    local n = tonumber(text)
    if not n or n ~= n or n < 1 or n ~= math_floor(n) then return nil end
    if n == FM.AmountShown(pick) then return nil end
    return "set", n
end

-- The cell's input (FRV-626): made for every row, shown only while you type in it. AmountOpen: a click on the number or
-- the row menu's "Change amount" ("Change total amount", FRV-652) puts it in the cell's place with the number selected.
-- box.editing is its own mark of being typed in, set and cleared by its focus scripts: the client's HasFocus() is not
-- asked, since the table is drawn again from inside those scripts, where what it answers depends on the client's order
-- of events
local function AmountOpen(box, pick)
    if not (pick and pick.amountEdit) then return false end
    box.pick, box.key, box.apply = pick, pick.key, nil
    local n = FM.AmountShown(pick)
    box:SetText(n and tostring(n) or "")
    box:Show()
    box:SetFocus()
    return true
end

-- A line's input for the pick it shows now (nil: none on this line): one you are typing in keeps its text while its
-- pick stays; when another pick moves under it (scrolling, a new plan) what was typed is dropped. Whether it is open
local function AmountShow(box, pick)
    if box.editing and not (pick and box.key == pick.key) then box:ClearFocus() end
    box.pick = pick
    box:SetShown(pick ~= nil and box.editing == true)
    return pick ~= nil and box.editing == true
end

-- Its focus went: Enter (box.apply) makes the pick again for the number typed (FM.SetPickAmount draws the table again),
-- an emptied input brings the plan's number back; Escape, a click elsewhere or anything else the number it had
local function AmountApply(box)
    local pick, key, apply = box.pick, box.key, box.apply
    box.key, box.apply = nil, nil
    box:Hide()
    if not (apply and pick and key == pick.key) then return false end
    local what, n = FM.AmountAsked(pick, box:GetText())
    if not what then return false end
    local ok, why = FM.SetPickAmount(key, what == "set" and n or nil)
    if not ok then FM.PrintError("Failed to set the amount of " .. Name(key) .. ": " .. tostring(why) .. ".") end
    return ok
end

-- Handed on to the files after this one
T.SHORT_TEXT, T.SHORT_TIP, T.PickSummary, T.ProfitTooltip = SHORT_TEXT, SHORT_TIP, PickSummary, ProfitTooltip
T.BudgetTooltip, T.SincePlan, T.StepsText, T.SECTION_TEXT = BudgetTooltip, SincePlan, StepsText, SECTION_TEXT
T.AmountShow, T.AmountApply, T.AmountOpen = AmountShow, AmountApply, AmountOpen
T.MinutesText = MinutesText -- the Flip tab's empty text (FRV-419)
