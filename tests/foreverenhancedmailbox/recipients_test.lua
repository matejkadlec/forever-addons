local H = require("harness")

-- ForeverEnhancedMailbox's recipient list on Send Mail (FRV-658). First the pure logic (RecipientList.lua): which
-- characters the list holds with and without the alts, their order, the latest recipients kept, the entry's text.
-- Then the AddOn on a faked client: your characters recorded at login, mails sent, the level and class of others from
-- the guild, the friends list, the group, units and /who, the arrow, its menu and the To box. Whether the live client
-- answers like this is the in-game test's job.

local FOLDER = "addons/ForeverEnhancedMailbox"
local ns = H.LoadAddon(FOLDER, { "Locale.lua", "Core.lua", "RecipientList.lua" })

-- A value the fake client hides
local SECRET = setmetatable({}, { __tostring = function() return "SECRET" end })

local function Plain(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The client's string.upper and string.lower change whole letters beyond ASCII too (seen in the maintainer's saved
-- keys, FRV-996), stock Lua 5.1's do not: this gives the AddOn the client's kind, for the letters the tests use
local CAPITALS = { ["ö"] = "Ö", ["ü"] = "Ü", ["é"] = "É", ["å"] = "Å", ["к"] = "К", ["в"] = "В", ["а"] = "А",
    ["з"] = "З", ["р"] = "Р", ["б"] = "Б", ["о"] = "О", ["н"] = "Н", ["и"] = "И", ["ч"] = "Ч" }
local function ClientStrings(env)
    local small = {}
    for letter, capital in pairs(CAPITALS) do small[capital] = letter end
    local function Case(ascii, letters)
        return function(text)
            return (ascii(text):gsub("[\194-\244][\128-\191]*", letters))
        end
    end
    env.string = setmetatable({ upper = Case(string.upper, CAPITALS), lower = Case(string.lower, small) },
        { __index = string })
end

--------------------------------------------------------------------------------
-- The logic
--------------------------------------------------------------------------------

local ALTS = {
    { name = "Elfiehu Ntress", level = 60, class = "HUNTER" },
    { name = "Shapri Estess", level = 10, class = "PRIEST" },
    { name = "Retribae Tion", level = 19, class = "PALADIN" }
}

local function Names(list)
    local names = {}
    for i, entry in ipairs(list) do names[i] = entry.name end
    return names
end

local RECENTS = {
    { name = "Zora Last", time = 500 }, { name = "Shapri Estess", time = 400 }, { name = "Bob", time = 300 },
    { name = "Anna", time = 200 }, { name = "Carl", time = 100 }
}

H.test("with the alts: every alt but the one you are on, and the latest recipients who are no alts", function()
    local list = ns.RecipientList(ALTS, RECENTS, { alts = true, count = 2, own = "Elfiehu Ntress" })
    H.same(Names(list), { "Zora Last", "Shapri Estess", "Bob", "Retribae Tion" },
        "the latest first, a never mailed alt last")
    H.eq(list[2].alt, true, "an alt")
    H.eq(list[2].level, 10, "with its level")
    H.eq(list[1].alt, nil, "someone else")
    H.same(Names(ns.RecipientList(ALTS, RECENTS, { alts = true, count = 20, own = "Elfiehu Ntress" })),
        { "Zora Last", "Shapri Estess", "Bob", "Anna", "Carl", "Retribae Tion" }, "a higher number shows more at once")
end)

H.test("5 alts and the 3 latest recipients are 8, however lately the alts were mailed (FRV-660)", function()
    local alts, recents = { { name = "Me" } }, {}
    for i = 1, 5 do
        alts[#alts + 1] = { name = "Alt" .. i }
        recents[#recents + 1] = { name = "Alt" .. i, time = 200 - i }
        recents[#recents + 1] = { name = "Other" .. i, time = 100 - i }
    end
    table.sort(recents, function(a, b) return a.time > b.time end)
    H.same(Names(ns.RecipientList(alts, recents, { alts = true, count = 3, own = "Me" })),
        { "Alt1", "Alt2", "Alt3", "Alt4", "Alt5", "Other1", "Other2", "Other3" }, "8 recipients")
end)

H.test("without the alts: the latest recipients, an alt mailed as lately beside them without taking a place", function()
    local options = { alts = false, count = 3, own = "Elfiehu Ntress" }
    H.same(Names(ns.RecipientList(ALTS, RECENTS, options)), { "Zora Last", "Shapri Estess", "Bob", "Anna" },
        "three and the alt")
    options.count = 1
    H.same(Names(ns.RecipientList(ALTS, RECENTS, options)), { "Zora Last" }, "one: the alt was mailed earlier")
    -- the character you are on, mailed from an alt, is left out and takes no place
    options.count, options.own = 2, "Shapri Estess"
    H.same(Names(ns.RecipientList(ALTS, RECENTS, options)), { "Zora Last", "Bob" }, "never the one you are on")
    H.same(ns.RecipientList(ALTS, {}, options), {}, "nobody mailed yet")
end)

H.test("the same time, or never mailed: by name, whatever the case", function()
    local recents = { { name = "delta", time = 5 }, { name = "Charlie", time = 5 }, { name = "Bravo", time = 9 } }
    H.same(Names(ns.RecipientList({ { name = "Zed" }, { name = "adam" }, { name = "Me" } }, recents,
        { alts = true, count = 3, own = "Me" })), { "Bravo", "Charlie", "delta", "adam", "Zed" }, "the order")
end)

H.test("a typed name finds the alt: whole name, any case, with a realm, a first name only one alt has", function()
    H.eq(ns.FindAlt(ALTS, "elfiehu ntress"), ALTS[1], "any case")
    H.eq(ns.FindAlt(ALTS, " Elfiehu  Ntress-Realm "), ALTS[1], "spaces and a realm")
    H.eq(ns.FindAlt(ALTS, "Shapri"), ALTS[2], "the first name")
    H.eq(ns.FindAlt(ALTS, "Shap"), nil, "a part of it")
    H.eq(ns.FindAlt(ALTS, ""), nil, "nothing")
    local twins = { { name = "Ann One" }, { name = "Ann Two" } }
    H.eq(ns.FindAlt(twins, "Ann"), nil, "a first name two alts share")
    H.eq(ns.FindAlt(twins, "ann two"), twins[2], "its whole name")
end)

H.test("a typed name is written as the game writes names, whatever letter a word starts with (FRV-996)", function()
    local client = H.LoadAddon(FOLDER, { "Locale.lua", "Core.lua", "RecipientList.lua" }, ClientStrings)
    for typed, written in pairs({
        ["somename other"] = "Somename Other", ["BOB SMITH"] = "Bob Smith", ["bOB sMITH"] = "Bob Smith",
        ["ölümsüz cevat"] = "Ölümsüz Cevat", ["ÖLÜMSÜZ CEVAT"] = "Ölümsüz Cevat", ["jean éclair"] = "Jean Éclair",
        ["åsa berg"] = "Åsa Berg", ["квазар бронвич"] = "Квазар Бронвич", ["КВАЗАР БРОНВИЧ"] = "Квазар Бронвич",
        ["ßin morvaine"] = "ßin Morvaine", ["bob"] = "Bob", ["bob smith-Area52 EU"] = "Bob Smith-Area52 EU"
    }) do
        H.eq(client.Capitalized(typed), written, typed)
    end
    H.eq(client.Capitalized("\182x bob"), "\182x Bob", "half a letter stays as it is")
end)

H.test("the characters the game lists are added once, without other realms and those to skip", function()
    local alts = { ALTS[1] }
    ns.AddListed(alts, { { name = "elfiehu ntress" }, { name = "Elfiehu" }, { name = "Shapri Estess" },
        { name = "Shapri Estess-My Realm", sameRealm = true }, { name = "Retribae Tion-My Realm", sameRealm = true },
        { name = "Faraway Other-Other Realm" }, { name = "Hordie Foe" }, { name = " " } }, { ["hordie foe"] = true })
    H.same(Names(alts), { "Elfiehu Ntress", "Shapri Estess", "Retribae Tion" }, "the two new ones")
    H.eq(alts[2].level, nil, "a name and no more")
end)

H.test("the 20 latest recipients are kept, newest first, and the alts beside them", function()
    local recents = {}
    ns.AddRecent(recents, "Shapri Estess", 1, ALTS)
    for i = 1, 25 do ns.AddRecent(recents, "Player" .. i, 1 + i, ALTS) end
    H.eq(#recents, 21, "20 and the alt")
    H.eq(recents[1].name, "Player25", "the newest first")
    H.eq(recents[20].name, "Player6", "the 20th")
    H.eq(recents[21].name, "Shapri Estess", "the alt keeps its time")
    ns.AddRecent(recents, "player10", 100, ALTS)
    H.eq(#recents, 21, "the same one again")
    H.eq(recents[1].time, 100, "with the new time")
    local count = 0
    for _, recent in ipairs(recents) do
        if recent.name:lower() == "player10" then count = count + 1 end
    end
    H.eq(count, 1, "once")
end)

H.test("an entry's text: the name in its class color, the rest white, unknown without a level and a class", function()
    H.eq(ns.RecipientText("Elfiehu", 60, "Hunter", "|cffaad372"), "|cffaad372Elfiehu|r|cffffffff (level 60 Hunter)|r",
        "the maintainer's example")
    H.eq(ns.RecipientText("Somename"), "|cffffffffSomename|r|cffffffff (unknown)|r", "unknown")
    H.eq(Plain(ns.RecipientText("Somename", 12)), "Somename (level 12)", "only the level")
    H.eq(Plain(ns.RecipientText("Somename", nil, "Mage", "|cff3fc7eb")), "Somename (Mage)", "only the class")
end)

H.test("an entry is called by the first name, by the whole one when two share it", function()
    H.same(ns.RecipientNames({ { name = "Elfiehu Ntress" }, { name = "Ann One" }, { name = "ann Two" }, { name = "Bob" } }),
        { "Elfiehu", "Ann One", "ann Two", "Bob" }, "names")
end)

H.test("the newest players seen are kept, the recipients whatever their age", function()
    local known = {}
    for i = 1, 10 do known["p" .. i] = { seen = i } end
    ns.PruneKnown(known, 10)
    H.eq(known.p1 ~= nil, true, "within the limit")
    ns.PruneKnown(known, 4, { p2 = true })
    local left = {}
    for key in pairs(known) do left[#left + 1] = key end
    table.sort(left)
    H.same(left, { "p10", "p2", "p8", "p9" }, "the three newest and the recipient")
end)

--------------------------------------------------------------------------------
-- The AddOn on a faked client
--------------------------------------------------------------------------------

local CLASSES = { HUNTER = "Hunter", PRIEST = "Priest", PALADIN = "Paladin", MAGE = "Mage", WARRIOR = "Warrior" }

-- Log in as a character of the account: { name, surname, guid, level, class, faction }; saved = the AddOn's saved
-- tables of the session before ({ settings, db })
local function Login(me, saved, before)
    local FILES = { "JimsForeverAddOns.lua", "JimsForeverSettings.lua", "Locale.lua", "Core.lua",
        "CoreSelection.lua", "CoreRun.lua", "CoreInbox.lua", "CorePick.lua", "RecipientList.lua", "SettingsList.lua",
        "ForeverEnhancedMailbox.lua", "Inbox.lua", "Collect.lua", "Letters.lua", "Commands.lua", "MailButton.lua", "Picks.lua", "PickButton.lua",
        "Selection.lua", "RowColors.lua", "Recipients.lua", "GoldSubject.lua", "SettingsPanel.lua" }
    local addon, env = H.LoadAddon(FOLDER, FILES, before)
    -- (Forever Free Market is not installed: PickButton.lua asks)
    env.C_AddOns.IsAddOnLoaded = function() return false, false end
    env.C_AddOns.DoesAddOnExist = function() return false end
    env.clock = saved and saved.clock or 1000
    env.issecretvalue = function(value) return value == SECRET end
    env.units = { player = me }
    local function Of(unit, field) return env.units[unit] and env.units[unit][field] end
    env.UnitNameUnmodified = function(unit) return Of(unit, "name"), Of(unit, "surname") end
    env.UnitGUID = function(unit) return Of(unit, "guid") end
    env.UnitFactionGroup = function(unit) return Of(unit, "faction") or "Alliance", "" end
    env.UnitLevel = function(unit) return Of(unit, "level") or 0 end
    env.UnitClass = function(unit) return CLASSES[Of(unit, "class")] or Of(unit, "class"), Of(unit, "class"), 1 end
    env.UnitIsPlayer = function(unit) return env.units[unit] ~= nil and not env.units[unit].npc end
    env.UnitExists = function(unit) return env.units[unit] ~= nil end
    env.IsInRaid = function() return env.units.raid1 ~= nil end
    env.LOCALIZED_CLASS_NAMES_MALE = CLASSES
    env.LOCALIZED_CLASS_NAMES_FEMALE = { HUNTER = "Huntress" }
    env.RAID_CLASS_COLORS = { HUNTER = { colorStr = "ffaad372" }, MAGE = { colorStr = "ff3fc7eb" } }
    env.ERR_MAIL_TARGET_NOT_FOUND = "Cannot find mail recipient."
    env.friends, env.who, env.guild = {}, {}, {}
    env.C_FriendList = {
        GetNumFriends = function() return #env.friends end,
        GetFriendInfoByIndex = function(i) return env.friends[i] end,
        GetNumWhoResults = function() return #env.who, #env.who end,
        GetWhoInfo = function(i) return env.who[i] end
    }
    env.C_Club = {
        GetGuildClubId = function() return #env.guild > 0 and "77" or nil end,
        GetClubMembers = function() return { 1, 2, 3, 4 } end,
        GetMemberInfo = function(_, id) return env.guild[id] end
    }
    env.C_CreatureInfo = { GetClassInfo = function(id) return id == 8 and { classFile = "MAGE" } or nil end }
    -- the mail frame: the inbox with Open All, Send Mail with its To and Subject boxes; the server takes a mail, or not
    env.OpenAllMail = env.CreateFrame(nil, "OpenAllMail")
    function env.OpenAllMail:IsEnabled() return true end
    env.InboxFrame = env.CreateFrame(nil, "InboxFrame")
    env.SendMailFrame = env.CreateFrame(nil, "SendMailFrame")
    for _, name in ipairs({ "SendMailNameEditBox", "SendMailSubjectEditBox" }) do
        local box = env.CreateFrame(nil, name)
        function box:HasFocus() return env.focus == name end
        function box:SetFocus() env.focus = name end
    end
    env.sent = {}
    env.SendMail = function(recipient) env.sent[#env.sent + 1] = recipient end
    env.MenuUtil = { CreateContextMenu = function(_, generator)
        env.menu = {}
        generator(nil, {
            SetScrollMode = function(_, height) env.menuHeight = height end,
            CreateButton = function(_, text, callback)
                local entry = { text = text, pick = callback, enabled = true }
                function entry:SetEnabled(on) self.enabled = on end
                env.menu[#env.menu + 1] = entry
                return entry
            end
        })
    end }
    env.GetInboxNumItems = function() return 0, 0 end
    env.ForeverEnhancedMailboxSettings = saved and saved.settings or {}
    env.ForeverEnhancedMailboxDB = saved and saved.db
    env.FireEvent("ADDON_LOADED", "ForeverEnhancedMailbox")
    env.FireEvent("PLAYER_LOGIN")
    -- mail someone; the server answers a moment later
    function env.Mail(recipient, refused)
        env.SendMail(recipient, "Subject", "Body")
        env.clock = env.clock + 1
        env.FireEvent(refused and "MAIL_FAILED" or "MAIL_SEND_SUCCESS")
        env.clock = env.clock + 60
    end
    -- what the list reads, opened by a click on the arrow
    function env.List()
        local button = env.ForeverEnhancedMailboxRecipientsButton
        button.scripts.OnClick(button)
        local texts = {}
        for i, entry in ipairs(env.menu) do texts[i] = Plain(entry.text) end
        return texts
    end
    return addon, env
end

-- The saved tables a session leaves behind
local function Logout(env)
    return { settings = env.ForeverEnhancedMailboxSettings, db = env.ForeverEnhancedMailboxDB, clock = env.clock + 1000 }
end

local ELFIEHU = { name = "Elfiehu", surname = "Ntress", guid = "Player-6842-00CB83C3", level = 60, class = "HUNTER",
    faction = "Alliance" }
local SHAPRI = { name = "Shapri", surname = "Estess", guid = "Player-6842-0B9B8952", level = 10, class = "PRIEST",
    faction = "Alliance" }
local FARAWAY = { name = "Faraway", surname = "Other", guid = "Player-7000-0B9B8952", level = 33, class = "MAGE",
    faction = "Alliance" }
local HORDIE = { name = "Hordie", surname = "Foe", guid = "Player-6842-0B9B8999", level = 44, class = "WARRIOR",
    faction = "Horde" }

H.test("your characters are recorded at login; the list holds those of this realm and faction, not the one you are on",
    function()
        local saved
        for _, me in ipairs({ ELFIEHU, FARAWAY, HORDIE }) do
            local _, env = Login(me, saved)
            saved = Logout(env)
        end
        local _, env = Login(SHAPRI, saved)
        H.same(env.List(), { "Elfiehu (level 60 Hunter)" }, "only Elfiehu")
        H.eq(env.menu[1].text, "|cffaad372Elfiehu|r|cffffffff (level 60 Hunter)|r", "the class color")
        local record = env.ForeverEnhancedMailboxDB.characters["6842|elfiehu ntress"]
        H.eq(record.name, "Elfiehu Ntress", "the whole name")
        H.eq(record.realm, "6842", "the realm")
        H.eq(record.faction, "Alliance", "the faction")
        -- a level gained is seen on the other characters
        saved = Logout(env)
        local grown = {}
        for key, value in pairs(SHAPRI) do grown[key] = value end
        _, env = Login(grown, saved)
        grown.level = 10
        env.FireEvent("PLAYER_LEVEL_UP", 11)
        _, env = Login(ELFIEHU, Logout(env))
        H.same(env.List(), { "Shapri (level 11 Priest)" }, "level 11")
    end)

H.test("a character renamed, or made again under its name, is listed once", function()
    local _, env = Login(SHAPRI)
    local renamed = { name = "Newname", surname = "Estess", guid = SHAPRI.guid, level = 10, class = "PRIEST",
        faction = "Alliance" }
    _, env = Login(renamed, Logout(env))
    local again = { name = "Newname", surname = "Estess", guid = "Player-6842-0C000000", level = 1, class = "MAGE",
        faction = "Alliance" }
    _, env = Login(again, Logout(env))
    _, env = Login(ELFIEHU, Logout(env))
    H.same(env.List(), { "Newname (level 1 Mage)" }, "once")
end)

H.test("a mail the server took makes its recipient the latest; a refused one is not recorded", function()
    local _, env = Login(SHAPRI)
    local addon
    addon, env = Login(ELFIEHU, Logout(env))
    H.same(env.List(), { "Shapri (level 10 Priest)" }, "only the alt")
    env.Mail("bob builder")
    env.Mail("Nobody", true)
    H.same(env.List(), { "Bob (unknown)", "Shapri (level 10 Priest)" }, "Bob, not the refused one")
    env.Mail("shapri")
    H.same(env.List(), { "Shapri (level 10 Priest)", "Bob (unknown)" }, "the alt by its first name, the latest now")
    addon.SetOption("recipientsAlts", false)
    addon.SetOption("recentCount", 1)
    H.same(env.List(), { "Shapri (level 10 Priest)", "Bob (unknown)" }, "the one latest, and the alt mailed after it")
    env.Mail("Bob Builder")
    H.same(env.List(), { "Bob (unknown)" }, "the alt was mailed earlier")
    -- the recipients belong to the realm and faction
    _, env = Login(HORDIE, Logout(env))
    H.same(env.List(), { "No recipients yet" }, "none on the other side")
    H.eq(env.menu[1].enabled, false, "greyed")
end)

H.test("a recipient typed in any case is listed and picked as the game writes the name, and stays one (FRV-996)", function()
    local alt = { name = "Åsa", surname = "Berg", guid = "Player-6842-0B9B7777", level = 12, class = "PRIEST",
        faction = "Alliance" }
    local _, env = Login(alt, nil, ClientStrings)
    _, env = Login(ELFIEHU, Logout(env), ClientStrings)
    env.Mail("ölümsüz cevat")
    H.same(env.List(), { "Ölümsüz (unknown)", "Åsa (level 12 Priest)" }, "the list")
    env.menu[1].pick()
    H.eq(env.SendMailNameEditBox:GetText(), "Ölümsüz Cevat", "what the To box gets")
    env.Mail("ÖLÜMSÜZ CEVAT")
    env.Mail("Ölümsüz cevat")
    H.eq(#env.ForeverEnhancedMailboxDB.recents["6842|Alliance"], 1, "one recipient in any spelling")
    env.Mail("åsa BERG")
    H.same(env.List(), { "Åsa (level 12 Priest)", "Ölümsüz (unknown)" }, "the alt is found by any spelling")
end)

H.test("a picked entry fills the To box with the whole name and typing goes on in the subject", function()
    local _, env = Login(SHAPRI)
    _, env = Login(ELFIEHU, Logout(env))
    env.List()
    env.focus = "SendMailNameEditBox"
    env.menu[1].pick()
    H.eq(env.SendMailNameEditBox:GetText(), "Shapri Estess", "the whole name")
    H.eq(env.focus, "SendMailSubjectEditBox", "the subject")
    env.focus = nil
    env.menu[1].pick()
    H.eq(env.focus, nil, "no box gets the keyboard that had none")
end)

H.test("level and class come from units, the group, /who, the friends list and the guild, the latest seen stays", function()
    local _, env = Login(ELFIEHU)
    for _, name in ipairs({ "Target One", "Mouse Two", "Party Three", "Who Four", "Friend Five", "Guild Six" }) do
        env.Mail(name)
    end
    env.ForeverEnhancedMailboxSettings.recentCount = 20
    env.units.target = { name = "Target", surname = "One", level = 20, class = "MAGE" }
    env.FireEvent("PLAYER_TARGET_CHANGED")
    env.units.mouseover = { name = "Mouse", surname = "Two", level = 21, class = "HUNTER" }
    env.FireEvent("UPDATE_MOUSEOVER_UNIT")
    env.units.party1 = { name = "Party", surname = "Three", level = 22, class = "PRIEST" }
    env.FireEvent("GROUP_ROSTER_UPDATE")
    env.who = { { fullName = "Who Four", level = 23, classStr = "Mage", filename = "MAGE" } }
    env.FireEvent("WHO_LIST_UPDATE")
    env.friends = { { name = "Friend Five", level = 24, className = "Huntress" } }
    env.guild = { [1] = { name = "|Kq1|k", level = 1 }, [2] = { name = "Guild Six", level = 25, classID = 8 },
        [3] = { name = "Other Member", level = 26, classID = 8 } }
    H.same(env.List(), { "Guild (level 25 Mage)", "Friend (level 24 Hunter)", "Who (level 23 Mage)",
        "Party (level 22 Priest)", "Mouse (level 21 Hunter)", "Target (level 20 Mage)" }, "each one known")
    H.eq(env.ForeverEnhancedMailboxDB.known["6842|other member"], nil, "a guild member who is no recipient is not saved")
    -- a target far above you has no level to read, a friend offline neither: what was seen stays
    env.units.target = { name = "Target", surname = "One", level = -1, class = "MAGE" }
    env.FireEvent("PLAYER_TARGET_CHANGED")
    env.friends = { { name = "Friend Five", level = 0, className = "Unknown" } }
    env.guild = {}
    local texts = env.List()
    H.eq(texts[6], "Target (level 20 Mage)", "the target")
    H.eq(texts[2], "Friend (level 24 Hunter)", "the friend")
    env.units.target.level = 30
    env.FireEvent("PLAYER_TARGET_CHANGED")
    H.eq(env.List()[6], "Target (level 30 Mage)", "the latest")
end)

H.test("hidden values, NPCs and a lookup that fails leave a recipient unknown, without an error", function()
    local _, env = Login(ELFIEHU)
    env.Mail("Target One")
    env.units.target = { name = SECRET, surname = SECRET, level = 20, class = SECRET }
    env.FireEvent("PLAYER_TARGET_CHANGED")
    env.units.target = { name = "Target", surname = "One", level = 20, class = "MAGE", npc = true }
    env.FireEvent("PLAYER_TARGET_CHANGED")
    env.C_Club.GetGuildClubId = function() return "77" end
    env.C_Club.GetClubMembers = function() error("clubs are not ready") end
    H.same(env.List(), { "Target (unknown)" }, "unknown")
    env.C_Club.GetClubMembers = function() return SECRET end
    H.same(env.List(), { "Target (unknown)" }, "a hidden member list")
    -- a hidden recipient is not recorded
    env.Mail(SECRET)
    H.eq(#env.List(), 1, "still one")
    -- your own GUID hidden at login (an instance): nothing is recorded under a wrong realm
    local hidden = { name = "Elfiehu", surname = "Ntress", guid = SECRET, level = 60, class = "HUNTER", faction = "Alliance" }
    _, env = Login(hidden)
    H.eq(next(env.ForeverEnhancedMailboxDB.characters), nil, "no character")
    H.same(env.List(), { "No recipients yet" }, "an empty list")
end)

H.test("a character of yours the mailbox does not know any more leaves the list", function()
    local _, env = Login(SHAPRI)
    _, env = Login(ELFIEHU, Logout(env))
    env.Mail("Shapri Estess")
    env.printed = {}
    -- a refusal for a first name alone, or for someone else, removes nothing
    env.SendMail("Shapri")
    env.FireEvent("UI_ERROR_MESSAGE", 1, "Cannot find mail recipient.")
    env.SendMail("Bob")
    env.FireEvent("UI_ERROR_MESSAGE", 1, "Cannot find mail recipient.")
    env.SendMail("Shapri Estess")
    env.FireEvent("UI_ERROR_MESSAGE", 1, "Something else.")
    H.eq(#env.List(), 1, "still there")
    env.SendMail("Shapri Estess")
    env.FireEvent("MAIL_FAILED")
    env.FireEvent("UI_ERROR_MESSAGE", 1, "Cannot find mail recipient.")
    H.same(env.List(), { "No recipients yet" }, "gone")
    H.eq(#env.printed, 1, "one line says so")
end)

--------------------------------------------------------------------------------
-- Your characters as the game lists them (FRV-660)
--------------------------------------------------------------------------------

-- The client's list of the account's characters: { { name, priority }, ... }; answers as the To box's completion does,
-- with the names that start with the text (untyped: also all of them for no text)
local function ListCharacters(env, characters, untyped)
    env.Enum = env.Enum or {}
    env.Enum.AutoCompleteEntryFlag = { AccountCharacter = 128 }
    env.Enum.AutoCompletePriority = { AccountCharacter = 5, AccountCharacterSameRealm = 6 }
    env.C_AutoComplete = { GetAutoCompleteResults = function(text, count, cursor, _, include, exclude)
        H.eq(include, 128, "only your characters")
        H.eq(exclude, 0, "nothing left out")
        H.eq(cursor, text == "" and 0 or 1, "the cursor after the letter, in characters")
        local out = {}
        for _, character in ipairs(characters) do
            local name = character[1]
            if name == SECRET or (text == "" and untyped) or (text ~= "" and name:sub(1, #text) == text) then
                out[#out + 1] = { name = name, priority = character[2] or 6, bnetID = 0 }
            end
        end
        H.eq(#out <= count, true, "within the count")
        return out
    end }
end

H.test("alts that never logged in with the AddOn are listed, whether or not the game answers without a letter", function()
    for _, untyped in ipairs({ true, false }) do
        local addon, env = Login(ELFIEHU)
        ListCharacters(env, { { "Elfiehu Ntress" }, { "Shapri Estess" }, { "Retribae Tion-Realm" }, { "Žofie Nová" },
            { "Faraway Other-Other", 5 } }, untyped)
        H.same(env.List(), { "Retribae (unknown)", "Shapri (unknown)", "Žofie (unknown)" }, "the three of this realm")
        env.Mail("shapri")
        H.same(env.List(), { "Shapri (unknown)", "Retribae (unknown)", "Žofie (unknown)" }, "mailed by its first name")
        addon.SetOption("recentCount", 1)
        env.Mail("Bob")
        env.Mail("Carl")
        H.same(env.List(), { "Carl (unknown)", "Shapri (unknown)", "Retribae (unknown)", "Žofie (unknown)" },
            "the alts beside the one latest recipient")
        -- its own login brings the level and class
        _, env = Login(SHAPRI, Logout(env))
        _, env = Login(ELFIEHU, Logout(env))
        ListCharacters(env, { { "Shapri Estess" } }, untyped)
        H.same(env.List(), { "Carl (unknown)", "Shapri (level 10 Priest)" }, "once, with its record")
    end
end)

H.test("a listed alt is found whatever letter its name starts with (FRV-997)", function()
    for _, untyped in ipairs({ true, false }) do
        for _, name in ipairs({ "Åsa Berg", "Žofie Nová", "ßin Morvaine", "Ÿves Durand", "Квазар Бронвич" }) do
            local _, env = Login(ELFIEHU)
            ListCharacters(env, { { "Elfiehu Ntress" }, { name } }, untyped)
            H.same(env.List(), { name:match("^%S+") .. " (unknown)" }, name)
        end
    end
end)

H.test("a listed alt's level and class come from the guild or from ForeverFreeMarket's saved data, which is only read", function()
    local _, env = Login(ELFIEHU)
    ListCharacters(env, { { "Shapri Estess" }, { "Retribae Tion" }, { "Guild Alt" }, { "Nova" } })
    env.guild = { [1] = { name = "Guild Alt", level = 25, classID = 8 } }
    local info = { full = "Shapri Estess", level = 10, class = "PRIEST", guid = SHAPRI.guid, seen = 50 }
    env.ForeverMarketDB = { realms = { broken = 1, ["Realm-Alliance"] = { charInfo = { Shapri = info, Bad = 7,
        Nova = { full = "Nova Surname", level = 5, class = "MAGE", guid = "Player-6842-0B000001", seen = 50 },
        Retribae = { full = "Retribae Tion", level = 19, class = "PALADIN", guid = "Player-7000-0B9E49AD", seen = 50 }
    } } } }
    H.same(env.List(), { "Guild (level 25 Mage)", "Nova (level 5 Mage)", "Retribae (unknown)", "Shapri (level 10 Priest)" },
        "not the one of the same name on another realm")
    info.level = 11
    H.eq(env.List()[4], "Shapri (level 10 Priest)", "no newer login")
    info.seen = env.clock + 1
    H.eq(env.List()[4], "Shapri (level 11 Priest)", "a newer one")
    H.same(info, { full = "Shapri Estess", level = 11, class = "PRIEST", guid = SHAPRI.guid, seen = env.clock + 1 },
        "unchanged")
    env.ForeverMarketDB = "broken"
    H.eq(#env.List(), 4, "no error")
end)

H.test("characters of the other faction stay out, hidden names and a failing list change nothing", function()
    local _, env = Login(HORDIE)
    _, env = Login(SHAPRI, Logout(env))
    _, env = Login(ELFIEHU, Logout(env))
    ListCharacters(env, { { "Hordie Foe" }, { SECRET }, { "Shapri Estess" } }, true)
    H.same(env.List(), { "Shapri (level 10 Priest)" }, "the recorded alt")
    env.C_AutoComplete.GetAutoCompleteResults = function() error("not ready") end
    H.same(env.List(), { "Shapri (level 10 Priest)" }, "an error")
    env.C_AutoComplete.GetAutoCompleteResults = function() return SECRET end
    H.same(env.List(), { "Shapri (level 10 Priest)" }, "a hidden list")
    env.C_AutoComplete = {}
    H.same(env.List(), { "Shapri (level 10 Priest)" }, "no list")
end)

H.test("a character the mailbox does not know stays away while the game still lists it", function()
    local _, env = Login(SHAPRI)
    _, env = Login(ELFIEHU, Logout(env))
    ListCharacters(env, { { "Shapri Estess" }, { "Retribae Tion" } })
    H.eq(#env.List(), 2, "both")
    env.printed = {}
    for _, name in ipairs({ "Shapri Estess", "Retribae Tion" }) do
        env.SendMail(name)
        env.FireEvent("UI_ERROR_MESSAGE", 1, "Cannot find mail recipient.")
    end
    H.same(env.List(), { "No recipients yet" }, "the recorded and the listed one")
    H.eq(#env.printed, 2, "a line each")
    -- the next session asks the game again
    _, env = Login(ELFIEHU, Logout(env))
    ListCharacters(env, { { "Retribae Tion" } })
    H.same(env.List(), { "Retribae (unknown)" }, "listed again")
end)

H.test("/fem debug names the characters the game lists", function()
    local _, env = Login(ELFIEHU)
    ListCharacters(env, { { "Elfiehu Ntress" }, { "Faraway Other-Other", 5 } }, true)
    env.printed = {}
    env.SlashCmdList.FEM("debug")
    local found
    for _, line in ipairs(env.printed) do
        if Plain(line):find("the game lists 2 of your characters (2 with nothing typed): Elfiehu Ntress, "
            .. "Faraway Other-Other (another realm?)", 1, true) then found = true end
    end
    H.eq(found, true, "the line")
end)

H.test("the arrow follows its setting and the AddOn's switch; nothing is recorded while the AddOn is off", function()
    local addon, env = Login(ELFIEHU)
    local button = env.ForeverEnhancedMailboxRecipientsButton
    H.eq(button:IsShown(), true, "shown")
    addon.SetOption("recipients", false)
    H.eq(button:IsShown(), false, "the setting off")
    addon.SetOption("recipients", true)
    addon.SetAddonEnabled(false)
    H.eq(button:IsShown(), false, "the AddOn off")
    env.Mail("Bob")
    env.units.target = { name = "Target", surname = "One", level = 20, class = "MAGE" }
    env.FireEvent("PLAYER_TARGET_CHANGED")
    addon.SetAddonEnabled(true)
    H.same(env.List(), { "No recipients yet" }, "Bob was not recorded")
    H.eq(next(env.ForeverEnhancedMailboxDB.known), nil, "nor the target")
end)

H.test("Defaults keeps your characters and recipients; broken saved lists are cleaned", function()
    local _, env = Login(SHAPRI)
    local addon
    addon, env = Login(ELFIEHU, Logout(env))
    env.Mail("Bob")
    addon.settings:ResetSet("*")
    H.eq(#env.List(), 2, "both stay")
    _, env = Login(ELFIEHU, { settings = {}, db = { characters = { a = 1, b = { name = "X" }, ["6842|shapri estess"] = {
        name = "Shapri Estess", realm = "6842", faction = "Alliance", level = "ten" } },
        recents = { ["6842|Alliance"] = { { name = "Bob", time = 5 }, { name = 7, time = 1 }, "x" }, c = 3 },
        known = { d = 4, e = { seen = 1, level = -3 } } } })
    H.same(env.List(), { "Bob (unknown)", "Shapri (unknown)" }, "what could be kept")
    _, env = Login(ELFIEHU, { settings = {}, db = "broken" })
    H.same(env.List(), { "No recipients yet" }, "a new start")
end)

H.test("saved recipients whose key is no text are dropped, the login goes on and trims the players (FRV-997)", function()
    local addon = H.LoadAddon(FOLDER, { "Locale.lua", "Core.lua", "RecipientList.lua" })
    local known = {}
    for i = 1, addon.KNOWN_MAX + 5 do known["6842|player" .. i] = { seen = i, level = 3 } end
    local _, env = Login(ELFIEHU, { settings = {}, db = { known = known, recents = {
        { { name = "Bob", time = 5 } }, [true] = { { name = "Dan", time = 6 } },
        ["6842|Alliance"] = { { name = "Player1", time = 5 } } } } })
    H.same(env.List(), { "Player1 (level 3)" }, "the readable list stays")
    local db = env.ForeverEnhancedMailboxDB
    H.eq(db.recents[1], nil, "a number as the key")
    H.eq(db.recents[true], nil, "a boolean as the key")
    local count = 0
    for _ in pairs(db.known) do count = count + 1 end
    H.eq(count, addon.KNOWN_MAX, "the players seen are trimmed")
    H.eq(db.known["6842|player1"] ~= nil, true, "the recipient's own record stays")
end)
