-- ForeverFreeMarket core/Codec.lua and the format helpers of core/Core.lua

local H = require("harness")

local function Load()
    return H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua" })
end

H.test("codec: numbers are stored base36, rounded, nil as empty", function()
    local FM = Load()
    H.eq(FM.Enc(0), "0", "0")
    H.eq(FM.Enc(35), "z", "35")
    H.eq(FM.Enc(36), "10", "36")
    H.eq(FM.Enc(1390), "12m", "1390")
    H.eq(FM.Enc(2.5), "3", "2.5 rounds half up")
    H.eq(FM.Enc(-37), "-11", "negative")
    H.eq(FM.Enc(nil), "", "nil")
    H.eq(FM.Dec("12m"), 1390, "decode")
    H.eq(FM.Dec(""), nil, "empty decodes to nil")
end)

-- FRV-924: the game's tonumber answers 2^32-1 for every larger number of another base than 10
H.test("codec: a number above 2^32-1 reads back as it was written with the game's tonumber", function()
    local calls = 0
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua" }, function(env)
        env.tonumber = function(...)
            calls = calls + 1
            return H.ClientToNumber(...)
        end
    end)
    H.eq(H.ClientToNumber("1z141z4", 36), 4294967295, "2^32 as the game reads it")
    H.eq(H.ClientToNumber("99999999999"), 99999999999, "base 10 has no such limit")
    for _, n in ipairs({ 2176782335, 2176782336, 4294967294, 4294967295, 4294967296, 8589934590, 99999999999, 2 ^ 53 }) do
        H.eq(FM.Dec(FM.Enc(n)), n, string.format("Dec(Enc(%.0f))", n))
    end
    H.eq(FM.Dec("zz.zzzzzzz"), nil, "no number")
    -- the scan reads its numbers one by one: those of up to 6 digits take one call, as ever
    calls = 0
    H.eq(FM.Dec("zzzzzz"), 2176782335, "the largest number of 6 digits")
    H.eq(calls, 1, "one call")
end)

H.test("codec: timestamps are minutes since 2026-01-01 UTC", function()
    local FM = Load()
    H.eq(FM.EPOCH, 1767225600, "epoch")
    H.eq(FM.Stamp(FM.EPOCH + 90), "1", "90 s after the epoch is minute 1")
    H.eq(FM.Unstamp("1"), FM.EPOCH + 60, "minute 1")
    H.eq(FM.Unstamp(""), nil, "empty stamp")
end)

H.test("codec: seller hashes stay the same across versions", function()
    -- stored fingerprints carry these hashes: a changed hash would turn every auction into a repost
    local FM = Load()
    H.eq(FM.Hash("Thrall"), "rwh8", "Thrall")
    H.eq(FM.Hash("Jaina"), "9jzc", "Jaina")
    H.eq(FM.Hash(""), "?", "no name")
    H.eq(FM.Hash(nil), "?", "nil")
end)

H.test("codec: split keeps empty fields", function()
    local FM = Load()
    H.same(FM.Split("a,,b", ","), { "a", "", "b" }, "a,,b")
    H.same(FM.Split("a,", ","), { "a", "" }, "trailing separator")
    H.same(FM.Split("", ","), {}, "empty string")
    H.same(FM.Split(nil, ","), {}, "nil")
end)

-- FRV-566: a record goes through the client's strsplit, a list that grows with the data through the loop (the pieces of
-- strsplit are return values, of which Lua allows some thousands); outside the client (the feed service) the loop alone
H.test("codec: split gives the same pieces through the client's strsplit and without it", function()
    local calls = 0
    local with = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua" }, function(env)
        local real = env.strsplit
        env.strsplit = function(...)
            calls = calls + 1
            return real(...)
        end
    end)
    local without = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua" }, function(env) env.strsplit = nil end)
    local function Both(s, sep, want, what)
        H.same(with.Split(s, sep), want, what .. ", strsplit")
        H.same(without.Split(s, sep), want, what .. ", the loop")
    end
    Both("a,,b", ",", { "a", "", "b" }, "an empty piece")
    Both("a,", ",", { "a", "" }, "an empty piece at the end")
    Both(",a", ",", { "", "a" }, "... at the start")
    Both(",", ",", { "", "" }, "a separator alone")
    Both("abc", ",", { "abc" }, "one piece")
    for _, sep in ipairs({ "%", ".", "-", "|", "+", "^", "$", "*", "?", "[", "(" }) do
        Both("1" .. sep .. "x" .. sep .. sep .. "2", sep, { "1", "x", "", "2" }, "the magic character " .. sep)
    end
    calls = 0
    Both("", ",", {}, "an empty string")
    Both(nil, ",", {}, "nil")
    H.eq(calls, 0, "neither asks the client")
    -- a long list: 20,000 pieces, more than a function can return
    local list, pieces = {}, 20000
    for i = 1, pieces do list[i] = tostring(i % 10) end
    local long = table.concat(list, ";")
    Both(long, ";", list, "a list of 20,000")
    H.eq(calls, 0, "the loop's work")
    Both(long:sub(1, 999), ";", { unpack(list, 1, 500) }, "500 pieces in 999 characters")
    H.eq(calls, 1, "the client's")
end)

H.test("codec: item keys are plain item IDs, from links first", function()
    local FM = Load()
    local link = "|cffffffff|Hitem:2589:0:0:0:0:0:0:0|h[Linen Cloth]|h|r"
    H.same(FM.KeysFromText(link .. " 4306"), { "2589" }, "a link wins over loose numbers")
    H.same(FM.KeysFromText("2589 2592"), { "2589", "2592" }, "plain IDs")
    H.same(FM.KeysFromText(nil), {}, "nil")
    H.eq(FM.KeyFromLink("item:4306:1:2"), "4306", "link")
    H.eq(FM.ItemIDFromKey("4306"), 4306, "item ID")
end)

H.test("format: money, ages and counts", function()
    local FM = Load()
    local g, s, c = "|cFFFFD700g|r", "|cFFC7C7CFs|r", "|cFFEDA55Fc|r"
    H.eq(FM.FormatMoney(12345), "1" .. g .. " 23" .. s .. " 45" .. c, "1g 23s 45c")
    H.eq(FM.FormatMoney(10000), "1" .. g .. " 0" .. s .. " 0" .. c, "whole gold keeps silver and copper")
    H.eq(FM.FormatMoney(250), "2" .. s .. " 50" .. c, "under a gold")
    H.eq(FM.FormatMoney(-50), "-50" .. c, "negative")
    H.eq(FM.FormatMoney(nil), "?", "no number")
    H.eq(FM.FormatAge(59), "0m", "59 s")
    H.eq(FM.FormatAge(3600), "1h", "an hour")
    H.eq(FM.FormatAge(172799), "47h", "up to two days in hours")
    H.eq(FM.FormatAge(172800), "2d", "two days")
    H.eq(FM.FormatAge(-1), "?", "negative")
    H.eq(FM.FormatCount(1234567), "1,234,567", "thousands")
    H.eq(FM.FormatCount(-1234), "-1,234", "negative")
    H.eq(FM.FormatCount(nil), "0", "nil")
end)
