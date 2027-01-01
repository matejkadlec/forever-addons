local _, ns = ...

-- The slash commands of /fem, with /fem debug
local L = ns.L
local COLOR = ns.COLOR
local S = ns.shared

local print = print
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local select = select
local string_format = string.format
local string_lower = string.lower
local table_concat = table.concat
local table_sort = table.sort
local strsplit = strsplit
local strtrim = strtrim

local ADDON_DISPLAY_NAME, SLASH_COMMAND, GetVersion = ns.ADDON_DISPLAY_NAME, ns.SLASH_COMMAND, ns.GetVersion
local ShowValue, BagClass, NormalBags, Money = S.ShowValue, S.BagClass, S.NormalBags, S.Money

-- Mails /fem debug lists (all the inbox can show: it says of each why the last run left it)
local DEBUG_MAILS = ns.MAX_INBOX

--------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------

-- Print the help text (also the bare command): what does something first, then the commands that set an option
local function PrintHelp()
    ns.Print(L.HELP_HEADER)
    local lines = {
        { "", L.HELP_BARE },
        { " on", L.HELP_ON },
        { " off", L.HELP_OFF },
        { " gold", L.HELP_GOLD },
        { " items", L.HELP_ITEMS },
        { " all", L.HELP_ALL },
        { " selected", L.HELP_SELECTED },
        { " pick <n>", L.HELP_PICK },
        { " clear", L.HELP_CLEAR },
        { " stop", L.HELP_STOP },
        { " options", L.HELP_OPTIONS },
        { " keep <n>", L.HELP_KEEP },
        { " stacks <on|off>", L.HELP_STACKS },
        { " refresh <on|off>", L.HELP_REFRESH },
        { " types", L.HELP_TYPES },
        { " type <type> <on|off>", L.HELP_TYPE },
        { " debug", L.HELP_DEBUG },
        { " help", L.HELP_HELP }
    }
    for _, line in ipairs(lines) do
        print(string_format("  %s%s%s %s- %s|r", COLOR.ORANGE, SLASH_COMMAND, line[1], COLOR.YELLOW, line[2]))
    end
end

-- One mail as text (/fem debug); letter: whether it is an empty letter that goes (ns.LetterText)
local function MailText(mail, why, letter)
    local items = {}
    for _, item in ipairs(mail.items) do
        items[#items + 1] = string_format("%s x%d [%d]", tostring(item.name or item.itemID), item.count, item.slot)
    end
    if (mail.unread or 0) > 0 then
        items[#items + 1] = string_format("%d not loaded yet", mail.unread)
    end
    local state = mail.unsafe and "secret, left alone" or (mail.isGM and "GM, left alone")
        or (mail.cod ~= 0 and ("COD " .. ns.FormatMoney(mail.cod) .. ", left alone")) or "usable"
    return string_format("%d. %s | %s | money %s | %s | %s | %s%s%s", mail.index, tostring(mail.sender),
        tostring(mail.subject), ns.FormatMoney(mail.money), #items > 0 and table_concat(items, ", ") or "no items",
        state, ns.KindLabel(mail.kind), ns.IsKindOn(mail.kind) and "" or " (switched off)",
        (why and " | last run: " .. why or "") .. (letter and " | empty letter: " .. letter or ""))
end

-- Why the last run left each mail of the inbox (/fem debug), matched by the mail's identity as the selection does:
-- { [mail] = text }, empty before the first run
local function ReasonsNow(snapshot)
    local reasons = {}
    if not S.lastRun or S.run then
        return reasons
    end
    -- (the days left go down between two inbox lists, by no more than the time since)
    local matched = ns.MatchSelection(S.lastRun.left, snapshot.mails, ns.SELECT_DRIFT + GetTime() - S.lastRun.at)
    for _, mail in ipairs(snapshot.mails) do
        if matched[mail] then
            reasons[mail] = matched[mail].why
        elseif ns.SelectBlock(mail) == nil then
            reasons[mail] = "not in the inbox as it left it"
        end
    end
    return reasons
end

-- The mail types with on / off, as one line (/fem debug)
local function KindsText()
    local parts = {}
    for _, kind in ipairs(ns.KINDS) do
        parts[#parts + 1] = ns.KindLabel(kind) .. " " .. (ns.IsKindOn(kind) and L.ON or L.OFF)
    end
    return table_concat(parts, ", ")
end

-- The room of one stack in the bags for each item the inbox shows ("none": no stack with room; /fem debug)
local function RoomText(snapshot)
    local names, ids = {}, {}
    for _, mail in ipairs(snapshot.mails) do
        for _, attached in ipairs(mail.items) do
            if attached.itemID and not names[attached.itemID] then
                names[attached.itemID] = tostring(attached.name or attached.itemID)
                ids[#ids + 1] = attached.itemID
            end
        end
    end
    if #ids == 0 then
        return "no items"
    end
    table_sort(ids)
    local wanted = {}
    for _, id in ipairs(ids) do
        wanted[id] = true
    end
    local room = ns.StackRoom(wanted)
    local parts = {}
    for _, id in ipairs(ids) do
        parts[#parts + 1] = string_format("%s %s", names[id], (room[id] or 0) > 0 and tostring(room[id]) or "none")
    end
    return table_concat(parts, ", ")
end

-- Every bag slot with what the game reports and whether its free room counts (FRV-656; the reagent bag's own slot
-- too, which never counts; /fem debug)
local function BagsText()
    local api = C_Container
    if not (api and api.GetContainerNumFreeSlots) then
        return "missing"
    end
    local normal = {}
    for _, entry in ipairs(NormalBags()) do
        normal[entry.bag] = true
    end
    local parts = {}
    for bag = BACKPACK_CONTAINER or 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
        local free, family = api.GetContainerNumFreeSlots(bag)
        local classID, subclassID = BagClass(bag)
        parts[#parts + 1] = string_format("%d: %s free, family %s, class %s/%s, %s", bag, ShowValue(free),
            ShowValue(family), tostring(classID), tostring(subclassID), normal[bag] and "counts" or "does not count")
    end
    return table_concat(parts, "; ")
end

local function OnOffText(on)
    return on and L.ON or L.OFF
end

-- Print the state, the inbox as the collection sees it and the last step (for a bug report)
local function PrintDebug()
    local db = ns.GetDB()
    ns.Print(string_format(L.DEBUG_HEADER, ADDON_DISPLAY_NAME, GetVersion()), OnOffText(db.enabled))
    local api = C_Mail or {}
    local pending = api.IsCommandPending and ShowValue(api.IsCommandPending()) or "missing"
    local lines = {
        string_format("state: inbox open %s, Open All running %s, command pending %s, free bag slots %d (keep %d), "
            .. "collecting %s, hint %s, modifier %s", tostring(ns.InboxOpen()), tostring(ns.OpenAllRunning()),
            pending, ns.FreeSlots(), db.keepFree, S.run and S.run.mode or "nothing", tostring(db.hint),
            ShowValue(GetModifiedClick and GetModifiedClick("MAILAUTOLOOTTOGGLE"))),
        string_format("options (%s): top up stacks %s, wait for the next mails %s; when the mailbox opens: items %s, "
            .. "gold %s; delete empty letters %s; selection boxes %s, right-click %s, end sound %s, pick button %s (%s)",
            db == ns.settings.saved and "All characters" or "the character's own", OnOffText(db.stacks),
            OnOffText(db.refresh), OnOffText(db.autoItems), OnOffText(db.autoGold), OnOffText(db.deleteLetters),
            OnOffText(db.selectBoxes), db.rightClick, OnOffText(db.endSound),
            OnOffText(db.pickButton), ns.PicksBlocked() or "picks there"),
        "bags: " .. BagsText(),
        ns.RecipientDebug and ns.RecipientDebug() or "recipients: missing",
        "mail types: " .. KindsText(),
        "last step: " .. (S.lastStep or "none"),
        "last run: " .. (S.lastLine or "none"),
        "its answers: " .. (S.lastRun and S.lastRun.answers or "none"),
        "empty letters: " .. (S.lastLetters or "none deleted")
    }
    if S.run then
        lines[#lines + 1] = string_format("this run: %d steps, %s and %d items (%d into stacks) from %d mails, %d "
            .. "inbox lists, money since its start %s%s", S.run.steps, ns.FormatMoney(S.run.gold), S.run.items, S.run.stacked,
            S.run.mails, S.run.lists, ns.FormatMoney(Money() - (S.run.moneyStart or 0)),
            S.run.netted and ", stack rule off (safety net)" or "")
        if S.run.waiting then
            lines[#lines + 1] = string_format("waiting for the next inbox list: %d s so far (wait %d s, stops at %d s), "
                .. "CheckInbox %s", GetTime() - S.run.waiting.start, S.run.waiting.seconds,
                S.run.waiting.seconds + ns.REFRESH_GRACE, S.run.waiting.checked and "sent" or "not sent")
        end
    end
    if ns.InboxOpen() then
        local snapshot = ns.ReadInbox()
        local canCheck, seconds = "missing", nil
        if api.CanCheckInbox then
            canCheck, seconds = api.CanCheckInbox()
        end
        lines[#lines + 1] = string_format("inbox: %d mails shown (numItems), %d on the server (totalItems), "
            .. "CanCheckInbox %s (%s s)", snapshot.shown, snapshot.total, ShowValue(canCheck), ShowValue(seconds))
        lines[#lines + 1] = "stack room: " .. RoomText(snapshot)
        -- the selection (FRV-352), each entry with the mail it matches now
        if ns.SelectionLines then
            for _, line in ipairs(ns.SelectionLines(snapshot)) do
                lines[#lines + 1] = line
            end
        end
        local reasons = ReasonsNow(snapshot)
        for index, mail in ipairs(snapshot.mails) do
            if index > DEBUG_MAILS then
                lines[#lines + 1] = string_format("... %d more", snapshot.shown - DEBUG_MAILS)
                break
            end
            lines[#lines + 1] = MailText(mail, reasons[mail], ns.LetterText(index))
        end
    else
        lines[#lines + 1] = "inbox: not open"
    end
    for _, line in ipairs(lines) do
        print("  " .. COLOR.YELLOW .. line .. "|r")
    end
end

local function EnableAddon()
    ns.SetAddonEnabled(true)
end

local function DisableAddon()
    ns.SetAddonEnabled(false)
end

local function CollectGold()
    ns.Start("gold")
end

local function CollectItems()
    ns.Start("items")
end

local function CollectAll()
    ns.Start("all")
end

local function CollectSelected()
    ns.Start("selected")
end

-- /fem pick <n>: the items the pick of that number on Free Market's Picks tab needs, /fem pick all: those of every pick
local function CollectPick(value)
    local rank = value:match("^%d+$") and tonumber(value)
    if not rank and value ~= "all" then
        ns.PrintError(string_format(L.ERROR_INVALID_VALUE, value, "pick", L.ERROR_PICK_RANGE))
        return
    end
    ns.StartPick(rank or nil)
end

-- /fem clear: the selection emptied
local function ClearCommand()
    local count = ns.ClearSelection and ns.ClearSelection() or 0
    if count > 0 then
        ns.Print(string_format(L.SELECTION_CLEARED, count, count == 1 and L.MAIL or L.MAILS))
    else
        ns.Print(L.NOTHING_SELECTED)
    end
end

local function StopCommand()
    if not ns.Stop("stopped") then
        ns.Print(L.NOT_RUNNING)
    end
end

local function KeepCommand(value)
    if not ns.SetKeep(value) then
        ns.PrintError(string_format(L.ERROR_INVALID_VALUE, value, "keep", L.ERROR_KEEP_RANGE))
        return
    end
    ns.Print(L.KEEP_SET, tostring(ns.GetDB().keepFree))
end

-- "on" -> true, "off" -> false, anything else nil
local function OnOff(value)
    if value == "on" then
        return true
    elseif value == "off" then
        return false
    end
    return nil
end

-- /fem stacks <on|off> and /fem refresh <on|off>: a boolean option
local function OptionCommand(key, subcommand, setText)
    return function(value)
        local on = OnOff(value)
        if on == nil then
            ns.PrintError(string_format(L.ERROR_INVALID_VALUE, value, subcommand, L.ERROR_ON_OFF))
            return
        end
        ns.SetOption(key, on)
        ns.Print(setText, on and L.ON or L.OFF)
    end
end

-- /fem types: every mail type with on / off
local function TypesCommand()
    ns.Print(L.TYPES_HEADER)
    for _, kind in ipairs(ns.KINDS) do
        print(string_format("  %s%s %s- %s: %s%s|r", COLOR.ORANGE, kind, COLOR.YELLOW, ns.KindLabel(kind), COLOR.ORANGE,
            ns.IsKindOn(kind) and L.ON or L.OFF))
    end
end

-- /fem type <type> <on|off>
local function TypeCommand(rawArgs)
    local kind, value = strsplit(" ", rawArgs)
    local known = false
    for _, name in ipairs(ns.KINDS) do
        if name == kind then
            known = true
        end
    end
    if not known then
        ns.PrintError(string_format(L.ERROR_INVALID_VALUE, kind, "type", L.ERROR_TYPE_NAME))
        return
    end
    local on = OnOff(value)
    if on == nil then
        ns.PrintError(string_format(L.ERROR_INVALID_VALUE, value, "type", L.ERROR_ON_OFF))
        return
    end
    ns.SetKind(kind, on)
    ns.Print(string_format(L.TYPE_SET, ns.KindLabel(kind)), on and L.ON or L.OFF)
end

local function OpenOptions()
    if ns.OpenSettings then
        ns.OpenSettings()
    end
end

local SUBCOMMANDS = {
    ["on"] = { handler = EnableAddon, args = 0 },
    ["off"] = { handler = DisableAddon, args = 0 },
    ["gold"] = { handler = CollectGold, args = 0 },
    ["items"] = { handler = CollectItems, args = 0 },
    ["all"] = { handler = CollectAll, args = 0 },
    ["selected"] = { handler = CollectSelected, args = 0 },
    ["pick"] = { handler = CollectPick, args = 1 },
    ["clear"] = { handler = ClearCommand, args = 0 },
    ["stop"] = { handler = StopCommand, args = 0 },
    ["keep"] = { handler = KeepCommand, args = 1 },
    ["stacks"] = { handler = OptionCommand("stacks", "stacks", L.STACKS_SET), args = 1 },
    ["refresh"] = { handler = OptionCommand("refresh", "refresh", L.REFRESH_SET), args = 1 },
    ["types"] = { handler = TypesCommand, args = 0 },
    ["type"] = { handler = TypeCommand, args = 2 },
    ["options"] = { handler = OpenOptions, args = 0 },
    ["debug"] = { handler = PrintDebug, args = 0 },
    ["help"] = { handler = PrintHelp, args = 0 }
}

-- /fem: without a subcommand it shows the help
SLASH_FEM1 = SLASH_COMMAND
SlashCmdList["FEM"] = function(msg)
    if not ns.settings then
        return
    end
    local normalizedMsg = string_lower(strtrim(msg or ""))
    if normalizedMsg == "" then
        PrintHelp()
        return
    end

    local subcommand, rawArgs = strsplit(" ", normalizedMsg, 2)
    local command = SUBCOMMANDS[subcommand]
    rawArgs = strtrim(rawArgs or "")

    if not command then
        ns.PrintError(string_format(L.ERROR_UNKNOWN_COMMAND, subcommand, SLASH_COMMAND))
        return
    end

    local argCount = rawArgs == "" and 0 or select("#", strsplit(" ", rawArgs))
    if argCount ~= command.args then
        ns.PrintError(string_format(L.ERROR_ARGUMENT_COUNT, subcommand, tostring(command.args)))
        return
    end

    command.handler(rawArgs)
end
