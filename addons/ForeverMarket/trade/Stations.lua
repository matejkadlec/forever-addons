local _, FM = ...

-- The crafting stations of a plan (FRV-740): what a pick says about each station its recipe needs, when you placed one,
-- and the one it still has to buy. Which stations a recipe needs and whether you have them is FM.CraftStations'
-- (trade/Sources.lua); what a pick pays for one is decided in trade/Picks.lua (Tools, FM.PicksStationPrice).
--
-- A station is used up when you place it (the client's ItemEffect: one charge, as a potion's) and then stands 15 minutes
-- for every recipe that needs it (docs/forever-api-notes.md, Camping). So one is enough for a batch, its price is the
-- plan's once and no craft's, and one you placed is there although you hold none.
--
-- pick.stations = the stations of a pick, in the recipe's order, as its plan saw them: { key, name, how, price, from,
-- shared, ah, learn, short, gap } each. how:
--   held       one in your bags, bank or mail
--   placed     you placed one that still stands
--   buy        none of yours: one from the AH at `price`, in the sniper's list (FM.PickBuysLeft) and the Buy tab's
--   craft      none of yours, its recipe learned and its materials (`price`) cheaper than one on the AH (`ah`, nil: none)
--   blueprint  its Blueprint (`learn`) learned and one crafted (`price`: its materials), FRV-454
--   ride       another pick of the plan gets it (`from`: that pick's item)
--   make       its recipe learned, no price known for it or its materials
--   none       none of yours and none to be had now
--   short      you hold one but your skill cannot place it (`short`: the text that says so, gap: the points missing)
-- shared: the number of picks its price is shared by (FRV-407). Plain data: a frozen pick is saved with it. A pick frozen
-- before 1.201 has none: its station is among the tools of its buy step.

local type = type
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local string_format = string.format

local EMPTY = {}
local STANDS = 15 * 60 -- seconds a placed station stands (the use spells' duration in the client's tables)
local RED, ORANGE = "|cFFFF5555", "|cFFFF9933"

local function M(copper) return FM.FormatMoney(copper) end

---------------------------------------------------------------- the station you placed

local placed = {} -- [item key] = when you placed one this session

-- Until when the station of an item stands that you placed, nil when none does
function FM.StationPlaced(key)
    local at = placed[key]
    if not at or at + STANDS <= FM.Now() then return nil end
    return at + STANDS
end

-- A cast of yours: the one that places a station (FM.CAMP_USE, trade/RequirementData.lua)? Returns whether it was
function FM.StationCast(spell)
    local item = type(FM.CAMP_USE) == "table" and FM.CAMP_USE[spell]
    if not item then return false end
    placed[tostring(item)] = FM.Now()
    if FM.trade and FM.TableShown and FM.TableShown() and FM.RefreshTable then FM.RefreshTable() end
    return true
end

-- UNIT_SPELLCAST_SUCCEEDED (SecretWhenUnitSpellCastRestricted: checked with issecretvalue first) in a frame of its own
-- with the unit filter, as trade/Cooldowns.lua does
if CreateFrame then
    local castFrame = CreateFrame("Frame")
    pcall(castFrame.RegisterUnitEvent, castFrame, "UNIT_SPELLCAST_SUCCEEDED", "player")
    castFrame:SetScript("OnEvent", function(_, _, unit, _, spell)
        if FM.IsSecret(unit) or unit ~= "player" or FM.IsSecret(spell) or type(spell) ~= "number" then return end
        local ok, err = pcall(FM.StationCast, spell)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end)
end

---------------------------------------------------------------- a pick's stations now

-- Your units of a station: in your bags and bank, those in your bags, those in your mail
local function Yours(key)
    local all, bags = 0, 0
    if FM.Owned then
        local total, _, _, inBags = FM.Owned(key)
        all, bags = tonumber(total) or 0, tonumber(inBags) or 0
    end
    return all, bags, FM.InMail and tonumber((FM.InMail(key))) or 0
end

-- Where the one you would place is: "in your bags", "in your bank", "in your mailbox"
local function Where(key)
    local all, bags = Yours(key)
    return bags > 0 and "in your bags" or all > 0 and "in your bank" or "in your mailbox"
end

-- Stations bought at the AH since a pick's plan, without those after upTo
local function Bought(pick, key, upTo)
    if not (FM.BoughtSince and type(pick.planAt) == "number") then return 0 end
    return (FM.BoughtSince(key, pick.planAt) or 0) - (upTo and FM.BoughtSince(key, upTo) or 0)
end

-- Whether a pick still has to buy a station of its plan at the AH: 1 or 0. Not once one was bought for it, is yours or
-- stands already; another one after that is the next plan's. logged, upTo: as FM.PickBuysLeft's (the purchase log alone)
function FM.StationToBuy(pick, s, logged, upTo)
    if s.how ~= "buy" or Bought(pick, s.key, upTo) > 0 then return 0 end
    if logged or upTo then return 1 end
    if FM.SnipeInFlight and FM.SnipeInFlight(s.key) > 0 then return 0 end
    local all, _, mail = Yours(s.key)
    return all + mail <= 0 and (pick.char or not FM.StationPlaced(s.key)) and 1 or 0
end

-- How a pick's station is now: as its plan saw it (how), or what became of it since: held, placed, "bought" (on its way),
-- "gone" (you had or bought one, and it is neither yours nor standing any more)
local function Now(pick, s)
    if not pick.char and FM.StationPlaced(s.key) then return "placed" end
    local all, _, mail = Yours(s.key)
    if all + mail > 0 then return s.short and "short" or "held" end
    if s.how == "buy" then
        if FM.SnipeInFlight and FM.SnipeInFlight(s.key) > 0 then return "bought" end
        if Bought(pick, s.key) > 0 then return "gone" end
    elseif s.how == "held" or s.how == "placed" or s.how == "short" then
        return "gone"
    end
    return s.how
end

-- The number of the pick of the plan shown with this item
local function RankOf(key)
    for _, p in ipairs(key and type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
        if p.key == key and p.rank then return p.rank end
    end
    return nil
end

local function StepOf(s, how)
    local a = FM.StationName(s.name)
    if how == "held" or how == "bought" or how == "blueprint" then return "use your " .. s.name end
    if how == "placed" then return string_format("use the %s you placed", s.name) end
    if how == "buy" then return string_format("buy %s up to %s and use it", a, M(s.price)) end
    if how == "craft" then return string_format("craft %s (materials %s) and use it", a, M(s.price)) end
    if how == "make" then return string_format("craft %s and use it", a) end
    if how == "ride" then
        local rank = RankOf(s.from)
        if rank then return string_format("use the %s of pick #%d", s.name, rank) end
        return string_format("use the %s of another pick", s.name)
    end
    if how == "gone" then return "use " .. a end
    return nil -- none, short: the tooltip says what is missing
end

-- The step of a pick before its make step that says what to do about its stations: "use your Tanning Rack", "buy a Tanning
-- Rack up to 2g 10s 0c and use it"; nil for none. planned: as its plan saw them, for the text saved with it
function FM.PickStationStep(pick, planned)
    local parts = {}
    for _, s in ipairs(type(pick) == "table" and type(pick.stations) == "table" and pick.stations or EMPTY) do
        parts[#parts + 1] = StepOf(s, planned and s.how or Now(pick, s))
    end
    return parts[1] and table.concat(parts, ", ") or nil
end

-- A station's line under a pick's materials, after "Station:", and its color (nil: none, you have it; orange: what it
-- costs; red: what is missing): "Tanning Rack, in your bags", "Sewing Machine, buy one on the AH up to 4g 69s 0c"; the
-- third value: the text without its name
function FM.PickStationText(pick, s)
    local how, text = Now(pick, s), nil
    local price = (tonumber(s.price) or 0) > 0 and M(s.price) or nil
    local color = ORANGE
    if how == "held" then
        text, color = pick.char and "you hold one" or Where(s.key), nil
    elseif how == "placed" then
        text, color = "placed, it stands until " .. date("%H:%M", FM.StationPlaced(s.key)), nil
    elseif how == "bought" then
        text, color = "bought", nil
    elseif how == "gone" then
        text = "used up, you have none now"
    elseif how == "buy" then
        text = "buy one on the AH up to " .. price
    elseif how == "craft" then
        text = string_format("craft one (materials %s)", price) .. (s.ah and string_format(", one on the AH costs %s", M(s.ah)) or "")
    elseif how == "make" then
        text = "craft one"
    elseif how == "blueprint" then
        text = string_format("learn its Blueprint (%s) and craft one (materials %s)", M(s.learn), M(s.price))
            .. (s.ah and string_format(", less for this pick than one on the AH (%s)", M(s.ah)) or "")
    elseif how == "ride" then
        local rank = RankOf(s.from)
        text = (rank and string_format("pick #%d gets one", rank) or "another pick of the plan gets one")
            .. (price and " (" .. price .. ")" or "")
    elseif how == "short" then
        text = "you hold one"
    else
        text, color = "you have none, and none is on the AH now", RED
    end
    if s.shared and (how == "buy" or how == "craft" or how == "ride") then
        text = text .. string_format(", its price shared by the %d picks that need it", s.shared)
    end
    if s.short then text, color = text .. "." .. s.short, RED end
    return s.name .. ", " .. text, color, text
end

-- The stations of a recipe that you have or can craft (Craft, Learn and Level up, where no plan buys one), as lines after
-- "Station:" with their colors; those you lack are their own red lines (ui/RowTips.lua FM.TipStations)
function FM.CraftStationTexts(craft)
    local list = {}
    local other = FM.CraftOtherChar and FM.CraftOtherChar(craft)
    for _, s in ipairs(FM.CraftStations and FM.CraftStations(craft) or EMPTY) do
        if s.have and s.placed then
            list[#list + 1] = { s.name .. ", placed, it stands until " .. date("%H:%M", s.placed) }
        elseif s.have and s.own > 0 then
            list[#list + 1] = { s.name .. ", " .. (other and "you hold one" or Where(s.key)) }
        elseif s.have then
            local f = FM.LatestRecord and FM.LatestRecord(s.key)
            local price = f and FM.Dec(f[2])
            list[#list + 1] = { s.name .. ", you have none: craft one"
                .. (price and string_format(" or buy one on the AH (from %s)", M(price)) or ""), ORANGE }
        end
    end
    return list
end
