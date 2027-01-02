local _, FM = ...

-- The Profit tab of the market table: your Realized result as a line from 0 with one dot per day, week or month
-- (trade/Performance.lua). Hover a dot for that period: the Realized result so far, the change, what sold, what you
-- bought and the real losses. Left of the character dropdown Realized / Expected (1.134, FRV-474, saved per character
-- like it, Realized on a fresh install): a dot of the Expected result counts the goods put up for sale by then, whenever they
-- sell (trade/ExpectedLine.lua, FRV-1128), the last dot what you have right now and what it should still bring
-- (trade/Expected.lua), with the Realized line thin and grey under it.
-- Until 1.134 the tab's numbers were called "AH result". Daily / Weekly / Monthly sit in the filter row, and at its right end, under the
-- Upgrades tab, the character dropdown (1.69, FRV-231): "All characters" (the default) and every known character of
-- this realm and faction, the logged-in one or not; until 1.68 two buttons, "This character" / "All characters", shown
-- once more than one character had AH logs (1.24, FRV-37). Right of Monthly "Ignore non-profit purchases" (1.130,
-- FRV-467, checked by default, saved per character like the dropdown): only crafting and flipping count, what you
-- bought for your own use leaves the tab (FM.OwnUse in trade/Performance.lua); unchecked, every purchase counts as
-- before, and the title and the footer say so. The drawing is the shared chart of ui/Chart.lua (FRV-76), the price
-- graph's too.

local type = type
local ipairs = ipairs
local math_min = math.min
local math_ceil = math.ceil
local string_format = string.format

local GREY = "|cFF9D9D9D"
local GREEN_RGB = { 0.2, 1, 0.4 }
local RED_RGB = { 1, 0.33, 0.33 }
local GREY_RGB = { 0.62, 0.62, 0.62 }

local HEADER_H = 52 -- the result and what you hold above the chart
local AXIS_H = 18 -- date labels under the chart
local PAD_LEFT, PAD_RIGHT = 84, 18
-- the header's texts end in their own room (FRV-793): what you hold and your gold on the right, the result left of it
local SPLIT_W, HEAD_GAP = 540, 16
local TOP = 3 -- rows per list in a tooltip (all of them with Shift)
local LABEL_RGB = { 1, 0.82, 0 }

local panel
local series -- the series on screen

---------------------------------------------------------------- formatting

local Coins = FM.ChartCoins

local function Signed(copper, plain)
    if copper >= 0.5 then return "+" .. Coins(copper, nil, plain) end
    if copper <= -0.5 then return "-" .. Coins(copper, nil, plain) end
    return Coins(0, nil, plain)
end

-- " (+2.4%)": the percent as trade/Performance.lua words it (a result that is not 0 never reads 0.0%, FRV-216)
local function Percent(pct)
    local text = FM.PerfPercentText(pct)
    return text ~= "" and (" (" .. text .. ")") or ""
end

local function ChangeColor(change)
    if type(change) ~= "number" then return GREY_RGB end
    return change >= 0 and GREEN_RGB or RED_RGB
end

local PeriodTitle, AxisLabel = FM.ChartPeriodTitle, FM.ChartAxisLabel

---------------------------------------------------------------- tooltip

-- The graph's own tooltip with the Realized or Expected result so far in small grey text in its top right corner
local function Tooltip()
    return FM.ChartTooltip("ForeverMarketPerfTooltip")
end

-- A list under a header: the top 3, all of them while Shift is held
local function List(title, list, row, color)
    if #list == 0 then return end
    local c = color or LABEL_RGB
    Tooltip():AddLine(title, c[1], c[2], c[3])
    local all = IsShiftKeyDown and IsShiftKeyDown() -- guide: chart.dot
    local n = all and #list or math_min(#list, TOP)
    for i = 1, n do Tooltip():AddLine("  " .. row(list[i]), 1, 1, 1) end
    if #list > n then Tooltip():AddLine(string_format("  +%d more (hold Shift)", #list - n), 0.62, 0.62, 0.62) end
end

local function Item(e)
    return string_format("%sx %s (%s)", FM.FormatCount(e.qty), e.name, Coins(e.money))
end

-- The Expected view's numbers of the series on screen (FM.PerfExpectedValues), nil in the Realized view
local expected

-- "day", "week", "month": the period before a dot in words
local PERIOD_WORD = { day = "day", week = "week", month = "month" }

-- An item of the last dot's Expected list: "Pristine Scorpid Leggings +18g 39s (50% of one listing)"
local function ExpectedItem(e)
    local name = FM.GetName and FM.GetName(e.key) or e.key
    return string_format("%s %s (%d%% of one listing)", name or e.key, Signed(e.gain), math.floor(e.share * 100 + 0.5))
end

local LOSS_LABEL = { under = "Sold under cost", over = "Paid over the usual price", deposit = "Expired deposit" }

-- The real losses of a period in one list, largest first
local function Losses(p)
    local list = {}
    for kind, label in pairs(LOSS_LABEL) do
        for _, e in ipairs(p.losses[kind]) do list[#list + 1] = { label = label, e = e } end
    end
    table.sort(list, function(a, b)
        if a.e.money ~= b.e.money then return a.e.money > b.e.money end
        return a.e.name < b.e.name
    end)
    return list
end

local function ShowPeriod(owner, p, mode, i)
    local tip = Tooltip()
    tip:SetOwner(owner, "ANCHOR_CURSOR")
    tip:AddLine(PeriodTitle(p, mode), 1, 1, 1)
    -- "+80g 93s 55c since 11/15/2026" in the corner, with room for it next to the date: the Realized result since the
    -- start of tracking, also when the range shown starts later (series.before, FRV-284), the base of the dot's
    -- percent; in the Expected view the Expected result so far (FRV-474)
    local before = series.before or 0
    local value, change, pct = p.value, p.change, p.pct
    if expected then value, change, pct = expected.values[i], expected.changes[i], expected.pcts[i] end
    tip.corner:SetText(Signed(before + value, true) .. " since " .. FM.FormatDate(series.since or p.from))
    tip:SetMinimumWidth(math_ceil(tip.TextLeft1:GetStringWidth() + tip.corner:GetStringWidth() + 40))
    local c = ChangeColor(change)
    tip:AddLine(Signed(change) .. Percent(pct), c[1], c[2], c[3])
    if expected then
        -- what the dot is made of, each part with its change: what sold by then, what the goods put up by then brought
        -- later, and what those still for sale should bring (FRV-1128)
        local word = PERIOD_WORD[mode] or "day"
        local function Part(label, copper, by)
            tip:AddLine(label .. " " .. Signed(copper) .. GREY .. " (" .. Signed(by, true) .. " on the " .. word .. " before)|r",
                1, 1, 1)
        end
        Part("Expected result so far", before + value, change)
        Part("Sold by then", expected.sold[i], expected.soldChanges[i])
        Part("Sold later", expected.later[i], expected.laterChanges[i])
        Part("Still for sale, expected", expected.gains[i], expected.gainChanges[i])
        -- the last dot (live): the items with the largest gain or loss, up to 5
        if i == #series.periods then
            for _, e in ipairs(expected.items) do tip:AddLine("  " .. ExpectedItem(e), 1, 1, 1) end
        end
        -- a past dot moves with them until they are sold
        local units = i < #series.periods and expected.units[i] or 0
        if units > 0 then
            tip:AddLine(string_format("%s %s of this %s %s still for sale: the dot can still move a little", FM.FormatCount(units),
                units == 1 and "item" or "items", word, units == 1 and "is" or "are"), 0.62, 0.62, 0.62)
        end
    end
    List("Sold", p.sold, Item)
    List("Bought", p.bought, Item)
    List("Real losses", Losses(p), function(l)
        return string_format("%s: %sx %s (-%s)", l.label, FM.FormatCount(l.e.qty), l.e.name, Coins(l.e.money))
    end, RED_RGB)
    if #p.sold + #p.bought == 0 and p.lossTotal < 0.5 then
        tip:AddLine("Nothing sold or bought", 0.62, 0.62, 0.62)
    end
    -- numbers on their way (a post's deposit waits for its item's data): these are the last finished ones (FRV-216)
    if series.updating then tip:AddLine("Updating: these are the last finished numbers", 0.62, 0.62, 0.62) end
    tip:Show()
end

---------------------------------------------------------------- drawing

local function SetMode(id)
    FM.GetSettings().perfMode = id
    if FM.RefreshTable then FM.RefreshTable() end
end

-- The character dropdown (FRV-231): "*" = all your characters together, else a character's key
local ALL = "*"
local WHO_W = 190
local WHO_TIP = FM.RowChoice({ tabs = { "perf" }, label = "Character", tip = "Whose result the tab shows. All characters: all your characters of this realm and faction together, where an item one of them buys and another one sells counts as that sale against that purchase, and a mail between them is no loss. One character: its own result alone, from its own posts, purchases and mails; what it holds is read right now for the character you are logged in with, and is the last saved reading for another one." }).tip -- (FRV-1354)

local function SetWho(who)
    if FM.PerfWho() == who then return end
    FM.PerfSetWho(who)
    if FM.RefreshTable then FM.RefreshTable() end
end

-- "Ignore non-profit purchases" (FRV-467): the maintainer's words, then the rule in short
local OWN_LABEL = "Ignore non-profit purchases"
local OWN_TIP = "Ignore items that were purchased for a reason other than making a profit. Includes, but is not limited to: consumables, gear, ammo, poisons, mounts, pets, toys."
local OWN_RULE_TIP = "A purchase counts once any of your characters lists its units again or crafts them into something listed. Consumables, ammo, recipes, mounts and pets not listed within an hour, and other items that leave you without ever being listed, were your own use. Crafting stations always count. Unchecked: every purchase counts."
FM.RowChoice({ tabs = { "perf" }, label = OWN_LABEL, tip = OWN_TIP .. "\n" .. OWN_RULE_TIP }) -- (FRV-1354)

-- Realized / Expected (FRV-474): the ticket's words for each
local VIEW_W, VIEW_GAP = 84, 4
local VIEW_TIP = {
    realized = "Gold your sales actually brought in, after the cut, costs and lost deposits.",
    expected = "The result of the goods you had put up for sale by each day, whenever they sell: what sold counts with what it really brought, what is still for sale with what it should bring (an estimate). The line falls only when something is really lost: sold under cost, a deposit, goods used up.",
}
local VIEW_LABEL = { realized = "Realized", expected = "Expected" }

local function SetView(view)
    if FM.PerfView() == view then return end
    FM.PerfSetView(view)
    if FM.RefreshTable then FM.RefreshTable() end
end

local function SetIgnoreOwn(on)
    if FM.PerfIgnoreOwn() == on then return end
    FM.PerfSetIgnoreOwn(on)
    if FM.RefreshTable then FM.RefreshTable() end
end

local function ShowOwnTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(OWN_LABEL)
    GameTooltip:AddLine(OWN_TIP, 1, 1, 1, true)
    GameTooltip:AddLine(OWN_RULE_TIP .. " " .. FM.FILTER_OWN, GREY_RGB[1], GREY_RGB[2], GREY_RGB[3], true)
    GameTooltip:Show()
end

-- A known character by its key: its entry of FM.Characters, nil for none
local function Character(key)
    for _, c in ipairs(FM.Characters and FM.Characters() or {}) do
        if c.key == key then return c end
    end
    return nil
end

-- "First Surname" in its class color; the key itself for a character nobody knows any more
local function CharacterName(key)
    local c = Character(key)
    return c and FM.CharacterLabel(c) or tostring(key)
end

-- The header's tooltip: where "Held from the AH" and "Gold" come from, and how old they are for a character you are
-- not logged in with
local function ShowSource(self)
    if not series then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:AddLine("Held from the AH and Gold", 1, 1, 1)
    if series.all then
        GameTooltip:AddLine("All your characters together: the character you are logged in with right now, the others from their saved bags, bank and mailbox, and their gold as last recorded (/ffm chars).", 1, 0.82, 0, true)
    elseif series.live then
        GameTooltip:AddLine("Read right now: this is the character you are logged in with.", 1, 0.82, 0, true)
    else
        local age = series.heldT and (FM.FormatAge(math.max(0, FM.Now() - series.heldT)) .. " ago") or "never"
        GameTooltip:AddLine(string_format("%s is not logged in: what it holds is its last saved reading, taken %s. Log in with it for a new one.",
            CharacterName(series.char), age), 1, 0.82, 0, true)
        local c = Character(series.char)
        if c and c.goldT then
            GameTooltip:AddLine("Gold as last recorded, " .. FM.FormatAge(math.max(0, FM.Now() - c.goldT)) .. " ago.", 1, 0.82, 0, true)
        end
    end
    FM.AddCutText(GameTooltip, panel.split, panel.splitNote)
    GameTooltip:Show()
end

local function CreatePanel(parent, geo)
    local p = CreateFrame("Frame", nil, parent)
    p:SetPoint("TOPLEFT", parent, "TOPLEFT", geo.x, geo.y)
    p:SetSize(geo.w, geo.h)
    p.w, p.h = geo.w, geo.h

    -- Daily / Weekly / Monthly in the table's filter row
    p.modes = FM.ChartModeButtons(p, parent, 22, geo.filterY, SetMode)
    -- right of Monthly: "Ignore non-profit purchases" (FRV-467), its tooltip while Shift is held like the table's other
    -- checkboxes (FM.TableTip in ui/Filters.lua)
    local own = FM.TextCheck(p, OWN_LABEL)
    own.label:SetPoint("LEFT", p.modes[FM.PERF_MODE_ORDER[#FM.PERF_MODE_ORDER]], "RIGHT", 14, 0)
    own:SetScript("OnClick", function(self) SetIgnoreOwn(self:GetChecked() and true or false) end)
    FM.TableTip(own, ShowOwnTip, "shift")
    p.own = own
    -- the character dropdown at the row's right end, its right edge under the Upgrades tab's (FRV-231): Blizzard's
    -- dropdown, as the table's other ones; always there, also with one known character
    local who = CreateFrame("DropdownButton", nil, p, "WowStyle1DropdownTemplate")
    who:SetWidth(WHO_W)
    who:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -16, geo.filterY)
    if who.SetupMenu then
        who:SetupMenu(function(_, root)
            local function IsSelected(key) return FM.PerfWho() == key end
            root:CreateRadio("All characters", IsSelected, SetWho, ALL)
            for _, c in ipairs(FM.Characters and FM.Characters() or {}) do
                root:CreateRadio(FM.CharacterLabel(c), IsSelected, SetWho, c.key)
            end
            if FM.ForgetMenu then FM.ForgetMenu(root, FM.RefreshTable) end
        end)
    end
    -- a dropdown's tooltip: while Shift is held, like the table's other inputs (FM.TableTipHook in ui/Filters.lua)
    FM.TableTipHook(who, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Character", 1, 1, 1)
        GameTooltip:AddLine(WHO_TIP .. " " .. FM.FILTER_OWN, 1, 0.82, 0, true)
        GameTooltip:Show()
    end, "shift")
    p.who = who
    -- Realized / Expected right before the dropdown (FRV-474), the selected one lit like the mode buttons
    p.views = {}
    local right = -16 - WHO_W - 10
    for k, view in ipairs({ "expected", "realized" }) do
        local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
        b:SetSize(VIEW_W, 22)
        b:SetText(VIEW_LABEL[view])
        b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", right - (k - 1) * (VIEW_W + VIEW_GAP), geo.filterY)
        b:SetScript("OnClick", function(self) if not self.selected then SetView(view) end end)
        FM.TableTip(b, function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(VIEW_LABEL[view] .. " result")
            GameTooltip:AddLine(VIEW_TIP[view], 1, 1, 1, true)
            GameTooltip:Show()
        end, "shift") -- a button (FRV-937)
        p.views[view] = b
    end

    -- header: the Realized (or Expected) result over the dots shown, what you hold from the AH, your gold
    p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    p.title:SetPoint("TOPLEFT", p, "TOPLEFT", 4, -2)
    p.title:SetText("Realized result")
    p.value = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    p.value:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -4)
    p.change = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    p.change:SetPoint("LEFT", p.value, "RIGHT", 12, 0)
    p.split = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    p.split:SetPoint("TOPRIGHT", p, "TOPRIGHT", -4, -4)
    p.split:SetJustifyH("RIGHT")
    p.splitNote = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall") -- what "Held from the AH" counts, under it
    p.splitNote:SetPoint("TOPRIGHT", p.split, "BOTTOMRIGHT", 0, -2)
    p.splitNote:SetJustifyH("RIGHT")
    p.headW = geo.w - 8 - SPLIT_W - HEAD_GAP
    FM.FitTip(p.title)
    FM.FitTip(p.change)

    -- over the header's right-hand text: where its two numbers come from (the age of another character's reading)
    p.source = CreateFrame("Frame", nil, p)
    p.source:SetPoint("TOPRIGHT", p, "TOPRIGHT", -4, -2)
    p.source:SetSize(SPLIT_W, 28)
    p.source:EnableMouse(true)
    FM.TableTip(p.source, ShowSource, "hover")

    -- the graph's place while no AH purchase, post or sale is logged (FRV-425, FM.PerfEmptyText)
    p.empty = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    p.empty:SetPoint("CENTER", p, "CENTER", 0, 0)
    p.empty:SetWidth(geo.w - 200)
    p.empty:SetWordWrap(true)

    -- the chart under the header, the same size as the panel
    p.chart = FM.CreateChart(p, { w = geo.w, h = geo.h, left = PAD_LEFT, right = PAD_RIGHT, top = HEADER_H + 10,
        bottom = AXIS_H + 8, axisY = AXIS_H }, function(i, owner) FM.PerfHover(i, owner) end)
    return p
end

-- Show the tooltip of dot i (nil = none), the chart's dot under the cursor
function FM.PerfHover(i, owner)
    local p = i and series and series.periods[i]
    if not p then
        Tooltip():Hide()
        return
    end
    ShowPeriod(owner, p, series.mode, i)
end

-- In the graph's place while the logs hold no AH purchase, post or sale of the character shown, or of any of them
-- (FRV-425): what Profit counts, since when it tracks (the first reading of what you hold, when one is saved), and
-- that the graph starts with the first of them
function FM.PerfEmptyText(series)
    local none = series.all and "No purchase, post or sale at the Auction House is logged yet."
        or ("No purchase, post or sale at the Auction House is logged for " .. CharacterName(series.char) .. " yet.")
    local since = ""
    if type(series.heldSince) == "number" then
        since = " since " .. FM.FormatDate(series.heldSince) .. ", when " .. FM.DISPLAY_NAME .. " started tracking"
            .. (series.all and " your characters" or " this character")
    end
    local text = none .. "\n\nProfit shows your Realized result at the Auction House" .. since
        .. ": the money of your sales there after its cut, less what you paid for purchases and deposits, plus what you still hold from it at what it cost you. The graph starts with your first purchase, post or sale at the Auction House."
    -- the Expected view (FRV-474) counts what the items for sale should still bring too
    if FM.PerfView and FM.PerfView() == "expected" then
        text = text .. " Expected counts your goods from the day you put them up for sale, with what they bring or should still bring."
    end
    return text
end

-- What it drew last, as one text (FRV-868): a pass draws the marketplace at its end, mostly with nothing new for this tab. Only
-- what the panel shows is in it: the tooltips read the series itself, which is the newest one all the same
local drawn
local function Render()
    local p = panel
    local mode = FM.GetSettings().perfMode
    if not (FM.PERF_MODES[mode]) then mode = "day" end
    FM.ChartShowMode(p.modes, mode)
    -- all your characters or one of them (FRV-231): the dropdown shows the choice, its list the characters known now
    local who = FM.PerfWho()
    FM.MenuFollow(p.who)
    p.own:SetChecked(FM.PerfIgnoreOwn())
    local view = FM.PerfView()
    FM.ChartShowMode(p.views, view)
    series = FM.PerfSeries(mode, nil, who)
    local periods = series.periods
    -- the Expected view (FRV-474): its values from the series already built
    expected = view == "expected" and FM.PerfExpectedValues(series, who, series.ignoreOwn) or nil
    local total = expected and expected.change or series.change

    -- header: the result over the dots shown, what you hold from the AH and your gold
    local over = GREY .. "over the " .. #periods .. " " .. (mode == "day" and "day" or mode) .. (#periods == 1 and "" or "s")
        .. " shown" .. (series.updating and "  ·  updating..." or "") .. "|r"
    -- unchecked "Ignore non-profit purchases" (FRV-467): the title says that every purchase counts
    local name = VIEW_LABEL[view] .. " result"
    local title = (series.all and (name .. ", all characters") or (name .. ", " .. CharacterName(series.char)))
        .. (series.ignoreOwn and "" or ", every purchase")
    -- another character's numbers are its last saved ones: the second line says so, the tooltip how old they are
    local what = FM.GuideWord("held").text -- the word of the help page (core/Guide.lua, FRV-449)
    if series.all then
        what = "items your characters bought there or crafted from them (at cost) and their auctions' deposits"
    elseif not series.live then
        what = "as last saved for this character: it is not the one you are logged in with"
    end
    -- Expected: what you hold is expected to bring (the last dot's part, FRV-474)
    local bring = ""
    if expected and #periods > 0 then bring = " (expected to bring " .. Signed(expected.gains[#periods]) .. ")" end
    local split = string_format("Held from the AH %s%s  ·  Gold %s",
        series.heldNow and Coins(series.heldNow) or "-", bring, series.goldNow and Coins(series.goldNow) or "-")
    -- nothing logged at the AH yet (FRV-425): what the tab counts in the graph's place, no lone dot at 0
    local quiet = not series.activity
    -- the line's values, and Expected's changes (FRV-474)
    local values, changes = {}, {}
    local shows = { Signed(total), over, title, split, what, quiet and FM.PerfEmptyText(series) or "", view, tostring(total),
        tostring(expected and expected.startGain) }
    for i, per in ipairs(periods) do
        values[i], changes[i] = per.value, expected and expected.changes[i] or per.change
        shows[#shows + 1] = table.concat({ AxisLabel(per, mode), tostring(per.value), tostring(changes[i]),
            tostring(expected and expected.values[i]) }, "=")
    end
    shows = table.concat(shows, "\1")
    if shows == drawn then return end
    drawn = shows

    local c = ChangeColor(total)
    local valueW = FM.FitText(p.value, Signed(total), 220)
    p.value:SetTextColor(c[1], c[2], c[3])
    FM.FitText(p.change, over, p.headW - valueW - 12)
    FM.FitText(p.title, title, p.headW)
    FM.FitText(p.split, split, SPLIT_W)
    FM.FitText(p.splitNote, GREY .. what .. "|r", SPLIT_W)
    p.chart.frame:SetShown(not quiet)
    if quiet then
        if p.chart.hover then p.chart:Hover(nil) end
        p.empty:SetText(FM.PerfEmptyText(series))
        p.empty:Show()
        return
    end
    p.empty:Hide()

    -- the line from 0 at the plot's left edge (green when the range went up, red when down), dots colored by their
    -- change, 0 always in the scale; the y-axis in four equal round steps above 0, the same step under it (FRV-217)
    -- Expected (FRV-474): its line from what was for sale at the start, the Realized line thin and grey under it
    p.chart:Draw({
        values = expected and expected.values or values,
        axis = function(i) return AxisLabel(periods[i], mode) end,
        dotColor = function(i) return ChangeColor(changes[i]) end,
        lineColor = ChangeColor(total),
        startValue = expected and expected.startGain or 0,
        under = expected and { values = values, startValue = 0, color = GREY_RGB, alpha = 0.7 } or nil,
        withZero = true,
        roundSteps = true,
    })
end

-- While numbers are on their way the tab draws again a moment later: the wait ends with the item's data or by itself
local function Again()
    if series and series.updating and panel and panel:IsVisible() and FM.PerfChanged then FM.PerfChanged() end
end

-- Show or hide the tab's panel (geo: where it sits in the table frame); renders when shown
function FM.PerfShow(parent, show, geo)
    if not show then
        if panel then
            panel:Hide()
            drawn = nil
            if panel.chart.hover then panel.chart:Hover(nil) end
        end
        return
    end
    if not panel then panel = CreatePanel(parent, geo) end
    panel:Show()
    Render()
    Again()
end

-- The table's footer line on this tab
function FM.PerfFooter()
    local mode = series and series.mode or "day"
    local per = mode == "week" and "week (Monday on)" or mode == "month" and "month" or "day"
    local parts = { string_format("one dot per %s, the last %d", per, FM.PERF_MODES[mode].count) }
    if series and series.all then
        parts[#parts + 1] = "all your characters together"
    elseif series and series.char then
        parts[#parts + 1] = (Character(series.char) and Character(series.char).name or series.char) .. " alone"
    end
    -- which view (FRV-467): crafting and flipping only, or every purchase
    if series then
        parts[#parts + 1] = series.ignoreOwn and "purchases for your own use left out" or "every purchase, your own use too"
    end
    parts[#parts + 1] = "AH sales, and vendor sales of what you bought there, after the cut, less what the sold units cost you (a vendor's price for what you bought from one) and lost deposits; buying, crafting and posting move gold into items"
    -- the Expected view (FRV-474, FRV-1128): what a dot counts; the grey line is the Realized result
    local view = FM.PerfView and FM.PerfView() or "realized"
    if view == "expected" then
        parts[#parts + 1] = "Expected counts goods from the day you first put them up, with what they brought or should still bring (an estimate); the grey line is the Realized result"
    end
    -- no dots without any AH purchase, post or sale logged (FRV-425): nothing to hover
    local quiet = series and not series.activity
    if not quiet then parts[#parts + 1] = "% = change against the " .. VIEW_LABEL[view] .. " result before the dot" end
    if series and series.heldSince then parts[#parts + 1] = "held items since " .. FM.FormatDate(series.heldSince) end
    if not quiet then parts[#parts + 1] = "hover a dot" end
    return GREY .. table.concat(parts, "  ·  ") .. "|r"
end

-- Gold, bags or gear changed while the tab is open: draw again (at most every 2 seconds; the own-gear check after an
-- equipment change runs a second after it, FRV-93)
local pending = false
local function Changed()
    if pending or not (panel and panel:IsVisible()) then return end
    pending = true
    C_Timer.After(2, function()
        pending = false
        if panel and panel:IsVisible() and FM.RefreshTable then FM.RefreshTable() end
    end)
end
FM.PerfChanged = Changed -- trade/Cost.lua: a post's deposit became known
FM.On("PLAYER_MONEY", Changed)
FM.On("BAG_UPDATE_DELAYED", Changed)
FM.On("PLAYER_EQUIPMENT_CHANGED", Changed)
