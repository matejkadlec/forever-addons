local _, FM = ...

-- When what you hold is read (FRV-1217; until 1.248.3 at the end of scan/Worth.lua): your bank and mailbox are saved and a
-- reading is taken (FM.RecordWorth) as their windows close, after a login, every 15 minutes and at the logout.
--   * never in a fight, the logout's aside: the readings that came due meanwhile are one at its end
--   * the first one after a login finds nothing kept from before: until 1.248.3 it was one frame of 0.5 to 1 s, 40 s after
--     every login. What it reads is now made ready in pieces first (FM.InPieces, core/Timing.lua), at the frame's budget and
--     behind a pass that runs. The reading itself stays one look at one moment, and its numbers are the same

local next = next
local ipairs = ipairs
local pcall = pcall

local SaveBank, SaveMailbox, NoteArrived = FM.WorthParts.SaveBank, FM.WorthParts.SaveMailbox, FM.WorthParts.NoteArrived

local forced = false -- one of the readings that wait counts within 10 minutes of the last one too

-- A reading now, or one after the fight
function FM.ReadWorth(force)
    forced = forced or force or false
    FM.AfterFight("worth", function()
        local all = forced
        forced = false
        FM.RecordWorth(all)
    end)
end

local function Later(force)
    C_Timer.After(1, function() FM.ReadWorth(force) end)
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

---------------------------------------------------------------- the first reading after a login

local HOLD = 1 -- seconds until a held piece is looked at again

-- A piece waits in a fight, for a scan or an import, and behind the marketplace's pass and the Items tab's: their frames
-- have their own work
local function Waits()
    if FM.DatabaseHeld and FM.DatabaseHeld() or FM.DatabaseBusy and FM.DatabaseBusy() then return HOLD end
    return true
end

-- What the reading reads, each kept by its own file for whoever asks next, one after the other
local function MakeReady()
    local r, char = FM.R(), FM.PlayerName()
    if FM.BuildSources and not FM.sources then FM.BuildSources(FM.PieceBreak) end -- the recipes and vendors
    FM.PieceBreak(true)
    if FM.PostDepositKnown then FM.PostDepositKnown(r, 1, FM.PieceBreak) end
    FM.PieceBreak(true)
    FM.LineOwner(r, FM.Now(), FM.PieceBreak)
    FM.PieceBreak(true)
    if FM.BasisBookAhead then
        FM.BasisBookAhead(r, char)
        FM.PieceBreak(true)
        FM.BasisBookAhead(r, nil)
        FM.PieceBreak(true)
    end
    -- what the first item tooltip would build: what became of your posts (trade/Units.lua) and your pools
    local item = FM.BagIndex and next(FM.BagIndex())
    if item and FM.UnitsOut then FM.UnitsOut(tostring(item)) end
    FM.PieceBreak(true)
    if item and FM.CostInfo then FM.CostInfo(tostring(item)) end
    FM.PieceBreak(true) -- the reading in a frame of its own
end

local function FirstReading()
    FM.InPieces(MakeReady, Waits, function() FM.ReadWorth(true) end)
end

FM.On("PLAYER_LOGIN", function()
    FM.R().money = nil -- the hourly money log of 1.15.0-1.15.1 (the Realized result needs none)
    C_Timer.After(40, FirstReading)
    C_Timer.NewTicker(900, function() FM.ReadWorth(false) end)
end)
