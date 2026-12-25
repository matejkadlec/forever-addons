-- The test harness itself (tests/lib/harness.lua): a folder entry of H.LoadAddon (FRV-1068), on a made-up AddOn whose .toc
-- and files are faked.
-- Rules:
--   * an entry that ends in "/" loads the files under that folder that the .toc lists, in the .toc's order: not the
--     folder's name with something after it, no line that is commented out, nothing the .toc does not list
--   * a folder the .toc lists no file of is an error that names both
--   * "ui/table/" of ForeverFreeMarket is H.MARKET_TABLE

local H = require("harness")

local TOC = { "## Interface: 16001", "core\\Core.lua", "trade\\Picks.lua", "trade\\picks\\Second.lua", "# trade\\picks\\Off.lua",
    "ui\\Window.xml", "trade\\picks\\First.lua\r", "trade\\picks\\steps\\Buy.lua", "trade\\picksrow\\Row.lua", "" }

-- The files H.LoadAddon loads for the entries, in their order; toc: the lines of a made-up .toc in place of the real one
local function Loaded(folder, entries, toc)
    local loadFile, lines, list = loadfile, io.lines, {}
    loadfile = function(path)
        list[#list + 1] = path:sub(#folder + 2)
        return function() end
    end
    if toc then
        io.lines = function(path)
            H.eq(path, "addons/Made/Made.toc", "the .toc read")
            local i = 0
            return function() i = i + 1 return toc[i] end
        end
    end
    local ok, err = pcall(H.LoadAddon, folder, entries)
    loadfile, io.lines = loadFile, lines
    if not ok then error(err, 0) end
    return list
end

H.test("a folder entry loads the .toc's files of that folder in the .toc's order", function()
    H.same(Loaded("addons/Made", { "core/Core.lua", "trade/picks/", "trade/Picks.lua" }, TOC),
        { "core/Core.lua", "trade/picks/Second.lua", "trade/picks/First.lua", "trade/picks/steps/Buy.lua", "trade/Picks.lua" }, "files")
end)

H.test("a folder the .toc lists no file of is an error", function()
    local ok, err = pcall(Loaded, "addons/Made", { "trade/pick/" }, TOC)
    H.eq(ok, false, "loads")
    H.eq(tostring(err):find("addons/Made/Made.toc lists no file of trade/pick/", 1, true) ~= nil, true, "names both: " .. tostring(err))
end)

H.test("ui/table/ of ForeverFreeMarket is H.MARKET_TABLE", function()
    local folder = "addons/ForeverFreeMarket"
    local files = Loaded(folder, { "ui/table/" })
    H.same(files, Loaded(folder, { H.MARKET_TABLE }), "files")
    H.eq(#files > 10, true, "the window's files")
end)
