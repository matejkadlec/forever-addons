-- Minimal test harness: test files register cases with H.test, run.lua runs them and counts failures.
-- Paths are relative to the repository root (tests/run.sh changes into it).

local Stubs = require("wow_stubs")

local H = {}
local cases = {}

-- Register a test case; fn raises an error to fail
function H.test(name, fn)
    cases[#cases + 1] = { name = name, fn = fn, file = H.currentFile }
end

local function Show(value)
    if type(value) == "string" then return string.format("%q", value) end
    return tostring(value)
end

-- actual == expected, else fail with both values
function H.eq(actual, expected, what)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", what or "value", Show(expected), Show(actual)), 2)
    end
end

-- Deep equality of plain tables (keys and values), else fail naming the first difference
local function Compare(actual, expected, path)
    if type(actual) ~= "table" or type(expected) ~= "table" then
        if actual ~= expected then
            return string.format("%s: expected %s, got %s", path, Show(expected), Show(actual))
        end
        return nil
    end
    for key, value in pairs(expected) do
        local diff = Compare(actual[key], value, path .. "." .. tostring(key))
        if diff then return diff end
    end
    for key, value in pairs(actual) do
        if expected[key] == nil then
            return string.format("%s.%s: not expected, got %s", path, tostring(key), Show(value))
        end
    end
    return nil
end

function H.same(actual, expected, what)
    local diff = Compare(actual, expected, what or "value")
    if diff then error(diff, 2) end
end

-- A file that always comes right after another in an AddOn's .toc and that the files after it read: loaded with it
-- unless the list names it itself, and the one that follows it in turn. ForeverFreeMarket's core/Core.lua brings the files
-- that came out of it (core/Defaults.lua to core/CraftCharacter.lua, FRV-1072) and the record of the AH (core/Record.lua, FRV-1042),
-- which the AH's files tell what they do; its help source (core/Guide.lua,
-- FRV-448: tables only) follows those, and /ffm, the settings page, the sniper's ? and the hint lines read it;
-- the row clicks (core/Clicks.lua, FRV-709) follow it, whose names of the clicks they give; the guided tour's tables (core/Tour.lua, FRV-159) follow them, and the UI files register the tour's anchors with it;
-- the row tooltips' shared sections and their switches (ui/RowTips.lua, FRV-546) follow the marketplace window's last
-- file, and its row tooltips read them; the sniper's price thresholds (trade/SnipePrice.lua, FRV-558) follow the Picks
-- plan, and the table's snipe targets read them; a pick's crafting stations (trade/Stations.lua, FRV-740) follow those,
-- and the plan and the picks' steps read them; what a refused quote tells the sniper (scan/SniperQuote.lua, FRV-614)
-- follows the search queue, and the sniper reads it; what the marketplace's own work costs (core/Timing.lua, FRV-564)
-- follows the tour, and the passes it times read it; the texts that stay in their window (core/FitText.lua, FRV-793)
-- follow it, and every window reads them; which Auction House is open (core/House.lua, FRV-896) follows those, what the
-- client says of an item (core/ItemAnswers.lua, FRV-1216) that, and FM.R
-- and everything that reads or writes at the AH ask it; the keys of gear's variants (scan/VariantKeys.lua, FRV-759) follow
-- the store, and the AH searches' files read them; which search fits an item (scan/SearchForms.lua, FRV-1040) follows those,
-- and the search queue takes its rules from it; when a search went out (scan/SearchSent.lua, FRV-1040) follows it, and every
-- list and purchase asks it; Blizzard's pages as the search queue reads them (scan/SearchPages.lua) and its rules for a search the client ignores (scan/SearchTaken.lua, FRV-1267) follow that; the live check of flip picks (scan/FlipCheck.lua, FRV-1223) follows the searches' file, out of
-- which it came; when you posted (scan/PostTimes.lua, FRV-893) follows the ledger, which tells it of each
-- post; the list of your auctions (scan/OwnedList.lua, FRV-1040) follows that and writes the ledger's log; what became of the
-- units you posted (trade/Units.lua, FRV-1010) follows your pools, and the item tooltip's cost section reads it; the
-- cancels without an outcome (scan/OpenCancels.lua, FRV-1039) follow that list, which reads and tells them; the purchase log
-- against your AH mail (trade/PurchaseMail.lua, FRV-914) follows the log, out of whose file it came; an item's per-scan records
-- (core/Records.lua, FRV-883) follow the number coding, and the store reads them; the rollups (core/Rollups.lua, FRV-1020) and
-- the append-only logs (core/Logs.lua, FRV-926) follow the store and the gold log (scan/GoldLog.lua, FRV-913) the ledger, out of whose files they came;
-- when what you hold is read (scan/WorthTimes.lua, FRV-1217) follows the reading (scan/worth/), and what your AH logs say
-- since a moment (trade/Intake.lua, FRV-1217) the Profit tab's numbers, out of whose files they came; the past of the
-- Expected line (trade/ExpectedLine.lua, FRV-1128) follows the estimate it is worked out with; how gear ranks for its
-- price (trade/CostBenefit.lua, FRV-1208) follows the scoring (trade/Upgrades.lua), out of whose file it came; the Confidence
-- of a listing and the price rule (trade/Confidence.lua, FRV-1022) follow the Picks plan's first file, and every pick asks them;
-- the tabs' main filters in the filter row (ui/RowFilters.lua, FRV-1122) follow the filters dialog, out of whose file they came
local FOLLOWS = { ["addons/ForeverFreeMarket"] = { ["core/Core.lua"] = "core/Defaults.lua",
    ["core/Defaults.lua"] = "core/TabFilters.lua",
    ["trade/Upgrades.lua"] = "trade/CostBenefit.lua",
    ["core/TabFilters.lua"] = "core/CharSettings.lua",
    ["core/CharSettings.lua"] = "core/SavedData.lua",
    ["core/SavedData.lua"] = "core/Enable.lua",
    ["core/Enable.lua"] = "core/Realm.lua",
    ["core/Realm.lua"] = "core/Player.lua",
    ["core/Player.lua"] = "core/CraftCharacter.lua",
    ["core/CraftCharacter.lua"] = "core/Record.lua",
    ["core/Record.lua"] = "core/Guide.lua",
    ["core/Guide.lua"] = "core/Clicks.lua",
    ["core/Clicks.lua"] = "core/Tour.lua",
    ["core/Tour.lua"] = "core/Timing.lua",
    ["core/Timing.lua"] = "core/FitText.lua",
    ["core/FitText.lua"] = "core/House.lua",
    ["core/House.lua"] = "core/ItemAnswers.lua",
    ["core/ItemAnswers.lua"] = "trade/ItemLists.lua",
    ["core/Codec.lua"] = "core/Records.lua", ["core/SlashCommands.lua"] = "core/OtherRealms.lua",
    ["core/Store.lua"] = "core/Rollups.lua",
    ["core/Rollups.lua"] = "core/Logs.lua",
    ["core/Logs.lua"] = "scan/VariantKeys.lua",
    ["scan/VariantKeys.lua"] = "scan/SearchForms.lua",
    ["scan/SearchForms.lua"] = "scan/SearchSent.lua",
    ["scan/SearchSent.lua"] = "scan/SearchPages.lua",
    ["scan/SearchPages.lua"] = "scan/SearchTaken.lua",
    ["scan/Search.lua"] = "scan/FlipCheck.lua",
    ["scan/SearchQueue.lua"] = "scan/SniperQuote.lua",
    ["scan/Ledger.lua"] = "scan/GoldLog.lua",
    ["scan/GoldLog.lua"] = "scan/PostTimes.lua",
    ["scan/PostTimes.lua"] = "scan/OwnedList.lua",
    ["scan/OwnedList.lua"] = "scan/OpenCancels.lua",
    ["scan/OpenCancels.lua"] = "scan/AnsweredLog.lua",
    ["scan/worth/Held.lua"] = "scan/WorthTimes.lua",
    ["ui/Upgrades.lua"] = "ui/CraftedLine.lua",
    ["ui/Filters.lua"] = "ui/RowFilters.lua",
    ["ui/RowTips.lua"] = "ui/MaterialTips.lua",
    ["ui/MaterialTips.lua"] = "ui/PickTips.lua",
    ["trade/Cost.lua"] = "trade/PurchaseMail.lua",
    ["trade/Performance.lua"] = "trade/Intake.lua",
    ["trade/Expected.lua"] = "trade/ExpectedLine.lua",
    ["trade/picks/Base.lua"] = "trade/Confidence.lua",
    ["trade/Pool.lua"] = "trade/Units.lua",
    ["ui/table/Frame.lua"] = "ui/RowTips.lua", ["trade/picks/Remake.lua"] = "trade/PickLinks.lua",
    ["trade/PickLinks.lua"] = "trade/PickState.lua",
    ["trade/PickState.lua"] = "trade/SnipePrice.lua",
    ["trade/SnipePrice.lua"] = "trade/VendorSnipe.lua",
    ["trade/VendorSnipe.lua"] = "trade/Stations.lua",
    ["trade/Stations.lua"] = "trade/PickMaterials.lua",
    ["trade/PickMaterials.lua"] = "trade/PickSteps.lua",
    ["trade/PickSteps.lua"] = "trade/PickCut.lua" } }

-- The files of one folder of an AddOn ("trade/picks/", its subfolders included) that the AddOn's .toc lists, in the
-- .toc's order (FRV-1068). A folder it lists no file of is an error
function H.FolderFiles(folder, inside)
    local toc = string.format("%s/%s.toc", folder, folder:match("([^/]+)$"))
    local files = {}
    for line in io.lines(toc) do
        local file = line:match("^([^#%s].-%.lua)%s*$")
        file = file and file:gsub("\\", "/")
        if file and file:sub(1, #inside) == inside then files[#files + 1] = file end
    end
    if #files == 0 then error(string.format("%s lists no file of %s", toc, inside), 2) end
    return files
end

-- Load AddOn files the way the client does: each file gets (addonName, namespace) as its varargs. An entry of files
-- that ends in "/" loads the .toc's files of that folder (H.FolderFiles), one that is a list (H.MARKET_TABLE) its files
-- in its order; a file of FOLLOWS brings the ones after it.
-- Returns the namespace and the fresh global environment the files ran in.
-- before(env): a change of the client's world before the first file reads it
function H.LoadAddon(folder, files, before)
    local env = Stubs.NewEnvironment()
    if before then before(env) end
    local addonName = folder:match("([^/]+)$")
    local ns = {}
    local list, named = {}, {}
    for _, entry in ipairs(files) do
        if type(entry) == "string" then
            entry = entry:sub(-1) == "/" and H.FolderFiles(folder, entry) or { entry }
        end
        for _, file in ipairs(entry) do
            list[#list + 1] = file
            named[file] = true
        end
    end
    local follows = FOLLOWS[folder] or {}
    local function Load(file)
        local chunk = assert(loadfile(folder .. "/" .. file))
        setfenv(chunk, env)
        chunk(addonName, ns)
    end
    for _, file in ipairs(list) do
        Load(file)
        local after = follows[file]
        while after and not named[after] do
            Load(after)
            after = follows[after]
        end
    end
    return ns, env
end

-- The game's tonumber (FRV-924): another base than 10 goes through a 32-bit strtoul there, which answers 2^32-1 for every
-- larger number; the Lua these tests run on has 64 bits. For a test's own world: before = function(env) env.tonumber = H.ClientToNumber end
function H.ClientToNumber(s, base)
    local n = tonumber(s, base or 10)
    if n and (base or 10) ~= 10 then return math.min(n, 4294967295) end
    return n
end

-- ForeverFreeMarket's marketplace window: the files of ui/table/ in the .toc's order (FRV-338; one ui/Table.lua until
-- 1.96.3), one entry of a file list for H.LoadAddon
H.MARKET_TABLE = H.FolderFiles("addons/ForeverFreeMarket", "ui/table/")

-- Their source, one string in that order (a test that looks for a line of the window's code)
function H.MarketTableSource()
    local parts = {}
    for i, file in ipairs(H.MARKET_TABLE) do
        local handle = assert(io.open("addons/ForeverFreeMarket/" .. file, "r"))
        parts[i] = handle:read("*a")
        handle:close()
    end
    return table.concat(parts, "\n")
end

-- The steps of a pick as its row and tooltip read them (trade/PickSteps.lua), without colors: "Buy 3 Salt at a vendor  >  Craft
-- 2 Kit", one that is done in brackets, "[Buy the materials]". id: only those of a kind ("buy", "mail", "make", ...)
function H.Steps(FM, pick, id)
    local list = {}
    for _, s in ipairs(FM.PickSteps(pick)) do
        local text = (s.text .. (s.note and " " .. s.note or "")):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        if not id or s.id == id then list[#list + 1] = s.done and "[" .. text .. "]" or text end
    end
    return table.concat(list, "  >  ")
end

-- Run every registered case; returns the number of failures
function H.Run()
    local failed = 0
    for _, case in ipairs(cases) do
        local ok, err = pcall(case.fn)
        if ok then
            print("ok    " .. case.file .. ": " .. case.name)
        else
            failed = failed + 1
            print("FAIL  " .. case.file .. ": " .. case.name)
            print("      " .. tostring(err))
        end
    end
    print(string.format("%d tests, %d failed", #cases, failed))
    return failed
end

-- Every item that sells per auction has a sales record of yours: 3 quarters of it, what the next listing plans when units
-- were left, are half its buyers of 8 hours, at least 10 but never more than its buyers of a day, and at least 1 unit. For
-- the tests of something else that need more units than a first batch has (at most 10, FRV-956).
-- An item with a record of its own keeps it; one with too few scans with buyers, and a commodity, has none
function H.SoldBefore(FM)
    local Record = FM.ListingsRecord
    function FM.ListingsRecord(now, fill)
        local book = Record(now, fill)
        local function Proven(key)
            local own = book.Proven(key)
            if own.proven > 0 or FM.ItemStacks and FM.ItemStacks(key) then return own end
            local buyers = FM.ItemDemand(key, now).buyers
            if not buyers.perDay or buyers.intervals < 3 or buyers.auctions < 5 then return own end
            local batch = math.max(buyers.perDay / 6, math.min(10, buyers.perDay), 1)
            return setmetatable({ proven = batch / 0.75, ranOut = false }, { __index = own })
        end
        return setmetatable({ Proven = Proven }, { __index = book })
    end
end

-- Every pick lists at the price its row gives (a wait at its target, a flip under what stays after its buy) and sells the
-- share FM.SellShare measures of it, for 2h or 8h by the length rule: as until 1.257. For the tests of how a plan is made
-- (its gold, places, batches, materials, steps), whose markets are not about the price rule and its Confidence (FRV-1022):
-- those are in picksconfidence_test.lua. share: this share of every 8h listing in place of the measured one
function H.ListsAtRow(FM, share)
    local PP = FM.PicksPlan
    function FM.PickLength(row, n, listed, cost, o)
        local price = o.at or row.listAt or row.sell
        if o.ladder and o.ladder[1] then price = math.min(price, o.ladder[1][1] - 1) end
        local perDay = FM.ItemDemand(row.key, PP.P.nowMinutes).buyers.perDay
        local commodity = (FM.ItemStacks and FM.ItemStacks(row.key)) and true or false
        local q, info = FM.SellShare(n, listed, perDay, commodity, price, row.usual, row.key)
        q = share or q
        local duration, why = FM.ListingLength(row.key, { n = n, price = price, cost = cost, commodity = commodity, share = q, info = info })
        local hours = o.hours or duration == 1 and 2 or 8
        local dep8 = PP.Deposit8(row.key, price)
        local i = { price = price, units = n, listed = listed, perDay = perDay, commodity = commodity }
        return { hours = hours, price = price, q = FM.LengthShare(q, hours, commodity), dep8 = dep8,
            dep = hours == 2 and (why.d2 or dep8 / 4) or dep8, line = { hours = hours, parts = {}, i = i } }
    end
end

-- ForeverFreeMarket's "Auto-refresh" with every one of its triggers ticked (Settings > General, FRV-721), or off: what most tests
-- of a pass that follows the data start from. The defaults (five of them ticked) are triggers_test.lua's
function H.AutoRefresh(FM, on)
    local s = FM.GetSettings()
    s.tablePicksLock = not on
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do s[trigger.key] = true end
end

return H
