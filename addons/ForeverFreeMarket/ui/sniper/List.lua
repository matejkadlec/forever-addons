local _, FM = ...

-- The sniped items in the sniper window: a row's parts, texts, tooltip and menu, and the list they stand in
local SW = FM.SniperWindow

local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local string_format = string.format
local table_concat = table.concat

local ROW_H, COL, PAUSE_TEXTURE, RESUME_TEXTURE, GREY = SW.ROW_H, SW.COL, SW.PAUSE_TEXTURE, SW.RESUME_TEXTURE, SW.GREY
local WHITE, GREEN, ORANGE, Name, Tooltip = SW.WHITE, SW.GREEN, SW.ORANGE, SW.Name, SW.Tooltip
local HideTooltip, ItemIcon, QualityName, Message = SW.HideTooltip, SW.ItemIcon, SW.QualityName, SW.Message
local PutText, PutShown, PutTexture = FM.PutText, FM.PutShown, FM.PutTexture
local Select, UpdateAddButton, TakeCursorItem = SW.Select, SW.UpdateAddButton, SW.TakeCursorItem

local listSig         -- the sniped keys the list shows, to rebuild its data only when they change

---------------------------------------------------------------- list

local function RowTooltip(self)
    local key = self.key
    if not key then return end
    local state = FM.SnipeItemState(key)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(QualityName(key))
    -- its picks' prices with the units each is for (FRV-927), one price for all of them as before
    local several = state.prices[2] ~= nil
    for i, e in ipairs(several and state.prices or {}) do
        GameTooltip:AddDoubleLine(i == 1 and "Buyout" or " ", FM.FormatCount(e.n) .. (e.n == 1 and " unit" or " units") .. " up to "
            .. FM.FormatMoney(e.p), 1, 0.82, 0, 1, 1, 1)
    end
    if several then
        GameTooltip:AddLine("Each pick has its own price. One typed in the add row is for every unit.", 0.6, 0.6, 0.6, true)
    else
        GameTooltip:AddDoubleLine("Buyout", FM.FormatMoney(state.price), 1, 0.82, 0, 1, 1, 1)
    end
    local vendor = FM.VendorSnipeText and FM.VendorSnipeText(key) -- (FRV-1319)
    if vendor then GameTooltip:AddLine(vendor, 0.6, 0.6, 0.6, true) end
    if state.kind == "item" then
        GameTooltip:AddLine(FM.GuideWordTip("perAuction"), 1, 0.35, 0.35, true) -- the help source's Words (FRV-449)
    end
    if state.paused then
        GameTooltip:AddLine("Paused: not searched or bought until you resume it.", 0.6, 0.6, 0.6, true)
    end
    if state.needsUnits then
        -- FRV-506: Every sniped item needs max units is on and the item has no number
        GameTooltip:AddLine("No max units: not searched or bought until you set them. Click the row, type max units, Update.",
            1, 0.6, 0.2, true)
    end
    -- what it bought since its count was last reset, against the limit when it has one (FRV-128)
    if state.n or state.got > 0 then
        local v = state.done and 0.6 or 1
        local now = state.n and (FM.FormatCount(state.got) .. " of " .. FM.FormatCount(state.n)) or FM.FormatCount(state.got)
        GameTooltip:AddDoubleLine("Bought now", now .. " for " .. FM.FormatMoney(state.paid or 0) .. (state.done and "  (done)" or ""),
            1, 0.82, 0, v, v, v)
    end
    local seen = state.seen
    if seen then
        GameTooltip:AddDoubleLine("Cheapest now", seen.min and FM.FormatMoney(seen.min) or "none listed", 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("At or under your price", FM.FormatCount(seen.units), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("Searched", string_format("%ds ago", math_floor(state.seenAge or 0)), 1, 0.82, 0, 0.7, 0.7, 0.7)
    end
    if state.hit then
        GameTooltip:AddLine(string_format("%s %s for %s", FM.SnipeButtonsOff() and "Scroll to buy" or "Scroll or click Buy:",
            FM.FormatCount(state.hit.qty), FM.FormatMoney(state.hit.total)), 0.2, 1, 0.4)
    end
    if state.units > 0 then
        GameTooltip:AddDoubleLine("Bought today", FM.FormatCount(state.units) .. " for " .. FM.FormatMoney(state.spent),
            1, 0.82, 0, 1, 1, 1)
    end
    -- the picks of the market table it is sniped for and what each still has to buy (FRV-143), your own part after them
    local trace = FM.SnipeTrace and FM.SnipeTrace(key)
    if trace then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Sniped for", 1, 0.82, 0)
        local at = FM.trade and FM.trade.pickAt
        local sum = 0
        for _, t in ipairs(trace) do
            sum = sum + t.left
            -- a pick another character sent is named with it (FRV-169); its plan is not this character's to compare
            local who = not t.mine and t.char and (GREY .. "  (" .. t.char .. ")|r") or ""
            -- a pick the plan gave more than you sent has nothing here until you click it (FRV-608): not "all bought"
            -- (the materials of a crafting station, FRV-1064; what a pick needs from a vendor, FRV-1319)
            local camp = FM.SnipeTraceName and FM.SnipeTraceName(t.pick)
            GameTooltip:AddDoubleLine("  " .. (camp or FM.GetName and FM.GetName(t.pick) or t.pick) .. who,
                (t.left > 0 and FM.FormatCount(t.left) .. (several and " up to " .. FM.FormatMoney(t.price) or "")
                    or t.sent == 0 and "none" or "all bought") .. (t.mine and not camp and t.at ~= at and "  (older plan)" or ""),
                1, 1, 1, 1, 1, 1)
        end
        local own = state.left and math_max(0, state.left - sum) or 0
        if own > 0 then
            local saved = several and FM.SnipeSaved(key)
            GameTooltip:AddDoubleLine("  Set by you", FM.FormatCount(own) .. (saved and " up to " .. FM.FormatMoney(saved.p) or ""),
                0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
        end
    end
    FM.AddCutText(GameTooltip, self.name, self.price, self.cheap, self.now, self.today, self.state)
    GameTooltip:Show()
end

local TINT_OFFER, TINT_BUYING = { 0.1, 0.6, 0.2 }, { 0.1, 0.35, 0.7 }

-- The state in words and its look: text, color, tint of the row (r, g, b) or nil, dim (greyed out). A done item
-- says "done" also while it is paused (FRV-101), a paused one "paused" also without max units (FRV-506)
local function RowState(state)
    if state.kind == "item" then return "not stackable", GREY, nil, true end
    if state.done then return "done", GREY, nil, true end
    if state.paused then return "paused", GREY, nil, true end
    if state.needsUnits then return "set max units", ORANGE, nil, true end -- buys nothing until it has a number (FRV-506)
    if state.confirm then return "confirm", GREEN, TINT_OFFER end
    if state.buying then return "buying", "|cFF66CCFF", TINT_BUYING end
    if state.hit then return "at your price", GREEN, TINT_OFFER end
    if state.budget and state.budget.room <= 0 then return "budget spent", GREY, nil, true end
    if state.seen and state.seen.short then return "over budget", ORANGE end
    return "", WHITE
end

-- One row with today's numbers of its item; its widgets are only told what changed (FRV-1219)
local function FillRow(row)
    local key = row.key
    if not key then return end
    local state = FM.SnipeItemState(key)
    PutTexture(row.icon, ItemIcon(key))
    PutText(row.name, QualityName(key))
    PutText(row.price, FM.FormatMoney(state.price) .. (state.prices[2] and GREY .. " +|r" or "")) -- + = its picks have several (FRV-927)
    local seen = state.seen
    if not seen then
        PutText(row.cheap, GREY .. "-|r")
    elseif not seen.min then
        PutText(row.cheap, GREY .. "none listed|r")
    else
        PutText(row.cheap, FM.FormatMoney(seen.min) .. (seen.units > 0 and (GREEN .. "  (" .. FM.FormatCount(seen.units) .. ")|r") or ""))
    end
    -- bought now: against the limit ("490/600"), without one since the count was last reset ("490"); bought today:
    -- every unit of it the sniper bought today (FRV-128); a 0 in grey
    local now = FM.FormatCount(state.got) .. (state.n and ("/" .. FM.FormatCount(state.n)) or "")
    PutText(row.now, state.got > 0 and now or (GREY .. now .. "|r"))
    PutText(row.today, state.units > 0 and FM.FormatCount(state.units) or (GREY .. "0|r"))
    local word, color, tint, dim = RowState(state)
    PutText(row.state, color .. word .. "|r")
    if tint and row.tinted ~= tint then
        row.tinted = tint
        row.tint:SetColorTexture(tint[1], tint[2], tint[3], 0.22)
    end
    PutShown(row.tint, tint ~= nil)
    local alpha = dim and 0.6 or 1
    if row.alphaNow ~= alpha then
        row.alphaNow = alpha
        row:SetAlpha(alpha)
    end
    -- Buy on a row with an offer (Confirm while its quote waits for a second step), unless the game refused them
    local canBuy = (state.hit or state.confirm) and not FM.SnipeButtonsOff()
    PutText(row.buy, state.confirm and "Confirm" or "Buy")
    PutShown(row.buy, canBuy)
    local enabled = (state.confirm or not state.buying) and true or false
    if row.buyEnabled ~= enabled then
        row.buyEnabled = enabled
        row.buy:SetEnabled(enabled)
    end
    -- pause shows what a click does: pause while it snipes, resume while it is paused
    local texture = state.paused and RESUME_TEXTURE or PAUSE_TEXTURE
    if row.pauseTexture ~= texture then
        row.pauseTexture = texture
        row.pause:SetNormalTexture(texture)
        row.pause:SetPushedTexture(texture)
    end
end

-- The pause button's tooltip: what a click does now
local function PauseTooltip(self)
    local key = self:GetParent().key
    if not key then return end
    if FM.SnipePaused(key) then
        Tooltip(self, "ANCHOR_RIGHT", "Resume sniping this item", "It is searched and bought again at its price and limits.")
    else
        Tooltip(self, "ANCHOR_RIGHT", "Pause sniping this item", "Not searched or bought until you resume it; its price, limits and what it bought stay.")
    end
end

-- The right-click menu of a row (FRV-149): "Watch price instead" pauses the snipe and watches the item's price at its
-- buyout (ui/Watch.lua FM.WatchInsteadOfSnipe); resuming the row snipes it again, the watch stays
local function RowMenu(row)
    if not (MenuUtil and MenuUtil.CreateContextMenu and FM.WatchInsteadOfSnipe) then return end
    local key = row.key
    GameTooltip:Hide()
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateTitle(Name(key))
        local entry = root:CreateButton("Watch price instead", function()
            if FM.WatchInsteadOfSnipe(key) then
                Message("Paused sniping " .. Name(key) .. ": its price is watched instead.", WHITE)
            end
        end)
        if entry.SetTooltip then
            entry:SetTooltip(function(tooltip)
                GameTooltip_SetTitle(tooltip, "Watch price instead")
                GameTooltip_AddNormalLine(tooltip, "Pauses sniping this item (its buyout, max. units and what it bought stay) and watches its price instead: a Drops to at its buyout tells you when it is there. A price watch it has already keeps its own conditions. Resume the row to snipe it again; the watch stays.")
            end)
        end
    end)
end

local function BuildRow(row)
    row.made = true
    row:SetHeight(ROW_H)
    row.tint = row:CreateTexture(nil, "BACKGROUND")
    row.tint:SetAllPoints()
    row:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
    local function Cell(x, width)
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", row, "LEFT", x, 0)
        fs:SetWidth(width)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        return fs
    end
    row.name = Cell(COL.name, COL.nameW)
    row.name:SetWordWrap(true) -- a long name takes a second line instead of "..." (FRV-128)
    row.name:SetMaxLines(2)
    row.price = Cell(COL.price, COL.priceW)
    row.cheap = Cell(COL.cheap, COL.cheapW)
    row.now = Cell(COL.now, COL.nowW)
    row.today = Cell(COL.today, COL.todayW)
    row.state = Cell(COL.state, COL.stateW)
    -- a right-click opens the row's menu (FRV-149): "Watch price instead"
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button) -- guide: snipe.edit
        if button == "RightButton" then -- guide: snipe.rowMenu
            if self.key then RowMenu(self) end
            return
        end
        if TakeCursorItem() then return end
        if self.key then Select(self.key) end
    end)
    row:SetScript("OnReceiveDrag", TakeCursorItem) -- guide: snipe.drop
    row:SetScript("OnEnter", RowTooltip)
    row:SetScript("OnLeave", HideTooltip)
    -- the row's own Buy: that row's offer, through the same checks as a wheel step (FRV-40); left of pause and remove
    local buy = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    buy:SetSize(50, 18)
    buy:SetPoint("RIGHT", row, "RIGHT", -40, 0)
    buy:SetNormalFontObject("GameFontNormalSmall")
    buy:SetHighlightFontObject("GameFontHighlightSmall")
    buy:SetDisabledFontObject("GameFontDisableSmall")
    buy:SetScript("OnClick", function() FM.SnipeBuyRow(row.key) end) -- guide: snipe.buy
    buy:Hide()
    row.buy = buy
    local remove = CreateFrame("Button", nil, row)
    remove:SetSize(16, 16)
    remove:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    remove:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
    remove:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up", "ADD")
    remove:SetScript("OnClick", function()
        local key = row.key
        if not key then return end
        FM.SnipeRemove(key)
        if SW.selected == key then UpdateAddButton() end
        Message("Stopped sniping " .. Name(key) .. ".", WHITE)
        GameTooltip:Hide()
    end)
    remove:SetScript("OnEnter", function(self)
        Tooltip(self, "ANCHOR_RIGHT", "Stop sniping " .. Name(row.key),
            "Its buyout and number are remembered for next time; what it bought counts from 0 when you add it again.")
    end)
    remove:SetScript("OnLeave", HideTooltip)
    -- pause / resume (FRV-101), left of remove: the item stays in the list with its price and limits
    local pause = CreateFrame("Button", nil, row)
    pause:SetSize(20, 20)
    pause:SetPoint("RIGHT", remove, "LEFT", 0, 0)
    pause:SetNormalTexture(PAUSE_TEXTURE)
    pause:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    pause:SetScript("OnClick", function(self)
        local key = row.key
        if not key then return end
        local on = not FM.SnipePaused(key)
        FM.SnipeSetPaused(key, on)
        Message((on and "Paused sniping " or "Resumed sniping ") .. Name(key) .. ".", WHITE)
        if GameTooltip:IsOwned(self) then PauseTooltip(self) end
    end)
    pause:SetScript("OnEnter", PauseTooltip)
    pause:SetScript("OnLeave", HideTooltip)
    row.pause = pause
end

-- The scroll box's initializer: rows are reused, so a row gets its parts once
local function InitRow(row, data)
    if not row.made then BuildRow(row) end
    row.key = data and data.key
    FillRow(row)
end

-- While sniping no list takes the wheel: a wheel step buys (it scrolls by its bar then); with Shift held, or away from
-- the AH, it scrolls (FRV-374: scan/sniper/Buying.lua calls it when Shift changes while sniping)
local function UpdateListWheel()
    if not SW.frame then return end
    local wheel = not FM.SnipeWheelBuys()
    if SW.frame.listWheel == wheel then return end
    SW.frame.listWheel = wheel
    SW.frame.scrollBox:EnableMouseWheel(wheel)
    SW.frame.scrollBar:EnableMouseWheel(wheel)
end
FM.SnipeWheelChanged = UpdateListWheel

local function RefreshList()
    local keys = FM.SnipeList()
    local sig = table_concat(keys, ",")
    if sig ~= listSig then
        listSig = sig
        local data = {}
        for i, key in ipairs(keys) do data[i] = { key = key } end
        SW.frame.scrollBox:SetDataProvider(CreateDataProvider(data), ScrollBoxConstants.RetainScrollPosition)
    else
        SW.frame.scrollBox:ForEachFrame(function(row) FillRow(row) end)
    end
    if #keys == 0 then
        local click = FM.GuideKeys("row.snipe") -- the click in use now, none when it is unbound
        PutText(SW.frame.empty, "No items yet. Add one above, or send a row of the marketplace here (its right-click menu"
            .. (click and (", or " .. click) or "") .. ").")
    end
    PutShown(SW.frame.empty, #keys == 0)
    UpdateListWheel()
end

-- Handed on to the files after this one
SW.InitRow, SW.RefreshList = InitRow, RefreshList
