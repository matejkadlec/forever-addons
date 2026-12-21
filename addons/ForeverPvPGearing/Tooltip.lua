local _, ns = ...

-- Where a PvP item is sold and for what, on its tooltip (FRV-775): the lines of ns.SoldByLines (Advice.lua) on the game's
-- tooltip and on that of a link in the chat. ForeverArtisan (its Trade Contacts) says the same of a vendor the player has
-- met in one line so long that it stretches the tooltip: for these items, and only these, its "Sold by" stays away.
-- Below it stands the item's place in the plan (FRV-687, ns.PlanTipLine), on the epic pieces too, which nobody sells.

local ipairs = ipairs
local type = type
local GetTime = GetTime

-- Whether the item tooltip built last shows this block, and when it was built (ForeverArtisan asks during the build)
local showsBlock, builtAt = false, nil

-- The tooltips that get the block, the ones ForeverArtisan writes on too
local function IsItemTooltip(tooltip)
    return tooltip == GameTooltip or tooltip == ItemRefTooltip
end

-- The block of the item a tooltip is built from, nil for any other item and while the setting or the AddOn is off
local function LinesOf(data)
    local db, store = ns.GetDB(), ns.GetStore()
    if not (db.enabled and db.soldByTooltip) or ns.IsSecret(data) or type(data) ~= "table" then
        return nil
    end
    local id = ns.Number(data.id)
    -- nearly every tooltip is of another item
    if not id or not ns.KindOf(id) then
        return nil
    end
    local _, faction = ns.ClassAndFaction()
    return ns.SoldByLines(id, faction, store and store.prices)
end

-- The plan as it was told last: a tooltip never has it made, also not in a fight
local plan
ns.OnPlanChanged(function(now)
    plan = now
end)

-- The line of the item's place in the plan, nil for any other item, for one that is owned, and while the setting or the
-- AddOn is off
local function PlanLineOf(data)
    local db = ns.GetDB()
    if not (plan and db.enabled and db.planTooltip) or ns.IsSecret(data) or type(data) ~= "table" then
        return nil
    end
    local id, char = ns.Number(data.id), ns.GetCharacter()
    if not (id and char) or not (ns.ITEMS[id] or ns.KindOf(id)) then
        return nil
    end
    return ns.PlanTipLine(id, plan, char)
end

-- Before a tooltip's lines: is it one of ours? Returns nothing, a true would stop the tooltip
local function OnBeforeItem(tooltip, data)
    if IsItemTooltip(tooltip) then
        showsBlock, builtAt = LinesOf(data) ~= nil, GetTime()
    end
end

-- After the item's own lines. They wrap, so none makes the tooltip wider
local function OnAfterItem(tooltip, data)
    if not IsItemTooltip(tooltip) then
        return
    end
    for _, line in ipairs(LinesOf(data) or {}) do
        tooltip:AddLine(line, 1, 1, 0, true)
    end
    local line = PlanLineOf(data)
    if line then
        tooltip:AddLine(line, 1, 1, 0, true)
    end
end

-- ForeverArtisan asks TipOn("sold") in its own call after the item's lines, each time a tooltip is built: the answer is
-- no while that tooltip shows our block. A build is over within its frame, so a question at another time (its settings
-- page, its slash command) gets ForeverArtisan's own answer, as does every other kind of line
local function QuietForeverArtisan()
    local artisan = _G.ForeverArtisan
    if type(artisan) ~= "table" or type(artisan.TipOn) ~= "function" then
        return
    end
    local tipOn = artisan.TipOn
    artisan.TipOn = function(kind, ...)
        if kind == "sold" and showsBlock and builtAt == GetTime() then
            return false
        end
        return tipOn(kind, ...)
    end
end

-- Turn the block on or off (the settings page)
function ns.SetSoldByTooltip(on)
    ns.GetDB().soldByTooltip = on
    if ns.RefreshSettingsPanel then
        ns.RefreshSettingsPanel()
    end
end

-- At the login ForeverArtisan is loaded, whatever the order of the AddOns
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPreCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPreCall(Enum.TooltipDataType.Item, OnBeforeItem)
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnAfterItem)
        QuietForeverArtisan()
    end
end)
