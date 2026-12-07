local _, FM = ...

-- A recipe's skill-up color at your skill now (FRV-291): Orange (every craft a skill-up), Yellow (usually), Green
-- (sometimes), Gray (never), and Red for a recipe still to learn that needs more skill than you have. The "Skill up"
-- option of the Picks and Craft filters keeps the recipes of at least the color chosen (Gray: every recipe).
-- Where a recipe turns yellow and gray comes from the client's own data (trade/SkillUpData.lua, SkillLineAbility,
-- made by tools/build_skillup.py), green starts halfway, as in the game. The client's profession window knows only
-- where a recipe turns gray (TradeSkillRecipeInfo.maxTrivialLevel, ForeverArtisan's grayAt) and its color now
-- (relativeDifficulty, ForeverArtisan's color at its scanSkill), so those check the data: a recipe whose gray point
-- the window reads differently (moved by a patch) or that the data lacks has no bands, and its color is known only
-- when ForeverArtisan read it at the skill you have now. Your skill is the one ForeverArtisan keeps (craft.skillNow,
-- as the Skill column and the plan use it); a skill-up builds the sources again (trade/Sources.lua).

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
-- estimate (trade/Sources.lua PatternReq); a recipe no pattern or trainer tells of gets an estimate from its bands,
-- never above the profession's highest skill

-- The highest skill of a profession on WoW: Forever (Artisan); no recipe asks for more
FM.PROFESSION_MAX_SKILL = 300

-- Gray only (no bands in the data): this far under gray. Measured on the client's 1,537 patterns whose recipe has bands:
-- 40 under is 14.7 off on average and right for 441 of them; 25 under (until 1.99.5) was 17.6 off
local GRAY_ONLY_UNDER = 40

-- The skill a recipe item asks for from the client's data (its profession named as in trade/Sources.lua PROFESSIONS),
-- nil when the data does not know it or it is another profession's item
function FM.PatternSkill(key, profName)
    local packed = FM.PATTERN_SKILL and FM.PATTERN_SKILL[tonumber(key) or -1]
    if type(packed) ~= "number" then return nil end
    local line = math_floor(packed / 1000)
    if profName and FM.PATTERN_SKILL_LINES and FM.PATTERN_SKILL_LINES[line] ~= profName then return nil end
    return packed % 1000
end

-- The skill a recipe asks for, estimated when nothing tells it: orange starts as far under yellow as gray lies over
-- it (2 x yellow - gray: Corehound Boots, yellow 315, gray 335 -> 295; right for 874 of the 1,537 patterns, 5.8 off on
-- average), else GRAY_ONLY_UNDER under where the profession window says it turns gray; between 1 and
-- FM.PROFESSION_MAX_SKILL, nil when neither is known. spell: the recipe's spell ID, grayAt: ForeverArtisan's gray point
function FM.EstimateLearnSkill(spell, grayAt)
    local yellow, _, gray = FM.SkillUpBands({ spell = spell, grayAt = grayAt })
    local estimate
    if yellow then
        estimate = 2 * yellow - gray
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

-- Whether a recipe gives at least the skill-up chance of the option chosen (0 Gray: every recipe; a color not known
-- and Red pass only Gray)
function FM.SkillUpPasses(craft, want)
    want = tonumber(want) or 0
    if want <= 0 then return true end
    local level = FM.SkillUpLevel(craft)
    return level ~= nil and level >= want
end

-- The row tooltip's line: "Skill up: Yellow (your skill 230; green at 245, gray at 265)"; nil without a skill;
-- another character's recipe names that character's skill (FRV-12). Never a point above the highest skill (FRV-380):
-- the first one past it reads "never gray: max skill 300" and the later ones are left out; at the highest skill the
-- line says no more skill-ups come
function FM.SkillUpText(craft)
    local level, skill, yellow, green, gray, need = FM.SkillUpLevel(craft)
    if not skill then return nil end
    -- another character's recipe (FRV-12): "(Bankalt's skill 230; ...)"
    local whose = FM.CraftOtherChar and FM.CraftOtherChar(craft)
    whose = whose and (whose .. "'s") or "your"
    local max = FM.PROFESSION_MAX_SKILL
    if skill >= max then
        return string_format("Skill up: %s (%s skill %d is the max: no more skill-ups)", FM.SkillUpName(level), whose, skill)
    end
    local marks, capped = {}, false
    -- one point: "green at 245", or the first past the highest skill "never gray: max skill 300"
    local function Mark(color, at)
        if capped then return end
        if at > max then
            marks[#marks + 1] = string_format("never %s: max skill %d", color, max)
            capped = true
        else
            marks[#marks + 1] = string_format("%s at %d", color, at)
        end
    end
    if need and need > skill then marks[#marks + 1] = string_format("learnable at %d", need) end
    if yellow then
        if level == 3 or level == -1 then Mark("yellow", yellow) end
        if level >= 2 or level == -1 then Mark("green", green) end
        Mark("gray", gray)
    elseif type(gray) == "number" then
        Mark("gray", gray)
    end
    local name = level and FM.SkillUpName(level) or "not known"
    local tail = #marks > 0 and ("; " .. table.concat(marks, ", ")) or ""
    return string_format("Skill up: %s (%s skill %d%s)", name, whose, skill, tail)
end
