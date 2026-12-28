local _, FM = ...

-- When what you hold is read (FRV-1217; until 1.248.3 at the end of scan/Worth.lua): your bank and mailbox are saved and a
-- reading is taken (FM.RecordWorth) as their windows close, after a login, every 15 minutes and at the logout.

local next = next
local ipairs = ipairs
local pcall = pcall

local SaveBank, SaveMailbox, NoteArrived = FM.WorthParts.SaveBank, FM.WorthParts.SaveMailbox, FM.WorthParts.NoteArrived

local function Later(force)
    C_Timer.After(1, function() FM.RecordWorth(force) end)
end

FM.On("BANKFRAME_CLOSED", function()
    SaveBank()
    Later(true)
end)
local mailPending = false
local mailOpen, mailOpenSeen = false, false -- the mailbox is open; an update since the last save came while it was
FM.On("MAIL_SHOW", function() mailOpen = true end)
FM.On("MAIL_CLOSED", function() mailOpen = false end)
FM.On("MAIL_INBOX_UPDATE", function()
    mailOpenSeen = mailOpenSeen or mailOpen
    local noted, why = pcall(NoteArrived)
    if not noted and geterrorhandler then geterrorhandler()(why) end
    if mailPending then return end
    mailPending = true
    C_Timer.After(1, function()
        mailPending = false
        local open = mailOpenSeen or mailOpen
        mailOpenSeen = false
        local ok, err = pcall(SaveMailbox, open)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end)
end)
-- gold and items move together at these windows: a reading right after keeps them in step
for _, event in ipairs({ "MAIL_CLOSED", "AUCTION_HOUSE_CLOSED", "MERCHANT_CLOSED", "TRADE_CLOSED" }) do
    FM.On(event, function() Later(true) end)
end
-- at logout the bags' containers may be gone already: a reading without any bag item would miss what they hold, a
-- dip until the next login (FRV-73), so it is left out
FM.On("PLAYER_LOGOUT", function()
    pcall(function()
        if FM.BagIndex and next(FM.BagIndex()) == nil then return end
        FM.RecordWorth(true, true)
    end)
end)
FM.On("PLAYER_LOGIN", function()
    FM.R().money = nil -- the hourly money log of 1.15.0-1.15.1 (the Realized result needs none)
    C_Timer.After(40, function() FM.RecordWorth(true) end)
    C_Timer.NewTicker(900, function() FM.RecordWorth(false) end)
end)
