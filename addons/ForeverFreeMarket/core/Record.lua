local _, FM = ...

-- The record of the last minutes at the Auction House (FRV-1042): what you clicked on Buying, Selling and Cancelling, which
-- calls went out, what the AH and its throttle told, and what the tabs and the chat said, for looking into a problem.
--   * A ring of the newest LINES_MAX lines in memory. Nothing is added while the AH is closed, and nothing of it is saved by
--     itself but the records below
--   * FM.RecordSave (/ffm record [note], the red dot in the three tabs' corner: ui/ah/Record.lua) copies the ring into the
--     saved data: R.records.mine, the last 5
--   * A purchase, post or cancel whose wait ends without an answer of its own (UNANSWERED) saves one by itself, AUTO_DELAY
--     seconds later, so what the tab said to it is in it: R.records.auto, the last 3, at most 3 a session
-- A line is "<seconds since login>,<kind>,<fields>", kinds (REFERENCE.md, Data format; tools/fm_record.py prints them):
--   c a call, e an event, k a click, s what was said, w a wait, o the rest
-- In the .toc before every file that hears the AH's events, so an event's line comes before what the AddOn did about it.

local type, pairs, ipairs, select = type, pairs, ipairs, select
local tostring, pcall = tostring, pcall
local math_floor, math_max = math.floor, math.max
local string_format = string.format
local table_concat, table_insert, table_remove = table.concat, table.insert, table.remove
local GetTime = GetTime

FM.RECORD_LIMITS = {
    lines = 800,   -- lines in the ring
    bytes = 60000, -- of one saved record, its oldest lines go first: 8 records stay under 500 KB
    text = 160,    -- letters of a text
    mine = 5,      -- records you saved
    auto = 3,      -- records saved by themselves, kept and made per session
}
local LIMITS = FM.RECORD_LIMITS
local AUTO_DELAY = 1 -- seconds from a wait's end to its record: what the tab said to it is in it
local FLOOD = 1      -- seconds in which more events of a kind that comes in crowds count on one line (FLOODS)

-- How a wait ended without an answer of its own: none in time, a call the client did not take or dropped, a commodity
-- without a quote, a post whose units stayed in the bags
local UNANSWERED = { noanswer = true, nottaken = true, dropped = true, noquote = true, still = true }

local EVENTS = { "AUCTION_CANCELED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_AUCTIONS_EXPIRED", "AUCTION_HOUSE_BROWSE_FAILURE",
    "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_NEW_RESULTS_RECEIVED",
    "AUCTION_HOUSE_POST_ERROR", "AUCTION_HOUSE_POST_WARNING", "AUCTION_HOUSE_PURCHASE_COMPLETED",
    "AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION", "AUCTION_HOUSE_SHOW_ERROR", "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",
    "AUCTION_HOUSE_SHOW_NOTIFICATION", "AUCTION_MULTISELL_FAILURE", "AUCTION_MULTISELL_START", "AUCTION_MULTISELL_UPDATE",
    "BIDS_UPDATED", "BID_ADDED", "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PRICE_UPDATED", "COMMODITY_PURCHASE_FAILED",
    "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASED", "COMMODITY_SEARCH_RESULTS_ADDED", "COMMODITY_SEARCH_RESULTS_RECEIVED",
    "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_PURCHASED", "ITEM_SEARCH_RESULTS_ADDED", "ITEM_SEARCH_RESULTS_UPDATED",
    "OWNED_AUCTIONS_UPDATED", "OWNED_AUCTION_BIDDER_INFO_RECEIVED", "REPLICATE_ITEM_LIST_UPDATE", "ADDON_ACTION_BLOCKED",
    "ADDON_ACTION_FORBIDDEN" }
-- The throttle's events by the letters of the other logs (scan/AHTraffic.lua); early: they come while a call runs
local THROTTLE = { s = "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", q = "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED",
    d = "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", r = "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED",
    y = "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" }
local EARLY = { s = true, q = true, d = true }
local FLOODS = { REPLICATE_ITEM_LIST_UPDATE = true } -- (a deep scan's list loads with hundreds of them)

local started = GetTime() -- a line's seconds count from here
local open = false        -- the AH is open: set before any other file hears of it
local ring, seq = {}, 0   -- the lines by their number's remainder, and the newest line's number
local run = {}            -- the throttle events that may be a running call's: { from = the first one's number, at = their moment }
local crowds = {}         -- event -> { seq = its line, at, n = how many it stands for }
local shown = {}          -- the pages of ours that show
local said = {}           -- where -> the last text there without its counting numbers (Shape)
local autoMade, autoDue = 0, false

---------------------------------------------------------------- fields

-- A text of the AddOn or the game as it stands in a line: no colors and links, one line, not too long
local function Plain(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|H.-|h(.-)|h", "%1")
    text = text:gsub("[\r\n]+", " "):gsub("\\", "/"):gsub('"', "'") -- (the saved file writes these longer)
    if #text > LIMITS.text then text = text:sub(1, LIMITS.text) .. "..." end
    return text
end

local function Secret(v)
    return FM.IsSecret(v)
end

-- (a secret value may not be compared, not even with nil: whether it is one is asked first, here and below)
local function Value(v)
    if Secret(v) then return "secret" end
    if v == nil then return "" end
    local kind = type(v)
    if kind == "number" then return v == math_floor(v) and string_format("%.0f", v) or tostring(v) end
    if kind == "boolean" then return v and "1" or "0" end
    if kind == "string" then return (Plain(v):gsub(",", ";")) end
    return "?"
end

-- An item key as "2488", "2488/20" with its item level, "2488:1182" with its suffix
local function KeyText(key)
    local text = Value(key.itemID)
    local level, suffix = key.itemLevel, key.itemSuffix
    if Secret(level) or type(level) == "number" and level > 0 then text = text .. "/" .. Value(level) end
    if Secret(suffix) or type(suffix) == "number" and suffix > 0 then text = text .. ":" .. Value(suffix) end
    return text
end

-- What a table in a call or an event names: an item key, an item in the bags, a browse search's text, how many items a list
-- has; nil for one that names nothing (a search's sorts)
local function TableText(v)
    if Secret(v.itemID) or v.itemID ~= nil then return KeyText(v) end
    if type(v.searchString) == "string" or Secret(v.searchString) then return Value(v.searchString) end
    if type(v.GetBagAndSlot) == "function" or type(v.bagID) == "number" then
        return C_Item and C_Item.GetItemID and C_Item.DoesItemExist and C_Item.DoesItemExist(v) and Value(C_Item.GetItemID(v)) or "?"
    end
    local first = v[1]
    if type(first) == "table" and not Secret(first) and (Secret(first.itemID) or first.itemID ~= nil or Secret(first.itemKey) or first.itemKey ~= nil) then
        return "#" .. #v
    end
    return nil
end

-- The arguments of a call or the payload of an event, without the tables that name nothing and the empty ones at the end
local function Fields(...)
    local out = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if type(v) == "table" and not Secret(v) then
            local ok, text = pcall(TableText, v)
            if not ok then text = "?" end
            out[#out + 1] = text
        else
            out[#out + 1] = Value(v)
        end
    end
    while out[#out] == "" do out[#out] = nil end
    return out[1] and "," .. table_concat(out, ",") or ""
end

---------------------------------------------------------------- the ring

local function Slot(n) return (n - 1) % LIMITS.lines + 1 end

local function Put(text)
    seq = seq + 1
    ring[Slot(seq)] = string_format("%.2f,%s", GetTime() - started, text)
end

-- The line of a crowd of events gets their number: when the next line of them starts, and before the ring is read
local function Settle(event)
    local crowd = crowds[event]
    if not crowd then return end
    crowds[event] = nil
    if crowd.n > 1 and crowd.seq > seq - LIMITS.lines then
        ring[Slot(crowd.seq)] = ring[Slot(crowd.seq)] .. ",x" .. crowd.n
    end
end

-- A call is heard once it is over, and its first throttle events come while it runs, with what a tab said to them: its line
-- goes before theirs
local function PutCall(text)
    Put(text)
    local from = run.at == GetTime() and run.from
    run.from = nil
    if not from or from <= seq - LIMITS.lines then return end
    local line = ring[Slot(seq)]
    for n = seq, from + 1, -1 do ring[Slot(n)] = ring[Slot(n - 1)] end
    ring[Slot(from)] = line
    for _, crowd in pairs(crowds) do
        if crowd.seq >= from then crowd.seq = crowd.seq + 1 end
    end
end

local function OnEvent(event, ...)
    if not open then return end
    if FLOODS[event] then
        local crowd = crowds[event]
        if crowd and GetTime() - crowd.at < FLOOD then
            crowd.n = crowd.n + 1
            return
        end
        Settle(event)
        Put("e," .. event .. Fields(...))
        crowds[event] = { seq = seq, at = GetTime(), n = 1 }
        return
    end
    Put("e," .. event .. Fields(...))
end

local function OnThrottle(code)
    if not open then return end
    Put("e," .. code)
    if not EARLY[code] then
        run.from = nil -- (what comes now is a message that waited)
    elseif not run.from or run.at ~= GetTime() then
        run.from, run.at = seq, GetTime()
    end
end

-- A request to the AH, by anybody, right after its call (FM.OnAHRequest, scan/AHTraffic.lua; ReplicateItems: scan/DeepScan.lua)
function FM.RecordCall(_, call, ...)
    if open then PutCall("c," .. call .. Fields(...)) end
end

-- A click. tab: "buy", "sell", "auctions"; label: the control's; on: whether it was enabled; how: the mouse button, "key" or
-- "enter"; item: its key; known: whether the client knows the auction (nil: not asked)
function FM.RecordClick(tab, label, on, how, item, auctionID, known)
    if not open then return end
    run.from = nil -- (the throttle events before it are no call's of this click)
    local ready = FM.AHThrottleState and FM.AHThrottleState()
    Put(table_concat({ "k", tab or "", Value(how), on and "1" or "0", Value(item), Value(auctionID),
        ready == "ready" and "1" or ready == "busy" and "0" or "", Value(known), type(label) == "string" and not Secret(label) and Plain(label) or "" }, ","))
end

-- A text whose numbers only count time or steps is the same text: "Checked 5m ago", "at most 7 s", "Undercut scan 3/12"
local function Shape(text)
    return (text:gsub("%d+ ?%a* ago", "# ago"):gsub("%d+ s%f[%A]", "# s"):gsub("%d+/%d+", "#/#"))
end

-- What a tab shows at a place ("buy", "buy.button", ...), told at every draw: a line when it is another text than before
function FM.RecordSaid(where, text)
    if not open or type(text) ~= "string" or Secret(text) then return end
    local last = said[where]
    if last and last.text == text or not last and text == "" then return end
    local shape = Shape(text)
    if not last or last.shape ~= shape then Put("s," .. where .. "," .. Plain(text)) end
    said[where] = { text = text, shape = shape }
end

-- A line the AddOn printed into the chat (core/Core.lua)
function FM.RecordChat(text)
    if open and type(text) == "string" and not Secret(text) then Put("s,chat," .. Plain(text)) end
end

-- The AH's page of ours that shows or hides
function FM.RecordPageShown(id, now)
    if not open or (shown[id] or false) == now then return end -- (a page is hidden as it is made)
    shown[id] = now
    Put("o," .. (now and "show" or "hide") .. "," .. id)
end

---------------------------------------------------------------- the records

-- The ring as one text, oldest line first, its newest LIMITS.bytes
local function RingText()
    for event in pairs(FLOODS) do Settle(event) end
    local lines, bytes = {}, 0
    for n = seq, math_max(1, seq - LIMITS.lines + 1), -1 do
        local line = ring[Slot(n)]
        bytes = bytes + #line + 2 -- (its line break is written as two letters)
        if bytes > LIMITS.bytes then break end
        lines[#lines + 1] = line
    end
    for i = 1, math_floor(#lines / 2) do lines[i], lines[#lines + 1 - i] = lines[#lines + 1 - i], lines[i] end
    return table_concat(lines, "\n")
end

-- Copies the ring into the saved data: the record's number, nil when there is nothing to save. list: "mine" or "auto"
function FM.RecordSave(note, list)
    local r = FM.R and FM.R()
    if seq == 0 or type(r) ~= "table" then return nil end
    list = list or "mine"
    local all = type(r.records) == "table" and r.records or {}
    r.records = all
    local n = (type(all.n) == "number" and all.n or 0) + 1 -- numbers only rise: a name stays one record's
    if type(all[list]) ~= "table" then all[list] = {} end
    note = type(note) == "string" and Plain(note):match("^%s*(.-)%s*$") or ""
    table_insert(all[list], { n = n, note = note ~= "" and note or nil, t = FM.Now(), up = math_floor((GetTime() - started) * 100 + 0.5) / 100,
        v = FM.GetVersion(), who = UnitName and Value((UnitName("player"))) or nil, lines = RingText() })
    all.n = n
    while #all[list] > LIMITS[list] do table_remove(all[list], 1) end
    return n
end

-- /ffm record [note] and the red dot
function FM.RecordCommand(note)
    local n = FM.RecordSave(note)
    if n then
        FM.Print("Record " .. n .. " saved. /reload, then name the number.")
    else
        FM.PrintError("Nothing to save yet: a record holds your last minutes at the Auction House.")
    end
end

local function SaveByItself(why)
    if autoDue or autoMade >= LIMITS.auto or not (C_Timer and C_Timer.After) then return end
    autoDue = true -- (several waits that end in one second are one record)
    C_Timer.After(AUTO_DELAY, function()
        autoDue = false
        local n = FM.RecordSave(why, "auto")
        if not n then return end
        autoMade = autoMade + 1
        FM.Print("The AH gave no answer to a click: record " .. n .. " saved, for a report of the problem. /reload, then name the number.")
    end)
end

-- A wait of a purchase, bid, post or cancel begins (how "begin") or ends (how: the result its file gives it)
function FM.RecordWait(what, how, item, auctionID, detail)
    if not open then return end
    Put("w," .. what .. "," .. how .. Fields(item, auctionID, detail))
    if UNANSWERED[how] then SaveByItself(what .. ": " .. how) end
end

---------------------------------------------------------------- what is heard

FM.On("AUCTION_HOUSE_SHOW", function()
    open = true
    said, shown = {}, {}
    Put("o,open")
end)
FM.On("AUCTION_HOUSE_CLOSED", function()
    if open then Put("o,closed") end
    open = false
end)

for _, event in ipairs(EVENTS) do
    FM.On(event, function(...) OnEvent(event, ...) end)
end
for code, event in pairs(THROTTLE) do
    FM.On(event, function() OnThrottle(code) end)
end

FM.On("PLAYER_MONEY", function()
    if open then Put("o,gold" .. Fields(GetMoney and GetMoney())) end
end)

-- The bags changed: how many slots are free in all of them
FM.On("BAG_UPDATE_DELAYED", function()
    local count = C_Container and C_Container.GetContainerNumFreeSlots
    if not open or not count then return end
    local free = 0
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or 5 do
        local n = count(bag)
        if type(n) == "number" and not Secret(n) then free = free + n end
    end
    Put("o,bags," .. free)
end)

FM.On("PLAYER_REGEN_DISABLED", function() if open then Put("o,combat,1") end end)
FM.On("PLAYER_REGEN_ENABLED", function() if open then Put("o,combat,0") end end)
