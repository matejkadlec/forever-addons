local H = require("harness")

-- ForeverEnhancedMailbox's subject of a mail that sends only gold (FRV-672): the pure rule (ns.NextSubject), then the
-- AddOn on a faked Send Mail whose functions do what Blizzard's MailFrame.lua does with the subject, the money and the
-- attachments. The client may run a box's OnTextChanged at once or a moment later, so each scene runs both ways.

local FOLDER = "addons/ForeverEnhancedMailbox"
local FILES = { "JimsForeverAddOns.lua", "JimsForeverSettings.lua", "Locale.lua", "Core.lua",
    "CoreSelection.lua", "CoreRun.lua", "CoreInbox.lua", "CorePick.lua", "RecipientList.lua", "SettingsList.lua",
    "ForeverEnhancedMailbox.lua", "Inbox.lua", "Collect.lua", "Letters.lua", "Commands.lua", "MailButton.lua", "Picks.lua", "PickButton.lua",
    "Selection.lua", "RowColors.lua", "Recipients.lua", "GoldSubject.lua", "SettingsPanel.lua" }

-- Load the AddOn with Send Mail open; late: OnTextChanged waits for env.Settle()
local function Load(late, settings)
    local ns, env = H.LoadAddon(FOLDER, FILES)
    -- (Forever Free Market is not installed: PickButton.lua asks)
    env.C_AddOns.IsAddOnLoaded = function() return false, false end
    env.C_AddOns.DoesAddOnExist = function() return false end
    local pending = {}
    local function Box(name)
        local box = env.CreateFrame(nil, name)
        box.text, box.handlers = "", {}
        function box:GetText() return self.text end
        function box:HookScript(script, handler)
            if script == "OnTextChanged" then table.insert(self.handlers, handler) end
        end
        local function Changed(userInput)
            for _, handler in ipairs(box.handlers) do handler(box, userInput) end
        end
        function box:SetText(text)
            text = tostring(text):sub(1, 64)
            if text == self.text then return end
            self.text = text
            if late then pending[#pending + 1] = function() Changed(false) end else Changed(false) end
        end
        function box:Type(text)
            self.text = text
            if late then pending[#pending + 1] = function() Changed(true) end else Changed(true) end
            env.Settle()
        end
        return box
    end
    function env.Settle()
        while #pending > 0 do table.remove(pending, 1)() end
    end
    env.OpenAllMail = env.CreateFrame(nil, "OpenAllMail")
    function env.OpenAllMail:IsEnabled() return true end
    env.InboxFrame = env.CreateFrame(nil, "InboxFrame")
    env.SendMailFrame = env.CreateFrame(nil, "SendMailFrame")
    local to, subject = Box("SendMailNameEditBox"), Box("SendMailSubjectEditBox")
    local money = env.CreateFrame(nil, "SendMailMoney")
    money.gold, money.silver, money.copper = Box(), Box(), Box()
    env.MoneyInputFrame_GetCopper = function(frame)
        local function Number(box) return box.text ~= "" and box.text + 0 or 0 end
        return Number(frame.copper) + Number(frame.silver) * 100 + Number(frame.gold) * 10000
    end
    env.cod = false
    env.SendMailCODButton = env.CreateFrame(nil, "SendMailCODButton")
    function env.SendMailCODButton:GetChecked() return env.cod end
    env.SendMail = function() end
    env.GetInboxNumItems = function() return 0, 0 end
    -- the attachments: { [slot] = { name, count } }
    env.ATTACHMENTS_MAX_SEND = 12
    env.attached = {}
    env.HasSendMailItem = function(slot) return env.attached[slot] ~= nil end
    env.GetSendMailItem = function(slot)
        local item = env.attached[slot]
        if item then return item[1], 1, 1, item[2], 1 end
    end
    -- Blizzard's SendMailFrame_Update and SendMailFrame_Reset, the parts on the subject
    local previousItem
    env.SendMailFrame_Update = function()
        local count, title = 0, nil
        for slot = 1, 12 do
            local item = env.attached[slot]
            if item then
                count = count + 1
                if not title and item[1] then
                    title = item[2] <= 1 and item[1] or item[1] .. " (" .. item[2] .. ")"
                end
            end
        end
        if count > 0 then
            if subject:GetText() == "" or subject:GetText() == previousItem then
                subject:SetText(title or "")
                previousItem = title or ""
            end
        else
            if subject:GetText() == previousItem then subject:SetText("") end
            previousItem = ""
            env.cod = false
        end
    end
    env.SendMailFrame_Reset = function()
        to:SetText("")
        subject:SetText("")
        env.SendMailFrame_Update()
        for _, key in ipairs({ "gold", "silver", "copper" }) do money[key]:SetText("") end
    end
    local saved = {}
    for key, value in pairs(settings or {}) do saved[key] = value end
    env.ForeverEnhancedMailboxSettings = saved
    env.FireEvent("ADDON_LOADED", "ForeverEnhancedMailbox")
    env.FireEvent("PLAYER_LOGIN")
    env.SendMailFrame_Update()
    -- attach (or take off, nil) items, as MAIL_SEND_INFO_UPDATE brings it to Blizzard's frame
    function env.Attach(items)
        env.attached = items or {}
        env.SendMailFrame_Update()
        env.Settle()
    end
    return ns, env, subject, money
end

-- A scene with OnTextChanged at once and a moment later
local function Scene(name, settings, scene)
    for _, late in ipairs({ false, true }) do
        H.test(name .. (late and " (OnTextChanged a moment later)" or ""), function() scene(Load(late, settings)) end)
    end
end

H.test("the rule: which subject follows, and whether it is automatic", function()
    local ns = H.LoadAddon(FOLDER, { "Locale.lua", "Core.lua", "GoldSubject.lua" })
    local function Rule(expected, auto, ...)
        local subject, automatic = ns.NextSubject(...)
        H.eq(subject, expected, "the subject")
        H.eq(automatic, auto, "automatic")
    end
    Rule("gold", "gold", "", nil, 1, nil)
    Rule("", nil, "", nil, 0, nil)
    Rule("rent", nil, "rent", nil, 5, nil)
    Rule("gold", "gold", "gold", "gold", 7, nil)
    Rule("", nil, "gold", "gold", 0, nil)
    -- "gold" the player typed, and a subject changed since
    Rule("gold", nil, "gold", nil, 0, nil)
    Rule("gold!", nil, "gold!", "gold", 0, nil)
    -- with an item: only the automatic subject gives way
    Rule("Linen", "Linen", "gold", "gold", 5, "Linen")
    Rule("", nil, "gold", "gold", 5, "")
    Rule("gold", nil, "gold", nil, 5, "Linen")
    Rule("gold", "gold", "Linen", "Linen", 5, nil)
end)

Scene("5g into an empty mail: the subject is gold; back to 0 it is empty again", nil, function(_, _, subject, money)
    money.gold:Type("5")
    H.eq(subject:GetText(), "gold", "filled")
    money.gold:Type("50")
    H.eq(subject:GetText(), "gold", "more gold")
    money.gold:Type("")
    H.eq(subject:GetText(), "", "cleared")
    money.copper:Type("1")
    H.eq(subject:GetText(), "gold", "any amount")
    money.copper:Type("0")
    H.eq(subject:GetText(), "", "a typed 0")
end)

Scene("a subject the player typed is kept, also one that reads gold", nil, function(_, env, subject, money)
    subject:Type("rent")
    money.gold:Type("5")
    H.eq(subject:GetText(), "rent", "kept")
    money.gold:Type("")
    H.eq(subject:GetText(), "rent", "still")
    subject:Type("")
    money.gold:Type("5")
    subject:Type("gol")
    subject:Type("gold")
    money.gold:Type("")
    H.eq(subject:GetText(), "gold", "typed again: the player's")
    env.Attach({ { "Linen Cloth", 5 } })
    H.eq(subject:GetText(), "gold", "an item leaves it")
end)

Scene("the player empties the automatic subject: it stays empty while nothing else changes", nil,
    function(_, _, subject, money)
        money.gold:Type("5")
        subject:Type("")
        H.eq(subject:GetText(), "", "empty to type in")
        subject:Type("for you")
        money.gold:Type("6")
        H.eq(subject:GetText(), "for you", "the player's")
    end)

Scene("an item attached after the gold gives its name, taken off again: gold", nil, function(_, env, subject, money)
    money.gold:Type("5")
    env.Attach({ { "Linen Cloth", 5 }, { "Copper Ore", 1 } })
    H.eq(subject:GetText(), "Linen Cloth (5)", "the first item with its count")
    env.Attach({ [2] = { "Copper Ore", 1 } })
    H.eq(subject:GetText(), "Copper Ore", "the item left")
    env.Attach(nil)
    H.eq(subject:GetText(), "gold", "only gold again")
    env.Attach({ { "Copper Ore", 1 } })
    money.gold:Type("")
    env.Attach(nil)
    H.eq(subject:GetText(), "", "nothing left")
end)

Scene("an item whose name is not known yet: the game fills it in with its next update", nil,
    function(_, env, subject, money)
        money.gold:Type("5")
        env.Attach({ { nil, 1 } })
        H.eq(subject:GetText(), "", "no name yet")
        env.Attach({ { "Copper Ore", 1 } })
        H.eq(subject:GetText(), "Copper Ore", "the name")
    end)

Scene("a name longer than the box is cut and still gives way", nil, function(_, env, subject, money)
    money.gold:Type("5")
    env.Attach({ { ("x"):rep(80), 1 } })
    H.eq(#subject:GetText(), 64, "cut")
    env.Attach(nil)
    H.eq(subject:GetText(), "gold", "gold again")
end)

Scene("an item first, then money or a COD price: the game's own subject stays", nil, function(_, env, subject, money)
    env.Attach({ { "Linen Cloth", 5 } })
    money.gold:Type("5")
    H.eq(subject:GetText(), "Linen Cloth (5)", "money sent along")
    env.cod = true
    money.gold:Type("7")
    H.eq(subject:GetText(), "Linen Cloth (5)", "COD")
    subject:Type("")
    money.gold:Type("8")
    H.eq(subject:GetText(), "", "no gold subject for a COD price")
end)

Scene("a sent mail leaves an empty form", nil, function(_, env, subject, money)
    money.gold:Type("5")
    money.silver:Type("20")
    env.SendMailFrame_Reset()
    env.Settle()
    H.eq(subject:GetText(), "", "no subject")
    money.gold:Type("3")
    H.eq(subject:GetText(), "gold", "the next mail")
end)

Scene("the setting or the AddOn off: nothing", { goldSubject = false }, function(ns, env, subject, money)
    money.gold:Type("5")
    env.Attach({ { "Copper Ore", 1 } })
    env.Attach(nil)
    H.eq(subject:GetText(), "", "nothing filled in")
    ns.SetOption("goldSubject", true)
    money.gold:Type("6")
    H.eq(subject:GetText(), "gold", "on")
    ns.SetAddonEnabled(false)
    money.gold:Type("")
    H.eq(subject:GetText(), "gold", "off: left alone")
end)

H.test("values the client hides: the subject is left alone", function()
    local _, env, subject, money = Load(false)
    local SECRET = {}
    env.issecretvalue = function(value) return value == SECRET end
    env.MoneyInputFrame_GetCopper = function() return SECRET end
    money.gold:Type("5")
    H.eq(subject:GetText(), "", "a hidden amount")
end)
