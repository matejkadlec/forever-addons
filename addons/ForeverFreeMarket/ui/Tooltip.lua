local _, FM = ...

-- Item tooltip lines: after a blank line, the cost section (FRV-396, FM.CostLines below from trade/Cost.lua's
-- FM.CostInfo). It answers three questions in this order: what do I have and what did it cost (by origin), what is the
-- least I should sell it for, what does making one cost now. Every money value names one unit ("each", or a label
-- that names one). While Shift is held a price to list it at stands under the least, one for each length of a listing with
-- its Confidence (FRV-1021; until 1.257 Shift added grey notes instead). A herb seed then gets what it is worth sold, planted or
-- combined (FRV-528, FM.SeedLines in trade/Seeds.lua), a piece of gear what disenchanting it gives (FRV-550,
-- FM.DisenchantLine in trade/Disenchant.lua). Lines are added synchronously with AddLine / AddDoubleLine,
-- so they never fight with other tooltip AddOns.
-- The AH price itself is Auctionator's own "Auction" line at the top of the tooltip, which
-- scan/Auctionator.lua keeps fed from every refresh of our data; where Auctionator leaves none we
-- add that line ourselves, with the same label and the price in Blizzard's coin format.
-- At the end: an item's own tooltip with lines of ours under it, for our windows (FM.ItemTooltip, FRV-961).

local math_floor = math.floor
local math_ceil = math.ceil
local math_max = math.max
local string_format = string.format
local string_sub = string.sub
local type = type
local pcall = pcall
local ipairs = ipairs

local cacheVersion

local WHITE = { 1, 1, 1 }
local RED = { 1, 0.2, 0.2 }
local LABEL = { 1, 0.82, 0 }
local ROW = { 0.8, 0.8, 0.8 }
local NONE = { 0.5, 0.5, 0.5 } -- the grey of a note
local INDENT = "  " -- rows under a header, like a set's items in Blizzard's item tooltip
local SEED_LABEL = "|cFFFFD100" -- LABEL's gold as a color code: the labels of the seed section's lines (FRV-528) and of Disenchant
local COST_AGE = 10 -- seconds a cost section stays cached (your bags change)
local costCache = {}

-- The origins' rows (trade/Cost.lua's ORIGINS order), looted units read "no cost", units held before the pool started
-- "cost not known" (FRV-423: a new player's whole inventory, which he may have bought)
local ORIGIN_LABEL = { b = "bought", c = "crafted (materials)", v = "from a vendor", o = "from earlier",
    h = "held before Forever Free Market", l = "looted or gathered" }
local NO_COST_TEXT = { h = "cost not known", l = "no cost" }

local AUCTION_LABEL = "Auction" -- Auctionator's enUS label; its own locale wins while it is loaded

-- The price with coin icons: Blizzard's own formatter (Blizzard_SharedXML/FormattingUtil.lua), the one its AH
-- dialogs use; our plain text format only if it is ever missing
local function CoinMoney(amount)
    amount = math_floor(amount)
    if GetMoneyString then return GetMoneyString(amount, true) end
    return FM.FormatMoney(amount)
end

-- Is that label already the left text of a line on this tooltip?
local function HasLine(tooltip, label)
    local name = tooltip.GetName and tooltip:GetName()
    local lines = name and tooltip.NumLines and tooltip:NumLines() or 0
    for i = 2, lines do -- line 1 is the item's name
        local fontString = _G[name .. "TextLeft" .. i]
        local text = fontString and fontString.GetText and fontString:GetText()
        if type(text) == "string" and not FM.IsSecret(text) and string_sub(text, 1, #label) == label then
            return true
        end
    end
    return false
end

-- Our own "Auction" line, only where Auctionator leaves none: it is not installed, its auction tooltips
-- are off, or it skips the item (it bails on bound items, and on anything whose item info is not cached
-- yet, because its `cannotAuction` starts at 0, which is true in Lua).
-- Auctionator registers its tooltip post call before ours (## OptionalDeps loads it first), so its line
-- is already there when we look. For gear its key lookup is asynchronous (Item:ContinueOnItemLoad) and
-- only finishes late while the item's info is uncached, so we stay out of that case rather than risk a
-- second line; the next hover has the item cached and is right.
local function AuctionLine(tooltip, key, link, PriceOf)
    -- an item that can never go to the AH gets no AH price: it would only be noise. Auctionator hides
    -- its line on bound items for the same reason, so this also keeps us from filling that one in.
    if FM.NeverSellable and FM.NeverSellable(key) then return nil end
    local auctionator = _G.Auctionator
    local label = AUCTION_LABEL
    if type(auctionator) == "table" and type(auctionator.Database) == "table" then
        local apply = type(auctionator.Locales) == "table" and auctionator.Locales.Apply
        if type(apply) == "function" then
            local ok, translated = pcall(apply, "AUCTION")
            if ok and type(translated) == "string" and translated ~= "" then label = translated end
        end
        if HasLine(tooltip, label) then return nil end
        local probe = link or tonumber(key)
        if probe and C_Item and C_Item.GetItemInfo and not C_Item.GetItemInfo(probe) then return nil end
    end
    local price = PriceOf(key)
    if not price or price <= 0 then return nil end
    return label, CoinMoney(price)
end

-- Copper as text: rounded, or rounded up (a floor)
local function Money(v, up)
    v = up and math_ceil(v - 0.001) or math_floor(v + 0.5)
    return FM.FormatMoney(v)
end

-- Why the price rule names no price for a length (a line's why, FM.ConfidencePrices), and what it says where the market pays you
-- but disenchanting gives more (FM.PriceShort, FRV-1313)
FM.NO_PRICE = { fair = "no price with a fair chance", pays = "no price that pays", mark = "no price while others answer it",
    disenchant = "disenchanting gives more" }

-- The price rule's lines in words, for the item tooltip and Selling's row tooltip: one for each length, { text = "8h: 1g 11s 95c
-- (69% Conf.)", late = true where the longer listing brings less than a shorter one }, "8h: no price that pays" without a price
-- (disenchant: what is wrong with the market's price is only that disenchanting gives more)
function FM.PriceLineTexts(lines, disenchant)
    local out = {}
    for i, hours in ipairs(FM.LISTING_LENGTHS) do
        local line = lines[hours]
        local text = FM.NO_PRICE[disenchant and line.why == "pays" and "disenchant" or line.why]
        if not text then
            text = string_format("%s (%d%% Conf.)%s%s", Money(line.price), math_floor(line.chance * 100 + 0.5),
                line.little and ", little data" or "", line.late and ", not worth its deposit" or "")
        end
        out[i] = { text = string_format("%dh: %s", hours, text), late = line.late }
    end
    return out
end

-- The prices to list the units you hold at (FRV-1021, FM.ConfidencePrices in trade/Confidence.lua), a line for each length, grey
-- where the longer listing brings less than a shorter one; under them what lowers the 8h one's Confidence the most
-- (FM.ConfidenceWhy: under 50%, without a price, or an item that others answer within minutes). info: FM.CostInfo's. Your
-- cheapest auction by the last reads of them is not undercut, as on Selling (a variant's is not told here)
local function PriceLines(key, info, Add)
    local own = FM.OwnCheapest and not (FM.openHouse or FM.HasVariants and FM.HasVariants(key)) and FM.OwnCheapest(key, nil, nil, 0) or nil
    local market = FM.ConfidenceMarket(key, FM.Now())
    local lines = FM.ConfidencePrices(key, math_max(1, info.held), { market = market, cost = info.costUnit, floor = info.floor, own = own })
    if not lines then return end -- nothing is known of its price
    local disenchant = info.floorKind == "disenchant"
        and FM.PriceShort(FM.StandInPrice(key, market, own), info.costUnit, info.vendorPays, info.disenchant) == "disenchant"
    for _, line in ipairs(FM.PriceLineTexts(lines, disenchant)) do Add("price", INDENT .. line.text, nil, line.late and NONE or WHITE) end
    local why = FM.ConfidenceWhy(lines[8])
    if why then Add("note", INDENT .. INDENT .. why) end
end

-- The cost section's lines (FRV-396), or false for none. A line is { kind, text, value, color }: kind "head" a gold
-- header ("You have 11"), "row" an indented origin with its value, "top" a gold label with its value ("Sell at
-- least", "Sold in the last 30 days", "Crafting one now costs"), "price" a line of its own color (with Shift, PriceLines),
-- "note" a grey wrapped line under its row. PriceOf: as FM.CostInfo's
function FM.CostLines(key, shift, PriceOf)
    local info = FM.CostInfo and FM.CostInfo(key, PriceOf)
    if not info then return false end
    local lines = {}
    local function Add(kind, text, value, color)
        lines[#lines + 1] = { kind = kind, text = text, value = value, color = color or WHITE }
    end
    local hasVendor, hasCrafted = false, false
    if info.owned then
        -- what you have and what it cost, by where it came from
        local head = "You have " .. FM.FormatCount(info.n)
        -- of them on the AH now, on their way back or in the mailbox, ended without a word whether they sold (FRV-1010)
        local places = {}
        for _, place in ipairs({ { "ah", "on the AH" }, { "mail", "in the mail" }, { "ended", "sold or in the mail" } }) do
            local units = info.out and info.out[place[1]] or 0
            if units > 0 then places[#places + 1] = FM.FormatCount(units) .. " " .. place[2] end
        end
        if places[1] then head = head .. " (" .. table.concat(places, ", ") .. ")" end
        Add("head", head)
        for _, o in ipairs(info.origins) do
            local label = INDENT .. FM.FormatCount(o.n) .. " " .. ORIGIN_LABEL[o.kind]
            if NO_COST_TEXT[o.kind] then
                Add("row", label, NO_COST_TEXT[o.kind])
            else
                Add("row", label, Money(o.unit) .. " each")
            end
            hasVendor = hasVendor or o.kind == "v"
            hasCrafted = hasCrafted or o.kind == "c"
        end
        -- the least to sell one for: what it cost (or what a vendor pays, or disenchanting it gives) after the AH's cut,
        -- red above the AH price
        if info.floor then
            local least = math_ceil(info.floor - 0.001)
            local label = "Sell at least (your cost + AH cut)"
            if info.floorKind == "vendor" then
                label = string_format("Sell at least (a vendor pays %s)", Money(info.vendorPays))
            elseif info.floorKind == "disenchant" then
                label = string_format("Sell at least (disenchanting gives ~%s)", Money(info.disenchant))
            end
            Add("top", label, Money(least) .. " each", (info.market and info.market < least) and RED or WHITE)
        end
        if shift then PriceLines(key, info, Add) end
    elseif info.last then
        Add("top", "You last bought it at", Money(info.last.unit) .. " each")
    end
    -- how many of your units sold, each once (FRV-1010): "Sold in the last 30 days: 9 of 12 (75%)"
    local soldLabel, soldValue
    if FM.SoldLine then soldLabel, soldValue = FM.SoldLine(key, info) end
    if soldLabel then Add("top", soldLabel, soldValue) end
    if info.vendor and not hasVendor then
        Add("top", "A vendor sells it for", Money(info.vendor) .. " each")
        -- your Bartering in that price (FRV-411)
        local _, barter
        if FM.VendorPriceNotes then _, barter = FM.VendorPriceNotes(info.vendorOffer) end
        if barter then Add("note", INDENT .. INDENT .. barter) end
    end
    -- the materials of one craft at today's prices: for crafted units you have, an item you do not have, or with Shift
    if info.craft and (not info.owned or hasCrafted or shift) then
        Add("top", "Crafting one now costs (materials)", Money(info.craft))
        -- a Cooking craft with Master Chef (FRV-412): the average it is priced at, always (as Bartering's line)
        if info.chef then Add("note", INDENT .. INDENT .. info.chef) end
    end
    return #lines > 0 and lines or false
end

-- An item's AH price (FM.FreshUnitPrice; nil without one), kept as long as its cost section (FRV-1226): the client builds a bag
-- item's tooltip again 5 times a second, and the "Auction" line, the section and the "Disenchant" line all ask for it
local function PriceOf(key)
    local id = "price " .. key
    local entry = costCache[id]
    if not entry or GetTime() - entry.at > COST_AGE then
        entry = { price = FM.FreshUnitPrice and FM.FreshUnitPrice(key), at = GetTime() }
        costCache[id] = entry
    end
    return entry.price
end

-- The section of an item, cached per Shift state (its prices to list at show only with Shift)
local function CostLines(key)
    local shift = (IsShiftKeyDown and IsShiftKeyDown()) and true or false -- guide: item.shift
    local id = key .. (shift and "+" or "")
    local entry = costCache[id]
    if entry and GetTime() - entry.at <= COST_AGE then return entry.lines end
    local lines = FM.CostLines(key, shift, PriceOf)
    costCache[id] = { lines = lines, at = GetTime() }
    return lines
end

-- Whether this very item is soulbound, by its tooltip's own lines (one that binds when equipped does not tell otherwise)
local function Soulbound(data)
    local lines = type(data) == "table" and data.lines
    if type(ITEM_SOULBOUND) ~= "string" or FM.IsSecret(lines) or type(lines) ~= "table" then return false end
    for _, line in ipairs(lines) do
        local text = type(line) == "table" and line.leftText
        if not FM.IsSecret(text) and text == ITEM_SOULBOUND then return true end
    end
    return false
end

-- An item's "Disenchant" line (FRV-550) with its materials (FRV-1299: always, or with "Show what it can give" off while
-- Shift is held), cached as its cost section, or false; nil (the client has not loaded the item) is asked again, and so is
-- one with a material whose name is not loaded
local function DisenchantLine(key, data)
    if not FM.DisenchantLine then return false end
    local details = FM.GetSettings().disenchantDrops ~= false or (IsShiftKeyDown and IsShiftKeyDown()) and true or false -- guide: item.shift
    local bound = Soulbound(data)
    local id = "disenchant " .. key .. (details and "+" or "") .. (bound and "b" or "")
    local entry = costCache[id]
    if entry and GetTime() - entry.at <= COST_AGE then return entry.line end
    local line = FM.DisenchantLine(key, details, bound, PriceOf)
    if line ~= nil and not (line and line.unnamed) then costCache[id] = { line = line, at = GetTime() } end
    return line
end

-- New data (a scan, a search, a setting) empties the cost cache, and so does what moves your units (FRV-1010): a post, a sale, a
-- cancel, a look into the mailbox, your bags or bank; and a purchase (the log's newest line, FRV-1226)
local function CheckCache()
    local invoices, buys = FM.realm and FM.realm.invoices, FM.realm and FM.realm.buys
    local version = string_format("%s:%s:%s:%s:%s:%s:%s", tostring(FM.dataVersion), tostring(FM.listingsVersion), tostring(FM.postsVersion),
        tostring(FM.stockVersion), tostring(FM.mailboxReadAt), type(invoices) == "table" and #invoices or 0,
        type(buys) == "table" and buys[1] and #buys .. " " .. buys[#buys] or "")
    if cacheVersion ~= version then
        costCache = {}
        cacheVersion = version
    end
end

-- The item's key and, when the tooltip knows it, its link (the link also tells whether the client has
-- the item's info cached yet)
local function KeyOfTooltip(tooltip, data)
    if tooltip.GetItem then
        local ok, _, link = pcall(tooltip.GetItem, tooltip)
        if ok and type(link) == "string" and not FM.IsSecret(link) then
            return FM.KeyFromLink(link), link
        end
    end
    if type(data) == "table" and type(data.id) == "number" then
        return tostring(data.id), nil
    end
    return nil
end

-- The tooltips that have our lines for the item they show. In a table of our own, never as a field of the tooltip: GameTooltip
-- handles secret data (docs/forever-api-notes.md, Taint; FRV-908)
local done = setmetatable({}, { __mode = "k" })

local function OnItemTooltip(tooltip, data)
    if done[tooltip] or not FM.realm then return end
    local settings = FM.GetSettings()
    if not settings.tooltip then return end
    local key, link = KeyOfTooltip(tooltip, data)
    if not key then return end
    done[tooltip] = true
    CheckCache()
    local label, money = AuctionLine(tooltip, key, link, PriceOf)
    if label then
        tooltip:AddDoubleLine(label, WHITE_FONT_COLOR and WHITE_FONT_COLOR:WrapTextInColorCode(money)
            or ("|cFFFFFFFF" .. money .. "|r"))
    end
    local cost = CostLines(key)
    if cost then
        tooltip:AddLine(" ")
        for _, line in ipairs(cost) do
            local c = line.color
            if line.kind == "note" then
                tooltip:AddLine(line.text, NONE[1], NONE[2], NONE[3], true)
            elseif line.kind == "head" then
                tooltip:AddLine(line.text, LABEL[1], LABEL[2], LABEL[3])
            elseif line.kind == "price" then
                tooltip:AddLine(line.text, c[1], c[2], c[3], true)
            else
                local l = line.kind == "top" and LABEL or ROW
                tooltip:AddDoubleLine(line.text, line.value, l[1], l[2], l[3], c[1], c[2], c[3])
            end
        end
    end
    -- your other characters' units (FRV-11): one row after the cost section, also for an item only they hold (the
    -- section's own numbers stay this character's)
    local also = FM.OtherCharsStock and FM.AlsoOnText and FM.AlsoOnText((FM.OtherCharsStock(key)))
    if also then
        if not cost then tooltip:AddLine(" ") end
        tooltip:AddDoubleLine("Also on", also, LABEL[1], LABEL[2], LABEL[3], 1, 1, 1)
    end
    -- gear (FRV-550): what disenchanting it gives, also for a bound piece, which has no cost section
    local gives = DisenchantLine(key, data)
    if gives then
        if not (cost or also) then tooltip:AddLine(" ") end
        tooltip:AddLine(SEED_LABEL .. "Disenchant:|r " .. gives.text, gives.color[1], gives.color[2], gives.color[3], true)
        for _, text in ipairs(gives.drops or {}) do tooltip:AddLine(INDENT .. text, ROW[1], ROW[2], ROW[3]) end
    end
    -- a herb seed (FRV-528, trade/Seeds.lua): sell it, plant it or combine it, after a blank line; "label: text" lines
    -- that wrap, the label gold
    local seed = FM.SeedLines and FM.SeedLines(key)
    if seed then
        tooltip:AddLine(" ")
        for _, line in ipairs(seed) do
            if line.kind == "head" then
                tooltip:AddLine(line.text, LABEL[1], LABEL[2], LABEL[3])
            else
                local c = line.red and RED or WHITE
                tooltip:AddLine(INDENT .. SEED_LABEL .. line.label .. ":|r " .. line.text, c[1], c[2], c[3], true)
            end
        end
    end
end

local function Clear(tooltip)
    done[tooltip] = nil
end

function FM.HookTooltips()
    if FM.tooltipsHooked then return end
    FM.tooltipsHooked = true
    local targets = { GameTooltip, ItemRefTooltip }
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            if tooltip == GameTooltip or tooltip == ItemRefTooltip then
                local ok, err = pcall(OnItemTooltip, tooltip, data)
                if not ok and geterrorhandler then geterrorhandler()(err) end
            end
        end)
    else
        for _, tooltip in ipairs(targets) do
            if tooltip and tooltip.HookScript then
                pcall(tooltip.HookScript, tooltip, "OnTooltipSetItem", function(self) pcall(OnItemTooltip, self) end)
            end
        end
    end
    for _, tooltip in ipairs(targets) do
        if tooltip and tooltip.HookScript then
            pcall(tooltip.HookScript, tooltip, "OnTooltipCleared", Clear)
            pcall(tooltip.HookScript, tooltip, "OnHide", Clear)
        end
    end
end

---------------------------------------------------------------- an item's own tooltip with our lines under it (FRV-961)

-- The one way for every tooltip of ours that is an item's own: a row of Upgrades and of its Gear views (ui/Upgrades.lua), the
-- item in the buy window (ui/UpgradeBuy.lua), the pages in the Auction House window (ui/ah/ItemTip.lua).
-- The client builds an item's tooltip again when the item's data arrives (GameTooltip:RefreshData, after
-- TOOLTIP_DATA_UPDATE), with its own lines and those of TooltipDataProcessor alone. Ours were gone then, and Pawn's too: it adds
-- them after SetHyperlink or SetItemKey only. Both come again after each such rebuild. Nothing is asked of the client for it, so
-- a rebuild never starts another one, also when the data never arrives

local under -- what our lines stand under now: { owner, info (TooltipInfo), item, Lines }; nil without an item over them

-- What GameTooltip was filled from: the client keeps this table over a rebuild and makes a new one for every other content
local function TooltipInfo()
    local info = GameTooltip.GetPrimaryTooltipInfo and GameTooltip:GetPrimaryTooltipInfo()
    return not FM.IsSecret(info) and type(info) == "table" and info or nil
end

-- Our lines under the item's own, and the worn item beside it
local function Finish(Lines, above)
    Lines(above)
    GameTooltip:Show()
    -- once more now that it has its width: the client chose the worn item's side before our lines came
    if above and FM.TipCompares() and GameTooltip_ShowCompareItem then pcall(GameTooltip_ShowCompareItem, GameTooltip) end
end

-- Own() gives GameTooltip its owner and returns that frame; item: a link, an item string, an item key of the AH or nil;
-- Lines(above) adds our lines, above: the item's own tooltip stands over them. All our lines belong in it: it runs again after
-- a rebuild
function FM.ItemTooltip(Own, item, Lines)
    under = nil
    local owner = Own()
    local ok, shown = false, nil
    if type(item) == "string" then
        ok, shown = pcall(GameTooltip.SetHyperlink, GameTooltip, item)
    elseif type(item) == "table" then
        ok, shown = pcall(function()
            return GameTooltip:SetItemKey(item.itemID, item.itemLevel, item.itemSuffix, C_AuctionHouse.GetItemKeyRequiredLevel(item))
        end)
    end
    if ok and shown == false then -- the client knows nothing of the item and hid the tooltip
        ok = false
        owner = Own()
    end
    if ok then under = { owner = owner, info = TooltipInfo(), item = item, Lines = Lines } end
    Finish(Lines, ok)
end

-- After the client built the tooltip again: only while it still is the one we filled, for the same frame and shown
local function AfterRefresh(tooltip)
    if not (under and under.info) then return end
    if TooltipInfo() ~= under.info then
        under = nil -- another content by now
        return
    end
    local owned, shown = tooltip:IsOwned(under.owner), tooltip:IsShown()
    if FM.IsSecret(owned) or FM.IsSecret(shown) or not (owned and shown) then return end
    if FM.PawnTooltipLines then FM.PawnTooltipLines(under.item) end
    Finish(under.Lines, true)
end

FM.On("PLAYER_LOGIN", function()
    FM.HookTooltips()
    if hooksecurefunc and GameTooltip and GameTooltip.RefreshData then hooksecurefunc(GameTooltip, "RefreshData", AfterRefresh) end
end)
