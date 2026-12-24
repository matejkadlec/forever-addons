local _, FM = ...

-- The crafting stations of a plan (FRV-740): what a pick says about each station its recipe needs, when you placed one,
-- and the one it still has to buy. Which stations a recipe needs and whether you have them is FM.CraftStations'
-- (trade/Sources.lua); what a pick pays for one is decided in trade/Picks.lua (Tools, FM.PicksStationPrice).
--
-- A station is used up when you place it (the client's ItemEffect: one charge, as a potion's) and then stands 15 minutes
-- for every recipe that needs it (docs/forever-api-notes.md, Camping). So one is enough for a batch, its price is the
-- plan's once and no craft's, and one you placed is there although you hold none. Once its 15 minutes are over a pick
-- with crafts left needs another: what was bought before counts no more.
--
-- pick.stations = the stations of a pick, in the recipe's order, as its plan saw them: { key, name, how, price, from,
-- shared, ah, learn, short, gap, mat, mats, crafts, secs, done } each. how:
--   held       one in your bags, bank or mail
--   placed     you placed one that still stands
--   buy        none of yours: one from the AH at `price`, in the sniper's list (FM.PickBuysLeft) and the Buy tab's
--   craft      none of yours, its recipe learned and its materials (`price`) cheaper than one on the AH (`ah`, nil: none)
--   blueprint  its Blueprint (`learn`) learned and one crafted (`price`: its materials), FRV-454
--   ride       another pick of the plan gets it (`from`: that pick's item)
--   make       its recipe learned, no price known for it or its materials
--   none       none of yours and none to be had now
--   short      you hold one but your skill cannot place it (`short`: the text that says so, gap: the points missing)
-- shared: the number of picks its price is shared by (FRV-407). mat: the material that needs it when the pick's own recipe
-- does not (FRV-1003: the plan crafts that material itself; mats: more than one does); done: the pick has crafted them all.
-- secs, crafts = { [material] = seconds }: the crafting there, the pick's own crafts and each material's (FRV-1004), camp
-- features only. Plain data: a frozen pick is saved with it. A pick frozen before 1.203 has none: its station is among the
-- tools of its buy step.

local type = type
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local math_max = math.max
local math_floor = math.floor
local math_ceil = math.ceil
local string_format = string.format

local EMPTY = {}
local STANDS = 15 * 60 -- seconds a placed station stands (the use spells' duration in the client's tables)
local MARGIN = 60 -- seconds of them no craft is planned for: the way to the station, its window, the next recipe (FRV-1004)
local RED, ORANGE = "|cFFFF5555", "|cFFFF9933"

local function M(copper) return FM.FormatMoney(copper) end

---------------------------------------------------------------- the station you placed

-- When each character placed its last station of an item: R.stationPlaced[char][item key] = epoch seconds. Saved, so a
-- /reload forgets no station that still stands, and the purchases for one already used up stay known as such
local function Placed(char, create)
    local r = FM.db and FM.R and FM.R()
    char = char or FM.PlayerName and FM.PlayerName()
    if type(r) ~= "table" or type(char) ~= "string" then return EMPTY end
    if create then
        r.stationPlaced = type(r.stationPlaced) == "table" and r.stationPlaced or {}
        r.stationPlaced[char] = type(r.stationPlaced[char]) == "table" and r.stationPlaced[char] or {}
    end
    local all = r.stationPlaced
    return type(all) == "table" and type(all[char]) == "table" and all[char] or EMPTY
end

-- Until when the station of an item stands that you placed, nil when none does
function FM.StationPlaced(key)
    local at = tonumber(Placed()[key])
    if not at or at + STANDS <= FM.Now() then return nil end
    return at + STANDS
end

-- The seconds of crafting that fit at a camp station of a pick (FRV-1004): its 15 minutes, for one of yours that stands
-- already the whole minutes left of them, less the margin. other: another character's, whose placed one is not seen
function FM.StationSeconds(s, other)
    local till = not other and s.key and FM.StationPlaced(s.key) or nil
    return math_max(0, (till and math_floor((till - FM.Now()) / 60) * 60 or STANDS) - MARGIN)
end

-- "the Tanning Rack stands 15 minutes", "the Tanning Rack stands only 4 more minutes"
function FM.StationStandsText(s, other)
    local till = not other and s.key and FM.StationPlaced(s.key) or nil
    if not till then return string_format("the %s stands %d minutes", s.name, STANDS / 60) end
    local left = math_max(1, math_floor((till - FM.Now()) / 60))
    return string_format("the %s stands only %d more minute%s", s.name, left, left == 1 and "" or "s")
end

-- Your own picks are never made smaller (FRV-1004): when those you accepted, froze, added or set a number for alone take
-- longer at one station than it stands, each of them says so; a frozen one counts what it has left now, no more than its
-- plan knew. picks: the plan's; the notes are marked camp, as FM.AddCampNotes', which takes the earlier ones off first
-- (FM.CampRemark)
function FM.StationTimeNotes(picks)
    local all, of = {}, {}
    local function Each(fn)
        for _, p in ipairs(picks) do
            if (p.frozen or p.amountSet) and not p.extra and not p.done and type(p.campSecs) == "table" then
                local now = p.frozen and (FM.CampShown(p) or EMPTY)
                for id, secs in pairs(p.campSecs) do
                    secs = now and math.min(secs, now[id] or 0) or secs
                    if secs > 0 then fn(p, id, secs) end
                end
            end
        end
    end
    Each(function(p, id, secs)
        all[id] = (all[id] or 0) + secs
        for _, s in ipairs(type(p.stations) == "table" and p.stations or EMPTY) do
            if id:sub(-#s.name - 1) == "@" .. s.name then of[id] = { s = s, other = p.char ~= nil } end
        end
    end)
    Each(function(p, id)
        local e = of[id]
        if e and all[id] > FM.StationSeconds(e.s, e.other) + 0.5 then
            p.reasons = type(p.reasons) == "table" and p.reasons or {}
            local text = string_format("Your own picks craft %d min at the %s: %s. Craft the rest at another one an hour later.",
                math_ceil(all[id] / 60), e.s.name, FM.StationStandsText(e.s, e.other))
            p.reasons[#p.reasons + 1] = { "n", text, ORANGE, camp = true }
        end
    end)
end

-- When a character (nil: yours) placed its last camp feature, epoch seconds; nil when none is known (FM.CampCooldownLeft)
function FM.StationLast(char)
    local last
    for _, at in pairs(Placed(char)) do
        at = tonumber(at)
        if at and (not last or at > last) then last = at end
    end
    return last
end

-- A cast of yours: the one that places a station (FM.CAMP_USE, trade/RequirementData.lua)? Returns whether it was
function FM.StationCast(spell)
    local item = type(FM.CAMP_USE) == "table" and FM.CAMP_USE[spell]
    if not item then return false end
    local mine = Placed(nil, true)
    if mine ~= EMPTY then mine[tostring(item)] = FM.Now() end
    if FM.trade and FM.TableAnyShown() and FM.RefreshTable then FM.RefreshTable() end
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

-- Whether everyone's stock counts for the picks ("Stock of all characters", FRV-622), by the filters of the plan shown
local function AllStock()
    local inputs = type(FM.trade) == "table" and FM.trade.pickInputs
    local filters = type(inputs) == "table" and type(inputs.tableFilters) == "table" and inputs.tableFilters.picks
        or FM.TableFilters and FM.TableFilters("picks") or EMPTY
    return filters.allStock == true and filters.noStock ~= true
end

-- Where the one you would place is: "in your bags", "in your bank", "in your mailbox"
local function Where(key)
    local all, bags = Yours(key)
    return bags > 0 and "in your bags" or all > 0 and "in your bank" or "in your mailbox"
end

-- Stations bought at the AH for a pick, without those after upTo: since its plan, or since its character placed the last
-- one when that one's 15 minutes are over (it is used up, so are those bought before it)
local function Bought(pick, key, upTo)
    if not (FM.BoughtSince and type(pick.planAt) == "number") then return 0 end
    local since = pick.planAt
    local at = tonumber(Placed(pick.char)[key])
    if at and at > since and at + STANDS <= FM.Now() then since = at end
    return (FM.BoughtSince(key, since) or 0) - (upTo and FM.BoughtSince(key, math_max(since, upTo)) or 0)
end

-- The units of a station there for a pick: yours; for another character's (FRV-892) that character's as last read, and
-- yours once one was bought for it (it waits with you to be sent) or while everyone's stock counts
local function Units(pick, key)
    local all, _, mail = Yours(key)
    if not pick.char then return all + mail end
    local n = (Bought(pick, key) > 0 or AllStock()) and all + mail or 0
    for _, c in ipairs(FM.OtherCharsStock and FM.OtherCharsStock(key) or EMPTY) do
        if c.char == pick.char then n = n + (tonumber(c.all) or 0) end
    end
    return n
end

-- Whether a pick still needs a station: one only its materials are crafted at (FRV-1003) not once it has crafted them all
local function Needed(pick, s)
    if not s.mat then return true end
    if s.done then return false end
    for key in pairs(type(s.crafts) == "table" and s.crafts or EMPTY) do
        if not FM.CraftsLeft or FM.CraftsLeft(pick, key) > 0 then return true end
    end
    return s.crafts == nil
end

-- Whether a pick has crafted all the materials a station was for (FRV-1003): it needs it no more
function FM.StationDone(pick, s) return s.mat ~= nil and not Needed(pick, s) end

-- The materials a station is for when the pick's own recipe does not need it (FRV-1003): " for Cured Rugged Hide"
local function ForMaterial(s)
    return s.mat and " for " .. (s.mats and "its materials" or tostring(FM.GetName(s.mat))) or ""
end

-- Whether a pick still has to buy a station of its plan at the AH: 1 or 0. Not once one was bought for it, is yours or
-- stands already, nor once it needs none any more; again when that one is used up and the pick is not completed
-- (FM.PickBuysLeft asks FM.PickDone). logged, upTo: as FM.PickBuysLeft's (the purchase log alone)
function FM.StationToBuy(pick, s, logged, upTo)
    if s.how ~= "buy" or Bought(pick, s.key, upTo) > 0 then return 0 end
    if not Needed(pick, s) then return 0 end
    if logged or upTo then return 1 end
    if FM.SnipeInFlight and FM.SnipeInFlight(s.key) > 0 then return 0 end
    return Units(pick, s.key) <= 0 and (pick.char or not FM.StationPlaced(s.key)) and 1 or 0
end

-- The picks shown, nil before the first plan
local function ShownPicks()
    return type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or nil
end

-- Whether a pick gets a station (s) by itself: it buys one or crafts one. Not one whose own is used up, that has none to
-- be had, that uses another pick's, or that needs none now (a Stock pick only lists what you hold) or no more (FRV-1003).
-- One frozen before 1.203 has no stations: the names its plan bought or crafted
local function Gets(of, s)
    if type(of.stations) ~= "table" then
        for _, list in ipairs({ of.toolsToBuy or EMPTY, of.stationsMade or EMPTY }) do
            for _, name in ipairs(list) do if name == s.name then return true end end
        end
        return false
    end
    for _, o in ipairs(of.stations) do
        if o.key == s.key then
            if not Needed(of, o) then return false end
            if o.how == "buy" then return Bought(of, o.key) <= 0 or (FM.SnipeInFlight and FM.SnipeInFlight(o.key) or 0) > 0 end
            return o.how == "craft" or o.how == "blueprint" or o.how == "make"
        end
    end
    return false
end

-- The pick of the plan shown that gets the station this one is to use: the one its plan named (s.from), else another one
-- of the same character; nil when none does. Not a pick that is hidden or completed, nor one out of scope unless this
-- one is out of scope too (a group out of scope shares its own)
local function Provider(pick, s)
    local other
    for _, of in ipairs(ShownPicks() or EMPTY) do
        if of.rank and of.key ~= pick.key and of.kind ~= "level" and not of.hiddenNow and (not of.extra or pick.extra == true)
            and not (FM.PickDone and FM.PickDone(of)) and Gets(of, s) then
            if of.key == s.from then return of end
            if of.char == pick.char then other = other or of end
        end
    end
    return other
end

-- How a pick's station is now: as its plan saw it (how), or what became of it since: held, placed, "bought" (on its way),
-- "gone" (you had or bought one, and it is neither yours nor standing any more), "left" (it was to use another pick's, and
-- no pick of the plan shown gets one any more: Provider). One it bought and you used up after that is to buy again ("buy")
local function Now(pick, s)
    if not pick.char and FM.StationPlaced(s.key) then return "placed" end
    if Units(pick, s.key) > 0 then return s.short and "short" or "held" end
    if s.how == "buy" then
        if FM.SnipeInFlight and FM.SnipeInFlight(s.key) > 0 then return "bought" end
        if Bought(pick, s.key) > 0 then return "gone" end
    elseif s.how == "held" or s.how == "placed" or s.how == "short" then
        return "gone"
    elseif s.how == "ride" and ShownPicks() and not Provider(pick, s) then
        return "left"
    end
    return s.how
end

-- Whether the sniper still buys one of a station for this character (for whatever pick, or your own number): one is enough
-- for all that need it, so a second click adds none (ui/table/Tooltips.lua ClickUnits, trade/AddPick.lua). Those sent for
-- picks of your other characters are theirs, and an entry that waits for its max units (FRV-506) buys none: a click gives
-- it its number. The second value: true for a paused entry, which buys it once you resume it (another one would be two)
function FM.StationSniped(key)
    if not (FM.IsSniped and FM.IsSniped(key)) or (FM.SnipeNeedsUnits and FM.SnipeNeedsUnits(key)) then return false end
    local saved = FM.SnipeSaved and FM.SnipeSaved(key)
    local paused = saved ~= nil and saved.paused == true
    local n = saved and tonumber(saved.n)
    if not n then return true, paused end
    local left = n - (tonumber(saved.got) or 0)
    for _, e in ipairs(FM.SnipeTrace and FM.SnipeTrace(key) or EMPTY) do
        if not e.mine then left = left - (tonumber(e.left) or 0) end
    end
    return left >= 1, left >= 1 and paused
end

-- Why a click sends no station of a pick whose station the sniper has (FM.StationSniped)
function FM.StationSnipedText(paused)
    return paused and "the sniper has the crafting station it needs, paused: resume it there"
        or "the sniper already buys the crafting station it needs, one is enough"
end

-- The tools a pick gets that a later pick of the plan can use, of the names in tools (its took.tools): without a station
-- it has not, as nobody gets one (none, short), another pick gets it (ride, left), its own is used up (gone), or it needs
-- none any more and never got one (FRV-1003)
function FM.PickBrings(pick, tools)
    local how, out = {}, {}
    for _, s in ipairs(type(pick.stations) == "table" and pick.stations or EMPTY) do
        local now = Now(pick, s)
        how[s.name] = (now == "held" or now == "placed" or now == "bought" or now == "gone" or Needed(pick, s)) and now or "none"
    end
    local known = not FM.StockKnown or FM.StockKnown() -- (bags that read empty after a login are no station gone)
    for _, name in ipairs(type(tools) == "table" and tools or EMPTY) do
        local h = how[name]
        local other = h == "none" or h == "short" or h == "ride" or h == "left"
        if not (other or (h == "gone" and known)) then out[#out + 1] = name end
    end
    return out
end

-- The gold of a pick's Invest that its stations need no more: one bought (by the purchase log, as of upTo), one it has
-- (a crafted one: not when it was crafted after upTo)
function FM.StationsPaid(pick, upTo)
    local gold = 0
    for _, s in ipairs(type(pick.stations) == "table" and pick.kind ~= "level" and pick.stations or EMPTY) do
        local now = Now(pick, s)
        local have = not upTo and (now == "held" or now == "placed")
        if s.how == "buy" and (have or FM.StationToBuy(pick, s, true, upTo) == 0) then
            gold = gold + (tonumber(s.price) or 0)
        elseif s.how == "craft" and not Needed(pick, s) then
            gold = gold + (tonumber(s.price) or 0)
        elseif (s.how == "craft" or s.how == "blueprint") and (now == "held" or now == "placed")
            and not (upTo and FM.CraftedSince and (FM.CraftedSince(s.key, upTo, nil, nil, pick.char) or 0) > 0) then
            gold = gold + (tonumber(s.price) or 0) + (tonumber(s.learn) or 0)
        end
    end
    return gold
end

-- The number of the pick shown that a plan named (s.from), whatever became of it
local function RankOf(key)
    for _, p in ipairs(key and ShownPicks() or EMPTY) do
        if p.key == key and p.rank then return p.rank end
    end
    return nil
end

-- planned: as its plan saw it, for a text saved while the plan is made ("Add item to Picks..." shows it as it is)
local function StepOf(pick, s, how, planned)
    local a = FM.StationName(s.name)
    if how == "held" or how == "bought" or how == "blueprint" then return "use your " .. s.name end
    if how == "placed" then return string_format("use the %s you placed", s.name) end
    if how == "buy" then return string_format("buy %s up to %s and use it", a, M(s.price)) end
    if how == "craft" then return string_format("craft %s (materials %s) and use it", a, M(s.price)) end
    if how == "make" then return string_format("craft %s and use it", a) end
    if how == "ride" then
        local of = not planned and Provider(pick, s)
        local rank = planned and RankOf(s.from) or of and of.rank
        if rank then return string_format("use the %s of pick #%d", s.name, rank) end
        return string_format("use the %s of another pick", s.name)
    end
    if how == "gone" or how == "left" then return "use " .. a end
    return nil -- none, short: the tooltip says what is missing
end

-- The step of a pick before its make step that says what to do about its stations: "use your Tanning Rack", "buy a Tanning
-- Rack up to 2g 10s 0c and use it"; nil for none. planned: as its plan saw them, for the text saved with it
function FM.PickStationStep(pick, planned)
    local parts = {}
    for _, s in ipairs(type(pick) == "table" and type(pick.stations) == "table" and pick.stations or EMPTY) do
        local step = (planned or Needed(pick, s)) and StepOf(pick, s, planned and s.how or Now(pick, s), planned)
        parts[#parts + 1] = step and step .. ForMaterial(s) or nil
    end
    return parts[1] and table.concat(parts, ", ") or nil
end

-- The start of a pick's steps line that names the picks it needs for its station ("Only do with Pick #2.", FRV-407), now
-- (FRV-779): as its plan has it (FM.PicksOnlyWith) while the pick it named still gets the station it is to use; the one
-- pick that gets it now when that is another (Provider); nil when none does
function FM.PickOnlyWith(pick)
    local with = {}
    for _, key in ipairs(type(pick.stationWith) == "table" and ShownPicks() and pick.stationWith or EMPTY) do with[key] = true end
    for _, s in ipairs(type(pick.stations) == "table" and pick.stations or EMPTY) do
        if s.how == "ride" and s.from and with[s.from] then
            local of = Provider(pick, s)
            if not of then return nil end
            if of.key ~= s.from then return FM.PickOnlyWithText({ of.rank }) end
        end
    end
    return pick.onlyWith
end

-- A station's line under a pick's materials, after "Station:", and its color (nil: none, you have it; orange: what it
-- costs; red: what is missing): "Tanning Rack, in your bags", "Sewing Machine, buy one on the AH up to 4g 69s 0c"; the
-- third value: the text without its name
function FM.PickStationText(pick, s)
    local how, text = Now(pick, s), nil
    local price = (tonumber(s.price) or 0) > 0 and M(s.price) or nil
    local shared = s.shared
    local color = ORANGE
    if how == "held" then
        text, color = pick.char and "you hold one" or Where(s.key), nil
    elseif how == "placed" then
        text, color = "placed, it stands until " .. date("%H:%M", FM.StationPlaced(s.key)), nil
    elseif how == "bought" then
        text, color = "bought", nil
    elseif how == "gone" then
        text = "used up, you have none now"
    elseif how == "left" then
        text = "you have none now, and no pick of the plan gets one"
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
        local of = Provider(pick, s)
        local rank = of and of.rank
        -- (the price its plan saw, and how many share it, were the named pick's)
        if of and of.key ~= s.from then price, shared = nil, nil end
        text = (rank and string_format("pick #%d gets one", rank) or "another pick of the plan gets one")
            .. (price and " (" .. price .. ")" or "")
    elseif how == "short" then
        text = "you hold one"
    else
        text, color = "you have none, and none is on the AH now", RED
    end
    if shared and (how == "buy" or how == "craft" or how == "ride") then
        text = text .. string_format(", its price shared by the %d picks that need it", shared)
    end
    if not Needed(pick, s) then text, color = "needed no more", nil end
    text = text .. (s.mat and string_format(" (%s)", ForMaterial(s):sub(2)) or "")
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
