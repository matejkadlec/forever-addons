local _, FMT = ...

-- World map player arrow size (1 = 27 px, the game's own size). The map's group pin draws the arrow and gets its size
-- through SetPinSize whenever the map is laid out (SynchronizePinSizes: opened, resized, zoomed). A hook behind SetPinSize
-- sets the size of the setting, so it is the last word whoever asked for the layout: Mapster writes its own arrow size at
-- login and after every opening of the map, later than the map's OnShow (FRV-1190). The map's size table is only left as it
-- is, so with the setting off the next layout brings back the game's size, or that of another map AddOn.

local hooksecurefunc = hooksecurefunc

local MAP_ARROW_BASE_SIZE = 27

local hookedPins = {} -- pins with our hook, it cannot be taken off again
local arrowSize -- the arrow's size on screen while the setting is on, nil while it is off
local isSettingSize = false -- our own SetPinSize is running

-- Give the arrow the size of the setting; a pin's size counts on the map's canvas, so its scale is taken out
local function SetArrowSize(pin)
    local scale = pin:GetMap():GetCanvasScale()
    if scale and scale > 0 then
        isSettingSize = true
        pin:SetPinSize("player", arrowSize / scale)
        isSettingSize = false
    end
end

local function OnSetPinSize(pin, unit)
    if arrowSize and unit == "player" and not isSettingSize then
        SetArrowSize(pin)
    end
end

local function ApplyMapArrow()
    local map = _G.WorldMapFrame
    if not map or not map.EnumeratePinsByTemplate then
        return
    end

    local db = FMT.GetSettings()
    local wasOn = arrowSize ~= nil
    arrowSize = db.enabled and db.mapArrow and MAP_ARROW_BASE_SIZE * db.arrowScale or nil
    if not arrowSize and not wasOn then
        return
    end
    -- one permanent pin, there since the map was loaded
    for pin in map:EnumeratePinsByTemplate("GroupMembersPinTemplate") do
        if arrowSize then
            if not hookedPins[pin] then
                hookedPins[pin] = true
                hooksecurefunc(pin, "SetPinSize", OnSetPinSize)
            end
            SetArrowSize(pin)
        else
            pin:SynchronizePinSizes()
        end
    end
end

FMT.RegisterTweak("MapArrow", ApplyMapArrow)
