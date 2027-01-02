local ADDON_NAME, FM = ...

-- How large the saved file is, by part, and how much memory the AddOn takes (FRV-879): /ffm status and Settings > About show
-- it. Nothing is measured before one of them asks; the reading is cut into slices (FM.ReadSaved, core/SavedLimit.lua) and
-- its result kept for the session. How many values the file holds, which is what the game limits: core/SavedLimit.lua.
-- Rules: REFERENCE.md, Data format, The saved file's size. Tests: savedsize_test.lua

local type, pairs, ipairs, tostring = type, pairs, ipairs, tostring
local math_floor = math.floor
local string_format = string.format
local table_sort, table_concat = table.sort, table.concat

-- The parts in the order of ties, as the texts name them
local PARTS = {
    { id = "records", label = "price records" },
    { id = "history", label = "price history" },
    { id = "searches", label = "searches" },
    { id = "last", label = "latest snapshot" },
    { id = "gear", label = "gear days" },
    { id = "logs", label = "logs" },
    { id = "other", label = "other" },
}
FM.SAVED_PARTS = PARTS

-- The part of an item's fields and of a realm's; every other field is "other"
local ITEM_FIELDS = { d = "records", r = "history", m = "history", s = "searches", a = "searches" }
local REALM_FIELDS = { last = "last", gearDays = "gear" }
for _, name in ipairs({ "posts", "invoices", "buys", "vendor", "crafts", "gold", "events", "eventsKept", "track", "farm", "gather",
    "seeds", "deposits", "batches", "scans", "scanLog", "plans", "snipe", "buyLog", "searchLog", "heldLog", "clickLog" }) do
    REALM_FIELDS[name] = "logs"
end

---------------------------------------------------------------- measuring

-- The file as the client writes it, one entry a line: ["key"] = value, or value, for a list's entry, no indentation,
-- lines that end in two characters, tables as { and } on lines of their own. Escaped characters are not looked for
local LINE, TABLE = 3, 4

local function Length(value)
    local kind = type(value)
    if kind == "string" then return #value + 2 end
    if kind == "number" then return #string_format("%.16g", value) end
    return #tostring(value)
end

local function NewSums()
    local sums = { total = 0 }
    for _, part in ipairs(PARTS) do sums[part.id] = 0 end
    return sums
end

-- Measures the saved file; onDone(size, err). size = { all = sums, realms = { [bucket key] = sums } }, sums = { total, and the
-- bytes of each part by its id }. What belongs to no realm, the realms' keys included, is in size.all.other alone
function FM.MeasureSaved(onDone)
    local size = { all = NewSums(), realms = {} }
    local function Add(part, bytes)
        for _, sums in ipairs(part) do
            sums[part.id] = sums[part.id] + bytes
            sums.total = sums.total + bytes
        end
    end
    -- a part of the file: whose sums it counts to, its id, inside: the part of the tables and values under a key
    local function Part(realm, id, inside)
        return { size.all, realm, id = id, inside = inside }
    end
    local account = Part(nil, "other")
    -- the two variables' own lines
    Add(account, 2 * LINE + 2 * TABLE + #"ForeverMarketDB = " + #"JimsForeverAddOnsDB = ")
    FM.ReadSaved(function(Push)
        for key, r in pairs(FM.db.realms) do
            if type(r) == "table" then
                local sums = NewSums()
                size.realms[key] = sums
                local byId = {}
                for _, part in ipairs(PARTS) do byId[part.id] = Part(sums, part.id) end
                local other = byId.other
                local item = Part(sums, "other", function(field) return byId[ITEM_FIELDS[field]] or other end)
                local items = Part(sums, "other", function() return item end)
                for name, value in pairs(r) do
                    if name == "last" then value = FM.OwnLast(r) end -- (the Market Data's stand-in is never saved, FRV-817)
                    if value ~= nil then
                        local part = byId[REALM_FIELDS[name]] or other
                        Add(part, LINE + Length(name) + 5)
                        if type(value) == "table" then
                            Add(part, TABLE)
                            Push(value, name == "items" and items or part)
                        else
                            Add(part, Length(value))
                        end
                    end
                end
                Add(account, LINE + Length(key) + 5 + TABLE)
            end
        end
        for name, value in pairs(FM.db) do
            Add(account, LINE + Length(name) + 5 + (type(value) == "table" and TABLE or Length(value)))
            if type(value) == "table" and name ~= "realms" then Push(value, account) end
        end
        if type(JimsForeverAddOnsDB) == "table" then Push(JimsForeverAddOnsDB, account) end
    end, function(key, value, listed, part, Push)
        local bytes = listed and LINE or LINE + Length(key) + 5
        local into = part.inside and part.inside(key) or part
        if type(value) == "table" then
            Add(into, bytes + TABLE)
            Push(value, into)
        else
            Add(into, bytes + Length(value))
        end
    end, function(err) onDone(size, err) end)
end

---------------------------------------------------------------- kept for the session

local kept             -- the size measured in this session
local waiting          -- who asked while it is measured, nil while it is not
local outdated = false -- data went meanwhile: it is measured again

-- The size of the saved file: onDone(size) at once when it is known, else once it is measured; nil when that failed
function FM.SavedBytes(onDone)
    if kept then return onDone(kept) end
    if waiting then
        waiting[#waiting + 1] = onDone
        return
    end
    if not (FM.db and type(FM.db.realms) == "table" and C_Timer and C_Timer.After) then return onDone(nil) end
    waiting = { onDone }
    local function Measure()
        outdated = false
        FM.MeasureSaved(function(size, err)
            if outdated and not err then return Measure() end
            if err and geterrorhandler then geterrorhandler()(err) end
            kept = not err and size or nil
            local asked = waiting
            waiting = nil
            for _, fn in ipairs(asked) do fn(kept) end
        end)
    end
    Measure()
end

-- After much of the data went (a wipe, room made for the game's limit): the next one who asks gets a new reading
function FM.ForgetSavedBytes()
    kept, outdated = nil, true
end

---------------------------------------------------------------- the memory

-- The AddOn's memory in bytes, nil when the client does not say. UpdateAddOnMemoryUsage reads every AddOn's at once and is
-- expensive (Blizzard's AddOn list calls it at most every 15 s): only /ffm status asks
function FM.AddOnMemory()
    if type(UpdateAddOnMemoryUsage) ~= "function" or type(GetAddOnMemoryUsage) ~= "function" then return nil end
    UpdateAddOnMemoryUsage()
    local kilobytes = GetAddOnMemoryUsage(ADDON_NAME)
    if FM.IsSecret(kilobytes) or type(kilobytes) ~= "number" or kilobytes <= 0 then return nil end
    return kilobytes * 1024
end

---------------------------------------------------------------- the texts

local KB, MB = 1024, 1024 * 1024
local SMALL = 0.05 * MB -- a part below this counts as other

-- "36 MB", "3.3 MB", "740 KB", as the AddOn list and the Explorer count them
function FM.FormatBytes(bytes)
    if bytes >= 9.95 * MB then return string_format("%d MB", math_floor(bytes / MB + 0.5)) end
    if bytes >= 0.1 * MB then return string_format("%.1f MB", bytes / MB) end
    return string_format("%d KB", math_floor(bytes / KB + 0.5))
end

-- "about 36 MB (price records 14 MB, price history 11 MB, ...)", the largest part first, other last
function FM.SavedBytesText(size)
    local list, other = {}, size.all.other
    for i, part in ipairs(PARTS) do
        local bytes = size.all[part.id]
        if part.id ~= "other" then
            if bytes < SMALL then other = other + bytes else list[#list + 1] = { label = part.label, bytes = bytes, i = i } end
        end
    end
    table_sort(list, function(a, b)
        if a.bytes ~= b.bytes then return a.bytes > b.bytes end
        return a.i < b.i
    end)
    list[#list + 1] = { label = "other", bytes = other }
    for i, part in ipairs(list) do list[i] = part.label .. " " .. FM.FormatBytes(part.bytes) end
    return "about " .. FM.FormatBytes(size.all.total) .. " (" .. table_concat(list, ", ") .. ")"
end

-- { label, text } for each realm and faction you are not logged in on, the largest first
function FM.SavedBytesOthers(size)
    local list = {}
    local _, others = FM.SavedBuckets()
    for _, bucket in ipairs(others) do
        local sums = size.realms[bucket.key]
        if sums then list[#list + 1] = { key = bucket.key, bytes = sums.total } end
    end
    table_sort(list, function(a, b)
        if a.bytes ~= b.bytes then return a.bytes > b.bytes end
        return tostring(a.key) < tostring(b.key)
    end)
    for i, entry in ipairs(list) do list[i] = { FM.SavedBucketLabel(entry.key), "about " .. FM.FormatBytes(entry.bytes) } end
    return list
end

-- The lines of /ffm status: the memory at once, the size when it is measured
function FM.PrintSavedBytes()
    local memory = FM.AddOnMemory()
    if memory then FM.Print("Memory:", FM.FormatBytes(memory)) end
    FM.SavedBytes(function(size)
        if not size then return end
        FM.Print("Size of the saved data:", FM.SavedBytesText(size))
        for _, line in ipairs(FM.SavedBytesOthers(size)) do FM.Print("Of it " .. line[1] .. ":", line[2]) end
    end)
end
