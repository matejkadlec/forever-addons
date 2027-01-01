local _, FM = ...

-- The filters dialog of the market table (FRV-89): one window for the filters of Picks, Craft, Flip (1.74, FRV-259),
-- Learn, Farm (1.86, FRV-298) and Learn's list Level up (FRV-1322). It shows the set of the current tab (title "Picks filters"), only the options that
-- tab has; the global set and "Use global filters" are gone since 1.78 (FRV-277). ui/table/ opens it with its
-- "Filters" button and keeps it in step on every render (FM.FiltersDialogSync): a tab switch shows the new tab's set, a
-- tab without filters hides it until you are back, closing the table closes it. No change starts a computation itself
-- (FM.TableFiltersChanged, FRV-673): Craft, Flip and Learn filter the rows they have at once, Picks' plan and Farm's pass
-- take it with their next one (Refresh, which glows until then, or a ticked trigger of Auto-refresh: "Filters changed"). Opaque, movable, an X;
-- Esc closes it (UISpecialFrames, like the table). It opens where it was last closed
-- (tableFiltersPos, the screen position of its top left corner), the first time beside the table. A child option is
-- greyed out while its parent is unchecked. The values live in core/TabFilters.lua (FM.FilterSet, FM.FilterClamp), always the
-- character's own (FRV-674: FM.CHAR_FILTERS; the line at the dialog's bottom says so), while the dialog's place stays one
-- for the account. Since 1.80 (FRV-291, FRV-290):
-- "Profitable" ("Is profitable" until 1.173, FRV-621) first on Craft (checked by default) and Learn (unchecked), "Skill
-- up" (a dropdown, Gray to Orange) last on Craft, and on Picks Skill up and Exclude stock for crafting indented under
-- Exclude crafting. Since 1.86
-- (FRV-298) Farm has a set too: "Mob level" from / to (two boxes on one row, grey while they follow your level) and
-- "Elites", since 1.93 "Dungeons" (FRV-303), since 1.146 "Nodes" (FRV-525, checked by default). Since 1.89 (FRV-326) a
-- tab's main filters sit in the table's filter row instead (FM.FILTER_ROW: Craft's Profitable and Skill up, Learn's
-- Profitable, Flip's
-- Exclude dip / vendor / AH flips; since 1.192 Farm's Zone and By zone, FRV-701), so Flip has no dialog; this file makes
-- and lays out those controls too. Since 1.107
-- Picks has "Crafting diversity" under Exclude crafting (FRV-364) and "Exclude already listed items" four thresholds
-- (FRV-389), each row with a box of its own since 1.173 (FRV-587; until then the settings page chose them): ticked, the
-- threshold is used. Those boxes are settings (tableListedCountOn, ...On), not filters of the tab's set.
-- Since 1.136 "Restore defaults" left of the X sets the tab's filters back to their defaults at once (FRV-385,
-- FM.FiltersRestoreDefaults): what its dialog holds and its filter row shows, nothing of another tab. Since 1.174 Picks'
-- "Keep edits" is the last row of its left column (FRV-621; in the budget row until then): a setting too
-- (tablePicksLockManual), beside "Gold of all characters", the last row of the right one.

local type = type
local ipairs = ipairs
local string_format = string.format
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max

local NAME = "ForeverMarketFilters"
local PAD = 14
local TOP = 30          -- the title row
local NOTE_H = 18       -- the line at the bottom: whose filters these are (FRV-674)
local ROW_H = 26
local INDENT = 18
local COLUMN_ROWS = 12 -- more rows than this: two columns (FRV-456)
local COLUMN_GAP = 10  -- between the two columns
local TAB_NAME = { picks = "Picks", latest = "Craft", flips = "Flip", learn = "Learn", farm = "Farm",
    levelup = "Level up" }
local BOX_W = { [1] = 20, [2] = 20, [3] = 28 } -- a number box as wide as its digits
local USE_W = 22       -- a row's own checkbox before its label (FRV-587)
local BUTTON_W = 110   -- a row's button (Reset choices, FRV-1339)
local DROPDOWN_W = 110 -- a dropdown's width (Skill up)
local COIN = { "|cFFFFD700g|r", "|cFFC7C7CFs|r", "|cFFEDA55Fc|r" }
local CLOSE_W = 24     -- the X (UIPanelCloseButtonNoScripts), 3 px in from the corner
local RESTORE_GAP = 2  -- Restore defaults right of the title, this far left of the X (FRV-385)
local RESTORE_TIP = "Every filter in this window and in the tab's filter row back to its default. Rarities, the profession and the character stay."
local RESTORE_TIP_LEVEL = "Every filter in this window back to its default. Target skill, the route's mode, the profession and the character stay."

-- Skill up's choices (FRV-291): at least this color at your skill now (trade/SkillUp.lua), each in its color
local function SkillUpChoices()
    local out = {}
    for level = 0, 3 do out[#out + 1] = { value = level, text = FM.SkillUpName and FM.SkillUpName(level) or tostring(level) } end
    return out
end

local PROFITABLE_TIP = "Only what earns: %s Unchecked%s: %s"

-- The options in order; parent = the option it is indented under, which greys it out while unchecked; under = the
-- option it is indented under without that (Picks' crafting options under Exclude crafting, FRV-291); box = the digits
-- of its number box; money = a value in gold, silver and copper boxes; choices = a dropdown of these values;
-- craftOnly = it only matters for crafting: greyed out in Picks' dialog while Exclude crafting is checked there (FRV-209);
-- use = a setting with a checkbox of its own before the label: unticked, the row's value is not used and its box is grey
-- (FRV-587), title = its tooltip's title; note = a line of text without a control (shown with its parent,
-- or a heading of its own on its tabs, FRV-1322);
-- setting = a checkbox of this setting (FM.GetSettings), not of the tab's set, and tabs = the tabs that show it (Picks' Keep
-- edits, FRV-621), input = one that is off by default and read by what the tab computes (Level up's, FRV-1322); bottom = in two columns it stands at the bottom of its column (left = of the left one);
-- to = a second box on the same row for this key (Farm's Mob level from / to, FRV-298); suffix = a text after the box
-- (the thresholds' units, FRV-389)
local OPTIONS = {
    -- Craft (FRV-291) and Learn (FRV-290): the same words, Craft's checked by default (its list until 1.80), Learn's not
    { key = "profitable", label = "Profitable",
        tip = string_format(PROFITABLE_TIP, "crafts that earn, at least 1c per item and the settings page's Min. Craft profit (Marketplace tab, Rows: a % of what one item costs and / or an amount) (default on).",
            "", "every craft, losing ones too, their PPD and PPG in red: sorted by PPD or PPG the smallest loss comes right after the crafts that earn.") },
    { key = "learnProfitable", label = "Profitable",
        tip = string_format(PROFITABLE_TIP, "recipes whose craft earns: a PPG above 0 over the last 7 days, and a profit on 80% of those days (the last 3 count double); with fewer than 3 days of prices, a PPG above 0 at the prices now (default off).",
            " (default)", "every recipe you can still learn, losing ones too.") },
    { key = "learn", label = "Include not learned recipes", craftOnly = true,
        tip = "Recipes you have not learned yet: the ones you can learn now, and with the options below also those above your level or skill (default on)." },
    { key = "overLevel", parent = "learn", label = "Over character level", craftOnly = true,
        tip = "Also recipes that need a higher character level than yours, up to the cap below (Lobster Stew needs 45); a recipe that needs a higher rank of the profession counts that rank's level too. On Picks they are information only (\"Level for\"): nothing in the plan learns them. Unchecked (default): only what your level can learn." },
    { key = "overLevelCap", parent = "overLevel", label = "Over character level cap", box = 2, craftOnly = true,
        tip = "How many levels above yours a recipe may need (default 5)." },
    { key = "overSkill", parent = "learn", label = "Over skill level", craftOnly = true,
        tip = "Also recipes that need more skill than you have now, up to the cap below, also past your rank's cap: the row's tooltip names the rank to train. Unchecked: only what your skill can learn now (default on). On Picks they are information only (\"Level for\")." },
    { key = "overSkillCap", parent = "overSkill", label = "Over skill level cap", box = 3, craftOnly = true,
        tip = "How many skill points above yours a recipe may need (default 10)." },
    -- FRV-325: the same words on Picks and Craft (unchecked by default) and on Learn (its own key, checked by default)
    { key = "overRep", parent = "learn", label = "Over reputation level", craftOnly = true,
        tip = "Also recipes you can learn only with a reputation you do not have yet (Might of the Timbermaw: Honored with Timbermaw Hold); their requirement is red. Unchecked (default): they are left out. A recipe you can learn another way shows either way." },
    { key = "learnOverRep", label = "Over reputation level",
        tip = "Also recipes you can learn only with a reputation you do not have yet; their requirement is red. Where the AH sells turn-ins that buy the standing, Cost and Pays back count them (default on)." },
    -- FRV-1282: under Over reputation level
    { key = "learnNoBop", label = "Exclude BoP",
        tip = "Leaves out recipes whose pattern only drops and binds when picked up: you have to loot it yourself, in a dungeon or a raid. Recipes a trainer, a vendor or the AH sells and those a quest gives always show (default on)." },
    -- FRV-362: recipes that need a crafting station (Sewing Machine, Tanning Rack, Iron Oven, ...) you do not have
    { key = "stations", label = "Include not learned crafting stations", craftOnly = true,
        tip = "Also recipes that need a crafting station you do not have (a Sewing Machine, an Iron Oven). On Picks the plan may then also learn and craft the station, when that pays back within 3 days. Unchecked (default): they are left out." },
    { key = "stationOverSkill", parent = "stations", label = "Over skill level", craftOnly = true,
        tip = "Also a station that needs more skill to be placed than you have (the Sewing Machine: Leatherworking 300), up to the cap below. On Picks such a recipe is information only (\"Level for\"). Unchecked (default): left out." },
    { key = "stationOverSkillCap", parent = "stationOverSkill", label = "Over skill level cap", box = 3, craftOnly = true,
        tip = "How many skill points above yours a station may need (default 5)." },
    { key = "noCraft", label = "Exclude crafting",
        tip = "The plan crafts nothing and learns no recipe; their gold goes to the other picks (default off). Crafted items you hold can still be a Stock pick. While it is checked, the options for crafting are off here." },
    -- FRV-364: under Exclude crafting, above Skill up; off while it is checked like its siblings
    { key = "craftDiversity", under = "noCraft", label = "Crafting diversity", box = 2, craftOnly = true,
        tip = "The most different items you crafted that you have on the AH at once (all your characters), the plan's new crafts included. An item you already list takes no new place. 0 or empty: no limit (default 12)." },
    -- FRV-291: last on Craft; on Picks under Exclude crafting with Exclude stock for crafting, both off while it is checked
    { key = "skillUp", under = "noCraft", label = "Skill up", choices = SkillUpChoices, craftOnly = true,
        tip = "Only recipes that give at least this skill-up chance, now or as soon as you can learn them. Gray (default): every recipe. Green: sometimes, Yellow: usually, Orange: a sure point with every craft. How far above your skill they go is Over skill level's. On Picks it limits the crafting picks; vendor resells and flips stay." },
    { key = "noStock", under = "noCraft", label = "Exclude stock for crafting", craftOnly = true,
        tip = "Checked: the plan buys every material, as if your bags, bank and mail were empty. Unchecked (default): the materials you hold are used first and only the rest is bought. Units of the pick's own item that you hold count either way." },
    { key = "noVendor", label = "Exclude vendor flips",
        tip = "The plan buys nothing from vendors to resell on the AH; their gold goes to the other picks (default off)." },
    { key = "noFlip", label = "Exclude AH flips",
        tip = "The plan buys nothing on the AH to list again (the flips of the Flip tab); their gold goes to the other picks (default off)." },
    -- FRV-259, independent since FRV-261: always clickable, as it also decides the Flip tab (which has no Exclude AH
    -- flips); with Exclude AH flips checked it does not matter for Picks, every AH flip is excluded there already
    { key = "noDip", label = "Exclude dip flips",
        tip = "Flips that wait for the price: they buy now and list only once the price is back ('wait until the price is ...'). A Buy-out lists now and stays (default on: no Dip flip)." },
    -- FRV-389: four thresholds, each used while its own box is ticked (FRV-587)
    { key = "noListed", label = "Exclude already listed items",
        tip = "An item you already have on the AH (all your characters) is left out of Picks once your auctions of it reach every ticked threshold below (default off). With none ticked, any auction of yours does." },
    { key = "listedNote", parent = "noListed", note = true, label = "once your auctions of it reach every ticked threshold:" },
    { key = "listedCount", parent = "noListed", use = "tableListedCountOn", label = "at least", box = 3, suffix = "units",
        title = "At least this many units",
        tip = "Ticked by default. You have at least this many units of the item on the AH. Next to a share threshold this is a minimum: with fewer units the item is never left out. Default 1 (0 or empty becomes 1)." },
    { key = "listedValue", parent = "noListed", use = "tableListedValueOn", label = "worth at least", money = true,
        title = "Worth at least this much",
        tip = "Unticked by default. Your auctions of the item are worth at least this much in all, at your listing prices. Next to a share threshold this is a minimum too. Default 1c, which any auction reaches (0g 0s 0c becomes 1c)." },
    { key = "listedShare8", parent = "noListed", use = "tableListedShare8On", label = "at least", box = 3,
        suffix = "% of its C/8h", title = "At least this share of its C/8h",
        tip = "Ticked by default. Your auctions are at least this share of the item's C/8h, the units that leave the AH in about 8 hours. At 15%, a C/8h of 40 is reached with 6 units. Default 15% (0 or empty becomes 1)." },
    { key = "listedShare24", parent = "noListed", use = "tableListedShare24On", label = "at least", box = 3,
        suffix = "% of its C/24h", title = "At least this share of its C/24h",
        tip = "Unticked by default. The same against C/24h, the units that leave the AH in about 24 hours. C/24h is three times C/8h, so 5% here is the same as 15% there: use one of the two. Default 5% (0 or empty becomes 1)." },
    -- FRV-622: whose stock a craft uses (trade/picks/); off while no stock is used at all
    { key = "allStock", label = "Stock of all characters", offBy = "noStock", bottom = true,
        offText = "Off while Exclude stock for crafting is checked: the plan buys every material.",
        tip = "Checked: a craft may use what any of your characters holds; the pick says who mails what to whom. Unchecked (default): only what the character that crafts it holds, so materials you buy for another character count once you mailed them." },
    { key = "allGold", label = "Gold of all characters", bottom = true,
        tip = "Checked: the budget counts the gold of all your characters of this realm and faction, as last recorded. Mail it to this character before you spend it; the plan's summary names who has how much. Unchecked (default): this character's gold only." },
    -- FRV-621: the setting of FRV-188 ("Lock manual plan changes" until 1.58), in the budget row until 1.173
    { key = "keepEdits", label = "Keep edits", setting = "tablePicksLockManual", tabs = { picks = true }, bottom = true, left = true,
        tip = "Checked (default): the amounts you typed into picks stay when the plan is made again, each pick with your number and in its place, until you empty the amount, the pick is done or you remove it (right-click > Remove from Picks).",
        tip2 = "Unchecked: the next new plan starts from its own numbers and drops yours." },
    -- Farm (FRV-298)
    { key = "farmMinLevel", to = "farmMaxLevel", label = "Mob level", box = 2,
        auto = function() -- what 0 shows: your level's range (trade/Farm.lua)
            if not FM.FarmLevelRange then return nil end
            return FM.FarmLevelRange(nil, FM.PlayerLevel and FM.PlayerLevel() or 1)
        end,
        tip = "A mob shows when any of its levels is in this range. Grey numbers follow your level (default): 15 below it to 2 above it. Type a level to keep it, empty the box to follow your level again." },
    { key = "farmElites", label = "Elites",
        tip = "Also the elites of the open world, at their own kills per hour: 25 until your farm log holds 30 minutes of your elite kills, then your pace. One that stands nowhere in numbers, as Un'Goro's devilsaurs, has a row of its own, a Route: its spawn points in the zone and at most the kills they give back. Rare mobs and bosses never show (default off)." },
    -- FRV-303: dungeon mobs with their value per kill and no rate; FRV-704: your own runs, with one
    { key = "farmDungeons", label = "Dungeons",
        tip = "Also the dungeons you ran alone twice or more, with the gold of an ordinary run and your runs per hour, and the mobs of dungeons (never rare mobs or bosses), with the dungeon as their zone and their value per kill, but no Gold/h: how fast you kill there is yours to judge. Sorted by Gold/h the mobs come last (default off)." },
    -- FRV-525, FRV-538: herb nodes and ore veins from your own gathers
    { key = "farmNodes", label = "Nodes",
        tip = "Also the herb nodes you gathered and the ore veins you mined 20 or more times in one zone, while your skill reaches them. Per kill is the value of one node, Kills/h your nodes per hour in that zone (default on)." },
    -- FRV-599: the session the market's depth is set against (trade/Farm.lua)
    { key = "farmSession", label = "Session", box = 1, suffix = "hours",
        tip = "How long you farm in one place at a time, 1 to 8 hours. What a session brings of an item sells at the Auction House price for at most a quarter of a day's buyers, the rest counts at the vendor's: a longer session lowers Gold/h where the market is small (default 2)." },
    -- FRV-701: what of the rows is shown, at once; both in the filter row
    { key = "farmZone", label = "Zone", choices = function() return FM.FarmZoneChoices() end, width = 150,
        tip = "Only what is in this zone or dungeon (default: all zones)." },
    { key = "farmByZone", label = "By zone",
        tip = "One line per zone: its best area, what that brings an hour, and under Spots how many of the zone's spots come within 80% of it. Sorted by the gold per hour of the zone's second-best spot, so a zone where you can move on when somebody else is there comes first (default off)." },
    -- FRV-702: the rows whose pace is measured at their very place, at once too
    { key = "farmMeasured", label = "Only what I measured",
        tip = "Only the areas where you have killed for 30 minutes or more, with your own kills per hour there, the herb nodes and ore veins with your gathers per hour, and your dungeon runs (default off)." },
    -- Level up (FRV-1322): which ways to learn count, and what the character's level allows (trade/Leveling.lua)
    { key = "levelFrom", note = true, tabs = { levelup = true }, label = "Recipes from" },
    { key = "levelVendor", under = "levelFrom", label = "Vendor recipes",
        tip = "Recipes you do not know may be bought from a vendor (default on). A recipe with several ways to learn it stays while one of them is ticked, at that one's price. What you know always counts." },
    { key = "levelTrainer", under = "levelFrom", label = "Trainer recipes",
        tip = "Recipes you do not know may be learned from a trainer, also one you have not opened yet (default on). With all three unticked, the route uses only what you know." },
    { key = "levelAH", under = "levelFrom", label = "AH recipes",
        tip = "Recipes you do not know may come from a pattern on the AH, at its latest price (default on)." },
    { key = "levelCraftOver", label = "Craft over character level",
        tip = "Also products that need a higher level to use than the character has (default on). Unticked: only what it could use itself. A product without a level always stays." },
    { key = "levelLearnOver", label = "Learn over character level",
        tip = "Also recipes and ranks that need a higher level than the character has: the route goes on to Target skill. Unticked (default): only what its level can learn, and the route ends at the skill its level can train to (in most professions 150 until level 20, 225 until level 35)." },
    { key = "levelVendorOnly", label = "Sell products to vendors only", setting = "levelUpVendorOnly", input = true,
        tabs = { levelup = true }, tip = "Counts every product at what a vendor pays, none on the AH (default off)." },
    -- its boxes (FRV-1339, ui/LevelTicks.lua): a button, no filter
    { key = "levelReset", label = "Recipes you ticked", button = "Reset choices", tabs = { levelup = true },
        Run = function() FM.LevelUpResetChoices() end, On = function() return FM.LevelUpHasChoices ~= nil and FM.LevelUpHasChoices() end,
        tip = "Ticks the best recipe of every span again, for this profession." },
}

-- Zone's choices (FRV-701): all, then the zones and dungeons of Farm's rows by name; the one chosen stays in the list
-- while no row has it (its rows went with a filter, or the first pass still runs)
function FM.FarmZoneChoices()
    local chosen = FM.TableFilters("farm").farmZone
    local names, seen = {}, {}
    local function Add(name)
        if type(name) == "string" and name ~= "" and name ~= "?" and not seen[name] then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    for _, row in ipairs(FM.farm and FM.farm.rows or {}) do Add(row.zone) end
    Add(chosen)
    table.sort(names)
    local out = { { value = "", text = "All zones" } }
    for _, name in ipairs(names) do out[#out + 1] = { value = name, text = name } end
    return out
end

local OPTION_BY_KEY = {}
for _, opt in ipairs(OPTIONS) do OPTION_BY_KEY[opt.key] = opt end

-- The filter row (FRV-326): a tab's main filters sit in the marketplace's filter row right of Rarities, in this order,
-- and not in its dialog: Craft's Profitable and Skill up, Learn's Profitable, Flip's three exclusions (Flip has
-- no dialog since then; FRV-327 brought Exclude vendor flips and Exclude AH flips with the Vendor tab's rows). The same
-- keys, values, defaults and storage as in the dialog (the tab's set, FM.TableFilters); a change applies at once. Farm's
-- Zone, By zone (FRV-701) and Only what I measured (FRV-702) sit right of its Filters button, whose dialog keeps what
-- its pass reads.
-- Picks keeps all of its filters in the dialog: its row is full
FM.FILTER_ROW = {
    latest = { "profitable", "skillUp" },
    learn = { "learnProfitable" },
    flips = { "noDip", "noVendor", "noFlip" },
    farm = { "farmZone", "farmByZone", "farmMeasured" },
}
-- A row option's tooltip where the dialog's words fit another tab (Picks): Flip's own
local ROW_TIP = {
    flips = {
        noDip = "Hides the Dip rows: flips that buy in a dip and list only once the price is back. A Buy-out lists now and stays (default on).",
        noVendor = "Hides the Vendor flip rows: items a vendor sells, bought from it and listed on the AH (default off).",
        noFlip = "Hides the AH flips: Underpriced, Buy-out and Dip, bought on the AH and listed again (default off).",
    },
}
local ROW_GAP = 12        -- between the row's controls
local ROW_DROPDOWN_W = 96 -- Skill up's dropdown in the row
local rowWidgets          -- key -> { label, check } or { label, dropdown }, made once with the table
local rowTab              -- the tab the row's controls show

local function RowKeys(tabId)
    local out = {}
    for _, key in ipairs(tabId and FM.FILTER_ROW[tabId] or {}) do out[key] = true end
    return out
end

local dialog
local internalHide = false -- a hide by the table (a tab without filters, the table closed), not by you

local function Settings()
    return FM.GetSettings()
end

---------------------------------------------------------------- tooltips on hover or while Shift is held (FRV-155, FRV-186)
-- One rule for every tooltip of the market table, its dialogs and the Auction House pages, in three kinds that every
-- element chooses:
--   * "hover": the rows (their item tooltip too), the column headers, the texts that hold numbers (the Profit tab's
--     header, the summary line, the picks you hid, the age of the data) show their tooltip on hover, as until 1.46
--   * "both": the same, drawn again when Shift is pressed or released: its tooltip has a part for Shift (a listing of the
--     Auction House pages: what a click does and the worn item, FRV-938)
--   * "shift": the buttons and the tabs (since FRV-937), the inputs (the search box, the budget row's boxes, the Amount
--     inputs of the rows, the dialog's boxes), the dropdowns (the Profit tab's character dropdown too, FRV-231) and the
--     checkboxes show theirs only while Shift is held with the mouse over them, so a tooltip never covers what you click
--     next or the box you type in (FRV-155). Shift pressed over such an element shows it at once, Shift released hides
--     it, the mouse leaving hides it as before
-- While an input of the table or of this dialog has the keyboard focus nothing shows, hover or Shift (Shift types
-- capitals there): a row tooltip never opens over the box you are typing in; an input of another window (the chat, the
-- sniper's item box) does not hold them back. Every tooltip of the window is set with FM.TableTip (or FM.TableTipHook
-- where a template has its own OnEnter) and its kind, never with its own OnEnter script, so none can forget the rule.
-- With the setting off (tableShiftTips, the settings panel; on for a new install since FRV-937) all of them show on plain
-- hover. Not under the rule: the Profit graph's readout (the graph itself), a sticky tooltip (it stays until closed), the item tooltips
-- elsewhere, the sniper window and the settings panel.
local tipOwner, tipShow, tipKind -- the element under the mouse that has a tooltip, what shows it, and its kind
local tipChoice -- the kind it was given: a function chooses again (FM.TableTipAgain)
local TIP_KINDS = { hover = true, shift = true, both = true }

-- Tooltips on plain hover: the setting is off
local function TipsOnHover()
    return FM.GetSettings().tableShiftTips == false
end
FM.TableTipsOnHover = TipsOnHover

-- You are typing in an input of the market table or of its dialog: the frame with the keyboard focus is inside one of
-- them (the budget row's boxes sit a few frames deep), or inside a page of the Auction House window (Buying, FRV-806: a
-- frame without a name, a view of the table)
local TIP_WINDOWS = { ForeverMarketTable = true, [NAME] = true }
local function ViewFrame(frame)
    for _, v in ipairs(FM.TableUI and FM.TableUI.views or {}) do
        if v.frame == frame then return true end
    end
    return false
end
local function TypingHere()
    local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    for _ = 1, 12 do
        -- the focused frame and its parents may be another window's: what they answer can be secret (review round 2:
        -- IsForbidden, GetName and GetParent are flagged SecretReturnsForAspect), and then it is not ours
        if FM.IsSecret(focus) or type(focus) ~= "table" then return false end
        local forbidden = focus.IsForbidden and focus:IsForbidden()
        if FM.IsSecret(forbidden) or forbidden then return false end
        local name = focus.GetName and focus:GetName()
        if FM.IsSecret(name) then return false end
        if name and TIP_WINDOWS[name] or ViewFrame(focus) then return true end
        focus = focus.GetParent and focus:GetParent()
    end
    return false
end

-- Whether a tooltip of this kind may show now
local function TipWanted(kind)
    if TipsOnHover() then return true end
    if TypingHere() then return false end
    if kind ~= "shift" then return true end
    return IsShiftKeyDown and IsShiftKeyDown() and true or false -- guide: tip.shift
end
FM.TableTipWanted = TipWanted -- a row's Shift redraw asks it too (ui/table/Tooltips.lua, FRV-553)

local function TipEnter(self, show, kind)
    tipChoice = kind
    -- a kind chosen when the mouse enters (FRV-268: the Picks input is "hover" while the count is dynamic)
    if type(kind) == "function" then kind = kind(self) == "hover" and "hover" or "shift" end
    tipOwner, tipShow, tipKind = self, show, kind
    if TipWanted(kind) then show(self) end
end

local function TipLeave(self)
    if tipOwner == self then tipOwner, tipShow, tipKind = nil, nil, nil end
    GameTooltip:Hide()
end

-- The kind is part of every call, so a new element has to choose (FRV-186); a function chooses it when the mouse enters
-- and returns one of the two (FRV-268)
local function CheckKind(kind)
    if not TIP_KINDS[kind] and type(kind) ~= "function" then
        error("FM.TableTip: the kind must be \"hover\", \"both\", \"shift\" or a function, not " .. tostring(kind), 3)
    end
end

-- frame's tooltip: show(frame) builds it (SetOwner, its lines, Show); kind "hover" (shows on hover), "both" (so,
-- and again as Shift changes), "shift" (only while Shift is held) or a function(frame) returning one of them as the mouse enters
function FM.TableTip(frame, show, kind)
    CheckKind(kind)
    frame:SetScript("OnEnter", function(self) TipEnter(self, show, kind) end)
    frame:SetScript("OnLeave", TipLeave)
end

-- The same on a frame whose template has scripts of its own (the search box, a dropdown, the refresh button)
function FM.TableTipHook(frame, show, kind)
    CheckKind(kind)
    frame:HookScript("OnEnter", function(self) TipEnter(self, show, kind) end)
    frame:HookScript("OnLeave", TipLeave)
end

-- The element means something else now: the tooltip under a resting mouse is made again, or goes (FRV-1232)
function FM.TableTipAgain(frame)
    if tipOwner ~= frame then return end
    TipEnter(frame, tipShow, tipChoice)
    if not TipWanted(tipKind) and GameTooltip:IsOwned(frame) then GameTooltip:Hide() end
end

-- The element stands for something new under a resting mouse (a row the table's list kept, FRV-1219): the tooltip it shows is
-- made again, one it does not show stays away
function FM.TableTipFollow(frame)
    if not frame or tipOwner ~= frame then return end
    local owned, shown = GameTooltip:IsOwned(frame), GameTooltip:IsShown()
    -- a row of the Auction House pages: its tooltip belongs to the window's edge (ui/ah/ItemTip.lua)
    if not FM.IsSecret(owned) and not owned and FM.AHTipOwned then owned = FM.AHTipOwned(frame) end
    if FM.IsSecret(owned) or FM.IsSecret(shown) or not (owned and shown) then return end
    GameTooltip:Hide()
    TipEnter(frame, tipShow, tipChoice)
end

-- Shift pressed or released while the mouse rests on an element of the "shift" kind: its tooltip shows or hides at
-- once. A "hover" element keeps its tooltip (Shift+click on a row or a header must not hide it)
FM.On("MODIFIER_STATE_CHANGED", function(key)
    if key ~= "LSHIFT" and key ~= "RSHIFT" then return end
    local owner, show = tipOwner, tipShow
    if not owner or tipKind == "hover" or tipKind == "shift" and TipsOnHover() then return end
    -- the element went away under the mouse (its window closed): nothing to show
    -- (or lies under the guided tour's cover, FRV-1169)
    if (owner.IsVisible and not owner:IsVisible()) or (owner.IsMouseOver and not owner:IsMouseOver())
        or (FM.TourCovers and FM.TourCovers(owner)) then
        tipOwner, tipShow, tipKind = nil, nil, nil
        return
    end
    if TipWanted(tipKind) then
        if tipKind == "both" then GameTooltip:Hide() end -- the worn item's tooltips go with it
        show(owner)
    elseif tipKind == "shift" and GameTooltip:IsOwned(owner) then
        GameTooltip:Hide()
    end
end)

local function Tip(frame, opt, hook)
    local function Show(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(opt.title or opt.label)
        GameTooltip:AddLine(opt.tip, 1, 1, 1, true)
        if opt.tip2 then GameTooltip:AddLine(opt.tip2, 1, 1, 1, true) end
        if opt.use then GameTooltip:AddLine("Unticked: this threshold is not used, its value is kept.", 1, 1, 1, true) end
        if opt.box or opt.money then GameTooltip:AddLine("Enter or click elsewhere to apply.", 0.6, 0.6, 0.6, true) end
        if opt.craftOnly and dialog and dialog.setName == "picks" and FM.FilterSet("picks").noCraft == true then
            GameTooltip:AddLine("Off while Exclude crafting is checked: the plan crafts nothing.", 1, 0.82, 0, true)
        end
        if opt.offBy and dialog and FM.FilterSet(dialog.setName)[opt.offBy] == true then
            GameTooltip:AddLine(opt.offText, 1, 0.82, 0, true)
        end
        GameTooltip:Show()
    end
    -- the dialog holds only inputs, checkboxes and a dropdown; a dropdown has scripts of its own: hooked
    if hook then
        FM.TableTipHook(frame, Show, "shift")
    else
        FM.TableTip(frame, Show, "shift")
    end
end

-- A change of one value: into the set the dialog shows, then the table follows (a plan or pass with its next one)
local function Apply(key, value)
    if not dialog or not dialog.setName then return end
    local set = FM.FilterSet(dialog.setName)
    if set[key] == value then return end
    set[key] = value
    FM.TableFiltersChanged(dialog.setName)
end

-- A row's own checkbox (opt.use, FRV-587): the setting behind it, the next plan has it as any filter
local function ApplyUse(key, on)
    local settings = Settings()
    if not (dialog and dialog.setName) or settings[key] == on then return end
    settings[key] = on
    FM.TableFiltersChanged(dialog.setName)
end

-- A checkbox that is a setting (opt.setting). Keep edits decides what the next new plan does, so the table is drawn
-- again and nothing is planned; one the tab computes with (opt.input) changes it like a filter, and is saved only while on
local function ApplySetting(opt, on)
    if opt.input then
        Settings()[opt.setting] = on or nil
        if FM.RefreshSettingsPanel then FM.RefreshSettingsPanel() end -- the same choice on an open settings page (FRV-1341)
        FM.TableFiltersChanged(dialog.setName)
        return
    end
    Settings()[opt.setting] = on
    FM.RefreshTable()
end

-- A value in copper into the gold, silver and copper boxes of a row
local function ShowMoney(row, value)
    row.boxes[1]:SetText(tostring(math_floor(value / 10000)))
    row.boxes[2]:SetText(tostring(math_floor(value / 100) % 100))
    row.boxes[3]:SetText(tostring(value % 100))
end

-- A box for a whole number of so many digits; Enter takes the focus away (the settings panel's inputs use it too)
local function NumberBox(parent, digits)
    local b = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    b:SetSize(BOX_W[digits] or 28, 22)
    b:SetAutoFocus(false)
    b:SetNumeric(true)
    b:SetMaxLetters(digits)
    b:SetJustifyH("CENTER")
    b:SetScript("OnEnterPressed", function(self) self:ClearFocus() end) -- guide: box.enter
    return b
end
FM.NumberBox = NumberBox

-- An input on one of our pages in the Auction House window (FRV-963: Units took no key while the game's stack split window
-- was open). That window (StackSplitFrame, strata HIGH) reads digits, Backspace and Delete and passes no key on, and the
-- client can hand a key to the higher strata before the box with the cursor
--   * the box you type in stands above it until the cursor leaves, as Blizzard lifts its chat box (ChatFrameUtil.ActivateChat).
--     Nothing of the split window is touched: hiding it from here would write to its bag button and run key bindings
--   * a stack split after that takes the cursor out of the box: the keys are the split window's then, and the box shows it
--   * a locked box takes no cursor
local TYPING_STRATA = "DIALOG"
local UNDER_TYPING = { BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true }
local typing -- the input with the cursor
local splitHooked = false

local function HookSplit()
    local split = StackSplitFrame
    if splitHooked or not (split and split.OpenStackSplitFrame and hooksecurefunc) then return end
    splitHooked = true
    hooksecurefunc(split, "OpenStackSplitFrame", function(self)
        local shown = self:IsShown()
        if typing and not FM.IsSecret(shown) and shown then typing:ClearFocus() end
    end)
end

function FM.AHInput(box)
    local usual -- its strata without the cursor, while it has it
    box:HookScript("OnEditFocusGained", function(self)
        if not self:IsEnabled() then return self:ClearFocus() end
        HookSplit()
        typing = self
        local strata = self:GetFrameStrata()
        if FM.IsSecret(strata) or not UNDER_TYPING[strata] then return end
        usual = strata
        self:SetFrameStrata(TYPING_STRATA)
    end)
    box:HookScript("OnEditFocusLost", function(self)
        if typing == self then typing = nil end
        if usual then self:SetFrameStrata(usual) end
        usual = nil
    end)
end

-- The two boxes of a from / to row (Farm's Mob level, FRV-298): a value set shows white, 0 shows what it follows grey
-- (opt.auto: your level's range); a box you type in keeps its text
local function ShowPair(row)
    if not (dialog and dialog.setName) then return end
    local set = FM.FilterSet(dialog.setName)
    local auto = { row.opt.auto() }
    for i, b in ipairs(row.pair) do
        if not b:HasFocus() then
            local value = tonumber(set[b.key]) or 0
            if value > 0 then
                b:SetText(tostring(value))
                b:SetTextColor(1, 1, 1)
            else
                b:SetText(tostring(auto[i] or ""))
                b:SetTextColor(0.6, 0.6, 0.6)
            end
        end
    end
end

-- A row's own checkbox before its label (opt.use, FRV-587); a click on the label toggles it too
local function UseCheck(w, row)
    local opt = row.opt
    local c = CreateFrame("CheckButton", nil, w, "UICheckButtonTemplate")
    c:SetSize(USE_W, USE_W)
    c:SetPoint("RIGHT", row.label, "LEFT", -2, 0)
    c:SetScript("OnClick", function(self) ApplyUse(opt.use, self:GetChecked() and true or false) end)
    Tip(c, setmetatable({ box = false, money = false }, { __index = opt })) -- no value to type in here
    row.use = c
end

local function CreateRow(w, opt)
    local row = { opt = opt }
    if opt.button then
        -- a button behind its label (Level up's Reset choices, FRV-1339), greyed while opt.On says there is nothing to do
        row.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.label:SetText(opt.label)
        row.button = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
        row.button:SetText(opt.button)
        row.button:SetSize(BUTTON_W, 20)
        row.button:SetPoint("LEFT", row.label, "RIGHT", 10, 0)
        row.button:SetScript("OnClick", function()
            opt.Run()
            row.button:SetEnabled(opt.On())
        end)
        Tip(row.button, setmetatable({ title = opt.button }, { __index = opt }))
        row.width = 10 + BUTTON_W + 4
    elseif opt.note then
        row.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.label:SetText(opt.label)
        row.width = 4
    elseif opt.money then
        row.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.label:SetText(opt.label)
        row.boxes = {}
        local prev
        for i = 1, 3 do
            local b = NumberBox(w, i == 1 and 3 or 2)
            b:SetPoint("LEFT", prev and prev.coin or row.label, "RIGHT", 10, 0)
            b.coin = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            b.coin:SetPoint("LEFT", b, "RIGHT", 2, 0)
            b.coin:SetText(COIN[i])
            Tip(b, opt)
            row.boxes[i] = b
            prev = b
        end
        -- the three boxes are one value, at least 1c: re-split after every edit (Esc: the saved value again)
        local function Save()
            if row.restore then
                row.restore = nil
                ShowMoney(row, FM.FilterSet(dialog.setName)[opt.key])
                return
            end
            local g = tonumber(row.boxes[1]:GetText() or "") or 0
            local s = tonumber(row.boxes[2]:GetText() or "") or 0
            local c = tonumber(row.boxes[3]:GetText() or "") or 0
            local value = FM.FilterClamp(opt.key, g * 10000 + s * 100 + c)
            ShowMoney(row, value)
            Apply(opt.key, value)
        end
        for _, b in ipairs(row.boxes) do
            b:HookScript("OnEditFocusLost", Save)
            b:SetScript("OnEscapePressed", function(self)
                row.restore = true
                self:ClearFocus()
            end)
        end
        -- the boxes, the gaps and the g / s / c after each box (FRV-260: without the labels the "c" stuck out of the
        -- frame), and a margin; measured at layout, when the labels have their font
        row.Width = function()
            local width = 0
            for i, b in ipairs(row.boxes) do
                local coin = b.coin:GetStringWidth()
                if type(coin) ~= "number" or coin <= 0 then coin = 8 end
                width = width + 10 + (BOX_W[i == 1 and 3 or 2]) + 2 + coin
            end
            return width + 10
        end
    elseif opt.choices then
        -- a dropdown of values (Skill up, FRV-291): Blizzard's WowStyle1DropdownTemplate, a radio per value
        row.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.label:SetText(opt.label)
        local dd = CreateFrame("DropdownButton", nil, w, "WowStyle1DropdownTemplate")
        dd:SetWidth(DROPDOWN_W)
        dd:SetPoint("LEFT", row.label, "RIGHT", 10, 0)
        if dd.SetupMenu then
            dd:SetupMenu(function(_, root)
                local function IsSelected(value) return dialog and dialog.setName and FM.FilterSet(dialog.setName)[opt.key] == value end
                local function SetSelected(value) Apply(opt.key, value) end
                for _, c in ipairs(opt.choices()) do root:CreateRadio(c.text, IsSelected, SetSelected, c.value) end
            end)
            dd:SetSelectionText(function()
                local value = dialog and dialog.setName and FM.FilterSet(dialog.setName)[opt.key]
                for _, c in ipairs(opt.choices()) do
                    if c.value == value then return c.text end
                end
                return tostring(value)
            end)
        end
        Tip(dd, opt, true)
        -- greyed out by Exclude crafting, its tooltip still says why
        if dd.SetMotionScriptsWhileDisabled then dd:SetMotionScriptsWhileDisabled(true) end
        row.dropdown = dd
        row.width = 10 + DROPDOWN_W + 4
    elseif opt.to then
        -- from and to on one row (Farm's Mob level, FRV-298). A box left without typing in it changes nothing, so a
        -- grey level that follows yours keeps following it; an emptied box follows it again (0); Esc: as before
        row.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.label:SetText(opt.label)
        row.joiner = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.joiner:SetText("to")
        row.pair = {}
        for i, key in ipairs({ opt.key, opt.to }) do
            local b = NumberBox(w, opt.box)
            if i == 1 then
                b:SetPoint("LEFT", row.label, "RIGHT", 10, 0)
                row.joiner:SetPoint("LEFT", b, "RIGHT", 6, 0)
            else
                b:SetPoint("LEFT", row.joiner, "RIGHT", 6, 0)
            end
            b.key = key
            Tip(b, opt)
            b:HookScript("OnEditFocusGained", function(self)
                self.typed = false
                self:SetTextColor(1, 1, 1)
            end)
            b:HookScript("OnTextChanged", function(self, userInput)
                if userInput then self.typed = true end
            end)
            b:HookScript("OnEditFocusLost", function(self)
                if self.typed then
                    self.typed = false
                    Apply(key, FM.FilterClamp(key, self:GetText()))
                end
                ShowPair(row)
            end)
            b:SetScript("OnEscapePressed", function(self)
                self.typed = false
                self:ClearFocus()
            end)
            row.pair[i] = b
        end
        -- the two boxes, "to" between them and a margin; measured at layout, when the label has its font
        row.Width = function()
            local joiner = row.joiner:GetStringWidth()
            if type(joiner) ~= "number" or joiner <= 0 then joiner = 12 end
            return 10 + 2 * (BOX_W[opt.box] or 28) + 12 + joiner + 4
        end
    elseif opt.box then
        row.label = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.label:SetText(opt.label)
        row.box = NumberBox(w, opt.box)
        row.box:SetPoint("LEFT", row.label, "RIGHT", 10, 0)
        Tip(row.box, opt)
        -- a text after the box (the shares' "%", FRV-389)
        if opt.suffix then
            row.suffix = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            row.suffix:SetPoint("LEFT", row.box, "RIGHT", 4, 0)
            row.suffix:SetText(opt.suffix)
        end
        row.box:HookScript("OnEditFocusLost", function(self)
            local value = FM.FilterClamp(opt.key, self:GetText())
            self:SetText(tostring(value))
            Apply(opt.key, value)
        end)
        -- Esc in the box: back to the saved value, the dialog stays open
        row.box:SetScript("OnEscapePressed", function(self)
            self:SetText(tostring(FM.FilterSet(dialog.setName)[opt.key]))
            self:ClearFocus()
        end)
        row.width = 10 + (BOX_W[opt.box] or 28) + 4
        -- the suffix after it, measured at layout when it has its font
        if row.suffix then
            row.Width = function()
                local suffix = row.suffix:GetStringWidth()
                if type(suffix) ~= "number" or suffix <= 0 then suffix = #opt.suffix * 8 end
                return 10 + (BOX_W[opt.box] or 28) + 4 + suffix + 4
            end
        end
    else
        row.check = FM.TextCheck(w, opt.label)
        row.label = row.check.label
        row.check:SetScript("OnClick", function(self)
            local on = self:GetChecked() and true or false
            if opt.setting then ApplySetting(opt, on) else Apply(opt.key, on) end
        end)
        Tip(row.check, opt)
        -- greyed out by Exclude crafting (FRV-209) or by the option it names (offBy), its tooltip still says why
        if (opt.craftOnly or opt.offBy) and row.check.SetMotionScriptsWhileDisabled then row.check:SetMotionScriptsWhileDisabled(true) end
        row.width = 2 + 22
    end
    if opt.use then UseCheck(w, row) end
    return row
end

local function SetRowShown(row, shown)
    row.label:SetShown(shown)
    if row.check then row.check:SetShown(shown) end
    if row.use then row.use:SetShown(shown) end
    if row.box then row.box:SetShown(shown) end
    if row.button then row.button:SetShown(shown) end
    if row.suffix then row.suffix:SetShown(shown) end
    if row.dropdown then row.dropdown:SetShown(shown) end
    for _, b in ipairs(row.boxes or {}) do
        b:SetShown(shown)
        b.coin:SetShown(shown)
    end
    if row.joiner then row.joiner:SetShown(shown) end
    for _, b in ipairs(row.pair or {}) do b:SetShown(shown) end
end

-- A row greyed out or not; used: its own checkbox (opt.use) is ticked, else only the value's box is grey
local function SetRowEnabled(row, on, used)
    local v = on and 1 or 0.5
    if row.use then row.use:SetEnabled(on) end
    if row.check then
        row.check:SetEnabled(on) -- FM.TextCheck greys its text with it
    else
        row.label:SetTextColor(v, v, v)
    end
    if row.button then row.button:SetEnabled(on) end
    if row.suffix then row.suffix:SetTextColor(v, v, v) end
    if row.use then on = on and used end
    if row.box then
        row.box:SetEnabled(on)
        if row.use then row.box:SetAlpha(on and 1 or 0.5) end -- an input box has no disabled look of its own
    end
    if row.dropdown then
        row.dropdown:SetEnabled(on)
        row.dropdown:SetAlpha(on and 1 or 0.5)
    end
    for _, b in ipairs(row.boxes or {}) do
        b:SetEnabled(on)
        if row.use then b:SetAlpha(on and 1 or 0.5) end
        b.coin:SetAlpha(on and 1 or 0.5)
    end
    for _, b in ipairs(row.pair or {}) do b:SetEnabled(on) end
end

-- Remembered where you closed it: the screen position of its top left corner
local function SavePosition(w)
    local left, _, top = FM.WindowEdges(w)
    if not left then return end
    Settings().tableFiltersPos = { left, top }
end

-- At the remembered place; the first time right of the table, or left of it when the screen ends there
local function Place(w)
    local pos = Settings().tableFiltersPos
    if type(pos) == "table" and type(pos[1]) == "number" and type(pos[2]) == "number" then
        FM.WindowPlace(w, "TOPLEFT", "BOTTOMLEFT", pos[1], pos[2])
        return
    end
    local t = _G.ForeverMarketTable
    local left, right, top
    if t then left, right, top = FM.WindowEdges(t) end
    if not left then
        FM.WindowPlace(w, "CENTER", "CENTER", 0, 0)
        return
    end
    local x, width = right + 8, w:GetWidth() * FM.WindowScale("market")
    if x + width > UIParent:GetWidth() then x = math_max(0, left - 8 - width) end
    FM.WindowPlace(w, "TOPLEFT", "BOTTOMLEFT", x, top)
end

local function Create()
    local w = CreateFrame("Frame", NAME, UIParent, "TooltipBackdropTemplate")
    if FM.OpaqueBack then FM.OpaqueBack(w) end
    -- a new frame is shown: hidden before its OnHide exists, which would take this for you closing it
    w:Hide()
    dialog = w
    -- above the market table, like its sticky windows and the price graph: it follows the Marketplace window's
    -- layer (FM.LayerRegister at the end, ui/Layers.lua, FRV-219; always DIALOG until 1.59)
    w:SetMovable(true)
    w:EnableMouse(true)
    w:SetClampedToScreen(true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
    w:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition(self)
    end)
    w:SetScript("OnHide", function(self)
        -- out of sight with the whole UI (Alt+Z): still open
        if self:IsShown() then return end
        SavePosition(self)
        if not internalHide and FM.FiltersDialogClosed then FM.FiltersDialogClosed() end
    end)
    local close = CreateFrame("Button", nil, w, "UIPanelCloseButtonNoScripts")
    close:SetPoint("TOPRIGHT", w, "TOPRIGHT", -3, -3)
    close:SetScript("OnClick", function() w:Hide() end)
    -- Restore defaults (FRV-385): on the title line left of the X, red like the settings page's Defaults, as wide as its
    -- text in the small font; no confirmation: it is only this dialog's
    local restore = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    restore:SetNormalFontObject("GameFontNormalSmall")
    restore:SetHighlightFontObject("GameFontHighlightSmall")
    restore:SetText("Restore defaults")
    local textW = restore:GetTextWidth()
    w.restoreW = math_floor((type(textW) == "number" and textW > 0 and textW or 84) + 20.5)
    restore:SetSize(w.restoreW, 20)
    restore:SetPoint("RIGHT", close, "LEFT", -RESTORE_GAP, 0)
    restore:SetScript("OnClick", function()
        -- a box still being typed in gives its text up first, as a click elsewhere does
        local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
        if focus and TypingHere() and focus.ClearFocus then focus:ClearFocus() end
        FM.FiltersRestoreDefaults(w.tabId)
    end)
    FM.TableTip(restore, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Restore defaults")
        GameTooltip:AddLine(w.tabId == "levelup" and RESTORE_TIP_LEVEL or RESTORE_TIP, 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift") -- a button (FRV-937)
    w.restore = restore
    w.title = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    w.title:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, -11)
    -- whose filters these are, whatever the Settings scope (FRV-674)
    w.note = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    w.note:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", PAD, 9)
    w.note:SetText(FM.FILTERS_OWN)
    w.rows = {}
    for i, opt in ipairs(OPTIONS) do w.rows[i] = CreateRow(w, opt) end
    tinsert(UISpecialFrames, NAME) -- guide: window.esc
    if FM.LayerRegister then FM.LayerRegister(w, "market", false, Place) end
    return w
end

-- Whether a tab's dialog holds an option's row: the tab has the option (FM.FILTER_TABS) and it is not in the tab's
-- filter row (FRV-326); a note goes with its parent, one without stands on its tabs. The one rule for what the dialog holds: Layout and whatever acts on
-- its rows (FRV-385's Restore defaults resets only these)
function FM.FilterRowPresent(tabId, key)
    local opt = OPTION_BY_KEY[key]
    if opt and opt.note and opt.parent then return FM.FilterRowPresent(tabId, opt.parent) end
    local tabs = tabId and (opt and opt.tabs or FM.FILTER_TABS[key])
    if not (tabs and tabs[tabId]) then return false end
    if RowKeys(tabId)[key] then return false end
    return true
end

-- Restore defaults (FRV-385): every filter of a tab's set that its dialog holds (FM.FilterRowPresent) or its filter row
-- shows (FM.FILTER_ROW: Craft's Profitable and Skill up) back to its default (FM.FILTER_DEFAULTS, core/TabFilters.lua), and
-- the checkboxes of its rows that are settings (opt.use: the thresholds of "Exclude already listed items", FRV-587;
-- FM.DEFAULTS) or are one (opt.setting: Keep edits, FRV-621). The other tabs' sets, the other settings and the Settings
-- scope stay. One change: FM.TableFiltersChanged once, not at all when every value was its default already; Keep edits
-- alone only draws again. Returns how many values changed
function FM.FiltersRestoreDefaults(tabId)
    if not tabId then return 0 end
    local set, setName = FM.TableFilters(tabId)
    local inRow, changed = RowKeys(tabId), 0
    for key, tabs in pairs(FM.FILTER_TABS) do
        local default = FM.FILTER_DEFAULTS[key]
        if tabs[tabId] and default ~= nil and (inRow[key] or FM.FilterRowPresent(tabId, key)) and set[key] ~= default then
            set[key] = default
            changed = changed + 1
        end
    end
    local settings = Settings()
    for _, opt in ipairs(OPTIONS) do
        if opt.use and FM.FilterRowPresent(tabId, opt.key) and settings[opt.use] ~= FM.DEFAULTS[opt.use] then
            settings[opt.use] = FM.DEFAULTS[opt.use]
            changed = changed + 1
        end
    end
    local redraw = 0
    for _, opt in ipairs(OPTIONS) do
        if opt.setting and FM.FilterRowPresent(tabId, opt.key) and settings[opt.setting] ~= FM.DEFAULTS[opt.setting] then
            settings[opt.setting] = FM.DEFAULTS[opt.setting]
            if opt.input then changed = changed + 1 else redraw = redraw + 1 end
        end
    end
    if changed > 0 then FM.TableFiltersChanged(setName) elseif redraw > 0 then FM.RefreshTable() end
    return changed + redraw
end

-- The rows of a tab's set: its options, a child whose parent (or under) the tab lacks at the top (as Learn's level and
-- skill options, Craft's Skill up). More than COLUMN_ROWS rows (FRV-456) stand in two columns, so the dialog grows wider
-- instead of taller: split between whole groups (an option at the left edge and the rows indented under it, never a
-- parent apart from its children), read down the left column and then the right one, at the split whose taller column
-- is shortest (on a tie the one with the shorter left column). In two columns the options marked bottom are each column's
-- last rows and both columns end on the same row, with free rows above them in the shorter one: Keep edits (left) beside
-- Gold of all characters (right, FRV-621)
local function Layout(w, tabId, setName)
    w.tabId, w.setName = tabId, setName
    w.title:SetText(TAB_NAME[tabId] .. " filters")
    local shown, depth, list, last = {}, {}, {}, nil
    for _, row in ipairs(w.rows) do
        local opt = row.opt
        local on = FM.FilterRowPresent(tabId, opt.key)
        SetRowShown(row, on)
        row.on = on
        row.parent = nil
        if on then
            shown[opt.key] = true
            local parent = opt.parent and shown[opt.parent] and opt.parent or nil
            row.parent = parent
            -- indented under it: its parent, or the option it sits under without being greyed out by it (FRV-291)
            local above = parent or (opt.under and shown[opt.under] and opt.under) or nil
            depth[opt.key] = above and depth[above] + 1 or 0
            row.label:SetText(opt.label)
            if row.check then row.check.Fit() end
            if row.use then -- a click on the label toggles its checkbox, as wide as the label is in its font
                local labelW = row.label:GetStringWidth()
                if type(labelW) ~= "number" or labelW <= 0 then labelW = #opt.label * 7 end
                row.use:SetHitRectInsets(0, -math_floor(labelW + 3), 0, 0)
            end
            -- the left column's bottom row is kept out of the split
            if opt.left then last = row else list[#list + 1] = row end
        end
    end
    -- the first row of the right column (past the last row: one column)
    local split = #list + 1
    if #list > COLUMN_ROWS then
        local best
        for i = 2, #list do
            if depth[list[i].opt.key] == 0 then
                local tall = math_max(i - 1, #list - i + 1)
                if not best or tall < best then split, best = i, tall end
            end
        end
    end
    -- the left column's bottom row after its other rows; the right column's bottom rows move down to end with it
    local tall, down = 0, 0
    if last then
        table.insert(list, split, last)
        split = split + 1
        if split <= #list then
            tall = math_max(split - 1, #list - split + 1)
            down = tall - (#list - split + 1)
        end
    end
    local width, x0, y, rows = w.title:GetStringWidth() + 40, 0, TOP, 0
    local moved = false
    for i, row in ipairs(list) do
        if i == split then
            -- the right column starts past the widest row of the left one
            x0, y = width - PAD + COLUMN_GAP, TOP
        end
        if tall > 0 and row == last then y = TOP + (tall - 1) * ROW_H end
        if i >= split and row.opt.bottom and not moved then
            moved = true
            y = y + down * ROW_H
        end
        local x = x0 + PAD + depth[row.opt.key] * INDENT + (row.use and USE_W + 2 or 0)
        row.label:ClearAllPoints()
        row.label:SetPoint("LEFT", w, "TOPLEFT", x, -(y + ROW_H / 2))
        width = math_max(width, x + row.label:GetStringWidth() + (row.Width and row.Width() or row.width) + PAD)
        y = y + ROW_H
        rows = math_max(rows, (y - TOP) / ROW_H)
    end
    -- at least the title, Restore defaults and the X side by side on the title line (FRV-385)
    width = math_max(width, PAD + w.title:GetStringWidth() + 8 + (w.restoreW or 0) + RESTORE_GAP + CLOSE_W + 3)
    width = math_max(width, PAD + w.note:GetStringWidth() + PAD)
    w:SetSize(math_floor(width + 0.5), TOP + rows * ROW_H + NOTE_H + PAD - 4)
    -- both have their room above: they never reach past it (FRV-793)
    FM.FitText(w.title, w.title:GetText(), width - PAD - (w.restoreW or 0) - RESTORE_GAP - CLOSE_W - 3)
    FM.FitText(w.note, w.note:GetText(), width - 2 * PAD)
end

-- The values of the set shown, children greyed out while a parent is unchecked (and in Picks' set the options for
-- crafting while Exclude crafting is checked); a box you type in keeps its text
local function Refresh(w)
    local set, settings = FM.FilterSet(w.setName), Settings()
    local enabled = {}
    -- Picks' set with Exclude crafting checked: the options for crafting are off (FRV-209)
    local craftOff = w.setName == "picks" and set.noCraft == true
    for _, row in ipairs(w.rows) do
        local key = row.opt.key
        local on = (not row.parent or (enabled[row.parent] and set[row.parent] == true)) and not (craftOff and row.opt.craftOnly)
            and not (row.opt.offBy and set[row.opt.offBy] == true)
        if row.button then on = on and row.on and row.opt.On() and true or false end
        enabled[key] = on
        if row.check then
            local value = set[key]
            if row.opt.setting then value = settings[row.opt.setting] end
            row.check:SetChecked(value == true or value == nil and row.opt.setting ~= nil and not row.opt.input)
        elseif row.box then
            if not row.box:HasFocus() then row.box:SetText(tostring(set[key])) end
        elseif row.boxes then
            local typing = row.boxes[1]:HasFocus() or row.boxes[2]:HasFocus() or row.boxes[3]:HasFocus()
            if not typing then ShowMoney(row, set[key]) end
        elseif row.pair then
            if row.on then ShowPair(row) end -- only on its own tab
        elseif row.dropdown and row.dropdown.GenerateMenu and row.dropdown:IsShown() then
            row.dropdown:GenerateMenu() -- the selection text of the set shown
        end
        local used = row.use and settings[row.opt.use] == true
        if row.use then row.use:SetChecked(used) end
        SetRowEnabled(row, on, used)
    end
end

-- ui/table/Render.lua on every render: tabId = the tab shown when it has filters (Picks, Craft, Flip, Learn, Level up, Farm), else
-- nil. The dialog is shown while the table wants it (FM.FiltersWanted: its button was clicked, not closed since) on such a
-- tab
function FM.FiltersDialogSync(tabId)
    local wanted = tabId and FM.FiltersWanted and FM.FiltersWanted()
    if not wanted then
        if dialog and dialog:IsShown() then
            internalHide = true
            dialog:Hide()
            internalHide = false
        end
        return
    end
    local w = dialog or Create()
    local _, setName = FM.TableFilters(tabId)
    local opening = not w:IsShown()
    -- laid out again on every render: the tab may have changed
    Layout(w, tabId, setName)
    Refresh(w)
    if opening then
        Place(w)
        w:Show()
        if FM.LayerShown then FM.LayerShown(w) else w:Raise() end
    end
end

function FM.FiltersDialogShown()
    return dialog ~= nil and dialog:IsShown()
end

-- Whether a tab has filters for the dialog: an option of FM.FILTER_TABS that is not in its filter row (FRV-326: Flip
-- has none, so no Filters button)
function FM.FiltersInDialog(tabId)
    if not tabId then return false end
    local inRow = RowKeys(tabId)
    for key, tabs in pairs(FM.FILTER_TABS) do
        if tabs[tabId] and not inRow[key] then return true end
    end
    return false
end

-- A row control's value changed: into the set of the tab shown, then the table (and Picks' plan) follow
local function RowApply(key, value)
    if not rowTab then return end
    local set, name = FM.TableFilters(rowTab)
    if set[key] == value then return end
    set[key] = value
    FM.TableFiltersChanged(name)
end

-- A row control's tooltip, while Shift is held like the dialog's: its label and what it does on this tab
local function RowTip(opt)
    return function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(opt.label)
        local own = rowTab and ROW_TIP[rowTab]
        GameTooltip:AddLine(own and own[opt.key] or opt.tip, 1, 1, 1, true)
        GameTooltip:Show()
    end
end

-- The row's controls, made once with the table (ui/table/Frame.lua CreateTable): a checkbox with its text first, or a
-- label and dropdown (Skill up: a radio per color, as in the dialog; Farm's Zone: one per zone)
function FM.FilterRowCreate(f)
    rowWidgets = {}
    for _, keys in pairs(FM.FILTER_ROW) do
        for _, key in ipairs(keys) do
            local opt = OPTION_BY_KEY[key]
            if opt and not rowWidgets[key] then
                if opt.choices then
                    local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
                    label:SetText(opt.label)
                    local dd = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
                    dd:SetWidth(opt.width or ROW_DROPDOWN_W)
                    dd:SetPoint("LEFT", label, "RIGHT", 6, 0)
                    if dd.SetupMenu then
                        dd:SetupMenu(function(_, root)
                            if opt.width and root.SetScrollMode then root:SetScrollMode(400) end -- a long list (Zone)
                            local function IsSelected(value) return rowTab ~= nil and FM.TableFilters(rowTab)[key] == value end
                            local function SetSelected(value) RowApply(key, value) end
                            for _, c in ipairs(opt.choices()) do root:CreateRadio(c.text, IsSelected, SetSelected, c.value) end
                        end)
                        dd:SetSelectionText(function()
                            local value = rowTab and FM.TableFilters(rowTab)[key]
                            for _, c in ipairs(opt.choices()) do
                                if c.value == value then return c.text end
                            end
                            return tostring(value)
                        end)
                    end
                    FM.TableTipHook(dd, RowTip(opt), "shift") -- a dropdown: its template has scripts of its own
                    label:Hide()
                    dd:Hide()
                    rowWidgets[key] = { label = label, dropdown = dd }
                else
                    local c = FM.TextCheck(f, opt.label)
                    c:SetScript("OnClick", function(self) RowApply(key, self:GetChecked() and true or false) end)
                    FM.TableTip(c, RowTip(opt), "shift") -- a checkbox
                    c.label:Hide()
                    c:Hide()
                    rowWidgets[key] = { label = c.label, check = c }
                end
            end
        end
    end
end

-- A row control by its key ({ label, check } or { label, dropdown }), for the tests
function FM.FilterRowControl(key)
    return rowWidgets and rowWidgets[key]
end

-- The row's controls of a tab (nil: none) shown with their values, left to right after anchor (Rarities), the others
-- hidden. Returns the last control placed, nil when the tab has none
function FM.FilterRowLayout(f, tabId, anchor)
    if not rowWidgets then return nil end
    rowTab = tabId
    local keys = tabId and FM.FILTER_ROW[tabId] or {}
    local on = RowKeys(tabId)
    for key, w in pairs(rowWidgets) do
        local shown = on[key] and true or false
        w.label:SetShown(shown)
        if w.check then w.check:SetShown(shown) end
        if w.dropdown then w.dropdown:SetShown(shown) end
    end
    if not keys[1] then return nil end
    local set = FM.TableFilters(tabId)
    local last
    for _, key in ipairs(keys) do
        local w = rowWidgets[key]
        if w then
            w.label:ClearAllPoints()
            if last or anchor then
                w.label:SetPoint("LEFT", last or anchor, "RIGHT", ROW_GAP, 0)
            else
                w.label:SetPoint("LEFT", f.search, "RIGHT", 14, 0)
            end
            if w.check then
                w.check:SetChecked(set[key] == true)
                w.check.Fit()
                last = w.check
            else
                if w.dropdown.GenerateMenu then w.dropdown:GenerateMenu() end -- the selection text of this tab's set
                last = w.dropdown
            end
        end
    end
    return last
end
