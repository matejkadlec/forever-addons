local _, ns = ...

-- "Automatically delete empty letters" (FRV-1259, off by default): a letter the game sent that holds no gold and no item
-- goes by itself, once a collection has ended or when there is nothing to collect. ns.LetterBlock is the rule, without
-- game calls; the rest reads the inbox and makes one delete call per step from the engine's OnUpdate (Collect.lua).
-- Whatever is hidden or cannot be told stays. While a mail is open nothing is deleted: Blizzard keeps the open mail as
-- an index (InboxFrame.openMailID), and a mail that leaves above it would put its next click onto another mail.

local L = ns.L
local S = ns.shared

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local tostring = tostring
local string_format = string.format
local table_concat = table.concat
local math_huge = math.huge

local IsSecret = ns.IsSecret
local Num, Str = S.Num, S.Str

-- Seconds a letter has to look empty before it goes (its header may name no items while the game still loads the list)
local SETTLE = 1
-- Seconds between two looks while a mail is open
local OPEN_POLL = 0.5

-- The game blocked the call in this session: it is not tried again
local blocked = false

--------------------------------------------------------------------------------
-- The rule (no game calls)
--------------------------------------------------------------------------------

-- Why a letter stays, nil when it may go. letter: { sender, subject, money, cod, items, daysLeft, returned, canReply, isGM,
-- kind, invoice, canDelete, canReport } as the game gave them, hidden = true when one of them was secret or the sender's name
-- not loaded yet; own: the names of the player's characters (ns.IsOwnName), nil when they are not known
function ns.LetterBlock(letter, own)
    if letter.hidden or type(letter.sender) ~= "string" or letter.sender == "" or type(letter.subject) ~= "string"
        or type(letter.daysLeft) ~= "number" or type(letter.money) ~= "number" or type(letter.cod) ~= "number" then
        return "unreadable"
    end
    if letter.money ~= 0 or letter.cod ~= 0 or (letter.items ~= nil and letter.items ~= 0) then
        return "holds something"
    end
    if letter.isGM then
        return "from a GM"
    end
    if letter.returned then
        return "returned"
    end
    if letter.kind ~= "other" or letter.invoice ~= nil then
        return "from the Auction House"
    end
    -- only a clear "no" to both: a mail one can answer or report comes from a player
    if letter.canReply ~= false or letter.canReport then
        return "from a player"
    end
    if not own or ns.IsOwnName(own, letter.sender) then
        return "maybe from your own character"
    end
    if letter.canDelete ~= true then
        return "cannot be deleted"
    end
    return nil
end

-- The chat line: how many letters went and who sent them, and why it stopped early (nil: it did not)
function ns.LettersLine(count, senders, reason)
    local line = L.LETTERS_NONE
    if count > 0 then
        line = string_format(count == 1 and L.LETTERS_ONE or L.LETTERS_MANY, ns.Value(count),
            ns.Value(table_concat(senders, ", ")))
    end
    if reason then
        line = line .. ", " .. string_format(L.STOPPED, reason)
    end
    return line .. "."
end

--------------------------------------------------------------------------------
-- Reading the inbox
--------------------------------------------------------------------------------

-- A pending sale by its subject ("Sale Pending: ..."): it holds nothing yet, and its invoice may come later than its header
local pendingPattern
local function IsPendingSale(subject)
    pendingPattern = pendingPattern or ns.PatternFromFormat(AUCTION_INVOICE_MAIL_SUBJECT)
    return pendingPattern ~= nil and type(subject) == "string" and subject:match(pendingPattern) ~= nil
end

-- The mail at an index with everything the rule asks for
local function ReadLetter(index)
    local _, _, sender, subject, money, cod, daysLeft, items, _, returned, _, canReply, isGM = GetInboxHeaderInfo(index)
    local invoice = GetInboxInvoiceInfo(index)
    local canDelete = InboxItemCanDelete(index)
    local canReport = CanComplainInboxItem and CanComplainInboxItem(index)
    if IsSecret(sender) or IsSecret(subject) or IsSecret(money) or IsSecret(cod) or IsSecret(daysLeft) or IsSecret(items)
        or IsSecret(returned) or IsSecret(canReply) or IsSecret(isGM) or IsSecret(invoice) or IsSecret(canDelete)
        or IsSecret(canReport) or sender == UNKNOWN then
        return { index = index, hidden = true }
    end
    return { index = index, sender = sender, subject = subject, money = money, cod = cod, daysLeft = daysLeft,
        items = items, returned = returned, canReply = canReply, isGM = isGM, invoice = invoice, canDelete = canDelete,
        canReport = canReport,
        kind = IsPendingSale(subject) and "sold" or ns.KindOf(invoice, Str(subject), S.SubjectPatterns()) }
end

-- Every mail the inbox shows, read for the rule, and whether its list is in transit
local function ReadLetters()
    local shown, total = GetInboxNumItems()
    shown = Num(shown) or 0
    local letters = {}
    for index = 1, shown do
        letters[index] = ReadLetter(index)
    end
    return letters, shown == 0 and (Num(total) or 0) > 0
end

-- The mails of one sender and subject, whatever they hold: a new inbox list changes only their days left
local function MailKey(letter)
    return tostring(letter.sender) .. "\n" .. tostring(letter.subject)
end

local function CountKey(letters, key)
    local count = 0
    for _, letter in ipairs(letters) do
        if not letter.hidden and MailKey(letter) == key then
            count = count + 1
        end
    end
    return count
end

-- A mail is open on the screen. The frame alone tells: Blizzard leaves InboxFrame.openMailID as it was when the mail it
-- names is past the end of the list at the closing (OpenMailMixin:OnHide)
local function MailOpen()
    return OpenMailFrame ~= nil and OpenMailFrame:IsShown() == true
end

-- Why the mail at an index stays, "goes" for an empty letter, nil for a mail that holds something (/fem debug)
function ns.LetterText(index)
    local letter = ReadLetter(index)
    local why = ns.LetterBlock(letter, {})
    if why == "holds something" then
        return nil
    end
    why = why or ns.LetterBlock(letter, ns.OwnNames())
    return why and ("stays, " .. why) or "goes"
end

--------------------------------------------------------------------------------
-- Deleting, one letter per step
--------------------------------------------------------------------------------

-- S.letters, from the opening of the mailbox or the end of a collection until the mailbox closes or the player stops it:
--   { nextLook = when it looks at the inbox again (nil: once a new inbox list comes), active = a letter is being deleted (the
--   arrow is a stop sign), last = the call that waits for its effect { key, count, sender, at }, seen = { [letter] = { at,
--   count } } since when it looks empty, kept = { [mail key] = true } what a call did not remove, own = the names
--   of your characters, count, senders }
S.letters = nil

local function IsOn()
    return not blocked and ns.IsEnabled() and ns.GetDB().deleteLetters
end

-- True while letters are being deleted (the arrow shows the stop sign)
function ns.IsClearing()
    return S.letters ~= nil and S.letters.active == true
end

-- True while there is a next look to wait for (the engine's OnUpdate goes on)
function ns.LettersAwake()
    return S.letters ~= nil and S.letters.nextLook ~= nil
end

local function SetActive(on)
    if S.letters.active ~= on then
        S.letters.active = on
        S.RefreshButton()
    end
end

-- Say what went since the last line
local function Report(reason)
    local letters = S.letters
    if letters.count > 0 or reason then
        S.lastLetters = ns.LettersLine(letters.count, letters.senders, reason)
        ns.Print(S.lastLetters)
    end
    letters.count, letters.senders = 0, {}
end

-- The mailbox opened, or a collection ended: look for empty letters
function ns.ArmLetters()
    if not IsOn() then
        S.letters = nil
        return
    end
    S.letters = S.letters or { active = false, seen = {}, kept = {}, count = 0, senders = {} }
    S.letters.nextLook = GetTime()
    S.SetTicking(true)
end

-- A new inbox list came
function ns.LettersUpdated()
    if S.letters and not S.letters.nextLook and not S.run then
        ns.ArmLetters()
    end
end

-- The last call's letter left the inbox: count it. Returns false while it is still listed
local function CountLast(mails)
    local letters, last = S.letters, S.letters.last
    if CountKey(mails, last.key) >= last.count then
        return false
    end
    letters.last = nil
    letters.count = letters.count + 1
    for _, sender in ipairs(letters.senders) do
        if sender == last.sender then
            return true
        end
    end
    letters.senders[#letters.senders + 1] = last.sender
    return true
end

-- A collection starts: it goes first, what went so far is told once it has ended
function ns.PauseLetters()
    if not S.letters then
        return
    end
    if S.letters.last then
        CountLast((ReadLetters()))
        S.letters.last = nil
    end
    S.letters.active = false
end

-- Stop for the rest of the visit (the reasons of ns.Stop; none: the setting was switched off); true when letters were being
-- deleted
function ns.EndLetters(reason)
    local letters = S.letters
    if not letters then
        return false
    end
    if letters.last and ns.InboxOpen() then
        CountLast((ReadLetters()))
    end
    if reason == "blocked" and letters.active then
        blocked = true
    end
    local active = letters.active
    Report(active and reason and S.STOP_TEXTS[reason] or nil)
    S.letters = nil
    if active then
        S.RefreshButton()
    end
    return active
end

-- The first letter that looked empty for long enough, else when the next one will have
local function NextLetter(mails, own, now)
    local letters = S.letters
    local counts, keys = {}, {}
    for _, letter in ipairs(mails) do
        if ns.LetterBlock(letter, own) == nil and not letters.kept[MailKey(letter)] then
            local key = MailKey(letter) .. "\n" .. letter.daysLeft
            keys[letter] = key
            counts[key] = (counts[key] or 0) + 1
        end
    end
    -- (one more of the same: which of them is the new one is not known, so all wait)
    for key, count in pairs(counts) do
        local seen = letters.seen[key]
        if not seen or count > seen.count then
            letters.seen[key] = { at = now, count = count }
        else
            seen.count = count
        end
    end
    for key in pairs(letters.seen) do
        if not counts[key] then
            letters.seen[key] = nil
        end
    end
    local soonest
    for _, letter in ipairs(mails) do
        local at = keys[letter] and letters.seen[keys[letter]].at + SETTLE
        if at and at <= now then
            return letter
        elseif at and (not soonest or at < soonest) then
            soonest = at
        end
    end
    return nil, soonest
end

-- Delete one letter, read again from the very index right before the call
local function Delete(letter, mails, own, now)
    local letters = S.letters
    local again = ReadLetter(letter.index)
    if ns.LetterBlock(again, own) ~= nil or MailKey(again) ~= MailKey(letter) or again.daysLeft ~= letter.daysLeft then
        S.lastStep = "not deleted: the mail at index " .. letter.index .. " changed before the call"
        letters.nextLook = now + S.STEP_DELAY
        return
    end
    letters.last = { key = MailKey(letter), count = CountKey(mails, MailKey(letter)), sender = letter.sender, at = now }
    letters.nextLook = now + S.STEP_DELAY
    SetActive(true)
    -- the global by name at the time of the call, as every take (Collect.lua): hooks of other AddOns see it
    local ok, err = pcall(_G.DeleteInboxItem, letter.index)
    S.lastStep = string_format("deleted the empty letter at index %d from %s%s", letter.index, letter.sender,
        ok and ", called" or (", failed: " .. tostring(err)))
    -- (an ADDON_ACTION_BLOCKED during the call may have ended it already)
    if not ok and S.letters then
        ns.EndLetters("error")
    end
end

-- One look, from the engine's OnUpdate while no collection runs
function ns.LettersStep(now)
    local letters = S.letters
    if now < (letters.nextLook or math_huge) then
        return
    end
    if not IsOn() then
        ns.EndLetters()
        return
    end
    if ns.OpenAllRunning() then
        ns.EndLetters("openAll")
        return
    end
    letters.nextLook = now + S.LATE_POLL
    -- what waits to be collected by itself goes first
    if not ns.InboxOpen() or (S.auto and not S.auto.looked) then
        return
    end
    local last = letters.last
    if ns.CommandPending() then
        if last and now - last.at >= S.ANSWER_TIMEOUT then
            ns.EndLetters("timeout")
        end
        return
    end
    if not last and MailOpen() then
        SetActive(false)
        Report()
        letters.nextLook = now + OPEN_POLL
        return
    end
    local mails, inTransit = ReadLetters()
    if last then
        if inTransit and now - last.at < S.ANSWER_TIMEOUT then
            return
        end
        if inTransit then
            letters.last = nil
        elseif not CountLast(mails) then
            -- answered, but still listed: it gets a moment, and no second call in this visit
            if now - last.at < ns.LATE_WAIT then
                return
            end
            letters.kept[last.key], letters.last = true, nil
            S.lastStep = "the empty letter from " .. last.sender .. " is still in the inbox after the call"
        end
        if MailOpen() then
            return
        end
    end
    -- (the names are asked for only once a letter needs them)
    for _, letter in ipairs(letters.own and {} or mails) do
        if ns.LetterBlock(letter, {}) == nil then
            letters.own = ns.OwnNames()
            break
        end
    end
    local letter, soonest = NextLetter(mails, letters.own, now)
    if letter then
        Delete(letter, mails, letters.own, now)
    else
        -- none now: the next inbox list wakes it again
        SetActive(false)
        Report()
        letters.nextLook = soonest
    end
end
