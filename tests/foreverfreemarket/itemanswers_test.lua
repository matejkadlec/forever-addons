-- ForeverFreeMarket core/ItemAnswers.lua: what the client says of an item it had not loaded (FRV-1216).
-- Rules:
--   * the client drops an item's data again within seconds, so a question's answer is read in the event that brings it and
--     kept: the same question is asked once a session, whether the answer is something, nothing or never comes
--   * FM.itemsVersion (a part of the rows' signature, planrows_test.lua) rises only when an answer told something the rows
--     did not have, once per event
--   * with a client that forgets every item after its answer, a second pass on unchanged data asks for nothing and the rows
--     of the first stand
--   * an item's vendor price and stack size are kept in the saved data (R.facts). Those of an earlier build of the client
--     are asked for once more; what is saved stands until the answer
--   * deposits measured again at the AH are news only when they are others

local H = require("harness")
local AH = require("test_ah")
local M = require("passmarket")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua" }

-- A client that has no item loaded: a question about one is answered by an event later, in which alone it has the item.
-- env.answer() lets the answers of all questions so far come. items[id] = { sell, stack }, nil: there is no such item
local function Forgetful(env, items)
    local asked, order, loaded = {}, {}, nil
    env.questions = 0
    local function Ask(id)
        env.questions = env.questions + 1
        if not asked[id] then
            asked[id] = true
            order[#order + 1] = id
        end
    end
    env.C_Item = {
        GetItemMaxStackSizeByID = function(id) return loaded == id and items[id] and items[id][2] or nil end,
        GetItemInfo = function(id)
            if loaded ~= id or not items[id] then
                Ask(id)
                return nil
            end
            return "Item " .. id, nil, 1, 1, 0, "", "", items[id][2], "", nil, items[id][1]
        end,
        IsItemDataCachedByID = function(id) return loaded == id and items[id] ~= nil end,
        RequestLoadItemDataByID = Ask,
    }
    env.answer = function()
        local now = order
        asked, order = {}, {}
        for _, id in ipairs(now) do
            loaded = id
            env.FireEvent("GET_ITEM_INFO_RECEIVED", id, items[id] ~= nil)
            env.FireEvent("ITEM_DATA_LOAD_RESULT", id, items[id] ~= nil)
            loaded = nil
        end
        return #now
    end
end

local function Load(items, build)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.GetBuildInfo = function() return "1.60.1", build or "71309" end
    FM.InitializeSavedData()
    Forgetful(env, items or {})
    return FM, env
end

---------------------------------------------------------------- a question and its answer

H.test("item answers: read in the event, news once, never asked again", function()
    local FM, env = Load()
    local read, news = {}, true
    local function Read(id, arg, had)
        read[#read + 1] = id .. ":" .. arg .. ":" .. tostring(had)
        return news
    end
    FM.AwaitAnswer(10, Read, "a", "before")
    FM.AwaitAnswer(10, Read, "a", "later") -- asked twice before its answer: one question
    FM.AwaitAnswer(10, Read, "b")
    H.eq(FM.Answered(10, Read, "a"), false, "not answered yet")
    env.FireEvent("GET_ITEM_INFO_RECEIVED", 11, true)
    H.same(read, {}, "another item's answer reads nothing")
    env.FireEvent("GET_ITEM_INFO_RECEIVED", 10, true)
    table.sort(read)
    H.same(read, { "10:a:before", "10:b:nil" }, "both read in the event")
    H.eq(FM.itemsVersion, 1, "one event, one version")
    H.same({ FM.Answered(10, Read, "a"), FM.Answered(10, Read, "b"), FM.Answered(10, Read, "c") }, { true, true, false },
        "answered")
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 10, true)
    H.eq(#read, 2, "the second event of the item reads nothing more")
    news = false
    FM.AwaitAnswer(12, Read)
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 12, true)
    H.same({ FM.itemsVersion, FM.Answered(12, Read) }, { 1, true }, "nothing there is an answer too, but no news")
end)

H.test("item answers: an item that does not exist, and one the client still lacks, end after their tries", function()
    local FM, env = Load()
    local reads = 0
    local function Never()
        reads = reads + 1
        return nil
    end
    FM.AwaitAnswer(10, Never)
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 10, false)
    H.same({ reads, FM.Answered(10, Never), FM.itemsVersion }, { 0, true, 0 }, "no such item: the end")
    FM.AwaitAnswer(11, Never)
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 11, true)
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 11, true)
    H.eq(FM.Answered(11, Never), false, "waits for a later event")
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 11, true)
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 11, true)
    H.same({ reads, FM.Answered(11, Never), FM.itemsVersion }, { 3, true, 0 }, "three events, then no more")
end)

H.test("item answers: a secret item ID in an event is left alone", function()
    local FM, env = Load()
    FM.AwaitAnswer(10, function() error("read") end)
    FM.IsSecret = function(v) return v == 10 end
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 10, true)
    H.eq(FM.itemsVersion, 0, "nothing read")
end)

---------------------------------------------------------------- vendor price and stack size

H.test("item facts: asked once, saved, and known without the client from then on", function()
    local FM, env = Load({ [10] = { 250, 20 } })
    H.same({ FM.ItemFacts("10", 10) }, { [3] = true }, "nothing yet: its answer is to come")
    H.eq(env.answer(), 1, "one question")
    H.eq(FM.R().facts["10"], "250:20", "saved in the event")
    H.eq(FM.itemsVersion, 1, "news")
    env.questions = 0
    H.same({ FM.ItemFacts("10", 10) }, { 250, 20, false }, "known")
    H.same({ FM.SavedFacts("10") }, { 250, 20, false }, "saved")
    H.eq(env.questions, 0, "and not asked for")
end)

H.test("item facts: an item without an answer is asked for once a session", function()
    local FM, env = Load({})
    FM.ItemFacts("10", 10)
    env.answer()
    env.questions = 0
    H.same({ FM.ItemFacts("10", 10) }, { [3] = false }, "nothing known, nothing to come")
    H.same({ env.questions, FM.itemsVersion }, { 0, 0 }, "no question, no news")
end)

H.test("item facts: those of an earlier build are asked for once more, and stand until the answer", function()
    local FM, env = Load({ [10] = { 250, 20 }, [11] = { 9, 5 } }, "71400")
    local r = FM.R()
    r.facts = { ["10"] = "250:20", ["11"] = "7:5", ["12"] = "3:1" }
    r.factsBuild = "1.60.1.71309"
    H.same({ FM.ItemFacts("10", 10) }, { 250, 20, true }, "the saved ones, an answer to come")
    H.same({ FM.ItemFacts("11", 11) }, { 7, 5, true }, "the same")
    H.same({ FM.ItemFacts("12", 12) }, { 3, 1, true }, "the same")
    env.answer()
    H.eq(r.facts["10"], "250:20", "the same answer")
    H.eq(r.facts["11"], "9:5", "another one")
    H.eq(r.facts["12"], "3:1", "no answer: the saved one stays")
    H.eq(FM.itemsVersion, 1, "only the one that changed is news")
    H.eq(r.factsBuild, "1.60.1.71400", "of the build of now")
    H.same(r.factsOld, { ["12"] = true }, "the one without an answer may be asked for next session")
    env.questions = 0
    for _, id in ipairs({ 10, 11, 12 }) do FM.ItemFacts(tostring(id), id) end
    H.eq(env.questions, 0, "and none again in this one")
end)

---------------------------------------------------------------- a whole pass

-- The market of passmarket.lua with a client that forgets, its first passes made and every answer come
local function Market()
    local FM, env = M.Load()
    FM.Owned = function() return 0, 0, 0, 0 end -- (without the game's bags it would ask the client itself)
    local ms = 0
    env.debugprofilestop = function()
        ms = ms + 1
        return ms
    end
    local items = {}
    for key in pairs(FM.R().items) do items[tonumber(key)] = { 25, 20 } end
    Forgetful(env, items)
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    return FM, env
end

H.test("item answers: a second pass with a client that forgets asks for nothing, and the rows stand", function()
    local FM, env = Market()
    H.eq(env.questions > 0, true, "the first pass asked")
    env.answer()
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    env.answer()
    env.questions = 0
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    H.eq(env.questions, 0, "the next one asks for nothing")
    H.eq(env.answer(), 0, "and no answer comes")
    H.eq(FM.RowsStand(FM.trade, FM.Now()), true, "its rows stand")
    FM.FilterSet("picks").noVendor = true
    FM.RequestPass("inputs")
    M.Settle(FM, env)
    H.eq(FM.TimingLast("pass").flags:find("k", 1, true) ~= nil, true, "a changed filter keeps them")
end)

H.test("item answers: an item really not loaded still makes the next plan compute the rows", function()
    local FM, env = Market()
    H.eq(FM.RowsStand(FM.trade, FM.Now()), true, "the rows stand while no answer came")
    env.answer()
    H.eq(FM.RowsStand(FM.trade, FM.Now()), false, "the answers told something they lack")
end)

---------------------------------------------------------------- deposits measured again

H.test("item answers: deposits measured again are news only when they are others", function()
    local rate = 40
    local w = AH.With({ "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Cost.lua" }, { clock = 1795100000,
        frame = 0.1, deposit = function(_, duration, n) return rate * duration * n end })
    local FM, env = w.FM, w.env
    env.C_Item = { GetItemInfo = function() return "Item", nil, 1, 1, 1, "", "", 20, "", 0, 100 end,
        GetItemMaxStackSizeByID = function() return 20 end }
    FM.InitializeSavedData()
    FM.BagIndex = function() return { [7392] = { all = 5, free = 5 } } end
    FM.RunSliced = function(list, _, fn) for _, v in ipairs(list) do fn(v) end end
    local function Open()
        w.Fire("AUCTION_HOUSE_SHOW")
        FM.ahOpen = true
        w.Run(5)
        FM.ahOpen = false
        env.clock = env.clock + 8 * 86400 -- (measured once a week)
    end
    Open()
    local first = FM.itemsVersion
    H.eq(type(FM.R().deposits and FM.R().deposits["7392"]), "table", "(measured)")
    Open()
    H.eq(FM.itemsVersion, first, "the same rates")
    rate = 50
    Open()
    H.eq(FM.itemsVersion, first + 1, "others")
end)
