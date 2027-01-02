local addonName, FM = ...

-- The namespace, the constants the saved formats share, the chat lines, the formats of money, age, date and count, and
-- the AddOn's one event frame. What else stood in this file until 1.229.9 is in the files after it in the .toc (FRV-1072):
-- core/Defaults.lua (the settings, their defaults and rules), core/TabFilters.lua (the tabs' filters and Rarities),
-- core/CharSettings.lua (FM.GetSettings, the settings per character), core/SavedData.lua (the saved data at load and its
-- migrations), core/Enable.lua (the parts and options on or off), core/Realm.lua (FM.R), core/Player.lua (the character's
-- names and key) and core/CraftCharacter.lua (the character of a craft)

local print = print
local type = type
local tostring = tostring
local math_floor = math.floor
local string_format = string.format

local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000",
    GREY = "|cFF9D9D9D",
    HINT = "|cFFC6C6C6", -- the helper texts of the dialogs: a lighter grey, in the size of their labels (FRV-628)
    BLUE = "|cFF66CCFF",
    GREEN = "|cFF33FF66",
    WHITE = "|cFFFFFFFF"
}

FM.COLOR = COLOR
FM.ADDON_PREFIX = "FFM"
FM.ADDON_FULL_NAME = "ForeverFreeMarket" -- the folder: what the game names in its events (ADDON_ACTION_BLOCKED)
FM.DISPLAY_NAME = "Forever Free Market" -- the name players read (FRV-645; the AddOn list adds the blue "[Core]")
FM.SLASH_COMMAND = "/ffm"

-- All stored timestamps are minutes since this moment (2026-01-01 00:00 UTC), base36 encoded
FM.EPOCH = 1767225600

-- FM.dataVersion (scan/Snapshot.lua starts it) rises with every change the windows and tooltips read: their caches go by
-- it. A change no row of the marketplace reads (a setting, an AH search's record) raises it here, so FM.RowsVersion,
-- what changed of the data behind the rows, stays and they need not be computed again (FRV-565). The settings the rows
-- do read count by their values (trade/calc/Triggers.lua FM.ROW_SETTINGS)
function FM.ViewChanged()
    FM.dataVersion = (FM.dataVersion or 0) + 1
    FM.viewVersion = (FM.viewVersion or 0) + 1
end

function FM.RowsVersion()
    return (FM.dataVersion or 0) - (FM.viewVersion or 0)
end

FM.LIMITS = {
    detailHours = 72, -- full per-scan records are kept this long, then folded into daily rollups
    detailMergeMinutes = 30, -- a scan this soon after the one before joins the item's newest record (FRV-436)
    rollupDays = 30, -- daily rollups, then folded into monthly ones (60 until 1.290, about 7 MB more once full, FRV-882)
    lastSeenDays = 60, -- how far back an item's last price and "Last seen" reach, by the monthly rollups past rollupDays
    monthlyDays = 365, -- monthly rollups of the price graph's Monthly view
    searchDays = 14,
    searchRecords = 40, -- per item
    diffMaxGapHours = 48, -- scans further apart than this are not diffed
    scansMax = 1500,
    postsMax = 10000, -- posts and invoices about as long as the purchases (a year), for the Profit tab
    eventsMax = 4000,
    invoicesMax = 10000,
    goldMax = 2000,
    gatherMax = 3000, -- the gather log (scan/GatherLog.lua, FRV-524): lines kept ...
    gatherDays = 180, -- ... and for how long
    seedMax = 1000, -- the seed log (scan/SeedLog.lua, FRV-526): lines kept
    answeredMax = 500, -- the log of your listings answered within minutes (scan/AnsweredLog.lua, FRV-1020): lines kept ...
    answeredDays = 30, -- ... and for how long
    replicateCooldown = 15 * 60,
    ladderLevels = 12 -- price levels stored for items with full depth (R.depth, FRV-144)
}

-- Why an item keeps full depth in its records (R.depth, FRV-144): "m" added by hand (/ffm watch until 1.80), "p" posted
-- by you, "s" searched; a stronger reason replaces a weaker one
FM.DEPTH_PRIORITY = { m = 3, p = 2, s = 1 }

-- Minimum remaining seconds for each AH time left band (Short, Medium, Long, VeryLong).
-- Conservative values that hold for both the 2/8/24h Forever durations and retail bands:
-- an auction seen in band 3 cannot expire within the next 8 hours.
FM.BAND_MIN_SECONDS = { [0] = 0, [1] = 1800, [2] = 7200, [3] = 28800 }

-- Format general messages with prefix and optional value
function FM.FormatMessage(msg, value)
    if type(msg) ~= "string" then return "" end
    local prefix = string_format("%s[%s]", COLOR.ORANGE, FM.ADDON_PREFIX)
    if value ~= nil then
        return string_format("%s %s%s %s%s|r", prefix, COLOR.YELLOW, msg, COLOR.ORANGE, tostring(value))
    end
    return string_format("%s %s%s|r", prefix, COLOR.YELLOW, msg)
end

function FM.Print(msg, value)
    local text = FM.FormatMessage(msg, value)
    print(text)
    if FM.RecordChat then FM.RecordChat(text) end -- (core/Record.lua, FRV-1042)
end

function FM.PrintError(msg)
    if type(msg) ~= "string" then return end
    local text = string_format("%s[%s] %s%s|r", COLOR.ORANGE, FM.ADDON_PREFIX, COLOR.RED, msg)
    print(text)
    if FM.RecordChat then FM.RecordChat(text) end
end

-- Read the AddOn version from the .toc file
function FM.GetVersion()
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return (getMetadata and getMetadata(addonName, "Version")) or "?"
end

-- Whether the Battle.net feed's data AddOn is installed (FM.FEED_ADDON, named and loaded by scan/Feed.lua): the
-- maintainer's own program writes it, so a player who installs from CurseForge has none (FRV-432). The texts that name
-- the feed ask it when they are built; the client reads the AddOn list once at its start, so the answer holds for the
-- session
function FM.FeedInstalled()
    local addons = C_AddOns
    if type(FM.FEED_ADDON) ~= "string" or type(addons) ~= "table" or type(addons.DoesAddOnExist) ~= "function" then
        return false
    end
    return addons.DoesAddOnExist(FM.FEED_ADDON) == true
end

-- A text that names the feed, or the same text without it when the feed's AddOn is not installed (FRV-432)
function FM.IfFeed(withFeed, withoutFeed)
    if FM.FeedInstalled() then return withFeed end
    return withoutFeed
end

function FM.Now()
    return time()
end

-- 12.x engine can hand out "secret" values; never store or compare those
local issecretvalue = issecretvalue
function FM.IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) and true or false
end

-- A list's row told only what changed (FRV-1219): a text, a texture or the shown state goes to the client when it is another
-- one than the last of its kind given here. For widgets of our own whose value nobody else sets
function FM.PutText(fs, text)
    if fs.putText == text then return end
    fs.putText = text
    fs:SetText(text)
end

function FM.PutTexture(region, texture)
    if region.putTexture == texture then return end
    region.putTexture = texture
    region:SetTexture(texture)
end

function FM.PutShown(widget, on)
    on = on and true or false
    if widget.putShown == on then return end
    widget.putShown = on
    widget:SetShown(on)
end

-- One of the client's format strings as a Lua pattern, and which argument each capture is: "Requires %s - %s" gives
-- "^Requires (.+) %- (.+)$", { 1, 2 }; a language can name the positions, "%2$s ... %1$s" gives { 2, 1 } (FRV-909: the German
-- client's line of a sold auction does). nil for no text and for one without a place for a value
function FM.FormatPattern(format)
    if type(format) ~= "string" or FM.IsSecret(format) then return nil end
    local function Plain(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
    local parts, order, at = {}, {}, 1
    while true do
        local from, to, position, kind = format:find("%%(%d*%$?)([sd%%])", at)
        if not from then break end
        parts[#parts + 1] = Plain(format:sub(at, from - 1))
        if kind == "%" then
            parts[#parts + 1] = "%%"
        else
            parts[#parts + 1] = kind == "d" and "(%d+)" or "(.+)"
            order[#order + 1] = tonumber(position:match("^(%d+)%$$")) or #order + 1
        end
        at = to + 1
    end
    if #order == 0 then return nil end
    return "^" .. table.concat(parts) .. Plain(format:sub(at)) .. "$", order
end

-- 12345 copper -> "1g 23s 45c" with coin colored letters
function FM.FormatMoney(copper)
    if type(copper) ~= "number" then return "?" end
    copper = math_floor(copper + 0.5)
    local negative = copper < 0
    if negative then copper = -copper end
    local gold = math_floor(copper / 10000)
    local silver = math_floor((copper % 10000) / 100)
    local rest = copper % 100
    local g, s, c = "|cFFFFD700g|r", "|cFFC7C7CFs|r", "|cFFEDA55Fc|r"
    local text
    if gold > 0 then
        text = string_format("%d%s %d%s %d%s", gold, g, silver, s, rest, c)
    elseif silver > 0 then
        text = string_format("%d%s %d%s", silver, s, rest, c)
    else
        text = string_format("%d%s", rest, c)
    end
    return negative and ("-" .. text) or text
end

-- "3h", "45m", "2d" style age
function FM.FormatAge(seconds)
    if type(seconds) ~= "number" or seconds < 0 then return "?" end
    if seconds < 3600 then
        return string_format("%dm", math_floor(seconds / 60))
    elseif seconds < 86400 * 2 then
        return string_format("%dh", math_floor(seconds / 3600))
    end
    return string_format("%dd", math_floor(seconds / 86400))
end

-- Every date the addon shows goes through here (FRV-600): "12/17/2026", short without the year, "12/17". The order is
-- Settings > General > Date format; Automatic is the game's own: day first where the client sets LOCALE_enGB, else month
-- first (Blizzard's FormatShortDate, Blizzard_SharedXML/TimeUtil.lua). A time of day is the caller's
local DATE_FORMATS = {
    mdy = { "%m/%d/%Y", "%m/%d" },
    dmy = { "%d.%m.%Y", "%d.%m." },
    ymd = { "%Y-%m-%d", "%m-%d" },
    autoEU = { "%d/%m/%Y", "%d/%m" },
}
function FM.FormatDate(t, short)
    local f = DATE_FORMATS[FM.GetSettings().dateFormat] or (LOCALE_enGB and DATE_FORMATS.autoEU) or DATE_FORMATS.mdy
    return date(f[short and 2 or 1], t)
end

-- Thousands separator for counts
function FM.FormatCount(n)
    local s = tostring(math_floor(n or 0))
    local formatted, k = s, 1
    while k > 0 do
        formatted, k = formatted:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
    end
    return formatted
end

-- One event frame for the whole AddOn. FM.On(event, handler) adds a handler; deferRegister = true
-- only stores it (FM.RegisterEvent turns it on later). Unknown events are ignored: the Forever client
-- does not have every retail event.
local eventFrame = CreateFrame("Frame")
local handlers = {}
FM.eventFrame = eventFrame

function FM.RegisterEvent(event)
    pcall(eventFrame.RegisterEvent, eventFrame, event)
end

function FM.UnregisterEvent(event)
    pcall(eventFrame.UnregisterEvent, eventFrame, event)
end

function FM.On(event, handler, deferRegister)
    local list = handlers[event]
    if not list then
        list = {}
        handlers[event] = list
    end
    list[#list + 1] = handler
    if not deferRegister then
        FM.RegisterEvent(event)
    end
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then
            local handler = geterrorhandler and geterrorhandler()
            if handler then handler(err) end
        end
    end
end)
