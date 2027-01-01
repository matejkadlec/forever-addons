local _, FM = ...

-- A recipe's skill-up color at your skill now (FRV-291): Orange (every craft a skill-up), Yellow (usually), Green
-- (sometimes), Gray (never), and Red for a recipe still to learn that needs more skill than you have. The "Skill up"
-- option of the Picks and Craft filters keeps the recipes of at least the color chosen (Gray: every recipe); a Red one
-- counts there by the color it has once you can learn it (FM.SkillUpWhenLearned, FRV-1335).
-- Where a recipe turns yellow and gray comes from the client's own data (trade/SkillUpData.lua, SkillLineAbility,
-- made by tools/build_skillup.py), green starts halfway, as in the game. The client's profession window knows only
-- where a recipe turns gray (TradeSkillRecipeInfo.maxTrivialLevel, ForeverArtisan's grayAt) and its color now
-- (relativeDifficulty, ForeverArtisan's color at its scanSkill), so those check the data: a recipe whose gray point
-- the window reads differently (moved by a patch) or that the data lacks has no bands, and its color is known only
-- when ForeverArtisan read it at the skill you have now. Your skill is the one ForeverArtisan keeps (craft.skillNow,
-- as the Skill column and the plan use it); a skill-up builds the sources again (trade/sources/).

local type = type
local tonumber = tonumber
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format

FM.SKILL_UP_GRAY, FM.SKILL_UP_GREEN, FM.SKILL_UP_YELLOW, FM.SKILL_UP_ORANGE = 0, 1, 2, 3
FM.SKILL_UP_RED = -1

-- The options of the dropdown in their order and colors (the vanilla profession window's)
FM.SKILL_UP_NAMES = { [-1] = "Red", [0] = "Gray", "Green", "Yellow", "Orange" }
FM.SKILL_UP_COLORS = { [-1] = "|cFFFF2020", [0] = "|cFF808080", "|cFF40C040", "|cFFFFFF00", "|cFFFF8040" }
local NAMES, COLORS = FM.SKILL_UP_NAMES, FM.SKILL_UP_COLORS
local BY_COLOR = { gray = 0, green = 1, yellow = 2, orange = 3 } -- ForeverArtisan's color words

-- A color's name in its color ("Yellow" in yellow)
function FM.SkillUpName(level)
    return (COLORS[level] or "") .. (NAMES[level] or "?") .. "|r"
end

-- Where the recipe turns yellow, green and gray, or nil when the data does not know it (or the profession window
-- reads its gray point elsewhere)
function FM.SkillUpBands(craft)
    local packed = type(craft) == "table" and FM.SKILL_UP_BANDS and FM.SKILL_UP_BANDS[tonumber(craft.spell) or -1]
    if type(packed) ~= "number" then return nil end
    local yellow, gray = math_floor(packed / 1000), packed % 1000
    if type(craft.grayAt) == "number" and craft.grayAt ~= gray then return nil end
    return yellow, math_floor((yellow + gray) / 2), gray
end

---------------------------------------------------------------- the skill a recipe asks for (FRV-359)
-- A pattern's skill is the client's own (FM.PATTERN_SKILL, trade/SkillUpData.lua), before its tooltip and before any
-- estimate (trade/sources/Vendors.lua PatternReq); a recipe no pattern or trainer tells of gets an estimate from its bands,
-- never above the profession's highest skill

-- The highest skill of a profession on WoW: Forever (Artisan); no recipe asks for more
FM.PROFESSION_MAX_SKILL = 300

-- Gray only (no bands in the data): this far under gray. Measured on the client's 1,537 patterns whose recipe has bands:
-- 40 under is 14.7 off on average and right for 441 of them; 25 under (until 1.99.5) was 17.6 off
local GRAY_ONLY_UNDER = 40

-- The skill a recipe item asks for from the client's data (its profession named as in trade/sources/Patterns.lua PROFESSIONS),
-- nil when the data does not know it or it is another profession's item
function FM.PatternSkill(key, profName)
    local packed = FM.PATTERN_SKILL and FM.PATTERN_SKILL[tonumber(key) or -1]
    if type(packed) ~= "number" then return nil end
    local line = math_floor(packed / 1000)
    if profName and FM.PATTERN_SKILL_LINES and FM.PATTERN_SKILL_LINES[line] ~= profName then return nil end
    return packed % 1000
end

-- Whether a recipe's product can be equipped (gear), by its equip location in the client's data (GetItemInfoInstant
-- needs no loaded item); nil when the client does not know the item
local function Equippable(product)
    local id = tonumber(product)
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not (id and instant) then return nil end
    local ok, itemID, _, _, equipLoc = pcall(instant, id)
    if not (ok and itemID) then return nil end
    return type(equipLoc) == "string" and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE"
end

-- The skill a recipe asks for, estimated when nothing tells it (FRV-534): a recipe whose product cannot be equipped
-- (stones, keys, rods, buckles, stations) is taught at its yellow point; gear as far under yellow as gray lies over it
-- (2 x yellow - gray: Corehound Boots, yellow 315, gray 335 -> 295; right for 874 of the client's 1,537 patterns, 5.8
-- off on average), also while the client does not know the product; else GRAY_ONLY_UNDER under where the profession
-- window says it turns gray; between 1 and FM.PROFESSION_MAX_SKILL, nil when neither is known. Checked on the 22
-- recipes of the first Blacksmithing trainer (Alphonse Dumas, the maintainer's contacts, FRV-531):
--   * gear, 13 of 14 right: Copper Mace 15, Copper Axe 20, Copper Chain Boots 20, Copper Shortsword 25, Copper
--     Claymore 25, Copper Dagger 25, Copper Chain Belt 30, Copper Battle Axe 30, Runed Copper Gauntlets 35, Runed
--     Copper Pants 35, Heavy Copper Maul 40, Runed Copper Belt 45, Thick War Axe 45; Copper Chain Pants says 10, the
--     trainer asks 15
--   * not gear, 4 of 5 right at yellow: Sharpening Wheel 20, Coarse Sharpening Stone 40, Coarse Weightstone 40, Coarse
--     Grinding Stone 50 (2 x yellow - gray said 25, 25, 10); Rough Grinding Stone says 45, the trainer asks 25
--   * Forever's Gemmed, Glowing and Strange Copper Boots (yellow and gray both 40) say 40, the trainer asks 35
-- spell: the recipe's spell ID, grayAt: ForeverArtisan's gray point, product: the item it makes (key or ID)
function FM.EstimateLearnSkill(spell, grayAt, product)
    local yellow, _, gray = FM.SkillUpBands({ spell = spell, grayAt = grayAt })
    local estimate
    if yellow then
        estimate = Equippable(product) == false and yellow or 2 * yellow - gray
    elseif type(grayAt) == "number" then
        estimate = grayAt - GRAY_ONLY_UNDER
    end
    if not estimate then return nil end
    return math_max(1, math_min(FM.PROFESSION_MAX_SKILL, estimate))
end

-- The lowest skill any known way to learn a recipe asks for (nil: none known)
local function LearnSkill(craft)
    local low
    for _, route in ipairs(craft.learnAll or craft.learn or {}) do
        if type(route.req) == "number" and (not low or route.req < low) then low = route.req end
    end
    return low
end

-- The recipe's color at your skill now: FM.SKILL_UP_ORANGE (3) down to FM.SKILL_UP_GRAY (0), FM.SKILL_UP_RED (-1) for
-- a recipe still to learn above your skill; nil when it is not known. Then your skill and the bands (yellow, green,
-- gray) when known, and the skill learning it needs (a recipe still to learn). At the highest skill
-- (FM.PROFESSION_MAX_SKILL) no recipe gives a skill-up any more: gray, whatever the bands say (FRV-380: the client's
-- data has points above 300: spell 16657 is gray at 310, 16724 yellow at 310)
function FM.SkillUpLevel(craft)
    if type(craft) ~= "table" then return nil end
    local skill = tonumber(craft.skillNow)
    local need = craft.learned == false and LearnSkill(craft) or nil
    local yellow, green, gray = FM.SkillUpBands(craft)
    if not skill then return nil, nil, yellow, green, gray, need end
    -- made by using an item (FRV-544): no recipe, so no skill-up
    if craft.useItem then return FM.SKILL_UP_GRAY, skill end
    -- not learnable yet: red, whatever it would be once learned
    if need and need > skill then return FM.SKILL_UP_RED, skill, yellow, green, gray, need end
    if skill >= FM.PROFESSION_MAX_SKILL then return FM.SKILL_UP_GRAY, skill, yellow, green, gray, need end
    if yellow then
        local level = skill >= gray and 0 or (skill >= green and 1 or (skill >= yellow and 2 or 3))
        return level, skill, yellow, green, gray, need
    end
    -- no bands: the color the profession window showed, when ForeverArtisan read it at this very skill
    local seen = BY_COLOR[craft.color]
    if seen and tonumber(craft.scanSkill) == skill then return seen, skill, nil, nil, craft.grayAt, need end
    return nil, skill, nil, nil, craft.grayAt, need
end

-- The color a recipe counts by in the filter (FRV-1335): the one now, of a Red one the one at the skill it is learned at:
-- nearly always Orange, Yellow where it is learned past its yellow point, Orange too while nothing tells its points; Gray
-- where the highest skill teaches it (no skill-up is left then). nil when the color now is not known
function FM.SkillUpWhenLearned(craft)
    local level, _, yellow, green, gray, need = FM.SkillUpLevel(craft)
    if level ~= FM.SKILL_UP_RED then return level end
    if need >= FM.PROFESSION_MAX_SKILL or type(gray) == "number" and need >= gray then return FM.SKILL_UP_GRAY end
    if not yellow or need < yellow then return FM.SKILL_UP_ORANGE end
    return need >= green and FM.SKILL_UP_GREEN or FM.SKILL_UP_YELLOW
end

-- The skills a recipe changes color at, in order (FRV-1340): { { FM.SKILL_UP_ORANGE, 215 }, { FM.SKILL_UP_YELLOW, 230 }, ... },
-- from the skill it is learned at (need; nil: not known, then no orange) and only as far as they are known; a color that
-- ends before it is learned is left out, and so is a point above the highest skill (FRV-380)
function FM.SkillUpPoints(craft, need)
    local yellow, green, gray = FM.SkillUpBands(craft)
    local starts = { { FM.SKILL_UP_ORANGE, need }, { FM.SKILL_UP_YELLOW, yellow }, { FM.SKILL_UP_GREEN, green }, { FM.SKILL_UP_GRAY, gray } }
    local out = {}
    for i = 1, 4 do
        local color, at, ends = starts[i][1], starts[i][2], starts[i + 1] and starts[i + 1][2]
        if at and need and at < need then at = need end
        if at and at <= FM.PROFESSION_MAX_SKILL and not (ends and ends <= at) then out[#out + 1] = { color, at } end
    end
    return out
end

-- Whether a recipe gives at least the skill-up chance of the option chosen, now or as soon as it can be learned (0 Gray:
-- every recipe; a color not known passes only Gray). Craft's and Picks' one rule
function FM.SkillUpPasses(craft, want)
    want = tonumber(want) or 0
    if want <= 0 then return true end
    local level = FM.SkillUpWhenLearned(craft)
    return level ~= nil and level >= want
end

-- The row tooltip's line, short (FRV-547): the color and where it changes next, "Skill up: Yellow (green at 245)",
-- "Skill up: Red (learnable at 250, then Orange)"; nil without a skill and at Gray (no more skill-ups; at the highest skill too).
-- Never a point above the highest skill (FRV-380): "Skill up: Green (never gray: max skill 300)"
function FM.SkillUpText(craft)
    local level, skill, yellow, green, gray, need = FM.SkillUpLevel(craft)
    if not skill then return nil end
    local max = FM.PROFESSION_MAX_SKILL
    if level == FM.SKILL_UP_GRAY or skill >= max then return nil end
    -- the next point: "green at 245", or past the highest skill "never gray: max skill 300"
    local function Mark(color, at)
        if type(at) ~= "number" then return nil end
        if at > max then return string_format("never %s: max skill %d", color, max) end
        return string_format("%s at %d", color, at)
    end
    local mark
    if need and need > skill then
        mark = string_format("learnable at %d, then %s", need, FM.SkillUpName(FM.SkillUpWhenLearned(craft)))
    elseif yellow then
        if level == FM.SKILL_UP_ORANGE then
            mark = Mark("yellow", yellow)
        elseif level == FM.SKILL_UP_YELLOW then
            mark = Mark("green", green)
        else
            mark = Mark("gray", gray)
        end
    else
        mark = Mark("gray", gray)
    end
    local name = level and FM.SkillUpName(level) or "not known"
    return string_format("Skill up: %s%s", name, mark and (" (" .. mark .. ")") or "")
end
