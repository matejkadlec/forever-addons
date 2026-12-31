local _, FM = ...

-- /ffm held: what the last readings were made of
local WP = FM.WorthParts

local Dec = FM.Dec
local type = type
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local table_concat = table.concat
local table_sort = table.sort

local PLACES, HELD_LOG_ITEMS = WP.PLACES, WP.HELD_LOG_ITEMS

---------------------------------------------------------------- /ffm held

local PLACE_NAMES = { b = "bags", k = "bank", m = "mail", a = "auctions", o = "other characters" }

local function Money(copper)
    return FM.FormatMoney(math_floor((copper or 0) + 0.5))
end

-- "bags 9, bank 173" from a part's where table, or from a saved line's "b9k4t"
local function PlacesText(where, saved)
    local out = {}
    if where then
        for _, p in ipairs(PLACES) do
            local n = where[p[1]]
            if n and n > 0 then out[#out + 1] = PLACE_NAMES[p[2]] .. " " .. math_floor(n + 0.5) end
        end
    else
        for place in (saved or ""):gmatch("[^%.]+") do
            local letter = place:sub(1, 1)
            out[#out + 1] = (PLACE_NAMES[letter] or letter) .. " " .. (Dec(place:sub(2)) or 0)
        end
    end
    return table_concat(out, ", ")
end

-- "your auctions as listed 00:09 (complete, 38 running, 2 without their time left, asked for 12 s before)" from a
-- reading's list field (ListField; FRV-470), nil without one
local function ListText(field)
    local stamp, full, asked, rows, zero = (field or ""):match("^(%w+):(%w*):(%w*):(%w*):(%w*)$")
    local t = stamp and FM.Unstamp(stamp)
    if not t then return nil end
    local out = {}
    if full == "1" then out[#out + 1] = "complete" elseif full == "0" then out[#out + 1] = "incomplete" end
    out[#out + 1] = (Dec(rows) or 0) .. " running"
    if (Dec(zero) or 0) > 0 then out[#out + 1] = Dec(zero) .. " without their time left" end
    if asked == "n" then
        out[#out + 1] = "not asked for this session"
    elseif asked ~= "" then
        out[#out + 1] = "asked for " .. (Dec(asked) or 0) .. " s before"
    end
    return "your auctions as listed " .. date("%H:%M", t) .. " (" .. table_concat(out, ", ") .. ")"
end

-- /ffm held: what "Held from the AH" is made of right now (its largest items with their units, what one cost, the
-- value and where they are; the deposits; the sold auctions' money on its way; with "Ignore non-profit purchases" what
-- the Profit tab leaves out of it as your own use, FRV-467), and the same of the last readings
function FM.PrintHeld()
    local gold, held, _, all, _, parts = FM.WorthNow(true)
    if not gold then
        FM.PrintError("Failed to read what you hold. Your gold cannot be read yet")
        return
    end
    local scope = (FM.PerfScope and FM.PerfScope() == "all") and "all" or "own"
    local part = parts[scope]
    local sold = 0
    for _, e in ipairs(part.sold) do sold = sold + e.money end
    FM.Print("Held from the AH now" .. (scope == "all" and ", all characters:" or ":"), Money(scope == "all" and all or held))
    print(string.format("  %sdeposits of running auctions %s%s%s, sold auctions' money on its way %s%s%s (%d sales)|r", FM.COLOR.YELLOW,
        FM.COLOR.ORANGE, Money(part.deposits + (part.others or 0)), FM.COLOR.YELLOW, FM.COLOR.ORANGE, Money(sold),
        FM.COLOR.YELLOW, #part.sold))
    local items = {}
    for i, item in ipairs(part.items) do items[i] = item end
    table_sort(items, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.key < b.key
    end)
    local sum = 0
    for _, item in ipairs(items) do sum = sum + item.value end
    -- the items' line only with items to list (FRV-427: "the largest of 0:" said nothing)
    if #items > 0 then
        print(string.format("  %sitems at what they cost you %s%s%s, the largest of %d:|r", FM.COLOR.YELLOW, FM.COLOR.ORANGE,
            Money(sum), FM.COLOR.YELLOW, #items))
    end
    for i = 1, math_min(HELD_LOG_ITEMS, #items) do
        local item = items[i]
        print(string.format("  %s%d. %s%s%s x%d at %s = %s%s%s (%s)%s|r", FM.COLOR.YELLOW, i, FM.COLOR.ORANGE, FM.GetName(item.key),
            FM.COLOR.YELLOW, math_floor(item.units + 0.5), Money(item.value / math_max(item.units, 1)), FM.COLOR.ORANGE,
            Money(item.value), FM.COLOR.YELLOW, PlacesText(item.where),
            item.made and ", from a craft nobody recorded: at its materials" or ""))
    end
    -- "Ignore non-profit purchases" checked (FRV-467): what the Profit tab leaves out of the number above as your own use
    if FM.PerfIgnoreOwn and FM.PerfIgnoreOwn() and FM.PerfOwnHeldNow then
        local own, ownSum = FM.PerfOwnHeldNow(parts)
        if #own > 0 then
            print(string.format("  %sthe Profit tab leaves out %s%s%s of your characters' items as your own use (Ignore non-profit purchases), the largest of %d:|r",
                FM.COLOR.YELLOW, FM.COLOR.ORANGE, Money(ownSum), FM.COLOR.YELLOW, #own))
            for i = 1, math_min(HELD_LOG_ITEMS, #own) do
                local item = own[i]
                print(string.format("  %s%d. %s%s%s x%d = %s%s|r", FM.COLOR.YELLOW, i, FM.COLOR.ORANGE, FM.GetName(item.key),
                    FM.COLOR.YELLOW, math_floor(item.units + 0.5), FM.COLOR.ORANGE, Money(item.value)))
            end
        end
    end
    local log = type(FM.R().heldLog) == "table" and FM.R().heldLog[FM.PlayerName()]
    if type(log) ~= "table" or #log == 0 then return end
    FM.Print("The last readings (newest first):")
    for i = #log, 1, -1 do
        local stamp, mark, _, total, deposits, soldThen, list, auctions =
            log[i]:match("^(%w+)|(%a*)|(%a+)|(%w*)|(%w*)|(%w*)|([^|]*)|?(.*)$")
        local t = stamp and FM.Unstamp(stamp)
        if t then
            local top = {}
            for entry in list:gmatch("[^;]+") do
                local key, units, value, places = entry:match("^(.-):(%w*):(%w*):([%w%.]*):")
                if key and #top < 4 then
                    top[#top + 1] = string.format("%s x%d %s (%s)", FM.GetName(key), Dec(units) or 0, Money(Dec(value)),
                        PlacesText(nil, places))
                end
            end
            -- the list of your auctions it was made from (FRV-470: a reading that misses running auctions names its cause)
            local listed = ListText(auctions)
            print(string.format("  %s%s %s%s%s, deposits %s, sold on its way %s%s: %s%s|r", FM.COLOR.YELLOW, FM.FormatDate(t, true) .. date(" %H:%M", t),
                FM.COLOR.ORANGE, Money(Dec(total)), FM.COLOR.YELLOW, Money(Dec(deposits)), Money(Dec(soldThen)),
                mark == "x" and " (left out: it rose without a purchase to match)" or mark == "r" and " (new baseline)" or "",
                table_concat(top, "; "), listed and "; " .. listed or ""))
        end
    end
end
