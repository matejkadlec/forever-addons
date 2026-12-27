local _, ns = ...

-- Seal of Light at low health (FRV-1206), a part of the Unsealed Wrath helper (SealHelper.lua). The client never tells an
-- AddOn the player's health, so nothing here knows whether it is low. The helper draws two texts at one place, the next
-- step at enough health and the one at low health, and the client itself shows one of them: it looks the health up in a
-- curve whose answer goes unread into the alpha of the frame each text stands in.
-- What is known decides the rest: which seal is up says which of the two limits counts, so the text does not jump back
-- and forth, and the mana is told by whether the seal can be cast.

-- Cache frequently used functions
local ipairs = ipairs
local pcall = pcall
local string_format = string.format
local tostring = tostring
local CreateFrame = CreateFrame

local HEALTH_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH" }

-- It only listens while the setting is in use
local watcher = CreateFrame("Frame")
local canCast = false -- there is enough mana for Seal of Light
-- The curves of each of the two limits, made again only when it changes: [setting] = { percent, below, above }
local curves = {}
-- What is drawn by the health now: normal and low (the frames of the two texts), setting and percent (the limit that
-- counts); percent is nil while there is only one text
local drawn = {}

--------------------------------------------------------------------------------
-- The client's choice by a health it hides
--------------------------------------------------------------------------------

-- Two step curves over the share of a unit's health: alpha 1 below this share and 0 from it up, and the other way round
function ns.CreateHealthCurves(share)
    local function Step(below, above)
        local curve = C_CurveUtil.CreateColorCurve()
        curve:SetType(Enum.LuaCurveType.Step)
        curve:AddPoint(0, CreateColor(1, 1, 1, below))
        curve:AddPoint(share, CreateColor(1, 1, 1, above))
        return curve
    end
    return Step(1, 0), Step(0, 1)
end

-- The alpha a curve gives for a unit's health: a secret value, only to be handed to SetAlpha
function ns.GetHealthAlpha(unit, curve)
    local _, _, _, alpha = UnitHealthPercent(unit, true, curve):GetRGBA()
    return alpha
end

--------------------------------------------------------------------------------
-- The two texts
--------------------------------------------------------------------------------

-- True while the text looks after the health
local function IsUsed()
    return ns.IsSealHelperAvailable() and ns.GetDB().wrathHelper.light and ns.GetNeedSealID("light") ~= nil
end
ns.IsSealHealthUsed = IsUsed

-- True if the mana is enough for Seal of Light, also when nothing tells
function ns.CanCastSealOfLight()
    return canCast
end

-- The setting whose limit counts and its percent: the second one while Seal of Light is up
local function GetLimit(isLightUp)
    local settings = ns.GetDB().wrathHelper
    if isLightUp then
        return "lightBack", ns.HealthBack(settings)
    end
    return "lightUnder", settings.lightUnder
end

-- The alphas of the normal and the low text at a limit
local function ReadAlphas(setting, percent)
    local pair = curves[setting]
    if not pair or pair.percent ~= percent then
        local below, above = ns.CreateHealthCurves(percent / 100)
        pair = { percent = percent, below = below, above = above }
        curves[setting] = pair
    end
    return ns.GetHealthAlpha("player", pair.above), ns.GetHealthAlpha("player", pair.below)
end

local function SetAlphas(normalAlpha, lowAlpha)
    drawn.normal:SetAlpha(normalAlpha)
    drawn.low:SetAlpha(lowAlpha)
end

-- Let the client pick the text again; a client that refuses shows the normal one
local function Draw()
    local ok, normalAlpha, lowAlpha = pcall(ReadAlphas, drawn.setting, drawn.percent)
    if not (ok and pcall(SetAlphas, normalAlpha, lowAlpha)) then
        SetAlphas(1, 0)
    end
end

-- Show one of two texts by the player's health; normal, low: the frames they stand in, low is nil while there is only one
function ns.SplitByHealth(normal, low, isLightUp)
    local setting, percent = nil, nil
    if low then
        setting, percent = GetLimit(isLightUp)
    end
    if setting == drawn.setting and percent == drawn.percent then
        return
    end
    drawn.normal, drawn.low, drawn.setting, drawn.percent = normal, low, setting, percent
    if low then
        Draw()
    else
        normal:SetAlpha(1)
    end
end

--------------------------------------------------------------------------------
-- Tracking
--------------------------------------------------------------------------------

-- Look whether there is enough mana for Seal of Light; returns whether that changed
local function CheckCost()
    local before = canCast
    canCast = IsUsed() and ns.IsTooDear(ns.GetNeedSealID("light")) ~= true
    return canCast ~= before
end

-- Follow the settings, the talent and the seals
function ns.RefreshSealHealth()
    if IsUsed() then
        for _, event in ipairs(HEALTH_EVENTS) do
            watcher:RegisterUnitEvent(event, "player")
        end
        watcher:RegisterUnitEvent("UNIT_POWER_UPDATE", "player")
        watcher:RegisterEvent("SPELL_UPDATE_USABLE")
    else
        watcher:UnregisterAllEvents()
    end
    CheckCost()
end

watcher:SetScript("OnEvent", function(_, event)
    if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
        if drawn.percent then
            Draw()
        end
    elseif CheckCost() then
        ns.UpdateSealHelper()
    end
end)

--------------------------------------------------------------------------------
-- Settings and debug
--------------------------------------------------------------------------------

-- Why "Prefer Seal of Light at low health" does nothing on this character, nil when it does
function ns.GetSealOfLightProblem()
    return not ns.GetNeedSealID("light") and "Your character has not learned Seal of Light yet. A Paladin can from level 30 on."
        or nil
end

-- What "Prefer Seal of Light at low health" goes by, for /fst debug; isLightUp: Seal of Light is up now
function ns.PrintHealthDebug(Print, isLightUp)
    if not IsUsed() then
        Print("Seal of Light at low health:", "not used. " .. (ns.GetSealOfLightProblem()
            or "The Unsealed Wrath text or \"Prefer Seal of Light at low health\" is off."))
        return
    end
    CheckCost()
    local setting, percent = GetLimit(isLightUp)
    Print("Seal of Light at low health:", string_format("in use, now %s %d%% of your health (Seal of Light is %s), %s",
        isLightUp and "until" or "under", percent, isLightUp and "up" or "not up",
        canCast and "enough mana for it" or "not enough mana for it"))
    -- the alphas stay unread, only whether the client gives them counts
    local ok, problem = pcall(ReadAlphas, setting, percent)
    Print("Text by your health:", ok and "the client answers"
        or "refused, the normal text shows: " .. (ns.IsSecret(problem) and "secret" or tostring(problem)))
end
