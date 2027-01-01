local _, FM = ...

-- Your characters on this realm and faction (FRV-35): who they are, what each one holds where, and one reader for
-- the stock of the others. Every reading is per character key (FM.PlayerName, core/Player.lua) in the realm bucket:
--   * R.charInfo[key] = { guid, full = "First Surname", class, seen } (the key's character, since 1.23); level since
--     1.99 (FRV-12) and specs (the spells of its specializations, { 9787, 17039 }, {} for none) since 1.161 (FRV-536):
--     what its recipes are read with while another character is logged in. Until 1.161 lwSpec (Leatherworking's alone,
--     by its short name, "" for none), still read for a character that has not logged in since (FM.SavedSpecs); mining
--     (its Mining skill, cap and the smelts it knows: { skill, max, known = { spell, ... }, t }) since 1.150 (FRV-537,
--     trade/Mining.lua), nil for a character without Mining; map (the zone's map it was last in, at login, logout and
--     every zone change, FM.PlayerZoneMap) since 1.164 (FRV-622): which of them makes a pick (trade/Crafters.lua)
--     listed (true) since 1.171 (FRV-631): the client's own list of your characters had it once
--   * R.bags[key] = "t|id:all:free,..." the bags at logout and after bag changes (at most every few minutes)
--   * R.bank[key], R.mailbox[key], R.mailboxFull[key] and R.mailboxLate[key] (scan/worth/), R.owned[key] (scan/Ledger.lua), R.goldLast[key]
--   * R.accountBank = "t|id:all:free,..." the account bank, once per realm bucket, while Blizzard lets you view it, and
--     R.accountGear = "t|key/variant,..." the gear in it with its suffixes (FRV-206, the Upgrades tab)
--   * R.gearBank[key] = "t|key/variant,..." the gear in the character's bank (trade/sources/Owned.lua, FRV-206)
--   * R.windowRecipes[key] = { [name] = recipeID } the recipes its profession window listed as learned that
--     ForeverArtisan does not (trade/sources/Changes.lua, FRV-208)
--   * R.windowCrafts[key] = { [name] = { id, item, makes, line, prof, reagents = { "key:n", ... } } } of them the ones in
--     no list of recipes at all, as the window's schematic has them (trade/sources/Changes.lua, FRV-638)
--   * R.sent[key] = { "t|id:count,...", ... } the items of the mails your other characters sent to the key's
--     character, until it reads its mailbox (1.24, FRV-37)
--   * R.mailed[key] = { "t|id:count,...", ... } the items of the mails the key's character sent to another of yours,
--     kept (the newest MAILED_MAX): in that character's own Profit view a unit it mailed keeps the rule of every
--     purchase, also with "Ignore non-profit purchases" (1.130, FRV-467, trade/Performance.lua)
-- FM.Owned (trade/sources/Owned.lua) stays the logged-in character, live; the reader never counts it.

local Enc, Dec = FM.Enc, FM.Dec
local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local math_max = math.max
local table_sort = table.sort
local table_concat = table.concat
local table_remove = table.remove
local string_lower = string.lower

local BAGS_GAP = 180 -- seconds: bag changes are saved at most this often (and always at logout)
local SENT_MAX = 200 -- mails on their way kept per character (reading its mailbox drops them)
local MAILED_MAX = 1000 -- mails to your other characters kept per sender (R.mailed)

-- "t|id:all:free,..." of an index [itemID] = { all, free }
local function Encode(index)
    local parts = {}
    for id, e in pairs(index) do parts[#parts + 1] = Enc(id) .. ":" .. Enc(e.all) .. ":" .. Enc(e.free) end
    table_sort(parts)
    return FM.Stamp() .. "|" .. table_concat(parts, ",")
end

-- The time and the entries of a saved reading: "t|..." (bags, bank, account bank) or "t|money|..." (mailbox)
local function Reading(text, mail)
    if type(text) ~= "string" then return nil end
    local stamp, rest
    if mail then
        stamp, rest = text:match("^(%w*)|%w*|(.*)$")
    else
        stamp, rest = text:match("^(%w*)|(.*)$")
    end
    return FM.Unstamp(stamp), rest
end

-- Calls fn(id, all, free) for the entries of a reading (free = all where the reading keeps none: the mailbox)
local function EachEntry(list, fn)
    for entry in (list or ""):gmatch("[^,]+") do
        local id, a, b = entry:match("^(%w+):(%w+):?(%w*)$")
        id, a, b = Dec(id), Dec(a), Dec(b)
        if id and a then fn(id, a, b or a) end
    end
end

---------------------------------------------------------------- the logged-in character

-- The logged-in character's record and key; nil until its GUID is known (only then is the key its own: a second
-- character with the same first name would otherwise write into the first one's record)
local function Info()
    local guid = FM.PlayerGUID()
    if not guid then return nil end
    local r = FM.R()
    local key = FM.PlayerName()
    local info = r.charInfo[key]
    if type(info) ~= "table" or info.guid ~= guid then return nil end
    return info, key
end

-- Who the logged-in character is and when it was last seen
local function Touch()
    local info = Info()
    if not info then return end
    info.full = FM.PlayerFullName() or info.full
    -- "a and f()" would keep only f's first return: the class file is the second
    local class
    if UnitClass then _, class = UnitClass("player") end
    if not FM.IsSecret(class) and type(class) == "string" then info.class = class end
    -- its level and specializations, for its recipes while another character is logged in (FRV-12, FRV-536)
    info.level = FM.PlayerLevel() or info.level
    if FM.SettledSpecs then info.specs = select(2, FM.SettledSpecs()) end -- (never a reading taken while the spells load, FRV-633)
    -- its Mining skill and smelts, for its smelts while another character is logged in (FRV-537); kept while the
    -- client does not answer
    if FM.MiningRead then
        local mining = FM.MiningRead()
        if mining ~= nil then info.mining = mining or nil end
    end
    -- where it is, for the order of the characters a pick names (FRV-622); kept while the client does not answer
    if FM.PlayerZoneMap then info.map = FM.PlayerZoneMap() or info.map end
    info.seen = FM.Now()
end

-- The zone changed (trade/Places.lua): where the logged-in character is
function FM.CharacterMoved(map)
    local info = type(map) == "number" and Info()
    if info then info.map = map end
end

-- A full name belongs to one character of a realm at a time (both names are checked together when a character is
-- made, docs/forever-api-notes.md): of the keys that carry one full name under different GUIDs only one still has
-- it, the logged-in character's own, else the one seen last. The others are characters that were deleted or renamed
-- since: a character deleted and made again under its name has a new GUID (seen in game), and where the deleted
-- one's key was its first name FM.PlayerName gives the new one its full name as a second key; up to 1.70.5 the
-- deleted one's key stayed and the name was listed twice (FRV-236). They are forgotten as /ffm forget does it, their
-- logs stay. (A deleted character whose key was its full name never gets a second key: FM.PlayerName pins that
-- key to the new GUID, so there is nothing to forget.) Each forgotten key gets one chat line in the words of /ffm forget
-- (FRV-241): the cleanup runs unasked, and when it takes a character renamed away from a name another one took since,
-- that line is the only trace of it. A forgotten key is gone, so no later login prints it again
local function ForgetNamesakes()
    local mine, me = Info()
    if not mine then return end
    local r = FM.R()
    mine.full = FM.PlayerFullName() or mine.full
    local function Named(e) return type(e) == "table" and type(e.full) == "string" and type(e.guid) == "string" end
    local keep = {} -- [full name] = the key that still has it
    for key, e in pairs(r.charInfo) do
        if Named(e) then
            local held = keep[e.full]
            local other = held and r.charInfo[held]
            local seen, otherSeen = tonumber(e.seen) or 0, other and tonumber(other.seen) or 0
            if not held or key == me
                or (held ~= me and (seen > otherSeen or (seen == otherSeen and key < held))) then
                keep[e.full] = key
            end
        end
    end
    local gone = {}
    for key, e in pairs(r.charInfo) do
        if Named(e) and keep[e.full] ~= key and r.charInfo[keep[e.full]].guid ~= e.guid then gone[#gone + 1] = key end
    end
    table.sort(gone) -- the chat lines in a fixed order
    for _, key in ipairs(gone) do
        local full = r.charInfo[key].full
        if FM.ForgetCharacter(key) then
            FM.Print("Forgot", key .. " (an earlier character named " .. full .. ", deleted or renamed since: its saved bags, "
                .. "bank, mailbox, auctions, gold and settings; its logs stay)")
        end
    end
end

---------------------------------------------------------------- characters that are gone (FRV-631)
-- A character you deleted, renamed or moved stays in the saved data until it is forgotten. Nothing says so outright, and
-- its age proves nothing (an alt waits for months), so it counts as gone only when the client's own list of your
-- characters (C_AutoComplete with the flag AccountCharacter, what the mail frame completes a recipient from) lacks it
-- while that list proves to be there: LOOKS seconds after the login, at both looks, the list has others of yours and not
-- this one, and it either had it in an earlier session (R.charInfo listed) or has every other one, two at least. Where the
-- client lists none of your characters nothing is ever forgotten this way ("Forget <name>..." in the character
-- dropdowns, /ffm forget). Its answers are not verified in game yet (docs/forever-api-notes.md)
local LOOKS = { 30, 90 }

-- Whether the client's list of your characters has this full name; nil where it does not answer
function FM.ListedCharacter(full)
    local api, flags = C_AutoComplete, Enum and Enum.AutoCompleteEntryFlag
    if not (api and api.GetAutoCompleteResults and flags and flags.AccountCharacter) then return nil end
    local first = full:match("^(%S+)") or full
    local answered = false
    for _, name in ipairs({ full, first }) do
        -- (as Blizzard's chat box asks for one name: the cursor at 0, a full match allowed)
        local ok, results = pcall(api.GetAutoCompleteResults, name, 20, 0, true, flags.AccountCharacter, 0)
        if ok and type(results) == "table" then
            answered = true
            for _, e in ipairs(results) do
                local found = type(e) == "table" and e.name
                if type(found) == "string" and not FM.IsSecret(found) then
                    found = string_lower(found:match("^(.-)%-[^%-]*$") or found) -- "Name-Realm"
                    if found == string_lower(full) or found == string_lower(first) then return true end
                end
            end
        end
    end
    if answered then return false end
    return nil
end

-- The keys of your other characters the list lacks though it is there (the rule above), and notes those it has
local function MissingNow()
    local r, me = FM.R(), FM.PlayerName()
    local has, lacks = 0, {}
    for key, info in pairs(r.charInfo) do
        if key ~= me and type(info) == "table" and type(info.full) == "string" and type(info.guid) == "string" then
            local listed = FM.ListedCharacter(info.full)
            if listed == nil then return {} end
            if listed then
                info.listed = true
                has = has + 1
            else
                lacks[#lacks + 1] = key
            end
        end
    end
    local gone = {}
    for _, key in ipairs(lacks) do
        if has >= 1 and r.charInfo[key].listed or has >= 2 and #lacks == 1 then gone[key] = true end
    end
    return gone
end

-- Forgets a character and says so in the chat: what (who, after "Forgot") and which of it. Returns whether it did, else why
function FM.ForgetAndSay(key, what)
    local ok, why = FM.ForgetCharacter(key)
    if not ok then return false, why end
    FM.Print("Forgot", what .. ": its saved bags, bank, mailbox, auctions, gold, recipes and settings; its logs stay and count in "
        .. "Profit's All characters")
    return true
end

local function ForgetGone()
    local first
    for i, wait in ipairs(LOOKS) do
        C_Timer.After(wait, function()
            local ok, gone = pcall(MissingNow)
            if not ok then
                if geterrorhandler then geterrorhandler()(gone) end
                return
            end
            if i == 1 then
                first = gone
                return
            end
            local keys = {}
            for key in pairs(gone) do
                if first and first[key] then keys[#keys + 1] = key end
            end
            table.sort(keys) -- the chat lines in a fixed order
            for _, key in ipairs(keys) do
                FM.ForgetAndSay(key, FM.R().charInfo[key].full .. " (no longer one of your characters: deleted, renamed or moved)")
            end
        end)
    end
end

local lastBagsAt = 0
local bagsLoaded = false -- a BAG_UPDATE_DELAYED came this session: the bags are loaded for sure

-- Saves the bags. At login and logout (when = "login" / "logout") a reading without any item is not saved: at
-- login the bags may not be loaded yet (an index read before them), at logout the containers may be gone already,
-- and an empty reading would replace the last good one (FRV-73: "t|" seen at a logout). The skipped read is noted
-- for /ffm chars (info.bagsEmpty = "login" / "logout" and when). During play every reading is the truth, an empty
-- one too; at login too once the bags have loaded.
local function SaveBags(when)
    local info, key = Info()
    if not (info and FM.BagIndex) then return end
    -- at login a fresh read: an index cached before the bags were loaded would stay empty until they change
    local index = FM.BagIndex(when == "login")
    if next(index) == nil and (when == "logout" or (when == "login" and not bagsLoaded)) then
        info.bagsEmpty = when .. "," .. FM.Stamp()
        return
    end
    FM.R().bags[key] = Encode(index)
    info.seen = FM.Now()
    lastBagsAt = FM.Now()
end

local bagsPending = false
FM.On("BAG_UPDATE_DELAYED", function()
    bagsLoaded = true
    if bagsPending or not FM.loginAt then return end
    bagsPending = true
    -- one save a few minutes after the first change: a crash or a disconnect loses little
    C_Timer.After(math_max(5, BAGS_GAP - (FM.Now() - lastBagsAt)), function()
        bagsPending = false
        local ok, err = pcall(SaveBags)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end)
end)

FM.On("PLAYER_LOGIN", function()
    -- at once where the GUID can be read already, so no list of this session names a character twice
    local ok, err = pcall(ForgetNamesakes)
    if not ok and geterrorhandler then geterrorhandler()(err) end
    C_Timer.After(10, function()
        local ok2, err2 = pcall(function()
            Touch()
            ForgetNamesakes()
            SaveBags("login")
        end)
        if not ok2 and geterrorhandler then geterrorhandler()(err2) end
    end)
    ForgetGone()
end)
FM.On("PLAYER_LOGOUT", function()
    pcall(Touch)
    pcall(SaveBags, "logout")
end)

---------------------------------------------------------------- the account bank

-- The account bank's containers, while Blizzard lets this character view it; nil otherwise (not verified in game:
-- every call is guarded, docs/forever-api-notes.md, Bags and bank)
local function AccountBankIDs()
    local bankType = Enum and Enum.BankType and Enum.BankType.Account
    if not (bankType and C_Bank and C_Bank.CanViewBank and C_Bank.FetchPurchasedBankTabIDs) then return nil end
    local ok, can = pcall(C_Bank.CanViewBank, bankType)
    if not ok or FM.IsSecret(can) or can ~= true then return nil end
    local ok2, ids = pcall(C_Bank.FetchPurchasedBankTabIDs, bankType)
    if not ok2 or type(ids) ~= "table" then return nil end
    local list = {}
    for _, id in ipairs(ids) do
        if type(id) == "number" and not FM.IsSecret(id) then list[#list + 1] = id end
    end
    return list
end

local bankOpen = false
local function SaveAccountBank()
    if not (bankOpen and FM.ScanContainers) then return end
    local ids = AccountBankIDs()
    if not ids then return end
    -- the same read gives the gear in it with its suffixes (FRV-206, the Upgrades tab: R.accountGear)
    local gear = {}
    local r = FM.R()
    r.accountBank = Encode(FM.ScanContainers(ids, gear))
    if FM.EncodeGear then r.accountGear = FM.Stamp() .. "|" .. FM.EncodeGear(gear) end
end

local accountPending = false
local function SaveAccountBankSoon()
    if accountPending then return end
    accountPending = true
    C_Timer.After(1, function()
        accountPending = false
        local ok, err = pcall(SaveAccountBank)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end)
end

-- Read while the bank is open only, and saved at each read: when it opens, after every item move (items moving
-- in the bank fire BAG_UPDATE_DELAYED; PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED is about the bags in its slots) and
-- when a tab is bought. Nothing is read as it closes: the containers may already be gone, an empty reading would
-- replace a good one (the character bank keeps its last open reading the same way, trade/sources/Owned.lua)
FM.On("BANKFRAME_OPENED", function()
    bankOpen = true
    SaveAccountBankSoon()
end)
FM.On("BANKFRAME_CLOSED", function() bankOpen = false end)
FM.On("BAG_UPDATE_DELAYED", function()
    -- at once (the containers have changed by now): a move just before the bank closes is not lost to a delay
    if not bankOpen then return end
    local ok, err = pcall(SaveAccountBank)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)
FM.On("PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED", SaveAccountBankSoon)
FM.On("BANK_TABS_CHANGED", SaveAccountBankSoon)

---------------------------------------------------------------- mail to your other characters

-- The items of a mail you send to another character of yours stay yours: the Profit tab's "All characters" counts
-- them as on their way until that character reads its mailbox (scan/worth/), so mailing what you bought on the
-- AH to an alt is no loss (FRV-37). SendMail's recipient is matched by key or full name; the attachments are read
-- right after the call (they stay in the send slots until the server answers) and logged once MAIL_SEND_SUCCESS
-- confirms that mail. Verified against the source only (docs/forever-api-notes.md, Mail): every call is guarded.
-- What the items cost goes with them (1.108, FRV-398): the confirmed mail's items go to FM.PoolSent (trade/Pool.lua),
-- unless the mail is cash on delivery (GetSendMailCOD, read right after the call like the send slots)
local pendingMail -- { to = key, items = "id:count,...", counts = { [id] = units }, cod } of the mail the server has
                  -- not confirmed yet

-- "id:count,..." of the items in the send slots and { [item ID] = units }, nil without any
local function SendItems()
    if not GetSendMailItem then return nil end
    local counts = {}
    for i = 1, ATTACHMENTS_MAX_SEND or 12 do
        local _, id, _, count = GetSendMailItem(i)
        if type(id) == "number" and not FM.IsSecret(id) and type(count) == "number" and not FM.IsSecret(count) and count > 0 then
            counts[id] = (counts[id] or 0) + count
        end
    end
    local parts = {}
    for id, count in pairs(counts) do parts[#parts + 1] = Enc(id) .. ":" .. Enc(count) end
    if #parts == 0 then return nil end
    table_sort(parts)
    return table_concat(parts, ","), counts
end

-- A mail to one of your characters the server refuses because nobody has that name: the character is gone (FRV-631).
-- Only for its full name, typed without a realm or with this one: a first name alone, or another realm's, may be
-- refused while the character is there
local MAIL_ANSWER = 15 -- seconds the server's answer may take
local mailedTo -- { key, t } of the last such mail

local function NoteRecipient(name, to)
    local info = FM.R().charInfo[to]
    local full = type(info) == "table" and type(info.guid) == "string" and info.full
    if type(full) ~= "string" then return end
    local realm = name:match("%-([^%-]*)$")
    if realm then
        local own = GetNormalizedRealmName and GetNormalizedRealmName()
        if type(own) ~= "string" or FM.IsSecret(own) or string_lower(realm:gsub("%s", "")) ~= string_lower(own) then return end
        name = name:match("^(.-)%-[^%-]*$")
    end
    if string_lower(name) == string_lower(full) then mailedTo = { key = to, t = FM.Now() } end
end

FM.On("UI_ERROR_MESSAGE", function(_, message)
    if not mailedTo or FM.IsSecret(message) or type(message) ~= "string" then return end
    if type(ERR_MAIL_TARGET_NOT_FOUND) ~= "string" or message ~= ERR_MAIL_TARGET_NOT_FOUND then return end
    local mail = mailedTo
    mailedTo = nil
    local info = FM.R().charInfo[mail.key]
    if FM.Now() - mail.t > MAIL_ANSWER or type(info) ~= "table" then return end
    FM.ForgetAndSay(mail.key, info.full .. " (the mailbox knows no character of that name: deleted, renamed or moved)")
end)

local function OnSendMail(recipient)
    pendingMail, mailedTo = nil, nil
    if FM.IsSecret(recipient) or type(recipient) ~= "string" then return end
    -- "Name", "First Surname" or either with "-Realm"
    local name = recipient:match("^%s*(.-)%s*$")
    local to = FM.FindCharacter(name) or FM.FindCharacter(name:match("^(.-)%-[^%-]*$"))
    if not to or to == FM.PlayerName() then return end
    NoteRecipient(name, to)
    local items, counts = SendItems()
    if not items then return end
    -- a cash on delivery mail (Blizzard's Send button sets the amount right before SendMail)
    local cod = GetSendMailCOD and GetSendMailCOD()
    cod = type(cod) == "number" and not FM.IsSecret(cod) and cod > 0
    pendingMail = { to = to, items = items, counts = counts, cod = cod }
end

FM.On("MAIL_SEND_SUCCESS", function()
    local mail = pendingMail
    pendingMail, mailedTo = nil, nil
    if not mail then return end
    local r = FM.R()
    if type(r.sent) ~= "table" then r.sent = {} end
    if type(r.sent[mail.to]) ~= "table" then r.sent[mail.to] = {} end
    local list = r.sent[mail.to]
    list[#list + 1] = FM.Stamp() .. "|" .. mail.items
    while #list > SENT_MAX do table_remove(list, 1) end
    -- the sender's own log of it (FRV-467): R.sent forgets the mail once it is read
    local me = FM.PlayerName()
    if type(r.mailed) ~= "table" then r.mailed = {} end
    if type(r.mailed[me]) ~= "table" then r.mailed[me] = {} end
    local mine = r.mailed[me]
    mine[#mine + 1] = FM.Stamp() .. "|" .. mail.items
    while #mine > MAILED_MAX do table_remove(mine, 1) end
    -- what that character holds changed: the next Profit reading reads it again
    if FM.WorthOthersChanged then FM.WorthOthersChanged() end
    -- what the units cost goes with them (FRV-398); cash on delivery mail is no gift and arrives as units nobody recorded
    if FM.PoolSent and not mail.cod then
        local ok, err = pcall(FM.PoolSent, mail.to, mail.counts)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end)
FM.On("MAIL_FAILED", function() pendingMail = nil end)

FM.On("PLAYER_LOGIN", function()
    if FM.sendMailHooked or type(SendMail) ~= "function" then return end
    FM.sendMailHooked = true
    hooksecurefunc("SendMail", function(recipient)
        local ok, err = pcall(OnSendMail, recipient)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end)
end)

---------------------------------------------------------------- readers

local PLACES = {
    { field = "bags", place = "bags" },
    { field = "bank", place = "bank" },
    { field = "mailbox", place = "mailbox", mail = true },
}

-- Units of an item your other characters of this realm and faction hold, and the account bank: a list of
-- { char = key (nil for the account bank), name, place = "bags" | "bank" | "mailbox" | "account bank", all, free,
-- t = when it was read }. The logged-in character is never in it (FM.Owned has it live)
function FM.StockElsewhere(key)
    local id = FM.ItemIDFromKey(key)
    local out = {}
    if not id then return out end
    local r = FM.R()
    local me = FM.PlayerName()
    local function add(char, place, text, mail)
        local t, list = Reading(text, mail)
        if not list then return end
        EachEntry(list, function(entryID, all, free)
            if entryID == id then
                local info = char and r.charInfo[char]
                out[#out + 1] = { char = char, name = char and (type(info) == "table" and info.full or char) or nil,
                    place = place, all = all, free = free, t = t }
            end
        end)
    end
    for _, p in ipairs(PLACES) do
        for char, text in pairs(type(r[p.field]) == "table" and r[p.field] or {}) do
            if char ~= me then add(char, p.place, text, p.mail) end
        end
    end
    add(nil, "account bank", r.accountBank)
    return out
end

---------------------------------------------------------------- your other characters' stock (FRV-11)
-- What your other characters hold counts in the item tooltip ("Also on"), the marketplace's row tooltips and Picks
-- (their materials after your own, their units for sale with yours) while "Count my other characters" is on (Settings
-- > Marketplace, default on, a setting of the Settings scope). Their bags, bank and mailbox as last read (a reading
-- changes only while that character is logged in; an old one still counts, its age shows from 7 days on), and the
-- mail your characters sent to one of them since its last look into the mailbox (R.sent: it waits there). Never the
-- account bank (no character's) and never the logged-in character (FM.Owned and FM.InMail have it live).

local OLD_READING = 7 * 86400 -- from this age a reading's age is shown next to its units
local SENT_KEEP = 30 * 86400  -- a mail lives 30 days (scan/worth/ counts mail on its way the same way)

-- Whether your other characters count: the setting, on unless set off
function FM.OtherCharsOn()
    return FM.GetSettings().stockOtherChars ~= false
end

-- [itemID] = { { char, all, free, t, place }, ... } of every other character's readings, made again only when one of
-- them changed (their texts are compared as they are: a reading is a new string when it changes)
local stockMemo
local function StockIndex()
    local r = FM.R()
    local me = FM.PlayerName()
    local now = FM.Now()
    local texts = {}
    local function sentOf(char)
        local list = type(r.sent) == "table" and r.sent[char]
        return type(list) == "table" and list or nil
    end
    local chars = {}
    for _, p in ipairs(PLACES) do
        for char, text in pairs(type(r[p.field]) == "table" and r[p.field] or {}) do
            if char ~= me and type(text) == "string" then chars[char] = true end
        end
    end
    for char, list in pairs(type(r.sent) == "table" and r.sent or {}) do
        if char ~= me and type(list) == "table" then chars[char] = true end
    end
    local m = stockMemo
    local same = m and m.r == r and m.me == me and math.floor(now / 3600) == m.hour
    if same then
        for char in pairs(chars) do
            if not m.chars[char] then same = false break end
        end
        for char in pairs(m.chars) do
            if not chars[char] then same = false break end
        end
    end
    if same then
        for char in pairs(chars) do
            for _, p in ipairs(PLACES) do
                local text = type(r[p.field]) == "table" and r[p.field][char] or nil
                if m.texts[p.field .. ":" .. char] ~= text then same = false break end
            end
            local sent = sentOf(char)
            if m.sent[char] ~= sent or (sent and #sent or 0) ~= (m.sentN[char] or 0) then same = false end
            if not same then break end
        end
    end
    if same then return m.index end
    local index, sentRefs, sentN = {}, {}, {}
    local function add(id, char, all, free, t, place)
        local list = index[id]
        if not list then
            list = {}
            index[id] = list
        end
        list[#list + 1] = { char = char, all = all, free = free, t = t, place = place }
    end
    for char in pairs(chars) do
        for _, p in ipairs(PLACES) do
            local text = type(r[p.field]) == "table" and r[p.field][char] or nil
            texts[p.field .. ":" .. char] = text
            local t, list = Reading(text, p.mail)
            if list then
                -- the mailbox keeps counts only: what can go to the AH is decided by the item (FM.StockFree)
                EachEntry(list, function(id, all, free) add(id, char, all, not p.mail and free or nil, t, p.place) end)
            end
        end
        -- the mail your characters sent it since its last look into the mailbox waits there (R.sent, FRV-37)
        local sent = sentOf(char)
        sentRefs[char], sentN[char] = sent, sent and #sent or 0
        for _, line in ipairs(sent or {}) do
            local stamp, items
            if type(line) == "string" then stamp, items = line:match("^(%w+)|(.*)$") end
            local t = FM.Unstamp(stamp)
            if t and now - t < SENT_KEEP then
                EachEntry(items, function(id, count) add(id, char, count, nil, t, "mailbox") end)
            end
        end
    end
    stockMemo = { r = r, me = me, hour = math.floor(now / 3600), chars = chars, texts = texts, sent = sentRefs,
        sentN = sentN, index = index }
    return index
end

-- Units of an item your other characters hold (FRV-11), by character, the most first: { char = key, name = its key
-- (the short name Picks' steps use), class, all, free = of those the ones that can go to the AH (soulbound units and
-- a bind on pickup or quest item never), t = its oldest reading that holds the item, places = { bags = n, bank = n,
-- mailbox = n } }, and the sums of all and free. Empty while "Count my other characters" is off
function FM.OtherCharsStock(key)
    local id = FM.ItemIDFromKey(key)
    if not id or not FM.OtherCharsOn() then return {}, 0, 0 end
    local entries = StockIndex()[id]
    if not entries then return {}, 0, 0 end
    local r = FM.R()
    local never = FM.NeverSellable and FM.NeverSellable(key) or false
    local byChar, list, all, free = {}, {}, 0, 0
    for _, e in ipairs(entries) do
        local c = byChar[e.char]
        if not c then
            local info = type(r.charInfo[e.char]) == "table" and r.charInfo[e.char] or {}
            local class = type(r.chars[e.char]) == "string" and r.chars[e.char] or info.class
            c = { char = e.char, name = e.char, class = class, all = 0, free = 0, t = e.t, places = {} }
            byChar[e.char] = c
            list[#list + 1] = c
        end
        local f = never and 0 or (e.free or e.all)
        c.all, c.free = c.all + e.all, c.free + f
        c.places[e.place] = (c.places[e.place] or 0) + e.all
        if e.t and (not c.t or e.t < c.t) then c.t = e.t end
        all, free = all + e.all, free + f
    end
    table_sort(list, function(a, b)
        if a.all ~= b.all then return a.all > b.all end
        return a.char < b.char
    end)
    return list, all, free
end

-- A reading's age next to its units (FRV-11): nil under 7 days, else whole weeks ("1w", "3w")
function FM.StockAgeText(seconds)
    if type(seconds) ~= "number" or seconds < OLD_READING then return nil end
    return string.format("%dw", math.floor(seconds / (7 * 86400)))
end

-- The "Also on" row's text (FRV-11): the three characters that hold the most, each name in its class color with its
-- units and, for a reading of 7 days or more, its age in grey, then "+n more"; nil for an empty list
function FM.AlsoOnText(list, now)
    if type(list) ~= "table" or not list[1] then return nil end
    now = now or FM.Now()
    local grey, white = FM.COLOR.GREY, FM.COLOR.WHITE
    local parts = {}
    for i = 1, math.min(3, #list) do
        local c = list[i]
        local age = c.t and FM.StockAgeText(now - c.t)
        parts[i] = FM.CharacterLabel(c) .. " " .. white .. FM.FormatCount(c.all) .. "|r" .. (age and (" " .. grey .. age .. "|r") or "")
    end
    local text = table_concat(parts, ", ")
    if #list > 3 then text = text .. " " .. grey .. "+" .. (#list - 3) .. " more|r" end
    return text
end

-- The known characters of this realm and faction, the latest seen first: { key, name (with the surname where
-- known), class, gold = copper as last recorded or nil, goldT, seen, readings = { bags = t, bank = t, mailbox = t },
-- current = the logged-in one }
function FM.Characters()
    local r = FM.R()
    local me = FM.PlayerName()
    local keys = {}
    for key in pairs(r.chars) do keys[key] = true end
    for key in pairs(r.charInfo) do keys[key] = true end
    local list = {}
    for key in pairs(keys) do
        local info = type(r.charInfo[key]) == "table" and r.charInfo[key] or {}
        local class = type(r.chars[key]) == "string" and r.chars[key] or info.class
        local gold = type(r.goldLast) == "table" and type(r.goldLast[key]) == "table" and r.goldLast[key] or nil
        local readings = {}
        for _, p in ipairs(PLACES) do
            readings[p.place] = Reading(type(r[p.field]) == "table" and r[p.field][key], p.mail)
        end
        -- last seen: as recorded, else the newest of its readings (characters from before 1.23)
        local seen = info.seen
        if not seen then
            for _, t in pairs(readings) do
                if not seen or t > seen then seen = t end
            end
            if gold and gold.t and (not seen or gold.t > seen) then seen = gold.t end
        end
        -- the last read of its bags that came back empty at login or logout and was not saved (FRV-73)
        local emptyWhen, emptyStamp = (type(info.bagsEmpty) == "string" and info.bagsEmpty or ""):match("^(%a+),(%w+)$")
        list[#list + 1] = { key = key, name = info.full or key, class = class, gold = gold and gold.copper,
            goldT = gold and gold.t, seen = seen, readings = readings, current = key == me,
            bagsEmpty = emptyWhen and { when = emptyWhen, t = FM.Unstamp(emptyStamp) } or nil }
    end
    table_sort(list, function(a, b)
        if (a.seen or 0) ~= (b.seen or 0) then return (a.seen or 0) > (b.seen or 0) end
        return a.key < b.key
    end)
    return list
end

-- The characters whose professions count (FRV-12): the logged-in one first, then, while "Count my other characters" is
-- on, every other character of this realm and faction that has logged in with its GUID known (R.charInfo of this
-- realm bucket: a character of another realm or faction is in another bucket, one forgotten with /ffm forget is gone
-- from it), the latest seen first. { key, name = its key (the short name the steps use), class, current, level and
-- specs (a set of spells, FM.SavedSpecs) as it last saved them (nil: not known yet), who = { first, guid } for its
-- ForeverArtisan entries (nil for the logged-in one: FM.ArtisanEntries finds its own) }
function FM.CraftCharacters()
    local r = FM.R()
    local me = FM.PlayerName()
    local mine = type(r.charInfo[me]) == "table" and r.charInfo[me] or {}
    local list = { { key = me, name = me, current = true,
        class = type(r.chars[me]) == "string" and r.chars[me] or mine.class,
        mining = type(mine.mining) == "table" and mine.mining or nil } }
    if not FM.OtherCharsOn() then return list end
    local myGuid = FM.PlayerGUID()
    local others = {}
    for key, info in pairs(r.charInfo) do
        if key ~= me and type(key) == "string" and type(info) == "table" and type(info.guid) == "string"
            and info.guid ~= myGuid then
            local full = type(info.full) == "string" and info.full or key
            others[#others + 1] = { key = key, name = key, seen = tonumber(info.seen) or 0,
                class = type(r.chars[key]) == "string" and r.chars[key] or info.class,
                level = tonumber(info.level), specs = FM.SavedSpecs and FM.SavedSpecs(info) or nil,
                mining = type(info.mining) == "table" and info.mining or nil, -- its Mining (FRV-537)
                who = { first = full:match("^(%S+)") or key, guid = info.guid } }
        end
    end
    table_sort(others, function(a, b)
        if a.seen ~= b.seen then return a.seen > b.seen end
        return a.key < b.key
    end)
    for _, c in ipairs(others) do list[#list + 1] = c end
    return list
end

-- The key of a known character by its key or full name, any case; nil when none matches
function FM.FindCharacter(name)
    if type(name) ~= "string" or name == "" then return nil end
    local want = string_lower(name)
    for _, c in ipairs(FM.Characters()) do
        if string_lower(c.key) == want or string_lower(c.name) == want then return c.key end
    end
    return nil
end

-- Forgets a character that was deleted, renamed or moved away: its records and readings (the mail on its way to
-- it too), not its logs (posts, invoices, events, purchases) and not its Profit history (worth, expected, the mails it
-- sent to your other characters: mailed), by design. Since 1.137 (FRV-435) also its first held reading, its held log (since
-- 1.274 its goods found gone, FRV-1128), its last mailbox visit, its set and frozen picks and its sniper budget; since 1.145 (FRV-520) its recipe cooldowns; since 1.197 (FRV-704) its dungeon runs;
-- since 1.203 (FRV-740) when it placed its crafting stations; since 1.279 (FRV-1339) its choices on Level up; since 1.245.17 (FRV-891) the plan it logged last.
-- Returns false and why for the logged-in character. The character dropdowns follow at once, the rows and the plan with
-- the next pass (FRV-631, FRV-673: a change of the data); one that logs in again is recorded anew (Touch)
function FM.ForgetCharacter(key)
    if key == FM.PlayerName() then return false, "that is the character you are logged in with" end
    local r = FM.R()
    local fields = { "chars", "charInfo", "bags", "bank", "gearBank", "bankBagSlots", "windowRecipes", "windowCrafts",
        "mailbox", "mailboxFull", "mailboxLate", "owned", "goldLast", "sent", "pool", "settings", "settingsScope", "charFilters", "legacy", "vendorRep",
        "heldBase", "heldLog", "missing", "mailVisit", "setPicks", "frozenPicks", "savedPlans", "planLast", "standings", "cooldowns", "runs", "stationPlaced", "snipeHeld", "queueAsked", "levelPicks" }
    for _, field in ipairs(fields) do
        if type(r[field]) == "table" then r[field][key] = nil end
    end
    if type(r.snipe) == "table" and type(r.snipe.budget) == "table" then r.snipe.budget[key] = nil end
    local s = FM.GetSettings()
    if s.tableChar == key then s.tableChar = nil end -- whose recipes count: the logged-in character's again
    if s.perfChar == key then s.perfChar = "*" end
    -- its auction list counted as your listings, its recipes and units in the rows and the plan
    FM.listingsVersion = (FM.listingsVersion or 0) + 1
    FM.dataVersion = (FM.dataVersion or 0) + 1
    if FM.ForgetSources then FM.ForgetSources() end
    if FM.PlanWait and not FM.AutoTrigger("forget") then FM.PlanWait("a character is gone") end
    if FM.DataMoved then FM.DataMoved("forget") end
    if FM.RefreshTable then FM.RefreshTable() end
    return true
end

-- "First Surname" in its class color (the plain name without one)
function FM.CharacterLabel(c)
    local color = c.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[c.class]
    if color and color.WrapTextInColorCode then return color:WrapTextInColorCode(c.name) end
    return c.name
end

-- When a reading was taken, for /ffm chars: "2h ago", "-" without one
function FM.ReadingAge(t)
    if not t then return "-" end
    return FM.FormatAge(math_max(0, FM.Now() - t)) .. " ago"
end
