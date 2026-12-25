local addonName, ns = ...

-- The creature types, every setting of the AddOn (declared once for the shared settings code, JimsForeverSettings.lua,
-- FRV-579) and the decision which target switches the tracking (FRV-588), without game calls: tests/forevertrackingaid/

ns.ADDON_PREFIX = "FTA"
ns.ADDON_FULL_NAME = "Forever Tracking Aid"

-- Seconds after a tracking change until the game lets it change again
ns.GCD_DELAY = 1.5

-- The creature types with a tracking spell, in display order. id and creature: UnitCreatureType's second return and its
-- English first one; spell: the tracking spell's English name, used when the client does not report spell IDs
ns.KINDS = {
    { key = "beasts", label = "Beasts", id = 1, creature = "Beast", spellID = 1494, spell = "Track Beasts" },
    { key = "demons", label = "Demons", id = 3, creature = "Demon", spellID = 19878, spell = "Track Demons" },
    { key = "dragonkin", label = "Dragonkin", id = 2, creature = "Dragonkin", spellID = 19879, spell = "Track Dragonkin" },
    { key = "elementals", label = "Elementals", id = 4, creature = "Elemental", spellID = 19880, spell = "Track Elementals" },
    { key = "giants", label = "Giants", id = 5, creature = "Giant", spellID = 19882, spell = "Track Giants" },
    { key = "humanoids", label = "Humanoids", id = 7, creature = "Humanoid", spellID = 19883, spell = "Track Humanoids" },
    { key = "undead", label = "Undead", id = 6, creature = "Undead", spellID = 19884, spell = "Track Undead" }
}

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

local LIST = {
    { path = "enabled", kind = "boolean", default = true, label = "Enable Forever Tracking Aid", isSwitch = true },
    { path = "keepOther", kind = "boolean", default = false, label = "Keep Find Herbs, Find Minerals and other tracking" }
}
for _, kind in ipairs(ns.KINDS) do
    LIST[#LIST + 1] = { path = "switchFor." .. kind.key, kind = "boolean", default = true, label = kind.label,
        group = "Switch for" }
end
LIST[#LIST + 1] = { path = "chatLines", kind = "boolean", default = true, label = "Chat line for each tracking switch" }

ns.settings = JimsForeverAddOns:NewSettings({
    addon = addonName,
    name = "Tracking Aid",
    title = ns.ADDON_FULL_NAME,
    prefix = ns.ADDON_PREFIX,
    description = "Switches a Hunter's tracking to the creature type of the target",
    list = LIST,
    -- another set or many new values at once
    OnChange = function()
        ns.RefreshActivation()
    end,
    OnRefresh = function()
        if ns.RefreshSettingsPanel then
            ns.RefreshSettingsPanel()
        end
    end
})

--------------------------------------------------------------------------------
-- The decision
--------------------------------------------------------------------------------

-- The entry of KINDS for what UnitCreatureType returned, nil for a type without a tracking spell
function ns.GetKind(creature, id)
    for _, kind in ipairs(ns.KINDS) do
        if id ~= nil and kind.id == id then
            return kind
        end
    end
    for _, kind in ipairs(ns.KINDS) do
        if creature ~= nil and kind.creature == creature then
            return kind
        end
    end
    return nil
end

-- True for the reaction of a neutral or hostile unit
function ns.IsSwitchReaction(reaction)
    return reaction ~= nil and reaction <= 4
end

-- What a neutral or hostile target of a kind (nil: none of ours) does: "switch", "wait" and the seconds until it can be
-- tried again, or nil. tracking: { active = the creature tracking spell that is on, hasOther = whether another tracking
-- is (Find Herbs), isKnown = whether the Hunter knows the kind's spell, age = seconds since the last tracking change }
function ns.Decide(settings, kind, tracking)
    if not kind or not settings.switchFor[kind.key] or not tracking.isKnown or tracking.active == kind.spellID then
        return nil
    end
    if settings.keepOther and tracking.hasOther then
        return nil
    end
    if tracking.age < ns.GCD_DELAY then
        return "wait", ns.GCD_DELAY - tracking.age
    end
    return "switch"
end
