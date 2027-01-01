local addonName, ns = ...

-- Every setting of the AddOn, declared once for the shared settings code (JimsForeverSettings.lua, FRV-583): its
-- default, what is valid, its label and what the page says about it. "All characters" (ForeverEnhancedMailboxSettings
-- itself) and each character's own set hold exactly these. The characters, recipients and players seen of the
-- recipient list are no settings: they stay in ForeverEnhancedMailboxDB, one for the account.

local L = ns.L

local ipairs = ipairs
local type = type
local string_upper = string.upper

-- What a right-click on the arrow does when it starts nothing (else the mode of the run it starts, FRV-593)
ns.CLICK_NOTHING = "none"

local LIST = {
    { path = "enabled", kind = "boolean", default = true, label = L.SETTINGS_ENABLE, tip = L.SETTINGS_ENABLE_TIP,
        isSwitch = true },

    -- Collect items stops while this many bag slots are free (0: until the bags are full)
    { path = "keepFree", kind = "number", default = 5, min = ns.KEEP_MIN, max = ns.KEEP_MAX, step = 1,
        label = L.SETTINGS_KEEP, tip = L.SETTINGS_KEEP_TIP },
    -- at that limit, still take an attachment that fits whole into one stack the bags hold (FRV-349)
    { path = "stacks", kind = "boolean", default = true, label = L.SETTINGS_STACKS, tip = L.SETTINGS_STACKS_TIP },
    -- when the server holds more mail than the inbox shows, wait for the next list and go on (FRV-350)
    { path = "refresh", kind = "boolean", default = true, label = L.SETTINGS_REFRESH, tip = L.SETTINGS_REFRESH_TIP },
    -- the items (FRV-661) and the gold (FRV-603) are collected without a click when the mailbox opens
    { path = "autoItems", kind = "boolean", default = true, label = L.SETTINGS_AUTO_ITEMS,
        tip = L.SETTINGS_AUTO_ITEMS_TIP },
    { path = "autoGold", kind = "boolean", default = true, label = L.SETTINGS_AUTO_GOLD,
        tip = L.SETTINGS_AUTO_GOLD_TIP },
    -- letters from the game that hold nothing go by themselves (FRV-1259; Letters.lua). Off by default: a deleted letter
    -- does not come back
    { path = "deleteLetters", kind = "boolean", default = false, label = L.SETTINGS_LETTERS,
        tip = L.SETTINGS_LETTERS_TIP },
    -- the run a right-click on the arrow starts, and the sound at the end of a run (FRV-593)
    { path = "rightClick", kind = "choice", default = ns.CLICK_NOTHING, label = L.SETTINGS_RIGHT_CLICK,
        tip = L.SETTINGS_RIGHT_CLICK_TIP, choices = {
            { value = ns.CLICK_NOTHING, name = L.RIGHT_CLICK_NOTHING },
            { value = "gold", name = L.RIGHT_CLICK_GOLD },
            { value = "items", name = L.RIGHT_CLICK_ITEMS },
            { value = "all", name = L.RIGHT_CLICK_ALL }
        } },
    { path = "endSound", kind = "boolean", default = false, label = L.SETTINGS_END_SOUND,
        tip = L.SETTINGS_END_SOUND_TIP },
    -- the "#" button left of Open All, which collects what a pick of Forever Free Market needs (FRV-1247)
    { path = "pickButton", kind = "boolean", default = true, label = L.SETTINGS_PICK_BUTTON,
        tip = L.SETTINGS_PICK_BUTTON_TIP },

    -- the checkboxes on the inbox rows and Collect selected with them (FRV-593)
    { path = "selectBoxes", kind = "boolean", default = true, label = L.SETTINGS_BOXES, tip = L.SETTINGS_BOXES_TIP },
    -- inbox rows colored by the days the mail has left, only the expiring ones, and the days under which a mail is
    -- expiring (FRV-657; Core.lua: ns.RowBand)
    { path = "rowColors", kind = "boolean", default = true, label = L.SETTINGS_ROW_COLORS,
        tip = L.SETTINGS_ROW_COLORS_TIP, group = L.SETTINGS_CARD_COLORS },
    { path = "rowColorsExpiring", kind = "boolean", default = false, label = L.SETTINGS_EXPIRING,
        tip = L.SETTINGS_EXPIRING_TIP, group = L.SETTINGS_CARD_COLORS },
    { path = "expireDays", kind = "number", default = 3, min = ns.EXPIRE_MIN, max = ns.EXPIRE_MAX, step = 1,
        unit = " " .. L.SETTINGS_DAYS, label = L.SETTINGS_EXPIRE_DAYS, tip = L.SETTINGS_EXPIRE_DAYS_TIP,
        group = L.SETTINGS_CARD_COLORS },
    -- the modified click's line in an inbox row's tooltip
    { path = "hint", kind = "boolean", default = true, label = L.SETTINGS_HINT, tip = L.SETTINGS_HINT_TIP },

    -- the recipient list on Send Mail, every alt in it, and how many of the last recipients who are no alts (FRV-658)
    { path = "recipients", kind = "boolean", default = true, label = L.SETTINGS_RECIPIENTS,
        tip = L.SETTINGS_RECIPIENTS_TIP, group = L.SETTINGS_CARD_RECIPIENTS },
    { path = "recipientsAlts", kind = "boolean", default = true, label = L.SETTINGS_ALTS, tip = L.SETTINGS_ALTS_TIP,
        group = L.SETTINGS_CARD_RECIPIENTS },
    { path = "recentCount", kind = "number", default = 5, min = ns.RECIPIENTS_MIN, max = ns.RECIPIENTS_MAX, step = 1,
        label = L.SETTINGS_RECENT, tip = L.SETTINGS_RECENT_TIP, group = L.SETTINGS_CARD_RECIPIENTS },
    -- "gold" as the subject of a mail that sends only gold (FRV-672)
    { path = "goldSubject", kind = "boolean", default = true, label = L.SETTINGS_GOLD_SUBJECT,
        tip = L.SETTINGS_GOLD_SUBJECT_TIP }
}

-- The mail types a collection takes from (FRV-348; Core.lua: ns.KINDS), all on: "kinds.sold", "kinds.won", ...
for _, kind in ipairs(ns.KINDS) do
    local key = string_upper(kind)
    LIST[#LIST + 1] = { path = "kinds." .. kind, kind = "boolean", default = true, label = L["TYPE_" .. key],
        tip = L["SETTINGS_TYPE_TIP_" .. key], group = L.SETTINGS_CARD_TYPES }
end

-- Take the saved table over when the AddOn loads (every declared setting checked) and return it
function ns.LoadSettings(saved)
    saved = type(saved) == "table" and saved or {}
    -- 1.3 saved the number of recipients as recipientsCount, 3 unless it was changed: only a changed one stays
    if saved.recentCount == nil and saved.recipientsCount ~= 3 then
        saved.recentCount = saved.recipientsCount
    end
    saved.recipientsCount = nil
    ns.settings = ns.settings or JimsForeverAddOns:NewSettings({
        addon = addonName, name = L.SETTINGS_NAME, title = ns.ADDON_DISPLAY_NAME, prefix = ns.ADDON_PREFIX,
        description = L.SETTINGS_INTRO,
        list = LIST,
        hasTransfer = true,
        -- another set or many new values at once
        OnChange = function() ns.OnSetReplaced() end,
        OnRefresh = function()
            if ns.RefreshSettingsPanel then
                ns.RefreshSettingsPanel()
            end
        end
    })
    ns.settings:Load(saved)
    return saved
end
