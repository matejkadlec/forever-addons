-- ForeverFreeMarket core/SavedSize.lua: how large the saved file is, by part, and the AddOn's memory (FRV-879). Rules:
--   * the size is that of the file as the client writes it: keys, values, a line each
--   * the parts add up to the total, a realm without data takes 0
--   * nothing is measured before it is asked for; the result is kept until much of the data goes
--   * the reading ends a frame's work when its time is over

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "core/SavedLimit.lua", "core/SavedSize.lua", "scan/Diff.lua",
    "scan/Snapshot.lua", "core/SlashCommands.lua" }
local HERE, OTHER = "TestRealm-Alliance", "TestRealm-Horde"

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES, function(env) env.JimsForeverAddOnsDB = { updated = 5 } end)
    FM.UsualDay = function(t) return math.floor(t / 86400) end -- (trade/calc/Usual.lua)
    env.clock = FM.EPOCH + 900 * 86400
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    FM.R()
    env.FlushTimers()
    return FM, env
end

-- The file as the client writes it (the maintainer's, 2027-01-02)
local function Serialize(value)
    if type(value) == "string" then return '"' .. value .. '"' end
    if type(value) == "number" then return string.format("%.16g", value) end
    if type(value) ~= "table" then return tostring(value) end
    local out, n = { "{\r\n" }, #value
    for key, v in pairs(value) do
        local listed = type(key) == "number" and key >= 1 and key <= n and key % 1 == 0
        out[#out + 1] = (listed and "" or "[" .. Serialize(key) .. "] = ") .. Serialize(v) .. ",\r\n"
    end
    out[#out + 1] = "}"
    return table.concat(out)
end

local function File(env)
    return "\r\nForeverMarketDB = " .. Serialize(env.ForeverMarketDB) .. "\r\nJimsForeverAddOnsDB = " .. Serialize(env.JimsForeverAddOnsDB) .. "\r\n"
end

-- The bytes of one entry of a table
local function Entry(key, value) return #("[" .. Serialize(key) .. "] = " .. Serialize(value) .. ",\r\n") end

local function Measure(FM, env)
    local size
    FM.MeasureSaved(function(s, err)
        H.eq(err, nil, "no error")
        size = s
    end)
    env.FlushTimers()
    return size
end

local function Printed(env) return table.concat(env.printed, "\n") end

H.test("saved size: the parts of a small realm are the lengths of what it holds", function()
    local FM, env = Load()
    FM.db.realms = { [HERE] = {
        items = { ["2589"] = { d = "r1,2;r3,4", r = "D1,5", m = "M1", s = "s1", a = "a22", v = 3 } },
        last = { t = 12, fp = { ["2589"] = "1:2" } },
        gearDays = { [900] = { a = 1.5 } },
        posts = { "one", "three" },
        half = 0.1, flag = true,
    } }
    local sums = Measure(FM, env).realms[HERE]
    H.same(sums, {
        total = sums.total,
        records = Entry("d", "r1,2;r3,4"),
        history = Entry("r", "D1,5") + Entry("m", "M1"),
        searches = Entry("s", "s1") + Entry("a", "a22"),
        last = Entry("last", { t = 12, fp = { ["2589"] = "1:2" } }),
        gear = Entry("gearDays", { [900] = { a = 1.5 } }),
        logs = Entry("posts", { "one", "three" }),
        other = Entry("items", { ["2589"] = { v = 3 } }) + Entry("half", 0.1) + Entry("flag", true),
    }, "each part")
end)

H.test("saved size: the total is the file's length, the parts add up to it, an empty realm takes 0", function()
    local FM, env = Load()
    local r = FM.R()
    for i = 1, 500 do r.items[tostring(i)] = { d = ("x"):rep(i), r = "D" .. i, q = i } end
    r.plans = { "a", "b", [7] = "sparse" }
    FM.db.realms[OTHER] = {}
    local size = Measure(FM, env)
    H.eq(size.all.total, #File(env), "the file")
    H.eq(size.realms[OTHER].total, 0, "nothing in it")
    for _, sums in ipairs({ size.all, size.realms[HERE] }) do
        local total = 0
        for _, part in ipairs(FM.SAVED_PARTS) do total = total + sums[part.id] end
        H.eq(total, sums.total, "the parts")
    end
end)

H.test("saved size: measured when asked for the first time, in slices, then kept until data goes", function()
    local FM, env = Load()
    local r, runs, Real = FM.R(), 0, FM.MeasureSaved
    for i = 1, 3000 do r.items[tostring(i)] = { d = "r" .. i } end
    FM.MeasureSaved = function(...)
        runs = runs + 1
        return Real(...)
    end
    FM.CheckSaved()
    env.FlushTimers()
    H.eq(runs, 0, "the login's count measures nothing")
    local looks, got = 0, {}
    FM.FrameTimeLeft = function()
        looks = looks + 1
        return false
    end
    local function Ask() FM.SavedBytes(function(size) got[#got + 1] = size end) end
    Ask()
    Ask()
    H.same({ runs, #got, looks }, { 1, 0, 1 }, "one reading for both, its frame over at the first look")
    env.FlushTimers()
    H.same({ runs, #got, got[1] == got[2], looks > 20 }, { 1, 2, true, true }, "both have it")
    Ask()
    H.same({ runs, #got }, { 1, 3 }, "kept: at once")
    FM.ForgetSavedBytes()
    Ask()
    FM.ForgetSavedBytes() -- data goes while it is read
    env.FlushTimers()
    H.same({ runs, #got }, { 3, 4 }, "read again, and once more for what went meanwhile")
end)

H.test("saved size: a failed reading answers nil and the next one starts anew", function()
    local FM, env = Load()
    local Real, errors, got = FM.MeasureSaved, 0, {}
    env.geterrorhandler = function() return function() errors = errors + 1 end end
    FM.MeasureSaved = function(onDone) onDone(nil, "broken") end
    FM.SavedBytes(function(size) got[#got + 1] = size or "none" end)
    FM.MeasureSaved = Real
    FM.SavedBytes(function(size) got[#got + 1] = size or "none" end)
    env.FlushTimers()
    H.same({ errors, got[1], type(got[2]) }, { 1, "none", "table" }, "the error is said, then the size")
end)

H.test("saved size: the texts: the largest part first, small ones in other, MB and KB", function()
    local FM = Load()
    local MB = 1024 * 1024
    H.same({ FM.FormatBytes(36.4 * MB), FM.FormatBytes(9.96 * MB), FM.FormatBytes(3.27 * MB), FM.FormatBytes(2048) },
        { "36 MB", "10 MB", "3.3 MB", "2 KB" }, "sizes")
    local all = { records = 11 * MB, history = 14 * MB, searches = 0.01 * MB, last = 3 * MB, gear = 0, logs = 2 * MB, other = MB, total = 31.01 * MB }
    H.eq(FM.SavedBytesText({ all = all }), "about 31 MB (price history 14 MB, price records 11 MB, latest snapshot 3.0 MB, logs 2.0 MB, other 1.0 MB)", "the line")
end)

H.test("saved size: /ffm status prints the memory, the size and the other realms' once measured", function()
    local FM, env = Load()
    FM.db.realms[OTHER] = { posts = { ("x"):rep(3 * 1024 * 1024) } }
    local updates, asked = 0, nil
    env.UpdateAddOnMemoryUsage = function() updates = updates + 1 end
    env.GetAddOnMemoryUsage = function(name)
        asked = name
        return 74.1 * 1024
    end
    env.printed = {}
    env.SlashCmdList[next(env.SlashCmdList)]("status")
    env.FlushTimers()
    local text = Printed(env)
    for _, part in ipairs({ "74 MB", "about 3.0 MB (logs 3.0 MB, other ", "Of it " .. OTHER }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
    H.same({ updates, asked }, { 1, "ForeverFreeMarket" }, "this AddOn's memory, read once")
end)

H.test("saved size: no memory line for a secret value or a client without the calls", function()
    local FM, env = Load()
    env.UpdateAddOnMemoryUsage, env.GetAddOnMemoryUsage = nil, nil
    H.eq(FM.AddOnMemory(), nil, "without the calls")
    env.UpdateAddOnMemoryUsage, env.GetAddOnMemoryUsage = function() end, function() return 5 end
    H.eq(FM.AddOnMemory(), 5 * 1024, "in bytes")
    FM.IsSecret = function() return true end
    H.eq(FM.AddOnMemory(), nil, "secret")
end)
