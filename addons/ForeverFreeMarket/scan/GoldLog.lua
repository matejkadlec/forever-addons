local _, FM = ...

-- Your gold log: R.gold "t,char,copper" and R.goldLast[char] = { t, copper }, the last of it of each character, which the
-- Profit tab, /ffm chars and Picks' gold of all characters read while that character is not logged in. Out of
-- scan/Ledger.lua (FRV-913), whose login records the first line of a session

local Enc = FM.Enc
local table_concat = table.concat
local tonumber = tonumber
local type = type

local ZERO_WAIT = 5 -- seconds a gold of 0 has to stand before it counts as yours
local told -- the last gold the client told of the logged-in character this session

local function Money()
    local money = GetMoney and GetMoney()
    if type(money) ~= "number" or FM.IsSecret(money) then return nil end
    if money ~= 0 then told = money end
    return money
end

-- At logout GetMoney() answers 0 (the maintainer's gold log ended every session with a 0, FRV-106): the last gold the
-- client told is what you log out with, without one the gold recorded before; nil for neither. Until 1.245.14 it was
-- the gold recorded before, up to a whole session old (FRV-913)
function FM.GoldAtLogout()
    if told then return told end
    local r = FM.R()
    local last = type(r.goldLast) == "table" and r.goldLast[FM.PlayerName()]
    return type(last) == "table" and tonumber(last.copper) or nil
end

-- force: record even when unchanged (scan moments); otherwise only changes, at most every 10 minutes; atLogout =
-- the record at logout: a gold that changed since the last one, however short ago
function FM.RecordGold(force, atLogout)
    local money = Money()
    if atLogout then
        if not money or money == 0 then money = told end
    elseif money == 0 and (told and told ~= 0 or FM.loginAt and FM.Now() - FM.loginAt < 30) then
        return -- right after login GetMoney() can still answer 0; later a 0 counts once it stood (PLAYER_MONEY below)
    end
    if not money then return end
    local r = FM.R()
    r.goldLast = type(r.goldLast) == "table" and r.goldLast or {}
    local char = FM.PlayerName()
    local last = r.goldLast[char]
    local now = FM.Now()
    local same = last and last.copper == money
    if atLogout then
        if same then return end
    elseif not force and last and (same or now - last.t < 600) then
        return
    end
    r.goldLast[char] = { t = now, copper = money }
    FM.Log("gold", table_concat({ FM.Stamp(now), char, Enc(money) }, ","), FM.LIMITS.goldMax)
end

-- What the client tells is kept for the logout. A 0 is either yours (all of it mailed or spent) or the client's answer while
-- the character logs out: no timer runs after that, so one that still stands ZERO_WAIT later is yours
FM.On("PLAYER_MONEY", function()
    if Money() ~= 0 or not told or told == 0 then return end
    C_Timer.After(ZERO_WAIT, function()
        if Money() ~= 0 or told == 0 then return end
        told = 0
        FM.RecordGold(false)
    end)
end)
FM.On("MAIL_CLOSED", function() FM.RecordGold(false) end)
FM.On("AUCTION_HOUSE_CLOSED", function() FM.RecordGold(false) end)
FM.On("PLAYER_LOGOUT", function() FM.RecordGold(false, true) end)
