local _, FM = ...

-- The price watch on the screen (FRV-145, FRV-146; the logic is trade/Watch.lua):
--   * the dialog "Price watch: <item>" (FM.WatchOpen), built like the Filters dialog (ui/Filters.lua): Drops to, Rises
--     to (each with gold, silver and copper boxes and "usual" / "break-even", which fill them), Changes by (percent,
--     up or down, "and at least"), Under usual (percent), Cheapest of (days), Listed again (FRV-150: no price to type,
--     each with a light grey note of the price it is about now), Min. units, then Save, Remove watch and Pause. One dialog: another item replaces the
--     one shown; Esc closes it. Opened from the row menu of every tab ("Watch item price..." / "Edit price watch..."),
--     the item history's button (FRV-148) and by /ffm watch <item>. "Snipe at 2s 50c" at its right end puts the Drops
--     to price into the sniper (FRV-149, FM.WatchSnipe), as the row menu's entry of the same name does
--   * "Watch price instead" of a sniper row (FRV-149, ui/sniper/List.lua): FM.WatchInsteadOfSnipe
--   * the chat line's links (addon:ForeverFreeMarket:..., LinkTypes.AddOn: Blizzard hands their clicks to EventRegistry's
--     "SetItemRef"): a price opens the item's history, "Watchlist" the marketplace on Items with its Watchlist
--   * the Watchlist of the marketplace (a tab until 1.88, a list of Items since, FRV-328, ui/Database.lua and
--     ui/table/): its columns, rows, status line, footer, empty text and the tooltip's lines (its label and tip are
--     the Items dropdown's, ui/Database.lua), as FM fields. Loaded before ui/table/ (ui/table/Tabs.lua takes
--     FM.WATCH_COLUMNS)

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local string_format = string.format

local NAME = "ForeverMarketWatch"
local PAD = 14
local BOX_X = 112 -- where the boxes of every row start
local WIDTH = 620 -- 500 until 1.166: the helper texts are as large as the labels since (FRV-628)
local COIN = { "|cFFFFD700g|r", "|cFFC7C7CFs|r", "|cFFEDA55Fc|r" }
local GREY, GREEN, RED, WHITE = FM.COLOR.GREY, FM.COLOR.GREEN, "|cFFFF5555", FM.COLOR.WHITE
local HINT = FM.COLOR.HINT
local ORANGE, YELLOW = FM.COLOR.ORANGE, FM.COLOR.YELLOW

local dialog

local function Name(key)
    return FM.GetName(key)
end

-- The item's name in its quality color (FRV-275: the client's, else the saved one)
local function QualityName(key)
    local quality = FM.ItemQuality and FM.ItemQuality(key)
    if type(quality) == "number" and C_Item and C_Item.GetItemQualityColor then
        local ok, _, _, _, hex = pcall(C_Item.GetItemQualityColor, quality)
        if ok and type(hex) == "string" then return "|c" .. hex .. Name(key) .. "|r" end
    end
    return WHITE .. Name(key) .. "|r"
end

-- The cheapest unit of others now: the newest full search of this session (FM.live) when it is newer than the latest
-- snapshot, else the snapshot. price (nil: none listed), whether anything is known
local function CheapestNow(key)
    local r = FM.R()
    local live = (FM.HomeLive("live") or {})[key]
    local snapT = r and type(r.last) == "table" and tonumber(r.last.t) or nil
    if type(live) == "table" and tonumber(live.t) and (not snapT or live.t >= snapT) then
        local first = live.ladder and live.ladder[1]
        return first and first[1] or nil, true
    end
    if not snapT then return nil, false end
    local info = FM.FpView(r.last).Get(key)
    local first = info and info.ladder and info.ladder[1]
    return first and first[1] or nil, true
end

-- The dialog's line under its title, the numbers to go by: "Cheapest now 2s 10c  ·  usual 2s 80c  ·  3 days 2s 05c to
-- 3s 10c" (the usual price and the range only where the item has them)
function FM.WatchInfoText(key, now)
    local cheapest, known = CheapestNow(key)
    local parts = { "Cheapest now " .. (cheapest and FM.WatchMoney(cheapest) or (known and "none listed" or "not scanned yet")) }
    local usual, usualDays, _
    if FM.UsualPrice then usual, _, _, usualDays = FM.UsualPrice(key, now) end
    if usual then parts[#parts + 1] = "usual " .. FM.WatchMoney(usual) .. FM.UsualDaysText(usualDays) end
    -- both returns of the call (a call inside "and" would give only its first one)
    local lo, hi
    if FM.PriceRange3d then lo, hi = FM.PriceRange3d(key, now) end
    if lo and hi then parts[#parts + 1] = "3 days " .. FM.WatchMoney(lo) .. " to " .. FM.WatchMoney(hi) end
    return table.concat(parts, "  ·  "), usual
end

---------------------------------------------------------------- the dialog

-- Gold, silver and copper boxes from x on the row at y; Read() = copper or nil (all empty), Write(copper or nil)
local function MoneyBoxes(w, x, y)
    local m = { boxes = {} }
    local prev
    for i = 1, 3 do
        local b = FM.NumberBox(w, i == 1 and 3 or 2)
        if prev then
            b:SetPoint("LEFT", prev.coin, "RIGHT", 8, 0)
        else
            b:SetPoint("LEFT", w, "TOPLEFT", x, y)
        end
        b.coin = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.coin:SetPoint("LEFT", b, "RIGHT", 2, 0)
        b.coin:SetText(COIN[i])
        b:SetScript("OnEscapePressed", function() w:Hide() end)
        m.boxes[i] = b
        prev = b
    end
    m.last = prev
    function m.Read()
        local total, any = 0, false
        for i, b in ipairs(m.boxes) do
            local n = tonumber(b:GetText() or "")
            if n then
                any = true
                total = total + n * ({ 10000, 100, 1 })[i]
            end
        end
        return any and total or nil
    end
    function m.Write(copper)
        copper = tonumber(copper)
        if not copper then
            for _, b in ipairs(m.boxes) do b:SetText("") end
            return
        end
        copper = math_floor(copper + 0.5)
        local g = math_floor(copper / 10000)
        m.boxes[1]:SetText(g > 0 and tostring(g) or "")
        m.boxes[2]:SetText(tostring(math_floor(copper / 100) % 100))
        m.boxes[3]:SetText(tostring(copper % 100))
    end
    function m.Enabled(on)
        for _, b in ipairs(m.boxes) do
            b:SetEnabled(on)
            b.coin:SetAlpha(on and 1 or 0.5)
        end
    end
    return m
end

-- A tooltip of the dialog: on inputs, checkboxes and the dropdown only while Shift is held, on buttons on hover
-- (FRV-155, FRV-186: FM.TableTip, ui/Filters.lua)
local function Tip(frame, title, text, kind)
    FM.TableTip(frame, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title)
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end, kind or "shift")
end

local function SmallButton(w, label, width, onClick)
    local b = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    b:SetSize(width, 20)
    b:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
end

-- Typing a price or a percent into a condition's boxes checks it
local function CheckOnInput(boxes, check)
    for _, b in ipairs(boxes) do
        b:HookScript("OnTextChanged", function(_, userInput) -- guide: watch.type
            if userInput then check:SetChecked(true) end
        end)
    end
end

-- Drops to / Rises to: the text and its box, the money boxes, "usual" and "break-even"
local function PriceRow(w, label, y, tip)
    local row = { check = FM.TextCheck(w, label) }
    row.check.label:SetPoint("LEFT", w, "TOPLEFT", PAD, y)
    row.money = MoneyBoxes(w, BOX_X, y)
    row.usual = SmallButton(w, "usual", 56, function()
        local usual = FM.UsualPrice and FM.UsualPrice(w.key, FM.Now())
        if usual then
            row.money.Write(usual)
            row.check:SetChecked(true)
        end
    end)
    row.usual:SetPoint("LEFT", row.money.last.coin, "RIGHT", 14, 0)
    row.breakEven = SmallButton(w, "break-even", 84, function()
        local value = FM.PriceBreakEven and FM.PriceBreakEven(w.key)
        if value then
            row.money.Write(value)
            row.check:SetChecked(true)
        end
    end)
    row.breakEven:SetPoint("LEFT", row.usual, "RIGHT", 4, 0)
    Tip(row.check, label, tip)
    for _, b in ipairs(row.money.boxes) do Tip(b, label, tip) end
    Tip(row.usual, "usual", "Fills in the item's usual price: the median of its daily lows of the last 7 days.", "shift")
    Tip(row.breakEven, "break-even", "Fills in the item's break-even, the dashed line of its history: the Min. price of a craft you know, else what you paid for it, else the Min. price of a craft you could learn.", "shift")
    CheckOnInput(row.money.boxes, row.check)
    return row
end

local DROP_TIP = "Met when at least Min. units of others are listed at or under this price (your own auctions never count). It notifies once; then it stays met and silent until a later check finds the price 3% above it."
local RISE_TIP = "Met when fewer than Min. units of others are listed under this price, also when nobody else lists the item. It notifies once; then it stays met and silent until a later check finds the price 3% under it."
local CHANGE_TIP = "Met when the price moved this many percent from the price at the last notification (the first time: the price when you saved the watch), in the direction chosen; with \"and at least\" also by that much. Each notification moves the reference to the price then, so a steady slide notifies once per step."
local UNITS_TIP = "The price that counts is that of the Nth cheapest unit of others: with 20, a single cheap unit does not trip Drops to. Your own auctions never count."
-- the conditions that follow the market by themselves (FRV-150)
local DIP_TIP = "A dip, as the Flip tab calls it: met when the market is at least this many percent under the item's usual price, the one the Flip tab uses (the lower of the median robust price of the last 72 hours and of the 7 days before today; an item needs 24 scans for it). The Flip tab's test decides: the price where a few units of others wait (one cheap unit is no dip), not under usual for over a day already, no flood of listings, for an item sold per auction (no commodity) a price that does not swing; the price that counts (Min. units) must be under it too. It moves with the usual price: no price to type. 25% (the default) is the depth the Flip tab calls a dip. It notifies once; then it stays met and silent until a later check finds the price 3% above the dip price."
-- the feed's snapshots only where its AddOn is installed (FRV-432)
local LOW_TIP = "Met when the price is at or under the lowest price of others of these days: today and the days before it (scans, " .. FM.IfFeed("feed snapshots, ", "") .. "daily rollups and your searches of the item; the data being checked left out). An item with fewer days of data uses the days it has; 1 is today alone. It notifies once; then it stays met and silent until a later check finds the price 3% above that low."
local AGAIN_TIP = "For an item nobody else lists: met when others list it again (at least Min. units of them) after a check found none. It notifies once, and again only after the item was gone and came back."

local function SavePosition(w)
    local left, _, top = FM.WindowEdges(w)
    if left then FM.GetSettings().watchDialogPos = { left, top } end
end

-- Where it was last closed; the first time right of the marketplace, else the screen's center
local function Place(w)
    local pos = FM.GetSettings().watchDialogPos
    if type(pos) == "table" and type(pos[1]) == "number" and type(pos[2]) == "number" then
        FM.WindowPlace(w, "TOPLEFT", "BOTTOMLEFT", pos[1], pos[2])
        return
    end
    local x, y = FM.WindowBeside(w, WIDTH)
    if x then
        FM.WindowPlace(w, "TOPLEFT", "BOTTOMLEFT", x, y)
    else
        FM.WindowPlace(w, "CENTER", "CENTER", 0, 0)
    end
end

-- The spec of the dialog's inputs, or nil and what is missing
local function ReadSpec(w)
    local spec = { n = math_max(1, tonumber(w.units:GetText() or "") or 1), cd = w.dir }
    if w.drop.check:GetChecked() then
        spec.d = w.drop.money.Read()
        if not spec.d or spec.d <= 0 then return nil, "Enter the price of Drops to." end
    end
    if w.rise.check:GetChecked() then
        spec.u = w.rise.money.Read()
        if not spec.u or spec.u <= 0 then return nil, "Enter the price of Rises to." end
    end
    if w.change.check:GetChecked() then
        spec.c = tonumber(w.change.pct:GetText() or "")
        if not spec.c or spec.c <= 0 then return nil, "Enter the percent of Changes by." end
        spec.cm = w.change.money.Read()
    end
    if w.dip.check:GetChecked() then
        spec.b = tonumber(w.dip.box:GetText() or "")
        local range = FM.WATCH_RANGE.b
        if not spec.b or spec.b < range[1] or spec.b > range[2] then return nil, "Under usual: enter 1 to 99 percent." end
    end
    if w.low.check:GetChecked() then
        spec.y = tonumber(w.low.box:GetText() or "")
        local range = FM.WATCH_RANGE.y
        if not spec.y or spec.y < range[1] or spec.y > range[2] then return nil, "Cheapest of: enter 1 to " .. range[2] .. " days." end
    end
    if w.again.check:GetChecked() then spec.a = true end
    if not (spec.d or spec.u or spec.c or spec.b or spec.y or spec.a) then return nil, "Check at least one condition." end
    return spec
end

-- The light grey notes of the conditions without a price (FRV-150): the price each is about now, from the boxes as typed.
-- Under usual names the dip price, not a price that meets it alone: the Flip tab's dip test decides (the price where a
-- few units wait, a fresh dip, no flood, an item's steady price), so the last check's reason it saw no dip follows
local function MarketNotes(w, now)
    local pct = tonumber(w.dip.box:GetText() or "")
    local usual = FM.WatchUsual and FM.WatchUsual(w.key, now)
    if not usual then
        w.dip.note:SetText(HINT .. "no usual price yet: it needs 24 scans of the item|r")
    elseif pct and pct > 0 and pct < 100 then
        local watch = FM.WatchOf(w.key)
        local why = watch and watch.b and watch.dw
        w.dip.note:SetText(HINT .. "Flip's usual " .. FM.WatchMoney(usual) .. ": a dip at " .. FM.WatchMoney(usual * (1 - pct / 100))
            .. " or less where a few units wait" .. (why and (" (now no dip: " .. why .. ")") or "") .. "|r")
    else
        w.dip.note:SetText(HINT .. "Flip's usual " .. FM.WatchMoney(usual) .. "|r")
    end
    local days = tonumber(w.low.box:GetText() or "")
    local low = days and days >= 1 and FM.WatchLow and FM.WatchLow(w.key, days, now + 60, now) or nil
    w.low.note:SetText(HINT .. (low and ("their low " .. FM.WatchMoney(low)) or "no prices of those days yet") .. "|r")
end

local function Refresh(w)
    local key = w.key
    if not key then return end
    local watch = FM.WatchOf(key)
    w.title:SetText("Price watch: " .. QualityName(key))
    -- the numbers to go by: the cheapest unit of others now, the usual price, the range of the last 3 days
    local now = FM.Now()
    local info, usual = FM.WatchInfoText(key, now)
    w.info:SetText(info)
    MarketNotes(w, now)
    local breakEven = FM.PriceBreakEven and FM.PriceBreakEven(key)
    for _, row in ipairs({ w.drop, w.rise }) do
        row.usual:SetEnabled(usual ~= nil)
        row.breakEven:SetShown(breakEven ~= nil) -- only where the item has one
    end
    local n = math_max(1, tonumber(w.units:GetText() or "") or 1)
    w.unitsNote:SetText(HINT .. (n > 1 and string_format("the price of the %s cheapest unit of others", n == 2 and "2nd" or n == 3 and "3rd" or (n .. "th"))
        or "the price of the cheapest unit of others") .. "|r")
    w.remove:SetEnabled(watch ~= nil)
    w.pause:SetEnabled(watch ~= nil)
    w.pause:SetText(watch and watch.p and "Resume" or "Pause")
    -- "Snipe at <Drops to>" (FRV-149): the price in the Drops to boxes, only for an item the sniper takes
    if w.snipe then
        local price = w.drop.check:GetChecked() and w.drop.money.Read() or nil
        local can = price and price > 0 and FM.WatchSnipeable and FM.WatchSnipeable(key)
        w.snipe:SetShown(can and true or false)
        if can then w.snipe:SetText("Snipe at " .. FM.WatchMoney(price)) end
    end
    local count = FM.WatchCount()
    local full = not watch and count >= FM.WATCH_MAX
    w.save:SetEnabled(not full)
    if full then
        w.note:SetText(RED .. string_format("At most %d price watches per realm and faction: remove one first (Items > Watchlist lists them).", FM.WATCH_MAX) .. "|r")
    elseif w.problem then
        w.note:SetText(RED .. w.problem .. "|r")
    elseif watch then
        w.note:SetText(HINT .. "Now: " .. FM.WatchState(watch, now, key) .. "|r")
    else
        w.note:SetText(HINT .. "Not watched yet. A watch notifies in the chat after " .. FM.IfFeed("deep scans, feed imports and searches", "deep scans and searches") .. ".|r")
    end
end

-- The inputs from the saved watch, or a new watch's start: Drops to checked and empty (never the price now: a watch at
-- the current price is met at once), the change and min. units of the settings
local function Fill(w)
    local watch = FM.WatchOf(w.key)
    local s = FM.GetSettings()
    w.problem = nil
    w.drop.check:SetChecked(watch == nil or watch.d ~= nil)
    w.drop.money.Write(watch and watch.d)
    w.rise.check:SetChecked(watch ~= nil and watch.u ~= nil)
    w.rise.money.Write(watch and watch.u)
    w.change.check:SetChecked(watch ~= nil and watch.c ~= nil)
    w.change.pct:SetText(tostring(watch and watch.c or s.watchChangePct or 10))
    w.change.money.Write(watch and watch.cm)
    w.dir = watch and watch.cd or "both"
    if w.change.dd.GenerateMenu then w.change.dd:GenerateMenu() end
    -- the conditions without a price (FRV-150): off for a new watch, their boxes at the defaults
    w.dip.check:SetChecked(watch ~= nil and watch.b ~= nil)
    w.dip.box:SetText(tostring(watch and watch.b or FM.WATCH_DIP_PCT))
    w.low.check:SetChecked(watch ~= nil and watch.y ~= nil)
    w.low.box:SetText(tostring(watch and watch.y or FM.WATCH_LOW_DAYS))
    w.again.check:SetChecked(watch ~= nil and watch.a == true)
    w.units:SetText(tostring(watch and watch.n or s.watchMinUnits or 1))
end

-- A condition without a price (FRV-150): its checkbox, a box of digits with its unit after it (digits nil: no box) and
-- a light grey note right of them, up to three lines in the row's middle (FRV-628)
local function MarketRow(w, label, y, digits, unit, tip)
    local row = { check = FM.TextCheck(w, label) }
    row.check.label:SetPoint("LEFT", w, "TOPLEFT", PAD, y)
    Tip(row.check, label, tip)
    local anchor = row.check -- the checkbox sits right of its text (FM.TextCheck): a note without a box starts after it
    if digits then
        row.box = FM.NumberBox(w, digits)
        row.box:SetPoint("LEFT", w, "TOPLEFT", BOX_X, y)
        row.box:SetScript("OnEscapePressed", function() w:Hide() end)
        row.box:HookScript("OnTextChanged", function() if w.key and w.dip and w.low then MarketNotes(w, FM.Now()) end end)
        Tip(row.box, label, tip)
        CheckOnInput({ row.box }, row.check)
        row.unit = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.unit:SetPoint("LEFT", row.box, "RIGHT", 2, 0)
        row.unit:SetText(unit)
        anchor = row.unit
    end
    row.note = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.note:SetPoint("LEFT", anchor, "RIGHT", 12, 0)
    row.note:SetPoint("RIGHT", w, "RIGHT", -PAD, 0)
    row.note:SetJustifyH("LEFT")
    if row.note.SetMaxLines then row.note:SetMaxLines(3) end -- the room its row has; a longer one is cut, whole in its tooltip
    FM.FitTip(row.note)
    return row
end

local function Save(w)
    local key = w.key
    local spec, why = ReadSpec(w)
    if not spec then
        w.problem = why
        Refresh(w)
        return
    end
    local ok, err = FM.WatchSave(key, spec, FM.Now())
    if not ok then
        w.problem = err == "limit" and string_format("At most %d price watches per realm and faction.", FM.WATCH_MAX)
            or "Check at least one condition."
        Refresh(w)
        return
    end
    FM.Print("Price watch saved: " .. Name(key) .. ",", FM.WatchLabel(FM.WatchOf(key)))
    w:Hide()
    -- checked at once against the newest data: a watch met already says so now
    FM.WatchCheckNow(key)
    FM.WatchChanged()
end

local function Create()
    local w = CreateFrame("Frame", NAME, UIParent, "TooltipBackdropTemplate")
    w:Hide()
    dialog = w
    if FM.OpaqueBack then FM.OpaqueBack(w) end
    w:SetSize(WIDTH, 360) -- 238 until FRV-150's three rows, 328 until FRV-628's larger helper texts
    w:SetMovable(true)
    w:EnableMouse(true)
    w:SetClampedToScreen(true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
    w:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition(self)
    end)
    w:SetScript("OnHide", function(self)
        if self:IsShown() then return end -- out of sight with the whole UI (Alt+Z)
        SavePosition(self)
    end)
    local close = CreateFrame("Button", nil, w, "UIPanelCloseButtonNoScripts")
    close:SetPoint("TOPRIGHT", w, "TOPRIGHT", -3, -3)
    close:SetScript("OnClick", function() w:Hide() end)
    w.title = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    w.title:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, -11)
    w.title:SetPoint("RIGHT", close, "LEFT", -4, 0)
    w.title:SetJustifyH("LEFT")
    w.title:SetWordWrap(false) -- (cut at the X, whole in its tooltip: FRV-793)
    FM.FitTip(w.title)
    w.info = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.info:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, -32)
    w.info:SetPoint("RIGHT", w, "RIGHT", -PAD, 0)
    w.info:SetJustifyH("LEFT")
    w.info:SetWordWrap(false)
    FM.FitTip(w.info)

    w.drop = PriceRow(w, "Drops to", -66, DROP_TIP)
    w.rise = PriceRow(w, "Rises to", -96, RISE_TIP)
    -- the Snipe button follows the Drops to price as it is typed (FRV-149)
    for _, b in ipairs(w.drop.money.boxes) do b:HookScript("OnTextChanged", function() Refresh(w) end) end
    w.drop.check:HookScript("OnClick", function() Refresh(w) end)

    -- Changes by [10] % [up or down] and at least [g] [s] [c]
    local change = { check = FM.TextCheck(w, "Changes by") }
    change.check.label:SetPoint("LEFT", w, "TOPLEFT", PAD, -126)
    change.pct = FM.NumberBox(w, 3)
    change.pct:SetPoint("LEFT", w, "TOPLEFT", BOX_X, -126)
    change.pct:SetScript("OnEscapePressed", function() w:Hide() end)
    change.sign = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    change.sign:SetPoint("LEFT", change.pct, "RIGHT", 2, 0)
    change.sign:SetText("%")
    change.dd = CreateFrame("DropdownButton", nil, w, "WowStyle1DropdownTemplate")
    change.dd:SetWidth(104)
    change.dd:SetPoint("LEFT", change.sign, "RIGHT", 10, 0)
    if change.dd.SetupMenu then
        change.dd:SetupMenu(function(_, root)
            local function IsSelected(value) return w.dir == value end
            local function SetSelected(value)
                w.dir = value
                change.check:SetChecked(true)
            end
            for _, dir in ipairs(FM.WATCH_DIRS) do root:CreateRadio(FM.WATCH_DIR_TEXT[dir], IsSelected, SetSelected, dir) end
        end)
    end
    change.least = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    change.least:SetPoint("LEFT", change.dd, "RIGHT", 10, 0)
    change.least:SetText("and at least")
    change.money = MoneyBoxes(w, 0, 0)
    change.money.boxes[1]:ClearAllPoints()
    change.money.boxes[1]:SetPoint("LEFT", change.least, "RIGHT", 8, 0)
    Tip(change.check, "Changes by", CHANGE_TIP)
    Tip(change.pct, "Changes by", CHANGE_TIP)
    FM.TableTipHook(change.dd, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Direction")
        GameTooltip:AddLine("Up or down (default): either way. Up: only a rise. Down: only a fall.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift")
    for _, b in ipairs(change.money.boxes) do
        Tip(b, "and at least", "Optional: the price must also have moved by at least this much (both must hold). Empty: the percent alone.")
    end
    CheckOnInput({ change.pct }, change.check)
    CheckOnInput(change.money.boxes, change.check)
    w.change = change

    -- Under usual [25] %, Cheapest of [7] days, Listed again (FRV-150), each with what it is met at now
    -- the note of Under usual is the long one: room for its lines above and below
    w.dip = MarketRow(w, "Under usual", -162, 2, "%", DIP_TIP)
    w.low = MarketRow(w, "Cheapest of", -198, 2, "days", LOW_TIP)
    w.again = MarketRow(w, "Listed again", -228, nil, nil, AGAIN_TIP)
    w.again.note:SetText(HINT .. "when others list it again after none were|r")

    -- Min. units [  1]  the price of the cheapest unit of others
    local unitsLabel = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    unitsLabel:SetPoint("LEFT", w, "TOPLEFT", PAD, -262)
    unitsLabel:SetText("Min. units")
    w.units = FM.NumberBox(w, 3)
    w.units:SetPoint("LEFT", w, "TOPLEFT", BOX_X, -262)
    w.units:SetScript("OnEscapePressed", function() w:Hide() end)
    w.units:HookScript("OnTextChanged", function() Refresh(w) end)
    Tip(w.units, "Min. units", UNITS_TIP)
    w.unitsNote = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.unitsNote:SetPoint("LEFT", w.units, "RIGHT", 10, 0)
    w.unitsNote:SetPoint("RIGHT", w, "RIGHT", -PAD, 0)
    w.unitsNote:SetJustifyH("LEFT")
    w.unitsNote:SetWordWrap(false)
    FM.FitTip(w.unitsNote)

    -- a missing value, the limit, or the watch's state now
    w.note = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.note:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, -284)
    w.note:SetPoint("RIGHT", w, "RIGHT", -PAD, 0)
    w.note:SetJustifyH("LEFT")

    w.save = SmallButton(w, "Save", 90, function() Save(w) end)
    w.save:SetHeight(22)
    w.save:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", PAD, 12)
    w.remove = SmallButton(w, "Remove watch", 116, function()
        local key = w.key
        FM.WatchRemove(key)
        FM.Print("Price watch removed:", Name(key))
        w:Hide()
        FM.WatchChanged()
    end)
    w.remove:SetHeight(22)
    w.remove:SetPoint("LEFT", w.save, "RIGHT", 8, 0)
    w.pause = SmallButton(w, "Pause", 90, function()
        local key = w.key
        local watch = FM.WatchOf(key)
        if not watch then return end
        local paused = not watch.p
        FM.WatchSetPaused(key, paused)
        FM.Print(paused and "Price watch paused:" or "Price watch resumed:", Name(key))
        if not paused then FM.WatchCheckNow(key) end
        FM.WatchChanged()
    end)
    w.pause:SetHeight(22)
    w.pause:SetPoint("LEFT", w.remove, "RIGHT", 8, 0)
    -- "Snipe at 2s 50c" at the right end (FRV-149): the Drops to price as the sniper's buyout; the dialog stays open, the
    -- watch is saved only by Save
    w.snipe = SmallButton(w, "Snipe", 150, function()
        local price = w.drop.check:GetChecked() and w.drop.money.Read() or nil
        if price and price > 0 then FM.WatchSnipe(w.key, price) end
    end)
    w.snipe:SetHeight(22)
    w.snipe:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -PAD, 12)
    w.snipe:Hide()
    Tip(w.snipe, "Snipe at this price", "Puts the item into the sniper with the price of Drops to as its buyout, or sets that buyout when the sniper has it already (a paused one snipes again); its max. units and what it bought stay. An item without max. units asks for them first (Settings > Sniper > Max units).", "shift")
    Tip(w.save, "Save", "Saves the watch and checks it at once against the newest prices; after that, after every " .. FM.IfFeed("deep scan, feed import and search", "deep scan and search") .. " of the item. One chat line per check, at most one per watch in the quiet time (settings).", "shift")
    Tip(w.pause, "Pause", "A paused watch stays in the list and keeps its price current, but is never met and says nothing until you resume it.", "shift")

    tinsert(UISpecialFrames, NAME) -- guide: window.esc
    if FM.LayerRegister then FM.LayerRegister(w, "market", false, Place) end
    return w
end

-- The dialog of an item (another item replaces the one shown). Not while the marketplace is off (FRV-253)
function FM.WatchOpen(key)
    if FM.MarketEnabled and not FM.MarketEnabled() then
        FM.PrintPartOff("market")
        return
    end
    if type(key) ~= "string" or key == "" then return end
    local w = dialog or Create()
    local opening = not w:IsShown()
    w.key = key
    Fill(w)
    Refresh(w)
    if opening then
        Place(w)
        w:Show()
    end
    if FM.LayerShown then FM.LayerShown(w) else w:Raise() end
end

-- A watch saved, paused, removed or checked: the marketplace and the dialog show it at once
function FM.WatchChanged()
    if FM.RefreshTable then FM.RefreshTable() end
    if dialog and dialog:IsShown() then Refresh(dialog) end
end

-- "Watch price instead" on a sniper row (FRV-149): its snipe paused, a Drops to at its buyout (trade/Watch.lua
-- FM.WatchFromSnipe), checked at once against the newest prices like a watch saved in the dialog
function FM.WatchInsteadOfSnipe(key)
    if FM.MarketEnabled and not FM.MarketEnabled() then
        FM.PrintPartOff("market")
        return false
    end
    local ok, why = FM.WatchFromSnipe(key, FM.Now())
    if not ok then
        FM.PrintError("Failed to watch " .. Name(key) .. ": " .. (why == "limit"
            and string_format("at most %d price watches per realm and faction.", FM.WATCH_MAX) or "it has no buyout in the sniper."))
        return false
    end
    FM.Print("Watching " .. Name(key) .. " instead of sniping it (paused):", FM.WatchLabel(FM.WatchOf(key)))
    FM.WatchCheckNow(key)
    FM.WatchChanged()
    return true
end

---------------------------------------------------------------- the chat line's links

-- addon:ForeverFreeMarket:history:<key> opens the item's history, addon:ForeverFreeMarket:watchlist Items with its Watchlist
function FM.WatchLinkClicked(link)
    if type(link) ~= "string" or FM.IsSecret(link) then return end
    local what, key = link:match("^addon:ForeverFreeMarket:(%a+):?(.*)$")
    if what == "history" and key ~= "" and FM.ShowPriceGraph then
        FM.ShowPriceGraph(key)
    elseif what == "watchlist" and FM.OpenTable then
        FM.OpenTable("watch")
    end
end

if EventRegistry and EventRegistry.RegisterCallback then
    -- every owner's callback sees every addon: link (docs/forever-api-notes.md); this table is ours
    local owner = {}
    EventRegistry:RegisterCallback("SetItemRef", function(_, link) FM.WatchLinkClicked(link) end, owner) -- guide: chat.history, chat.watchlist
end

---------------------------------------------------------------- the Watchlist, a list of Items (FRV-146, FRV-328)

local CHEAPEST_TIP = "Cheapest now: the price that counts for the watch, of the last check: the Nth cheapest unit of others (Min. units). In brackets the units of others at or under the price of Drops to."
local USUAL_TIP = "Usual: the median of the item's daily lows of the last 7 days."
local STATE_TIP = "State: met (and when), how far the price is from the nearest condition, sniped (the sniper snipes the item, so its Drops to stays silent), done (the sniper bought its max. units), or paused. Met watches are at the top."

-- A met watch's cells in green
local function Shade(r, text)
    return r.met and (GREEN .. text:gsub("|r", "|r" .. GREEN) .. "|r") or text
end

local function CheapestCell(r)
    local w = r.watch
    if w.pr == nil then return GREY .. "-|r" end
    if w.pr == false then return Shade(r, GREY .. "none listed|r") end
    local text = FM.WatchMoney(w.pr)
    if w.d and tonumber(w.un) and w.un > 0 then text = text .. GREY .. " (" .. FM.FormatCount(w.un) .. ")|r" end
    return Shade(r, text)
end

FM.WATCH_COLUMNS = {
    { title = "Item", width = 236, align = "LEFT", text = function(r) return FM.TableNameCell(r) end,
        sort = function(r) return Name(r.key) end },
    { title = "Watch", width = 220, align = "LEFT", text = function(r) return Shade(r, FM.WatchLabel(r.watch)) end,
        sort = function(r) return FM.WatchLabel(r.watch) end },
    { title = "Cheapest now", tip = CHEAPEST_TIP, width = 128, text = CheapestCell,
        sort = function(r) return r.watch.pr or nil end },
    { title = "Usual", tip = USUAL_TIP, width = 90, text = function(r) return FM.MoneyShort(r.usual) end,
        sort = function(r) return r.usual end },
    { title = "On AH", tip = FM.GuideWordTip("onAH"), width = 80,
        text = function(r) return FM.TableOnAH(r) end, sort = function(r) return r.qty end },
    { title = "State", tip = STATE_TIP, width = 150, align = "LEFT", asc = true,
        text = function(r) return r.met and (GREEN .. r.state .. "|r") or (r.paused and (GREY .. r.state .. "|r") or r.state) end,
        sort = function(r) return r.rank end },
}

-- The keys of every watch, as a set (ui/table/Rows.lua makes their rows with Favorites' builder: the best use of each)
function FM.WatchSet()
    local set = {}
    local r = FM.R()
    for key, w in pairs(r and type(r.watchlist) == "table" and r.watchlist or {}) do
        if type(w) == "table" then set[key] = true end
    end
    return set
end

-- The tab's rows: Favorites' rows of the watched items with the watch, its state, the usual price and the order of
-- the State column (met first, newest first; then quiet, then by how near a condition is; none listed, new, paused)
function FM.WatchTabRows(rows)
    local now = FM.Now()
    for _, row in ipairs(rows or {}) do
        local w = FM.WatchOf(row.key) or {}
        row.watch = w
        local state, kind = FM.WatchState(w, now, row.key)
        row.state, row.paused = state, kind == "paused"
        row.met = kind == "met"
        row.usual = FM.UsualPrice and FM.UsualPrice(row.key, now) or nil
        if kind == "met" then
            row.rank = -1 + 1 / math_max(1, (FM.WatchMetAt(w) or 1))
        elseif kind == "quiet" then
            row.rank = 0
        elseif kind == "far" then
            row.rank = 1 + math.min(9, tonumber(state:match("(%d+)%%")) or 9)
        elseif kind == "new" then
            row.rank = 20
        elseif kind == "sniped" or kind == "done" then
            row.rank = 25 -- its Drops to held by the sniper (FRV-149)
        else
            row.rank = 30
        end
    end
    return rows
end

-- The status line on this tab: when the prices were checked and from where
function FM.WatchStatusText()
    local newest, source
    local r = FM.R()
    for _, w in pairs(r and type(r.watchlist) == "table" and r.watchlist or {}) do
        if type(w) == "table" and tonumber(w.ct) and (not newest or w.ct > newest) then newest, source = w.ct, w.cs end
    end
    if not newest then return GREY .. "not checked yet|r" end -- its tooltip says what checks them
    local age = FM.WatchAge(FM.Now() - newest)
    local text = age == "a moment ago" and "checked just now" or ("checked " .. age)
    return GREY .. text .. (source == "feed" and " (feed)" or source == "search" and " (search)" or " (deep scan)") .. "|r"
end

-- The footer's text: "5 watched  ·  2 met"; with more rows than the window shows, the range first (how to add a watch:
-- the Items tab's tooltip, FRV-27)
function FM.WatchFooterText(first, last, total)
    local n, met = FM.WatchCount()
    local text = total > 0 and last - first + 1 < total and string_format("%d-%d of %d  ·  ", first, last, total) or ""
    return text .. string_format("%d watched  ·  %d met", n, met)
end

function FM.WatchEmptyText()
    if FM.WatchCount() == 0 then
        return "No items on your Watchlist yet: right-click a row in any tab > Watch item price..., or " .. FM.SLASH_COMMAND .. " watch <item>."
    end
    return "No watch matches the search."
end

-- The row tooltip's own section (ui/table/Tooltips.lua passes its Header and Line): what the Watch, State and
-- Cheapest now columns do not show (FRV-551), its heading only while a line follows
function FM.WatchTooltipLines(row, Header, Line)
    local w = row.watch
    if type(w) ~= "table" then return end
    local lines = {}
    local function Add(label, value) lines[#lines + 1] = { label, value } end
    if w.pr ~= nil and w.ct then
        Add("Checked", FM.WatchAge(FM.Now() - w.ct) .. GREY .. "  " .. (w.cs == "feed" and "feed" or w.cs == "search" and "search" or "deep scan") .. "|r")
    end
    if w.c and tonumber(w.ref) then Add("Changes from", FM.WatchMoney(w.ref)) end
    -- the conditions that follow the market (FRV-150): the usual price and the low of the last check
    local dip = FM.WatchDipPrice and FM.WatchDipPrice(w)
    if w.b and dip then Add("Flip's usual", FM.WatchMoney(w.us) .. GREY .. "  (dip at " .. FM.WatchMoney(dip) .. ")|r") end
    if w.b and w.dw then Add("No dip", w.dw) end
    if w.y and tonumber(w.lo) then Add("Low of " .. w.y .. (w.y == 1 and " day" or " days"), FM.WatchMoney(w.lo)) end
    if #lines == 0 then return end
    Header("Price watch")
    for _, l in ipairs(lines) do Line(l[1], l[2]) end
end
