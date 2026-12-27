local _, FM = ...

-- Your gold log: R.gold "t,char,copper" and R.goldLast[char] = { t, copper }, the last of it of each character, which the
-- Profit tab, /ffm chars and Picks' gold of all characters read while that character is not logged in. Out of
-- scan/Ledger.lua (FRV-913), whose login records the first line of a session

local Enc = FM.Enc
local table_concat = table.concat
local type = type

-- force: record even when unchanged (scan moments); otherwise only changes, at most every 10 minutes; atLogout =
-- the record at logout
function FM.RecordGold(force, atLogout)
    if not GetMoney then return end
    local money = GetMoney()
    if type(money) ~= "number" or FM.IsSecret(money) then return end
    -- right after login GetMoney() can still answer 0, and at logout it does (the maintainer's gold log ended every
    -- session with a 0, FRV-106): the gold recorded before stays
    if money == 0 and (atLogout or (FM.loginAt and FM.Now() - FM.loginAt < 30)) then return end
    local r = FM.R()
    r.goldLast = type(r.goldLast) == "table" and r.goldLast or {}
    local char = FM.PlayerName()
    local last = r.goldLast[char]
    local now = FM.Now()
    if not force and last and (last.copper == money or now - last.t < 600) then return end
    r.goldLast[char] = { t = now, copper = money }
    FM.Log("gold", table_concat({ FM.Stamp(now), char, Enc(money) }, ","), FM.LIMITS.goldMax)
end

FM.On("MAIL_CLOSED", function() FM.RecordGold(false) end)
FM.On("AUCTION_HOUSE_CLOSED", function() FM.RecordGold(false) end)
FM.On("PLAYER_LOGOUT", function() FM.RecordGold(false, true) end)
