-- ForeverFreeMarket core/Core.lua: FM.FormatDate, the one function that writes the dates of the windows (FRV-600).
-- Rules:
--   * Automatic (the default) is the game's order: day first where the client's LOCALE_enGB is set, else month first
--   * MM/DD/YYYY, DD.MM.YYYY and YYYY-MM-DD are written so whatever the client; the short form leaves the year out
--   * no other file writes a date of numbers by itself

local H = require("harness")

local T = os.time({ year = 2026, month = 12, day = 5, hour = 12 })

local function Load(choice, enGB)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua" })
    env.ForeverMarketDB = { settings = { dateFormat = choice } }
    FM.InitializeSavedData()
    env.LOCALE_enGB = enGB
    return FM
end

H.test("dates: each choice, with the year and without", function()
    local WANT = { mdy = { "12/05/2026", "12/05" }, dmy = { "05.12.2026", "05.12." }, ymd = { "2026-12-05", "12-05" } }
    for choice, want in pairs(WANT) do
        for _, enGB in ipairs({ false, true }) do
            local FM = Load(choice, enGB or nil)
            H.same({ FM.FormatDate(T), FM.FormatDate(T, true) }, want, choice)
        end
    end
end)

H.test("dates: Automatic follows the client, month first without LOCALE_enGB", function()
    local FM = Load(nil, nil)
    H.eq(FM.GetSettings().dateFormat, "auto", "the default")
    H.same({ FM.FormatDate(T), FM.FormatDate(T, true) }, { "12/05/2026", "12/05" }, "month first")
    FM = Load("auto", true)
    H.same({ FM.FormatDate(T), FM.FormatDate(T, true) }, { "05/12/2026", "05/12" }, "day first")
    H.eq(Load("a broken value", nil).FormatDate(T), "12/05/2026", "a broken value: Automatic")
end)

H.test("dates: only FM.FormatDate writes a date of numbers; Expected's day keys are data", function()
    -- the shared settings file writes one into its exports, the same for every reader (FRV-576)
    -- (tools/ holds scripts the game never loads, FRV-930)
    local p = assert(io.popen("grep -rnE '%m[/.-]%d|%d[/.-]%m' addons/ForeverFreeMarket --include='*.lua' --exclude-dir=tools"))
    local others = {}
    for line in p:lines() do
        if not line:find("core/Core.lua", 1, true) and not line:find("trade/Expected.lua", 1, true)
            and not line:find("ForeverFreeMarket/JimsForeverSettings.lua", 1, true) then
            others[#others + 1] = line
        end
    end
    p:close()
    H.same(others, {}, "a format of its own")
end)
