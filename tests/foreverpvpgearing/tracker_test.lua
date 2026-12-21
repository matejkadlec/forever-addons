local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's tracker (FRV-687, Tracker.lua) on a faked client: what it shows and when it hides, its place,
-- scale and lock, its clicks and menu, /fpg tracker, tooltip and queue, the settings page's controls and Defaults.

local Load, Has = P.Load, P.Has
local WARSONG = 20558
local FEET, HANDS = 272713, 272715

local function Started(settings, data, before)
    local ns, env = Load(settings, data, function(new)
        new.honor, new.level, new.bags = 5300, 5, { { 6948, 1 }, { WARSONG, 4 } }
        new.C_Container = {
            GetContainerNumSlots = function(bag) return bag == 0 and 5 or 0 end,
            GetContainerItemID = function(_, slot) return new.bags[slot] and new.bags[slot][1] end,
            GetContainerItemInfo = function(_, slot) return { stackCount = new.bags[slot][2] } end
        }
        new.GetInventoryItemID = function() return nil end
        new.C_CurrencyInfo = { GetCurrencyInfo = function(id)
            return id == 1792 and { quantity = new.honor, maxQuantity = 25000 } or nil
        end }
        new.C_MajorFactions = {
            GetMajorFactionProgressionInfo = function()
                return new.level and { renownLevel = new.level, renownReputationEarned = 300, renownLevelThreshold = 1500,
                    currentWeekProgressiveMaxLevel = 12 } or nil
            end,
            GetTotalReputationForRenownLevel = function(_, level) return level * 1000 end
        }
        new.C_Item = {
            GetItemInfo = function(id)
                id = type(id) == "number" and id or tonumber(id:match("item:(%d+)"))
                return "Item " .. id, "|Hitem:" .. id .. "::::|h[Item]|h", 3
            end,
            GetItemStats = function(link)
                return link:find(tostring(HANDS)) and { ITEM_MOD_AGILITY_SHORT = 60 } or { ITEM_MOD_AGILITY_SHORT = 5 }
            end
        }
        if before then before(new) end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(12)
    env.printed = {}
    return ns, env, env.ForeverPvPGearingTracker
end

local function Type(env, text)
    env.printed = {}
    env.SlashCmdList.FPG(text)
    return P.Plain(env)
end

-- The bars shown, as one text
local function Bars(tracker)
    local bars = {}
    for _, bar in ipairs(tracker.bars) do
        if bar:IsShown() then bars[#bars + 1] = bar.text:GetText() end
    end
    return table.concat(bars, "\n")
end

-- The hunter's gauntlets are the aim: 7,500 Honor and 10 Warsong Gulch marks
local PINNED = { characters = { ["6842-Elfiehu Ntress"] = { pin = HANDS } } }
local function Pinned(settings, before)
    PINNED.characters["6842-Elfiehu Ntress"] = { pin = HANDS }
    return Started(settings, PINNED, before)
end

H.test("it shows the aim, its Honor and marks and the short line, and follows them", function()
    local _, env, tracker = Pinned()
    H.eq(tracker:IsShown(), true, "shown")
    Has(tracker.name:GetText(), "Item " .. HANDS)
    H.eq(Bars(tracker), "Honor: 5,300 of 7,500\nWarsong Gulch marks: 4 of 10", "the bars")
    H.eq(tracker.todo:GetText(), "2,200 Honor and 6 Warsong Gulch marks to go", "before any rate is known")
    env.honor, env.bags[2][2] = 7600, 10
    env.FireEvent("CURRENCY_DISPLAY_UPDATE")
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(10)
    H.eq(Bars(tracker), "Honor: 7,600 of 7,500\nWarsong Gulch marks: 10 of 10", "after a battleground")
    H.eq(tracker.todo:GetText(), "you can buy it now", "the line")
end)

H.test("hidden without an aim, without a rank, with the AddOn off", function()
    local _, _, tracker = Pinned(nil, function(new) new.level = nil end)
    H.eq(tracker, nil, "no rank told: never made")
    _, _, tracker = Pinned(nil, function(new) new.UnitClass = function() return nil end end)
    H.eq(tracker, nil, "no plan")
    local env
    _, env, tracker = Pinned()
    Type(env, "off")
    H.eq(tracker:IsShown(), false, "off, at once")
    Type(env, "on")
    env.Advance(10)
    H.eq(tracker:IsShown(), true, "on again")
end)

H.test("Hide in combat hides it from the start of a fight to its end, and is off by default", function()
    local _, env, tracker = Pinned()
    env.FireEvent("PLAYER_REGEN_DISABLED")
    H.eq(tracker:IsShown(), true, "off")
    Has(Type(env, "tracker combat"), "[FPG] Hide the tracker in combat: on")
    H.eq(tracker:IsShown(), false, "switched on in the fight")
    env.Advance(10)
    H.eq(tracker:IsShown(), false, "a new plan does not bring it back")
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(tracker:IsShown(), true, "after it")
end)

H.test("dragged while it is not locked, its place saved for any scale", function()
    local _, env, tracker = Pinned()
    local placed
    function tracker:GetPoint() return "TOP", nil, "CENTER", 12, -34 end
    function tracker:SetPoint(...) placed = { ... } end
    function tracker:SetScale(scale) self.scale = scale end
    tracker.scripts.OnDragStart(tracker)
    tracker.scripts.OnDragStop(tracker)
    H.same(env.ForeverPvPGearingDB.tracker, { point = "TOP", relPoint = "CENTER", x = 12, y = -34 }, "saved")
    Type(env, "tracker scale 200%")
    H.eq(tracker.scale, 2, "scaled")
    H.same({ placed[4], placed[5] }, { 6, -17 }, "at the same place on the screen")
    tracker.scripts.OnDragStart(tracker)
    tracker.scripts.OnDragStop(tracker)
    H.same(env.ForeverPvPGearingDB.tracker, { point = "TOP", relPoint = "CENTER", x = 24, y = -68 }, "in the screen's units")
    Has(Type(env, "tracker lock"), "[FPG] Lock the tracker: on")
    env.ForeverPvPGearingDB.tracker = nil
    tracker.scripts.OnDragStart(tracker)
    tracker.scripts.OnDragStop(tracker)
    H.eq(env.ForeverPvPGearingDB.tracker, nil, "locked")
    -- hidden while it is dragged
    Type(env, "tracker lock")
    tracker.scripts.OnDragStart(tracker)
    Type(env, "tracker")
    H.eq(env.ForeverPvPGearingDB.tracker.point, "TOP", "the drag ends with it")
end)

H.test("a scale set while it is hidden counts when it shows again", function()
    local _, env, tracker = Pinned()
    function tracker:SetScale(scale) self.scale = scale end
    Type(env, "tracker")
    Type(env, "tracker scale 150")
    Type(env, "tracker")
    H.eq(tracker:IsShown(), true, "shown")
    H.eq(tracker.scale, 1.5, "its scale")
end)

H.test("a click opens the window, a right-click the menu", function()
    local _, env, tracker = Pinned()
    tracker.scripts.OnClick(tracker, "LeftButton")
    H.eq(env.ForeverPvPGearingFrame:IsShown(), true, "the window")
    tracker.scripts.OnClick(tracker, "LeftButton")
    H.eq(env.ForeverPvPGearingFrame:IsShown(), true, "it only opens")
    tracker.scripts.OnClick(tracker, "RightButton")
    env.menu["Show the way to the vendor"]()
    Has(P.Plain(env), "Captain Dirgehammer")
    env.menu["Lock"]()
    H.eq(env.ForeverPvPGearingSettings.lockTracker, true, "locked")
    tracker.scripts.OnClick(tracker, "RightButton")
    H.eq(env.menu["Lock"], nil, "now it says")
    env.menu["Unlock"]()
    H.eq(env.ForeverPvPGearingSettings.lockTracker, false, "unlocked")
    env.menu["Hide the tracker"]()
    H.eq(tracker:IsShown(), false, "hidden")
    Has(P.Plain(env), "The tracker is hidden. Bring it back in the settings or with /fpg tracker")
    Has(Type(env, "tracker"), "[FPG] Show the tracker: on")
    H.eq(tracker:IsShown(), true, "back")
end)

H.test("/fpg tracker's numbers and errors, /fpg tooltip and /fpg queue", function()
    local _, env = Pinned()
    local settings = env.ForeverPvPGearingSettings
    Has(Type(env, "tracker opacity 45"), "[FPG] Opacity of the tracker: 45%")
    H.eq(settings.trackerOpacity, 45, "saved")
    Has(Type(env, "tracker scale"), "Failed to set the tracker's scale. Use a number from 50 to 200")
    Has(Type(env, "tracker scale 201"), "Use a number from 50 to 200")
    Has(Type(env, "tracker opacity big"), "Failed to set the tracker's opacity. Use a number from 20 to 100")
    Has(Type(env, "tracker opacity 50 60"), "Failed to find the tracker option 'opacity 50 60'")
    Has(Type(env, "tracker dance"), "Failed to find the tracker option 'dance'. Use lock, combat, scale or opacity")
    H.eq(settings.trackerScale .. "," .. settings.trackerOpacity, "100,45", "an error changes nothing")
    Has(Type(env, "tooltip"), "[FPG] Show the place in your plan on tooltips: off")
    H.eq(settings.planTooltip, false, "the tooltip's line")
    Has(Type(env, "queue"), "[FPG] Count queue time in Honor an hour: off")
    H.eq(settings.queueTime, false, "the queue")
end)

H.test("the settings page: its controls, what goes with the tracker, Defaults", function()
    local ns, env, tracker = Pinned()
    local settings = env.ForeverPvPGearingSettings
    local function Click(key, on)
        local box = env["ForeverPvPGearingSettings" .. key]
        box.checked = on
        box.scripts.OnClick(box)
    end
    local enabled = {}
    for _, key in ipairs({ "lockTracker", "trackerScale", "planTooltip" }) do
        local control = env["ForeverPvPGearingSettings" .. key]
        function control:SetEnabled(on) enabled[key] = on end
    end
    Click("showTracker", false)
    H.eq(tracker:IsShown(), false, "hidden")
    H.same(enabled, { lockTracker = false, trackerScale = false, planTooltip = true }, "its options are greyed out")
    Click("showTracker", true)
    H.eq(enabled.trackerScale, true, "usable again")
    env.ForeverPvPGearingSettingstrackerScale.scripts.OnValueChanged(nil, 135)
    H.eq(settings.trackerScale, 135, "the slider")
    H.eq(env.ForeverPvPGearingSettingstrackerScale.Text:GetText(), "Scale of the tracker: 135%", "its text")
    Click("hideTrackerInCombat", true)
    Click("queueTime", false)
    env.ForeverPvPGearingSettingsDefaults.scripts.OnClick()
    for key, value in pairs(ns.DEFAULTS) do H.eq(settings[key], value, key) end
end)

H.test("saved numbers are brought into their limits", function()
    local ns = Load({ trackerScale = 900, trackerOpacity = -3, lockTracker = 1 })
    local db = ns.GetDB()
    H.eq(db.trackerScale .. "," .. db.trackerOpacity .. "," .. tostring(db.lockTracker), "200,20,false")
    H.eq(ns.ClampNumber("trackerScale", 99.6), 100, "whole")
    -- a place that is none
    local _, _, tracker = Started(nil, { tracker = { point = 5 },
        characters = { ["6842-Elfiehu Ntress"] = { pin = FEET } } })
    H.eq(tracker:IsShown(), true, "at its first place")
end)
