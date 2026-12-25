-- ForeverFreeMarket's rows and plans as text (FRV-1068), to compare before and after a change that must not change them: the
-- fixed market of tests/lib/passmarket.lua, then for each seed the fresh plan and the session of tests/lib/randomplans.lua,
-- the rows and the plan after every step. No test: tests/run.sh does not run it (tests/README.md, Proving a refactor).
-- Usage from the repository root: lua5.1 tests/tools/plan_dump.lua [first seed] [runs] > plans.txt     (1 and 40 by default)

package.path = "tests/lib/?.lua;" .. package.path

require("harness")
local Market = require("passmarket")
local Plans = require("randomplans")

local first, runs = tonumber(arg[1] or 1), tonumber(arg[2] or 40)
if not first or not runs then
    io.stderr:write("Usage: lua5.1 tests/tools/plan_dump.lua [first seed] [runs]\n")
    os.exit(2)
end

local function Dump(title, FM, trade)
    io.write("== ", title, Market.Text(FM, trade), "\n")
end

do
    local FM, env = Market.Load()
    FM.RequestPass("refresh")
    Market.Settle(FM, env)
    Dump("fixed market", FM, FM.trade)
end

for seed = first, first + runs - 1 do
    local w, out = Plans.FreshPlan(seed)
    Dump(string.format("seed %d, fresh plan", seed), w.FM, out)
    Plans.Session(seed, function(session, step, what)
        Dump(string.format("seed %d, step %d: %s", seed, step, what), session.FM, session.out)
    end, function() end)
end
