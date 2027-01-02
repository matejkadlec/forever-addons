-- ForeverFreeMarket core/Records.lua and core/Rollups.lua: the compact format of an item's per-scan records beside the old one
-- (FRV-883). Rules (addons/ForeverFreeMarket/REFERENCE.md, Data format):
--   * tests/fixtures/record_cases.txt: a record packed behind the one before it has exactly that text and reads back field for
--     field; tests/tools/test_record_formats.py holds fm_analyze.py's reader against the same lines
--   * a record the compact format cannot hold exactly stays as it is; random records of every kind read back as they were
--   * an item in the old format, in the compact one and a mixed one give the same records, newest record, sales a day and daily
--     lines at every cut-off, and what stays after a fold reads the same
--   * records added one by one (merged ones too) read as those an older build would have written
--   * the first record of an item is in the old format, also after a fold; compact ones without one before them (an older build
--     folded it) are left out and dropped by the next fold
--   * an older build takes a compact record's time for one far ahead: its fold stops there

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua" }
local KEY = "2589"
local FROM = 300 * 1440 -- the first record's minute

local function Load()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    return FM
end

-- The same numbers at every run
local function Random(seed)
    return function(n)
        seed = (seed * 16807) % 2147483647
        return seed % n + 1
    end
end

-- A list of records (texts in the old format) as this AddOn saves them; from: the first place it packs (a mixed item)
local function Pack(FM, list, from)
    local out, before = {}, nil
    for i, record in ipairs(list) do
        out[i] = i >= (from or 1) and FM.PackRecord(record, before) or record
        before = FM.RecordMinutes(record)
    end
    return table.concat(out, ";")
end

-- The records of a scan log's item, oldest first: full ones of every kind (gear and stackable, with sales, yours, full
-- depth, merged, nothing listed), unchanged ones and browses
local function Records(FM, rnd, n, step)
    local Enc, list, t = FM.Enc, {}, FROM
    local price = 400
    for i = 1, n do
        local gap = rnd(step)
        t = t + gap
        local kind = rnd(20)
        if kind == 1 then
            list[i] = "b" .. Enc(t) .. "," .. Enc(rnd(900)) .. "," .. Enc(rnd(50)) .. (rnd(3) == 1 and ",1" or "")
        elseif kind <= 3 and i > 1 then
            list[i] = "r" .. Enc(t) .. ",=," .. Enc(gap) .. (rnd(3) == 1 and ",2" or "")
        else
            local f = {}
            for k = 1, 22 do f[k] = "" end
            if rnd(2) == 1 then price = 300 + rnd(400) end
            local qty = rnd(90)
            f[1], f[2], f[3], f[4] = "r" .. Enc(t), Enc(price), Enc(qty), Enc(rnd(2) == 1 and qty or rnd(9))
            f[5] = Enc(rnd(3) == 1 and qty or rnd(qty))
            f[6] = rnd(2) == 1 and f[5] or Enc(qty)
            f[7] = rnd(2) == 1 and f[2] or Enc(price + rnd(90))
            if kind == 4 then f[2], f[3], f[4], f[5], f[6], f[7] = "", "0", "0", "", "", "" end
            if rnd(6) > 1 then
                f[9] = Enc(rnd(4) == 1 and rnd(90) or gap + rnd(2) - 1)
                f[22] = "0"
                if rnd(3) == 1 then
                    f[10], f[12] = Enc(rnd(20)), Enc(rnd(9000))
                    f[11] = rnd(2) == 1 and f[10] or "1"
                    f[22] = rnd(2) == 1 and f[10] or Enc(rnd(20))
                end
                if rnd(5) == 1 then f[13] = Enc(rnd(4)) end
                if rnd(5) == 1 then f[14] = Enc(rnd(4)) end
                if rnd(2) == 1 then f[15], f[16] = Enc(rnd(5)), rnd(2) == 1 and f[2] or rnd(3) == 1 and f[7] or Enc(280 + rnd(400)) end
            end
            if rnd(8) == 1 then f[8], f[20], f[21] = "2", Enc(price), rnd(3) == 1 and "" or Enc(price + 5) end
            if rnd(6) == 1 then f[17] = "b4:5/b9:2" end
            if rnd(9) == 1 then f[18], f[19] = "b4:5:2", "b4:1" end
            if rnd(8) == 1 then f[23] = "2" if rnd(2) == 1 then f[24] = "1" end end
            list[i] = table.concat(f, ",")
        end
    end
    return list, t
end

H.test("record formats: the shared cases pack and read back", function()
    local FM = Load()
    local cases, before = 0, nil
    for line in io.lines("tests/fixtures/record_cases.txt") do
        local word, rest = line:match("^(%l+) (.*)$")
        if word == "before" then
            before = rest
        elseif word == "old" then
            local old, new = rest:match("^(%S+) new (%S+)$")
            H.eq(FM.PackRecord(old, FM.RecordMinutes(before)), new, "packed: " .. old)
            local read = FM.RecordFieldsAt(before .. ";" .. new, #before + 2, FM.RecordMinutes(old))
            H.eq(table.concat(read, ","), old, "read back: " .. new)
            cases = cases + 1
        end
    end
    H.eq(cases >= 15, true, "cases: " .. cases)
end)

H.test("record formats: a record the compact one cannot hold stays as it is", function()
    local FM = Load()
    local function Full(t, tail) return "r" .. FM.Enc(t) .. tail end
    local TAIL = ",b4,5,5,5,5,b4,,1o,,,,,,,,,,,,,0"
    local function Packed(record, before) return FM.PackRecord(record, before) ~= record end
    H.eq(Packed(Full(FROM + 60, TAIL), FROM), true, "an hour later")
    H.eq(Packed(Full(FROM + 1295, TAIL), FROM), true, "the longest time")
    for name, case in pairs({
        ["the first one"] = { Full(FROM, TAIL), nil },
        ["the same minute"] = { Full(FROM, TAIL), FROM },
        ["one before it"] = { Full(FROM - 5, TAIL), FROM },
        ["too long after"] = { Full(FROM + 1296, TAIL), FROM },
        ["unchanged"] = { Full(FROM + 60, ",=,1o"), FROM },
        ["a browse"] = { "b" .. FM.Enc(FROM + 60) .. ",b4,5", FROM },
        ["few fields"] = { Full(FROM + 60, ",b4,5,5,5,5,b4,,1o"), FROM },
        ["an empty last field"] = { Full(FROM + 60, TAIL .. ",2,"), FROM },
        ["sold without its value"] = { Full(FROM + 60, ",b4,5,5,5,5,b4,,1o,1,1,,,,,,,,,,,0"), FROM },
        ["a price without the units near it"] = { Full(FROM + 60, ",b4,5,5,,5,b4,,1o,,,,,,,,,,,,,0"), FROM },
        ["no units"] = { Full(FROM + 60, ",b4,,5,5,5,b4,,1o,,,,,,,,,,,,,0"), FROM },
        ["a stamp with a leading zero"] = { "r0" .. FM.Enc(FROM + 60) .. TAIL, FROM },
    }) do
        H.eq(Packed(case[1], case[2]), false, name)
    end
end)

H.test("record formats: old, compact and mixed items read and fold the same", function()
    local FM = Load()
    local rnd, packed, folded = Random(11), 0, 0
    for case = 1, 60 do
        local list, last = Records(FM, rnd, rnd(40), case % 4 == 0 and 1500 or 90)
        local old = { d = table.concat(list, ";") }
        local items = { compact = { d = Pack(FM, list) }, mixed = { d = Pack(FM, list, rnd(#list)) } }
        if items.compact.d ~= old.d then packed = packed + 1 end
        FM.R().posts = case % 2 == 0 and { table.concat({ FM.Enc(FROM + rnd(600)), "Tester", KEY, "1", FM.Enc(300 + rnd(400)), "3" }, ",") } or {}
        local function Look(item)
            FM.R().items[KEY] = item
            return { records = FM.DetailRecords(item), latest = FM.LatestRecord(KEY), deep = FM.LatestDeepRecord(item),
                sold = FM.SoldPerDay(KEY, last), newest = FM.NewestMinutes(item.d) }
        end
        for name, item in pairs(items) do
            H.same(Look(item), Look(old), "case " .. case .. ", " .. name)
            for _, hours in ipairs({ 0, 3, 24, 60, 100000 }) do
                local now = (hours == 100000 and last + 1 or FROM + hours * 60 + rnd(60)) + FM.LIMITS.detailHours * 60
                local a, b = { d = old.d }, { d = item.d }
                FM.PruneDetail(a, now, KEY)
                FM.PruneDetail(b, now, KEY)
                H.eq(b.r, a.r, "case " .. case .. ", " .. name .. ": daily lines after " .. hours .. " hours")
                H.same(Look(b), Look(a), "case " .. case .. ", " .. name .. ": what stays after " .. hours .. " hours")
                H.eq(b.d == nil or b.d:find("^[rb]") ~= nil, true, "its first record is in the old format")
                if a.r and a.d then folded = folded + 1 end
            end
        end
    end
    H.eq(packed > 40 and folded > 100, true, "(" .. packed .. " packed, " .. folded .. " folded in part)")
end)

H.test("record formats: records added one by one read as an older build's, merged ones too", function()
    local FM = Load()
    local rnd, merges = Random(5), 0
    for case = 1, 40 do
        local list, last = Records(FM, rnd, 40, case % 2 == 0 and 20 or 70)
        local item, old = FM.Item(KEY), {}
        item.d = nil
        for i, record in ipairs(list) do
            FM.AppendDetail(KEY, record, last)
            -- FM.AppendDetail as it was until 1.291
            local merged = #old > 0 and FM.MergeDetail(old[#old], record, function() return table.concat(old, ";", 1, #old - 1) end)
            if merged then old[#old] = merged merges = merges + 1 else old[#old + 1] = record end
            H.same(FM.DetailRecords(item), FM.DetailRecords({ d = table.concat(old, ";") }), "case " .. case .. ", record " .. i)
        end
        H.eq(#item.d < #table.concat(old, ";"), true, "case " .. case .. ": shorter")
    end
    H.eq(merges > 30, true, "(" .. merges .. " merged)")
end)

H.test("record formats: compact records without the one before them are left out, and dropped by the next fold", function()
    local FM = Load()
    local list = {}
    for i = 1, 4 do list[i] = "r" .. FM.Enc(FROM + i * 60) .. ",b4," .. i .. ",5,5,5,b4,,1o,,,,,,,,,,,,,0" end
    local packed = Pack(FM, list):gsub("^[^;]*;", "")
    H.eq(packed:sub(1, 1), "c", "starts with a compact one")
    local newer = "r" .. FM.Enc(FROM + 600) .. ",b4,9,5,5,5,b4,,1o,,,,,,,,,,,,,0"
    local item = { d = packed .. ";" .. newer }
    local read = FM.DetailRecords(item)
    H.eq(#read, 1, "records read")
    H.eq(read[1][3], "9", "the one with a time")
    FM.PruneDetail(item, FROM + 600, KEY)
    H.eq(item.d, newer, "what the fold leaves")
    item = { d = packed }
    FM.PruneDetail(item, FROM + 600, KEY)
    H.eq(item.d, nil, "nothing left")
    H.eq(FM.NewestMinutes(packed), nil, "no time")
end)

H.test("record formats: an older build takes a compact record for one far ahead", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", FILES, function(env) env.tonumber = H.ClientToNumber end)
    local rnd, seen = Random(3), 0
    for _ = 1, 30 do
        for record in Pack(FM, (Records(FM, rnd, 40, 90))):gmatch("[^;]+") do
            if not record:find("^[rb]") then
                seen = seen + 1
                -- (the newest time a record can have in 2028)
                H.eq((FM.RecordMinutes(record) or 0) > 1576800, true, record)
            end
        end
    end
    H.eq(seen > 500, true, "compact ones: " .. seen)
end)
