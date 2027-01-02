local _, FM = ...

-- The row tooltips' shared sections (1.94, FRV-68): a craft hovered on Craft, Learn or the Items tab's Watchlist,
-- Favorites and Ignored lists (its list of every item keeps FM.DatabaseTooltipLines) and the same craft as a pick on
-- Picks show the same sections in one order, with the same names and the same numbers: the recipe, Learn it (each its
-- own), on Picks the plan ("One listing"), Materials per craft, Result per craft, Sell, Market; then Picks adds Room on
-- the AH and Confidence, Craft its picks status (ui/table/Tooltips.lua). Flip's rows (its Vendor flips too) use Sell
-- and Market. Every builder writes into tt: GameTooltip on hover, the recorder of a sticky window (ui/table/Tooltips.lua
-- RowLines). A pick hands over data for its sections (trade/picks/: { "s", id } in pick.reasons, pick.mats,
-- pick.matRuns, pick.demand), the numbers come from its Craft row (pick.row) as on Craft.
--
-- The material lines are columns: "{n}x item", the unit price (right-aligned), the source, on Picks what the plan does.
-- Each column starts where the widest cell of the column before it ends plus a gap, measured in the tooltip's font
-- (FM.TipTextWidth); a transparent texture (Media/Spacer.tga) of the missing width pads a cell, so no column moves with
-- the length of a name. Such a line does not wrap: the tooltip (and a sticky window, MarkFit) is as wide as it is. A
-- plan cell that would pass FM.TIP_FIT_MAX goes on in lines of its own that start at the plan column (FRV-343).

local type = type
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_ceil = math.ceil
local string_format = string.format

local GREY = "|cFF9D9D9D"
local GREEN = "|cFF33FF66"
local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"
local WHITE = "|cFFFFFFFF"
local LABEL = "|cFFB0B0B0"
local HEAD = "|cFFFFD100"

local SPACER = "Interface\\AddOns\\ForeverFreeMarket\\Media\\Spacer" -- 8 x 8, fully transparent
-- The widest a material line gets (px): a sticky window widens to it and no further (ui/StickyTooltip.lua), a longer
-- plan cell goes on in lines of its own (FRV-343)
FM.TIP_FIT_MAX = 720

-- ui/table/Base.lua's formatting, read when a tooltip is built (it loads first)
local function Money(copper, color, digits) return FM.MoneyShort(copper, color, digits) end
local function P1g(value, approx) return FM.P1gText(value, approx) end
local function Name(key) return FM.GetName(key) end

local function Count(n)
    if type(n) ~= "number" then return GREY .. "-|r" end
    if n > 0 and n < 1 then return "<1" end
    return FM.FormatCount(math_floor(n + 0.5))
end

-- Units as the plan counts them: whole units, never rounded up ("<1" under one)
local function Units(n)
    if type(n) ~= "number" then return GREY .. "-|r" end
    if n > 0 and n < 1 then return "<1" end
    return FM.FormatCount(math_floor(n + 1e-9))
end

-- "8x", "0.5x": a count per craft (a crafted material's own materials can be a fraction of one of its runs)
local function Times(n)
    if n == math_floor(n) then return string_format("%dx", n) end
    return string_format("%.1fx", n)
end

local function Header(tt, text)
    tt:AddLine(" ")
    tt:AddLine(HEAD .. text .. "|r")
end

local function Line(tt, label, value)
    tt:AddLine(LABEL .. label .. ":|r  " .. (value or ""), 1, 1, 1, true)
end

local function Note(tt, text, color)
    tt:AddLine((color or GREY) .. text .. "|r", 1, 1, 1, true)
end

-- Handed on to the files after this one (ui/MaterialTips.lua)
FM.TipHeader, FM.TipNote, FM.TipCount, FM.TipTimes = Header, Note, Count, Times

---------------------------------------------------------------- the sections and their switches (FRV-546)

-- Every tab's row tooltip sections, in the tooltip's order: the one source of the tooltips and of Settings > Tooltips.
-- A tab: id (the marketplace tab's), label, group (its group of the tab strip), sections { id, label, default, tip }; a
-- tab without sections follows only "Enable row tooltips" (note: what Settings > Tooltips says of it). The Watchlist,
-- Favorites and Ignored lists show a row as the tab of its best use does (ui/table/Tooltips.lua RowViews)
local TIP_RESULT = "One craft's cost, what it brings after the AH's 5% cut, its profit and its PPD; Extended Result tooltip adds the rest."
local TIP_SELL = "The price to list at, how it was worked out, and its range in the last 3 days."
local TIP_MARKET = "What is listed (yours in it), what circulates in 8h and 24h, the buyers a day and your sales."
local TIP_LEARN = "A recipe you have not learned: every way to learn it, the cheapest, when it pays back and, on Learn, what it adds a day."
FM.ROW_TIP_TABS = {
    { id = "picks", label = "Picks", group = "market", sections = {
        { id = "steps", label = "What to do", default = true,
            tip = "The pick's steps, from buying to listing: those you did ticked off, the next one bright." },
        { id = "listing", label = "One listing", default = true,
            tip = "What the pick makes or buys and lists: the units, what you hold, the profit and the worst case." },
        { id = "wait", label = "Why wait", default = true,
            tip = "A pick that waits for its price: the price now against the usual one, when it is back, and when the wait ends." },
        { id = "learn", label = "Learn it", default = true,
            tip = "A recipe the plan learns first: where, its price, the skill and level it needs, and when it pays back." },
        { id = "materials", label = "Materials", default = true,
            tip = "What the pick has of each material and what its crafts need (17/20), its price, and what to do for what is missing." },
        { id = "result", label = "Result per craft", default = true, tip = TIP_RESULT },
        { id = "sell", label = "Sell", default = true, tip = TIP_SELL },
        { id = "market", label = "Market", default = false, tip = TIP_MARKET },
        { id = "room", label = "Room on the AH", default = false,
            tip = "How large one listing is and why: your proven sales or a first batch, the share of C/24h, what you list already." },
        { id = "conf", label = "Confidence", default = true, tip = "The chance that the pick's listing sells, the price and the hours it is for, and what lowers it the most." },
        { id = "sniped", label = "Sniped for this pick", default = true,
            tip = "What the sniper still buys for this pick, once you added its plan to the sniper." },
    } },
    { id = "latest", label = "Craft", group = "market", sections = {
        { id = "learn", label = "Learn it", default = true, tip = TIP_LEARN },
        { id = "materials", label = "Materials", default = true,
            tip = "Each material per craft with its price and source, and the crafting stations you lack." },
        { id = "result", label = "Result per craft", default = true, tip = TIP_RESULT },
        { id = "sell", label = "Sell", default = true, tip = TIP_SELL },
        { id = "market", label = "Market", default = false, tip = TIP_MARKET },
        { id = "picks", label = "Picks", default = true, tip = "Whether the item is in the picks, and why not." },
    } },
    { id = "flips", label = "Flip", group = "market", sections = {
        { id = "flip", label = "The flip", default = true,
            tip = "The break-even price and a Dip's chances to be back; a Vendor flip's vendor, its price and the profit per unit." },
        { id = "sell", label = "Sell", default = true, tip = TIP_SELL .. " For a flip listed now also what lowers its Confidence the most." },
        { id = "why", label = "Why", default = true,
            tip = "Why it is a flip: the usual price against the price now, the buyers and what is listed." },
        { id = "backtest", label = "Backtest", default = false,
            tip = "How the flip's strategy did in the backtest on the author's realm: one line, the same on every row of a strategy." },
        { id = "market", label = "Market", default = true,
            tip = "What is listed, what circulates in 8h and 24h, your sales, today's price and how fresh the listings are." },
        { id = "picks", label = "Picks", default = true, tip = "Whether the item is in the picks, and why not." },
    } },
    { id = "buy", label = "Buying", group = "ah", note = "Its listings against the price you buy up to: no sections." },
    { id = "sell", label = "Selling", group = "ah", sections = {
        { id = "market", label = "Market", default = true,
            tip = "Others' listings, the usual price, your cheapest and how old the prices are." },
        { id = "listing", label = "Listing", default = true,
            tip = "The price to list at, the deposits, the price and Confidence for 2, 8 and 24 hours, how your last listings sold and your profit." },
    } },
    { id = "auctions", label = "Cancelling", group = "ah", sections = {
        { id = "market", label = "Market", default = true,
            tip = "A running auction: the units of others at your price, the price to list at again, when it sells and how old that view is." },
        { id = "money", label = "Money", default = true,
            tip = "What you get after the AH's 5% cut and what the units cost you." },
        { id = "cancel", label = "If you cancel", default = true,
            tip = "A running auction: the deposit a cancel loses, and what the AH charges to cancel one with a bid." },
    } },
    { id = "learn", label = "Learn", group = "character", sections = {
        { id = "learn", label = "Learn it", default = true, tip = TIP_LEARN },
        { id = "materials", label = "Materials", default = true,
            tip = "Each material per craft with its price and source, and the crafting stations you lack." },
        { id = "result", label = "Result per craft", default = true, tip = TIP_RESULT },
        { id = "sell", label = "Sell", default = true, tip = TIP_SELL },
        { id = "market", label = "Market", default = true, tip = TIP_MARKET },
        { id = "week", label = "Last 7 days", default = true,
            tip = "What buyers paid for a piece (a day's cheapest listing where that was lower), what it was listed from, cost and earned on the last 7 days, the last 3 counting double, and on how many of them it made a profit." },
        { id = "picks", label = "Picks", default = true,
            tip = "Whether the recipe is in the picks or one of the best to level for, and why not." },
    } },
    { id = "farm", label = "Farm", group = "character", sections = {
        { id = "kill", label = "Per kill", default = true,
            tip = "An area's mobs with their share of the spawns and what a kill of each gives, those to skip too, then what a kill brings on average: coins, other loot, drops and skins; a herb node's or ore vein's row: what one node brings; your dungeon runs: an ordinary run and the last ones." },
        { id = "hour", label = "Per hour", default = true,
            tip = "The kills, nodes or runs per hour and why that pace, and the gold per hour with no cut by the market's depth." },
        { id = "luck", label = "Luck", default = true,
            tip = "The rare drops: what they add per hour on average, how often each falls and its price. Gold/h leaves them out." },
    } },
    { id = "upgrades", label = "Upgrades", group = "character", note = "The item's own tooltip with its price and score: no sections." },
    { id = "database", label = "Items", group = "overview", sections = {
        { id = "item", label = "Item", default = true, tip = "The required level, what a vendor pays for it and, with Forever Drop Tables Data, which mobs drop it and how often." },
        { id = "market", label = "Market", default = false,
            tip = "The cheapest now, the usual price and its trend, what is listed and circulates, and when it was last seen." },
    } },
    { id = "watch", label = "Watchlist", group = "overview", sections = {
        { id = "watch", label = "Price watch", default = true,
            tip = "When the watch was last checked and the prices it compares with: the one it changes from, Flip's usual, the low of its days." },
    } },
}
-- What Settings > Tooltips says under the Overview group
FM.ROW_TIP_LISTS_NOTE = "The Watchlist, Favorites and Ignored lists show a row as the tab of its best use does; which mobs drop it follows Items' Item."

local TIP_TAB = {} -- [tabId] = its entry of FM.ROW_TIP_TABS, [tabId][sectionId] = its section in TIP_SECTION
local TIP_SECTION = {}
for _, t in ipairs(FM.ROW_TIP_TABS) do
    TIP_TAB[t.id] = t
    if t.sections then
        TIP_SECTION[t.id] = {}
        for _, s in ipairs(t.sections) do TIP_SECTION[t.id][s.id] = s end
    end
end

-- "Enable row tooltips": off, no row tooltip on any tab (a sticky window still opens by its click)
function FM.RowTipsOn()
    return FM.GetSettings().rowTips ~= false
end

-- Whether a section of a tab's row tooltip is on: your choice (rowTipSections, only what you changed), else the
-- registry's default; false for a section the tab does not have
function FM.RowTipSectionOn(tabId, sectionId)
    local s = TIP_SECTION[tabId] and TIP_SECTION[tabId][sectionId]
    if not s then return false end
    local saved = FM.GetSettings().rowTipSections
    local mine = type(saved) == "table" and saved[tabId]
    if type(mine) == "table" and type(mine[sectionId]) == "boolean" then return mine[sectionId] end
    return s.default and true or false
end

-- A section's checkbox clicked: saved only while it differs from the default, so a default can change later
function FM.SetRowTipSection(tabId, sectionId, on)
    local s = TIP_SECTION[tabId] and TIP_SECTION[tabId][sectionId]
    if not s then return end
    local settings = FM.GetSettings()
    local saved = settings.rowTipSections
    if type(saved) ~= "table" then
        saved = {}
        settings.rowTipSections = saved
    end
    on = on and true or false
    if on == (s.default and true or false) then
        if type(saved[tabId]) == "table" then
            saved[tabId][sectionId] = nil
            if next(saved[tabId]) == nil then saved[tabId] = nil end
        end
        return
    end
    if type(saved[tabId]) ~= "table" then saved[tabId] = {} end
    saved[tabId][sectionId] = on
end

-- The one place every row tooltip builder reads its switches from: { tab, on = { [sectionId] = bool }, any (a section
-- is on; a tab without sections: always), materialNotes (Extended Materials tooltip), resultMore (Extended Result
-- tooltip), hints (Click hints: the click list, one line about Shift in its place until Shift is held, FRV-948) }.
-- full (FRV-553): the full tooltip, every section, both extended parts and the hints on: Shift held on a row, a sticky
-- window's "All", the click row.stickyFull, and a sticky window that would be empty. Nothing else reads the switches
function FM.RowTipView(tabId, full)
    local settings = FM.GetSettings()
    local view = { tab = tabId, on = {}, any = false, full = full and true or false }
    local entry = TIP_TAB[tabId]
    if entry and entry.sections then
        for _, s in ipairs(entry.sections) do
            local on = view.full or FM.RowTipSectionOn(tabId, s.id)
            view.on[s.id] = on
            view.any = view.any or on
        end
    else
        view.any = true -- Upgrades, Buy and the tabs without a registry entry: the master alone
    end
    view.materialNotes = view.full or settings.rowTipMaterialNotes ~= false
    view.resultMore = view.full or settings.rowTipResultMore == true
    view.hints = view.full or settings.rowTipHints ~= false
    return view
end

-- "Show full tooltip while holding Shift" (FRV-553): on, Shift held on a row shows its full tooltip
function FM.RowTipShiftOn()
    return FM.GetSettings().rowTipShiftFull ~= false
end

-- Shift held: a row's click hints stand in place of the line about Shift, whatever the checkbox says (FRV-948)
function FM.RowTipShiftDown()
    return IsShiftKeyDown ~= nil and IsShiftKeyDown() and true or false -- guide: row.shiftFull
end

-- The full tooltip of the row under the pointer now: the checkbox on and Shift held
function FM.RowTipShiftHeld()
    return FM.RowTipShiftOn() and FM.RowTipShiftDown()
end

-- Whether Settings > Tooltips shortens a row tooltip anywhere (FRV-553: the Shift checkbox is clickable only then):
-- "Enable row tooltips" off, a section of a tab off, Extended Materials, Extended Result or Click hints off
function FM.RowTipShortened()
    local settings = FM.GetSettings()
    if settings.rowTips == false or settings.rowTipMaterialNotes == false or settings.rowTipResultMore ~= true
        or settings.rowTipHints == false then
        return true
    end
    for _, t in ipairs(FM.ROW_TIP_TABS) do
        for _, s in ipairs(t.sections or {}) do
            if not FM.RowTipSectionOn(t.id, s.id) then return true end
        end
    end
    return false
end

-- The writer a row tooltip's builders get (ui/table/Tooltips.lua): the lines of a section whose switch is off are
-- dropped, its heading and the blank line before it too (FM.TipSection is called before its heading); every other line
-- goes on to tip (GameTooltip or a sticky window's recorder). The view's fields are read with rawget: a builder may be
-- handed GameTooltip itself (tests, the item tooltip), whose fields are never written nor relied on
local Writer = {}
Writer.__index = Writer

function Writer:AddLine(...)
    if not self.hidden then self.tip:AddLine(...) end
end

function Writer:MarkFit()
    if not self.hidden and self.tip.MarkFit then self.tip:MarkFit() end
end

function FM.RowTipWriter(tip, view)
    return setmetatable({ tip = tip, fmView = view, hidden = false }, Writer)
end

-- The switches a builder writes with (nil: not a writer of FM.RowTipWriter, everything shows)
function FM.TipView(tt)
    return type(tt) == "table" and rawget(tt, "fmView") or nil
end

-- The section the lines after this call belong to: dropped while the view has it off; nil (or an id the view does not
-- hold, such as the recipe under a craft's name) = lines every tooltip of the tab shows
function FM.TipSection(tt, sectionId)
    local view = FM.TipView(tt)
    if not view then return end
    rawset(tt, "hidden", sectionId ~= nil and view.on[sectionId] == false)
end

-- Another tab's switches from here on (a Watchlist row: its watch by the Watchlist's, the rest by its best use's tab)
function FM.TipSetView(tt, view)
    if FM.TipView(tt) and view then rawset(tt, "fmView", view) end
end

---------------------------------------------------------------- measuring

-- The width of a text in the font of a tooltip's lines (GameTooltipText: GameTooltip's lines under its title, a sticky
-- window's too); 0 where the client cannot tell. An FM field, so the tests measure their own way
local measure
function FM.TipTextWidth(text)
    if not measure then
        if not (CreateFrame and UIParent) then return 0 end
        local holder = CreateFrame("Frame", nil, UIParent)
        holder:Hide()
        measure = holder:CreateFontString(nil, "ARTWORK", "GameTooltipText")
    end
    measure:SetText(text or "")
    local w = measure.GetUnboundedStringWidth and measure:GetUnboundedStringWidth() or measure:GetStringWidth()
    if type(w) ~= "number" or FM.IsSecret(w) then return 0 end
    return w
end

-- Empty room of px width: the transparent texture, "" under one pixel
local function Pad(px)
    px = math_floor((px or 0) + 0.5)
    if px < 1 then return "" end
    return string_format("|T%s:1:%d|t", SPACER, px)
end
FM.TipPad = Pad -- (ui/MaterialTips.lua, and the tests)

---------------------------------------------------------------- texts shared with Flip's tooltip

-- A material at its average price (FRV-196): " (8h average; now 78c)", or, with enough listed for less (FM.BatchRef,
-- FRV-1143), " (60 listed at or under this, so not its 8h average; now 4g 92s)"; else ""
function FM.RefNote(m)
    if not (m and m.now and m.refHours) then return "" end
    return string_format(" (%s%dh average; now %s%s)", m.refAt and Count(m.refAt) .. " listed at or under this, so not its " or "",
        math_ceil(m.refHours - 0.01), Money(m.now), GREY)
end

-- The price a row's item is listed at and how it was worked out
function FM.TipSellText(row)
    if not row.sell then return RED .. "no price yet|r" .. GREY .. " (nobody lists it)|r" end
    if row.sellSrc == "own" then return Money(row.sell) .. GREY .. "  only yours are listed|r" end
    if row.sellSrc == "last" then return Money(row.sell) .. GREY .. "  last seen, none listed now|r" end
    if row.sellSrc == "blend" then
        -- a craft whose price now is over its last days (trade/calc/Steps.lua JudgeSell): what to list it at (FRV-783) and,
        -- where that is less, what its profit counts it at (FRV-780)
        local listAt = row.listAt or row.sell
        return Money(listAt) .. GREY .. "  " .. FM.RisenText(row.capped, row.history, row.buyers8, row.usualDays, row.unlisted,
            row.sell < listAt and row.sell or nil) .. "|r"
    end
    if row.sellSrc == "usual" then
        -- a vendor row: the AH's price it was capped from (row.ahSell, FRV-343); none known, no "now"
        local now = row.ahSell
        if type(now) ~= "number" then return Money(row.sell) .. GREY .. "  usual price|r" end
        return Money(row.sell) .. GREY .. "  usual price (cheapest now " .. Money(now) .. GREY .. ")|r"
    end
    if row.atFloor then
        return Money(row.sell) .. ORANGE .. "  lowest allowed price (1s for single items): no undercut, you queue behind the others at it|r"
    end
    return Money(row.sell) .. GREY .. "  cheapest of others - 1c|r"
end

-- The lost deposit inside a min item sell, and why that length (trade/calc/Reading.lua AddDeposit)
function FM.TipDepNote(row)
    if not row.depUnit then return "" end
    local hours = row.depHours or 8
    local why = row.depWhy and ("; " .. FM.LengthWhy(hours == 2 and 1 or 2, row.depWhy)) or ""
    return GREY .. string_format(", incl. a lost %dh deposit (", hours) .. "|r" .. Money(row.depUnit)
        .. GREY .. " per unit" .. why .. ")|r"
end

---------------------------------------------------------------- the recipe and Learn it

-- Under the item: the specialization (FRV-110) and the reputation (FRV-246) a recipe still to learn needs, red while
-- you lack them; the recipe, its profession and what it makes; its skill-up color at your skill now (FRV-291); who can
-- craft or learn it (who: FM.RowCrafters, FRV-622)
function FM.TipRecipe(tt, craft, key, who)
    if type(craft) ~= "table" then return end
    FM.TipSection(tt, nil) -- under the name: no section of its own (FRV-546)
    if craft.specNeed then Note(tt, string_format("Requires %s specialization", craft.specNeed), RED) end
    local repLine, repMet
    if FM.RepLine then repLine, repMet = FM.RepLine(craft) end
    if repLine then Note(tt, repLine, not repMet and RED or nil) end
    -- the recipe, its profession, "makes 2": only when it says more than the item's name above it (FRV-547), a recipe
    -- named unlike its item or one that makes more than one
    if (craft.makes or 1) > 1 or not key or craft.recipe ~= Name(key) then
        Note(tt, string_format("%s, %s%s", craft.recipe or "?", craft.profName or craft.prof or "?",
            (craft.makes or 1) > 1 and string_format(", makes %d", craft.makes) or ""), LABEL)
    end
    -- the Legacy perk Master Chef (FRV-412): the average every number of the row is per craft and per unit at
    local chef = FM.MasterChefText and FM.MasterChefText(craft)
    if chef then Note(tt, chef) end
    local skillUp = FM.SkillUpText and FM.SkillUpText(craft)
    if skillUp then Note(tt, skillUp, LABEL) end
    -- the rank it needs first (FRV-1335)
    local rank = FM.RankLine and FM.RankLine(craft)
    if rank then Note(tt, rank, RED) end
    -- a recipe with a cooldown (FRV-520, FRV-521): "Cooldown: 47 h, shared with the other transmutes", whether it is
    -- ready for its character (a learned one), and the recipe that earns more with the cooldown it shares
    local cooldown = FM.CooldownLine and FM.CooldownLine(craft)
    if cooldown then
        local _, _, left = FM.CraftCooldown(craft)
        Note(tt, cooldown, LABEL)
        if craft.learned then
            Note(tt, left > 0 and FM.CooldownEndText(left) or "Ready", left > 0 and RED or GREEN)
        end
        local lost = FM.CooldownLostLine(craft)
        if lost then Note(tt, lost, ORANGE) end
    end
    -- who can craft or learn it (FRV-622, trade/Crafters.lua): one line per character, the first the one planned with
    local crafters = FM.CraftersLines and FM.CraftersLines(who)
    for i, line in ipairs(crafters or {}) do Note(tt, (i > 1 and "  " or "") .. line, LABEL) end
    -- another character's recipe (FRV-12): how old ForeverArtisan's reading of its recipes is (that character's
    -- profession window, opened last at that time)
    local age = craft.other and type(craft.scanned) == "number" and FM.ReadingAge and FM.ReadingAge(craft.scanned)
    if age then
        local name = who and who[2] and FM.CraftCharLabel and FM.CraftCharLabel(craft)
        Note(tt, name and string_format("%s's recipes read %s", name, age) or ("Recipes read " .. age), LABEL)
    end
end

-- ", level 45" after a way to learn a recipe that asks for a character level (FRV-91), red above the level of the
-- character that learns it (FRV-12: another character's own level)
local function RouteLevel(route, craft)
    local need = route.level or 0
    if need <= 0 then return "" end
    -- another character's level not known: nothing is red
    local level
    if FM.CraftLevel then level = FM.CraftLevel(craft) else level = FM.PlayerLevel() end
    return GREY .. ", |r" .. ((level and need > level) and RED or GREY) .. string_format("level %d", need) .. "|r"
end

-- What a crafting station's Blueprint is for (FRV-454), under a Camping recipe's Learn it: "Lets you craft your own
-- Sewing Machine instead of buying one (4g 33s). Needed by 3 of your recipes (best: Devilsaur Leggings, +12g per
-- craft)." and, when one station's materials cost more than one on the AH, "Buying one is cheaper now (its materials
-- cost 5g)." Your recipes: the learned Craft rows of the same character that need it (FM.trade.crafts), best by their
-- profit per craft; the AH price is the station's newest record
function FM.StationUseLines(row)
    local craft = type(row) == "table" and row.craft or {}
    local f = FM.LatestRecord and FM.LatestRecord(row.key)
    local ah = f and FM.Dec and FM.Dec(f[2]) or nil
    local n, best = 0, nil
    FM.EachCrafterRow(FM.trade and FM.trade.crafts, function(r)
        local c = r.craft
        if r.learned and type(c) == "table" and c.char == craft.char and type(c.stations) == "table" then
            for _, s in ipairs(c.stations) do
                if s.key == row.key then
                    n = n + 1
                    if type(r.profit) == "number" and (not best or r.profit > best.profit) then best = r end
                    break
                end
            end
        end
    end)
    local name = craft.recipe or Name(row.key)
    local lines = { string_format("Lets you craft your own %s instead of buying one (%s). Needed by %s of your recipes%s.",
        name, ah and Money(ah) or "none on the AH now", n > 0 and tostring(n) or "none",
        best and string_format(" (best: %s, %s%s per craft)", best.craft.recipe or Name(best.key),
            best.profit >= 0 and "+" or "-", Money(math.abs(best.profit))) or "") }
    local mats = type(row.cost) == "number" and row.cost / FM.CraftYield(craft) or nil
    if ah and mats and mats > ah then
        lines[2] = string_format("Buying one is cheaper now (its materials cost %s).", Money(mats))
    end
    return lines
end

---------------------------------------------------------------- a reputation route (FRV-510)

-- The days n crafts of a row take to sell (FM.PaybackDays, trade/calc/Learn.lua), rounded up, in fmt ("(about %d days)");
-- "" when the buyers are not known
local function AboutDays(n, row, fmt)
    local days = FM.PaybackDays and FM.PaybackDays(n, row)
    if not days then return "" end
    return string_format(fmt, math_max(1, math_ceil(days - 1e-9)))
end

-- The units a route still buys, item by item: "205 x Blackmaw Pouch", "960 x Dark Iron Residue, 15 x Blood of the
-- Mountain"; held only: "your 205 x Blackmaw Pouch"
local function RouteUnitsText(route)
    local parts, held = {}, {}
    for _, s in ipairs(route.steps or {}) do
        if (s.buy or 0) > 0 then parts[#parts + 1] = string_format("%s x %s", FM.FormatCount(s.buy), Name(s.item)) end
        held[#held + 1] = string_format("%s x %s", FM.FormatCount(s.units or 0), Name(s.item))
    end
    if parts[1] then return table.concat(parts, ", ") end
    return "your " .. table.concat(held, ", ")
end

-- A requirement a route buys, as Learn's Where to get names it in orange: "Honored with Timbermaw Hold: 205 x Blackmaw
-- Pouch" (the turn-in items still to buy)
function FM.RepRouteNeedText(route)
    return string_format("%s with %s: %s", FM.StandingName(route.standing), tostring(route.factionName or "?"),
        RouteUnitsText(route))
end

-- "Friendly 1,900 / 6,000": a standing's numbers as the Reputation window shows them
local function StandingNumbers(now)
    local start, nextStart = FM.REP_START[now.standing], FM.REP_START[now.standing + 1]
    if not (start and nextStart) then return FM.StandingName(now.standing) end
    return string_format("%s %s / %s", FM.StandingName(now.standing), FM.FormatCount(now.value - start),
        FM.FormatCount(nextStart - start))
end

-- An NPC's place without its coordinates: "Ekkal, Ruins of Eldarath, Azshara"
local function Place(where)
    return ((where or "?"):gsub("%s*%([%d%.]+, [%d%.]+%)$", ""))
end

-- The steps of a route in the wording of a pick's steps: buy > turn in > the standing > buy the recipe > paid back
-- (hour: at the prices now, Craft's tooltip; Learn's by the recipe's week, FM.LearnPayback, FRV-749)
local function RouteSteps(row, route, hour)
    local parts = {}
    for _, s in ipairs(route.steps) do
        if s.buy > 0 then
            parts[#parts + 1] = string_format("buy %s x %s up to %s (%s%s)", FM.FormatCount(s.buy), Name(s.item),
                Money(s.top), Money(s.cost), s.held > 0 and ("; you have " .. FM.FormatCount(s.held)) or "")
        else
            parts[#parts + 1] = string_format("take your %s x %s", FM.FormatCount(s.units), Name(s.item))
        end
        parts[#parts + 1] = string_format("turn in %d at a time at %s (%s turn-in%s)", s.per, Place(s.row.where),
            FM.FormatCount(s.turnIns), s.turnIns == 1 and "" or "s")
    end
    parts[#parts + 1] = string_format("%s %s", tostring(route.factionName), FM.StandingName(route.standing))
    local way = row.route
    local pattern = way and (way.pattern or (way.kind == "ah" and way.key)) or nil
    local what = pattern and Name(pattern) or (row.craft and row.craft.recipe) or "the recipe"
    local at = (way and way.kind ~= "ah" and way.where) and ("at " .. Place(way.where)) or "on the AH"
    parts[#parts + 1] = string_format("%s %s %s (%s)", way and way.kind == "trainer" and "learn" or "buy", what, at,
        Money(row.routeRecipe))
    local payback = FM.LearnPayback(row, hour)
    local crafts = payback and math_max(1, math_ceil(payback - 1e-9))
    if crafts then
        parts[#parts + 1] = string_format("paid back after %s craft%s%s", FM.FormatCount(crafts), crafts == 1 and "" or "s",
            AboutDays(crafts, row, " (about %d days)"))
    else
        local _, _, week = FM.LearnProfit(row, hour)
        parts[#parts + 1] = "not paid back at the profit per craft " .. (week and "of the last 7 days" or "now")
    end
    local text = table.concat(parts, " > ")
    return (text:gsub("^%l", string.upper))
end
FM.RepRouteStepsText = RouteSteps -- for the tests

-- The row tooltip's "Reputation route" (FRV-510), under Learn it, for a row whose recipe a route buys (row.repRoute):
-- the steps, the standing and what is missing, the turn-ins, what the route and the recipe cost, the other recipes it
-- unlocks; an orange line when the AH lists fewer units than the route buys, a red one under the quest's level, a grey
-- last line when its numbers are not confirmed on Forever
function FM.TipRepRoute(tt, row, hour)
    local route = type(row) == "table" and row.repRoute
    if not route then return end
    Header(tt, "Reputation route")
    tt:AddLine(RouteSteps(row, route, hour), 1, 1, 1, true)
    Line(tt, tostring(route.factionName), string_format("%s, %s to %s", StandingNumbers(route.now),
        FM.FormatCount(route.missing), FM.StandingName(route.standing)))
    local turnIns, listed, cheapest, first = {}, {}, 0, nil
    for _, s in ipairs(route.steps) do
        turnIns[#turnIns + 1] = string_format("%s x %s reputation", FM.FormatCount(s.turnIns), FM.FormatCount(s.gain))
        listed[#listed + 1] = FM.FormatCount(s.listed or 0)
        cheapest = cheapest + (s.cheapest or 0)
        if s.first then first = FM.RepGain(s.row.first.rep, route.char) end
    end
    Line(tt, "Turn-ins", table.concat(turnIns, ", ") .. (first and (GREY .. string_format(", the first %s", FM.FormatCount(first)) .. "|r") or ""))
    Line(tt, "Route", Money(route.cost) .. GREY .. " (at the cheapest " .. Money(cheapest) .. GREY .. "; "
        .. table.concat(listed, " and ") .. " listed)|r")
    Line(tt, "Recipe", Money(row.routeRecipe))
    local also = FM.RouteAlsoUnlocks and FM.RouteAlsoUnlocks(row, FM.trade and FM.trade.learn, hour)
    if also then
        local names = {}
        for i, other in ipairs(also.rows) do names[i] = (other.craft and other.craft.recipe) or Name(other.key) end
        Line(tt, "Also unlocks", table.concat(names, ", ") .. (also.days and (GREY .. string_format("; with %s back in about %d days",
            #names == 1 and "it" or "them", math_max(1, math_ceil(also.days - 1e-9))) .. "|r") or ""))
    end
    for _, s in ipairs(route.steps) do
        if (s.short or 0) > 0 then
            Note(tt, string_format("Only %s%s listed now, the rest counted at %s%s", FM.FormatCount(math_max(0, s.buy - s.short)),
                #route.steps > 1 and (" " .. Name(s.item)) or "", Money(s.top), ORANGE), ORANGE)
        end
    end
    local level = FM.CraftLevel and FM.CraftLevel(row.craft)
    if type(level) == "number" and (route.level or 0) > level then
        Note(tt, string_format("The turn-in needs level %d", route.level), RED)
    end
    if not route.confirmed then Note(tt, "Turn-in numbers from before Forever, not confirmed here yet") end
end

-- A time in words, rounded as an estimate: "under a minute", "about 26 minutes", "about 2.5 hours"
local function AboutTime(minutes)
    if minutes < 1 then return "under a minute" end
    if minutes < 90 then
        local n = math_floor(minutes + 0.5)
        return string_format("about %d minute%s", n, n == 1 and "" or "s")
    end
    return string_format("about %s hours", (string_format("%.1f", minutes / 60):gsub("%.0$", "")))
end

-- How likely a mob drops the pattern and how long one takes (FRV-799, other players' counts): "1 in 25 kills, 4 ..." with
-- the looted corpses it rests on and the time at your pace where it stands, else at the Farm tab's default
-- (FM.FarmMobPace), saying which, or at what its spawn points give when that is less. None in a dungeon, or for a rare or
-- a boss: Farm has no pace for them
local function ChanceLine(s)
    local text = string_format("  %s, by %s looted corpses of other players", FM.DropChanceText(s.chance), FM.FormatCount(s.corpses))
    if s.dungeon then return text .. "; a dungeon mob" end
    local npc = FM.QuestieNPC and FM.QuestieNPC(s.npc)
    local r = FM.R and FM.R()
    local kph, own, capped = FM.FarmMobPace(r and r.farm, s.npc, npc and npc.rank, s.points)
    if not kph then return text .. "; a rare or a boss" end
    local time, pace = AboutTime(60 / s.chance / kph), math_floor(kph + 0.5)
    if capped then return text .. string_format("; %s at %d kills an hour, all its spawn points give", time, pace) end
    return text .. string_format("; %s at %s (%d kills an hour)", time, own and "your pace there" or "Farm's default pace", pace)
end

-- Where a pattern that only drops comes from (FRV-535, QuestieDB): a line per mob, object or quest with its zone (up to
-- FM.DROP_SOURCES_SHOWN), the skill and level after the first one, then how many others. With other players' counts
-- (FRV-799, FM.DropSources) the mobs they saw drop it first, each with its chance where they saw enough, and their credit
local function TipDrops(tt, craft, route)
    local high = (route.req or 0) > (craft.skillNow or 0)
    local drops, theirs = FM.DropSources and FM.DropSources(route) or route.sources, false
    for i, s in ipairs(drops.list) do
        local text = s.name .. (s.zone and (GREY .. ", " .. s.zone .. "|r") or "")
        if i == 1 then
            text = text .. (high and RED or GREY) .. string_format("  skill %d%s", route.req or 0, route.est and " (estimated)" or "")
                .. "|r" .. RouteLevel(route, craft)
        end
        Line(tt, s.kind == "quest" and "Quest" or "Drops from", text)
        if s.chance then Note(tt, ChanceLine(s)) end
        theirs = theirs or s.players
    end
    if (drops.more or 0) > 0 then Note(tt, "and " .. FM.FormatCount(drops.more) .. " more") end
    if theirs then Note(tt, FM.FARM_PLAYERS_CREDIT) end
end

-- "Drops from" in the tooltip of a row of Items, whichever list it shows (FRV-800, FM.ItemDrops): up to three mobs with
-- their zone, the chance per kill and the looted corpses it rests on, then how many others, and the counts' credit.
-- Nothing for an item no mob drops with a chance
function FM.TipItemDrops(tt, key)
    local drops = FM.ItemDrops and FM.ItemDrops(key)
    if not drops then return end
    Header(tt, "Drops from")
    if drops.widely then
        Note(tt, string_format("Drops widely, from %s mobs. The best:", FM.FormatCount(drops.widely)), LABEL)
    end
    for _, mob in ipairs(drops.list) do
        tt:AddLine(string_format("%s%s  %s%s, by %s looted corpses|r", mob.name, mob.zone and (GREY .. ", " .. mob.zone .. "|r") or "",
            FM.DropChanceText(mob.chance), GREY, FM.FormatCount(mob.corpses)), 1, 1, 1, true)
    end
    if drops.more > 0 then Note(tt, "and " .. FM.FormatCount(drops.more) .. " more") end
    Note(tt, FM.FARM_PLAYERS_CREDIT)
end

-- Craft's "Learn it": the ways to learn the recipe, its nearest trainer and its nearest vendor each with why it is that one
-- (FM.LearnWays, FM.LearnNearText, FRV-1321), the cheapest and when it pays back. A pick has its own
-- (the way its plan takes, trade/picks/). hour: at the prices now (Craft's tooltip), else by the recipe's week where
-- it has one (FRV-749). Returns true when it wrote the Bartering line (FM.TipCraft, FRV-452)
function FM.TipLearn(tt, row, hour)
    local craft = FM.LearnFollow(row).craft
    local ways = FM.LearnWays(craft)
    FM.TipSection(tt, "learn")
    Header(tt, "Learn it")
    -- the reputation line under the name says which faction and standing (FRV-246): no ", needs reputation" then
    local repShown = FM.RepLine and FM.RepLine(craft) ~= nil
    for _, route in ipairs(ways) do
        -- a way that asks for a standing you do not have names it in red (FRV-325): "needs Honored with Timbermaw Hold
        -- (you are Friendly)"
        local locked = FM.RouteRepLocked and FM.RouteRepLocked(craft, route)
        local lockText = locked and (GREY .. ", |r" .. RED .. "needs " .. FM.RepNeedText(locked) .. "|r") or ""
        if route.kind == "ah" then
            local f = FM.LatestRecord(route.key)
            local price = f and FM.Dec(f[2])
            Line(tt, craft.camping and "Blueprint on the AH" or "Pattern on the AH", (price and ("from " .. Money(price)) or "?") ..
                (route.req and (GREY .. string_format("  skill %d%s", route.req, route.est and " (estimated)" or "") .. "|r") or "")
                .. RouteLevel(route, craft) .. lockText)
        elseif route.kind == "drop" then
            TipDrops(tt, craft, route)
        else
            local high = (route.req or 0) > (craft.skillNow or 0)
            -- a vendor paid in items or a currency (FRV-533): "44s (15 Carved Centaur Totem)", "30 Merchant's Favor"
            -- when they have no price
            local price, paidIn = FM.LearnRoutePrice(row, route), route.costs and FM.RouteCostsText(route) or nil
            local cost = price and (route.approx and "~" or "") .. Money(price) or paidIn or (GREY .. "price not known yet|r")
            if price and paidIn then cost = cost .. GREY .. " (|r" .. paidIn .. GREY .. ")|r" end
            -- a vendor not visited yet (FRV-199) or a trainer not opened yet (FRV-534): no price until you open it, its
            -- skill maybe estimated
            local text = cost .. GREY .. string_format("  %s, ", route.where or "?") .. "|r"
                .. (high and RED or GREY) .. string_format("skill %d%s", route.req or 0, route.est and " (estimated)" or "") .. "|r"
                .. RouteLevel(route, craft) .. GREY
            -- a trainer's recipe of a trainer you have not opened yet (FRV-534)
            if route.unvisited then
                text = text .. (route.kind == "trainer" and ", not opened yet" or ", not visited yet (QuestieDB)")
            end
            if route.limited then text = text .. (FM.SoldOut(route) and ", sold out at your visit" or ", limited stock") end
            if route.rep and not repShown and not locked then text = text .. ", needs reputation" end
            Line(tt, route.kind == "trainer" and "Trainer" or "Vendor", text .. "|r" .. lockText)
            local why, maybe = FM.LearnNearText(craft, route), FM.LearnMaybe(craft, route)
            if why then Note(tt, why) end
            if maybe then Note(tt, maybe) end
        end
    end
    if row.learnCost then
        -- with a reputation route the payback counts the route too, and every payback its days (FRV-510)
        local payback = FM.LearnPayback(row, hour)
        local crafts = payback and math_max(1, math_ceil(payback - 1e-9))
        Line(tt, "Cheapest", (row.learnRoute and row.learnRoute.approx and "~" or "") .. Money(row.learnCost) .. (crafts and (GREY .. string_format("  pays back after %d crafts%s%s",
            crafts, row.repRoute and " with the reputation route" or "", AboutDays(crafts, row, " (about %d days)")) .. "|r") or ""))
    end
    -- what the recipe adds a day, on Learn: at your own pace beside the rule's, a seller who is always listed (FRV-752)
    local perDay, always = 0, 0
    if not hour then perDay, always = FM.LearnPerDay(row) end
    if always > 0 then
        Line(tt, "Adds per day", row.ownPace and Money(perDay) .. GREY .. string_format(" at your pace (%d%% of always listed: ",
            math_floor(row.ownPace * 100 + 0.5)) .. "|r" .. Money(always) .. GREY .. ")|r" or Money(always) .. GREY .. " if always listed|r")
    end
    -- a crafting station's Blueprint (FRV-454): what the station is for, and whether buying one is cheaper now
    if craft.camping then
        local lines = FM.StationUseLines(row)
        Note(tt, lines[1])
        if lines[2] then Note(tt, lines[2], ORANGE) end
    end
    -- a vendor's pattern priced for you from another character's visit (FRV-409) or with your Legacy perk Bartering
    -- (FRV-411): one line of each, not one per vendor
    local rep, barter
    for _, route in ipairs(FM.VendorPriceNotes and ways or {}) do
        local r, b = FM.VendorPriceNotes(route.kind == "vendor" and route or nil)
        rep, barter = rep or r, barter or b
    end
    if rep then Note(tt, rep) end
    if barter then Note(tt, barter) end
    FM.TipRepRoute(tt, row, hour)
    return barter ~= nil
end

---------------------------------------------------------------- result, sell, market

-- Crafting time for 1g of materials (cast time + a short gap per craft, and crafting the materials it crafts)
local function TimePer1g(r)
    local seconds = FM.CraftRowSeconds(r)
    if not (seconds and r.cost and r.cost > 0) then return nil end
    return 10000 / r.cost * seconds
end

local function Duration(seconds)
    if not seconds then return GREY .. "?|r" end
    if seconds < 60 then return string_format("%.0fs", seconds) end
    if seconds < 3600 then return string_format("%dm %02ds", math_floor(seconds / 60), math_floor(seconds % 60)) end
    return string_format("%dh %02dm", math_floor(seconds / 3600), math_floor(seconds % 3600 / 60))
end

-- Result per craft of a Craft row: its cost, what it brings after the cut, the profit, the time, what its main
-- material may cost, the lowest price that pays. Extended Result tooltip off (FRV-546, the default): the cost, after the
-- cut, the profit, the PPD and the estimates' note only. pick: a pick's, whose Cost, After the cut, Profit and Craft time carry
-- the plan's total, the value times its crafts (FRV-547: pick.matRuns, the "for 7 crafts" of Materials); a Craft or
-- Learn row has no plan and no totals. learn: a Learn row's, whose Profit, PPG and PPD are its week's with the price now
-- beside them, and what the price now means against the week (FRV-749)
function FM.TipResult(tt, row, pick, learn)
    local view = FM.TipView(tt)
    local more = not view or view.resultMore
    local runs = type(pick) == "table" and tonumber(pick.matRuns) or nil
    if runs and runs <= 0 then runs = nil end
    -- "  (4g 63s total)"
    local function Total(value, Format)
        if not runs then return "" end
        return GREY .. "  (|r" .. Format(value * runs) .. GREY .. " total)|r"
    end
    local profit, p1g, week = row.profit, row.p1g, nil
    if learn then profit, p1g, week = FM.LearnProfit(row) end
    -- "10g 07s (last 7 days) · now -5g 05s" of a number with a week, else the number
    local function Both(value, now, approx)
        if not week then return P1g(now, approx) end
        return P1g(value) .. GREY .. " (last 7 days)" .. (type(now) == "number" and (" · now |r" .. P1g(now, approx)) or "|r")
    end
    FM.TipSection(tt, "result")
    Header(tt, "Result per craft")
    if row.cost then Line(tt, "Cost", Money(row.cost) .. Total(row.cost, Money)) end
    if row.net then
        Line(tt, "After the 5% AH cut", Money(row.net) .. Total(row.net, Money))
    end
    if row.net or week then
        Line(tt, "Profit", Both(profit, row.profit) .. Total(row.profit, P1g))
        if more then Line(tt, "PPG", Both(p1g, row.p1g, row.approx)) end
    end
    -- as the PPD column (FRV-1144), with what it is made of or why it is not known
    local perDay, pieces, crafting, why = FM.ProfitPerDay(row, learn)
    Line(tt, "PPD", perDay and Both(perDay, FM.ProfitPerDay(row), row.approx) .. FM.PerDayText(pieces, crafting)
        or GREY .. "? (" .. why .. ")|r")
    if week then
        local under = FM.LearnPriceUnder(row)
        if under then
            local fell = under > FM.LEARN_PRICE.FELL + 1e-9
            Note(tt, string_format("Price now is %d%% under the week's listings: %s", math_floor(under * 100 + 0.5),
                fell and "it may have fallen for good" or "make now, list later"), fell and ORANGE or GREEN)
        end
        if FM.WeekTooFew(week) then
            Note(tt, FM.WeekShareText(week) .. string_format(": under %d%%, not counted as profitable", FM.WEEK.SHARE * 100 + 0.5), ORANGE)
        end
    end
    if not more then
        if row.approx then Note(tt, "* some material prices are estimates (short or stored ladders).") end
        return
    end
    local seconds, matSeconds = FM.CraftRowSeconds(row)
    if seconds and runs then
        -- a pick: the time and the plan's (FRV-547), "Craft time: 1m 14s (8m 35s total)"
        Line(tt, "Craft time", Duration(seconds) .. GREY .. "  (|r" .. Duration(seconds * runs) .. GREY .. " total)|r")
    elseif seconds then
        local per1g = TimePer1g(row)
        -- the materials it crafts add their crafting time, bought ones none (FRV-69)
        local incl = (matSeconds or 0) > 0 and string_format("  incl. 0.5s between crafts and %.1fs crafting its materials", matSeconds)
            or "  incl. 0.5s between crafts"
        Line(tt, "Craft time", string_format("%.1fs", seconds) .. GREY .. incl .. "|r"
            .. (per1g and (GREY .. "  ·  |r" .. Duration(per1g) .. GREY .. " per 1g of materials|r") or ""))
    end
    if row.mainKey and row.maxMat then
        Line(tt, "Max " .. Name(row.mainKey), (row.maxMat > 0 and Money(row.maxMat) or (RED .. "none|r")) .. GREY .. "  keeps 10% profit|r")
    end
    if row.minSell then
        if row.breakEven and row.minSell > row.breakEven + 0.5 then
            Line(tt, "Min. price", Money(row.minSell) .. GREY .. "  covers materials bought at up to the max price|r" .. FM.TipDepNote(row))
            Line(tt, "Break-even today", Money(row.breakEven) .. GREY .. "  with today's material prices|r")
        else
            Line(tt, "Min. price", Money(row.minSell) .. GREY .. "  break-even|r" .. FM.TipDepNote(row))
        end
    end
    if row.approx then Note(tt, "* some material prices are estimates (short or stored ladders).") end
end

-- Learn's Last 7 days: its weighted week (FRV-746). The numbers alone (FRV-551): the section's tip in Settings > Tooltips
-- says what they are. "Buyers paid" is the price the profit counts, by what buyers paid (FRV-1291); with too few sales the
-- listed price, and it says so
function FM.TipWeek(tt, row)
    local week = row.week
    FM.TipSection(tt, "week")
    Header(tt, "Last 7 days")
    if not week or not row.p1g7 then
        Note(tt, "Not enough price history yet (3 days of the product and every AH material).")
        return
    end
    if week.paid then
        local perDay = week.sold / FM.WEEK.DAYS
        Line(tt, "Buyers paid", Money(row.sell7) .. string_format("%s  (%s sold, %s a day)|r", GREY, Count(week.sold),
            perDay < 9.95 and string_format("%.1f", perDay) or Count(perDay)))
        Line(tt, "Listed from", Money(week.listed))
    else
        Line(tt, "Sells for", Money(row.sell7) .. GREY .. "  few sales: at the listed price|r")
    end
    Line(tt, "Materials", Money(row.cost7))
    Line(tt, "Profit", P1g(row.profit7))
    Line(tt, "PPG", P1g(row.p1g7))
    Note(tt, FM.WeekShareText(week))
end

-- Sell: the price to list at and how it was worked out (listText: a tooltip's own, else the row's), the range of the
-- price a unit counted at in the last 3 days: the list price's, but in a risen market, where the line says so (FRV-783)
function FM.TipSell(tt, row, listText)
    FM.TipSection(tt, "sell")
    Header(tt, "Sell")
    Line(tt, "List at", listText or FM.TipSellText(row))
    if row.sellMin and row.sellMax and (row.avgN or 0) > 1 then
        -- (without its scans' count since FRV-547)
        Line(tt, "Last 3 days", Money(row.sellMin) .. " - " .. Money(row.sellMax)
            .. (row.listAt and row.listAt ~= row.sell and GREY .. "  what a unit counted at|r" or ""))
    end
end

-- Under it for a craft of an item you sold before (FRV-1359): what became of your units, one listing, what one more is expected
-- to bring, as the Confidence section of its pick (FM.RecordLines)
function FM.TipRecord(tt, row)
    if not (FM.RecordPreview and row.cost and row.craft and FM.trade and FM.trade.nowMinutes) then return end
    local cost = row.cost / FM.CraftYield(row.craft)
    local L = FM.RecordPreview(row, cost, FM.EPOCH + FM.trade.nowMinutes * 60)
    if not L then return end
    local sold, one, brings = FM.RecordLines(L, FM.ListingBrings(L, 1, L.sale * (1 - FM.TRADE.AH_CUT) - cost), Money)
    Note(tt, sold, WHITE)
    Note(tt, one)
    Note(tt, brings, WHITE)
end

-- The buyers per day of an item and your own sales of it in 3 days, as Picks counts them (FM.Buyers on its deep records,
-- your listings' record, trade/Listings.lua), at the time of the pass shown: computed on the first hover of each item
-- and kept until the next pass. { perDay, estimated, sold72 }
local demand = { byKey = {} }
function FM.TipDemand(key)
    local trade = FM.trade
    if demand.trade ~= trade then demand.trade, demand.byKey, demand.book = trade, {}, nil end
    local d = demand.byKey[key]
    if d then return d end
    d = {}
    demand.byKey[key] = d
    local now = trade and trade.nowMinutes or math_floor(((FM.Now and FM.Now() or 0) - (FM.EPOCH or 0)) / 60)
    local r = FM.R and FM.R()
    if r and FM.Buyers and FM.DetailRecords then
        local ok, b = pcall(FM.Buyers, FM.DetailRecords(r.items and r.items[key]), now, key)
        if ok and type(b) == "table" and b.perDay then d.perDay, d.estimated = b.perDay, b.oldStyle and true or nil end
    end
    if demand.book == nil and FM.ListingsRecord then
        local ok, book = pcall(FM.ListingsRecord, now)
        demand.book = ok and book or false
    end
    if demand.book then
        local ok, own = pcall(demand.book.Proven, key)
        if ok and type(own) == "table" then d.sold72 = own.sold72 end
    end
    return d
end

-- Market: what is listed (yours in it), what circulates, the buyers and your sales. facts: { perDay, estimated, sold72 }
-- (a pick's own, trade/picks/; else FM.TipDemand); noBuyers: a tooltip that names the buyers itself (Flip's Why)
function FM.TipMarket(tt, row, facts, noBuyers)
    FM.TipSection(tt, "market")
    Header(tt, "Market")
    Line(tt, "On AH", Count(row.qty) .. ((row.own or 0) > 0 and (GREY .. " (" .. FM.FormatCount(row.own) .. " yours)|r") or ""))
    if row.sold12 then
        local from3d = row.soldWide and (GREY .. "  from 3 days|r") or ""
        Line(tt, "C/8h", Count(row.sold12 * 8 / 12) .. from3d)
        Line(tt, "C/24h", Count(row.sold12 * 2) .. from3d)
    else
        Line(tt, "C/8h, C/24h", GREY .. "not enough scans yet|r")
    end
    if row.sold3d and not row.soldWide then Line(tt, "C/24h over 3 days", Count(row.sold3d * 2)) end
    facts = facts or FM.TipDemand(row.key)
    if facts.perDay and not noBuyers then
        Line(tt, "Buyers", string_format("%s per day%s", Count(facts.perDay), facts.estimated and " (estimated)" or ""))
    end
    if (facts.sold72 or 0) > 0 then Line(tt, "Your sales", Units(facts.sold72) .. " in 3 days") end
end

---------------------------------------------------------------- the whole craft

-- Under the materials of a Craft row: each crafting station it needs that you do not have (FRV-362), in red as on
-- Picks (its Tools lines in trade/picks/Supply.lua, without a plan): "Needs a Sewing Machine: you have none (on the AH from
-- 4g 69s). It needs Leatherworking 300 to be placed, you have 297."; one you hold without the skill: "you hold one".
-- First those you have or can craft (FRV-740, trade/Stations.lua): "Station: Tanning Rack, in your bags"
function FM.TipStations(tt, craft)
    if not FM.CraftStations then return end
    for _, l in ipairs(FM.CraftStationTexts and FM.CraftStationTexts(craft) or {}) do
        Line(tt, "Station", (l[2] or WHITE) .. l[1] .. "|r")
    end
    for _, s in ipairs(FM.CraftStations(craft)) do
        if not s.have then
            local state
            if s.held > 0 then
                state = "you hold one."
            else
                local f = FM.LatestRecord and FM.LatestRecord(s.key)
                local price = f and FM.Dec(f[2])
                state = price and ("you have none (on the AH from " .. Money(price, nil, RED) .. RED .. ").") or "you have none."
            end
            Note(tt, string_format("Needs %s: %s%s", FM.StationName(s.name), state, FM.StationShortText(s)), RED)
        end
    end
end

-- The note of a Craft row whose material has no price (FRV-424): not on the AH, and no vendor of it opened yet (its
-- price comes from a vendor you open once: Trade Contacts or R.vendorSeen); where QuestieDB names a vendor that sells
-- it to your faction (FM.QuestieSells), that one exists
function FM.NoPriceText(key)
    if FM.QuestieSells and FM.QuestieSells(key) then
        return "No price for " .. Name(key) .. ": it is not listed on the AH, and a vendor sells it: open one once to read its price."
    end
    return "No price for " .. Name(key) .. ": it is not listed on the AH, and no vendor that sells it was opened yet."
end

-- A Craft row's tooltip under its item (Craft, Learn, and a favorite, watch or item whose best use is one): the
-- recipe, Learn it, Materials, the crafting stations you lack, Result per craft, Sell, Market
-- tabId: the tab it is on, for the characters it names there (FRV-622)
function FM.TipCraft(tt, row, tabId)
    FM.TipRecipe(tt, row.craft, row.key, FM.RowCrafters and FM.RowCrafters(row, tabId))
    -- the Bartering line once per tooltip (FRV-452): under Learn it when it wrote it, else under the materials
    local barterShown = row.learned == false and FM.TipLearn(tt, row, tabId == "latest")
    FM.TipMaterials(tt, row, nil, barterShown)
    FM.TipStations(tt, row.craft)
    if row.missing then
        Note(tt, FM.NoPriceText(row.missing), RED)
        return
    end
    FM.TipResult(tt, row, nil, tabId == "learn")
    FM.TipSell(tt, row)
    FM.TipRecord(tt, row)
    FM.TipMarket(tt, row)
end

-- A shared section of a pick's tooltip, where its reasons hold { "s", id } (trade/picks/): its numbers from the
-- pick's row (pick.row; pick.cand.row while the pass still plans) as on Craft, what the plan does from the pick
function FM.TipPickSection(tt, id, pick)
    local row = pick.row or (pick.cand and pick.cand.row)
    if type(row) ~= "table" then return end
    if id == "recipe" then
        FM.TipRecipe(tt, row.craft, row.key, FM.RowCrafters and (FM.RowCrafters(pick, "picks") or FM.RowCrafters(row)))
    elseif id == "materials" then
        FM.TipMaterials(tt, row, pick)
    elseif id == "result" then
        -- a pick counts at the price it lists at (FRV-1022), its row at the row's; one frozen before 1.259 into a risen market
        -- at the price for its units (FRV-784). A wait: listed now
        local countAt = not pick.wait and row.craft and row.parts and (pick.brings and pick.listAt or FM.CountAt(row, pick.listUnits)) or row.sell
        if countAt ~= row.sell then
            local counted = {}
            for k, v in pairs(row) do counted[k] = v end
            counted.sell, counted.payback = countAt, nil
            row = FM.DeriveCraft(counted)
        end
        FM.TipResult(tt, row, pick)
    elseif id == "sell" then
        -- a wait lists at its target price once the price is back (its Why wait says when); a pick into a risen market frozen
        -- before 1.259 over what it counts at (its Price risen line names the numbers)
        local listText
        if pick.countAt then
            listText = Money(pick.listAt) .. GREY .. (pick.listAt > pick.countAt and "  between its week and the cheapest now" or "") .. "|r"
        elseif pick.listAt and pick.listAt ~= row.sell then
            listText = Money(pick.listAt) .. GREY .. (pick.wait and "  the target, once the price is back" or "") .. "|r"
        end
        FM.TipSell(tt, row, listText)
    elseif id == "market" then
        FM.TipMarket(tt, row, pick.demand)
    end
end
