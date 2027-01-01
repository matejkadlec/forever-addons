local _, FM = ...

-- What makes the sources out of date: your skill or your recipes changed
local TS = FM.TradeSources

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber

local PROFESSIONS, CharData, SameRecipe = TS.PROFESSIONS, TS.CharData, TS.SameRecipe
local knownAsked, awaitedItems, KnownNow, learnedNow = TS.knownAsked, TS.awaitedItems, TS.KnownNow, TS.learnedNow
local WindowRecipes = TS.WindowRecipes

---------------------------------------------------------------- your skill or its cap changed (FRV-291, FRV-1307)
-- The skill-up colors of Craft, Learn and Picks are at your skill now (trade/SkillUp.lua), and a craft carries the skill
-- ForeverArtisan held when the sources were built (craft.skillNow). ForeverArtisan keeps its skill live on the same
-- events, so after a skill-up (SKILL_LINES_CHANGED, CHAT_MSG_SKILL; SkillInfoDocumentation, ChatInfoDocumentation) and a
-- moment for it to write, a skill that differs from the one the sources were built with builds them again in an
-- automatic pass: the rows, their colors and tooltips follow, a held plan stays held (as after a recipe learned). While
-- you level by crafting, at most one such pass every SKILL_GAP seconds
local SKILL_SETTLE, SKILL_GAP = 1, 10
local skillPending, skillPassAt = false, nil

-- The skill ForeverArtisan holds in each profession and its cap, which a trained rank raises at the same skill (Level up's
-- ranks, FRV-1307), in one text; Mining's as the client tells it (FRV-537); last how many
-- crafts only your windows list, fewer once a profession of theirs is unlearned (FRV-638)
function FM.SkillSignature()
    local parts = {}
    for i, prof in ipairs(PROFESSIONS) do
        local data = CharData(_G[prof.db])
        if prof.smelts and FM.MiningRead then
            local live = FM.MiningRead()
            if type(live) == "table" then data = live elseif live == false then data = nil end
        end
        parts[i] = (data and tonumber(data.skill) or 0) .. "/" .. (data and tonumber(data.skillMax or data.max) or 0)
    end
    FM.DropWindowCrafts()
    local own = 0
    for _ in pairs(FM.WindowCrafts() or {}) do own = own + 1 end
    parts[#parts + 1] = tostring(own)
    return table.concat(parts, ",")
end

-- The caps alone of such a text
local function Caps(sig) return (sig:gsub("%d+/", "")) end

local function SkillChanged()
    if skillPending then return end
    skillPending = true
    local wait, now = SKILL_SETTLE, GetTime()
    if skillPassAt and now - skillPassAt < SKILL_GAP then wait = math.max(wait, SKILL_GAP - (now - skillPassAt)) end
    C_Timer.After(wait, function()
        skillPending = false
        local built = FM.sources
        -- not built yet: the first pass reads the skill
        if not (built and built.skillSig) then return end
        local ok, sig = pcall(FM.SkillSignature)
        if not ok or sig == built.skillSig then return end
        skillPassAt = GetTime()
        FM.ForgetSources()
        if FM.DataMoved then FM.DataMoved("skill") end
        -- a rank trained, and no trigger ticked for it: no pass comes, an open Level up says that it waits (FRV-1307)
        if Caps(sig) ~= Caps(built.skillSig) and FM.RefreshTable and not FM.AutoTrigger("skill") then FM.RefreshTable() end
    end)
end
FM.On("SKILL_LINES_CHANGED", SkillChanged)
FM.On("CHAT_MSG_SKILL", SkillChanged)

---------------------------------------------------------------- your recipes changed (FRV-208)
-- A pass that computes everything builds the sources again (trade/calc/; one whose rows still stand only plans anew,
-- FRV-565), so learning a recipe needs such a pass, which FM.recipesVersion brings (FM.RowsSignature): a recipe
-- learned (NEW_RECIPE_LEARNED), a profession window after which ForeverArtisan lists more learned recipes than before
-- (it reads the window: its lists in memory are what FM.BuildSources reads) or that lists a learned recipe
-- ForeverArtisan does not (ReadWindow, kept in WindowRecipes), and a pattern item a "known" check waited for, when its
-- tooltip says you know it (KnownNow), are such a change of the data a second later (FM.DataMoved, FRV-673: a
-- plan follows with its trigger ticked; after such an item a pass that keeps the plan, since you learned nothing).
-- FM.recipesVersion counts them: Refresh's tooltip says a recipe changed since the plan (ui/table/PicksRow.lua), as for
-- your bags (FRV-63, FRV-98)
FM.recipesVersion = 0
local RECIPES_SETTLE = 1
local recipesPending = false
local learnedSig -- ForeverArtisan's learned recipes as counted at the last look

-- How many recipes ForeverArtisan holds as learned, per profession, in one text
local function LearnedSignature()
    local parts = {}
    for i, prof in ipairs(PROFESSIONS) do
        local data = CharData(_G[prof.db])
        local n = 0
        for _, r in pairs(data and type(data.recipes) == "table" and data.recipes or {}) do
            if type(r) == "table" and r.learned then n = n + 1 end
        end
        -- Mining: the smelts the client says you know (FRV-537)
        local live = prof.smelts and FM.MiningRead and FM.MiningRead()
        if type(live) == "table" then n = #live.known end
        parts[i] = n
    end
    return table.concat(parts, ",")
end

-- The open profession window's learned recipes that ForeverArtisan does not list as learned, kept in WindowRecipes;
-- true when one is new. A name keeps the first recipe ID seen (two learned recipes of one name must not swap it on
-- every read). Never someone else's list: a linked profession, a guild's, an NPC crafting for you (the window then
-- shows their recipes)
local NOT_YOURS = { "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember", "IsNPCCrafting" }
local function ReadWindow()
    local T = C_TradeSkillUI
    if not (T and T.GetFilteredRecipeIDs and T.GetRecipeInfo) then return false end
    for _, f in ipairs(NOT_YOURS) do
        if T[f] then
            local ok, theirs = pcall(T[f])
            if not ok or FM.IsSecret(theirs) or theirs then return false end
        end
    end
    local ok, ids = pcall(T.GetFilteredRecipeIDs)
    if not ok or type(ids) ~= "table" then return false end
    local listed = {} -- learned in ForeverArtisan's lists: no second record
    local entries = {} -- every recipe of those lists, learned or not (FRV-638)
    for _, prof in ipairs(PROFESSIONS) do
        local data = CharData(_G[prof.db])
        for name, r in pairs(data and type(data.recipes) == "table" and data.recipes or {}) do
            if type(r) == "table" then entries[name] = r end
            if type(r) == "table" and r.learned then listed[name] = true end
        end
    end
    -- the profession of the window, for the recipes in none of the lists
    local line, profName
    if T.GetBaseProfessionInfo then
        local okProf, info = pcall(T.GetBaseProfessionInfo)
        info = okProf and type(info) == "table" and not FM.IsSecret(info.professionID) and info or {}
        line = type(info.professionID) == "number" and info.professionID > 0 and info.professionID or nil
        profName = type(info.professionName) == "string" and not FM.IsSecret(info.professionName) and info.professionName or nil
    end
    local kept, added = nil, false
    local cooled = {} -- the learned recipes with a cooldown (FRV-520): their cooldowns read below
    for _, id in ipairs(ids) do
        if type(id) == "number" and not FM.IsSecret(id) then
            local okInfo, info = pcall(T.GetRecipeInfo, id)
            local learned = okInfo and type(info) == "table" and not FM.IsSecret(info.learned) and info.learned == true
            if learned and FM.RecipeCooldownData and FM.RecipeCooldownData(id) then cooled[#cooled + 1] = id end
            local name = learned and info.name
            if type(name) == "string" and not FM.IsSecret(name) and name ~= "" and not listed[name] then
                kept = kept or WindowRecipes(true)
                if kept[name] == nil then
                    kept[name] = id
                    added = true
                end
                -- in no list of recipes at all (Mining's are the client's data): what it makes of what, as the window
                -- has it (FRV-638)
                local inList = entries[name] and SameRecipe(entries[name], id) or (FM.MINING_RECIPES and FM.MINING_RECIPES[id])
                local old = FM.WindowCrafts()
                local s = line and not inList and not (old and old[name]) and FM.RecipeSchematic and FM.RecipeSchematic(id)
                if s then
                    local reagents = {}
                    for i, g in ipairs(s.reagents) do reagents[i] = g.key .. ":" .. g.n end
                    local r, me = FM.R(), FM.PlayerName()
                    r.windowCrafts = type(r.windowCrafts) == "table" and r.windowCrafts or {}
                    r.windowCrafts[me] = type(r.windowCrafts[me]) == "table" and r.windowCrafts[me] or {}
                    r.windowCrafts[me][name] = { id = id, item = s.key, makes = s.least, line = line, prof = profName, reagents = reagents }
                    added = true
                end
            end
        end
    end
    -- when each cooldown of the character's ends (FRV-520, trade/Cooldowns.lua): the window answers for its own recipes
    if cooled[1] and FM.CooldownWindowRead then
        local okRead, err = pcall(FM.CooldownWindowRead, cooled)
        if not okRead and geterrorhandler then geterrorhandler()(err) end
    end
    return added
end

-- force: a change for sure (a recipe learned); else only when an awaited item says you know its recipe, when
-- ForeverArtisan's count moved or the profession window (window: one of its events came) lists a recipe learned that was
-- not kept yet
local recipesForce, recipesWindow = false, false
local arrivedItems = {} -- the awaited items that came since the last look
local function RecipesChangedSoon(force, window)
    if force then recipesForce = true end
    if window then recipesWindow = true end
    if recipesPending then return end
    recipesPending = true
    C_Timer.After(RECIPES_SETTLE, function()
        local forced, readWindow = recipesForce, recipesWindow
        recipesPending, recipesForce, recipesWindow = false, false, false
        local ok, sig = pcall(LearnedSignature)
        local changed = ok and learnedSig ~= nil and sig ~= learnedSig
        if ok then learnedSig = sig end
        if readWindow then
            local okWindow, added = pcall(ReadWindow)
            if okWindow and added then changed = true end
        end
        -- an item that says nothing new changes no row; before the session's first numbers none does: they read it
        local arrived = false
        for id in pairs(arrivedItems) do arrived = KnownNow(id) == true or arrived end
        arrivedItems = {}
        if arrived then FM.ForgetSources() end
        if arrived and type(FM.trade) ~= "table" then arrived = false end
        if not (forced or changed or arrived) then return end
        FM.recipesVersion = FM.recipesVersion + 1
        FM.ForgetSources()
        if FM.PicksLearned then FM.PicksLearned() end -- a pick to learn whose recipe you know now is completed (FRV-626)
        if FM.DataMoved then FM.DataMoved("recipes", not (forced or changed)) end
        -- no trigger ticked for it: no pass comes, the open table says what waits for Refresh (FM.TabWaits)
        if not FM.AutoTrigger("recipes") and FM.RefreshTable then FM.RefreshTable() end
    end)
end

-- the name of a recipe just learned is its spell's (C_Spell.GetSpellName, nil when the spell is not found)
FM.On("NEW_RECIPE_LEARNED", function(recipeID)
    if type(recipeID) == "number" and not FM.IsSecret(recipeID) and C_Spell and C_Spell.GetSpellName then
        local ok, name = pcall(C_Spell.GetSpellName, recipeID)
        if ok and type(name) == "string" and not FM.IsSecret(name) then learnedNow[name] = recipeID end
    end
    RecipesChangedSoon(true)
end)
-- the window's list can fill a moment after it opens (its update event reads it again); read once more a little later
local WINDOW_AGAIN = 3
local function WindowShown()
    RecipesChangedSoon(false, true)
    C_Timer.After(WINDOW_AGAIN, function() RecipesChangedSoon(false, true) end)
end
FM.On("TRADE_SKILL_SHOW", WindowShown)
FM.On("TRADE_SKILL_LIST_UPDATE", function() RecipesChangedSoon(false, true) end)
-- Forever's profession window does not send the trade skill events every time (ForeverArtisan reads it as it shows for
-- the same reason): its OnShow too, hooked once Blizzard_Professions has loaded it
local windowHooked = false
local function HookWindow()
    local frame = not windowHooked and _G.ProfessionsFrame
    if type(frame) == "table" and frame.HookScript then
        windowHooked = true
        frame:HookScript("OnShow", WindowShown)
    end
end
FM.On("ADDON_LOADED", HookWindow)
-- an item the client does not have (success false: another game version's) is not asked for again
local function ItemArrived(itemID, success)
    if type(itemID) ~= "number" or FM.IsSecret(itemID) or not awaitedItems[itemID] then return end
    awaitedItems[itemID] = nil
    if success == false then
        knownAsked[itemID] = math.huge
        return
    end
    arrivedItems[itemID] = true
    RecipesChangedSoon(false)
end
FM.On("GET_ITEM_INFO_RECEIVED", ItemArrived)
FM.On("ITEM_DATA_LOAD_RESULT", ItemArrived)
FM.On("PLAYER_LOGIN", function()
    local ok, sig = pcall(LearnedSignature)
    if ok then learnedSig = sig end
    HookWindow()
end)
