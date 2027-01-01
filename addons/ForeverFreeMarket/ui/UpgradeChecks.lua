local _, FM = ...

-- The four checkboxes of the Upgrades tab, Upgrade, BIS, BCS and Set: what each is saved as, its tooltip's text and a click
-- on it, for the tab's row (ui/Upgrades.lua) and the settings page's Upgrades tab (ui/settings/Tabs.lua, FRV-1341)

local function Settings() return FM.GetSettings() end

-- "BIS" and "BCS" (FRV-605): which row of each slot the tab shows, "bis" (the biggest upgrade, BIS checked: the
-- default), "bcs" (the best deal, BCS checked) or nil (both unchecked: every row). Never both: BIS wins a saved pair
function FM.UpgradesBestMode()
    local s = Settings()
    if s.upgradeBIS ~= false then return "bis" end
    if s.upgradeBCS == true then return "bcs" end
    return nil
end

-- A click on BIS ("bis") or BCS ("bcs"), on = checked now: they work as a switch, checking one unchecks the other;
-- unchecking one leaves both unchecked (saved). The other key is always written: a character's own settings table of
-- before 1.154 gets a missing key from the account's value only when it is read, which may be BCS on (review round 1)
function FM.UpgradesSetBestMode(mode, on)
    local s = Settings()
    on = on and true or false
    if mode == "bis" then
        s.upgradeBIS, s.upgradeBCS = on, false
    elseif mode == "bcs" then
        s.upgradeBIS, s.upgradeBCS = false, on
    end
end

-- "Upgrade" (FRV-244): only Pawn's upgrades for the chosen spec; on unless unchecked (saved)
function FM.UpgradesOnlyOn()
    return Settings().upgradeOnly ~= false
end

-- "Set" (FRV-289): the item set bonuses count in the numbers, set bundles are listed; on unless unchecked (saved)
function FM.UpgradesSetOn()
    return Settings().upgradeSets ~= false
end

-- Its four checkboxes, in the tab's row and on the settings page's Upgrades tab (FRV-1341), one tooltip text and one way to
-- change each: only real upgrades (FRV-244), the biggest upgrade or the best deal of each slot (FRV-605), the set bonuses
-- (FRV-289)
local BUNDLE_TIP = " A set bundle or a pair for both hands shows in place of the rows of its slots when it beats them."
FM.UPGRADE_CHECK_TIPS = {
    upgradeOnly = "Only gear that is an upgrade for the chosen spec. Uncheck to see the other gear you can wear too.",
    upgradeBIS = "Best in slot: only the biggest upgrade of each slot (the two best rings), whatever its price. Excludes BCS." .. BUNDLE_TIP,
    upgradeBCS = "Best cost-benefit: only the best deal of each slot (the two best rings). Excludes BIS." .. BUNDLE_TIP,
    upgradeSets = "Count item set bonuses: the pieces you wear or own, the bonuses a piece adds or a replacement loses, and pieces of one set bought together. Unchecked: each item on its own stats.",
}

-- A click on one of them, wherever it is: saved, the tab and an open settings page follow
function FM.UpgradesSetCheck(key, on)
    on = on and true or false
    if key == "upgradeBIS" or key == "upgradeBCS" then
        FM.UpgradesSetBestMode(key == "upgradeBIS" and "bis" or "bcs", on)
    else
        Settings()[key] = on
    end
    if FM.TableFiltersChanged then FM.TableFiltersChanged("upgrades") end
    if FM.RefreshSettingsPanel then FM.RefreshSettingsPanel() end
end

-- Whether it is checked now
function FM.UpgradesCheckOn(key)
    if key == "upgradeBIS" then return FM.UpgradesBestMode() == "bis" end
    if key == "upgradeBCS" then return FM.UpgradesBestMode() == "bcs" end
    if key == "upgradeOnly" then return FM.UpgradesOnlyOn() end
    return FM.UpgradesSetOn()
end
