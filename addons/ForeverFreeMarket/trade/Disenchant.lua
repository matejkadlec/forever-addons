local _, FM = ...

-- What disenchanting a piece of gear gives (FRV-550): an estimate, the average of its band of item levels
-- (trade/DisenchantData.lua: which gear, by the client's own table; what it gives, by Classic's, not measured on Forever) at what its
-- materials sell for. Used by
--   * the item tooltip's "Disenchant" line (FM.DisenchantLine, drawn by ui/Tooltip.lua)
--   * the least a piece you do not sell is worth, where a vendor's price counted until then and one of your characters can
--     disenchant it (FM.DisenchantFor): "Sell at least" (trade/Cost.lua FM.CostInfo) and what an unsold craft of Learn's
--     Level up brings (trade/Leveling.lua). Expected counts no vendor's price for an unsold unit, so nothing of it either

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tonumber = tonumber
local tostring = tostring
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort

local ENCHANTING = 333 -- the profession's skill line
local AH_CUT = 0.05
local LOOK_AGAIN = 30  -- seconds until your characters' professions are looked at again
local WHITE = { 1, 1, 1 }
local GREEN = { 0.25, 1, 0.25 }
local RED = { 1, 0.2, 0.2 }
local GREY = { 0.5, 0.5, 0.5 }

---------------------------------------------------------------- who can disenchant

-- The skill ForeverArtisan last saw another character of yours have (who, FM.CraftCharacters): its own record of the
-- character, else its Enchanting data. Recipes there prove nothing: they stay when the profession is given up
local function SavedSkill(who)
    local settings = _G.ForeverArtisanSettings
    local account = type(settings) == "table" and settings.account
    local best
    for _, e in ipairs(FM.ArtisanEntries(account, who)) do
        if type(e.trades) == "table" and (not best or (tonumber(e.seen) or 0) > (tonumber(best.seen) or 0)) then best = e end
    end
    if best then return tonumber(best.trades.enchanting) or 0 end
    local skill = 0
    for _, e in ipairs(FM.ArtisanEntries(_G.ForeverArtisanEnchantingDB, who)) do
        skill = math_max(skill, tonumber(e.skill) or 0)
    end
    return skill
end

-- Your enchanters: the logged-in character and, while "Count my other characters" is on, those of this realm and
-- faction: { any, skills = { [key] = its Enchanting skill } }
local enchanters, readAt, readFor
local function Enchanters()
    local now, others = GetTime and GetTime() or 0, FM.OtherCharsOn()
    if enchanters and readFor == others and now - readAt < LOOK_AGAIN and now >= readAt then return enchanters end
    enchanters, readAt, readFor = { any = false, skills = {} }, now, others
    for _, c in ipairs(FM.CraftCharacters()) do
        local skill = c.current and FM.GatherSkill(ENCHANTING) or c.who and SavedSkill(c.who) or 0
        if skill > 0 then
            enchanters.any = true
            enchanters.skills[c.key] = skill
        end
    end
    return enchanters
end

-- Whether one of your characters is an enchanter; char: whether that one is
function FM.HasEnchanter(char)
    local list = Enchanters()
    if char then return list.skills[char] ~= nil end
    return list.any
end

---------------------------------------------------------------- which gear, and what it gives

local bands = {} -- [itemID] = its band of FM.DISENCHANT, false for an item that cannot be disenchanted; this session
local qualities = {} -- [itemID] = its quality, read with its band
local binds = {} -- [itemID] = true for one of them that binds when picked up (or a quest item): never sold on the AH

local function BandOf(classID, quality, level)
    local byQuality = FM.DISENCHANT and FM.DISENCHANT[classID]
    for _, band in ipairs(byQuality and byQuality[quality] or {}) do
        if level >= band[1] and level <= band[2] then return band end
    end
    return false
end

local function IsNumber(v)
    return not FM.IsSecret(v) and type(v) == "number"
end

-- Reads an item's band from the client; nil while it does not have the item loaded
local function ReadBand(id)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not getInfo then return nil end
    local ok, name, _, quality, level, _, _, _, _, _, _, _, classID, _, bindType = pcall(getInfo, id)
    if not ok or name == nil or not (IsNumber(quality) and IsNumber(level) and IsNumber(classID)) then return nil end
    bands[id], qualities[id] = BandOf(classID, quality, level), quality
    binds[id] = not FM.IsSecret(bindType) and (bindType == 1 or bindType == 4) or nil
    return bands[id]
end

-- The answer to an item asked for: news for the rows when it can be disenchanted and somebody can do it
local function BandCame(id)
    local band = ReadBand(id)
    if band == nil then return nil end
    return band ~= false and FM.HasEnchanter()
end

-- The same asked by a list of its own (trade/BuyDisenchant.lua): no news for the marketplace's rows, which did not ask
local function ListBandCame(id)
    if ReadBand(id) == nil then return nil end
    return false
end

-- Whether an item whose band is known binds when picked up: read with the band, since the client forgets an item again
local function BindsOnPickup(key)
    return binds[FM.ItemIDFromKey(key)] == true
end

-- An item's band; false: it cannot be disenchanted; nil: the client has not loaded it yet (it is asked for once, its answer
-- read by Came: BandCame without)
local function Band(key, Came)
    local id = FM.ItemIDFromKey(key)
    if not id then return false end
    if bands[id] ~= nil then return bands[id] end
    if FM.NO_DISENCHANT and FM.NO_DISENCHANT[id] then return false end -- flagged by the game itself: an enchanter's wand, ...
    if not FM.IsGear(tostring(id)) then return false end
    local band = ReadBand(id)
    Came = Came or BandCame
    if band == nil and not FM.Answered(id, Came) then FM.AwaitAnswer(id, Came) end
    return band
end

-- For a list of many items: an item's band as above and its quality. known: nothing is asked, only what was read counts
function FM.DisenchantGear(key, known)
    local id = FM.ItemIDFromKey(key)
    local band
    if known then band = id and bands[id] else band = Band(key, ListBandCame) end
    return band, band and qualities[id] or nil
end

-- Whether the client answered such a question without having the item
function FM.DisenchantAsked(key)
    return FM.Answered(FM.ItemIDFromKey(key), ListBandCame)
end

local units, unitsOf = {}, nil -- [material's item ID] = what one brings, false without a price; of which data

-- What one unit of a material brings when you sell it, as the Farm tab values loot (trade/Farm.lua SellValue): the lower
-- of its listing price and its usual price after the AH cut, or a vendor's when that is more. None listed now: the usual
-- price alone. nil without any price
local function Unit(id)
    local now = FM.Now()
    local version = tostring(FM.dataVersion) .. ":" .. math_floor(now / 3600)
    if unitsOf ~= version then units, unitsOf = {}, version end
    if units[id] == nil then
        local key = tostring(id)
        local items = FM.R().items
        local records = FM.DetailRecords and FM.DetailRecords(items and items[key]) or nil -- (one reading for both)
        local cheapest = FM.FreshUnitPrice and FM.FreshUnitPrice(key, records)
        local sell = FM.UsualPrice and FM.UsualPrice(key, now, records) or nil
        if cheapest then sell = FM.FarmSellPrice(math_max(FM.MinListPrice(key), cheapest - 1), sell) end
        local value = math_max(sell and sell * (1 - AH_CUT) or 0, FM.VendorPays and FM.VendorPays(key) or 0)
        units[id] = value > 0 and value or false
    end
    return units[id] or nil
end

-- What disenchanting a piece of a band gives on average, in copper, the AH cut taken off. nil and the material without a price
function FM.DisenchantBandValue(band)
    local value = 0
    for i = 3, #band do
        local id, chance, least, most = band[i][1], band[i][2], band[i][3], band[i][4]
        local unit = Unit(id)
        if not unit then return nil, tostring(id) end
        value = value + chance * (least + most) / 2 * unit
    end
    return value
end

-- The same of an item. nil: with the band, a material (third) has no price; without (false), it cannot be disenchanted; nil
-- as the band: the client has not loaded the item yet
function FM.DisenchantValue(key)
    local band = Band(key)
    if not band then return nil, band end
    local value, missing = FM.DisenchantBandValue(band)
    return value, band, missing
end

-- The same where one of your characters can disenchant it, else nil: the least a piece you do not sell is worth. One that
-- binds when picked up stays with its holder (char, the logged-in character without): that one has to be the enchanter
function FM.DisenchantFor(key, char)
    if not FM.HasEnchanter() or not Band(key) then return nil end
    if BindsOnPickup(key) and not FM.HasEnchanter(char or FM.PlayerName()) then return nil end
    return (FM.DisenchantValue(key))
end

-- The prices behind it as one text, "" without an enchanter: what a plan kept (trade/picks/Kept.lua) was made with
local materials
function FM.DisenchantPrices()
    if not FM.HasEnchanter() then return "" end
    if not materials then
        local seen = {}
        materials = {}
        for _, byQuality in pairs(FM.DISENCHANT or {}) do
            for _, list in pairs(byQuality) do
                for _, band in ipairs(list) do
                    for i = 3, #band do
                        if not seen[band[i][1]] then materials[#materials + 1] = band[i][1] end
                        seen[band[i][1]] = true
                    end
                end
            end
        end
        table_sort(materials)
    end
    local list = {}
    for i, id in ipairs(materials) do list[i] = tostring(Unit(id)) end
    return table_concat(list, ",")
end

---------------------------------------------------------------- the item tooltip's line

-- A material's name; one the client has not loaded yet is asked for, so the next look has it
local function MaterialName(key)
    local name = FM.GetName(key)
    if name == "item:" .. key then FM.LearnName(key) end
    return name
end

-- How much less than selling the piece disenchanting may bring and still be "about even", by the setting Disenchanting
-- (disenchantMode, FRV-1299): the higher of an amount in copper and a share, which counts in two parts like a tax, one rate for
-- the first gold of what selling brings and one for the rest. So the allowed loss never shrinks as the price grows
local FIRST_GOLD = 10000
local LOSS = { -- { copper, share of the first gold, share of what is above it }
    optimized = { 300, 0.10, 0.05 },
    profit = { 100, 0.05, 0.05 },
    leveling = { 1000, 0.20, 0.10 },
}
-- From this skill on Disenchant gives no more points (the client's skill bands of spell 13262), so Optimized has nothing left
-- to pay for and counts as Maximize profit
local NO_MORE_POINTS = 60

-- The copper disenchanting may bring less than sell; skill: the Enchanting of who would do it (nil: not known)
function FM.DisenchantLoss(sell, mode, skill)
    local rule = LOSS[mode] or LOSS.optimized
    if rule == LOSS.optimized and (skill or 0) >= NO_MORE_POINTS then rule = LOSS.profit end
    return math_max(rule[1], rule[2] * math_min(sell, FIRST_GOLD) + rule[3] * math_max(0, sell - FIRST_GOLD))
end

-- Whether disenchanting for value beats selling for sell: "worth" (as much or more), "even" (less, by no more than the
-- setting allows) or "loss". Only a loss has a tolerance: the skill point can excuse one, it never makes a gain smaller
function FM.DisenchantVerdict(value, sell, mode, skill)
    if value >= sell - 1e-6 then return "worth" end
    return value >= sell - FM.DisenchantLoss(sell, mode, skill) - 1e-6 and "even" or "loss"
end
local VERDICT_COLOR = { worth = GREEN, even = WHITE, loss = RED }

-- The Enchanting skill of who would do it: the logged-in character when it is an enchanter, else the enchanter of yours
-- with the lowest one; nil without any
local function DoerSkill()
    local skills = Enchanters().skills
    local skill = skills[FM.PlayerName()]
    if skill then return skill end
    for _, other in pairs(skills) do
        if not skill or other < skill then skill = other end
    end
    return skill
end

-- What a band can give, the likeliest first: { id, chance, least, most, unit = what one brings, nil without a price }
local function Drops(band)
    local drops = {}
    for i = 3, #band do
        local d = band[i]
        drops[#drops + 1] = { id = d[1], chance = d[2], least = d[3], most = d[4], unit = Unit(d[1]) }
    end
    table_sort(drops, function(a, b)
        if a.chance ~= b.chance then return a.chance > b.chance end
        return a.id < b.id
    end)
    return drops
end

-- The "Disenchant" line of an item (FRV-550, FRV-1299): { text, color, drops = a text per material it can give (only with
-- details), unnamed = the client has not loaded a material's name yet: ask again }. Shown while the logged-in character is an
-- enchanter (FRV-1325), or always with "Show disenchant value". Its color says whether it is worth it against selling the
-- piece: on the AH after the cut, or to a vendor when that is more or it has no AH price; a bound one (soulbound: this one is,
-- by its tooltip) only to a vendor. A bound piece only its holder can disenchant: a character who cannot is told so, in red.
-- false: no line; nil: not known yet, the client has not loaded the item
function FM.DisenchantLine(key, details, soulbound, PriceOf)
    local settings, able = FM.GetSettings(), FM.HasEnchanter(FM.PlayerName())
    if not (settings.disenchantTooltip or able) then return false end
    local band = Band(key)
    if not band then return band end
    local drops = Drops(band)
    local known, missing = 0, 0
    for _, d in ipairs(drops) do
        if d.unit then known = known + d.chance * (d.least + d.most) / 2 * d.unit else missing = missing + 1 end
    end
    local line = { text = missing == #drops and "no price" or (missing > 0 and "at least ~" or "~") .. FM.FormatMoney(known) }
    local bound = soulbound or BindsOnPickup(key)
    if bound and not able then
        line.text, line.color = line.text .. " (this character cannot)", RED
    else
        local sell = FM.VendorPays(key) or 0
        if not bound then sell = math_max(sell, ((PriceOf or FM.FreshUnitPrice)(key) or 0) * (1 - AH_CUT)) end
        local verdict = FM.DisenchantVerdict(known, sell, settings.disenchantMode, DoerSkill())
        -- with a material's price missing the rest is not known: only what is worth it already has a color
        line.color = missing > 0 and (verdict ~= "worth" or missing == #drops) and GREY or VERDICT_COLOR[verdict]
    end
    if not details then return line end
    line.drops = {}
    for i, d in ipairs(drops) do
        local id = tostring(d.id)
        local name = MaterialName(id)
        if name == "item:" .. id then line.unnamed = true end
        line.drops[i] = string_format("%s%% %s %s (%s)", tostring(d.chance * 100), name,
            d.least == d.most and tostring(d.least) or d.least .. "-" .. d.most,
            d.unit and FM.FormatMoney(d.unit) .. " each" or "no price")
    end
    return line
end
