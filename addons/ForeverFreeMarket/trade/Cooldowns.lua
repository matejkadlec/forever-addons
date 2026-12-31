local _, FM = ...

-- Recipe cooldowns (FRV-520, FRV-521): Transmute: Arcanite once in 47 hours, Mooncloth once in 95, and every
-- transmute of Alchemy sharing one cooldown, so a Picks plan never asks for more casts than the game allows.
--   * the data: each recipe's cooldown and its group, from the client's tables (trade/CooldownData.lua, made by
--     tools/build_cooldowns.py): FM.RECIPE_COOLDOWN[spell] = seconds, FM.RECIPE_COOLDOWN_GROUP[spell] = the spell
--     category whose cooldown it is. A cast of one recipe of a group puts the whole group on cooldown for the cast
--     recipe's time (after Transmute: Arcanite no transmute for 47 hours, after Transmute: Elemental Fire for 10
--     minutes)
--   * the state: when each cooldown ends, per character, as a time of day (FM.Now): R.cooldowns[char][key] = end,
--     key "c310" for a group (its spell category), "s18560" for a recipe with a cooldown of its own. Set at once by the
--     character's own cast of such a recipe (UNIT_SPELLCAST_SUCCEEDED: now + the cast recipe's cooldown, for its whole
--     group), replaced whenever ForeverFreeMarket reads the open profession's recipes (trade/sources/Changes.lua ReadWindow:
--     C_TradeSkillUI.GetRecipeCooldown of the learned ones; it is only known to answer for the open profession, so the
--     end is saved). An end in the past, or none saved, is ready
--   * a craft made by using an item (FRV-544, FM.USE_CRAFTS: the Salt Shaker, once in 71 hours) has its cooldown by its
--     use spell like a recipe with one of its own; no profession window answers for it, so its end is read from the
--     item, while the character holds one: C_Container.GetItemCooldown after login, after its use, when the client
--     tells of item cooldowns (BAG_UPDATE_COOLDOWN) and whenever a plan or a tooltip asks for it (FM.CraftCooldown).
--     Only a running answer counts, and it wins over what is saved: right after a login the client can answer "none"
--     for an item whose cooldown runs (2026-12-15: that answer wiped a right end of two days, and Picks planned the
--     Salt Shaker as ready; FRV-640). A saved end goes by its time alone
--   * FM.CraftCooldown(craft, now): a craft's cooldown, group and seconds left for its character (craft.char), the one
--     function trade/picks/ (the cap of one cast, FRV-520) and the tooltips (ui/RowTips.lua) read
--   * which recipe of a group gets the cooldown (FRV-521, a rule's inside decided by measured gold in FRV-517): the one
--     with the most profit per hour of its effective cooldown, the longer of the recipe's own cooldown and the
--     character's usual gap between uses of the group (the median gap of its last 10 uses in the craft log, 24 hours
--     while fewer than 3 are logged). Profit: its Craft row's profit per craft at the prices now (row.profit)

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tonumber = tonumber
local tostring = tostring
local math_floor = math.floor
local math_ceil = math.ceil
local math_max = math.max
local string_format = string.format
local table_sort = table.sort

local DEFAULT_GAP = 86400 -- the usual gap between uses of a group while fewer than MIN_USES are logged (FRV-521)
local MIN_USES = 3
local MAX_USES = 10       -- the usual gap is the median of the gaps between the last 10 uses
FM.COOLDOWN_GAP = { default = DEFAULT_GAP, minUses = MIN_USES, maxUses = MAX_USES } -- for the tests

-- How a group reads in a tooltip ("shared with the other transmutes"); another group names its count of recipes
local GROUP_TEXT = { [310] = "the other transmutes" }

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

-- A recipe's cooldown in the client's data: seconds, its group (the spell category; nil: a cooldown of its own) and
-- the key its end is saved under; nil for a recipe without one
function FM.RecipeCooldownData(spell)
    if not IsNumber(spell) or type(FM.RECIPE_COOLDOWN) ~= "table" then return nil end
    local secs = FM.RECIPE_COOLDOWN[spell]
    if type(secs) ~= "number" then return nil end
    local group = type(FM.RECIPE_COOLDOWN_GROUP) == "table" and FM.RECIPE_COOLDOWN_GROUP[spell] or nil
    return secs, group, group and ("c" .. group) or ("s" .. spell)
end

-- The ends saved for a character (create: make the tables)
local function Ends(char, create)
    local r = FM.db and FM.R and FM.R()
    if type(r) ~= "table" or type(char) ~= "string" then return nil end
    if type(r.cooldowns) ~= "table" then
        if not create then return nil end
        r.cooldowns = {}
    end
    local e = r.cooldowns[char]
    if type(e) ~= "table" then
        if not create then return nil end
        e = {}
        r.cooldowns[char] = e
    end
    return e
end

-- An end in the past is ready: dropped whenever the character's ends are written
local function Prune(e, now)
    for key, t in pairs(e) do
        if type(t) ~= "number" or t <= now then e[key] = nil end
    end
end

-- The seconds left of a saved cooldown (0: ready)
function FM.CooldownLeft(key, char, now)
    local e = Ends(char)
    local t = e and e[key]
    now = now or FM.Now()
    if type(t) ~= "number" or t <= now then return 0 end
    return t - now
end

-- A craft's cooldown (seconds), group (nil: its own), seconds left for its character (0: ready) and saved key; nil for
-- a recipe without a cooldown. craft: a craft record of FM.BuildSources ({ spell, char }) or a material's craft
-- (trade/calc/Prices.lua MaterialUnit: the same fields)
function FM.CraftCooldown(craft, now)
    if type(craft) ~= "table" then return nil end
    local secs, group, key = FM.RecipeCooldownData(craft.spell)
    if not secs then return nil end
    if FM.IsUseSpell(craft.spell) and (craft.char == nil or craft.char == FM.PlayerName()) then FM.UseCooldownAsk() end
    return secs, group, FM.CooldownLeft(key, craft.char or FM.PlayerName(), now), key
end

-- Who holds a cooldown: the character and the key ("Tester|c310"); two characters' transmutes are two cooldowns
function FM.CooldownOwner(craft)
    if type(craft) ~= "table" then return nil end
    local _, _, key = FM.RecipeCooldownData(craft.spell)
    if not key then return nil end
    return (craft.char or FM.PlayerName() or "?") .. "|" .. key
end

---------------------------------------------------------------- the state

-- The character's own cast of a recipe with a cooldown: its group (or the recipe alone) is on cooldown from now for the
-- cast recipe's time. Returns true when it was one
function FM.CooldownCast(spell, char, now)
    local secs, _, key = FM.RecipeCooldownData(spell)
    if not secs then return false end
    now = now or FM.Now()
    local e = Ends(char or FM.PlayerName(), true)
    if not e then return false end
    Prune(e, now)
    e[key] = now + secs
    return true
end

-- What the open profession window answered: reads[spell] = seconds left, false (ready) or "secret" (a secret value).
-- Each key takes the longest answer of its recipes (a group's recipes share one end), none left = ready; a key with a
-- secret answer keeps what it had
function FM.CooldownRead(reads, char, now)
    now = now or FM.Now()
    local left, secret = {}, {}
    for spell, read in pairs(reads) do
        local secs, _, key = FM.RecipeCooldownData(spell)
        if secs then
            if read == "secret" then
                secret[key] = true
            else
                left[key] = math_max(left[key] or 0, IsNumber(read) and read or 0)
            end
        end
    end
    local e = Ends(char or FM.PlayerName(), true)
    if not e then return end
    Prune(e, now)
    for key, n in pairs(left) do
        if not secret[key] then e[key] = n > 0 and math_ceil(now + n) or nil end
    end
end

-- The open profession window's learned recipes (ReadWindow in trade/sources/Changes.lua: yours, never a linked or a guild's
-- list): C_TradeSkillUI.GetRecipeCooldown of each with a cooldown, as ForeverCraftQueue reads it (in pcall; a charge
-- left makes it ready, Professions.IsRecipeOnCooldown); a call that fails reads nothing
function FM.CooldownWindowRead(ids)
    local api = C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown
    if not api or type(ids) ~= "table" then return end
    local reads, any = {}, false
    for _, id in ipairs(ids) do
        if FM.RecipeCooldownData(id) and not FM.IsUseSpell(id) then -- (an item's use is the item's to tell, FRV-640)
            local ok, cooldown, _, charges = pcall(api, id)
            if ok then
                if FM.IsSecret(cooldown) or FM.IsSecret(charges) then
                    reads[id] = "secret"
                elseif IsNumber(cooldown) and cooldown > 0 and not (IsNumber(charges) and charges > 0) then
                    reads[id] = cooldown
                else
                    reads[id] = false
                end
                any = true
            end
        end
    end
    if any then FM.CooldownRead(reads) end
end

---------------------------------------------------------------- a craft made by using an item (FRV-544)

local LOGIN_READ = 5          -- seconds after login until the items' cooldowns are read
local EVENT_READ = 1          -- seconds after BAG_UPDATE_COOLDOWN until they are (it comes with every global cooldown; in a fight they wait for its end)
local ASK_AGAIN = 2           -- seconds between two reads a plan or a tooltip asks for
local USE_READ = 2            -- seconds after a use until its item's cooldown is read (the cast's global cooldown is over)
local GLOBAL_COOLDOWN = 2     -- a duration up to this is the global cooldown's, which says nothing
local CLOCK_WRAP = 4294967.296 -- 2^32 ms: the client's clock starts with the computer, so a cooldown that began before
                              -- its last start can come as a time ahead of GetTime() by this much

-- The seconds an item's cooldown still runs (C_Container.GetItemCooldown: start, duration, enable; each checked for a
-- secret value), false when none runs, nil when the answer says nothing (no answer, a secret one, a cooldown on hold,
-- the global cooldown, times that do not fit each other)
function FM.ItemCooldownLeft(id)
    local get = C_Container and C_Container.GetItemCooldown
    if type(get) ~= "function" or type(GetTime) ~= "function" then return nil end
    local ok, start, duration, enable = pcall(get, id)
    if not ok or not IsNumber(start) or not IsNumber(duration) or FM.IsSecret(enable) then return nil end
    if duration <= 0 then return false end
    if enable == 0 or enable == false or duration <= GLOBAL_COOLDOWN then return nil end
    local now = GetTime()
    local ahead = start > now + 1
    if ahead then start = start - CLOCK_WRAP end
    local left = start + duration - now
    if left > duration + 1 or (ahead and left <= 0) then return nil end
    return left > 0 and left or false
end

-- Read the cooldown of each use craft's item the character holds (bags and bank) and save its end like a recipe's. Only
-- a running one: an answer "none" changes nothing, the client gives it too while it does not know the cooldown yet
-- (right after the use, after a login; FRV-640)
function FM.UseCooldownRead()
    if type(FM.USE_CRAFTS) ~= "table" or not FM.Owned then return end
    local reads, any = {}, false
    for id, d in pairs(FM.USE_CRAFTS) do
        if FM.RecipeCooldownData(d.spell) and (FM.Owned(tostring(id)) or 0) > 0 then
            local left = FM.ItemCooldownLeft(id)
            if left then
                reads[d.spell] = left
                any = true
            end
        end
    end
    if any then FM.CooldownRead(reads) end
end

-- Whether a spell is a use craft's
function FM.IsUseSpell(spell)
    for _, d in pairs(type(FM.USE_CRAFTS) == "table" and FM.USE_CRAFTS or {}) do
        if d.spell == spell then return true end
    end
    return false
end

-- An error of a read goes to the error handler: the plan or the tooltip that asked goes on
local function Read()
    local ok, err = pcall(FM.UseCooldownRead)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- A plan or a tooltip asks: read now, at most once in ASK_AGAIN seconds
local askedAt = nil
function FM.UseCooldownAsk()
    local t = type(GetTime) == "function" and GetTime() or 0
    if askedAt and t >= askedAt and t - askedAt < ASK_AGAIN then return end
    askedAt = t
    Read()
end

-- Never during a fight (FRV-1227): the client tells of cooldowns with every global cooldown there, and a craft's lasts hours.
-- What came meanwhile is one read at its end
local afterFight = false
local function InFight() return InCombatLockdown and InCombatLockdown() end
local function ReadOutside()
    if InFight() then afterFight = true else Read() end
end
FM.On("PLAYER_REGEN_ENABLED", function()
    if not afterFight then return end
    afterFight = false
    Read()
end)

local function ReadLater(seconds) C_Timer.After(seconds, ReadOutside) end

FM.On("PLAYER_LOGIN", function() ReadLater(LOGIN_READ) end)

-- The client has an item cooldown to tell (also the first time after a login): one read a burst
local reading = false
FM.On("BAG_UPDATE_COOLDOWN", function()
    if InFight() then
        afterFight = true
        return
    end
    if reading then return end
    reading = true
    C_Timer.After(EVENT_READ, function()
        reading = false
        ReadOutside()
    end)
end)

-- The player's own casts (UNIT_SPELLCAST_SUCCEEDED, SecretWhenUnitSpellCastRestricted: the spell ID is checked with
-- issecretvalue first): a frame of its own with the unit filter, as trade/Crafts.lua does
if CreateFrame then
    local castFrame = CreateFrame("Frame")
    pcall(castFrame.RegisterUnitEvent, castFrame, "UNIT_SPELLCAST_SUCCEEDED", "player")
    castFrame:SetScript("OnEvent", function(_, _, unit, _, spell)
        if FM.IsSecret(unit) or unit ~= "player" or not IsNumber(spell) then return end
        local ok, err = pcall(FM.CooldownCast, spell)
        if not ok and geterrorhandler then geterrorhandler()(err) end
        if FM.IsUseSpell(spell) then ReadLater(USE_READ) end
    end)
end

---------------------------------------------------------------- which recipe gets a shared cooldown (FRV-521)

-- The character's uses of a cooldown (its key) in the craft log (R.crafts "t,key,units,crafts,char,spell,mats", one
-- line a batch: a recipe with a cooldown casts once a batch), the oldest first
-- (read once per state of the log: a plan asks on every look; the log's table, its length and newest line tell)
local usesSig, usesOf = nil, {}
local function Uses(key, char)
    local r = FM.db and FM.R and FM.R()
    local crafts = type(r) == "table" and type(r.crafts) == "table" and r.crafts or {}
    local sig = tostring(crafts) .. "\1" .. #crafts .. "\1" .. tostring(crafts[#crafts])
    if sig ~= usesSig then usesSig, usesOf = sig, {} end
    local id = char .. "|" .. key
    if usesOf[id] then return usesOf[id] end
    local list = {}
    for _, line in ipairs(crafts) do
        if type(line) == "string" then
            local t, who, spell = line:match("^(%d+),[^,]*,%d+,%d+,([^,]*),(%d*),")
            if t and who == char then
                local _, _, k = FM.RecipeCooldownData(tonumber(spell))
                if k == key then list[#list + 1] = tonumber(t) end
            end
        end
    end
    table_sort(list)
    usesOf[id] = list
    return list
end

-- The character's usual gap between uses of a cooldown (seconds): the median of the gaps between its last 10 uses in
-- the craft log, 24 hours while fewer than 3 are logged; and the uses counted
function FM.CooldownUsualGap(key, char)
    local uses = Uses(key, char)
    if #uses < MIN_USES then return DEFAULT_GAP, #uses end
    local gaps = {}
    for i = math_max(2, #uses - MAX_USES + 2), #uses do gaps[#gaps + 1] = uses[i] - uses[i - 1] end
    table_sort(gaps)
    local n = #gaps
    local median = n % 2 == 1 and gaps[(n + 1) / 2] or (gaps[n / 2] + gaps[n / 2 + 1]) / 2
    return median, #uses
end

-- A craft's effective cooldown (seconds): the longer of its own and its character's usual gap between uses of it
-- (its group's); nil for a recipe without a cooldown
function FM.CooldownEffective(craft)
    local secs, _, _, key = FM.CraftCooldown(craft)
    if not secs then return nil end
    local gap = FM.CooldownUsualGap(key, craft.char or FM.PlayerName())
    return math_max(secs, gap)
end

-- Of entries { craft, profit (per craft) } the ones that share a group (the same character's) and are ready compete:
-- the most profit per hour of the effective cooldown wins (the first of a tie). Returns lost[i] = { by = the winner's
-- index, rate, best = the winner's rate } for each one that lost (copper an hour); entries alone in their group, on
-- cooldown or of a recipe without a group are left out
function FM.CooldownChoice(entries, now)
    local groups, order = {}, {}
    local rates = {}
    for i, entry in ipairs(entries) do
        local craft = type(entry) == "table" and entry.craft
        local secs, group, left = FM.CraftCooldown(craft, now)
        if secs and group and left <= 0 and IsNumber(entry.profit) then
            local eff = FM.CooldownEffective(craft)
            rates[i] = entry.profit / (eff / 3600)
            local owner = FM.CooldownOwner(craft)
            if not groups[owner] then
                groups[owner] = {}
                order[#order + 1] = owner
            end
            table.insert(groups[owner], i)
        end
    end
    local lost = {}
    for _, owner in ipairs(order) do
        local list = groups[owner]
        if #list > 1 then
            local best = list[1]
            for _, i in ipairs(list) do
                if rates[i] > rates[best] then best = i end
            end
            for _, i in ipairs(list) do
                if i ~= best then lost[i] = { by = best, rate = rates[i], best = rates[best] } end
            end
        end
    end
    return lost
end

---------------------------------------------------------------- texts

-- A cooldown's length: "47 h", "1.5 h", "10 min"
function FM.CooldownSpanText(secs)
    if secs >= 3600 then
        local h = secs / 3600
        if h == math_floor(h) then return string_format("%d h", h) end
        return string_format("%.1f h", h)
    end
    return string_format("%d min", math_max(1, math_floor(secs / 60 + 0.5)))
end

-- The time left, rounded up: "13 h" from an hour on, else "25 min"
function FM.CooldownLeftText(left)
    if left >= 3600 then return string_format("%d h", math_ceil(left / 3600 - 1e-9)) end
    return string_format("%d min", math_max(1, math_ceil(left / 60 - 1e-9)))
end

-- A running cooldown in a tooltip (FRV-640): "1 d 22 h left (ready on 12/17 06:31)"; under a day "13 h left (...)"
function FM.CooldownEndText(left, now)
    local text = FM.CooldownLeftText(left)
    local hours = math_ceil(left / 3600 - 1e-9)
    if hours >= 24 then
        text = string_format("%d d", math_floor(hours / 24))
        if hours % 24 > 0 then text = text .. string_format(" %d h", hours % 24) end
    end
    local ready = (now or FM.Now()) + left
    return string_format("%s left (ready on %s)", text, FM.FormatDate(ready, true) .. date(" %H:%M", ready))
end

-- "Cooldown: 47 h, shared with the other transmutes" ("Cooldown: 95 h" for a recipe's own); nil without one
function FM.CooldownLine(craft)
    local secs, group = FM.CraftCooldown(craft)
    if not secs then return nil end
    local shared = ""
    if group then
        local n = 0
        for _, g in pairs(FM.RECIPE_COOLDOWN_GROUP) do
            if g == group then n = n + 1 end
        end
        local who = GROUP_TEXT[group] or (n > 1 and string_format("%d other recipes", n - 1))
        if who then shared = ", shared with " .. who end
    end
    return "Cooldown: " .. FM.CooldownSpanText(secs) .. shared
end

-- A pick's reason while its cooldown runs: "On cooldown: ready in 13 h"
function FM.CooldownReadyText(left)
    return "On cooldown: ready in " .. FM.CooldownLeftText(left)
end

-- A recipe that lost its group's cooldown to another (FRV-521): "Transmute: Arcanite earns more with the shared
-- cooldown (35s an hour of it, against 9s)"; rate and best in copper an hour
function FM.CooldownLostText(winner, rate, best)
    local money = FM.MoneyShort or FM.FormatMoney
    return string_format("%s earns more with the shared cooldown (%s an hour of it, against %s)",
        tostring(type(winner) == "table" and winner.recipe or "?"), money(best), money(math_max(0, rate)))
end

-- The tooltip's line of a recipe that loses its group's cooldown among its character's learned recipes that are ready
-- (the Craft rows of FM.trade, their profit per craft at the prices now), nil when it wins, has none or is not ready
function FM.CooldownLostLine(craft)
    if type(craft) ~= "table" or not craft.learned then return nil end
    local owner = FM.CooldownOwner(craft)
    if not owner then return nil end
    local entries, mine = {}, nil
    FM.EachCrafterRow(FM.trade and FM.trade.crafts, function(row)
        local c = row.craft
        if type(c) == "table" and c.learned and IsNumber(row.profit) and FM.CooldownOwner(c) == owner then
            entries[#entries + 1] = { craft = c, profit = row.profit }
            if c == craft or c.spell == craft.spell then mine = #entries end
        end
    end)
    local lost = mine and FM.CooldownChoice(entries)[mine]
    if not lost then return nil end
    return FM.CooldownLostText(entries[lost.by].craft, lost.rate, lost.best)
end
