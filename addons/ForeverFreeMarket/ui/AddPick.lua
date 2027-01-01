local _, FM = ...

-- The row menu's two dialogs (their numbers: trade/AddPick.lua; the pick they show: FM.PickPreview in trade/calc/Light.lua):
--   * "Add item to Picks..." (Craft, Learn, Flip and Items rows, FRV-381) and "Edit pick..." (a pick added this way, on
--     Picks): Amount (the plan's own number at first, 1 at least), one line per material (an AH material with its max
--     price in gold, silver and copper boxes, prefilled with the "up to" of Picks' plan for that amount; what you hold,
--     a vendor's and a crafted material read-only, a crafted one with its own materials under it; last its crafting
--     stations, read-only, FRV-740), a live line (gold
--     needed, profit per item and in %, red at 0 or less), Cancel and Confirm: a set pick with your max prices
--     (FM.AddSetPick)
--   * "Snipe materials..." (a Flip row: "Snipe this item...", FRV-382): Amount (items to make), per AH material (and the
--     crafting station its plan buys, FRV-740) the units
--     still missing and its max price (the same prefill), "Needs <gold> · sniper budget left today <gold>", Cancel and
--     Confirm (greyed with why: over the budget left today, nothing left to buy): each material into the sniper with its
--     price, its units added to what it holds (FM.SnipeFromPlan)
-- One dialog: another item replaces the one shown; Esc closes it

local type = type
local ipairs = ipairs
local pairs = pairs
local next = next
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local string_format = string.format

local NAME = "ForeverMarketAddPick"
local PAD = 14
local WIDTH = 660 -- 540 until 1.166: the helper texts are as large as the labels since (FRV-628)
local LINE_H = 28
local LINES_Y = -126 -- where the first material line is
local BOX_X = 268 -- where a material's price boxes start
local COIN = { "|cFFFFD700g|r", "|cFFC7C7CFs|r", "|cFFEDA55Fc|r" }
local HINT, WHITE, ORANGE = FM.COLOR.HINT, FM.COLOR.WHITE, FM.COLOR.ORANGE
local RED = "|cFFFF5555"

local dialog

local function Name(key)
    return FM.GetName(key)
end

local function Count(n)
    return FM.FormatCount(n)
end

local function Money(copper)
    return FM.FormatMoney(math_floor((tonumber(copper) or 0) + 0.5))
end

-- The item's name in its quality color (as the price watch's dialog)
local function QualityName(key)
    local quality = FM.ItemQuality and FM.ItemQuality(key)
    if type(quality) == "number" and C_Item and C_Item.GetItemQualityColor then
        local ok, _, _, _, hex = pcall(C_Item.GetItemQualityColor, quality)
        if ok and type(hex) == "string" then return "|c" .. hex .. Name(key) .. "|r" end
    end
    return WHITE .. Name(key) .. "|r"
end

-- A tooltip on hover (buttons) or while Shift is held (inputs: FRV-186, FM.TableTip)
local function Tip(frame, title, text, kind)
    FM.TableTip(frame, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(type(title) == "function" and title(self) or title)
        local body = type(text) == "function" and text(self) or text
        if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
        GameTooltip:Show()
    end, kind or "shift")
end

-- Gold, silver and copper boxes on a material's line (BOX_X on); Read() = copper or nil (all empty), Write(copper or nil)
local function MoneyBoxes(w, line, onEdit)
    local m = { boxes = {} }
    local prev
    for i = 1, 3 do
        local b = FM.NumberBox(line, i == 1 and 3 or 2)
        if prev then
            b:SetPoint("LEFT", prev.coin, "RIGHT", 8, 0)
        else
            b:SetPoint("LEFT", line, "LEFT", BOX_X, 0)
        end
        b.coin = line:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.coin:SetPoint("LEFT", b, "RIGHT", 2, 0)
        b.coin:SetText(COIN[i])
        b:SetScript("OnEscapePressed", function() w:Hide() end)
        -- only what you type is yours: a prefill written by the dialog is not
        b:HookScript("OnTextChanged", function(_, userInput) if userInput then onEdit() end end)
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
    function m.Shown(on)
        for _, b in ipairs(m.boxes) do
            b:SetShown(on)
            b.coin:SetShown(on)
        end
    end
    function m.Typing()
        for _, b in ipairs(m.boxes) do
            if b:HasFocus() then return true end
        end
        return false
    end
    return m
end

local Update

-- A change you typed: the pick is judged again a moment later (not at every key)
local function Later(w)
    w.token = (w.token or 0) + 1
    local token = w.token
    C_Timer.After(0.3, function()
        if w.token == token and w:IsShown() then Update(w) end
    end)
end

-- The line of a material, made the first time it is needed and kept by its key
local function LineOf(w, key)
    local line = w.lines[key]
    if line then return line end
    line = CreateFrame("Frame", nil, w)
    line:SetSize(WIDTH - 2 * PAD, LINE_H)
    line.name = line:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    line.name:SetPoint("LEFT", line, "LEFT", 0, 0)
    line.name:SetWidth(BOX_X - 6)
    line.name:SetJustifyH("LEFT")
    line.name:SetWordWrap(false)
    FM.FitTip(line.name)
    line.money = MoneyBoxes(w, line, function()
        -- your max price: kept while the boxes hold one, an emptied one gets the plan's again
        w.caps[key] = line.money.Read()
        Later(w)
    end)
    line.note = line:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    line.note:SetJustifyH("LEFT")
    line.note:SetWordWrap(true)
    if line.note.SetMaxLines then line.note:SetMaxLines(2) end -- a line's height holds two
    FM.FitTip(line.note)
    for _, b in ipairs(line.money.boxes) do
        Tip(b, function() return Name(key) .. ": max. price" end, "The most the pick pays for one unit on the AH. Prefilled with "
            .. "the price Picks' plan buys it up to for this amount; its buy step and the sniper go by it. Empty it for the plan's "
            .. "price again.")
    end
    w.lines[key] = line
    return line
end

-- A material line of "Add item to Picks...": an AH material with its max price boxes and what it buys, the others read
-- only. Returns whether it has boxes
local function PickLine(w, line, l)
    if l.station then -- a crafting station (FRV-740) or a material of it (FRV-1064): the plan's price, no max price of yours
        line.note:SetText((l.color or HINT) .. l.text .. "|r")
        return false
    end
    local bits = {}
    local more = (l.more or 0) > 0 and string_format(", %s more for the %s", Count(l.more), l.moreFor) or "" -- (FRV-1064)
    if l.ah > 0 then
        bits[#bits + 1] = string_format("buys %s", Count(l.ah))
        if l.held > 0 then bits[#bits + 1] = string_format("%s yours", Count(l.held)) end
        if (l.vendor or 0) > 0 then bits[#bits + 1] = string_format("%s at a vendor", Count(l.vendor)) end
        line.note:SetText(HINT .. table.concat(bits, ", ") .. more .. "|r"
            .. ((l.short or 0) > 0 and (ORANGE .. string_format(", %s not listed at it now", Count(l.short)) .. "|r") or ""))
        return true
    end
    if (l.craft or 0) > 0 then
        bits[#bits + 1] = string_format("crafted: %s, its materials below", Count(l.craft))
    elseif (l.vendor or 0) > 0 then
        bits[#bits + 1] = string_format("vendor %s, buys %s", Money(l.vendorUnit), Count(l.vendor))
    end
    if l.held > 0 then
        local own = tonumber(l.own) or l.held
        bits[#bits + 1] = own > l.held and string_format("you have %s, uses %s", Count(own), Count(l.held))
            or string_format("you have %s", Count(l.held))
    end
    line.note:SetText(HINT .. (bits[1] and table.concat(bits, ", ") or "nothing needed") .. more .. "|r")
    return false
end

-- A material line of "Snipe materials...": what is missing at its max price, read only
local function SnipeLine(line, e)
    if e.auction then
        line.note:SetText(HINT .. "sold per auction: not sniped|r")
    elseif e.flip then
        line.note:SetText(WHITE .. string_format("buys %s", Count(e.missing)) .. "|r" .. HINT .. ", max. price " .. Money(e.price) .. "|r")
    elseif e.shop and not e.atAH then -- a vendor sells it (FRV-1319)
        line.note:SetText(WHITE .. string_format("missing %s", Count(e.missing)) .. "|r" .. HINT .. string_format(" of %s (you have %s), "
            .. "vendor: %s, max. price %s|r", Count(e.need), Count(e.have + (e.kept or 0)), Money(e.shop.unit), Money(e.shop.price)))
    elseif e.sniped then -- (a crafting station, FRV-740)
        line.note:SetText(HINT .. (e.paused and "in the sniper already, paused|r" or e.mat and "the sniper already buys the station or its materials|r" or "the sniper already buys one|r"))
    elseif e.missing <= 0 then
        line.note:SetText(HINT .. string_format("you hold all %s", Count(e.need)) .. "|r")
    else
        -- (kept: yours, but for the materials sent before, FRV-1305)
        local have = e.kept and string_format("%s, %s of them kept for what you sent before", Count(e.have + e.kept), Count(e.kept))
            or Count(e.have)
        line.note:SetText(WHITE .. string_format("missing %s", Count(e.missing)) .. "|r" .. HINT .. string_format(" of %s (you have %s), "
            .. "max. price %s|r", Count(e.need), have, Money(e.price))
            .. (e.shop and HINT .. string_format(", %s of them vendor: %s, max. price %s|r", Count(e.shop.units), Money(e.shop.unit), Money(e.shop.price)) or ""))
    end
end

-- Lays the dialog out for the pick judged last (w.preview): its lines, the live line, the note and Confirm
local function Layout(w)
    for _, line in pairs(w.lines) do
        line:Hide()
        line.money.Shown(false)
    end
    local preview = w.preview
    local pickMode = w.mode == "pick"
    local flip = w.from == "flip" or w.from == "vendor"
    w.title:SetText((pickMode and (w.edit and "Edit pick: " or "Add to Picks: ") or (flip and "Snipe this item: " or "Snipe materials: "))
        .. QualityName(w.key))
    w.amountNote:SetText(HINT .. (flip and (pickMode and "units to buy" or "units to snipe") or "items to make")
        .. (preview and (preview.own and string_format("  (the plan's own number: %s)", Count(preview.own))
            or "  (the plan picks none of it on its own)") or "") .. "|r")
    local steps = preview and type(preview.pick.steps) == "table" and preview.pick.steps or nil
    w.info:SetText(steps and steps[1] and (HINT .. "Steps: " .. table.concat(steps, "  >  ") .. "|r") or "")
    w.header:SetText(flip and "Buy" or "Materials")
    local y, shown = LINES_Y, 0
    w.shown = {}
    local canConfirm, why = preview ~= nil, w.why
    if preview then
        local lines = FM.AddPickLines(preview)
        local needs
        if not pickMode then
            needs = FM.SnipeNeedsOf(preview, nil, w.kept)
            w.needs = needs
        end
        local list = pickMode and lines or needs.list
        for _, l in ipairs(list) do
            local line = LineOf(w, l.key)
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, y)
            line:Show()
            local indent = (l.depth or 0) > 0 and "    " or ""
            local boxes = false
            if pickMode then
                boxes = PickLine(w, line, l)
                line.name:SetText(indent .. Name(l.key) .. (boxes and " max. price:" or ""))
            else
                SnipeLine(line, l)
                line.name:SetText(indent .. Name(l.key))
            end
            line.money.Shown(boxes)
            line.note:ClearAllPoints()
            if boxes then
                -- your max price stays as you typed it; the others show the plan's "up to"
                if not line.money.Typing() then
                    if w.caps[l.key] then line.money.Write(w.caps[l.key]) else line.money.Write(l.top) end
                end
                line.note:SetPoint("LEFT", line.money.last.coin, "RIGHT", 10, 0)
            else
                line.note:SetPoint("LEFT", line, "LEFT", pickMode and BOX_X or 170, 0)
            end
            line.note:SetPoint("RIGHT", line, "RIGHT", 0, 0)
            w.shown[#w.shown + 1] = l
            y = y - LINE_H
            shown = shown + 1
        end
        if pickMode then
            local sum = FM.AddPickSummary(preview.pick)
            local pct = sum.pct and string_format(" (%s%%)", (string_format("%.1f", sum.pct):gsub("%.0$", ""))) or ""
            local text = string_format("Gold needed %s  ·  profit %s per item%s", Money(sum.gold), Money(sum.unit), pct)
            local short = preview.pick.amountNote and sum.made and sum.made < preview.n
                and (ORANGE .. string_format("  ·  only %s of %s: %s", Count(sum.made), Count(preview.n), preview.pick.amountNote) .. "|r") or ""
            local warning = FM.AskedWarning(preview)
            w.live:SetText((sum.bad and RED or WHITE) .. text .. "|r" .. short .. (warning and (ORANGE .. "  ·  " .. warning .. "|r") or ""))
        else
            local ok, notWhy, left = FM.SnipeReady(needs)
            local over = left and needs.gold > left
            w.live:SetText((over and RED or WHITE) .. string_format("Needs %s  ·  sniper budget left today %s", Money(needs.gold),
                left and Money(left) or "not known") .. "|r")
            canConfirm, why = ok, notWhy
        end
    else
        w.live:SetText("")
    end
    if shown == 0 then y = y - LINE_H end
    w.live:ClearAllPoints()
    w.live:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, y - 8)
    w.live:SetPoint("RIGHT", w, "RIGHT", -PAD, 0)
    -- what its recipe takes while it is not learned (FRV-1305): it stops nothing
    local need = preview and preview.need and ORANGE .. FM.LearnNeedText(preview.need) .. ".|r" or nil
    w.need:SetText(need or "")
    w.need:SetShown(need ~= nil)
    local needHeight = need and math_max(14, math_floor(tonumber(w.need:GetStringHeight()) or 0)) + 6 or 0
    w.note:ClearAllPoints()
    w.note:SetPoint("TOPLEFT", need and w.need or w.live, "BOTTOMLEFT", 0, -6)
    w.note:SetPoint("RIGHT", w, "RIGHT", -PAD, 0)
    if w.problem then
        w.note:SetText(RED .. w.problem .. "|r")
    elseif not preview then
        w.note:SetText(RED .. "No pick: " .. tostring(why or "it is no pick now") .. "|r")
    elseif not canConfirm then
        w.note:SetText(RED .. "Can't snipe: " .. tostring(why) .. "|r")
    elseif pickMode then
        w.note:SetText(HINT .. "Confirm sets this number in Picks with your max prices"
            .. (w.edit and ": " or ", as the first pick: ") .. FM.PickEditText() .. "." .. "|r")
    else
        w.note:SetText(HINT .. "Confirm adds the missing units to what the sniper buys of each, at its max price: it snipes at "
            .. "once where it runs, else the items wait for it.|r")
    end
    w.confirmWhy = not canConfirm and (why or "it is no pick now") or nil
    w.confirm:SetEnabled(canConfirm)
    -- the live line, a note of up to two lines and the buttons under the lines
    w:SetHeight(-y + 112 + needHeight)
end

-- The pick judged again with the amount and your max prices in the dialog
Update = function(w)
    w.token = (w.token or 0) + 1 -- a change waiting for its moment is in this one
    local n = tonumber(w.amount:GetText() or "")
    if n and n < 1 then n = nil end
    local caps = w.mode == "pick" and next(w.caps) ~= nil and w.caps or nil
    w.kept = w.mode == "snipe" and FM.SentKept() or nil
    local preview, why = FM.PickPreview(w.key, w.from, n, caps, nil, w.crafter, w.kept)
    w.preview, w.why, w.needs = preview, why, nil
    -- the first look: the plan's own number in the Amount box
    if preview and not n and not w.amount:HasFocus() then w.amount:SetText(tostring(preview.n)) end
    -- while a pass of the table runs: again in a second
    if not preview and FM.TradeBusy() then
        C_Timer.After(1, function() if w:IsShown() and not w.preview then Update(w) end end)
    end
    Layout(w)
end

-- Confirm: the set pick, or the sniper's targets
local function Confirm(w)
    Update(w)
    local preview = w.preview
    if not preview or w.confirmWhy then return end
    if w.mode == "snipe" then
        if w.needs and FM.SnipeSend(w.key, preview, w.needs, "add") then w:Hide() end
        return
    end
    -- every AH material's max price as the boxes hold it (prefilled or yours)
    local prices = {}
    for _, l in ipairs(w.shown) do
        local line = w.lines[l.key]
        local v = line and not l.station and (l.ah or 0) > 0 and line.money.Read() or nil
        if v and v >= 1 then prices[l.key] = v end
    end
    local ok, why = FM.AddSetPick(w.key, w.from, preview.n, prices, preview.pick.heldOwn, w.crafter)
    if not ok then
        w.problem = "Failed to " .. (w.edit and "change the pick" or "add it to Picks") .. ": " .. tostring(why) .. "."
        Layout(w)
        return
    end
    FM.Print(string_format("%s %s: %s, %s.", w.edit and "Changed the pick of" or "Added to Picks:",
        Name(w.key), Count(preview.n), FM.PickEditText()))
    w:Hide()
end

-- Right of the marketplace when it is open and there is room, else the screen's center
local function Place(w)
    local x, y = FM.WindowBeside(w, WIDTH)
    if x then
        FM.WindowPlace(w, "TOPLEFT", "BOTTOMLEFT", x, y)
    else
        FM.WindowPlace(w, "CENTER", "CENTER", 0, 0)
    end
end

local function Create()
    local w = CreateFrame("Frame", NAME, UIParent, "TooltipBackdropTemplate")
    if FM.OpaqueBack then FM.OpaqueBack(w) end
    w:Hide()
    dialog = w
    w.lines, w.caps, w.shown = {}, {}, {}
    w:SetSize(WIDTH, 240)
    w:SetMovable(true)
    w:EnableMouse(true)
    w:SetClampedToScreen(true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
    w:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    local close = CreateFrame("Button", nil, w, "UIPanelCloseButtonNoScripts")
    close:SetPoint("TOPRIGHT", w, "TOPRIGHT", -3, -3)
    close:SetScript("OnClick", function() w:Hide() end)
    w.title = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    w.title:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, -11)
    w.title:SetPoint("RIGHT", close, "LEFT", -4, 0)
    w.title:SetJustifyH("LEFT")
    w.title:SetWordWrap(false) -- (cut at the X, whole in its tooltip: FRV-793)
    FM.FitTip(w.title)
    -- its steps as Picks would show them, with your max prices
    w.info = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.info:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, -32)
    w.info:SetPoint("RIGHT", w, "RIGHT", -PAD, 0)
    w.info:SetJustifyH("LEFT")
    w.info:SetWordWrap(true)
    if w.info.SetMaxLines then w.info:SetMaxLines(2) end
    FM.FitTip(w.info)

    -- Amount [  3]  items to make (the plan's own number: 3)
    local amountLabel = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    amountLabel:SetPoint("LEFT", w, "TOPLEFT", PAD, -76)
    amountLabel:SetText("Amount")
    w.amount = FM.NumberBox(w, 5)
    w.amount:SetPoint("LEFT", w, "TOPLEFT", 80, -76)
    w.amount:SetScript("OnEscapePressed", function() w:Hide() end)
    w.amount:HookScript("OnTextChanged", function(_, userInput) if userInput then Later(w) end end)
    Tip(w.amount, "Amount", function()
        return w.mode == "pick" and "Your number for the pick: what it makes (a flip: buys), whatever the filters say. The "
            .. "material lines and their max prices follow it." or "How many to make (a flip: to buy): what is missing of each "
            .. "material for that many goes to the sniper."
    end)
    w.amountNote = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.amountNote:SetPoint("LEFT", w.amount, "RIGHT", 10, 0)
    w.amountNote:SetPoint("RIGHT", w, "RIGHT", -PAD, 0)
    w.amountNote:SetJustifyH("LEFT")
    w.amountNote:SetWordWrap(false)
    FM.FitTip(w.amountNote)

    w.header = w:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    w.header:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, -102)

    -- gold needed and the profit (a snipe: the need and the sniper's budget), then a note
    w.live = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.live:SetJustifyH("LEFT")
    w.need = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.need:SetJustifyH("LEFT")
    w.need:SetWordWrap(true)
    w.need:SetPoint("TOPLEFT", w.live, "BOTTOMLEFT", 0, -6)
    w.need:SetPoint("RIGHT", w, "RIGHT", -PAD, 0)
    w.note = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.note:SetJustifyH("LEFT")

    w.confirm = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    w.confirm:SetSize(100, 22)
    w.confirm:SetText("Confirm")
    w.confirm:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -PAD, 12)
    w.confirm:SetScript("OnClick", function() Confirm(w) end)
    -- greyed: its tooltip says why (a disabled button still gets the mouse)
    if w.confirm.SetMotionScriptsWhileDisabled then w.confirm:SetMotionScriptsWhileDisabled(true) end
    Tip(w.confirm, "Confirm", function()
        if w.confirmWhy then return RED .. "Can't: " .. w.confirmWhy .. "|r" end
        return w.mode == "pick" and "Sets this number in Picks with the max prices shown; " .. FM.PickEditText() .. "."
            or "Adds the missing units to what the sniper buys of each item, at its max price."
    end, "shift")
    local cancel = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    cancel:SetSize(100, 22)
    cancel:SetText("Cancel")
    cancel:SetPoint("RIGHT", w.confirm, "LEFT", -8, 0)
    cancel:SetScript("OnClick", function() w:Hide() end)

    tinsert(UISpecialFrames, NAME) -- guide: window.esc
    if FM.LayerRegister then FM.LayerRegister(w, "market", false, Place) end
    return w
end

-- Opens the dialog for an item: mode "pick" ("Add item to Picks...", or "Edit pick..." for a pick you added: its number
-- and max prices) or "snipe" ("Snipe materials...", "Snipe this item..."); from as FM.AddPickFrom gives it; amount: the
-- Amount it opens with in place of the plan's own number (a Level up stretch's items, FRV-539); crafter: whose recipe it is
-- (its route's character, FRV-1305; nil: any). Another item replaces the one shown. Not while the marketplace is off (FRV-253)
function FM.AddPickOpen(key, from, mode, amount, crafter)
    if FM.MarketEnabled and not FM.MarketEnabled() then
        FM.PrintPartOff("market")
        return
    end
    if type(key) ~= "string" or not from then return end
    local w = dialog or Create()
    local opening = not w:IsShown()
    w.key, w.from, w.mode = key, from, mode == "snipe" and "snipe" or "pick"
    w.caps, w.problem, w.preview, w.needs, w.crafter = {}, nil, nil, nil, crafter
    local entry = w.mode == "pick" and FM.SetPickEntry and FM.SetPickEntry(key) or nil
    w.edit = type(entry) == "table" and entry.added and entry or nil
    if w.edit then
        -- a set pick keeps its kind: a recipe you learned since is its craft
        w.from = w.edit.from or from
        w.crafter = crafter or w.edit.crafter
        for k, v in pairs(type(w.edit.prices) == "table" and w.edit.prices or {}) do w.caps[k] = tonumber(v) end
    end
    for _, line in pairs(w.lines) do line.money.Write(nil) end
    amount = tonumber(amount)
    w.amount:SetText(w.edit and tostring(w.edit.n) or (amount and amount >= 1 and tostring(math_floor(amount))) or "")
    Update(w)
    if opening then
        Place(w)
        w:Show()
    end
    if FM.LayerShown then FM.LayerShown(w) else w:Raise() end
end
