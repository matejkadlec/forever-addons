local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's item names (FRV-1253, Names.lua) on a faked client that has no item at first, answers a moment
-- after it was asked and drops the item again: the window, the tracker and the alerts show names, never an ID, a name
-- once known stays, also for the next login, and an item the game does not have is not asked for without end.

local Load, Has = P.Load, P.Has
local TRINKET, HANDS = 274445, 272715
local KEY = "6842-Elfiehu Ntress"
local ANSWER = 0.3

-- hold: seconds the client keeps an item it loaded; absent = { [item] = true }: not in the game
local function Started(data, before)
    local ns, env = Load(nil, data, function(env)
        env.hold, env.absent, env.asked, env.texts, env.honor = 20, {}, {}, {}, 100
        env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
            return id == 1792 and { quantity = env.honor, maxQuantity = 25000 } or nil
        end }
        env.C_MajorFactions = {
            GetMajorFactionProgressionInfo = function()
                return { renownLevel = 5, renownReputationEarned = 300, renownLevelThreshold = 1500,
                    currentWeekProgressiveMaxLevel = 12 }
            end,
            GetTotalReputationForRenownLevel = function(_, level) return level * 1000 end
        }
        env.C_Container = {
            GetContainerNumSlots = function(bag) return bag == 0 and 5 or 0 end,
            GetContainerItemID = function(_, slot) return slot == 1 and 6948 or nil end,
            GetContainerItemInfo = function() return { stackCount = 1 } end
        }
        env.GetInventoryItemID = function() return nil end
        env.GetLocale = function() return env.locale or "enUS" end
        local loaded, pending = {}, {}
        local function Ask(id)
            env.asked[id] = (env.asked[id] or 0) + 1
            if pending[id] or env.silent then return end
            pending[id] = true
            env.C_Timer.After(ANSWER, function()
                pending[id] = nil
                local there = not env.absent[id]
                loaded[id] = there and env.clock + env.hold or nil
                env.FireEvent("GET_ITEM_INFO_RECEIVED", id, there)
                env.FireEvent("ITEM_DATA_LOAD_RESULT", id, there)
            end)
        end
        env.C_Item = {
            GetItemInfo = function(id)
                id = type(id) == "number" and id or tonumber(id:match("item:(%d+)"))
                if (loaded[id] or 0) <= env.clock then
                    Ask(id)
                    return nil
                end
                return "Gear " .. id, "|Hitem:" .. id .. "::::|h[Gear " .. id .. "]|h", 3
            end,
            RequestLoadItemDataByID = Ask,
            GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 20 } end
        }
        -- every text made, so a test can read all that is shown
        local create = env.CreateFrame
        env.CreateFrame = function(...)
            local frame = create(...)
            local make = frame.CreateFontString
            function frame:CreateFontString(...)
                local text = make(self, ...)
                env.texts[#env.texts + 1] = text
                return text
            end
            return frame
        end
        if before then before(env) end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    return ns, env
end

-- Everything written in the frames, as one text without colors
local function Written(env)
    local all = {}
    for _, text in ipairs(env.texts) do all[#all + 1] = text:GetText() or "" end
    return (table.concat(all, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function HasNoNumber(env, why)
    H.eq(Written(env):match("item %d+"), nil, why)
end

H.test("the client dropped the items before the window opens: names, and they stay the next time", function()
    local _, env = Started()
    -- the plan has its values by then, the client no longer has the items
    env.Advance(60)
    env.SlashCmdList.FPG("")
    HasNoNumber(env, "the first opening")
    Has(Written(env), "Gear " .. TRINKET)
    H.eq(Written(env):find("Loading...", 1, true), nil, "nothing left to come")
    env.SlashCmdList.FPG("")
    env.Advance(60)
    env.SlashCmdList.FPG("")
    HasNoNumber(env, "the second opening")
    H.eq(Written(env):find("Loading...", 1, true), nil, "kept")
end)

H.test("opened before the client has any item: Loading..., then the names without a click", function()
    local ns, env = Started()
    env.SlashCmdList.FPG("")
    HasNoNumber(env, "the first frame")
    Has(Written(env), "Loading...")
    H.eq(ns.ItemName(TRINKET), "|cFF999999Loading...|r", "grey")
    env.Advance(15)
    HasNoNumber(env, "later")
    local text = Written(env)
    Has(text, "Gear " .. TRINKET)
    Has(text, "Gear " .. TRINKET .. ": ")
    H.eq(text:find("Loading...", 1, true), nil, "every name came")
    Has(env.ForeverPvPGearingTracker.name:GetText(), "Gear " .. TRINKET)
end)

H.test("who shows names is told once for a burst, and not for what nobody asked for", function()
    local ns, env = Started()
    env.Advance(60)
    local told = 0
    ns.OnNames(function() told = told + 1 end)
    env.Advance(5)
    H.eq(told, 0, "nothing new")
    for item = 501, 520 do H.eq(ns.ItemName(item), "|cFF999999Loading...|r") end
    env.Advance(5)
    H.eq(told, 1, "twenty names")
    H.eq(ns.ItemName(520), "Gear 520")
    H.eq(env.asked[520], 1, "asked for once")
    env.Advance(60)
    H.eq(ns.ItemName(520), "Gear 520", "dropped by the client")
    H.eq(env.asked[520], 1, "not asked for again")
end)

H.test("the next login has the names at once, another language starts anew", function()
    local _, env = Started()
    env.Advance(60)
    local saved = env.ForeverPvPGearingDB
    H.eq(saved.names.locale, "enUS")
    H.same(saved.names.items[TRINKET],
        { name = "Gear " .. TRINKET, quality = 3, link = "|Hitem:274445::::|h[Gear 274445]|h" }, "saved")
    saved.names.items[HANDS] = "broken"
    local ns
    ns, env = Started(saved, function(env) env.silent = true end)
    H.eq(ns.ItemName(TRINKET), "Gear " .. TRINKET, "the client says nothing yet")
    H.eq(ns.ItemText(TRINKET), "|Hitem:274445::::|h[Gear 274445]|h", "the link too")
    H.eq(ns.ItemName(HANDS), "|cFF999999Loading...|r", "a broken entry is no name")
    ns, env = Started(saved, function(env) env.silent, env.locale = true, "deDE" end)
    H.eq(ns.ItemName(TRINKET), "|cFF999999Loading...|r", "another language")
    H.eq(env.ForeverPvPGearingDB.names.locale, "deDE")
end)

H.test("a name a patch changed is taken over", function()
    local ns, env = Started({ characters = {}, names = { locale = "enUS", items = { [501] = { name = "Old", quality = 3 } } } })
    H.eq(ns.ItemName(501), "Old", "the saved one until the client answers")
    local told = 0
    ns.OnNames(function() told = told + 1 end)
    env.Advance(1)
    H.eq(ns.ItemName(501), "Gear 501")
    H.eq(told > 0, true, "drawn again")
end)

H.test("an item the game does not have: its ID after a few asks, then no more of them", function()
    local ns, env = Started(nil, function(env) env.absent[501] = true end)
    H.eq(ns.ItemName(501), "|cFF999999Loading...|r")
    H.eq(ns.IsNameLoading(501), true)
    env.Advance(30)
    H.eq(ns.ItemName(501), "item 501", "given up")
    H.eq(ns.IsNameLoading(501), false)
    local asked = env.asked[501]
    H.eq(asked <= 4, true, "asked " .. asked .. " times")
    env.Advance(300)
    ns.ItemName(501)
    H.eq(env.asked[501], asked, "not asked for again")
    -- a client that says it has the item and never tells its name
    ns, env = Started(nil, function(env)
        local real = env.C_Item.GetItemInfo
        env.C_Item.GetItemInfo = function(id)
            local _ = real(id)
            return nil
        end
        env.hold = 0
    end)
    ns.ItemName(501)
    env.Advance(300)
    H.eq(ns.ItemName(501), "item 501", "never told")
    H.eq(env.asked[501] <= 8, true, "asked " .. env.asked[501] .. " times")
    -- a client that hides the names
    ns, env = Started(nil, function(env) env.C_Item.GetItemInfo = function() return P.SECRET, P.SECRET, P.SECRET end end)
    env.Advance(30)
    H.eq(ns.ItemName(TRINKET), "item " .. TRINKET, "hidden")
end)

H.test("the alert that the aim can be bought names it, in the chat and on the screen", function()
    -- the names come later than the values: the client told those from the first moment
    local _, env = Started(nil, function(env)
        env.honor = 6000
        local real = env.C_Item.GetItemInfo
        env.C_Item.GetItemInfo = function(id)
            if env.late then return real(id) end
            return nil, "|Hitem:" .. id .. "::::|h[]|h", 3
        end
    end)
    env.Advance(9)
    H.eq(env.ForeverPvPGearingAlert, nil, "waits for the name")
    H.eq(P.Plain(env):find("You can buy", 1, true), nil, "the chat line too")
    env.late = true
    env.Advance(8)
    Has(env.ForeverPvPGearingAlert.text:GetText(), "Gear " .. TRINKET)
    Has(P.Plain(env), "[Gear " .. TRINKET .. "]")
    H.eq(P.Plain(env):match("item %d+[^:%d]"), nil, "no ID in the chat")
end)

H.test("a typed name finds its reward, and the pinned item is listed, after the client dropped it", function()
    local ns, env = Started()
    env.Advance(60)
    env.SlashCmdList.FPG("pin gear " .. HANDS)
    env.Advance(10)
    H.eq(env.ForeverPvPGearingDB.characters[KEY].pin, HANDS, "pinned")
    ns.RefreshSettingsPanel()
    HasNoNumber(env, "the settings page")
end)
