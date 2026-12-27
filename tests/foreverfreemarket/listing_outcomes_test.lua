-- ForeverFreeMarket trade/Listings.lua (FM.ListingsRecord, FRV-103): your own listings and what each sold, on the shared
-- cases of tests/fixtures/listings_cases.txt, to which tests/tools/test_listings.py holds the port in
-- tools/fm_analyze.py (FRV-125). The case format is described in the fixture.

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Listings.lua" }
local B = F.Base36
local NOW = 400000
local DURATION = { ["2"] = "1", ["8"] = "2", ["24"] = "3" }

local function Words(line)
    local words = {}
    for word in line:gsub("#.*$", ""):gmatch("%S+") do words[#words + 1] = word end
    return words
end

local function Cases()
    local cases, case = {}, nil
    for line in io.lines("tests/fixtures/listings_cases.txt") do
        local w = Words(line)
        if w[1] == "case" then
            case = { name = w[2], lines = {} }
            cases[#cases + 1] = case
        elseif w[1] then
            table.insert(case.lines, w)
        end
    end
    return cases
end

local function Ago(word)
    return B(NOW - tonumber(word))
end

for _, case in ipairs(Cases()) do
    H.test("listing outcomes (shared case): " .. case.name, function()
        local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
        FM.InitializeSavedData()
        env.clock = FM.EPOCH + NOW * 60
        local r = FM.R()
        local checks, who = {}, "Tester"
        for _, w in ipairs(case.lines) do
            local kind = w[1]
            if kind == "as" then
                who = w[2]
            elseif kind == "post" then
                r.names[w[3]] = "item:" .. w[3]
                r.posts[#r.posts + 1] = table.concat({ Ago(w[2]), who, w[3], B(tonumber(w[4])), B(tonumber(w[5])),
                    DURATION[w[6]], w[7], w[8] or "" }, ",")
            elseif kind == "event" then
                local fields = { Ago(w[4]), who, w[2], w[3], B(tonumber(w[5])), B(tonumber(w[6])),
                    w[7] ~= "-" and w[7] or "", w[8] ~= "-" and Ago(w[8]) or "" }
                if w[9] then fields[9] = w[9] end
                if w[10] then fields[10] = B(tonumber(w[10])) end
                if w[11] then fields[11] = Ago(w[11]) end
                r.events[#r.events + 1] = table.concat(fields, ",")
            elseif kind == "mail" then
                r.invoices[#r.invoices + 1] = table.concat({ Ago(w[3]), who, "seller", "item:" .. w[2], "", B(1),
                    B(tonumber(w[4])), B(1), "0", "0", Ago(w[3]) }, ",")
            elseif kind == "mails" then
                r.invoices[#r.invoices + 1] = table.concat({ Ago(w[3]), who, "seller", "item:" .. w[2], "", B(tonumber(w[4])),
                    B(tonumber(w[5])), B(1), "0", "0", Ago(w[3]) }, ",")
            elseif kind == "expiry" then
                r.events[#r.events + 1] = table.concat({ Ago(w[3]), who, "mexpired",
                    "item:" .. w[2] .. (w[4] and (" (" .. w[4] .. ")") or "") }, ",")
            elseif kind == "notice" then
                r.events[#r.events + 1] = table.concat({ Ago(w[2]), who, w[4] == "expired" and "nexpired" or "nsold",
                    "the item", w[3], B(0) }, ",")
            elseif kind == "look" then
                r.mailboxFull = r.mailboxFull or {}
                r.mailboxFull[who] = FM.EPOCH + (NOW - tonumber(w[2])) * 60
            elseif kind == "list" then
                local rows = {}
                for i = 3, #w do rows[#rows + 1] = w[i] end
                r.owned[who] = { t = FM.EPOCH + (NOW - tonumber(w[2])) * 60, list = table.concat(rows, ","), v = 2 }
            else
                checks[#checks + 1] = w
            end
        end
        for _, w in ipairs(checks) do
            if w[1] == "mend" then
                r.cancelsRepair = nil -- the data of a build before it
                local got = FM.RepairCancels(r)
                H.same({ got.sold, got.gone, got.dropped, got.kept }, { tonumber(w[2]), tonumber(w[3]), tonumber(w[4]),
                    tonumber(w[5]) }, "cancel lines: sold, gone, dropped, kept")
                local text = table.concat(r.events, "\n")
                H.eq(FM.RepairCancels(r), nil, "a second run")
                H.eq(table.concat(r.events, "\n"), text, "changes nothing")
            end
        end
        local book = FM.ListingsRecord(NOW)
        for _, w in ipairs(checks) do
            if w[1] == "mend" then
                H.eq(r.cancelsRepair, FM.CANCELS_REPAIR, "marked")
            elseif w[1] == "expect" then
                local L = book.byKey[w[2]] and book.byKey[w[2]][tonumber(w[3])]
                H.eq(L ~= nil, true, "post " .. w[3] .. " of " .. w[2])
                H.same({ math.floor(L.sold + 0.5), L.expired, L.cancelled, L.open and 1 or 0 },
                    { tonumber(w[5]), tonumber(w[7]), tonumber(w[9]), tonumber(w[11]) },
                    "sold, expired, cancelled, open of " .. w[2])
            elseif w[1] == "proven" then
                local p = book.Proven(w[2])
                H.same({ math.floor(p.proven + 0.5), p.ranOut and 1 or 0, math.floor(p.sold72 + 0.5) },
                    { tonumber(w[3]), tonumber(w[4]), tonumber(w[6]) }, "proven, ranOut, sold72 of " .. w[2])
                if w[8] then H.eq(math.floor((p.pace or 0) + 0.5), tonumber(w[8]), "the pace of " .. w[2]) end
            elseif w[1] == "batches" then
                local want, got = {}, {}
                for i = 3, #w do want[#want + 1] = w[i] end
                for i, b in ipairs((FM.OwnBatches(w[2]))) do
                    got[i] = string.format("%d:%d:%d:%d", NOW - b.t, b.n, math.floor(b.sold + 0.5), b.hours)
                end
                H.same(got, want, "the batches of " .. w[2])
            else
                error("unknown line: " .. table.concat(w, " "))
            end
        end
    end)
end

H.test("your listings: lines of before its 72 hours and the longest auction change nothing and are not split (FRV-570)", function()
    local function Record(old)
        local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
        env.clock = FM.EPOCH + NOW * 60
        FM.InitializeSavedData()
        local r = FM.R()
        r.names["850"] = "item:850"
        for i = 1, old do
            local ago = B(NOW - (72 + 24) * 60 - 200 - i)
            r.posts[#r.posts + 1] = table.concat({ ago, "Tester", "850", B(2), B(1000), "2", "i", "" }, ",")
            r.invoices[#r.invoices + 1] = table.concat({ ago, "Tester", "seller", "item:850", "", B(1), B(1000), B(1), "0", "0", ago }, ",")
            r.events[#r.events + 1] = table.concat({ ago, "Tester", "mexpired", "item:850" }, ",")
        end
        r.posts[#r.posts + 1] = table.concat({ B(NOW - 72 * 60 + 1), "Tester", "850", B(3), B(1000), "2", "i", "" }, ",")
        r.invoices[#r.invoices + 1] = table.concat({ B(NOW - 71 * 60), "Tester", "seller", "item:850", "", B(1), B(1000), B(1), "0", "0",
            B(NOW - 71 * 60) }, ",")
        r.events[#r.events + 1] = table.concat({ B(NOW - 60 * 60), "Tester", "mexpired", "item:850 (2)" }, ",")
        local split, n = FM.Split, 0
        FM.Split = function(...)
            n = n + 1
            return split(...)
        end
        local L = FM.ListingsRecord(NOW).byKey["850"]
        return { #L, L[1].n, math.floor(L[1].sold + 0.5), L[1].expired }, n
    end
    local want, few = Record(0)
    H.same(want, { 1, 3, 1, 2 }, "the post: one sold, two expired")
    local got, n = Record(400)
    H.same({ got, n }, { want, few }, "1,200 older lines: the same record, none of them split")
end)
