-- A sweep of random runs at the test Auction House, by hand (tests/ahrandom.sh; tests/run.sh runs a few seeds of each
-- profile in tests/foreverfreemarket/ahrandom_test.lua). No test: it counts what it finds and fails for nothing.
--   lua5.1 tests/tools/ahrandom.lua <profile> <first seed> <last seed> [steps] [folder for a trace of each finding]

package.path = "tests/lib/?.lua;" .. package.path

local Random = require("ah_random")

local profile = arg[1] or "measured"
local first, last = tonumber(arg[2]) or 1, tonumber(arg[3]) or 5
local steps = tonumber(arg[4]) or 150
local out = arg[5]
if not Random.PROFILES[profile] then
    print("no such profile: " .. profile .. " (" .. table.concat(Random.ORDER, ", ") .. ")")
    os.exit(2)
end

local kinds, order = {}, {}
local refusals = {}
local stats = { clicks = 0, calls = 0, bought = 0, posted = 0, cancelled = 0 }
for seed = first, last do
    local ok, found, w = pcall(Random.Run, profile, seed, steps)
    if not ok then
        print("seed " .. seed .. ": THE RUN ITSELF FAILED: " .. tostring(found))
    else
        stats.clicks, stats.calls = stats.clicks + #w.clicks, stats.calls + #w.calls
        stats.bought, stats.posted, stats.cancelled = stats.bought + #w.server.bought, stats.posted + #w.server.posted, stats.cancelled + #w.server.cancelled
        for text, n in pairs(w.refused or {}) do refusals[text] = (refusals[text] or 0) + n end
        for _, f in ipairs(found) do
            local sig = f.kind .. ": " .. f.detail
            local k = kinds[sig]
            if not k then
                k = { n = 0, seeds = {}, first = seed, example = f }
                kinds[sig] = k
                order[#order + 1] = sig
                if out then
                    local name = string.format("%s/%s-%s-seed%d-%d.txt", out, profile, f.kind, seed, #order)
                    local file = io.open(name, "w")
                    if file then
                        file:write(profile .. ", seed " .. seed .. ", " .. string.format("%.1f", f.at) .. " s after login\n" .. sig .. "\n\n")
                        file:write(f.tail .. "\n")
                        file:close()
                    end
                end
            end
            k.n = k.n + 1
            if #k.seeds < 6 then k.seeds[#k.seeds + 1] = seed end
        end
    end
end
table.sort(order)
print(string.format("== profile %s, seeds %d to %d, %d steps each: %d clicks, %d AH calls; the server sold %d times, took %d posts and %d cancels",
    profile, first, last, steps, stats.clicks, stats.calls, stats.bought, stats.posted, stats.cancelled))
for _, sig in ipairs(order) do
    local k = kinds[sig]
    print(string.format("  %3d of %d seeds  %s   [seeds %s]", k.n, last - first + 1, sig, table.concat(k.seeds, ",")))
end
if #order == 0 then print("  every rule held") end
local texts = {}
for text, n in pairs(refusals) do texts[#texts + 1] = string.format("%5d  %s", n, text) end
table.sort(texts, function(a, b) return a > b end)
print("  -- clicks that did nothing and said why (for reading, no finding):")
for i, text in ipairs(texts) do
    if i <= 25 then print("  " .. text) end
end
