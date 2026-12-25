-- ForeverFreeMarket scan/Snapshot.lua: the per item records a deep scan writes (tests/fixtures/market_snapshots.txt)

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua" }

local function Keys(map)
    local list = {}
    for key in pairs(map) do list[#list + 1] = key end
    table.sort(list)
    return table.concat(list, " ")
end

for _, scenario in ipairs(F.Snapshots("tests/fixtures/market_snapshots.txt")) do
    H.test("snapshot: " .. scenario.name, function()
        local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
        FM.InitializeSavedData()

        -- every record the scan stores, by item (still stored, later "=" records refer to them)
        local written
        local AppendDetail = FM.AppendDetail
        FM.AppendDetail = function(key, record, nowMinutes)
            written[key] = record
            return AppendDetail(key, record, nowMinutes)
        end

        for index, snapshot in ipairs(scenario.snapshots) do
            written = {}
            env.clock = FM.EPOCH + snapshot.minutes * 60
            local snap = FM.NewSnapshot("test")
            for _, a in ipairs(snapshot.auctions) do
                FM.SnapshotAdd(snap, a.item, nil, a.count, a.buyout, nil, a.band)
            end
            local done = false
            FM.FinalizeSnapshot(snap, function() done = true end)
            env.FlushTimers()
            H.eq(done, true, "scan " .. index .. " finished")
            H.eq(Keys(written), Keys(snapshot.expected), "items with a record in scan " .. index)
            for item, record in pairs(snapshot.expected) do
                H.eq(written[item], record, "scan " .. index .. ", item " .. item)
            end
        end
    end)
end

-- FRV-595: the "saved" line. A scan that started by itself, another AddOn's and Auctionator's print it only with "Chat
-- lines for automatic scans" on; one you started always. The first automatic one of a realm and faction adds that the
-- scans run by themselves and where to change it (FRV-416)
H.test("snapshot: the saved line of a scan you started always, of an automatic one with its switch", function()
    local function Saved(switch, set)
        local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
        FM.InitializeSavedData()
        FM.GetSettings().chatSummary = switch
        env.clock = FM.EPOCH + 400000 * 60
        local snap = FM.NewSnapshot("fm")
        FM.SnapshotAdd(snap, 2589, nil, 5, 500)
        for key, value in pairs(set or {}) do snap[key] = value end
        FM.FinalizeSnapshot(snap, function() end)
        env.FlushTimers()
        return env.printed
    end
    H.same({ #Saved(true, { byPlayer = true }), #Saved(false, { byPlayer = true }) }, { 1, 1 }, "yours: one line either way")
    H.same({ #Saved(true), #Saved(false) }, { 1, 0 }, "automatic: one line, or none with the switch off")
    H.eq(#Saved(false, { firstAuto = true }), 0, "the first one too")
    local first, later = Saved(true, { firstAuto = true })[1], Saved(true)[1]
    H.eq(later:find("Deep scan saved: 1 auctions, 1 items", 1, true) ~= nil, true, later)
    H.eq(later:find("by itself", 1, true), nil, "a later one: the short line")
    H.eq(first:find("It started by itself: Forever Free Market reads the whole Auction House when you open it and again every 15 minutes while it stays open. Change it in", 1, true) ~= nil,
        true, first)
    H.eq(first:find("/ffm options", 1, true) ~= nil, true, "and where to change it")
end)
