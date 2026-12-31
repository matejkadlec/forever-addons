-- ForeverFreeMarket core/Rollups.lua, core/Store.lua and core/Codec.lua: an item's records read from their end and folded
-- by position (FRV-1224). Rules:
--   * FM.PruneDetail leaves the same item.d and item.r, byte for byte, as folding record by record did (Before, the function as
--     it was until 1.272.0), at every cut-off; how often it cuts a string does not grow with the records folded
--   * FM.LatestDeepRecord gives the record a look at every record of the item gives, whatever stands behind it
--   * FM.Enc gives the same text for the numbers it keeps as for those it works out

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua" }
local KEY = "2589"

-- FM.PruneDetail as it was until 1.272.0
local function Before(FM)
    local Enc, Dec, RecordMinutes = FM.Enc, FM.Dec, FM.RecordMinutes
    local math_floor, math_min, table_concat = math.floor, math.min, table.concat
    local string_find, string_sub, string_match = string.find, string.sub, string.match

    local function NextAnswers(list, before, key)
        local record = list and string_match(list, "^r[^;]*")
        if not record or string_find(record, "^r[^,]*,=") then return false end
        return FM.RecordAnswers(FM.Split(record, ","), before, key)
    end

    local function SplitLast(list)
        local lastStart = 1
        local pos = string_find(list, ";", 1, true)
        while pos do
            lastStart = pos + 1
            pos = string_find(list, ";", lastStart, true)
        end
        if list == "" then return "", nil end
        return string_sub(list, 1, lastStart - 1), string_sub(list, lastStart)
    end

    local function AddToRollup(item, f, key, answered)
        local minutes = Dec(string_sub(f[1], 2))
        if not minutes then return end
        local isDeep = string_sub(f[1], 1, 1) == "r"
        local day = math_floor(minutes / 1440)
        local minPrice = Dec(f[2])
        local othersPrice = FM.OthersMin(f, key)
        local qty = Dec(f[3]) or 0
        local sold, soldVal, amb, gap = 0, 0, 0, 0
        local w = 1 -- the scans the record holds (a merged deep record, field 23, FRV-436): its prices and units count as many
        if isDeep then
            w = Dec(f[23]) or 1
            gap = Dec(f[9]) or 0
            sold = Dec(f[10]) or 0
            soldVal = Dec(f[12]) or 0
            amb = Dec(f[13]) or 0
        end

        local rollups = item.r or ""
        local before, last = SplitLast(rollups)

        local n, nMin, minMin, sumMin, sumQty, rSold, rSoldVal, rAmb, rGap = 0, 0, nil, 0, 0, 0, 0, 0, 0
        local nOth, minOth, sumOth = 0, nil, 0
        -- nil = a day an older version began (measured, without the two): it stays without them
        local buyers, answers = 0, 0
        local merge = false
        if last then
            local lf = FM.Split(last, ",")
            if Dec(string_sub(lf[1], 2)) == day then
                merge = true
                n, nMin, minMin = Dec(lf[2]) or 0, Dec(lf[3]) or 0, Dec(lf[4])
                sumMin, sumQty = Dec(lf[5]) or 0, Dec(lf[6]) or 0
                rSold, rSoldVal, rAmb, rGap = Dec(lf[7]) or 0, Dec(lf[8]) or 0, Dec(lf[9]) or 0, Dec(lf[10]) or 0
                nOth, minOth, sumOth = FM.RollupOthers(lf)
                if rGap > 0 or lf[14] then buyers, answers = FM.RollupFlow(lf) end
            end
        end

        n = n + w
        if minPrice then
            nMin = nMin + w
            sumMin = sumMin + w * minPrice
            minMin = minMin and math_min(minMin, minPrice) or minPrice
        end
        if othersPrice then
            nOth = nOth + w
            sumOth = sumOth + w * othersPrice
            minOth = minOth and math_min(minOth, othersPrice) or othersPrice
        end
        sumQty = sumQty + w * qty
        rSold, rSoldVal, rAmb, rGap = rSold + sold, rSoldVal + soldVal, rAmb + amb, rGap + gap

        local fields = { "D" .. Enc(day), Enc(n), Enc(nMin), Enc(minMin), Enc(sumMin), Enc(sumQty),
            Enc(rSold), Enc(rSoldVal), Enc(rAmb), Enc(rGap) }
        -- others' prices apart only when yours made a difference that day
        if nOth ~= nMin or sumOth ~= sumMin or minOth ~= minMin then
            fields[11], fields[12], fields[13] = Enc(nOth), Enc(minOth), Enc(sumOth)
        end
        -- the day's buyers and answers (FRV-1020), of every measured gap: the line has one sum of them (field 10)
        if buyers then
            if gap > 0 then buyers = buyers + (Dec(f[22]) or 0) end
            if answered then answers = answers + 1 end
            if rGap > 0 or answers > 0 then
                for i = 11, 13 do fields[i] = fields[i] or "" end
                fields[14] = Enc(buyers)
                if answers > 0 then fields[15] = Enc(answers) end
            end
        end
        local out = table_concat(fields, ",")
        if merge then
            item.r = before .. out
        elseif rollups ~= "" then
            item.r = rollups .. ";" .. out
        else
            item.r = out
        end
    end

    local function PruneDetail(item, nowMinutes, key)
        local detail = item.d
        if not detail or detail == "" then return end
        local cutoff = nowMinutes - FM.LIMITS.detailHours * 60
        local first = RecordMinutes(detail)
        if not first or first >= cutoff then return end
        local lastFull -- fields of the last full deep record, to expand "=" records
        local priced -- fields of the last record with a price, which the next one can answer
        while detail ~= "" do
            local pos = string_find(detail, ";", 1, true)
            local record = pos and string_sub(detail, 1, pos - 1) or detail
            local minutes = RecordMinutes(record)
            if minutes and minutes >= cutoff then break end
            local f = FM.Split(record, ",")
            if f[2] == "=" then
                f = FM.ExpandUnchanged(f, lastFull)
            end
            if string_sub(record, 1, 1) == "r" and f[2] ~= "=" then lastFull = f end
            if (Dec(f[2]) or 0) > 0 then priced = f end
            detail = pos and string_sub(detail, pos + 1) or ""
            AddToRollup(item, f, key, priced ~= nil and NextAnswers(detail, priced, key))
        end
        -- "=" records refer to the previous full deep record: materialize those that lost it
        if lastFull and detail ~= "" then
            local records = FM.Split(detail, ";")
            local changed = false
            for i, record in ipairs(records) do
                local kind = string_sub(record, 1, 1)
                if kind == "r" then
                    local f = FM.Split(record, ",")
                    if f[2] ~= "=" then break end
                    records[i] = table_concat(FM.ExpandUnchanged(f, lastFull), ",")
                    changed = true
                    break
                end
            end
            if changed then detail = table_concat(records, ";") end
        end
        item.d = detail ~= "" and detail or nil
        FM.PruneRollups(item, nowMinutes)
    end

    return PruneDetail
end

local function Load(before)
    local FM = H.LoadAddon("addons/ForeverFreeMarket", FILES, before)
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

local FROM = 300 * 1440 -- the first record's minute

-- An item's records: n of them about `step` minutes apart, deep ones (some unchanged, merged, with yours among them, with
-- none listed or with nobody's price) and now and then a browse
local function Records(FM, rnd, n, step)
    local list, t = {}, FROM
    for i = 1, n do
        t = t + rnd(step)
        local kind = rnd(20)
        if kind == 1 then
            list[i] = table.concat({ "b" .. FM.Enc(t), FM.Enc(rnd(900)), FM.Enc(rnd(50)), rnd(3) == 1 and "1" or "" }, ",")
        elseif kind < 6 then
            list[i] = "r" .. FM.Enc(t) .. ",=," .. FM.Enc(rnd(60)) .. (rnd(3) == 1 and ",2" or "")
        else
            local f = {}
            for k = 1, 24 do f[k] = "" end
            f[1], f[2], f[3], f[4] = "r" .. FM.Enc(t), FM.Enc(400 + rnd(200)), FM.Enc(rnd(90)), FM.Enc(rnd(9))
            if kind == 6 then f[2], f[3], f[4] = "", "0", "0" end
            if rnd(5) > 1 then f[9] = FM.Enc(rnd(60)) end
            if rnd(3) == 1 then f[10], f[11], f[12], f[22] = FM.Enc(rnd(20)), "1", FM.Enc(rnd(9000)), FM.Enc(rnd(20)) end
            if rnd(6) == 1 then f[13] = FM.Enc(rnd(4)) end
            if rnd(2) == 1 then f[15], f[16] = FM.Enc(rnd(5)), FM.Enc(380 + rnd(200)) end
            if rnd(6) == 1 then f[20], f[21] = FM.Enc(400 + rnd(200)), rnd(3) == 1 and "" or FM.Enc(400 + rnd(200)) end
            if rnd(8) == 1 then f[23], f[24] = "2", "1" end
            local last = 24
            while f[last] == "" do last = last - 1 end
            list[i] = table.concat(f, ",", 1, last)
        end
    end
    return list, t
end

-- The newest daily lines an item can have before the fold: none, the day before, the first record's own day, that day begun by
-- an older version (measured, without buyers and answers)
local function Lines(FM)
    local day = math.floor(FROM / 1440)
    return { false, "D" .. FM.Enc(day - 1) .. ",2,2,b4,m8,a,1,b4,0,u,,,,1",
        "D" .. FM.Enc(day - 1) .. ",1,1,b4,b4,5,0,0,0,0;D" .. FM.Enc(day) .. ",3,3,b4,xc,f,1,b4,0,u,2,b5,ma,1,1",
        "D" .. FM.Enc(day) .. ",3,3,b4,xc,f,1,b4,0,u" }
end

H.test("fold: the same records and daily lines, byte for byte, as record by record, at every cut-off", function()
    local FM = Load()
    local rnd, Old = Random(7), Before(FM)
    local folded, whole, stay = 0, 0, 0
    for case = 1, 60 do
        local list, last = Records(FM, rnd, rnd(40), case % 3 == 0 and 1500 or 90)
        -- your posts of the item: a record at their price may show yours
        FM.R().posts = case % 2 == 0 and { table.concat({ FM.Enc(FROM + rnd(600)), "Tester", KEY, "1",
            FM.Enc(400 + rnd(200)), "3" }, ",") } or {}
        for _, r in ipairs(Lines(FM)) do
            for _, hours in ipairs({ -1, 0, 3, 24, 60, 100000 }) do
                local cutoff = hours < 0 and last + 1 or hours == 100000 and FROM or FROM + hours * 60 + rnd(60)
                local now = cutoff + FM.LIMITS.detailHours * 60
                local a = { d = table.concat(list, ";"), r = r or nil }
                local b = { d = a.d, r = a.r }
                Old(a, now, KEY)
                FM.PruneDetail(b, now, KEY)
                H.same(b, a, "case " .. case .. ", cut off after " .. hours .. " hours")
                if not b.d then whole = whole + 1 elseif b.r ~= (r or nil) then folded = folded + 1 else stay = stay + 1 end
            end
        end
    end
    H.eq(folded > 200 and whole > 200 and stay > 200, true, "(some folded, all, none: " .. folded .. ", " .. whole .. ", " .. stay .. ")")
end)

H.test("fold: how often it cuts a string does not grow with the records folded", function()
    local calls = 0
    local FM = Load(function(env)
        env.string = setmetatable({ sub = function(...)
            calls = calls + 1
            return string.sub(...)
        end }, { __index = string })
    end)
    local function Calls(n)
        local list = {}
        for i = 1, n do list[i] = "r" .. FM.Enc(FROM + i) .. "," .. FM.Enc(400 + i) .. ",5,2,5,5,b4,,1" end
        list[n + 1] = "r" .. FM.Enc(FROM + 1440 * 9) .. ",=,1"
        local item = { d = table.concat(list, ";") }
        FM.PruneDetail({ d = item.d }, FROM + 1440 * 9 + FM.LIMITS.detailHours * 60, KEY) -- (your posts are read once)
        calls = 0
        FM.PruneDetail(item, FROM + 1440 * 9 + FM.LIMITS.detailHours * 60, KEY)
        H.eq(FM.Dec(FM.Split(item.r, ",")[2]), n, "(all of them folded)")
        return calls
    end
    H.eq(Calls(200), Calls(20), "200 records as 20")
end)

H.test("newest record: read from the end, the one a look at every record finds", function()
    local FM = Load()
    local rnd, unchanged, none = Random(11), 0, 0
    -- the item's newest deep record, by every record of it
    local function Newest(item)
        local all = FM.DetailRecords(item)
        for i = #all, 1, -1 do
            if all[i][1]:sub(1, 1) == "r" then return all[i] end
        end
        return nil
    end
    local function Check(d, what)
        local item = { d = d }
        local want = Newest(item)
        H.same(FM.LatestDeepRecord(item), want, what)
        if not want then none = none + 1 end
        if d:match("[^;]*$"):find(",=,", 1, true) then unchanged = unchanged + 1 end
    end
    for case = 1, 400 do Check(table.concat((Records(FM, rnd, rnd(30), 90)), ";"), "case " .. case) end
    local full, same, browse = "ra,2s,5,1", "rb,=,f", "bc,2s,5"
    Check(full .. ";" .. string.rep(same .. ";", 300) .. same, "a full record far behind 301 unchanged ones")
    Check(full .. ";" .. string.rep(browse .. ";", 300) .. browse, "a deep one far behind 301 browses")
    Check(browse, "a browse alone")
    Check(same, "an unchanged one alone")
    Check(full, "one alone")
    H.eq(FM.LatestDeepRecord({}), nil, "no records")
    H.eq(FM.LatestDeepRecord(nil), nil, "no item")
    H.eq(unchanged > 20 and none > 0, true, "(unchanged ones and lists without one among them)")
end)

H.test("codec: a number kept has the text of one worked out", function()
    local FM = Load()
    local digits = "0123456789abcdefghijklmnopqrstuvwxyz"
    local function Text(n)
        local out = ""
        repeat
            out = digits:sub(n % 36 + 1, n % 36 + 1) .. out
            n = math.floor(n / 36)
        until n == 0
        return out
    end
    for n = 0, 5000 do
        if FM.Enc(n) ~= Text(n) then H.eq(FM.Enc(n), Text(n), n) end
    end
    local rnd = Random(3)
    for _ = 1, 2000 do
        local n = rnd(2000000000)
        if FM.Enc(n) ~= Text(n) then H.eq(FM.Enc(n), Text(n), n) end
    end
    H.same({ FM.Enc(2046.4), FM.Enc(2046.5), FM.Enc(2047.5), FM.Enc(-2047) }, { Text(2046), Text(2047), Text(2048), "-" .. Text(2047) },
        "rounded, and under 0")
end)
