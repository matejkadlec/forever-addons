local H = require("harness")
local P = require("settings_page")

-- ForeverMapTweaks' world map arrow (FRV-1190, MapArrow.lua) on a faked world map: the map's group pin with its size
-- table as Blizzard_SharedMapDataProviders/GroupMembersDataProvider.lua has it, and stand-ins for Mapster (its own size
-- written into that table at login and after every opening of the map, later than the map's OnShow) and Leatrix Maps (a
-- hook behind the layout that sets the size itself). What the client draws is in-game QA.

local Copy, Click, Printed = P.Copy, P.Click, P.Printed
local BLIZZARD_SIZE, MAPSTER_SIZE, LEATRIX_SIZE = 27, 18.9, 40

-- The world map with its one group pin. env.OpenMap() runs what the game runs, in its order: OnShow, then the display state
local function AddMap(env)
    local sizes = { player = BLIZZARD_SIZE, party = 11, raid = 8.25 }
    local map = env.CreateFrame("Frame", "WorldMapFrame")
    env.WorldMapFrame = map
    env.canvasScale, env.layouts = 0.5, 0
    function map:GetCanvasScale() return env.canvasScale end
    function map:SynchronizeDisplayState() end

    local pin = { drawn = {}, dataProvider = { GetUnitPinSizesTable = function() return sizes end } }
    function pin:GetMap() return map end
    function pin:SetPinSize(unit, size) self.drawn[unit] = size end
    function pin:SynchronizePinSizes()
        env.layouts = env.layouts + 1
        local scale = self:GetMap():GetCanvasScale()
        for unit, size in pairs(sizes) do self:SetPinSize(unit, size / scale) end
    end
    function map:EnumeratePinsByTemplate(template)
        return pairs(template == "GroupMembersPinTemplate" and { [pin] = true } or {})
    end
    pin:SynchronizePinSizes()

    env.pin, env.sizes = pin, sizes
    env.OpenMap = function()
        for _, fn in ipairs(map.hooks.OnShow or {}) do fn(map) end
        map:SynchronizeDisplayState()
    end
    env.Zoom = function(scale)
        env.canvasScale = scale
        pin:SynchronizePinSizes()
    end
end

-- Mapster's SetArrow: the size goes into Blizzard's table, then the pin is laid out
local function AddMapster(env)
    local function SetArrow()
        env.sizes.player = MAPSTER_SIZE
        env.pin:SynchronizePinSizes()
    end
    SetArrow()
    env.hooksecurefunc(env.WorldMapFrame, "SynchronizeDisplayState", SetArrow)
end

-- Leatrix Maps' "Enhance player icons": a hook behind the layout, and a slider that sets the size at once
local function AddLeatrix(env)
    env.LeatrixSlider = function() env.pin:SetPinSize("player", LEATRIX_SIZE / env.canvasScale) end
    env.hooksecurefunc(env.pin, "SynchronizePinSizes", env.LeatrixSlider)
end

-- Log in and enter the world, the other map AddOns set up before our tweaks are applied, or after them (late)
local function Login(db, others, late)
    local ns, env, Control = P.Login({ addon = "ForeverMapTweaks", saved = "ForeverMapTweaksSettings", db = db, Setup = function(env)
        env.EventRegistry = { RegisterCallback = function() end }
        env.C_Timer.NewTicker = function() return { Cancel = function() end } end
        AddMap(env)
    end })
    local function AddOthers()
        for _, Add in ipairs(others or {}) do Add(env) end
    end
    if not late then AddOthers() end
    env.layouts = 0
    env.FireEvent("PLAYER_ENTERING_WORLD")
    if late then AddOthers() end
    H.eq(Printed(env):find("Failed", 1, true), nil, "no error")
    return ns, env, Control
end

-- The arrow's size on the screen: what the pin got on the canvas times the canvas scale
local function Check(env, expected, what)
    local function OnScreen(unit) return string.format("%.2f", env.pin.drawn[unit] * env.canvasScale) end
    H.eq(OnScreen("player"), string.format("%.2f", expected), what)
    H.eq(OnScreen("party"), "11.00", what .. ": party dots as the game has them")
end

H.test("without another map AddOn: before the map is first opened, while it is open, zoomed and off", function()
    local _, env, Control = Login(nil)
    Check(env, 27 * 0.9, "the default at login")
    Control("arrowScale"):SetValue(0.6)
    env.OpenMap()
    Check(env, 27 * 0.6, "set before the first opening")
    Control("arrowScale"):SetValue(1.5)
    Check(env, 27 * 1.5, "set while it is open")
    env.Zoom(2)
    Check(env, 27 * 1.5, "zoomed: the same size on the screen")
    env.SlashCmdList.FMT("arrow map 0.4")
    Check(env, 27 * 0.4, "by the command")
    H.eq(env.sizes.player, BLIZZARD_SIZE, "the game's size table is not written")

    Click(Control("mapArrow"))
    Check(env, BLIZZARD_SIZE, "off: the game's size at once")
    env.OpenMap()
    env.Zoom(1)
    Check(env, BLIZZARD_SIZE, "off: opened and zoomed")
    Click(Control("mapArrow"))
    Check(env, 27 * 0.4, "on again")
    env.SlashCmdList.FMT("off")
    Check(env, BLIZZARD_SIZE, "the AddOn off")
end)

H.test("beside Mapster the setting's size counts, whoever wrote last, and Mapster's is back when it is off", function()
    for _, late in ipairs({ false, true }) do
        local when = late and " (Mapster after us)" or " (Mapster first)"
        local _, env, Control = Login(nil, { AddMapster }, late)
        Check(env, 27 * 0.9, "at login" .. when)
        env.OpenMap()
        Check(env, 27 * 0.9, "map opened" .. when)
        Control("arrowScale"):SetValue(0.6)
        env.OpenMap()
        env.OpenMap()
        Check(env, 27 * 0.6, "changed, map opened again" .. when)
        Click(Control("mapArrow"))
        Check(env, MAPSTER_SIZE, "off: Mapster's size at once" .. when)
        env.OpenMap()
        Check(env, MAPSTER_SIZE, "off: map opened" .. when)
    end
end)

H.test("beside Leatrix Maps too, also when its slider sets the size", function()
    for _, late in ipairs({ false, true }) do
        local _, env, Control = Login(nil, { AddLeatrix, AddMapster }, late)
        env.OpenMap()
        Check(env, 27 * 0.9, "map opened")
        env.LeatrixSlider()
        Check(env, 27 * 0.9, "its slider moved")
        Click(Control("mapArrow"))
        Check(env, LEATRIX_SIZE, "off: its size")
    end
end)

H.test("with the setting off from the login on, the pin is not touched", function()
    local _, first, Control = Login(nil)
    Click(Control("mapArrow"))
    local _, env = Login(Copy(first.ForeverMapTweaksSettings), { AddMapster })
    H.eq(env.layouts, 0, "no layout asked for")
    Check(env, MAPSTER_SIZE, "Mapster's size")
    env.OpenMap()
    Check(env, MAPSTER_SIZE, "map opened")
end)
