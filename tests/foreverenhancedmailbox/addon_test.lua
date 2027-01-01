local H = require("harness")

-- ForeverEnhancedMailbox loaded whole on stubs (FRV-178): the arrow on a faked Open All and its menu, Collect gold
-- and Collect items on a faked inbox whose server answers each take a moment later (money arriving, emptied mails
-- leaving the list, MAIL_SUCCESS / MAIL_FAILED), COD and GM mail never touched, the COD read right before every call,
-- the free bag slots rule, a mail that does not empty, every way a run stops, the chat lines, the take functions
-- called as globals at call time, the Shift+click hint, /fem and the saved settings. Since 1.1: the mail types
-- (FRV-348: the invoice and the subjects, the menu's submenu, /fem types and type), stacks topped up at the free slots
-- limit (FRV-349: bags with stacks, a server that merges an item into one), going on after the inbox refreshed
-- (FRV-350: mail held back on the server, C_Mail.CanCheckInbox and CheckInbox). Since 1.2: Collect gold and items
-- (FRV-351), the selection's checkboxes on the inbox's 7 rows and Collect selected (FRV-352: pages, mails leaving,
-- a selected mail that changed). Since 1.3: Collect gold by itself when the mailbox opens (FRV-603), free room only in
-- normal bags (FRV-656), the rows' background colors (FRV-657) and the settings page (FRV-659). Since 1.6: a
-- right-click on the arrow, a sound at the end, the boxes' switch (FRV-593). Since 1.7: empty letters from the game
-- deleted (FRV-1259). Since 1.8.2: the "#" button and its collection for a pick of Forever Free Market (FRV-1247). The client's answers
-- are faked here; whether the live client answers like this is the in-game test's job.

local FOLDER = "addons/ForeverEnhancedMailbox"
local FILES = { "JimsForeverAddOns.lua", "JimsForeverSettings.lua", "Locale.lua", "Core.lua",
    "CoreSelection.lua", "CoreRun.lua", "CoreInbox.lua", "CorePick.lua", "RecipientList.lua", "SettingsList.lua",
    "ForeverEnhancedMailbox.lua", "Inbox.lua", "Collect.lua", "Letters.lua", "Commands.lua", "MailButton.lua",
    "Picks.lua", "PickButton.lua", "Selection.lua", "RowColors.lua", "Recipients.lua", "GoldSubject.lua", "SettingsPanel.lua" }

-- A value the fake client hides (issecretvalue is true only for it)
local SECRET = setmetatable({}, { __tostring = function() return "SECRET" end })

-- A chat line without its color codes
local function Plain(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The chat lines (plain) that contain a text
local function Printed(env, text)
    local found = {}
    for _, line in ipairs(env.printed) do
        local plain = Plain(line)
        if plain:find(text, 1, true) then found[#found + 1] = plain end
    end
    return found
end

-- A mail of the fake inbox: { sender, subject, money, cod, gm, text (a letter: the server keeps the mail when it is
-- empty), fromGame (it cannot be answered), returned, noDelete (it can only be returned), reportable (a player's mail), hide =
-- { [field] = true } (values the client hides), invoice (GetInboxInvoiceInfo's type), days (days left, 29 unless set), items = { [slot] = { itemID, count,
-- name } } }
local function Mail(fields)
    fields.sender = fields.sender or "Auction House"
    fields.subject = fields.subject or "Mail"
    fields.money = fields.money or 0
    fields.cod = fields.cod or 0
    fields.items = fields.items or {}
    return fields
end

local function ItemCount(mail)
    local count = 0
    for _ in pairs(mail.items) do count = count + 1 end
    return count
end

-- Frame methods the AddOn's states need: enabled, the normal texture, visible, hooked scripts
local function Extend(frame)
    function frame:SetEnabled(on) self.enabled = on and true or false end
    function frame:Enable() self.enabled = true end
    function frame:Disable() self.enabled = false end
    function frame:IsEnabled() return self.enabled ~= false end
    function frame:SetNormalTexture(texture) self.normalTexture = texture end
    function frame:IsVisible() return self.shown == true end
    frame.hooks = {}
    function frame:HookScript(name, fn) self.hooks[name] = fn end
    function frame:SetChecked(on) self.checked = on and true or false end
    function frame:GetChecked() return self.checked == true end
    return frame
end

-- Load the AddOn with the faked mail frame and server; returns ns, env and what the fakes recorded
local function Load(options)
    options = options or {}
    local ns, env = H.LoadAddon(FOLDER, FILES)
    local seen = { takes = {}, log = {}, violations = {}, headerReads = {}, checks = {} }
    env.clock = 1795400000
    env.money = 0
    env.free = options.free or 20
    env.quiverFree = options.quiverFree or 0
    env.mails = options.mails or {}
    env.serverTotal = options.serverTotal
    -- mail the server holds back: the next list (a refresh) brings it into the inbox, up to 100 shown
    env.serverQueue = options.serverQueue or {}
    -- the backpack's stacks { itemID, count }, and the most of an item one stack holds (1 unless a test says more:
    -- nothing tops up a stack then, as in 1.0)
    env.bagItems = options.bagItems or {}
    env.maxStack = options.maxStack or {}
    -- C_Mail.CanCheckInbox()'s answer
    env.canCheck, env.checkSeconds = false, 27
    -- the subjects of the English client (GlobalStrings)
    env.AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
    env.AUCTION_WON_MAIL_SUBJECT = "Auction won: %s"
    env.AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
    env.AUCTION_REMOVED_MAIL_SUBJECT = "Auction cancelled: %s"
    env.AUCTION_OUTBID_MAIL_SUBJECT = "Outbid on %s"
    env.AUCTION_INVOICE_MAIL_SUBJECT = "Sale Pending: %s"
    env.modifier = "SHIFT"
    env.issecretvalue = function(value) return value == SECRET end

    -- the frames of this test keep a few more states than the shared stubs (the AddOn's own arrow gets them after
    -- it is made: its files took CreateFrame at load)
    local createFrame = env.CreateFrame
    env.CreateFrame = function(...)
        return Extend(createFrame(...))
    end

    -- the inbox: GetInboxHeaderInfo returns what Blizzard's MailFrame.lua names (itemCount nil without items)
    env.GetInboxNumItems = function() return #env.mails, env.serverTotal or (#env.mails + #env.serverQueue) end
    env.GetInboxInvoiceInfo = function(index)
        local mail = env.mails[index]
        if not (mail and mail.invoice) then return nil end
        return mail.invoice, "Linen Cloth", "Buyer", 100, 100, 0, 5, 0, nil, nil, 1
    end
    env.GetInboxHeaderInfo = function(index)
        local mail = env.mails[index]
        seen.log[#seen.log + 1] = { "header", index }
        if not mail then return nil end
        seen.headerReads[mail] = (seen.headerReads[mail] or 0) + 1
        -- a mail that turns COD after it was read once (between the reading and the call)
        local cod = mail.cod
        if mail.codAfterFirstRead and seen.headerReads[mail] > 1 then cod = mail.codAfterFirstRead end
        local count = ItemCount(mail)
        -- the first item: the lowest slot that holds one
        local first
        for slot = 1, 16 do
            if not first and mail.items[slot] then first = mail.items[slot] end
        end
        if mail.onRead then mail.onRead(seen.headerReads[mail]) end
        local function Show(field, value)
            if mail.hide and mail.hide[field] then return SECRET end
            return value
        end
        return "package", "stationery", Show("sender", mail.sender), Show("subject", mail.subject),
            Show("money", mail.money), Show("cod", cod), Show("days", mail.days or 29),
            Show("items", count > 0 and count or nil), false, Show("returned", mail.returned == true),
            mail.text == true, Show("canReply", not mail.fromGame), Show("isGM", mail.gm == true),
            first and (first.count or 1) or nil, first and ("item:" .. first.itemID) or nil
    end
    -- (mail.readableAt: until then the game lists none of its attachments; mail.namedAt: until then it does not name them)
    env.HasInboxItem = function(index, slot)
        local mail = env.mails[index]
        return mail ~= nil and mail.items[slot] ~= nil and env.clock >= (mail.readableAt or 0)
    end
    env.GetInboxItem = function(index, slot)
        local item = env.mails[index] and env.mails[index].items[slot]
        if not item or env.clock < (env.mails[index].namedAt or 0) then return nil end
        return item.name or ("Item " .. item.itemID), item.itemID, 133971, item.count or 1, 1, true, false
    end

    -- the server: a take is answered 0.1 s later (env.latency); env.pending while it waits
    env.latency = 0.1
    local function Take(kind, index, slot)
        local mail = env.mails[index]
        seen.takes[#seen.takes + 1] = { kind = kind, index = index, slot = slot, mail = mail }
        seen.log[#seen.log + 1] = { "take", index }
        if not mail or mail.cod > 0 or mail.codAfterFirstRead or mail.gm then
            seen.violations[#seen.violations + 1] = string.format("%s on mail %d", kind, index)
        end
        env.pending = { kind = kind, mail = mail, slot = slot, at = env.clock, number = #seen.takes }
    end
    -- the takes, by their number, that the server refuses once; those the inbox shows only some seconds after the
    -- answer { after = seconds, says = MAIL_SUCCESS comes with the answer }; and until when it refuses every take
    env.refuse, env.lateTakes, env.refuseUntil = {}, {}, 0
    env.TakeInboxMoney = function(index) Take("money", index) end
    env.TakeInboxItem = function(index, slot) Take("item", index, slot) end
    -- the stack in the bags an item goes into whole, nil when there is none (env.noMerge: never)
    function env.StackFor(item)
        for _, carried in ipairs(env.bagItems) do
            if not env.noMerge and carried.itemID == item.itemID
                and (env.maxStack[item.itemID] or 1) - carried.count >= (item.count or 1) then
                return carried
            end
        end
    end
    -- what a take that worked does: the money or the item is yours
    function env.Arrive(take)
        if take.kind == "money" then
            env.money = env.money + take.mail.money
            return
        end
        local item = take.mail.items[take.slot]
        local stack = env.StackFor(item)
        if stack then
            stack.count = stack.count + (item.count or 1)
        else
            env.bagItems[#env.bagItems + 1] = { itemID = item.itemID, count = item.count or 1 }
            env.free = env.free - 1
        end
    end
    -- and what the inbox shows of it: it is gone from its mail, an emptied mail without a letter leaves the list
    function env.Leave(take)
        local mail = take.mail
        if take.kind == "money" then mail.money = 0 else mail.items[take.slot] = nil end
        if mail.money == 0 and ItemCount(mail) == 0 and not mail.text then
            env.emptied[#env.emptied + 1] = { mail = mail, at = env.clock + env.rowStays }
            env.DropRows()
        end
    end
    -- the row of an emptied mail leaves the list, at once or env.rowStays seconds later
    env.emptied, env.rowStays = {}, 0
    function env.DropRows()
        for i = #env.emptied, 1, -1 do
            if env.clock >= env.emptied[i].at then
                local gone = table.remove(env.emptied, i).mail
                for index, other in ipairs(env.mails) do
                    if other == gone then table.remove(env.mails, index) break end
                end
                if env.serverTotal then env.serverTotal = env.serverTotal - 1 end
            end
        end
    end
    -- the delete call: the mail leaves with the server's answer (env.keepsLetters: never)
    seen.deletes = {}
    env.DeleteInboxItem = function(index)
        local mail = env.mails[index]
        seen.deletes[#seen.deletes + 1] = { mail = mail, index = index, at = env.clock }
        if env.pending then seen.violations[#seen.violations + 1] = "deleted while a command was pending" end
        env.pending = { kind = "delete", mail = mail, at = env.clock, number = 0 }
    end
    env.InboxItemCanDelete = function(index) return env.mails[index] ~= nil and not env.mails[index].noDelete end
    env.CanComplainInboxItem = function(index) return env.mails[index] ~= nil and env.mails[index].reportable == true end
    env.UNKNOWN = "Unknown"
    env.UnitNameUnmodified = function() return "Elfiehu", "Ntress" end
    env.UnitGUID = function() return "Player-6842-00CB83C3" end
    env.UnitFactionGroup = function() return "Alliance", "Alliance" end
    env.UnitClass = function() return "Hunter", "HUNTER", 3 end
    env.UnitLevel = function() return 60 end
    -- what the AddOn must never call
    for _, name in ipairs({ "ReturnInboxItem", "TakeInboxTextItem", "AutoLootMailItem" }) do
        env[name] = function() seen.violations[#seen.violations + 1] = name end
    end
    env.C_Mail = {
        IsCommandPending = function() return env.pending ~= nil end,
        CanCheckInbox = function() return env.canCheck, env.checkSeconds end
    }
    -- the next list: the inbox fills up to 100 mails from what the server held back
    function env.DeliverList()
        while #env.mails < 100 and #env.serverQueue > 0 do
            env.mails[#env.mails + 1] = table.remove(env.serverQueue, 1)
        end
        env.FireEvent("MAIL_INBOX_UPDATE")
    end
    -- the AddOn asks for the list itself: never while the game says no; the list comes unless env.noList
    env.CheckInbox = function()
        seen.checks[#seen.checks + 1] = env.clock
        if not env.canCheck then
            seen.violations[#seen.violations + 1] = "CheckInbox while CanCheckInbox says no"
        end
        if not env.noList then env.DeliverList() end
    end
    env.GetMoney = function() return env.money end
    env.C_Container = {
        -- the backpack holds env.bagItems and env.free empty slots, bag 1 is a quiver (family 1) with env.quiverFree
        -- (env.bags[bag] = { free, family, item, class, subclass, stacks }: the bags of a test about the bags themselves)
        GetContainerNumFreeSlots = function(bag)
            local other = env.bags[bag]
            if other then return other.free, other.family end
            if bag == 0 then return env.free, 0 end
            if bag == 1 then return env.quiverFree, 1 end
            return 0, nil
        end,
        GetContainerNumSlots = function(bag)
            local other = env.bags[bag]
            if other then return #(other.stacks or {}) + other.free end
            if bag == 0 then return #env.bagItems + env.free end
            if bag == 1 then return env.quiverFree end
            return 0
        end,
        ContainerIDToInventoryID = function(bag) return 30 + bag end,
        GetContainerItemInfo = function(bag, slot)
            local other = env.bags[bag]
            local stack = other and (other.stacks or {})[slot] or bag == 0 and env.bagItems[slot]
            if not stack then return nil end
            return { itemID = stack.itemID, stackCount = stack.count, isLocked = stack.locked == true,
                iconFileID = 1, hyperlink = "", itemName = "Item " .. stack.itemID }
        end
    }
    env.C_Item = {
        GetItemMaxStackSizeByID = function(itemID) return env.maxStack[itemID] or 1 end,
        GetItemInfoInstant = function(itemID)
            for _, bag in pairs(env.bags) do
                if bag.item == itemID and bag.class then return itemID, "", "", "", 0, bag.class, bag.subclass end
            end
        end
    }
    env.bags = options.bags or {}
    env.GetInventoryItemID = function(unit, slot)
        local bag = unit == "player" and env.bags[slot - 30]
        return bag and bag.item or nil
    end
    env.BACKPACK_CONTAINER = 0
    env.NUM_BAG_SLOTS = 4
    env.GetModifiedClick = function() return env.modifier end

    -- the mail frame (Blizzard_MailFrame): MailFrame, its InboxFrame and the Open All button with its mixin
    env.MailFrame = env.CreateFrame(nil, "MailFrame")
    env.MailFrame:Show()
    env.InboxFrame = env.CreateFrame(nil, "InboxFrame")
    env.InboxFrame:Show()
    -- the inbox's 7 rows (MailItemTemplate): InboxFrame:Update shows a row's button with the index of its mail, as
    -- Blizzard's InboxMixin:Update does for the page shown; Blizzard's MailFrame calls it at every MAIL_INBOX_UPDATE
    env.InboxFrame.pageNum = 1
    for i = 1, 7 do
        local row = env.CreateFrame(nil, "MailItem" .. i, env.InboxFrame)
        -- the textures the AddOn makes on a row, with their colors
        row.made = {}
        function row:CreateTexture()
            local texture = createFrame()
            function texture:SetColorTexture(...) self.color = { ... } end
            self.made[#self.made + 1] = texture
            return texture
        end
        env.CreateFrame(nil, "MailItem" .. i .. "Button", env["MailItem" .. i])
    end
    function env.InboxFrame:Update()
        for i = 1, 7 do
            local button = env["MailItem" .. i .. "Button"]
            local index = (self.pageNum - 1) * 7 + i
            if index <= #env.mails then
                button.index = index
                button:Show()
            else
                button:Hide()
            end
        end
    end
    env.InboxFrame:Update()
    env.MailFrame:RegisterEvent("MAIL_INBOX_UPDATE")
    env.MailFrame:SetScript("OnEvent", function() env.InboxFrame:Update() end)
    -- a page turn (Blizzard's InboxNextPageMixin / InboxPrevPageMixin)
    function env.TurnPage(page)
        env.InboxFrame.pageNum = page
        env.InboxFrame:Update()
    end
    env.OpenAllMail = env.CreateFrame(nil, "OpenAllMail")
    env.OpenAllMail:Show()
    function env.OpenAllMail:StartOpening() self:Disable() end
    function env.OpenAllMail:StopOpening() self:Enable() end
    -- Blizzard's row tooltip: it sets the owner (which clears the lines) and adds its own line
    env.GameTooltip = env.CreateFrame(nil, "GameTooltip")
    env.GameTooltip.lines = {}
    function env.GameTooltip:SetOwner(owner) self.owner = owner; self.lines = {} end
    function env.GameTooltip:SetText(text) self.lines = { text } end
    function env.GameTooltip:AddLine(text) self.lines[#self.lines + 1] = text end
    function env.GameTooltip:IsOwned(frame) return self.owner == frame end
    env.InboxFrameItem_OnEnter = function(row)
        env.GameTooltip:SetOwner(row)
        env.GameTooltip:AddLine("Blizzard's line")
    end
    -- the menu: the generator runs on a recorder of its entries; a button with entries of its own is a submenu
    local function Description(entry)
        entry.entries = {}
        function entry:CreateTitle(text) self.entries[#self.entries + 1] = { kind = "title", text = text } end
        function entry:CreateDivider() self.entries[#self.entries + 1] = { kind = "divider" } end
        function entry:CreateButton(text, callback)
            local button = Description({ kind = "button", text = text, callback = callback, enabled = true,
                initializers = {} })
            function button:SetEnabled(on) self.enabled = on end
            function button:AddInitializer(fn) self.initializers[#self.initializers + 1] = fn end
            function button:SetTooltip(fn) self.tooltip = fn end
            self.entries[#self.entries + 1] = button
            return button
        end
        function entry:CreateCheckbox(text, isSelected, setSelected, data)
            local checkbox = { kind = "checkbox", text = text, isSelected = isSelected, setSelected = setSelected,
                data = data }
            self.entries[#self.entries + 1] = checkbox
            return checkbox
        end
        return entry
    end
    env.MenuUtil = {
        CreateContextMenu = function(owner, generator)
            local root = Description({})
            generator(owner, root)
            env.menu = root.entries
        end
    }
    -- Forever Free Market (FRV-1247): not installed unless a test says so (env.market: PickWorld below)
    env.C_AddOns.IsAddOnLoaded = function(name)
        if name == "ForeverFreeMarket" then
            return env.market ~= nil and env.market.loaded == true, env.market ~= nil and env.market.loaded == true
        end
        return true, true
    end
    env.C_AddOns.DoesAddOnExist = function(name) return name ~= "ForeverFreeMarket" or env.market ~= nil end
    env.C_AddOns.GetAddOnEnableState = function() return env.market and env.market.state or 0 end
    env.UnitName = function() return "Elfiehu" end
    env.GetInboxItemLink = function(index, slot)
        seen.links = (seen.links or 0) + 1
        local item = env.mails[index] and env.mails[index].items[slot]
        return item and (item.link or "item:" .. item.itemID) or nil
    end
    -- the tests of the runs keep no free slot and start every run themselves, unless they say otherwise ({}: a player
    -- without saved settings)
    env.ForeverEnhancedMailboxSettings = options.settings or { keepFree = 0, autoItems = false, autoGold = false }
    env.FireEvent("ADDON_LOADED", "ForeverEnhancedMailbox")
    env.FireEvent("PLAYER_LOGIN")
    if env.ForeverEnhancedMailboxButton then
        Extend(env.ForeverEnhancedMailboxButton)
        ns.RefreshButton()
    end
    if env.ForeverEnhancedMailboxPickButton then
        Extend(env.ForeverEnhancedMailboxPickButton)
        ns.RefreshButton()
    end
    -- the selection's checkboxes, made the same way
    if env.ForeverEnhancedMailboxSelect1 then
        for i = 1, 7 do Extend(env["ForeverEnhancedMailboxSelect" .. i]) end
        ns.RefreshSelection()
    end
    env.printed = {}
    return ns, env, seen
end

-- The server answers a waiting take: the money arrives, an item goes into the bags (or fails), an emptied mail
-- without a letter leaves the list; MAIL_SUCCESS / MAIL_FAILED and MAIL_INBOX_UPDATE follow
local function Answer(env)
    env.DropRows()
    -- the inbox shows what a take did that was answered before
    local late = env.late
    if late and env.clock >= late.at then
        env.late = nil
        env.Leave(late)
        env.FireEvent("MAIL_INBOX_UPDATE")
    end
    local pending = env.pending
    if not pending or env.clock < pending.at + env.latency or env.neverAnswer then return end
    env.pending = nil
    local mail = pending.mail
    if pending.kind == "delete" and not env.keepsLetters then
        for index, other in ipairs(env.mails) do
            if other == mail then table.remove(env.mails, index) break end
        end
        env.FireEvent("MAIL_INBOX_UPDATE")
        return
    end
    if not mail or mail.stuck or pending.kind == "delete" then
        -- a mail that does not empty: answered, nothing changed
        env.FireEvent("MAIL_INBOX_UPDATE")
        return
    end
    local item = pending.kind == "item" and mail.items[pending.slot] or nil
    local itemID = item and item.itemID
    -- refused: once, for a while, always, or because the server took it before and the inbox does not show it yet
    if env.refuse[pending.number] or env.clock < env.refuseUntil or mail.refused
        or (env.late and env.late.mail == mail and env.late.kind == pending.kind and env.late.slot == pending.slot) then
        env.FireEvent("MAIL_FAILED", itemID)
        env.FireEvent("MAIL_INBOX_UPDATE")
        return
    end
    if pending.kind == "item" then
        -- the item goes into a stack of it with room for all of it (unless env.noMerge), else into an empty slot
        if not item or (item.unique and env.unique and env.unique[item.itemID]) or (not env.StackFor(item)
            and env.free <= 0) then
            env.FireEvent("MAIL_FAILED", itemID)
            env.FireEvent("MAIL_INBOX_UPDATE")
            return
        end
    end
    env.Arrive(pending)
    local slow = not env.late and env.lateTakes[pending.number]
    if slow then
        env.late = { mail = mail, kind = pending.kind, slot = pending.slot, at = env.clock + slow.after }
        if slow.says then env.FireEvent("MAIL_SUCCESS", itemID) end
        return
    end
    env.Leave(pending)
    env.FireEvent("MAIL_SUCCESS", itemID)
    env.FireEvent("MAIL_INBOX_UPDATE")
end

-- The menu's frames are drawn: the initializers of its buttons run (again after a checkbox's Refresh), as the
-- client's menu does; the text a button's frame shows and its enabled state follow them
local function Draw(entries)
    for _, entry in ipairs(entries) do
        if entry.initializers then
            local frame = { fontString = { SetTextToFit = function(_, text) entry.text = text end } }
            for _, initializer in ipairs(entry.initializers) do initializer(frame, entry) end
        end
        if entry.entries and #entry.entries > 0 then Draw(entry.entries) end
    end
end

-- Let the game run for some seconds in frames of 0.05 s (the server answers, the AddOn's OnUpdate steps); stops
-- early once no collection runs unless keepGoing
local function Run(ns, env, seconds, keepGoing)
    local frames = math.floor((seconds or 30) / 0.05 + 0.5)
    for _ = 1, frames do
        env.clock = env.clock + 0.05
        Answer(env)
        local onUpdate = ns.engine.scripts.OnUpdate
        if onUpdate then onUpdate(ns.engine, 0.05) end
        if not keepGoing and not ns.IsRunning() then return end
    end
end

-- Open the arrow's menu (its frames drawn) and click the entry whose text starts with a text
local function MenuClick(env, prefix)
    local arrow = env.ForeverEnhancedMailboxButton
    arrow.scripts.OnClick(arrow)
    Draw(env.menu)
    for _, entry in ipairs(env.menu) do
        if entry.kind == "button" and entry.text:sub(1, #prefix) == prefix then
            assert(entry.enabled, "menu entry is greyed: " .. entry.text)
            entry.callback()
            return entry
        end
    end
    error("no menu entry " .. prefix)
end

-- Entries as text ("-" a divider, "(off)" a greyed entry, "[x]" / "[ ]" a checkbox, "{...}" a submenu)
local function EntryTexts(entries)
    local texts = {}
    for _, entry in ipairs(entries) do
        if entry.kind == "divider" then
            texts[#texts + 1] = "-"
        elseif entry.kind == "checkbox" then
            texts[#texts + 1] = (entry.isSelected(entry.data) and "[x] " or "[ ] ") .. entry.text
        elseif entry.entries and #entry.entries > 0 then
            texts[#texts + 1] = entry.text .. " {" .. EntryTexts(entry.entries) .. "}"
        else
            texts[#texts + 1] = entry.text .. (entry.enabled == false and " (off)" or "")
        end
    end
    return table.concat(texts, " | ")
end

-- The menu's entries as text, its frames drawn ("-" a divider, "(off)" a greyed entry)
local function MenuTexts(env, keepOpen)
    if not keepOpen then
        env.ForeverEnhancedMailboxButton.scripts.OnClick(env.ForeverEnhancedMailboxButton)
    end
    Draw(env.menu)
    local texts = {}
    for _, entry in ipairs(env.menu) do
        if not (entry.entries and #entry.entries > 0) then texts[#texts + 1] = entry end
    end
    return EntryTexts(texts)
end

-- Click a kind's checkbox in the open menu's "Mail types" submenu (the menu stays open)
local function ClickKind(env, label)
    for _, entry in ipairs(env.menu) do
        if entry.text == "Mail types" then
            for _, checkbox in ipairs(entry.entries) do
                if checkbox.text == label then
                    checkbox.setSelected(checkbox.data)
                    return
                end
            end
        end
    end
    error("no kind " .. label)
end

local function Slash(env, text)
    env.SlashCmdList.FEM(text)
end

-- The summary lines of runs ([FEM] Collected / Nothing ...)
local function Summaries(env)
    local found = {}
    for _, line in ipairs(env.printed) do
        local plain = Plain(line)
        if plain:find("^%[FEM%] Collected") or plain:find("^%[FEM%] Nothing") then found[#found + 1] = plain end
    end
    return found
end

--------------------------------------------------------------------------------
-- The arrow and its menu
--------------------------------------------------------------------------------

H.test("the arrow sits on Open All and its menu shows what waits, greyed when nothing does", function()
    local ns, env = Load({ mails = {
        Mail({ subject = "Auction successful: Linen Cloth", money = 50000 }),
        Mail({ subject = "Auction won: Wool Cloth", items = { [1] = { itemID = 2592, count = 20 } } }),
        Mail({ sender = "Tester", subject = "COD", cod = 9000, items = { [1] = { itemID = 2589 } } })
    } })
    local arrow = env.ForeverEnhancedMailboxButton
    H.eq(arrow ~= nil, true, "arrow created")
    H.eq(arrow:IsShown(), true, "arrow shown")
    H.eq(MenuTexts(env), "Collect gold: 5g | Collect items: 1 item | Collect gold and items: "
        .. "5g and 1 item | Collect selected (0) (off) | Clear selection (off) | - | Settings", "menu")
    ns.SetKeep(4)
    H.eq(MenuTexts(env):match("Collect items: [^|]+"), "Collect items: 1 item, keeps 4 slots free ", "keep 4")
    env.mails = {}
    H.eq(MenuTexts(env), "Collect gold: none waiting (off) | Collect items: none waiting "
        .. "(off) | Collect gold and items: none waiting (off) | Collect selected (0) (off) | Clear selection (off) | - | Settings", "empty inbox")
end)

--------------------------------------------------------------------------------
-- Collect gold
--------------------------------------------------------------------------------

H.test("Collect gold takes the money of every mail but COD and GM mail, top down, and says what arrived", function()
    local ns, env, seen = Load({ mails = {
        Mail({ subject = "Auction successful: Linen Cloth", money = 50000 }),
        Mail({ sender = "Tester", subject = "COD", cod = 9000, items = { [1] = { itemID = 2589 } } }),
        Mail({ sender = "Game Master", subject = "Restored", money = 777, gm = true }),
        Mail({ subject = "Auction successful: Wool Cloth", money = 73456 }),
        Mail({ sender = "Alt", subject = "Gold and a bag", money = 100, items = { [1] = { itemID = 4496 } } })
    } })
    MenuClick(env, "Collect gold")
    H.eq(ns.IsRunning(), true, "running")
    Run(ns, env)
    H.eq(ns.IsRunning(), false, "done")
    H.eq(#seen.violations, 0, "COD or GM touched: " .. table.concat(seen.violations, ", "))
    H.eq(#seen.takes, 3, "three money takes")
    for _, take in ipairs(seen.takes) do H.eq(take.kind, "money", "only money") end
    H.eq(env.money, 123556, "money arrived")
    H.same(Summaries(env), { "[FEM] Collected 12g 35s 56c from 3 mails, 1 GM mail skipped." }, "chat")
    -- the alt's bag is still in its mail, the COD and the GM mail untouched
    H.eq(#env.mails, 3, "mails left")
    H.eq(ItemCount(env.mails[3]), 1, "the bag stays")
end)

H.test("the steps are 0.3 s apart at least and wait for the pending command", function()
    local ns, env, seen = Load({ mails = {
        Mail({ subject = "A", money = 100 }), Mail({ subject = "B", money = 200 })
    } })
    env.latency = 1
    ns.Start("gold")
    Run(ns, env, 0.25, true)
    H.eq(#seen.takes, 1, "the first take at once")
    Run(ns, env, 0.7, true)
    H.eq(#seen.takes, 1, "no second take while the first waits for its answer")
    Run(ns, env, 0.4, true)
    H.eq(#seen.takes, 2, "the second after the answer")
end)

H.test("a mail that does not empty is tried again after the others, four times in all, then left and named", function()
    local ns, env, seen = Load({ mails = {
        Mail({ subject = "Stuck", money = 5000, stuck = true }),
        Mail({ subject = "Fine", money = 2500 })
    } })
    ns.Start("gold")
    Run(ns, env)
    local onStuck = 0
    for _, take in ipairs(seen.takes) do
        if take.mail and take.mail.subject == "Stuck" then onStuck = onStuck + 1 end
    end
    H.eq(onStuck, 4, "one try and one in each of the three later passes")
    H.eq(seen.takes[2].mail.subject, "Fine", "the other mail does not wait for it")
    H.same(Summaries(env), { "[FEM] Collected 25s from 1 mail. The money of 1 mail could not be taken: taking had no "
        .. "effect." }, "chat")
end)

H.test("a stuck mail among identical AH mails: only it is passed over, the others are taken", function()
    local ns, env, seen = Load({ mails = {
        Mail({ subject = "Auction successful: Linen Cloth", money = 5000 }),
        Mail({ subject = "Auction successful: Linen Cloth", money = 5000, stuck = true }),
        Mail({ subject = "Auction successful: Linen Cloth", money = 5000 })
    } })
    ns.Start("gold")
    Run(ns, env)
    local onStuck = 0
    for _, take in ipairs(seen.takes) do
        if take.mail and take.mail.stuck then onStuck = onStuck + 1 end
    end
    H.eq(onStuck, 4, "the stuck mail tried in every pass")
    H.eq(#seen.takes, 6, "and the two others once each")
    H.same(Summaries(env), { "[FEM] Collected 1g from 2 mails. The money of 1 mail could not be taken: taking had no "
        .. "effect." }, "chat")
end)

--------------------------------------------------------------------------------
-- Collect items
--------------------------------------------------------------------------------

H.test("Collect items with Keep free bag slots 4 stops with 4 slots free and says what is left", function()
    local ns, env, seen = Load({ free = 6, mails = {
        Mail({ subject = "Auction won: Linen Cloth", items = { [1] = { itemID = 2589, count = 20 } } }),
        Mail({ subject = "Auction expired: Wool Cloth", items = { [1] = { itemID = 2592 }, [2] = { itemID = 2592 },
            [3] = { itemID = 2592 } } }),
        Mail({ sender = "Alt", subject = "Stuff", money = 300, items = { [1] = { itemID = 4306 }, [5] = { itemID = 4338 } } })
    } })
    ns.SetKeep(4)
    MenuClick(env, "Collect items")
    Run(ns, env)
    H.eq(#seen.violations, 0, "violations")
    H.eq(#seen.takes, 2, "two items")
    H.eq(seen.takes[2].slot, 3, "the highest slot of the second mail")
    H.eq(env.free, 4, "4 slots free")
    H.same(Summaries(env), { "[FEM] Collected 2 items from 2 mails, stopped with 4 bag slots free: 4 items in 2 mails "
        .. "are left, none of them fits into a stack you carry." }, "chat")
    -- with 0 kept the rest comes, the alt's money stays in its mail
    env.printed = {}
    ns.SetKeep(0)
    ns.Start("items")
    Run(ns, env)
    H.same(Summaries(env), { "[FEM] Collected 4 items from 2 mails." }, "the rest")
    H.eq(env.money, 0, "no money taken by Collect items")
    H.eq(#env.mails, 1, "the alt's mail stays with its money")
end)

H.test("three items of one mail count as one mail, two identical mails that leave as two", function()
    local ns, env = Load({ mails = {
        Mail({ subject = "Auction won: Linen Cloth", items = { [1] = { itemID = 2589 } } }),
        Mail({ subject = "Auction won: Linen Cloth", items = { [1] = { itemID = 2589 } } }),
        Mail({ sender = "Alt", subject = "Three", text = true, items = { [1] = { itemID = 1 }, [2] = { itemID = 2 },
            [3] = { itemID = 3 } } })
    } })
    ns.Start("items")
    Run(ns, env)
    H.same(Summaries(env), { "[FEM] Collected 5 items from 3 mails." }, "chat")
    H.eq(#env.mails, 1, "the letter stays in the inbox with its text")
end)

H.test("a unique item you carry is left and counted, everything else is taken", function()
    local ns, env, seen = Load({ mails = {
        Mail({ subject = "Unique", items = { [1] = { itemID = 18154, unique = true } } }),
        Mail({ subject = "Both", items = { [1] = { itemID = 18154, unique = true }, [2] = { itemID = 2589 } } })
    } })
    env.unique = { [18154] = true }
    ns.Start("items")
    Run(ns, env)
    local uniqueTakes = 0
    for _, take in ipairs(seen.takes) do
        if take.mail.items[take.slot] and take.mail.items[take.slot].itemID == 18154 then uniqueTakes = uniqueTakes + 1 end
    end
    H.eq(uniqueTakes, 8, "each of the two in every pass")
    H.same(Summaries(env), { "[FEM] Collected 1 item from 1 mail. 2 items could not be taken: the server refused (for "
        .. "example a unique item you already carry)." }, "chat")
end)

H.test("a quiver's free slots do not count: full bags stop at once and say what is left", function()
    local ns, env, seen = Load({ free = 0, quiverFree = 10, mails = {
        Mail({ subject = "Auction won: Linen Cloth", items = { [1] = { itemID = 2589 } } })
    } })
    ns.Start("items")
    Run(ns, env)
    H.eq(#seen.takes, 0, "no take")
    H.same(Summaries(env), { "[FEM] Nothing collected, stopped, your bags are full: 1 item in 1 mail is left, it fits "
        .. "into no stack you carry." }, "chat")
end)

--------------------------------------------------------------------------------
-- Nothing is left that can be taken (FRV-932)
--------------------------------------------------------------------------------

-- n expired auctions of the same item, one each: identical mails
local function Hats(n)
    local mails = {}
    for i = 1, n do
        mails[i] = Mail({ subject = "Auction expired: Leather Hat", items = { [1] = { itemID = 10044 } } })
    end
    return mails
end

H.test("20 identical mails, one take refused once: all 20 are collected", function()
    local ns, env, seen = Load({ free = 40, mails = Hats(20) })
    env.refuse[6] = true
    ns.Start("items")
    Run(ns, env)
    H.eq(#env.mails, 0, "nothing left")
    H.eq(#seen.takes, 21, "one take more")
    H.eq(env.free, 20, "20 hats in the bags")
    H.same(Summaries(env), { "[FEM] Collected 20 items from 20 mails." }, "chat")
end)

H.test("a server that refuses everything for some seconds: the later passes take it all", function()
    local ns, env = Load({ free = 40, mails = Hats(8) })
    env.refuseUntil = env.clock + 5
    ns.Start("items")
    Run(ns, env)
    H.eq(#env.mails, 0, "nothing left")
    H.same(Summaries(env), { "[FEM] Collected 8 items from 8 mails." }, "chat")
end)

H.test("one mail the server always refuses leaves only itself behind, wherever it sits among 20 identical ones",
    function()
    for _, at in ipairs({ 1, 10, 20 }) do
        local mails = Hats(20)
        mails[at].refused = true
        local ns, env, seen = Load({ free = 40, mails = mails })
        ns.Start("items")
        Run(ns, env)
        H.eq(ns.IsRunning(), false, "the run ends")
        H.eq(#env.mails, 1, "one mail left")
        H.eq(env.mails[1].refused, true, "the refused one")
        H.eq(#seen.takes, 23, "19, and 4 tries of the refused one")
        H.same(Summaries(env), { "[FEM] Collected 19 items from 19 mails. 1 item could not be taken: the server refused "
            .. "(for example a unique item you already carry)." }, "chat")
    end
end)

H.test("a mail always refused does not keep the same item of another mail, refused once, from its next try", function()
    local ns, env = Load({ free = 40, mails = {
        Mail({ subject = "Always refused", refused = true, items = { [1] = { itemID = 10044 } } }),
        Mail({ subject = "Refused once", items = { [1] = { itemID = 10044 } } })
    } })
    env.refuse[2] = true
    ns.Start("items")
    Run(ns, env)
    H.eq(#env.mails, 1, "one mail left")
    H.eq(env.mails[1].subject, "Always refused", "the refused one")
end)

H.test("the inbox shows an answer late: waited for, counted, and no identical mail is left in its place", function()
    for _, case in ipairs({ { after = 1.5 }, { after = 1.5, says = true }, { after = 3 }, { after = 3, says = true },
        { after = 6 } }) do
        local ns, env, seen = Load({ free = 40, mails = Hats(20) })
        env.lateTakes[6] = case
        ns.Start("items")
        Run(ns, env)
        local name = case.after .. " s" .. (case.says and " after MAIL_SUCCESS" or "")
        H.eq(#env.mails, 0, name .. ": nothing left")
        H.eq(env.free, 20, name .. ": 20 hats")
        H.same(Summaries(env), { "[FEM] Collected 20 items from 20 mails." }, name .. ": chat")
        if case.after < 2 then H.eq(#seen.takes, 20, name .. ": no slot taken twice") end
    end
end)

H.test("two late answers one after the other: each is counted once", function()
    for _, says in ipairs({ false, true }) do
        local mails = {}
        for i = 1, 6 do
            mails[i] = Mail({ subject = "Auction expired: Item " .. i, items = { [1] = { itemID = 100 + i } } })
        end
        local ns, env = Load({ free = 40, mails = mails })
        env.lateTakes[1], env.lateTakes[3] = { after = 2.6, says = says }, { after = 4, says = says }
        ns.Start("items")
        Run(ns, env)
        H.eq(#env.mails, 0, "nothing left")
        H.same(Summaries(env), { "[FEM] Collected 6 items from 6 mails." }, "chat")
    end
end)

H.test("the last take of all shows late: the run still ends with everything counted", function()
    for _, after in ipairs({ 1.5, 2.5, 4 }) do
        local ns, env = Load({ mails = { Mail({ subject = "Gold", money = 700 }) } })
        env.lateTakes[1] = { after = after }
        ns.Start("gold")
        Run(ns, env)
        H.eq(#env.mails, 0, "the mail left")
        H.same(Summaries(env), { "[FEM] Collected 7s from 1 mail." }, after .. " s: chat")
    end
end)

H.test("an attachment the game has not loaded is waited for; the menu counts it", function()
    local mails = Hats(3)
    local ns, env = Load({ mails = mails })
    mails[2].readableAt = env.clock + 2.5
    H.eq(MenuTexts(env):match("Collect items: [^|]+"), "Collect items: 3 items ", "the menu")
    ns.Start("items")
    Run(ns, env)
    H.eq(#env.mails, 0, "nothing left")
    H.same(Summaries(env), { "[FEM] Collected 3 items from 3 mails." }, "chat")
end)

H.test("an attachment that never loads: the run ends and says so, it is never nothing to collect", function()
    local mails = Hats(1)
    mails[1].readableAt = math.huge
    local ns, env, seen = Load({ mails = mails })
    ns.Start("items")
    local start = env.clock
    Run(ns, env)
    H.eq(ns.IsRunning(), false, "it ends")
    H.eq(env.clock - start < 10, true, "within some seconds")
    H.eq(#seen.takes, 0, "no take")
    H.same(Summaries(env), { "[FEM] Nothing collected. 1 item could not be taken: the game has not loaded what is in the "
        .. "mail yet." }, "chat")
end)

H.test("attachments the game lists without their item: taken once it names them, else as they are, without a loop",
    function()
    local ns, env = Load({ mails = Hats(6) })
    for _, mail in ipairs(env.mails) do mail.namedAt = env.clock + 2 end
    ns.Start("items")
    Run(ns, env)
    H.same(Summaries(env), { "[FEM] Collected 6 items from 6 mails." }, "named after 2 s")
    ns, env = Load({ mails = Hats(6) })
    for _, mail in ipairs(env.mails) do mail.namedAt = math.huge end
    local start = env.clock
    ns.Start("items")
    Run(ns, env)
    H.same(Summaries(env), { "[FEM] Collected 6 items from 6 mails." }, "never named")
    H.eq(env.clock - start < 15, true, "waited once, not once per item")
end)

H.test("the next inbox list comes before its attachments can be read: they are still collected", function()
    local held = Hats(2)
    local ns, env = Load({ mails = Hats(1), serverQueue = held })
    ns.Start("items")
    Run(ns, env, 3, true)
    H.eq(ns.IsWaiting(), true, "waits for the list")
    for _, mail in ipairs(held) do mail.readableAt = env.clock + 2 end
    env.DeliverList()
    Run(ns, env)
    H.eq(#env.mails, 0, "nothing left")
    H.same(Summaries(env), { "[FEM] Collected 3 items from 3 mails in 2 inbox lists." }, "chat")
end)

H.test("the automatic collection waits for a list whose attachments are not loaded yet", function()
    local mails = Hats(2)
    local ns, env = Load({ settings = {}, mails = mails })
    for _, mail in ipairs(mails) do mail.readableAt = env.clock + 4 end
    env.FireEvent("MAIL_SHOW")
    env.FireEvent("MAIL_INBOX_UPDATE")
    Run(ns, env, 3, true)
    H.eq(#env.printed, 0, "quiet while it waits")
    Run(ns, env, 20, true)
    H.eq(#env.mails, 0, "collected")
    -- they never load: it gives up without a word
    mails = Hats(1)
    mails[1].readableAt = math.huge
    ns, env = Load({ settings = {}, mails = mails })
    env.canCheck, env.checkSeconds = true, 0
    env.FireEvent("MAIL_SHOW")
    Run(ns, env, 40, true)
    H.eq(ns.engine.scripts.OnUpdate, nil, "nothing ticks any more")
    H.eq(#env.printed, 0, "nothing printed")
end)

H.test("trying again keeps every rule: COD, GM, mail types, Keep free bag slots, never delete", function()
    -- the first take is refused; before the next pass the mail turns COD
    local ns, env, seen = Load({ mails = Hats(1) })
    env.refuse[1] = true
    ns.Start("items")
    Run(ns, env, 0.6, true)
    H.eq(ns.IsRunning(), true, "waits for the next pass")
    env.mails[1].cod = 500
    Run(ns, env)
    H.eq(#seen.takes, 1, "not touched again")
    H.eq(#seen.violations, 0, "violations")
    H.same(Summaries(env), { "[FEM] Nothing to collect, 1 COD mail skipped." }, "chat")
    -- the slot the refused item needs is gone by the time of the next pass: the limit holds
    ns, env, seen = Load({ free = 7, mails = Hats(3) })
    ns.SetKeep(5)
    env.refuse[1] = true
    ns.Start("items")
    Run(ns, env)
    H.eq(env.free, 5, "5 slots stay free")
    H.eq(#seen.takes, 3, "one refused, two taken")
    H.same(Summaries(env), { "[FEM] Collected 2 items from 2 mails, stopped with 5 bag slots free: 1 item in 1 mail is "
        .. "left, it fits into no stack you carry." }, "chat")
    -- a mail type switched off is neither waited for nor tried
    local mails = Hats(1)
    mails[1].readableAt = math.huge
    ns, env, seen = Load({ mails = mails })
    ns.SetKind("expired", false)
    ns.Start("items")
    Run(ns, env, 0.2, true)
    H.eq(ns.IsRunning(), false, "ends at once")
    H.eq(#seen.violations, 0, "violations")
end)

H.test("a stop while it waits for the next pass ends the run for good and says what is left", function()
    local ns, env, seen = Load({ free = 40, mails = Hats(4) })
    env.refuseUntil = math.huge
    ns.Start("items")
    Run(ns, env, 0.7, true)
    H.eq(#seen.takes, 2, "two tried")
    Slash(env, "stop")
    H.eq(ns.IsRunning(), false, "stopped")
    Run(ns, env, 20, true)
    H.eq(#seen.takes, 2, "no take after the stop")
    H.same(Summaries(env), { "[FEM] Nothing collected, stopped: you stopped it, 3 items in 3 mails are left. 1 item could "
        .. "not be taken: the server refused (for example a unique item you already carry)." }, "chat")
end)

H.test("Collect selected: a take that shows late never moves on to a twin that is not selected", function()
    for _, after in ipairs({ 1.5, 3 }) do
        local mails = Hats(4)
        local ns, env, seen = Load({ free = 40, mails = mails })
        for _, row in ipairs({ 2, 3 }) do
            local box = env["ForeverEnhancedMailboxSelect" .. row]
            box:SetChecked(true)
            box.scripts.OnClick(box)
        end
        H.eq(ns.SelectedCount(), 2, "two selected")
        env.lateTakes[1] = { after = after }
        ns.Start("selected")
        Run(ns, env)
        H.eq(#env.mails, 2, after .. " s: two mails left")
        H.eq(env.free, 38, after .. " s: two items taken")
        H.eq(ns.SelectedCount(), 0, after .. " s: nothing selected any more")
        H.same(Summaries(env), { "[FEM] Collected 2 items from 2 selected mails." }, after .. " s: chat")
        H.eq(#seen.violations, 0, "violations")
    end
end)

-- Tick the mails at these rows of the first page
local function TickRows(env, rows)
    for _, row in ipairs(rows) do
        local box = env["ForeverEnhancedMailboxSelect" .. row]
        box:SetChecked(true)
        box.scripts.OnClick(box)
    end
end

H.test("Collect selected with unselected twins between: late answers and a refusal take only the selected ones",
    function()
    for name, case in pairs({ both = { late = { 3, 3 } }, says = { late = { 3, 3 }, says = true },
        refused = { late = { [2] = 3 }, refuse = 1 }, long = { late = { 5 } } }) do
        local mails = Hats(5)
        for i, mail in ipairs(mails) do mail.number = i end
        local ns, env, seen = Load({ free = 40, mails = mails })
        TickRows(env, { 2, 4 })
        for number, after in pairs(case.late) do env.lateTakes[number] = { after = after, says = case.says } end
        if case.refuse then env.refuse[case.refuse] = true end
        ns.Start("selected")
        Run(ns, env)
        local left = {}
        for i, mail in ipairs(env.mails) do left[i] = mail.number end
        H.same(left, { 1, 3, 5 }, name .. ": the three not selected are left")
        H.same(Summaries(env), { "[FEM] Collected 2 items from 2 selected mails." }, name .. ": chat")
        H.eq(#seen.violations, 0, name .. ": violations")
    end
end)

H.test("Collect selected: the row of an emptied mail that leaves later is not taken for the next take's answer", function()
    for _, stays in ipairs({ 0.15, 0.3, 0.45, 0.6, 1, 2.5, 6 }) do
        for _, always in ipairs({ false, true }) do
            local mails = Hats(5)
            for i, mail in ipairs(mails) do mail.number = i end
            local ns, env = Load({ free = 40, mails = mails })
            env.rowStays = stays
            TickRows(env, { 2, 4 })
            if always then mails[4].refused = true else env.refuse[2] = true end
            ns.Start("selected")
            Run(ns, env)
            local name = stays .. " s" .. (always and ", always refused" or "")
            local left = {}
            for _, mail in ipairs(env.mails) do
                if next(mail.items) then left[#left + 1] = mail.number end
            end
            H.same(left, always and { 1, 3, 4, 5 } or { 1, 3, 5 }, name .. ": left")
            H.same(Summaries(env), { always and "[FEM] Collected 1 item from 1 selected mail. 1 item could not be taken: the "
                .. "server refused (for example a unique item you already carry)."
                or "[FEM] Collected 2 items from 2 selected mails." }, name .. ": chat")
            H.eq(ns.SelectedCount(), always and 1 or 0, name .. ": still ticked")
        end
    end
end)

H.test("Collect selected: a mail with five items, one of them shown late, is emptied", function()
    for _, after in ipairs({ 1.5, 3, 5 }) do
        for number = 1, 5 do
            local items = {}
            for slot = 1, 5 do items[slot] = { itemID = 100 + slot } end
            local ns, env = Load({ free = 40, mails = { Mail({ subject = "Five", money = 100, items = items }),
                Mail({ subject = "Other", items = { [1] = { itemID = 200 } } }) } })
            TickRows(env, { 1 })
            env.lateTakes[number] = { after = after }
            ns.Start("selected")
            Run(ns, env)
            local name = after .. " s, take " .. number
            H.eq(#env.mails, 1, name .. ": the mail left")
            H.same(Summaries(env), { "[FEM] Collected 1s and 5 items from 1 selected mail." }, name .. ": chat")
        end
    end
end)

H.test("Collect selected: an item without effect at the bag limit does not keep the gold of mails like it back", function()
    local function Both(number)
        return Mail({ subject = "Both", money = 100 * number, items = { [1] = { itemID = 100 + number } } })
    end
    local mails = { Mail({ subject = "Both", items = { [2] = { itemID = 300 } }, stuck = true }), Both(1), Both(2) }
    local ns, env = Load({ free = 6, mails = mails })
    ns.SetKeep(5)
    TickRows(env, { 1, 2, 3 })
    ns.Start("selected")
    -- the last free slot above the limit goes while it waits for the stuck item
    Run(ns, env, 2.8, true)
    env.free = 5
    Run(ns, env)
    H.eq(ns.IsRunning(), false, "ended")
    H.eq(env.mails[2].money + env.mails[3].money, 0, "the gold of both came")
    H.eq(env.free, 5, "the slots stay free")
end)

H.test("Collect selected stopped while a take is open: only that mail had no effect, the others just were not reached",
    function()
    local mails = Hats(3)
    mails[2].stuck = true
    local ns, env = Load({ mails = mails })
    TickRows(env, { 2, 3 })
    ns.Start("selected")
    Run(ns, env, 4, true)
    H.eq(ns.IsRunning(), true, "still trying")
    Slash(env, "stop")
    H.eq(#env.mails, 3, "nothing taken")
    Slash(env, "debug")
    H.eq(#Printed(env, "last run: slot 1: taking it had no effect"), 1, "the open one")
    H.eq(#Printed(env, "last run: slot 1: the run ended first"), 1, "the other one")
    H.eq(#Printed(env, "last run: not selected"), 1, "the one not ticked")
end)

H.test("a mail the run comes back to counts once", function()
    -- slot 2 of the first mail is refused once, then taken in the next pass, after the second mail
    local ns, env = Load({ free = 40, mails = {
        Mail({ subject = "Two", items = { [1] = { itemID = 1 }, [2] = { itemID = 2 } } }),
        Mail({ subject = "One", items = { [1] = { itemID = 3 } } }) } })
    env.refuse[1] = true
    ns.Start("items")
    Run(ns, env)
    H.same(Summaries(env), { "[FEM] Collected 3 items from 2 mails." }, "refused once")
    -- the same with an answer that shows late, and with the money of the mail
    ns, env = Load({ free = 40, mails = {
        Mail({ subject = "Two", money = 100, items = { [1] = { itemID = 1 }, [2] = { itemID = 2 } } }),
        Mail({ subject = "One", items = { [1] = { itemID = 3 } } }) } })
    env.lateTakes[1] = { after = 3 }
    ns.Start("all")
    Run(ns, env)
    H.same(Summaries(env), { "[FEM] Collected 1s and 3 items from 2 mails." }, "shown late")
end)

H.test("a new list with only an item the server refuses ends the run after its passes, without waiting once more",
    function()
    local first = Hats(1)
    first[1].refused = true
    local queue = { Mail({ subject = "Gold", money = 100 }) }
    local ns, env = Load({ mails = first, serverQueue = queue })
    ns.Start("items")
    Run(ns, env, 12, true)
    H.eq(ns.IsWaiting(), true, "waits for the next list")
    -- the list brings only gold, the server holds one more
    env.mails[#env.mails + 1] = table.remove(queue)
    env.serverTotal = 3
    env.FireEvent("MAIL_INBOX_UPDATE")
    Run(ns, env, 14, true)
    H.eq(ns.IsRunning(), false, "ended")
    H.eq(#Printed(env, "waiting"), 1, "waited once")
    H.same(Summaries(env), { "[FEM] Nothing collected. 1 item could not be taken: the server refused (for example a "
        .. "unique item you already carry). 1 more mail waits on the server." }, "the normal end")
end)

H.test("/fem debug still knows why a mail was left when the inbox lists it again much later", function()
    local mails = Hats(1)
    mails[1].refused = true
    mails[1].days = 20
    local ns, env = Load({ mails = mails })
    ns.Start("items")
    Run(ns, env)
    env.clock = env.clock + 1800
    for _, days in ipairs({ 20, 20 - 1800 / 86400 }) do
        env.mails[1].days = days
        env.printed = {}
        Slash(env, "debug")
        H.eq(#Printed(env, "last run: slot 1: the server refused it"), 1, "the reason, days left " .. days)
    end
end)

H.test("/fem debug says for each mail left why the last run left it, and what its answers were", function()
    local mails = { Mail({ subject = "Refused", days = 28, items = { [1] = { itemID = 1 } }, refused = true }),
        Mail({ subject = "Stuck", days = 27, items = { [2] = { itemID = 2 } }, stuck = true }),
        Mail({ subject = "Unread", days = 26, items = { [1] = { itemID = 3 } }, readableAt = math.huge }),
        Mail({ subject = "Gold", days = 25, money = 500 }),
        Mail({ subject = "Fine", days = 24, items = { [1] = { itemID = 4 } } }) }
    local ns, env = Load({ mails = mails })
    ns.Start("items")
    Run(ns, env, 40)
    env.printed = {}
    table.insert(env.mails, Mail({ subject = "New", days = 29, items = { [1] = { itemID = 5 } } }))
    Slash(env, "debug")
    local function Reason(subject)
        for _, line in ipairs(env.printed) do
            local text = Plain(line)
            if text:find(". Auction House | " .. subject .. " |", 1, true) then return text:match("last run: (.*)$") end
        end
    end
    H.eq(Reason("Refused"), "slot 1: the server refused it", "refused")
    H.eq(Reason("Stuck"), "slot 2: taking it had no effect", "no effect")
    H.eq(Reason("Unread"), "1 of 1 items: not loaded by the game yet", "unread")
    H.eq(Reason("Gold"), "money: not taken by this kind of collection", "gold")
    H.eq(Reason("New"), "not in the inbox as it left it", "a mail that came later")
    H.eq(#Printed(env, "its answers: 1 taken, 4 refused by the server, 4 without effect, 0 shown late in the inbox but "
        .. "taken"), 1, "the answers")
end)

--------------------------------------------------------------------------------
-- COD and GM mail, the read right before the call, secret values
--------------------------------------------------------------------------------

H.test("COD and GM mail stay untouched in both modes", function()
    for _, mode in ipairs({ "gold", "items" }) do
        local ns, env, seen = Load({ mails = {
            Mail({ sender = "Tester", subject = "COD", cod = 9000, items = { [1] = { itemID = 2589 } } }),
            Mail({ sender = "Game Master", subject = "Restored", gm = true, money = 500,
                items = { [1] = { itemID = 2589 } } })
        } })
        ns.Start(mode)
        Run(ns, env)
        H.eq(#seen.takes, 0, mode .. ": no take")
        H.same(Summaries(env), { mode == "gold" and "[FEM] Nothing to collect, 1 GM mail skipped."
            or "[FEM] Nothing to collect, 1 COD mail skipped, 1 GM mail skipped." }, mode .. ": chat")
    end
end)

H.test("every take is called right after a read of its own index's header", function()
    local ns, env, seen = Load({ mails = {
        Mail({ subject = "A", money = 100, items = { [1] = { itemID = 1 } } }),
        Mail({ subject = "B", money = 200, items = { [2] = { itemID = 2 }, [4] = { itemID = 4 } } })
    } })
    ns.Start("gold")
    Run(ns, env)
    ns.Start("items")
    Run(ns, env)
    H.eq(#seen.takes, 5, "two money and three item takes")
    for index, entry in ipairs(seen.log) do
        if entry[1] == "take" then
            local before = seen.log[index - 1]
            H.eq(before and before[1], "header", "a header read right before the take")
            H.eq(before and before[2], entry[2], "of the same index")
        end
    end
end)

H.test("a mail that turns COD between the reading and the call is not touched", function()
    local ns, env, seen = Load({ mails = {
        Mail({ sender = "Tester", subject = "Turns COD", items = { [1] = { itemID = 2589 } }, codAfterFirstRead = 9000 })
    } })
    ns.Start("items")
    Run(ns, env)
    H.eq(#seen.takes, 0, "no take")
    H.eq(#seen.violations, 0, "violations")
    H.same(Summaries(env), { "[FEM] Nothing to collect, 1 COD mail skipped." }, "chat")
end)

H.test("a mail with a secret COD or GM flag is left alone and shown as secret in /fem debug", function()
    local ns, env, seen = Load({ mails = {
        Mail({ subject = "Secret COD", money = 100 }),
        Mail({ subject = "Fine", money = 200 })
    } })
    -- the client hides the first mail's COD amount (the fake server keeps its 0)
    local header = env.GetInboxHeaderInfo
    env.GetInboxHeaderInfo = function(index)
        local results = { header(index) }
        if env.mails[index] and env.mails[index].subject == "Secret COD" then results[6] = SECRET end
        return unpack(results, 1, 13)
    end
    ns.Start("gold")
    Run(ns, env)
    H.eq(#seen.takes, 1, "only the other mail")
    H.eq(seen.takes[1].mail.subject, "Fine", "the mail taken")
    env.printed = {}
    Slash(env, "debug")
    H.eq(#Printed(env, "1. Auction House | Secret COD | money 0c | no items | secret, left alone"), 1, "debug line")
end)

--------------------------------------------------------------------------------
-- How a run stops
--------------------------------------------------------------------------------

local STOPS = {
    { "the stop sign", "you stopped it", function(ns, env)
        local arrow = env.ForeverEnhancedMailboxButton
        H.eq(arrow.normalTexture, "Interface\\Buttons\\UI-GroupLoot-Pass-Up", "a stop sign while it runs")
        arrow.scripts.OnClick(arrow)
    end },
    { "/fem stop", "you stopped it", function(_, env) Slash(env, "stop") end },
    { "MAIL_CLOSED", "the mailbox closed", function(_, env)
        env.MailFrame.shown, env.InboxFrame.shown = false, false
        env.FireEvent("MAIL_CLOSED")
    end },
    { "the mail frame hiding", "the mailbox closed", function(_, env)
        env.MailFrame.shown, env.InboxFrame.shown = false, false
        env.InboxFrame.hooks.OnHide(env.InboxFrame)
    end },
    { "the Send Mail tab", "you left the inbox", function(_, env)
        env.InboxFrame.shown = false
        env.InboxFrame.hooks.OnHide(env.InboxFrame)
    end },
    { "a loading screen", "a loading screen came", function(_, env) env.FireEvent("PLAYER_LEAVING_WORLD") end },
    { "Open All starting", "Open All started", function(_, env) env.OpenAllMail:StartOpening() end },
    { "/fem off", "Forever Enhanced Mailbox was turned off", function(_, env) Slash(env, "off") end },
    { "a blocked call", "the game blocked the mail call", function(_, env)
        env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverEnhancedMailbox", "TakeInboxMoney()")
    end }
}

for _, case in ipairs(STOPS) do
    H.test("a run stops cleanly on " .. case[1], function()
        local ns, env, seen = Load({ mails = {
            Mail({ subject = "A", money = 10000 }), Mail({ subject = "B", money = 20000 }),
            Mail({ subject = "C", money = 30000 })
        } })
        ns.Start("gold")
        -- A answered and counted, B answered (0.45 s) but not yet counted by the next step (0.65 s)
        Run(ns, env, 0.5, true)
        H.eq(#seen.takes, 2, "two takes")
        case[3](ns, env)
        H.eq(ns.IsRunning(), false, "stopped")
        local takes = #seen.takes
        Run(ns, env, 3, true)
        H.eq(#seen.takes, takes, "no take after the stop")
        local lines = Summaries(env)
        H.eq(#lines, 1, "one chat line")
        H.eq(lines[1], "[FEM] Collected 3g from 2 of 3 mails, stopped: " .. case[2] .. ".", "chat")
        H.eq(env.ForeverEnhancedMailboxButton.normalTexture, "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up",
            "the arrow again")
    end)
end

H.test("a stop while a take waits for its answer says so", function()
    local ns, env, seen = Load({ mails = { Mail({ subject = "A", money = 10000 }), Mail({ subject = "B", money = 100 }) } })
    env.latency = 1
    ns.Start("gold")
    Run(ns, env, 0.5, true)
    Slash(env, "stop")
    H.eq(#seen.takes, 1, "one take")
    H.same(Summaries(env), { "[FEM] Nothing collected, stopped: you stopped it. The server had not answered for the "
        .. "last mail yet." }, "chat")
end)

H.test("a run stops after 10 seconds without an answer", function()
    local ns, env, seen = Load({ mails = { Mail({ subject = "A", money = 10000 }), Mail({ subject = "B", money = 100 }) } })
    env.neverAnswer = true
    ns.Start("gold")
    Run(ns, env, 9.5, true)
    H.eq(ns.IsRunning(), true, "still waiting at 9.5 s")
    Run(ns, env, 1, true)
    H.eq(ns.IsRunning(), false, "stopped")
    H.eq(#seen.takes, 1, "one take")
    H.same(Summaries(env), { "[FEM] Nothing collected, stopped: the server did not answer for 10 seconds." }, "chat")
end)

H.test("a take that raises an error stops the run with a clean line", function()
    local ns, env = Load({ mails = { Mail({ subject = "A", money = 10000 }) } })
    env.TakeInboxMoney = function() error("blocked") end
    ns.Start("gold")
    Run(ns, env)
    H.same(Summaries(env), { "[FEM] Nothing collected, stopped: the mail call failed." }, "chat")
end)

--------------------------------------------------------------------------------
-- When a run does not start
--------------------------------------------------------------------------------

H.test("no run starts while Open All runs, a command is pending, the inbox is closed, the AddOn is off or one runs", function()
    local ns, env, seen = Load({ mails = { Mail({ subject = "A", money = 10000 }) } })
    env.OpenAllMail:StartOpening()
    H.eq(env.ForeverEnhancedMailboxButton.enabled, false, "the arrow is greyed while Open All runs")
    ns.Start("gold")
    H.eq(#Printed(env, "Failed to collect mail. Open All is still running"), 1, "Open All")
    env.OpenAllMail:StopOpening()
    H.eq(env.ForeverEnhancedMailboxButton.enabled, true, "usable again")
    env.pending = { at = env.clock, kind = "money" }
    ns.Start("gold")
    H.eq(#Printed(env, "Failed to collect mail. The last mail command has no answer yet"), 1, "pending")
    env.pending = nil
    env.InboxFrame.shown = false
    ns.Start("gold")
    H.eq(#Printed(env, "Failed to collect mail. Open the inbox of a mailbox first"), 1, "closed")
    env.InboxFrame.shown = true
    Slash(env, "off")
    ns.Start("gold")
    H.eq(#Printed(env, "Failed to collect mail. Forever Enhanced Mailbox is off (/fem on)"), 1, "off")
    Slash(env, "on")
    ns.Start("gold")
    ns.Start("gold")
    H.eq(#Printed(env, "Failed to collect mail. A collection runs already"), 1, "running")
    H.eq(#seen.takes, 0, "no take yet (the first step comes with the next frame)")
end)

H.test("without waiting for the next mails, a run ends with the shown list and says what waits on the server",
    function()
    local ns, env = Load({ serverTotal = 120, mails = { Mail({ subject = "A", money = 10000 }) } })
    ns.SetOption("refresh", false)
    ns.Start("gold")
    Run(ns, env)
    H.same(Summaries(env), { "[FEM] Collected 1g from 1 mail. 119 more mails wait on the server." }, "chat")
end)

--------------------------------------------------------------------------------
-- The take functions, and what the AddOn never calls
--------------------------------------------------------------------------------

H.test("the take functions are called as globals at call time: a hook made after load sees every call", function()
    local ns, env, seen = Load({ mails = {
        Mail({ subject = "A", money = 100, items = { [1] = { itemID = 1 } } }),
        Mail({ subject = "B", money = 200, items = { [3] = { itemID = 3 } } })
    } })
    -- as ForeverFreeMarket hooks them at PLAYER_LOGIN, after every AddOn's files ran
    local hooked = 0
    env.hooksecurefunc("TakeInboxMoney", function() hooked = hooked + 1 end)
    env.hooksecurefunc("TakeInboxItem", function() hooked = hooked + 1 end)
    ns.Start("gold")
    Run(ns, env)
    ns.Start("items")
    Run(ns, env)
    H.eq(#seen.takes, 4, "takes")
    H.eq(hooked, 4, "every call went through the hooks")
end)

H.test("the AddOn holds one call that deletes a mail, none that returns one or takes its letter", function()
    local deletes = {}
    for _, file in ipairs(FILES) do
        local handle = assert(io.open(FOLDER .. "/" .. file, "rb"))
        local text = handle:read("*a")
        handle:close()
        for _, name in ipairs({ "ReturnInboxItem", "TakeInboxTextItem", "AutoLootMailItem" }) do
            H.eq(text:find(name, 1, true), nil, file .. " names " .. name)
        end
        for _ in text:gmatch("DeleteInboxItem") do deletes[#deletes + 1] = file end
    end
    H.same(deletes, { "Letters.lua" }, "named once, in the one place that checks the letter first")
end)

--------------------------------------------------------------------------------
-- The Shift+click hint
--------------------------------------------------------------------------------

-- Hover an inbox row (Blizzard's InboxFrameItem_OnEnter, which the AddOn hooked) and return the tooltip's lines
local function Hover(env, index)
    local row = { index = index }
    env.InboxFrameItem_OnEnter(row)
    return table.concat(env.GameTooltip.lines, " / ")
end

H.test("an inbox row's tooltip names the click that takes the whole mail, a COD mail how to pay", function()
    local ns, env = Load({ mails = {
        Mail({ subject = "Money", money = 500 }),
        Mail({ subject = "COD", cod = 9000, items = { [1] = { itemID = 2589 } } }),
        Mail({ subject = "Letter", text = true }),
        Mail({ subject = "Items", items = { [2] = { itemID = 2589 } } })
    } })
    H.eq(Hover(env, 1), "Blizzard's line / Shift+click: take everything in this mail", "money")
    H.eq(Hover(env, 2), "Blizzard's line / COD: open the mail to pay", "COD")
    H.eq(Hover(env, 3), "Blizzard's line", "a letter")
    H.eq(Hover(env, 4), "Blizzard's line / Shift+click: take everything in this mail", "items")
    env.modifier = "ALT-CTRL"
    H.eq(Hover(env, 1), "Blizzard's line / Alt+Ctrl+click: take everything in this mail", "another modifier")
    env.modifier = "NONE"
    H.eq(Hover(env, 1), "Blizzard's line", "no modifier set")
    env.modifier = "SHIFT"
    ns.SetOption("hint", false)
    H.eq(Hover(env, 1), "Blizzard's line", "the option off")
    ns.SetOption("hint", true)
    Slash(env, "off")
    H.eq(Hover(env, 1), "Blizzard's line", "the AddOn off")
end)

--------------------------------------------------------------------------------
-- /fem off and on, the slash commands, the saved settings
--------------------------------------------------------------------------------

H.test("/fem off hides the arrow and the hint and nothing runs; /fem on brings them back", function()
    local ns, env, seen = Load({ mails = { Mail({ subject = "A", money = 100 }) } })
    Slash(env, "off")
    H.eq(env.ForeverEnhancedMailboxButton:IsShown(), false, "arrow hidden")
    Slash(env, "gold")
    Run(ns, env, 2, true)
    H.eq(#seen.takes, 0, "nothing runs")
    Slash(env, "on")
    H.eq(env.ForeverEnhancedMailboxButton:IsShown(), true, "arrow back")
    H.eq(#Printed(env, "[FEM] Forever Enhanced Mailbox disabled"), 1, "off line")
    H.eq(#Printed(env, "[FEM] Forever Enhanced Mailbox enabled"), 1, "on line")
end)

H.test("/fem shows the help; keep, gold, items, stop and wrong input", function()
    local ns, env = Load({ mails = { Mail({ subject = "A", money = 100 }) } })
    Slash(env, "")
    H.eq(#Printed(env, "[FEM] Commands:"), 1, "help header")
    H.eq(#Printed(env, "/fem keep <n> - Set Keep free bag slots"), 1, "keep in the help")
    local order = {}
    for i = 2, #env.printed do order[#order + 1] = Plain(env.printed[i]):match("^  /fem ?(%l*)") end
    H.eq(table.concat(order, " "), " on off gold items all selected pick clear stop options keep stacks refresh types type debug "
        .. "help", "what does something first, then what sets an option")
    H.eq(Plain(env.printed[#env.printed]), "  /fem help - Show this help", "help last")
    env.printed = {}
    Slash(env, "keep 4")
    H.eq(ns.GetDB().keepFree, 4, "keep set")
    H.eq(#Printed(env, "[FEM] Keep free bag slots set to 4"), 1, "keep line")
    Slash(env, "keep 21")
    H.eq(#Printed(env, "Failed to execute command. Invalid value '21' for 'keep' (expected a whole number from 0 to 20)"),
        1, "out of range")
    Slash(env, "keep")
    H.eq(#Printed(env, "Failed to execute command. Wrong number of arguments for 'keep' (expected 1)"), 1, "count")
    Slash(env, "stop")
    H.eq(#Printed(env, "[FEM] Nothing is being collected"), 1, "stop without a run")
    Slash(env, "nope")
    H.eq(#Printed(env, "Failed to find subcommand 'nope'. Use /fem help to see available commands"), 1, "unknown")
    Slash(env, "  GOLD ")
    H.eq(ns.RunMode(), "gold", "gold started (trimmed, lowercased)")
    Run(ns, env)
    Slash(env, "items")
    H.eq(ns.RunMode(), "items", "items started")
end)

H.test("/fem debug prints the state, the last step and the inbox", function()
    local ns, env = Load({ mails = {
        Mail({ subject = "A", money = 100 }),
        Mail({ sender = "Tester", subject = "COD", cod = 9000, items = { [1] = { itemID = 2589, count = 5, name = "Linen" } } })
    } })
    ns.Start("gold")
    Run(ns, env)
    env.printed = {}
    Slash(env, "debug")
    H.eq(#Printed(env, "[FEM] Forever Enhanced Mailbox v0.0.0-test debug: on"), 1, "header")
    H.eq(#Printed(env, "state: inbox open true, Open All running false, command pending false, free bag slots 20 (keep 0)"),
        1, "state")
    H.eq(#Printed(env, "options (All characters): top up stacks on, wait for the next mails on; when the mailbox opens: "
        .. "items off, gold off; delete empty letters off; selection boxes on, right-click none, end sound off"), 1, "options")
    H.eq(#Printed(env, "last step: TakeInboxMoney(1): 1s from Auction House: success"), 1, "last step")
    H.eq(#Printed(env, "last run: Collected 1s from 1 mail."), 1, "last run")
    H.eq(#Printed(env, "1. Tester | COD | money 0c | Linen x5 [1] | COD 90s, left alone"), 1, "the COD mail")
end)

-- The settings of a player who changed nothing (1.3; since 1.6 with the three of FRV-593, since 1.7 with FRV-1259's,
-- since 1.8 with FRV-1247's)
local function Defaults(changes)
    local settings = { enabled = true, keepFree = 5, stacks = true, refresh = true, autoItems = true, autoGold = true,
        hint = true, rowColors = true, rowColorsExpiring = false, expireDays = 3, recipients = true, recipientsAlts = true,
        recentCount = 5, goldSubject = true, rightClick = "none", endSound = false, selectBoxes = true,
        deleteLetters = false, pickButton = true }
    for key, value in pairs(changes) do settings[key] = value end
    return settings
end

local ALL_KINDS = { sold = true, won = true, expired = true, cancelled = true, outbid = true, other = true }

H.test("the saved settings are cleaned at load", function()
    -- the settings of 1.0 get the new ones with their defaults
    local ns = Load({ settings = { enabled = false, keepFree = 7, hint = false } })
    H.same(ns.GetDB(), Defaults({ enabled = false, keepFree = 7, hint = false, kinds = ALL_KINDS }),
        "1.0's settings kept, the new ones added")
    ns = Load({ settings = { enabled = "yes", keepFree = 99, hint = nil, stacks = 1, refresh = "no", kinds = "all",
        autoItems = "on", autoGold = 0, rowColors = "x", expireDays = "soon", recentCount = {}, rightClick = "selected",
        endSound = 1, selectBoxes = "no", deleteLetters = 1 } })
    H.same(ns.GetDB(), Defaults({ keepFree = 20, kinds = ALL_KINDS }), "defaults for broken values, 99 slots as 20")
    -- "Keep free bag slots" 0, the default until 1.2, stays; the mail types keep their saved key
    ns = Load({ settings = { enabled = true, keepFree = 0, hint = true, stacks = false, refresh = false,
        kinds = { won = false, other = false, expired = "x" }, expireDays = 30, recentCount = 0 } })
    H.same(ns.GetDB(), Defaults({ keepFree = 0, stacks = false, refresh = false, expireDays = 29, recentCount = 1,
        kinds = { sold = true, won = false, expired = true, cancelled = true, outbid = true, other = false } }),
        "valid values kept, a broken mail type on, a number outside its range at the nearest end")
end)

H.test("the number of recipients saved by 1.3 stays only when the player changed it from 3", function()
    local ns = Load({ settings = { recipientsCount = 3 } })
    H.eq(ns.GetDB().recentCount, 5, "1.3's default becomes the new one")
    H.eq(ns.GetDB().recipientsCount, nil, "the old key is gone")
    ns = Load({ settings = { recipientsCount = 8 } })
    H.eq(ns.GetDB().recentCount, 8, "a chosen number stays")
    ns = Load({ settings = { recentCount = 3 } })
    H.eq(ns.GetDB().recentCount, 3, "3 chosen since")
end)

H.test("a number outside its range becomes the nearest end, a value that is not valid changes nothing", function()
    local ns = Load({ settings = {} })
    ns.SetOption("expireDays", 0)
    H.eq(ns.GetDB().expireDays, 1, "1 day")
    ns.SetOption("expireDays", 30)
    H.eq(ns.GetDB().expireDays, 29, "29 days")
    ns.SetOption("recentCount", 21)
    H.eq(ns.GetDB().recentCount, 20, "20 recipients")
    ns.SetOption("recentCount", "")
    ns.SetOption("hint", 3)
    ns.SetOption("rightClick", "selected")
    H.same({ ns.GetDB().recentCount, ns.GetDB().hint, ns.GetDB().rightClick }, { 20, true, "none" }, "unchanged")
end)

H.test("Defaults restores the settings but the Enable switch, Undo brings them back", function()
    local ns, env = Load()
    ns.SetKeep(9)
    ns.SetOption("hint", false)
    ns.SetOption("rowColorsExpiring", true)
    ns.SetOption("expireDays", 12)
    ns.SetOption("rightClick", "all")
    ns.SetKind("won", false)
    ns.settings:ResetSet("*")
    H.same(ns.GetDB(), Defaults({ kinds = ALL_KINDS }), "defaults")
    H.eq(#Printed(env, "[FEM] All characters: Enhanced Mailbox settings reset to the defaults."), 1, "chat")
    -- a switch after Defaults does not change the defaults themselves
    ns.SetKind("sold", false)
    H.eq(ns.settings:GetDefault("kinds.sold"), true, "the default untouched")
    ns.settings:Undo(1)
    H.same({ ns.GetDB().keepFree, ns.GetDB().rightClick, ns.GetDB().kinds.won }, { 9, "all", false }, "Undo")
end)

--------------------------------------------------------------------------------
-- The right-click, the sound at the end and the boxes' switch (FRV-593)
--------------------------------------------------------------------------------

-- An inbox with gold and an item
local function TwoMails()
    return { Mail({ subject = "Gold", money = 100 }), Mail({ subject = "Item", items = { [1] = { itemID = 2589 } } }) }
end

H.test("a right-click on the arrow starts the run picked in the settings, nothing by default", function()
    for _, case in ipairs({ { "none" }, { "gold", "money" }, { "items", "item" }, { "all", "money item" } }) do
        local ns, env, seen = Load({ mails = TwoMails() })
        local arrow = env.ForeverEnhancedMailboxButton
        ns.SetOption("rightClick", case[1])
        arrow.scripts.OnClick(arrow, "RightButton")
        H.eq(env.menu, nil, case[1] .. ": no menu")
        H.eq(ns.RunMode(), case[2] and case[1] or nil, case[1] .. ": the run")
        Run(ns, env)
        local kinds = {}
        for i, take in ipairs(seen.takes) do kinds[i] = take.kind end
        H.eq(table.concat(kinds, " "), case[2] or "", case[1] .. ": what it takes")
        arrow.scripts.OnClick(arrow, "LeftButton")
        H.eq(env.menu ~= nil, true, case[1] .. ": the left button opens the menu")
        arrow.scripts.OnEnter(arrow)
        H.eq(table.concat(env.GameTooltip.lines, "\n"):find("Right-click", 1, true) ~= nil, case[2] ~= nil,
            case[1] .. ": the tooltip's line")
    end
end)

H.test("the right-click has the checks of the menu's run and stops a run, by default it does neither", function()
    local ns, env, seen = Load({ mails = TwoMails() })
    local arrow = env.ForeverEnhancedMailboxButton
    ns.Start("gold")
    arrow.scripts.OnClick(arrow, "RightButton")
    H.eq(ns.IsRunning(), true, "nothing by default, also on the stop sign")
    ns.SetOption("rightClick", "gold")
    arrow.scripts.OnClick(arrow, "RightButton")
    H.eq(ns.IsRunning(), false, "stopped")
    env.pending = { at = env.clock, kind = "money" }
    arrow.scripts.OnClick(arrow, "RightButton")
    H.eq(#Printed(env, "Failed to collect mail. The last mail command has no answer yet"), 1, "a pending command")
    H.eq(#seen.takes, 0, "nothing taken")
end)

-- The sounds played
local function Listen(env)
    local sounds = {}
    env.SOUNDKIT = { IG_QUEST_LIST_COMPLETE = 878 }
    env.PlaySound = function(kit) sounds[#sounds + 1] = kit end
    return sounds
end

H.test("the sound at the end of a collection: off by default, one per run, none when the player ends it", function()
    local ns, env = Load({ mails = TwoMails() })
    local sounds = Listen(env)
    ns.Start("gold")
    Run(ns, env)
    H.same(sounds, {}, "off by default")
    ns.SetOption("endSound", true)
    ns.Start("items")
    H.same(sounds, {}, "not at the start")
    Run(ns, env)
    H.same(sounds, { 878 }, "at the end")
    for _, reason in ipairs({ "stopped", "closed", "inbox", "off", "openAll", "world" }) do
        env.mails = TwoMails()
        ns.Start("gold")
        ns.Stop(reason)
    end
    H.same(sounds, { 878 }, "no sound for what the player did")
    ns.Start("gold")
    ns.Stop("timeout")
    H.same(sounds, { 878, 878 }, "a run that stopped by itself")
end)

H.test("the automatic collection ends with one sound, also when it goes on for the gold at the bag limit", function()
    local ns, env = Load({ free = 5, serverTotal = 120, settings = { endSound = true }, mails = {
        Mail({ subject = "Item", items = { [1] = { itemID = 2589 } } }), Mail({ subject = "Gold", money = 100 }) } })
    local sounds = Listen(env)
    env.FireEvent("MAIL_SHOW")
    Run(ns, env, 3, true)
    H.eq(ns.RunMode(), "gold", "the items' run is over, the gold's waits for the next list")
    H.same(sounds, {}, "no sound between the two")
    Run(ns, env, 200)
    H.eq(ns.IsRunning(), false, "over")
    H.same(sounds, { 878 }, "one sound")
end)

H.test("without the selection boxes the rows are Blizzard's own, Collect selected goes and the ticks with it", function()
    local ns, env, seen = Load({ mails = TwoMails() })
    local function Boxes()
        local shown = 0
        for i = 1, 7 do shown = shown + (env["ForeverEnhancedMailboxSelect" .. i]:IsShown() and 1 or 0) end
        return shown
    end
    local box = env.ForeverEnhancedMailboxSelect1
    box.scripts.OnClick(box)
    H.same({ Boxes(), ns.SelectedCount() }, { 2, 1 }, "a box per mail, one ticked")
    ns.SetOption("selectBoxes", false)
    H.same({ Boxes(), ns.SelectedCount() }, { 0, 0 }, "no box, no tick")
    env.TurnPage(1)
    H.eq(Boxes(), 0, "nor after an inbox update")
    H.eq(MenuTexts(env), "Collect gold: 1s | Collect items: 1 item | Collect gold and items: 1s and 1 item | - | Settings",
        "the menu")
    Slash(env, "selected")
    H.eq(#Printed(env, "Failed to collect mail. The boxes to select mails with are off: switch on \"Show the selection boxes "
        .. "on the mail rows\" in the settings (/fem options)"), 1, "/fem selected says why")
    H.eq(#seen.takes, 0, "nothing taken")
    ns.SetOption("selectBoxes", true)
    H.same({ Boxes(), ns.SelectedCount() }, { 2, 0 }, "back, nothing ticked")
end)

H.test("a Collect selected that runs goes on when the boxes are switched off, then the selection is empty", function()
    local ns, env, seen = Load({ mails = TwoMails() })
    for i = 1, 2 do
        local box = env["ForeverEnhancedMailboxSelect" .. i]
        box.scripts.OnClick(box)
    end
    ns.Start("selected")
    ns.SetOption("selectBoxes", false)
    Run(ns, env)
    H.eq(#seen.takes, 2, "both mails")
    H.same(Summaries(env), { "[FEM] Collected 1s and 1 item from 2 selected mails." }, "chat")
    H.eq(#ns.GetSelection(), 0, "empty")
end)

--------------------------------------------------------------------------------
-- Mail types (FRV-348)
--------------------------------------------------------------------------------

-- An AH inbox: a sale, a pending sale, an outbid refund, a won auction, an expired and a cancelled auction, an alt's
-- mail with gold and an item
local function AuctionInbox()
    return {
        Mail({ subject = "Auction successful: Linen Cloth", invoice = "seller", money = 50000 }),
        Mail({ subject = "Sale Pending: Wool Cloth", invoice = "seller_temp_invoice", text = true }),
        Mail({ subject = "Outbid on Silk Cloth", money = 9000 }),
        Mail({ subject = "Auction won: Mageweave Cloth", invoice = "buyer", items = { [1] = { itemID = 4338, count = 20 } } }),
        Mail({ subject = "Auction expired: Wool Cloth", items = { [1] = { itemID = 2592, count = 20 } } }),
        Mail({ subject = "Auction cancelled: Linen Cloth", items = { [1] = { itemID = 2589, count = 10 } } }),
        Mail({ sender = "Alt", subject = "For you", money = 300, items = { [1] = { itemID = 4306 } } })
    }
end

H.test("each mail gets its kind from the invoice and the subject; /fem debug names it", function()
    local ns, env = Load({ mails = AuctionInbox() })
    local kinds = {}
    for index = 1, #env.mails do kinds[index] = ns.ReadMail(index).kind end
    H.same(kinds, { "sold", "sold", "outbid", "won", "expired", "cancelled", "other" }, "kinds")
    -- a secret invoice type falls back to the subject; a secret subject is other mail (and the mail is left alone)
    local invoice = env.GetInboxInvoiceInfo
    env.GetInboxInvoiceInfo = function(index)
        if index == 4 then return SECRET end
        return invoice(index)
    end
    H.eq(ns.ReadMail(4).kind, "won", "a secret invoice type: the subject")
    local header = env.GetInboxHeaderInfo
    env.GetInboxHeaderInfo = function(index)
        local results = { header(index) }
        if index == 5 then results[4] = SECRET end
        return unpack(results, 1, 13)
    end
    local secret = ns.ReadMail(5)
    H.eq(secret.kind, "other", "a secret subject: other mail")
    H.eq(secret.unsafe, true, "and left alone")
    env.GetInboxHeaderInfo, env.GetInboxInvoiceInfo = header, invoice
    Slash(env, "type outbid off")
    env.printed = {}
    Slash(env, "debug")
    H.eq(#Printed(env, "1. Auction House | Auction successful: Linen Cloth | money 5g | no items | usable | AH sold"), 1,
        "a sale")
    H.eq(#Printed(env, "3. Auction House | Outbid on Silk Cloth | money 90s | no items | usable | AH outbid (switched off)"),
        1, "a kind switched off")
    H.eq(#Printed(env, "mail types: AH sold on, AH won on, AH expired on, AH cancelled on, AH outbid off, Other mail on"), 1,
        "the kinds")
end)

H.test("with only AH sold on, Collect gold takes the gold of sales and nothing else; the menu agrees", function()
    local ns, env, seen = Load({ mails = AuctionInbox() })
    H.eq(MenuTexts(env), "Collect gold: 5g 93s | Collect items: 4 items | Collect gold and "
        .. "items: 5g 93s and 4 items | Collect selected (0) (off) | Clear selection (off) | - | Settings", "all kinds")
    for _, kind in ipairs({ "won", "expired", "cancelled", "outbid", "other" }) do Slash(env, "type " .. kind .. " off") end
    H.eq(MenuTexts(env), "Collect gold: 5g | Collect items: none waiting (off) | Collect "
        .. "gold and items: 5g | Collect selected (0) (off) | Clear selection (off) | - | Settings", "only sales")
    MenuClick(env, "Collect gold")
    Run(ns, env)
    H.eq(#seen.takes, 1, "one take")
    H.eq(seen.takes[1].mail.subject, "Auction successful: Linen Cloth", "the sale")
    H.eq(env.money, 50000, "its gold")
    H.same(Summaries(env), { "[FEM] Collected 5g from 1 mail, 2 mails of mail types you switched off left." }, "chat")
end)

H.test("with only AH expired on, Collect items takes the expired items and nothing else", function()
    local ns, env, seen = Load({ mails = AuctionInbox() })
    for _, kind in ipairs({ "sold", "won", "cancelled", "outbid", "other" }) do ns.SetKind(kind, false) end
    H.eq(MenuTexts(env), "Collect gold: none waiting (off) | Collect items: 1 item | "
        .. "Collect gold and items: 1 item | Collect selected (0) (off) | Clear selection (off) | - | Settings", "the menu")
    MenuClick(env, "Collect items")
    Run(ns, env)
    H.eq(#seen.takes, 1, "one take")
    H.eq(seen.takes[1].mail.subject, "Auction expired: Wool Cloth", "the expired auction")
    H.same(Summaries(env), { "[FEM] Collected 1 item from 1 mail, 3 mails of mail types you switched off left." }, "chat")
    H.eq(#env.mails, 6, "the rest stays in the inbox")
end)

H.test("the menu's Mail types submenu switches a kind, and the entries above it follow at once", function()
    local ns, env = Load({ mails = AuctionInbox() })
    MenuTexts(env)
    local submenu
    for _, entry in ipairs(env.menu) do
        if entry.text == "Mail types" then submenu = entry end
    end
    H.eq(EntryTexts(submenu.entries), "[x] AH sold | [x] AH won | [x] AH expired | [x] AH cancelled | [x] AH outbid | "
        .. "[x] Other mail", "six checkboxes, all on")
    H.eq(env.menu[#env.menu - 1], submenu, "above Settings")
    ClickKind(env, "AH sold")
    H.eq(ns.GetDB().kinds.sold, false, "switched off")
    -- the checkbox's Refresh draws the open menu again
    H.eq(MenuTexts(env, true), "Collect gold: 93s | Collect items: 4 items | Collect gold "
        .. "and items: 93s and 4 items | Collect selected (0) (off) | Clear selection (off) | - | Settings", "the gold of the sale gone from the count")
    for _, label in ipairs({ "AH outbid", "Other mail" }) do ClickKind(env, label) end
    H.eq(MenuTexts(env, true), "Collect gold: none waiting (off) | Collect items: 3 items | "
        .. "Collect gold and items: 3 items | Collect selected (0) (off) | Clear selection (off) | - | Settings", "nothing of the kinds on: greyed")
    ClickKind(env, "AH sold")
    H.eq(EntryTexts(submenu.entries), "[x] AH sold | [x] AH won | [x] AH expired | [x] AH cancelled | [ ] AH outbid | "
        .. "[ ] Other mail", "on again")
end)

H.test("/fem types lists the mail types, /fem type switches one, wrong input is refused", function()
    local ns, env = Load()
    Slash(env, "type won off")
    H.eq(ns.GetDB().kinds.won, false, "won off")
    H.eq(#Printed(env, "[FEM] AH won set to off"), 1, "the line")
    env.printed = {}
    Slash(env, "types")
    H.eq(Plain(env.printed[1]), "[FEM] Mail types that Collect gold, Collect items and Collect gold and items take "
        .. "from:", "header")
    H.eq(Plain(env.printed[3]), "  won - AH won: off", "won")
    H.eq(Plain(env.printed[7]), "  other - Other mail: on", "other")
    Slash(env, "type gifts off")
    H.eq(#Printed(env, "Failed to execute command. Invalid value 'gifts' for 'type' (expected sold, won, expired, "
        .. "cancelled, outbid or other)"), 1, "an unknown kind")
    Slash(env, "type won maybe")
    H.eq(#Printed(env, "Failed to execute command. Invalid value 'maybe' for 'type' (expected on or off)"), 1, "on or off")
    Slash(env, "type won")
    H.eq(#Printed(env, "Failed to execute command. Wrong number of arguments for 'type' (expected 2)"), 1, "count")
    Slash(env, "")
    H.eq(#Printed(env, "/fem type <type> <on|off> - Switch a mail type on or off"), 1, "in the help")
end)

H.test("the kinds a run takes from are the ones on at its start; Shift+click is not touched", function()
    local ns, env, seen = Load({ mails = AuctionInbox() })
    ns.SetKind("outbid", false)
    ns.Start("gold")
    -- switched during the run: the run keeps its kinds
    ns.SetKind("outbid", true)
    ns.SetKind("sold", false)
    Run(ns, env)
    H.eq(#seen.takes, 2, "the sale and the alt's gold")
    H.eq(env.money, 50300, "their gold")
    local outbid
    for index, mail in ipairs(env.mails) do
        if mail.subject == "Outbid on Silk Cloth" then outbid = index end
    end
    H.eq(Hover(env, outbid), "Blizzard's line / Shift+click: take everything in this mail", "the hint on an outbid mail")
end)

--------------------------------------------------------------------------------
-- Stacks topped up at the free slots limit (FRV-349)
--------------------------------------------------------------------------------

H.test("with full bags an attachment that fits whole into a stack you carry is taken, the free slots unchanged", function()
    local ns, env, seen = Load({ free = 0, bagItems = { { itemID = 2589, count = 5 } }, maxStack = { [2589] = 20,
        [2592] = 20 }, mails = {
        Mail({ subject = "Auction won: Linen Cloth", items = { [1] = { itemID = 2589, count = 10 } } }),
        Mail({ subject = "Auction won: Wool Cloth", items = { [1] = { itemID = 2592, count = 3 } } }),
        Mail({ subject = "Auction won: Linen Cloth", items = { [1] = { itemID = 2589, count = 20 } } })
    } })
    H.eq(MenuTexts(env):match("Collect items: [^|]+"), "Collect items: 3 items ", "the menu counts every item")
    ns.Start("items")
    Run(ns, env)
    H.eq(#seen.takes, 1, "only the linen that fits")
    H.eq(env.free, 0, "no slot used")
    H.eq(env.bagItems[1].count, 15, "the stack topped up")
    H.eq(#seen.violations, 0, "violations")
    H.same(Summaries(env), { "[FEM] Collected 1 item (1 into stacks you carry) from 1 mail, stopped, your bags are full: "
        .. "2 items in 2 mails are left, none of them fits into a stack you carry." }, "chat")
    env.printed = {}
    Slash(env, "debug")
    H.eq(#Printed(env, "stack room: Item 2589 5, Item 2592 none"), 1, "the room per item")
    H.eq(#Printed(env, "last step: TakeInboxItem(1, 1): Item 2589 x10 from Auction House (tops up a stack): success"), 1,
        "the step")
end)

H.test("with Keep free bag slots 2, stacks are topped up past the limit; below it nothing changes", function()
    local ns, env, seen = Load({ free = 3, bagItems = { { itemID = 2589, count = 1 } }, maxStack = { [2589] = 20 },
        mails = {
        Mail({ subject = "A", items = { [1] = { itemID = 4306 } } }),
        Mail({ subject = "B", items = { [1] = { itemID = 4338 } } }),
        Mail({ subject = "C", items = { [1] = { itemID = 2589, count = 4 } } })
    } })
    ns.SetKeep(2)
    ns.Start("items")
    Run(ns, env)
    H.eq(#seen.takes, 2, "the silk (a slot), then at the limit the linen into its stack")
    H.eq(seen.takes[2].mail.subject, "C", "the linen")
    H.eq(env.free, 2, "the limit kept")
    H.same(Summaries(env), { "[FEM] Collected 2 items (1 into stacks you carry) from 2 mails, stopped with 2 bag slots "
        .. "free: 1 item in 1 mail is left, it fits into no stack you carry." }, "chat")
end)

H.test("with Top up stacks off a run stops at the limit as in 1.0", function()
    local ns, env, seen = Load({ free = 0, bagItems = { { itemID = 2589, count = 5 } }, maxStack = { [2589] = 20 }, mails = {
        Mail({ subject = "Auction won: Linen Cloth", items = { [1] = { itemID = 2589, count = 10 } } })
    } })
    Slash(env, "stacks off")
    H.eq(ns.GetDB().stacks, false, "off")
    H.eq(#Printed(env, "[FEM] Top up stacks past the free slots limit set to off"), 1, "the line")
    ns.Start("items")
    Run(ns, env)
    H.eq(#seen.takes, 0, "no take")
    H.same(Summaries(env), { "[FEM] Nothing collected, stopped, your bags are full: 1 item in 1 mail is left." }, "chat")
    Slash(env, "stacks maybe")
    H.eq(#Printed(env, "Failed to execute command. Invalid value 'maybe' for 'stacks' (expected on or off)"), 1, "wrong")
end)

H.test("the safety net: a top-up that used a slot after all turns the rule off and the run stops at the limit", function()
    local ns, env, seen = Load({ free = 2, bagItems = { { itemID = 2589, count = 5 } }, maxStack = { [2589] = 20 }, mails = {
        Mail({ subject = "A", items = { [1] = { itemID = 2589, count = 10 } } }),
        Mail({ subject = "B", items = { [1] = { itemID = 2589, count = 4 } } })
    } })
    -- the server puts the item into an empty slot, not into the stack
    env.noMerge = true
    ns.SetKeep(2)
    ns.Start("items")
    Run(ns, env)
    H.eq(#seen.takes, 1, "one top-up, then no more")
    H.eq(env.free, 1, "the slot it used")
    H.same(Summaries(env), { "[FEM] Collected 1 item from 1 mail, stacks were not topped up as expected: stopped at the "
        .. "limit, 1 item in 1 mail is left." }, "chat")
end)

H.test("a unique item that would fit a stack but the server refuses is skipped and counted", function()
    local ns, env, seen = Load({ free = 0, bagItems = { { itemID = 18154, count = 1 } }, maxStack = { [18154] = 5 },
        mails = {
        Mail({ subject = "Unique", items = { [1] = { itemID = 18154, count = 1, unique = true } } })
    } })
    env.unique = { [18154] = true }
    ns.Start("items")
    Run(ns, env)
    H.eq(#seen.takes, 4, "tried in every pass")
    H.same(Summaries(env), { "[FEM] Nothing collected. 1 item could not be taken: the server refused (for example a "
        .. "unique item you already carry)." }, "chat")
end)

H.test("a locked stack and a quiver's stacks give no room", function()
    local ns, env, seen = Load({ free = 0, bagItems = { { itemID = 2589, count = 5, locked = true } },
        maxStack = { [2589] = 20 }, mails = {
        Mail({ subject = "Auction won: Linen Cloth", items = { [1] = { itemID = 2589, count = 10 } } })
    } })
    ns.Start("items")
    Run(ns, env)
    H.eq(#seen.takes, 0, "no take")
end)

--------------------------------------------------------------------------------
-- Going on after the inbox refreshed (FRV-350)
--------------------------------------------------------------------------------

-- Mails of 1g each held back on the server
local function Held(count, prefix)
    local mails = {}
    for i = 1, count do mails[i] = Mail({ subject = (prefix or "Held ") .. i, money = 10000 }) end
    return mails
end

H.test("a run takes the shown mail, waits with a line, and goes on with the next list: one line at the end", function()
    local ns, env, seen = Load({ mails = Held(2, "Shown "), serverQueue = Held(3) })
    ns.Start("gold")
    Run(ns, env, 3, true)
    H.eq(#seen.takes, 2, "the shown mail taken")
    H.eq(ns.IsRunning(), true, "still running")
    H.eq(ns.IsWaiting(), true, "waiting")
    H.same(Printed(env, "on the server"), { "[FEM] 3 more mails on the server: waiting 27 s for the inbox to refresh "
        .. "(stop with the arrow or /fem stop)." }, "the wait's line")
    H.eq(env.ForeverEnhancedMailboxButton.normalTexture, "Interface\\Buttons\\UI-GroupLoot-Pass-Up", "the stop sign")
    -- Blizzard's own refresh brings the next list
    Run(ns, env, 10, true)
    H.eq(#seen.takes, 2, "nothing taken while waiting")
    env.DeliverList()
    Run(ns, env)
    H.eq(ns.IsRunning(), false, "done")
    H.eq(#seen.takes, 5, "the new list taken")
    H.eq(#seen.checks, 0, "no CheckInbox: the list came within the wait")
    H.same(Summaries(env), { "[FEM] Collected 5g from 5 mails in 2 inbox lists." }, "one line")
end)

H.test("after the wait the AddOn asks for the list itself, only while the game allows it and once per wait", function()
    local ns, env, seen = Load({ mails = Held(1, "Shown "), serverQueue = Held(2) })
    env.checkSeconds = 5
    ns.Start("gold")
    Run(ns, env, 8, true)
    H.eq(#seen.checks, 0, "the wait is over, but the game says no")
    env.canCheck = true
    Run(ns, env)
    H.eq(#seen.checks, 1, "one CheckInbox")
    H.eq(#seen.violations, 0, "never while the game says no")
    H.same(Summaries(env), { "[FEM] Collected 3g from 3 mails in 2 inbox lists." }, "chat")
end)

H.test("no new list within the wait and 15 s: the run stops, with one CheckInbox at most", function()
    local ns, env, seen = Load({ mails = Held(1, "Shown "), serverQueue = Held(3) })
    env.canCheck, env.checkSeconds = true, 0
    env.noList = true
    ns.Start("gold")
    Run(ns, env, 16, true)
    H.eq(ns.IsWaiting(), true, "still waiting at 16 s")
    H.eq(#seen.checks, 1, "asked once")
    Slash(env, "debug")
    H.eq(#Printed(env, "waiting for the next inbox list: 15 s so far (wait 2 s, stops at 17 s), CheckInbox sent"), 1,
        "debug")
    -- the inbox is looked at once a second: the stop comes within a second of wait + 15 s
    Run(ns, env, 3, true)
    H.eq(ns.IsRunning(), false, "stopped")
    H.eq(#seen.checks, 1, "asked once only")
    H.same(Summaries(env), { "[FEM] Collected 1g from 1 of 1 mail, stopped: the inbox did not refresh. 3 more mails "
        .. "wait on the server." }, "chat")
end)

H.test("a stop during the wait: the stop sign, /fem stop, the mailbox closing; the answer timeout does not count", function()
    for _, stop in ipairs({ "arrow", "slash", "closed" }) do
        local ns, env, seen = Load({ mails = Held(1, "Shown "), serverQueue = Held(3) })
        ns.Start("gold")
        Run(ns, env, 2, true)
        H.eq(ns.IsWaiting(), true, stop .. ": waiting")
        -- another command pending for 12 s: no "did not answer" stop while waiting
        env.neverAnswer = true
        env.pending = { at = env.clock, kind = "money" }
        Run(ns, env, 12, true)
        H.eq(ns.IsWaiting(), true, stop .. ": still waiting")
        if stop == "arrow" then
            env.ForeverEnhancedMailboxButton.scripts.OnClick(env.ForeverEnhancedMailboxButton)
        elseif stop == "slash" then
            Slash(env, "stop")
        else
            env.MailFrame.shown, env.InboxFrame.shown = false, false
            env.FireEvent("MAIL_CLOSED")
        end
        H.eq(ns.IsRunning(), false, stop .. ": stopped")
        env.pending, env.neverAnswer = nil, nil
        env.DeliverList()
        Run(ns, env, 3, true)
        H.eq(#seen.takes, 1, stop .. ": nothing taken after the stop")
        local reason = stop == "closed" and "the mailbox closed" or "you stopped it"
        H.same(Summaries(env), { "[FEM] Collected 1g from 1 of 1 mail, stopped: " .. reason .. ". 3 more mails wait on "
            .. "the server." }, stop .. ": chat")
    end
end)

H.test("a new list with nothing the run takes ends it", function()
    local queue = { Mail({ sender = "Tester", subject = "COD", cod = 500, items = { [1] = { itemID = 2589 } } }) }
    local ns, env, seen = Load({ mails = Held(1, "Shown "), serverQueue = queue })
    ns.Start("gold")
    Run(ns, env, 2, true)
    env.DeliverList()
    Run(ns, env, 3, true)
    H.eq(ns.IsRunning(), false, "ended")
    H.same(Summaries(env), { "[FEM] Collected 1g from 1 mail." }, "chat")
end)

H.test("/fem refresh switches the option; off, a run ends with the shown list", function()
    local ns, env, seen = Load({ mails = Held(1, "Shown "), serverQueue = Held(3) })
    Slash(env, "refresh off")
    H.eq(ns.GetDB().refresh, false, "off")
    H.eq(#Printed(env, "[FEM] Wait for the next mails when the inbox holds more than it shows: set to off"), 1, "the line")
    ns.Start("gold")
    Run(ns, env)
    H.eq(#Printed(env, "waiting"), 0, "no wait")
    H.same(Summaries(env), { "[FEM] Collected 1g from 1 mail. 3 more mails wait on the server." }, "chat")
    env.printed = {}
    Slash(env, "debug")
    H.eq(#Printed(env, "inbox: 0 mails shown (numItems), 3 on the server (totalItems), CanCheckInbox false (27 s)"), 1,
        "debug")
end)

--------------------------------------------------------------------------------
-- Collect gold and items (FRV-351)
--------------------------------------------------------------------------------

-- The takes as "<subject> money" / "<subject> item <slot>"
local function TakeTexts(seen)
    local out = {}
    for i, take in ipairs(seen.takes) do
        out[i] = take.mail.subject .. " " .. take.kind .. (take.slot and (" " .. take.slot) or "")
    end
    return out
end

H.test("Collect gold and items takes per mail its money, then its items from slot 16 down, and says what arrived",
    function()
    local ns, env, seen = Load({ mails = {
        Mail({ subject = "Auction successful: Linen Cloth", money = 50000 }),
        Mail({ sender = "Alt", subject = "Gold and two", money = 300, items = { [1] = { itemID = 4306 },
            [5] = { itemID = 4338 } } }),
        Mail({ sender = "Tester", subject = "COD", cod = 9000, items = { [1] = { itemID = 2589 } } }),
        Mail({ sender = "Game Master", subject = "Restored", money = 777, gm = true }),
        Mail({ subject = "Auction won: Wool Cloth", items = { [1] = { itemID = 2592, count = 20 } } })
    } })
    MenuClick(env, "Collect gold and items")
    H.eq(ns.RunMode(), "all", "running")
    Run(ns, env)
    H.eq(#seen.violations, 0, "violations: " .. table.concat(seen.violations, ", "))
    H.same(TakeTexts(seen), { "Auction successful: Linen Cloth money", "Gold and two money", "Gold and two item 5",
        "Gold and two item 1", "Auction won: Wool Cloth item 1" }, "the takes")
    H.eq(env.money, 50300, "the gold arrived")
    H.same(Summaries(env), { "[FEM] Collected 5g 3s and 3 items from 3 mails, 1 COD mail skipped, 1 GM mail skipped." },
        "chat")
end)

H.test("Collect gold and items at the bag limit takes the gold of the mails left, then stops with what is left",
    function()
    local ns, env, seen = Load({ free = 1, mails = {
        Mail({ subject = "A", money = 100, items = { [1] = { itemID = 4306 }, [2] = { itemID = 4338 } } }),
        Mail({ subject = "B", items = { [1] = { itemID = 2589 } } }),
        Mail({ subject = "C", money = 200 })
    } })
    ns.Start("all")
    Run(ns, env)
    H.same(TakeTexts(seen), { "A money", "A item 2", "C money" }, "the gold of C after the limit")
    H.eq(env.money, 300, "all the gold")
    H.same(Summaries(env), { "[FEM] Collected 3s and 1 item from 2 mails, stopped, your bags are full: 2 items in 2 mails "
        .. "are left, none of them fits into a stack you carry." }, "chat")
end)

H.test("Collect gold and items takes only from the mail types switched on; /fem all starts it, /fem help lists it", function()
    local ns, env, seen = Load({ mails = AuctionInbox() })
    for _, kind in ipairs({ "sold", "won", "cancelled", "outbid" }) do ns.SetKind(kind, false) end
    H.eq(MenuTexts(env):match("Collect gold and items: [^|]+"), "Collect gold and items: 3s and 2 items ", "the menu")
    Slash(env, "all")
    H.eq(ns.RunMode(), "all", "started")
    Run(ns, env)
    H.same(TakeTexts(seen), { "Auction expired: Wool Cloth item 1", "For you money", "For you item 1" }, "the takes")
    H.same(Summaries(env), { "[FEM] Collected 3s and 2 items from 2 mails, 4 mails of mail types you switched off left." },
        "chat")
    env.printed = {}
    Slash(env, "help")
    H.eq(#Printed(env, "/fem all - Collect gold and items"), 1, "all in the help")
    H.eq(#Printed(env, "/fem selected - Collect selected"), 1, "selected in the help")
    H.eq(#Printed(env, "/fem clear - Clear the selection"), 1, "clear in the help")
end)

--------------------------------------------------------------------------------
-- The selection and Collect selected (FRV-352)
--------------------------------------------------------------------------------

-- The checkbox on row i
local function Box(env, i)
    return env["ForeverEnhancedMailboxSelect" .. i]
end

-- The rows' checkboxes as text: "x" ticked, "o" not ticked, "-" greyed, "." hidden
local function Boxes(env)
    local out = {}
    for i = 1, 7 do
        local box = Box(env, i)
        if not box:IsShown() then
            out[i] = "."
        elseif box.enabled == false then
            out[i] = "-"
        else
            out[i] = box:GetChecked() and "x" or "o"
        end
    end
    return table.concat(out)
end

-- A click on row i's checkbox (also on a greyed one: the AddOn must refuse it itself)
local function Tick(env, i)
    local box = Box(env, i)
    box.scripts.OnClick(box)
end

-- Take a mail out by hand (Shift+click): it leaves the inbox, which updates
local function TakeByHand(env, index)
    table.remove(env.mails, index)
    env.FireEvent("MAIL_INBOX_UPDATE")
end

-- Mails "M1" to "Mn" with i silver each
local function Numbered(count)
    local mails = {}
    for i = 1, count do mails[i] = Mail({ subject = "M" .. i, money = i * 100 }) end
    return mails
end

H.test("a checkbox on each row with a mail: greyed with the reason on COD, GM and empty mail; a tick selects", function()
    local ns, env = Load({ mails = {
        Mail({ subject = "Gold", money = 500 }),
        Mail({ sender = "Tester", subject = "COD", cod = 9000, items = { [1] = { itemID = 2589 } } }),
        Mail({ sender = "Game Master", subject = "Restored", money = 777, gm = true }),
        Mail({ subject = "Items", items = { [2] = { itemID = 2589 } } }),
        Mail({ sender = "Alt", subject = "Letter", text = true })
    } })
    H.eq(Boxes(env), "o--o-..", "the boxes")
    Box(env, 2).scripts.OnEnter(Box(env, 2))
    H.eq(table.concat(env.GameTooltip.lines, " / "), "Collect selected / COD mail cannot be selected: open it to pay.",
        "why a COD mail cannot be selected")
    Box(env, 5).scripts.OnEnter(Box(env, 5))
    H.eq(env.GameTooltip.lines[2], "Nothing to take from this mail.", "a letter")
    Tick(env, 1)
    Tick(env, 2)
    Tick(env, 3)
    H.eq(Boxes(env), "x--o-..", "only the gold selected")
    H.eq(ns.SelectedCount(), 1, "one")
    H.eq(MenuTexts(env):match("Collect selected.*Clear selection"), "Collect selected (1) | Clear selection", "the menu")
    Tick(env, 1)
    H.eq(Boxes(env), "o--o-..", "unselected again")
end)

H.test("the selection follows its mails across pages and when a mail above leaves; Collect selected takes only them",
    function()
    local ns, env, seen = Load({ mails = Numbered(10) })
    H.eq(Boxes(env), "ooooooo", "page 1")
    Tick(env, 2)
    env.TurnPage(2)
    H.eq(Boxes(env), "ooo....", "page 2: M8 to M10")
    Tick(env, 2)
    H.eq(Boxes(env), "oxo....", "M9 selected")
    env.TurnPage(1)
    H.eq(Boxes(env), "oxooooo", "back on page 1: M2 still selected")
    -- M1 taken by hand: every mail moves up one
    TakeByHand(env, 1)
    H.eq(Boxes(env), "xoooooo", "M2 now on row 1")
    env.TurnPage(2)
    H.eq(Boxes(env), "xo.....", "M9 now on row 1 of page 2")
    H.eq(ns.SelectedCount(), 2, "both")
    env.TurnPage(1)
    MenuClick(env, "Collect selected (2)")
    H.eq(ns.RunMode(), "selected", "running")
    H.eq(Boxes(env), ".......", "no boxes while it runs")
    Run(ns, env)
    H.same(TakeTexts(seen), { "M2 money", "M9 money" }, "exactly the selected mails")
    H.eq(#seen.violations, 0, "violations")
    H.same(Summaries(env), { "[FEM] Collected 11s from 2 selected mails." }, "chat")
    H.eq(ns.SelectedCount(), 0, "the emptied mails left the selection")
    H.eq(Boxes(env), "ooooooo", "the boxes back")
    -- every take right after a read of its own index's header
    for index, entry in ipairs(seen.log) do
        if entry[1] == "take" then
            H.eq(seen.log[index - 1][1] .. seen.log[index - 1][2], "header" .. entry[2], "a header read before the take")
        end
    end
end)

H.test("Collect selected takes the money, then the items slot 16 down; the free slots rule applies, the kinds do not",
    function()
    local ns, env, seen = Load({ free = 2, mails = {
        Mail({ subject = "Auction expired: Wool Cloth", money = 100, items = { [1] = { itemID = 2592 },
            [3] = { itemID = 4306 } } }),
        Mail({ sender = "Alt", subject = "Not selected", money = 500, items = { [1] = { itemID = 4338 } } })
    } })
    ns.SetKind("expired", false)
    ns.SetKeep(1)
    Tick(env, 1)
    Slash(env, "selected")
    Run(ns, env)
    H.same(TakeTexts(seen), { "Auction expired: Wool Cloth money", "Auction expired: Wool Cloth item 3" }, "the takes")
    H.same(Summaries(env), { "[FEM] Collected 1s and 1 item from 1 selected mail, stopped with 1 bag slot free: 1 item "
        .. "in 1 selected mail is left, it fits into no stack you carry." }, "chat")
    H.eq(Boxes(env), "xo.....", "the mail stays selected with what is left")
    H.eq(env.mails[2].money, 500, "nothing taken from the mail not selected")
end)

H.test("a run's emptied mail above two identical mails leaves: Collect selected takes the selected one, not its twin "
    .. "(FRV-363)", function()
    local function Won()
        return Mail({ subject = "Auction won: Linen Cloth", items = { [1] = { itemID = 2589, count = 20 } } })
    end
    local x, t1, t2 = Mail({ subject = "Gold", money = 500 }), Won(), Won()
    local ns, env, seen = Load({ mails = { x, t1, t2 } })
    Tick(env, 1)
    Tick(env, 2)
    H.eq(Boxes(env), "xxo....", "X and T1 selected")
    Slash(env, "selected")
    Run(ns, env)
    H.same(TakeTexts(seen), { "Gold money", "Auction won: Linen Cloth item 1" }, "the takes")
    H.eq(seen.takes[2].mail, t1, "the item came from T1")
    H.eq(#env.mails, 1, "one mail left")
    H.eq(env.mails[1], t2, "T2 stays")
    H.eq(t2.items[1].count, 20, "with its item")
    H.eq(#seen.violations, 0, "violations")
    H.same(Summaries(env), { "[FEM] Collected 5s and 1 item from 2 selected mails." }, "chat")
end)

H.test("a selected mail that changed before its step is skipped: nothing is taken from it", function()
    local ns, env, seen = Load({ mails = Numbered(3) })
    Tick(env, 1)
    Tick(env, 2)
    ns.Start("selected")
    -- M1 taken and answered; before the next step M2's money changes (another take of its money)
    Run(ns, env, 0.2, true)
    H.eq(#seen.takes, 1, "M1 taken")
    env.mails[1].money = 50
    Run(ns, env)
    H.same(TakeTexts(seen), { "M1 money" }, "M2 skipped")
    H.same(Summaries(env), { "[FEM] Collected 1s from 1 selected mail." }, "chat")
    H.eq(ns.SelectedCount(), 0, "M2 left the selection")
end)

H.test("the selection is cleared when the mailbox closes, by /fem clear and Clear selection; none selected says so",
    function()
    local ns, env, seen = Load({ mails = Numbered(3) })
    Slash(env, "selected")
    H.eq(#Printed(env, "Failed to collect mail. No mail is selected: tick the box on a mail's row in the inbox first"), 1,
        "nothing selected")
    H.eq(ns.IsRunning(), false, "no run")
    Tick(env, 1)
    Tick(env, 3)
    env.MailFrame.shown, env.InboxFrame.shown = false, false
    env.FireEvent("MAIL_CLOSED")
    env.MailFrame.shown, env.InboxFrame.shown = true, true
    env.InboxFrame:Update()
    H.eq(Boxes(env), "ooo....", "cleared at MAIL_CLOSED")
    Tick(env, 2)
    env.printed = {}
    Slash(env, "clear")
    H.eq(#Printed(env, "[FEM] Selection cleared (1 mail)"), 1, "/fem clear")
    Slash(env, "clear")
    H.eq(#Printed(env, "[FEM] No mail is selected"), 1, "nothing to clear")
    Tick(env, 2)
    MenuClick(env, "Clear selection")
    H.eq(Boxes(env), "ooo....", "Clear selection")
    H.eq(#seen.takes, 0, "nothing taken")
end)

H.test("the checkboxes hide with the AddOn off; /fem debug lists the selection", function()
    local ns, env = Load({ mails = Numbered(2) })
    Tick(env, 2)
    Slash(env, "off")
    H.eq(Boxes(env), ".......", "off")
    Slash(env, "on")
    H.eq(Boxes(env), "ox.....", "on again, the selection kept")
    env.printed = {}
    Slash(env, "debug")
    H.eq(#Printed(env, "selection: 1 mail"), 1, "the count")
    H.eq(#Printed(env, "1. Auction House | M2 | money 2s | 0 items | 29 days left | mail 2"), 1, "the entry")
end)

--------------------------------------------------------------------------------
-- Collect gold when the mailbox opens (FRV-603)
--------------------------------------------------------------------------------

-- Walk up to the mailbox: the game says it is open, its list comes a moment later
local function OpenMailbox(env)
    env.FireEvent("MAIL_SHOW")
    env.FireEvent("MAIL_INBOX_UPDATE")
end

H.test("the gold is collected by itself when the mailbox opens, also with full bags, COD and GM mail left alone", function()
    local ns, env, seen = Load({ free = 0, settings = { autoItems = false }, mails = {
        Mail({ subject = "A", money = 50000, items = { [1] = { itemID = 2589 } } }),
        Mail({ sender = "Tester", subject = "COD", money = 100, cod = 9000 }),
        Mail({ subject = "GM", money = 700, gm = true }),
        Mail({ subject = "B", money = 300 })
    } })
    OpenMailbox(env)
    H.eq(ns.IsRunning(), false, "not inside the event")
    Run(ns, env, 10, true)
    H.same(TakeTexts(seen), { "A money", "B money" }, "the gold of the two")
    H.eq(env.money, 50300, "their gold")
    H.eq(#seen.violations, 0, "COD and GM untouched")
    H.same(Summaries(env), { "[FEM] Collected 5g 3s from 2 mails, 1 COD mail skipped, 1 GM mail skipped." }, "one line")
end)

H.test("the automatic gold takes only the mail types that are on, and says nothing when none waits", function()
    local ns, env, seen = Load({ settings = { autoItems = false, kinds = { other = false } }, mails = {
        Mail({ subject = "Auction successful: Linen Cloth", invoice = "seller", money = 50000 }),
        Mail({ sender = "Alt", subject = "For you", money = 300 })
    } })
    OpenMailbox(env)
    Run(ns, env, 10, true)
    H.same(TakeTexts(seen), { "Auction successful: Linen Cloth money" }, "the sale")
    env.printed = {}
    env.FireEvent("MAIL_CLOSED")
    OpenMailbox(env)
    Run(ns, env, 10, true)
    H.eq(#seen.takes, 1, "the other mail's gold stays")
    H.eq(#env.printed, 0, "nothing printed")
end)

H.test("the automatic gold starts once per visit: not again after Stop, again at the next visit", function()
    local ns, env, seen = Load({ settings = { autoItems = false }, mails = { Mail({ subject = "A", money = 100 }),
        Mail({ subject = "B", money = 200 }), Mail({ subject = "C", money = 300 }) } })
    env.canCheck, env.checkSeconds = true, 0
    OpenMailbox(env)
    Run(ns, env, 1.1, true)
    H.eq(ns.RunMode(), "gold", "it runs")
    env.ForeverEnhancedMailboxButton.scripts.OnClick(env.ForeverEnhancedMailboxButton)
    H.eq(ns.IsRunning(), false, "the stop sign stops it")
    local takes = #seen.takes
    env.FireEvent("MAIL_INBOX_UPDATE")
    Run(ns, env, 60, true)
    H.eq(#seen.takes, takes, "not again in this visit")
    H.eq(ns.engine.scripts.OnUpdate, nil, "nothing ticks any more")
    env.FireEvent("MAIL_CLOSED")
    OpenMailbox(env)
    Run(ns, env, 10, true)
    H.eq(env.money, 600, "the rest at the next visit")
end)

H.test("the automatic gold waits for the list: none yet, a command pending, no update at all", function()
    -- the list comes 2 s later
    local ns, env = Load({ settings = { autoItems = false }, mails = {} })
    OpenMailbox(env)
    Run(ns, env, 2, true)
    H.eq(ns.IsRunning(), false, "no mail yet")
    env.mails = { Mail({ subject = "A", money = 100 }) }
    env.FireEvent("MAIL_INBOX_UPDATE")
    Run(ns, env, 5, true)
    H.eq(env.money, 100, "taken once it came")
    -- a mailbox opened again within a minute gets no MAIL_INBOX_UPDATE: the list it has counts after a second
    ns, env = Load({ settings = { autoItems = false }, mails = { Mail({ subject = "A", money = 100 }) } })
    env.FireEvent("MAIL_SHOW")
    Run(ns, env, 0.9, true)
    H.eq(ns.IsRunning(), false, "not before a second")
    Run(ns, env, 5, true)
    H.eq(env.money, 100, "then taken")
    -- another command is on its way
    ns, env = Load({ settings = { autoItems = false }, mails = { Mail({ subject = "A", money = 100 }) } })
    local pending = env.C_Mail.IsCommandPending
    env.C_Mail.IsCommandPending = function() return true end
    OpenMailbox(env)
    Run(ns, env, 3, true)
    H.eq(ns.IsRunning(), false, "waits")
    env.C_Mail.IsCommandPending = pending
    Run(ns, env, 5, true)
    H.eq(env.money, 100, "then taken")
    H.eq(#Printed(env, "Failed"), 0, "no error line")
    -- an empty mailbox: it gives up
    ns, env = Load({ settings = { autoItems = false }, mails = {} })
    env.canCheck, env.checkSeconds = true, 0
    OpenMailbox(env)
    Run(ns, env, 33, true)
    H.eq(ns.engine.scripts.OnUpdate, nil, "nothing ticks any more")
    H.eq(#env.printed, 0, "nothing printed")
end)

H.test("a mailbox opened again shows the old list first: gold in the list that follows is still collected", function()
    -- a letter and a COD mail stayed; the game lets the inbox ask for the new list only after 55 s
    local ns, env, seen = Load({ settings = { autoItems = false }, mails = { Mail({ subject = "Letter" }),
        Mail({ subject = "COD", money = 100, cod = 9000 }) } })
    env.canCheck, env.checkSeconds = false, 55
    env.FireEvent("MAIL_SHOW")
    Run(ns, env, 50, true)
    H.eq(#seen.takes, 0, "no gold in the old list")
    -- the player opens the letter: the list comes again as it was
    env.FireEvent("MAIL_INBOX_UPDATE")
    Run(ns, env, 5, true)
    H.eq(#seen.takes, 0, "still none")
    table.insert(env.mails, 1, Mail({ subject = "New", money = 700 }))
    env.FireEvent("MAIL_INBOX_UPDATE")
    Run(ns, env, 10, true)
    H.same(TakeTexts(seen), { "New money" }, "the new mail's gold")
    H.eq(#seen.violations, 0, "COD untouched")
    -- gold that comes long after the visit began waits for a click
    ns, env, seen = Load({ settings = { autoItems = false }, mails = { Mail({ subject = "Letter" }) } })
    env.canCheck, env.checkSeconds = false, 55
    env.FireEvent("MAIL_SHOW")
    Run(ns, env, 86, true)
    H.eq(ns.engine.scripts.OnUpdate, nil, "nothing ticks any more")
    table.insert(env.mails, 1, Mail({ subject = "Late", money = 700 }))
    env.FireEvent("MAIL_INBOX_UPDATE")
    Run(ns, env, 10, true)
    H.eq(#seen.takes, 0, "not taken")
end)

H.test("the automatic gold leaves a listed mail a second before it takes its money, however often the list comes", function()
    local ns, env, seen = Load({ settings = { autoItems = false }, mails = {} })
    OpenMailbox(env)
    Run(ns, env, 3, true)
    env.mails = { Mail({ subject = "Auction successful: Linen Cloth", invoice = "seller", money = 100 }) }
    for _ = 1, 9 do
        env.FireEvent("MAIL_INBOX_UPDATE")
        Run(ns, env, 0.1, true)
        H.eq(#seen.takes, 0, "not within the second")
    end
    for _ = 1, 4 do
        env.FireEvent("MAIL_INBOX_UPDATE")
        Run(ns, env, 0.1, true)
    end
    H.eq(#seen.takes, 1, "then taken, the updates in between do not put it off")
end)

H.test("the automatic gold stays away: switched off, the AddOn off, another run, Open All, a closed mailbox", function()
    local function Mails() return { Mail({ subject = "A", money = 100, items = { [1] = { itemID = 2589 } } }) } end
    local ns, env, seen = Load({ settings = { autoItems = false, autoGold = false }, mails = Mails() })
    OpenMailbox(env)
    Run(ns, env, 5, true)
    H.eq(#seen.takes, 0, "the setting off")
    ns, env, seen = Load({ settings = { enabled = false }, mails = Mails() })
    OpenMailbox(env)
    Run(ns, env, 5, true)
    H.eq(#seen.takes, 0, "the AddOn off")
    ns, env, seen = Load({ settings = { autoItems = false }, mails = Mails() })
    OpenMailbox(env)
    ns.Start("items")
    Run(ns, env, 10, true)
    H.same(TakeTexts(seen), { "A item 1" }, "the player's run, and no gold run after it")
    ns, env, seen = Load({ settings = { autoItems = false }, mails = Mails() })
    env.FireEvent("MAIL_SHOW")
    env.OpenAllMail:StartOpening()
    Run(ns, env, 5, true)
    env.OpenAllMail:StopOpening()
    Run(ns, env, 5, true)
    H.eq(#seen.takes, 0, "Open All came first")
    ns, env, seen = Load({ settings = { autoItems = false }, mails = Mails() })
    OpenMailbox(env)
    env.FireEvent("MAIL_CLOSED")
    Run(ns, env, 5, true)
    H.eq(#seen.takes, 0, "the mailbox closed again")
end)

--------------------------------------------------------------------------------
-- Collect items when the mailbox opens (FRV-661)
--------------------------------------------------------------------------------

H.test("the items and the gold are collected by themselves in one run when the mailbox opens", function()
    local ns, env, seen = Load({ settings = {}, mails = {
        Mail({ subject = "A", money = 50000, items = { [1] = { itemID = 2589 } } }),
        Mail({ sender = "Tester", subject = "COD", cod = 9000, items = { [1] = { itemID = 2589 } } }),
        Mail({ subject = "GM", gm = true, items = { [1] = { itemID = 2589 } } }),
        Mail({ subject = "B", items = { [1] = { itemID = 2592 } } })
    } })
    OpenMailbox(env)
    H.eq(#seen.takes, 0, "not inside the event")
    Run(ns, env, 1.1, true)
    H.eq(ns.RunMode(), "all", "one run for both")
    Run(ns, env, 10, true)
    H.same(TakeTexts(seen), { "A money", "A item 1", "B item 1" }, "the money first")
    H.eq(#seen.violations, 0, "COD and GM untouched")
    H.same(Summaries(env), { "[FEM] Collected 5g and 2 items from 2 mails, 1 COD mail skipped, 1 GM mail skipped." },
        "one line")
end)

H.test("each switch works alone: only the items, only the types that are on", function()
    local ns, env, seen = Load({ settings = { autoGold = false, kinds = { won = false } }, mails = {
        Mail({ subject = "A", money = 50000, items = { [1] = { itemID = 2589 } } }),
        Mail({ subject = "Auction won: Linen Cloth", invoice = "buyer", items = { [1] = { itemID = 2589 } } })
    } })
    OpenMailbox(env)
    Run(ns, env, 10, true)
    H.same(TakeTexts(seen), { "A item 1" }, "no gold, no item of a type switched off")
    env.printed = {}
    env.FireEvent("MAIL_CLOSED")
    OpenMailbox(env)
    Run(ns, env, 10, true)
    H.eq(#seen.takes, 1, "nothing more")
    H.eq(#env.printed, 0, "nothing printed")
end)

H.test("the automatic items stop at Keep free bag slots; with nothing that fits the run does not even start", function()
    local function Mails()
        return { Mail({ subject = "A", items = { [1] = { itemID = 2589 }, [2] = { itemID = 2592 } } }),
            Mail({ subject = "B", money = 300 }) }
    end
    local ns, env, seen = Load({ free = 6, settings = {}, mails = Mails() })
    OpenMailbox(env)
    Run(ns, env, 10, true)
    H.same(TakeTexts(seen), { "A item 2", "B money" }, "one item down to 5 free slots, and the gold below it")
    H.eq(env.free, 5, "kept free")
    H.eq(#Summaries(env), 1, "one line")
    -- the rest does not fit: the next visits stay quiet
    env.printed = {}
    env.FireEvent("MAIL_CLOSED")
    OpenMailbox(env)
    Run(ns, env, 10, true)
    H.eq(#seen.takes, 2, "nothing taken")
    H.eq(#env.printed, 0, "nothing printed")
    -- an item that tops up a stack is taken at the limit too
    ns, env, seen = Load({ free = 5, settings = {}, mails = { Mails()[1] }, maxStack = { [2592] = 20 },
        bagItems = { { itemID = 2592, count = 3 } } })
    OpenMailbox(env)
    Run(ns, env, 10, true)
    H.same(TakeTexts(seen), { "A item 2" }, "into the stack")
end)

H.test("what the server refuses an automatic run starts no other one in the next visits, the menu still tries it", function()
    local ns, env, seen = Load({ settings = {}, bagItems = { { itemID = 18154, count = 1 } }, mails = {
        Mail({ subject = "Unique", items = { [1] = { itemID = 18154, unique = true } } }),
        Mail({ subject = "Stuck", money = 5000, stuck = true })
    } })
    env.unique = { [18154] = true }
    local function Visit(seconds)
        env.printed = {}
        OpenMailbox(env)
        Run(ns, env, seconds or 30, true)
        env.FireEvent("MAIL_CLOSED")
    end
    Visit()
    H.eq(#seen.takes, 8, "the item and the stuck gold tried in every pass")
    H.eq(#Summaries(env), 1, "said once")
    for _ = 1, 2 do
        Visit()
        H.eq(#seen.takes, 8, "not again")
        H.eq(#env.printed, 0, "nothing printed")
    end
    -- something else to take starts a run; one that ends early forgets nothing
    table.insert(env.mails, 1, Mail({ subject = "New", money = 100 }))
    Visit(1.2)
    H.eq(TakeTexts(seen)[9], "New money", "the new mail")
    Visit()
    H.eq(#seen.takes, 9, "still not again")
    -- another mail with the refused item is another one too (until 1.5.2 the item blocked it for the session)
    table.insert(env.mails, Mail({ subject = "Second", items = { [1] = { itemID = 18154 } } }))
    Visit()
    H.eq(#Printed(env, "Collected 1 item from 1 mail"), 1, "taken")
    -- an identical mail that is not stuck is another one
    table.insert(env.mails, Mail({ subject = "Stuck", money = 5000 }))
    Visit()
    H.eq(env.money, 5100, "its gold")
    local takes = #seen.takes
    env.FireEvent("MAIL_SHOW")
    ns.Start("items")
    Run(ns, env)
    H.eq(#seen.takes, takes + 4, "a run of the player's tries the item")
end)

H.test("at the bag limit the automatic run goes on for the gold of the next list, a run from the menu does not", function()
    local function Options(settings)
        return { free = 5, settings = settings, serverQueue = Held(2), mails = {
            Mail({ subject = "A", money = 100, items = { [1] = { itemID = 2589 } } }) } }
    end
    local ns, env, seen = Load(Options({}))
    OpenMailbox(env)
    Run(ns, env, 5, true)
    H.same(TakeTexts(seen), { "A money" }, "the gold shown")
    H.eq(ns.RunMode(), "gold", "goes on for gold alone")
    H.eq(ns.IsWaiting(), true, "waiting for the list")
    env.DeliverList()
    Run(ns, env, 10, true)
    H.same(TakeTexts(seen), { "A money", "Held 1 money", "Held 2 money" }, "the gold of the next list")
    H.eq(ns.IsRunning(), false, "done")
    -- not when the player does not want to wait, has no automatic gold, or started the run
    for _, case in ipairs({ { refresh = false }, { autoGold = false }, { autoItems = false, autoGold = false } }) do
        ns, env, seen = Load(Options(case))
        OpenMailbox(env)
        if case.autoItems == false then ns.Start("all") end
        Run(ns, env, 10, true)
        H.eq(ns.IsRunning(), false, "ended")
    end
end)

H.test("a stopped automatic run stays stopped, also at the bag limit", function()
    local ns, env, seen = Load({ settings = {}, serverQueue = Held(2), mails = { Mail({ subject = "A", money = 100 }),
        Mail({ subject = "B", items = { [1] = { itemID = 2589 } } }) } })
    OpenMailbox(env)
    Run(ns, env, 1.1, true)
    H.eq(ns.RunMode(), "all", "it runs")
    env.ForeverEnhancedMailboxButton.scripts.OnClick(env.ForeverEnhancedMailboxButton)
    local takes = #seen.takes
    env.FireEvent("MAIL_INBOX_UPDATE")
    Run(ns, env, 60, true)
    H.eq(#seen.takes, takes, "not again in this visit")
    H.eq(ns.engine.scripts.OnUpdate, nil, "nothing ticks any more")
end)

--------------------------------------------------------------------------------
-- Free room only in normal bags (FRV-656)
--------------------------------------------------------------------------------

H.test("free slots and stack room count only in normal bags", function()
    local asked = {}
    local ns, env = Load({ maxStack = { [2589] = 20, [2934] = 20 }, bags = {
        [0] = { free = 2, family = 0, stacks = { { itemID = 2589, count = 15 } } },
        [1] = { free = 4, family = 0, item = 4500, class = 1, subclass = 0, stacks = { { itemID = 2589, count = 8 } } },
        -- a reagent bag in a normal bag slot: the family of a normal bag, but not its item class
        [2] = { free = 8, family = 0, item = 250001, class = 1, subclass = 11, stacks = { { itemID = 2934, count = 1 } } },
        [3] = { free = 12, family = 32, item = 22251, class = 1, subclass = 2, stacks = { { itemID = 2589, count = 1 } } },
        [4] = { free = 16, family = 1, item = 2662, class = 11, subclass = 2 },
        -- the reagent bag's own slot
        [5] = { free = 20, family = 0, item = 250001, class = 1, subclass = 11, stacks = { { itemID = 2589, count = 1 } } }
    } })
    local free = env.C_Container.GetContainerNumFreeSlots
    env.C_Container.GetContainerNumFreeSlots = function(bag)
        asked[bag] = true
        return free(bag)
    end
    H.eq(ns.FreeSlots(), 6, "the backpack and the normal bag")
    H.eq(asked[5], nil, "the reagent bag's slot is not looked at")
    H.same(ns.StackRoom({ [2589] = true, [2934] = true }), { [2589] = 12 }, "the stacks of the same bags")
    -- a bag whose item the game does not tell: its family decides
    env.bags[1].class = nil
    H.eq(ns.FreeSlots(), 6, "family 0 alone")
    env.bags[1].family = SECRET
    H.eq(ns.FreeSlots(), 2, "a hidden family does not count")
end)

H.test("a collection stops at the limit of the normal bags, whatever room a special bag has", function()
    local ns, env, seen = Load({ settings = { autoItems = false, autoGold = false, keepFree = 2 }, bags = {
        [0] = { free = 2, family = 0 },
        [1] = { free = 20, family = 0, item = 250001, class = 1, subclass = 11 }
    }, mails = { Mail({ subject = "A", items = { [1] = { itemID = 2589 } } }) } })
    ns.Start("items")
    Run(ns, env)
    H.eq(#seen.takes, 0, "nothing taken")
    H.same(Summaries(env), { "[FEM] Nothing collected, stopped with 2 bag slots free: 1 item in 1 mail is left, it fits "
        .. "into no stack you carry." }, "chat")
end)

--------------------------------------------------------------------------------
-- Row colors (FRV-657)
--------------------------------------------------------------------------------

-- The rows' colors as text: the first letter per row ("g", "o", "r", "-" for none)
local function RowColors(env)
    local letters = {}
    for i = 1, 7 do
        local texture = env["MailItem" .. i].made[1]
        local color = texture.shown and texture.color
        letters[i] = not color and "-" or (color[2] > color[1] and "g") or (color[2] > 0.1 and "o") or "r"
    end
    return table.concat(letters)
end

-- The rows record the textures made on them (before the AddOn hooks the mail frame)
local function LoadRows(options)
    local days = options.days
    options.mails = {}
    for i, left in ipairs(days) do options.mails[i] = Mail({ subject = "Mail " .. i, money = 1, days = left }) end
    return Load(options)
end

H.test("each row gets the color of its mail's days left, in step with the list and the pages", function()
    local ns, env = LoadRows({ settings = { autoItems = false, autoGold = false }, days = { 29, 3, 2.99, 1, 0.99, 0.01, 10, 0.5 } })
    H.eq(RowColors(env), "ggoorrg", "page 1")
    env.TurnPage(2)
    H.eq(RowColors(env), "r------", "page 2: the empty rows have none")
    env.TurnPage(1)
    table.remove(env.mails, 1)
    env.FireEvent("MAIL_INBOX_UPDATE")
    H.eq(RowColors(env), "goorrgr", "the mails moved up")
    ns.SetOption("expireDays", 1)
    H.eq(RowColors(env), "gggrrgr", "a threshold of 1 day")
    ns.SetOption("expireDays", 11)
    H.eq(RowColors(env), "ooorror", "a threshold of 11 days")
end)

H.test("the row colors follow their settings, the AddOn's switch and hidden values", function()
    local ns, env = LoadRows({ settings = { autoItems = false, autoGold = false, rowColorsExpiring = true }, days = { 29, 2, 0.5 } })
    H.eq(RowColors(env), "-or----", "only the expiring ones")
    ns.SetOption("rowColorsExpiring", false)
    H.eq(RowColors(env), "gor----", "all")
    ns.SetOption("rowColors", false)
    H.eq(RowColors(env), "-------", "off")
    ns.SetOption("rowColors", true)
    ns.SetAddonEnabled(false)
    H.eq(RowColors(env), "-------", "the AddOn off")
    ns.SetAddonEnabled(true)
    env.mails[2].days = SECRET
    env.FireEvent("MAIL_INBOX_UPDATE")
    H.eq(RowColors(env), "g-r----", "a hidden value gets no color")
end)

--------------------------------------------------------------------------------
-- A new inbox list while a run goes (FRV-995)
--------------------------------------------------------------------------------

-- The mails the server held back come into the list, above the shown ones or below them; the days left of the shown ones
-- step down with it
local function NextList(env, top)
    for _, mail in ipairs(env.mails) do mail.days = (mail.days or 29) - 90 / 86400 end
    if top then
        for i = #env.serverQueue, 1, -1 do table.insert(env.mails, 1, table.remove(env.serverQueue)) end
    end
    env.DeliverList()
end

-- A run with a list that comes after some frames of 0.05 s; stopFrames: stopped so many frames later. Returns what
-- arrived: { money, items, mails }
local function RunWithList(ns, env, mode, frames, top, stopFrames)
    local arrived, from, arrive = { money = 0, items = 0, mails = 0 }, {}, env.Arrive
    env.Arrive = function(take)
        if take.kind == "money" then arrived.money = arrived.money + take.mail.money else arrived.items = arrived.items + 1 end
        if not from[take.mail] then from[take.mail], arrived.mails = true, arrived.mails + 1 end
        arrive(take)
    end
    ns.Start(mode)
    Run(ns, env, frames * 0.05)
    NextList(env, top)
    if stopFrames then
        Run(ns, env, stopFrames * 0.05)
        ns.Stop("stopped")
    else
        Run(ns, env, 60)
    end
    return arrived
end

-- Parcels of an alt, all alike: gold and three stacks
local function Parcels(count)
    local mails = {}
    for i = 1, count do
        mails[i] = Mail({ sender = "Alt", subject = "Cloth", money = 100, items = { [1] = { itemID = 2589, count = 20 },
            [2] = { itemID = 2589, count = 20 }, [3] = { itemID = 2592, count = 20 } } })
    end
    return mails
end

local function Sales(count)
    local mails = {}
    for i = 1, count do mails[i] = Mail({ subject = "Auction successful: Leather Hat", money = 5000 }) end
    return mails
end

H.test("a new list at any moment of a run, above or below the shown mails: the line counts what arrived", function()
    for name, scene in pairs({ gold = { mails = Sales, shown = 4 }, items = { mails = Hats, shown = 4 },
        all = { mails = Parcels, shown = 2 } }) do
        for _, new in ipairs({ 1, 3 }) do
            for _, top in ipairs({ false, true }) do
                -- (a take comes every 7 frames: 3 apart meets every moment between two)
                for frames = 1, 22, 3 do
                    local ns, env, seen = Load({ free = 60, mails = scene.mails(scene.shown), serverQueue = scene.mails(new) })
                    local arrived = RunWithList(ns, env, name, frames, top)
                    local mails = scene.shown + new
                    local gold = name == "gold" and mails * 50 .. "s" or mails .. "s"
                    local what = name == "gold" and ns.FormatMoney(mails * 5000) or name == "items" and mails .. " items"
                        or gold .. " and " .. mails * 3 .. " items"
                    local scene = string.format("%s, %d new %s after %.2f s", name, new, top and "above" or "below", frames * 0.05)
                    H.eq(arrived.mails, mails, scene .. ": every mail gave")
                    H.same(Summaries(env), { "[FEM] Collected " .. what .. " from " .. mails .. " mails in 2 inbox lists." }, scene)
                    H.eq(#seen.violations, 0, scene .. ": violations")
                end
            end
        end
    end
end)

H.test("a run stopped after a new list came during its open take counts that take once", function()
    for _, new in ipairs({ 1, 3 }) do
        for _, top in ipairs({ false, true }) do
            -- the third take (0.1 s to its answer) is open after 15 frames; stopped before and after its answer
            for stop = 0, 4 do
                local ns, env = Load({ free = 60, mails = Hats(5), serverQueue = Hats(new) })
                env.latency = 0.12
                local arrived = RunWithList(ns, env, "items", 17, top, stop)
                local scene = string.format("%d new %s, stopped %d frames later", new, top and "above" or "below", stop)
                local line = Summaries(env)[1]
                H.eq(line:match("^%[FEM%] Collected (.-), stopped"), string.format("%d items from %d of %d mails in 2 inbox lists",
                    arrived.items, arrived.items, 5 + new), scene)
                H.eq(tonumber(line:match("(%d+) items? in %d+ mails? ")), 5 + new - arrived.items, scene .. ": left")
            end
        end
    end
end)

H.test("Collect selected: a list that puts mails above the ticked ones moves no tick to another mail", function()
    for _, top in ipairs({ true, false }) do
        for frames = 1, 40, 3 do
            local mails, queue = Parcels(4), Parcels(2)
            -- sent some seconds apart, the lower ones earlier; the first of the new ones holds what the second shown one
            -- holds once its gold is taken
            for i, mail in ipairs(mails) do mail.number, mail.days = i, 29 - i * 5 / 86400 end
            for i, mail in ipairs(queue) do mail.days = 29 + i * 5 / 86400 end
            queue[1].money = 0
            local ns, env, seen = Load({ free = 60, mails = mails, serverQueue = queue })
            TickRows(env, { 2, 4 })
            local ticked = { [mails[2]] = true, [mails[4]] = true }
            local arrived = RunWithList(ns, env, "selected", frames, top)
            local scene = string.format("%s after %.2f s", top and "above" or "below", frames * 0.05)
            for _, take in ipairs(seen.takes) do
                H.eq(ticked[take.mail], true, scene .. ": only from the ticked mails")
            end
            H.eq(arrived.items, 6, scene .. ": both emptied")
            H.same(Summaries(env), { "[FEM] Collected 2s and 6 items from 2 selected mails." }, scene)
        end
    end
end)

H.test("Collect selected: a new mail that cannot be told from a ticked one stops the run, which says what is left", function()
    local mails, queue = Parcels(2), Parcels(1)
    local new = queue[1]
    local ns, env, seen = Load({ free = 60, mails = mails, serverQueue = queue })
    TickRows(env, { 1, 2 })
    -- the first take of the second mail is refused, and a twin of it from the same moment comes with the next list
    env.refuse[5] = true
    ns.Start("selected")
    Run(ns, env, 1.5)
    H.eq(#seen.takes, 5, "the first mail is emptied")
    env.DeliverList()
    Run(ns, env)
    for _, take in ipairs(seen.takes) do H.eq(take.mail ~= new, true, "the new mail is not touched") end
    H.same(Summaries(env), { "[FEM] Collected 1s and 3 items from 1 of 2 selected mails, stopped: a new inbox list came in "
        .. "which not every selected mail could be told for sure, 3 items in 1 selected mail are left. The money of 1 selected "
        .. "mail could not be taken: the server refused." }, "chat")
end)

-- A list for an inbox that shows so many mails when it is full: the new mails come on top and push the lowest ones back to
-- the server, or the server fills it up; the days left step down by these seconds
local function PushList(env, new, seconds, full)
    for _, mail in ipairs(env.mails) do mail.days = mail.days - seconds / 86400 end
    for i = #new, 1, -1 do table.insert(env.mails, 1, new[i]) end
    while #env.mails > full do table.insert(env.serverQueue, 1, table.remove(env.mails)) end
    while #env.mails < full and env.serverQueue[1] do env.mails[#env.mails + 1] = table.remove(env.serverQueue, 1) end
    env.FireEvent("MAIL_INBOX_UPDATE")
end

H.test("a new list that pushes the lowest mails out of a full inbox: every take counts once", function()
    for _, seconds in ipairs({ 90, 1500 }) do
        for frames = 1, 40, 3 do
            for _, name in ipairs({ "gold", "all" }) do
                -- sent some seconds apart, else all alike
                local function Alike(count, from)
                    local mails = name == "gold" and Sales(count) or Parcels(count)
                    for i, mail in ipairs(mails) do mail.days = from - i * i / 86400 end
                    return mails
                end
                local ns, env, seen = Load({ free = 80, mails = Alike(10, 28), serverQueue = Alike(3, 27) })
                env.canCheck, env.checkSeconds = true, 0
                ns.Start(name)
                Run(ns, env, frames * 0.05)
                PushList(env, Alike(2, 29), seconds, 10)
                Run(ns, env, 60)
                H.same(Summaries(env), { "[FEM] Collected " .. (name == "gold" and "7g 50s" or "15s and 45 items")
                    .. " from 15 mails in " .. 2 + #seen.checks .. " inbox lists." }, string.format("%s, after %.2f s, %d s later", name, frames * 0.05, seconds))
            end
        end
    end
end)

H.test("Collect selected: mails pushed out by a new list move no tick, and a ticked one among them is named", function()
    -- (the run takes two mails: it is over after 0.75 s)
    for frames = 1, 14 do
        for _, last in ipairs({ 3, 6 }) do
            -- 1 and 3 (or the last one) are ticked, 2 and 5 are twins of 3 and 6 sent as long before as the list is old
            local mails = Sales(6)
            for i, mail in ipairs(mails) do mail.days, mail.money = 28 - i / 10, i * 100 end
            for _, i in ipairs({ 3, 6 }) do mails[i - 1].money, mails[i - 1].days = mails[i].money, mails[i].days + 300 / 86400 end
            local first, second = mails[1], mails[last]
            local ns, env, seen = Load({ mails = mails, serverQueue = Sales(1) })
            TickRows(env, { 1, last })
            ns.Start("selected")
            Run(ns, env, frames * 0.05)
            local new = Sales(2)
            for _, mail in ipairs(new) do mail.days = 29 end
            PushList(env, new, 300, 6)
            Run(ns, env)
            local scene = string.format("%d ticked, after %.2f s", last, frames * 0.05)
            for _, take in ipairs(seen.takes) do
                H.eq(take.mail == first or take.mail == second, true, scene .. ": only from the ticked mails")
            end
            local line, waits = Summaries(env)[1], #env.serverQueue == 1 and " 1 more mail waits on the server."
                or " " .. #env.serverQueue .. " more mails wait on the server."
            if #seen.takes == 2 then
                H.eq(line, "[FEM] Collected " .. (last == 3 and "4s" or "7s") .. " from 2 selected mails." .. waits, scene)
            else
                H.eq(last, 6, scene .. ": the mail still shown is taken")
                H.eq(line, "[FEM] Collected 1s from 1 of 2 selected mails, stopped: a new inbox list came in which not every "
                    .. "selected mail could be told for sure." .. waits, scene)
            end
        end
    end
end)

H.test("Collect selected: a ticked mail pushed out by a new list is named at the bag limit too", function()
    local mails = Parcels(6)
    for i, mail in ipairs(mails) do mail.days = 28 - i / 10 end
    local ns, env = Load({ settings = { autoItems = false, autoGold = false, keepFree = 5 }, free = 8, mails = mails,
        serverQueue = Sales(1) })
    TickRows(env, { 1, 3, 6 })
    ns.Start("selected")
    Run(ns, env, 0.5)
    local new = Sales(2)
    for _, mail in ipairs(new) do mail.days = 29 end
    PushList(env, new, 90, 6)
    Run(ns, env)
    H.eq(env.free, 5, "5 slots stay free")
    local line = Summaries(env)[1]
    H.eq(line:find("stopped with 5 bag slots free", 1, true) ~= nil, true, "the bag limit: " .. line)
    H.eq(line:find("A new inbox list came in which not every selected mail could be told for sure.", 1, true) ~= nil, true,
        "the lost mail: " .. line)
end)

H.test("Collect selected: a new list pushes nothing out where a take without an answer in time emptied the lowest mail", function()
    for _, says in ipairs({ true, false }) do
        for frames = 8, 70, 4 do
            local mails = Sales(6)
            for i, mail in ipairs(mails) do mail.days, mail.money = 28 - i / 10, i * 100 end
            local ns, env = Load({ mails = mails, serverQueue = Sales(1) })
            TickRows(env, { 1, 6 })
            -- the second take shows only 2.5 s later, with or without MAIL_SUCCESS
            env.lateTakes[2] = { after = 2.5, says = says }
            ns.Start("selected")
            Run(ns, env, frames * 0.05)
            local gone = #env.mails == 4
            local new = Sales(2)
            for _, mail in ipairs(new) do mail.days = 29 end
            PushList(env, new, 90, 6)
            Run(ns, env)
            local scene = string.format("%s, after %.2f s", says and "confirmed" or "no word", frames * 0.05)
            local line = Summaries(env)[1]
            if gone or #env.mails == 6 and env.mails[6] == mails[6] then
                H.eq(line:match("^%[FEM%] Collected 7s from 2 selected mails") ~= nil, true, scene .. ": " .. line)
            end
        end
    end
end)

H.test("Collect selected: gold the inbox shows late counts when a new list pushes its mail out (FRV-1027)", function()
    -- the take is held from 2.3 s on and tried again (and refused) a second later
    for _, frames in ipairs({ 50, 60, 72, 90 }) do
        local mails = Sales(6)
        for i, mail in ipairs(mails) do mail.days, mail.money = 28 - i / 10, i * 100 end
        mails[6].items = { [1] = { itemID = 2589 } }
        local ns, env = Load({ mails = mails, serverQueue = Sales(1) })
        TickRows(env, { 6 })
        env.lateTakes[1] = { after = 20, says = true }
        ns.Start("selected")
        Run(ns, env, frames * 0.05)
        local scene = string.format("after %.2f s", frames * 0.05)
        H.eq(env.money, 600, scene .. ": the gold came")
        local new = Sales(2)
        for _, mail in ipairs(new) do mail.days = 29 end
        PushList(env, new, 90, 6)
        Run(ns, env)
        H.same(Summaries(env), { "[FEM] Collected 6s from 1 of 1 selected mail, stopped: a new inbox list came in which not "
            .. "every selected mail could be told for sure. 3 more mails wait on the server." }, scene)
    end
end)

H.test("a mail pushed out by a new list after a take without effect does not count as collected (FRV-1027)", function()
    for name, scene in pairs({ gold = 0, items = 1 }) do
        for _, frames in ipairs({ 80, 95, 120 }) do
            local mails = {}
            for i = 1, 6 do
                mails[i] = Mail({ subject = "S" .. i, days = 28 - i / 10, money = name == "gold" and 100 or 0,
                    items = scene == 1 and { [1] = { itemID = 100 + i } } or nil })
            end
            mails[6].stuck = true
            local ns, env = Load({ mails = mails })
            ns.Start(name)
            Run(ns, env, frames * 0.05)
            local where = string.format("%s after %.2f s", name, frames * 0.05)
            H.eq(#env.mails, 1, where .. ": only the one without effect is left")
            -- letters fill the inbox above it, it goes back to the server
            local new = {}
            for i = 1, 6 do new[i] = Mail({ subject = "Letter " .. i, text = true, days = 29 }) end
            for i = 1, 3 do table.insert(env.mails, 1, new[i]) end
            env.FireEvent("MAIL_INBOX_UPDATE")
            Run(ns, env, 0.3)
            PushList(env, { new[4], new[5] }, 90, 5)
            H.eq(#env.serverQueue, 1, where .. ": pushed out")
            Run(ns, env, 90)
            local line = Summaries(env)[1]
            H.eq(line:match("^%[FEM%] Collected (.-) from 5 "), name == "gold" and "5s" or "5 items", where .. ": " .. line)
        end
    end
end)

-- The end of the line for mails left alone after a take was given up (FRV-1048)
local NOT_TRIED = ": an earlier take from the same or an identical mail did not show in the inbox in time. Tick them again once the "
    .. "inbox has caught up."

H.test("Collect selected: after a take is given up its identical mails wait for the next click (FRV-1027)", function()
    -- the first take is confirmed and shows only after its four tries, at any moment of the takes after it
    for _, apart in ipairs({ 0, 0.01 }) do
        for step = 0, 60 do
            local mails = Hats(4)
            for i, mail in ipairs(mails) do mail.days = 20 - i * apart end
            local ns, env = Load({ free = 40, mails = mails })
            TickRows(env, { 1, 2, 3, 4 })
            env.lateTakes[1] = { after = 9 + step * 0.05, says = true }
            ns.Start("selected")
            Run(ns, env)
            local scene = string.format("%s, shown after %.2f s", apart == 0 and "sent together" or "sent apart", 9 + step * 0.05)
            local text = Summaries(env)[1]
            if env.free == 39 then
                H.eq(text, "[FEM] Collected 1 item from 1 selected mail. 3 items were not tried" .. NOT_TRIED, scene)
                H.eq(#ns.GetSelection(), 0, scene .. ": they are not ticked any more")
                Run(ns, env, 20, true)
                TickRows(env, { 1, 2, 3 })
                ns.Start("selected")
                Run(ns, env)
            else
                H.eq(text, "[FEM] Collected 4 items from 4 selected mails.", scene)
            end
            H.eq(env.free, 36, scene .. ": all four hats came in the end")
        end
    end
end)

H.test("Collect selected: a mail given up and counted leaves while the next take is refused (FRV-1027)", function()
    for _, twins in ipairs({ true, false }) do
        for step = 0, 60 do
            local mails = Hats(3)
            if not twins then mails[2].items[1].itemID, mails[2].subject = 77, "Auction expired: Cap" end
            local ns, env = Load({ free = 40, mails = mails })
            TickRows(env, { 1, 2 })
            env.lateTakes[1] = { after = 9 + step * 0.05, says = true }
            for number = 5, 8 do env.refuse[number] = true end
            ns.Start("selected")
            Run(ns, env)
            local scene = string.format("%s, shown after %.2f s", twins and "twins" or "another mail", 9 + step * 0.05)
            local came = 40 - env.free
            local text = Summaries(env)[1]
            H.eq(text:match("^%[FEM%] Collected (%d) items? from %d selected mails?"), tostring(came), scene .. ": " .. text)
            H.eq((text:find("could not be taken", 1, true) or text:find("was not tried", 1, true)) ~= nil, came == 1, scene .. ": " .. text)
        end
    end
end)

H.test("Collect selected: a mail given up and counted leaves while its twin's take has no effect (FRV-1027)", function()
    for _, gold in ipairs({ false, true }) do
        for step = 0, 60 do
            local mails = Hats(3)
            for _, mail in ipairs(gold and mails or {}) do mail.items, mail.money = {}, 100 end
            mails[2].stuck = true
            local ns, env, seen = Load({ free = 40, mails = mails })
            TickRows(env, { 1, 2 })
            env.lateTakes[1] = { after = 9 + step * 0.25, says = true }
            ns.Start("selected")
            Run(ns, env)
            -- (shown while the first is still held: its twin is tried, else it is left alone)
            local tried = #seen.takes > 4
            H.same(Summaries(env), { "[FEM] Collected " .. (gold and "1s" or "1 item") .. " from 1 selected mail. "
                .. (gold and "The money of 1 selected mail" or "1 item") .. (tried and " could not be taken: taking had no effect."
                or " was not tried" .. NOT_TRIED) }, string.format("%s, shown after %.2f s", gold and "gold" or "hats", 9 + step * 0.25))
        end
    end
end)

-- Identical mails sent some seconds apart, some of them not ticked: the first take shows only after its four tries, at
-- any moment of what comes after it. No mail that is not ticked is touched, and the line names what came
local function LateTwins(case)
    for _, gap in ipairs(case.gaps) do
        for _, quiet in ipairs(case.quiet) do
            for step = 0, 24, 3 do
                local mails, ticked = {}, {}
                for _, row in ipairs(case.rows) do ticked[row] = true end
                for i = 1, case.mails do
                    local items = {}
                    for slot = 1, case.items do items[slot] = { itemID = 10044 + slot } end
                    mails[i] = Mail({ subject = "Auction expired: Leather Hat", items = items })
                    mails[i].days = 20 - (i - 1) * gap / 86400
                end
                -- (the faked mailbox takes the emptied ones out of its list)
                local own = { unpack(mails) }
                local ns, env, seen = Load({ free = 40, mails = mails })
                TickRows(env, case.rows)
                env.lateTakes[1] = { after = 9.5 + step * 0.25, says = case.says }
                for _, number in ipairs(case.refused) do env.refuse[number] = true end
                -- from this take on the others work without a word of the game
                local fire = env.FireEvent
                env.FireEvent = function(event, ...)
                    if event ~= "MAIL_SUCCESS" or #seen.takes < quiet then return fire(event, ...) end
                end
                ns.Start("selected")
                Run(ns, env)
                local line, listed = Summaries(env)[1], {}
                local scene = string.format("%d items, %s s apart, quiet from take %d, shown after %.2f s: %s", case.items, gap, quiet,
                    9.5 + step * 0.25, line)
                for _, mail in ipairs(env.mails) do listed[mail] = true end
                for i, mail in ipairs(own) do
                    for slot = 1, case.items do
                        H.eq(ticked[i] or listed[mail] and mail.items[slot] ~= nil, true, "mail " .. i .. " is not ticked, " .. scene)
                    end
                end
                if case.says then
                    H.eq(tonumber(line:match("Collected (%d+) item")), 40 - env.free, "what came, " .. scene)
                end
            end
        end
    end
end

H.test("Collect selected never takes an identical mail that is not ticked, whatever leaves late or without a word (FRV-1027)", function()
    for _, says in ipairs({ true, false }) do
        LateTwins({ mails = 3, items = 1, rows = { 1, 3 }, gaps = { 0, 0.9, 1, 60 }, quiet = { 5, 99 }, refused = {}, says = says })
        LateTwins({ mails = 4, items = 1, rows = { 1, 2, 4 }, gaps = { 0, 0.9, 1, 60 }, quiet = { 5, 6 }, refused = { 5 }, says = says })
        LateTwins({ mails = 3, items = 2, rows = { 1, 3 }, gaps = { 0, 60 }, quiet = { 5, 6 }, refused = {}, says = says })
        LateTwins({ mails = 4, items = 2, rows = { 1, 2, 4 }, gaps = { 0, 60 }, quiet = { 6, 7 }, refused = { 6 }, says = says })
    end
end)

H.test("Collect selected: the next click takes no identical mail that is not ticked when a take given up shows late (FRV-1027)", function()
    -- the run ends by itself, or is stopped while the take is open; the next click comes at once or 10 s later
    for _, case in ipairs({ { 0 }, { 10 }, { 0, stop = 4 }, { 10, stop = 4 } }) do
        for _, gap in ipairs({ 0, 5 }) do
            for step = 0, 40, 4 do
                local mails = Hats(4)
                for i, mail in ipairs(mails) do mail.days = 20 - (i - 1) * gap / 86400 end
                local own, other = { unpack(mails) }, Mail({ subject = "Other", stuck = true, items = { [1] = { itemID = 77 } } })
                mails[5] = other
                local ns, env = Load({ free = 40, mails = mails })
                TickRows(env, { 1, 2, 4, 5 })
                env.lateTakes[1] = { after = (case.stop or 8.8) + 0.2 + step * 0.2, says = true }
                ns.Start("selected")
                Run(ns, env, case.stop)
                if case.stop then ns.Stop() end
                local scene = string.format("%s, next click after %d s, %d s apart, step %d", case.stop and "stopped" or "ended", case[1], gap, step)
                for _, entry in ipairs(ns.GetSelection()) do H.eq(entry.subject, "Other", scene .. ": only the other mail stays ticked") end
                H.eq(#ns.GetSelection(), case.stop and 1 or 0, scene .. ": ticks left")
                Run(ns, env, case[1], true)
                ns.Start("selected")
                Run(ns, env)
                Run(ns, env, 30, true)
                H.eq(own[3].items[1] ~= nil, true, scene .. ": the one not ticked keeps its item")
                H.eq(40 - env.free <= 3, true, scene .. ": no more came than was ticked")
            end
        end
    end
end)

-- A click on the box of each of these mails that the inbox still lists
local function TickMails(env, wanted)
    for _, mail in ipairs(wanted) do
        for row, listed in ipairs(env.mails) do
            if listed == mail then TickRows(env, { row }) end
        end
    end
end

H.test("Collect selected: the same mails ticked again before a late take shows, no mail that is not ticked is taken (FRV-1048)", function()
    local refusals, collected = 0, 0
    -- "others": two more identical mails of another subject below, one of them ticked
    for _, others in ipairs({ false, true }) do
        for _, gap in ipairs({ 0, 5 }) do
            for _, wait in ipairs({ 0, 0.5, 2 }) do
                for step = 0, 40, 2 do
                    local mails = Hats(4)
                    for i, mail in ipairs(mails) do mail.days = 20 - (i - 1) * gap / 86400 end
                    if others then
                        for i = 5, 6 do mails[i] = Mail({ subject = "Auction expired: Cap", days = 20, items = { [1] = { itemID = 77 } } }) end
                    end
                    local own = { unpack(mails) }
                    local ticked = { own[1], own[2], own[4], own[5] }
                    local ns, env = Load({ free = 40, mails = mails })
                    TickMails(env, ticked)
                    env.lateTakes[1] = { after = 9 + step * 0.2, says = step % 4 == 0 }
                    ns.Start("selected")
                    Run(ns, env)
                    -- ticked again at once, the click comes a moment later
                    TickMails(env, ticked)
                    Run(ns, env, wait, true)
                    ns.Start("selected")
                    if not ns.IsRunning() then refusals = refusals + 1 end
                    Run(ns, env)
                    Run(ns, env, 20, true)
                    local scene = string.format("%s, %d s apart, click after %.1f s, step %d", others and "with others" or "alone", gap, wait, step)
                    H.eq(own[3].items[1] ~= nil, true, scene .. ": the one not ticked keeps its item")
                    H.eq(not others or own[6].items[1] ~= nil, true, scene .. ": so does the one of the others")
                    -- the inbox has caught up: what is ticked now is collected as ever
                    ns.ClearSelection()
                    TickMails(env, ticked)
                    ns.Start("selected")
                    Run(ns, env)
                    for i, mail in ipairs(own) do
                        H.eq(mail.items[1] ~= nil, i == 3 or i == 6, scene .. ": mail " .. i .. " in the end")
                    end
                    collected = collected + 1
                end
            end
        end
    end
    H.eq(refusals > 0 and refusals < collected, true, "some clicks came too early, not all: " .. refusals .. " of " .. collected)
end)

H.test("Collect selected waits for a late take only while it could take a wrong mail, and a minute at most (FRV-1048)", function()
    local function GivenUp(rows)
        local mails = Hats(3)
        mails[1].stuck = true
        local ns, env, seen = Load({ free = 40, mails = mails })
        TickRows(env, rows)
        ns.Start("selected")
        Run(ns, env)
        env.printed = {}
        TickRows(env, rows)
        ns.Start("selected")
        return ns, env, seen
    end
    -- every identical mail is ticked: there is none to take by mistake
    local ns = GivenUp({ 1, 2, 3 })
    H.eq(ns.IsRunning(), true, "all ticked: it starts")
    local env, seen
    ns, env, seen = GivenUp({ 1, 2 })
    H.eq(ns.IsRunning(), false, "one is not ticked: it waits")
    local seconds = tonumber(table.concat(env.printed):match("at the latest in (%d+) s"))
    H.eq(seconds ~= nil and seconds > 30 and seconds <= 60, true, "the line names the wait: " .. Plain(table.concat(env.printed)))
    H.eq(ns.SelectedCount(), 2, "the ticks stay")
    Run(ns, env, seconds, true)
    seen.takes = {}
    ns.Start("selected")
    H.eq(ns.IsRunning(), true, "after that it starts")
    Run(ns, env)
    H.eq(seen.takes[1].mail == env.mails[1], true, "and tries the mail again")
end)

H.test("Collect selected: the only mail shown is taken while the server holds more, the next list brings a lookalike (FRV-1048)", function()
    for _, says in ipairs({ true, false }) do
        for _, stop in ipairs({ false, 0.15, 0.2, 0.3, 0.45 }) do
            local mails, queue = Hats(1), Hats(2)
            mails[1].days, queue[1].days, queue[2].days = 20, 20 - 60 / 86400, 20 - 120 / 86400
            local ns, env = Load({ free = 40, mails = mails, serverQueue = queue })
            if not says then
                local fire = env.FireEvent
                env.FireEvent = function(event, ...)
                    if event ~= "MAIL_SUCCESS" then return fire(event, ...) end
                end
            end
            TickRows(env, { 1 })
            ns.Start("selected")
            Run(ns, env, stop or 30)
            if stop then ns.Stop() end
            local scene = (says and "" or "without a word, ") .. (stop and "stopped after " .. stop .. " s" or "ended")
            H.eq(env.free, 39, scene .. ": the mail was taken")
            env.DeliverList()
            H.eq(#ns.GetSelection(), 0, scene .. ": no mail of the next list is ticked")
            ns.Start("selected")
            Run(ns, env)
            H.eq(env.free, 39, scene .. ": nor taken")
            -- one the player ticks now is collected
            env.printed = {}
            TickRows(env, { 1 })
            ns.Start("selected")
            Run(ns, env)
            H.eq(env.free, 38, scene .. ": the one ticked then is: " .. Plain(table.concat(env.printed)))
        end
    end
end)

H.test("Collect selected: a new list brings a lookalike while an earlier run's take may still show (FRV-1048)", function()
    for _, top in ipairs({ false, true }) do
        for _, after in ipairs({ 11, 11.5, 12, 14, 40 }) do
            for frames = 1, 30, 2 do
                local mails, queue = Hats(3), Hats(1)
                for i, mail in ipairs(mails) do mail.days = 20 - i / 86400 end
                queue[1].days = 20 - (top and 90 or 94) / 86400
                local own, new = { unpack(mails) }, queue[1]
                local ns, env = Load({ free = 40, mails = mails, serverQueue = queue })
                TickMails(env, own)
                env.lateTakes[1] = { after = after }
                ns.Start("selected")
                Run(ns, env)
                TickMails(env, own)
                ns.Start("selected")
                Run(ns, env, frames * 0.05)
                local scene = string.format("%s, shown after %.1f s, list after %d frames", top and "above" or "below", after, frames)
                NextList(env, top)
                Run(ns, env)
                H.eq(ns.IsRunning(), false, scene .. ": it ends")
                H.eq(new.items[1] ~= nil, true, scene .. ": the new mail is not taken")
                -- nor by the next click
                Run(ns, env, 0.2, true)
                ns.Start("selected")
                Run(ns, env)
                H.eq(new.items[1] ~= nil, true, scene .. ": nor by the next click")
            end
        end
    end
end)

H.test("Collect selected stopped while a confirmed take is still listed: a tick below it stays on its mail (FRV-1048)", function()
    -- a mail that looks like the ticked one is above the one that was taken, all sent in the same moment
    local mails = { Hats(1)[1], Mail({ subject = "Taken", items = { [1] = { itemID = 77 } } }), Hats(1)[1] }
    local own = { unpack(mails) }
    local ns, env = Load({ free = 40, mails = mails })
    TickRows(env, { 2, 3 })
    env.lateTakes[1] = { after = 3, says = true }
    ns.Start("selected")
    Run(ns, env, 0.5)
    ns.Stop()
    H.eq(#env.mails, 3, "all are still listed")
    ns.RefreshSelection()
    ns.RefreshSelection()
    H.eq(env.ForeverEnhancedMailboxSelect1:GetChecked(), false, "the mail that looks like it is not ticked")
    H.eq(env.ForeverEnhancedMailboxSelect3:GetChecked(), true, "the ticked one is")
    Run(ns, env, 5, true)
    ns.Start("selected")
    Run(ns, env)
    H.eq(own[1].items[1] ~= nil, true, "nor taken by the next click")
end)

H.test("identical mails that were never tried are named with a reason of their own (FRV-1048)", function()
    for _, gold in ipairs({ false, true }) do
        local mails = Hats(4)
        for _, mail in ipairs(gold and mails or {}) do mail.items, mail.money = {}, 100 end
        mails[1].stuck = true
        local ns, env, seen = Load({ free = 40, mails = mails })
        TickRows(env, { 1, 2, 3 })
        ns.Start("selected")
        Run(ns, env)
        for _, take in ipairs(seen.takes) do H.eq(take.index, 1, "only the first was tried") end
        H.same(Summaries(env), { "[FEM] Nothing collected. " .. (gold
            and "The money of 1 selected mail could not be taken: taking had no effect. The money of 2 selected mails was not tried"
            or "1 item could not be taken: taking had no effect. 2 items were not tried")
            .. NOT_TRIED }, "chat")
        env.printed = {}
        Slash(env, "debug")
        H.eq(#Printed(env, "taking it had no effect"), 1, "/fem debug: the one that was tried")
        H.eq(#Printed(env, "not tried: an earlier take from the same or an identical mail did not show in time"), 2, "/fem debug: the others")
    end
end)

H.test("a late take shows while another collection runs: no tick moves to a mail that has none (FRV-1048)", function()
    local during = 0
    for _, mode in ipairs({ "gold", "items" }) do
        for step = 0, 24 do
            -- (the other collection is busy with a mail that has no effect, "Parcel" is nothing for Collect gold)
            local mails = Hats(4)
            mails[5] = Mail({ subject = "Stuck", stuck = true, money = mode == "gold" and 100 or 0,
                items = mode == "items" and { [1] = { itemID = 77 } } or nil })
            local own = { unpack(mails) }
            local ns, env = Load({ free = 40, mails = mails, settings = { autoItems = false, autoGold = false,
                kinds = mode == "items" and { expired = false } or nil } })
            TickMails(env, { own[1], own[2] })
            env.lateTakes[1] = { after = 9 + step * 0.5 }
            ns.Start("selected")
            Run(ns, env)
            TickMails(env, { own[1], own[2] })
            ns.Start(mode)
            local before = #env.mails
            Run(ns, env)
            if #env.mails < before then during = during + 1 end
            -- the minute is over: nothing holds the click back any more
            Run(ns, env, 70, true)
            ns.Start("selected")
            Run(ns, env)
            local scene = string.format("%s, shown after %.1f s", mode, 9 + step * 0.5)
            H.eq(own[3].items[1] ~= nil and own[4].items[1] ~= nil, true, scene .. ": the ones not ticked keep their item")
            -- what is ticked now is collected
            ns.ClearSelection()
            TickMails(env, { own[4] })
            ns.Start("selected")
            Run(ns, env)
            H.eq(own[4].items[1], nil, scene .. ": the one ticked then is taken")
        end
    end
    H.eq(during > 10, true, "it showed during the other collection: " .. during)
end)

H.test("Collect selected stopped during another try of the same mail: once it left, the next click waits for nothing (FRV-1048)", function()
    local stopped = 0
    for frames = 20, 120 do
        local mails = Hats(3)
        local own = { unpack(mails) }
        local ns, env, seen = Load({ free = 40, mails = mails })
        TickRows(env, { 1 })
        env.lateTakes[1] = { after = 7 }
        ns.Start("selected")
        Run(ns, env, frames * 0.05)
        if #seen.takes > 1 and #env.mails == 3 then
            stopped = stopped + 1
            local scene = string.format("stopped after %.1f s, %d tries", frames * 0.05, #seen.takes)
            ns.Stop()
            Run(ns, env, 8, true)
            ns.RefreshSelection()
            H.eq(#env.mails, 2, scene .. ": it left")
            TickMails(env, { own[2] })
            ns.Start("selected")
            H.eq(ns.IsRunning(), true, scene .. ": the click is not refused")
            Run(ns, env)
            H.eq(own[2].items[1] == nil and own[3].items[1] ~= nil, true, scene .. ": only the ticked one came")
        end
    end
    H.eq(stopped > 5, true, "stopped during another try: " .. stopped)
end)

H.test("Collect items stopped during another try of the same mail: once it left, Collect selected waits for nothing (FRV-1048)", function()
    local stopped = 0
    for frames = 20, 120 do
        local mails = Hats(3)
        local own = { unpack(mails) }
        local ns, env, seen = Load({ free = 40, mails = mails, settings = { autoItems = false, autoGold = false } })
        env.lateTakes[1] = { after = 7 }
        env.refuse[2], env.refuse[3] = true, true
        ns.Start("items")
        Run(ns, env, frames * 0.05)
        if #seen.takes == 4 and #env.mails == 3 then
            stopped = stopped + 1
            local scene = string.format("stopped after %.2f s", frames * 0.05)
            ns.Stop()
            Run(ns, env, 8, true)
            ns.RefreshSelection()
            H.eq(#env.mails, 2, scene .. ": it left")
            TickMails(env, { own[2] })
            ns.Start("selected")
            H.eq(ns.IsRunning(), true, scene .. ": the click is not refused")
            Run(ns, env)
            H.eq(own[2].items[1] == nil and own[3].items[1] ~= nil, true, scene .. ": only the ticked one came")
        end
    end
    H.eq(stopped > 0, true, "stopped during another try: " .. stopped)
end)

H.test("Collect items: a retry that empties the mail above keeps the open take of an identical one (FRV-1048)", function()

    for _, tick in ipairs({ "early", "late" }) do
        local mails = Hats(4)
        local own = { unpack(mails) }
        local ns, env, seen = Load({ free = 40, mails = mails, settings = { autoItems = false, autoGold = false } })
        env.lateTakes[2] = { after = 25 }
        for number = 1, 60 do env.refuse[number] = number ~= 2 and number ~= 5 end
        ns.Start("items")
        Run(ns, env, 24)
        if ns.IsRunning() then ns.Stop() end
        H.eq(#env.mails, 3, tick .. ": the first one came, the second is still listed")
        TickMails(env, { own[3] })
        if tick == "early" then
            ns.Start("selected")
            H.eq(ns.IsRunning(), false, "clicked before it left: it waits")
        end
        Run(ns, env, 15, true)
        env.refuse = {}
        ns.Start("selected")
        Run(ns, env)
        H.eq(own[4].items[1] ~= nil, true, tick .. ": the one never ticked keeps its item")
    end
end)

H.test("an identical mail the server refused before another's take was given up is named as refused (FRV-1048)", function()
    local mails = Hats(3)
    mails[2].stuck = true
    local ns, env = Load({ free = 40, mails = mails })
    TickRows(env, { 1, 2, 3 })
    env.refuse[1] = true
    ns.Start("selected")
    Run(ns, env)
    local text = Summaries(env)[1]
    H.eq(text:find("1 item could not be taken: the server refused", 1, true) ~= nil, true, text)
    H.eq(text:find("1 item was not tried", 1, true) ~= nil, true, text)
end)

H.test("Collect selected stopped right after a take: the next click takes no identical mail that is not ticked (FRV-1027)", function()
    for _, gold in ipairs({ false, true }) do
        for _, late in ipairs({ { after = 0.5, says = true }, { after = 3, says = true }, { after = 3 } }) do
            for _, wait in ipairs({ 0, 5 }) do
                for frames = 2, 40, 3 do
                    local mails = Hats(4)
                    if gold then
                        for i = 1, 4 do mails[i] = Mail({ subject = "Auction successful: Leather Hat", money = 100 }) end
                    end
                    for _, mail in ipairs(mails) do mail.days = 20 end
                    local own, money = { unpack(mails) }, 0
                    local ns, env = Load({ free = 40, mails = mails })
                    TickRows(env, { 1, 2, 4 })
                    for number = 1, 9 do env.lateTakes[number] = late end
                    ns.Start("selected")
                    Run(ns, env, frames * 0.05)
                    ns.Stop()
                    Run(ns, env, wait, true)
                    ns.Start("selected")
                    Run(ns, env)
                    Run(ns, env, 30, true)
                    for _, mail in ipairs(env.mails) do money = money + (mail.money or 0) end
                    local scene = string.format("%s, shown after %.1f s, stopped after %.2f s, next click after %d s", gold and "gold"
                        or "hats", late.after, frames * 0.05, wait)
                    H.eq(gold and own[3].money or own[3].items[1] and 100, 100, scene .. ": the one not ticked stays full")
                    H.eq(gold and money >= 100 or 40 - env.free <= 3, true, scene .. ": no more came than was ticked")
                end
            end
        end
    end
end)

H.test("the last take before the bag limit shows late: waited for and counted, or named as unanswered (FRV-1027)", function()
    for _, case in ipairs({ { after = 2.5 }, { after = 3, says = true }, { after = 6 }, { after = 40, says = true }, { after = 40 } }) do
        for _, name in ipairs({ "items", "all", "selected" }) do
            local mails = {}
            for i = 1, 5 do mails[i] = Mail({ subject = "S" .. i, items = { [1] = { itemID = 100 + i } } }) end
            local ns, env, seen = Load({ settings = { autoItems = false, autoGold = false, keepFree = 5 }, free = 8, mails = mails })
            if name == "selected" then TickRows(env, { 1, 2, 3, 4, 5 }) end
            env.lateTakes[3] = case
            local start = env.clock
            ns.Start(name)
            Run(ns, env)
            local scene = string.format("%s, %d s%s", name, case.after, case.says and " after MAIL_SUCCESS" or "")
            H.eq(env.free, 5, scene .. ": three items came")
            H.eq(#seen.takes, 3, scene .. ": no other take at the limit")
            H.eq(env.clock - start < 12, true, scene .. ": it ends within some seconds")
            local known = case.after < 10 or case.says
            local word, tail = name == "selected" and "selected mails" or "mails", ""
            if not known then
                tail = (name == "selected" and " 1 item could not be taken: taking had no effect." or "")
                    .. " The server had not answered for the last mail yet."
            end
            local came = known and 3 or 2
            -- (Collect selected names the one without effect on its own)
            local left = tail:find("no effect") and 2 or 5 - came
            H.same(Summaries(env), { string.format("[FEM] Collected %d items from %d %s, stopped with 5 bag slots free: %d items in "
                .. "%d %s are left, none of them fits into a stack you carry.%s", came, came, word, left, left, word, tail) }, scene)
        end
    end
end)

H.test("Collect selected: a new list long after the one shown keeps the ticks, or the line says what it lost", function()
    for count = 2, 3 do
        local mails = Sales(count)
        for i, mail in ipairs(mails) do mail.money, mail.days = i * 100, 28 - i / 10 end
        local ns, env, seen = Load({ mails = mails, serverQueue = Sales(1) })
        TickRows(env, { 1, 2 })
        ns.Start("selected")
        Run(ns, env, 0.2)
        H.eq(#seen.takes, 1, "the first take is open or answered")
        for _, mail in ipairs(env.mails) do mail.days = mail.days - 720 / 86400 end
        env.DeliverList()
        Run(ns, env)
        -- (one mail alone does not show that the days left stepped by so much)
        H.same(Summaries(env), { count == 3 and "[FEM] Collected 3s from 2 selected mails."
            or "[FEM] Collected 1s from 1 of 2 selected mails, stopped: a new inbox list came in which not every selected mail "
            .. "could be told for sure." }, count .. " mails")
    end
end)

H.test("a mail taken by hand in the moment a new list comes: the open take still counts once", function()
    for _, top in ipairs({ false, true }) do
        local mails = Hats(5)
        mails[4].subject = "By hand"
        local ns, env = Load({ free = 60, mails = mails, serverQueue = Hats(3) })
        ns.Start("items")
        Run(ns, env, 0.45)
        H.eq(env.pending ~= nil, true, "a take is open")
        table.remove(env.mails, #env.mails - 1)
        NextList(env, top)
        Run(ns, env)
        H.same(Summaries(env), { "[FEM] Collected 7 items from 7 mails in 2 inbox lists." }, top and "above" or "below")
    end
end)

H.test("a new list with nothing the run takes is not counted", function()
    local ns, env = Load({ free = 60, mails = Hats(3), serverQueue = Sales(2) })
    RunWithList(ns, env, "items", 5, false)
    H.same(Summaries(env), { "[FEM] Collected 3 items from 3 mails." }, "chat")
end)

H.test("stopped while the last take is confirmed but still listed: counted once, also when another row leaves (FRV-955)",
    function()
    for _, stays in ipairs({ 0, 1, 30 }) do
        local mails = {}
        for i, name in ipairs({ "A", "B", "C" }) do mails[i] = Mail({ subject = name, items = { [1] = { itemID = 100 + i } } }) end
        local ns, env = Load({ mails = mails })
        env.rowStays = stays
        env.lateTakes[2] = { after = 20, says = true }
        ns.Start("items")
        Run(ns, env, 1.6)
        local scene = "the row of A stays " .. stays .. " s"
        H.eq(#env.mails, stays == 30 and 3 or 2, scene .. ": B is still listed")
        Slash(env, "stop")
        H.same(Summaries(env), { "[FEM] Collected 2 items from 2 of 3 mails, stopped: you stopped it, 1 item in 1 mail is "
            .. "left." }, scene)
        env.printed = {}
        Slash(env, "debug")
        H.eq(#Printed(env, "the run ended first"), 1, scene .. ": /fem debug names one mail as left")
    end
end)

-- The inbox of the tests below: twins all sent in the same moment
local function Twins(count, mode)
    local mails = Hats(count)
    for _, mail in ipairs(mails) do
        mail.days = 20
        if mode ~= "items" then mail.money = 100 end
        if mode == "gold" then mail.items = {} end
    end
    return mails
end

-- Whether a mail still holds all it came with
local function Full(mail, mode)
    return (mode == "items" or mail.money == 100) and (mode == "gold" or mail.items[1] ~= nil)
end

H.test("another collection stopped: Collect selected takes no identical mail that was never ticked (FRV-1060)", function()
    local some = 0
    for _, mode in ipairs({ "gold", "items", "all" }) do
        for ticked = 1, 4 do
            for frames = 1, 40, 2 do
                local mails = Twins(4, mode)
                local own = { unpack(mails) }
                local ns, env = Load({ free = 40, mails = mails, settings = { autoItems = false, autoGold = false } })
                TickMails(env, { own[ticked] })
                ns.Start(mode)
                Run(ns, env, frames * 0.05)
                if ns.IsRunning() then ns.Stop() end
                Run(ns, env, 1, true)
                ns.RefreshSelection()
                local left = {}
                for i, mail in ipairs(own) do
                    if i ~= ticked and Full(mail, mode) then left[#left + 1] = mail end
                end
                if #left > 0 and not Full(own[ticked], mode) then some = some + 1 end
                ns.Start("selected")
                Run(ns, env)
                for _, mail in ipairs(left) do
                    H.eq(Full(mail, mode), true, string.format("%s, %d ticked, stopped after %.2f s: one never ticked", mode, ticked,
                        frames * 0.05))
                end
            end
        end
    end
    H.eq(some > 10, true, "the ticked one was gone and others were left: " .. some)
end)

H.test("another collection ended: the ticks of mails unlike those it took stay on their own mails (FRV-1060)", function()
    for _, mode in ipairs({ "gold", "items", "all" }) do
        for ticked = 1, 3 do
            for frames = 5, 65, 6 do
                -- (the mails below are of a type that is switched off)
                local mails = {}
                for i = 1, 4 do mails[i] = Mail({ subject = "Parcel " .. i, money = 100, items = { [1] = { itemID = 77 } }, days = 21 }) end
                for _, mail in ipairs(Twins(3, "items")) do mails[#mails + 1] = mail end
                local own = { unpack(mails) }
                local ns, env = Load({ free = 40, mails = mails, settings = { autoItems = false, autoGold = false,
                    kinds = { expired = false } } })
                TickMails(env, { own[4 + ticked] })
                ns.Start(mode)
                Run(ns, env, frames * 0.05)
                if ns.IsRunning() then ns.Stop() end
                -- a take the stop met before its answer still may move the list: that costs the tick, never a wrong mail
                local open = env.pending ~= nil
                Run(ns, env, 1, true)
                ns.Start("selected")
                Run(ns, env)
                local scene = string.format("%s, twin %d, stopped after %.2f s", mode, ticked, frames * 0.05)
                for i = 1, 3 do
                    if i ~= ticked then H.eq(own[4 + i].items[1] ~= nil, true, scene .. ": twin " .. i .. " keeps its item") end
                end
                H.eq(open or own[4 + ticked].items[1] == nil, true, scene .. ": the ticked one is taken")
            end
        end
    end
end)

H.test("a new list during another collection: a tick stays on its mail or goes, never to a twin (FRV-1060)", function()
    for _, top in ipairs({ false, true }) do
        for ticked = 1, 2 do
            for frames = 1, 30, 3 do
                local mails = Sales(3)
                for _, mail in ipairs(Twins(2, "items")) do mails[#mails + 1] = mail end
                local own = { unpack(mails) }
                local queue = { Mail({ subject = "Auction expired: Leather Hat", items = { [1] = { itemID = 10044 } } }) }
                queue[1].days = 20 + 30 / 86400
                local ns, env = Load({ free = 40, mails = mails, serverQueue = queue, settings = { autoItems = false, autoGold = false } })
                local new = queue[1]
                TickMails(env, { own[3 + ticked] })
                RunWithList(ns, env, "gold", frames, top)
                Run(ns, env, 1, true)
                ns.Start("selected")
                Run(ns, env)
                local scene = string.format("%s, twin %d, list after %d frames", top and "above" or "below", ticked, frames)
                H.eq(own[6 - ticked].items[1] ~= nil and new.items[1] ~= nil, true, scene .. ": no other mail is taken")
            end
        end
    end
end)

--------------------------------------------------------------------------------
-- Empty letters from the game (FRV-1259)
--------------------------------------------------------------------------------

-- A letter the game sent that holds nothing
local function Letter(fields)
    fields = fields or {}
    fields.sender = fields.sender or "Greatfather Winter"
    fields.subject = fields.subject or "Thank you!"
    fields.text = true
    if fields.fromGame == nil then fields.fromGame = true end
    return Mail(fields)
end

-- The settings of these tests: no automatic collection, the letters on
local function LettersOn(fields)
    local settings = { keepFree = 0, autoItems = false, autoGold = false, deleteLetters = true }
    for key, value in pairs(fields or {}) do settings[key] = value end
    return settings
end

-- The senders and subjects of the deleted mails
local function Deleted(seen)
    local texts = {}
    for i, entry in ipairs(seen.deletes) do
        texts[i] = entry.mail and (entry.mail.sender .. ": " .. entry.mail.subject) or "nothing"
    end
    return texts
end

local function LetterLines(env)
    local found = {}
    for _, line in ipairs(env.printed) do
        local plain = Plain(line)
        if plain:find("empty letter", 1, true) then found[#found + 1] = plain end
    end
    return found
end

H.test("Greatfather Winter's letter goes by itself when the mailbox opens, with one chat line", function()
    local ns, env, seen = Load({ settings = LettersOn(), mails = { Letter() } })
    OpenMailbox(env)
    Run(ns, env, 0.9, true)
    H.eq(#seen.deletes, 0, "not before it looked empty for a second")
    Run(ns, env, 5, true)
    H.same(Deleted(seen), { "Greatfather Winter: Thank you!" }, "deleted once")
    H.eq(#env.mails, 0, "gone")
    H.same(env.printed and LetterLines(env), { "[FEM] Deleted 1 empty letter (Greatfather Winter)." }, "one line")
    H.eq(#env.printed, 1, "and no other")
    H.eq(ns.engine.scripts.OnUpdate, nil, "nothing ticks any more")
end)

H.test("switched off, which is the default, also after an update, nothing is ever deleted", function()
    for name, settings in pairs({ default = {}, update = { autoItems = true, autoGold = true, keepFree = 5 },
        broken = { deleteLetters = "yes" }, off = LettersOn({ deleteLetters = false }),
        addon = LettersOn({ enabled = false }) }) do
        local ns, env, seen = Load({ settings = settings, mails = { Letter(), Letter({ money = 100 }) } })
        H.eq(ns.GetDB().deleteLetters, name == "addon", name .. ": the setting")
        OpenMailbox(env)
        Run(ns, env, 40, true)
        ns.Start("all")
        Run(ns, env, 20, true)
        H.eq(#seen.deletes, 0, name)
        H.eq(#seen.violations, 0, name .. ": no forbidden call")
    end
end)

H.test("what is no empty letter from the game stays", function()
    local cases = {
        { "a player's read letter", { sender = "Bob Builder", fromGame = false } },
        { "a mail that can be reported", { sender = "Bob Builder", reportable = true } },
        { "your own character's", { sender = "Shapri Estess" } },
        { "the character you are on", { sender = "Elfiehu Ntress" } },
        { "your own by the first name", { sender = "Shapri" } },
        { "a returned mail", { returned = true } },
        { "a GM's", { gm = true } },
        { "a COD mail", { cod = 100 } },
        { "gold left", { money = 1 } },
        { "an item left", { items = { [1] = { itemID = 2589 } } } },
        { "a pending sale", { sender = "Auction House", subject = "Sale Pending: Linen Cloth",
            invoice = "seller_temp_invoice" } },
        { "a pending sale whose invoice has not come", { sender = "Auction House", subject = "Sale Pending: Linen Cloth" } },
        { "a pending sale by its invoice alone", { invoice = "something new" } },
        { "an expired auction whose item did not fit", { sender = "Auction House", subject = "Auction expired: Linen Cloth",
            items = { [1] = { itemID = 2589 } } } },
        { "an expired auction, emptied", { sender = "Auction House", subject = "Auction expired: Linen Cloth" } },
        { "a mail that can only be returned", { noDelete = true } },
        { "a sender the game has not loaded", { sender = "Unknown" } }
    }
    for _, field in ipairs({ "sender", "subject", "money", "cod", "days", "items", "returned", "canReply", "isGM" }) do
        cases[#cases + 1] = { "a hidden " .. field, { hide = { [field] = true } } }
    end
    for _, case in ipairs(cases) do
        local ns, env, seen = Load({ settings = LettersOn(), mails = { Letter(case[2]) } })
        env.ForeverEnhancedMailboxDB.characters["7000|shapri estess"] = { name = "Shapri Estess", realm = "7000",
            faction = "Horde" }
        OpenMailbox(env)
        Run(ns, env, 10, true)
        H.eq(#seen.deletes, 0, case[1])
        H.eq(#env.mails, 1, case[1] .. " is still there")
        H.eq(#env.printed, 0, case[1] .. ": nothing printed")
    end
end)

H.test("a hidden invoice, and your own name that cannot be read, delete nothing", function()
    local ns, env, seen = Load({ settings = LettersOn(), mails = { Letter() } })
    local invoice = env.GetInboxInvoiceInfo
    env.GetInboxInvoiceInfo = function() return SECRET end
    OpenMailbox(env)
    Run(ns, env, 5, true)
    H.eq(#seen.deletes, 0, "a hidden invoice")
    env.GetInboxInvoiceInfo = invoice
    env.UnitNameUnmodified = function() return SECRET end
    env.FireEvent("MAIL_INBOX_UPDATE")
    Run(ns, env, 5, true)
    H.eq(#seen.deletes, 0, "without the names of your characters")
    env.UnitNameUnmodified = function() return "Elfiehu", "Ntress" end
    env.FireEvent("MAIL_INBOX_UPDATE")
    Run(ns, env, 5, true)
    H.eq(#seen.deletes, 1, "both known")
end)

H.test("a letter whose item was just taken goes after the collection, at its pace, one call at a time", function()
    local ns, env, seen = Load({ settings = LettersOn({ autoItems = true, autoGold = true }), mails = {
        Letter({ sender = "Thrall", items = { [1] = { itemID = 2589 } } }),
        Letter(), Letter({ subject = "Again" }),
        Mail({ sender = "Bob Builder", subject = "Hi", text = true })
    } })
    OpenMailbox(env)
    Run(ns, env, 20, true)
    H.eq(#seen.takes, 1, "the item first")
    H.same(Deleted(seen), { "Thrall: Thank you!", "Greatfather Winter: Thank you!", "Greatfather Winter: Again" }, "then the letters")
    H.eq(seen.deletes[1].at > env.clock - 20 + 1, true, "after the collection")
    for i = 2, 3 do
        H.eq(seen.deletes[i].at - seen.deletes[i - 1].at >= 0.299, true, "0.3 s apart")
    end
    H.eq(#seen.violations, 0, "never while a command is pending")
    H.eq(#env.mails, 1, "Bob's stays")
    H.same(LetterLines(env), { "[FEM] Deleted 3 empty letters (Thrall, Greatfather Winter)." }, "one line")
    H.eq(#Summaries(env), 1, "beside the collection's")
end)

H.test("gold that is collected by itself goes first; a collection in between does not lose the count", function()
    local ns, env, seen = Load({ settings = LettersOn({ autoGold = true }), mails = { Letter(),
        Letter({ subject = "B" }), Mail({ subject = "Gold", money = 100 }) } })
    OpenMailbox(env)
    Run(ns, env, 0.95, true)
    H.eq(#seen.takes + #seen.deletes, 0, "nothing yet")
    Run(ns, env, 10, true)
    H.eq(seen.takes[1].index, 3, "the gold while both letters were still there")
    H.eq(#seen.deletes, 2, "both letters")
    -- a run the player starts between two letters
    ns, env, seen = Load({ settings = LettersOn(), mails = { Letter(), Letter({ subject = "B" }),
        Mail({ subject = "Gold", money = 100 }) } })
    OpenMailbox(env)
    while #seen.deletes == 0 do Run(ns, env, 0.05, true) end
    Run(ns, env, 0.15, true)
    ns.Start("gold")
    H.eq(ns.IsRunning(), true, "it starts")
    Run(ns, env, 10, true)
    H.eq(#seen.deletes, 2, "the other letter after it")
    H.same(LetterLines(env), { "[FEM] Deleted 2 empty letters (Greatfather Winter)." }, "both in the line")
end)

H.test("while a mail is open nothing is deleted; the letter goes after it is closed", function()
    local ns, env, seen = Load({ settings = LettersOn(), mails = { Letter({ subject = "A" }), Letter({ subject = "B" }) } })
    env.OpenMailFrame = env.CreateFrame(nil, "OpenMailFrame")
    env.OpenMailFrame:Show()
    env.InboxFrame.openMailID = 8
    OpenMailbox(env)
    Run(ns, env, 10, true)
    H.eq(#seen.deletes, 0, "one is read: none goes, the indexes stay")
    -- (Blizzard leaves the index as it was when the list got shorter than it)
    env.OpenMailFrame:Hide()
    Run(ns, env, 5, true)
    H.eq(#seen.deletes, 2, "closed, the old index does not hold them")
    -- opened between two letters
    ns, env, seen = Load({ settings = LettersOn(), mails = { Letter({ subject = "A" }), Letter({ subject = "B" }) } })
    env.OpenMailFrame = env.CreateFrame(nil, "OpenMailFrame")
    env.OpenMailFrame:Hide()
    OpenMailbox(env)
    while #seen.deletes == 0 do Run(ns, env, 0.05, true) end
    env.OpenMailFrame:Show()
    Run(ns, env, 5, true)
    H.eq(#seen.deletes, 1, "the second waits")
    H.eq(ns.IsClearing(), false, "no stop sign while it waits")
    H.eq(#LetterLines(env), 1, "what went is told")
    env.OpenMailFrame:Hide()
    Run(ns, env, 5, true)
    H.eq(#seen.deletes, 2, "then goes")
end)

H.test("a header that names its item late is no empty letter", function()
    local ns, env, seen = Load({ settings = LettersOn(), mails = { Letter() } })
    OpenMailbox(env)
    Run(ns, env, 0.8, true)
    env.mails[1].items[1] = { itemID = 2589 }
    Run(ns, env, 10, true)
    H.eq(#seen.deletes, 0, "the item is there")
end)

H.test("the inbox changing between the look and the call deletes nothing wrong", function()
    -- each time the mail at the index is read a second time within one step, another one stands there
    local changes = {
        gold = function(env) env.mails[1].money = 500 end,
        item = function(env) env.mails[1].items[1] = { itemID = 2589 } end,
        moved = function(env) table.insert(env.mails, 1, Mail({ sender = "Bob Builder", subject = "Hi", text = true })) end,
        other = function(env) env.mails[1] = Letter({ subject = "Another" }) end
    }
    for name, change in pairs(changes) do
        local letter = Letter()
        local ns, env, seen = Load({ settings = LettersOn(), mails = { letter } })
        OpenMailbox(env)
        Run(ns, env, 0.9, true)
        local delete = env.DeleteInboxItem
        local wrong = 0
        env.DeleteInboxItem = function(index)
            local mail = env.mails[index]
            if mail.money > 0 or next(mail.items) or not mail.fromGame then wrong = wrong + 1 end
            delete(index)
        end
        -- (the look of a frame reads each mail once; the reading before the call is the second)
        local clock, reads = nil, 0
        letter.onRead = function()
            if clock ~= env.clock then clock, reads = env.clock, 0 end
            reads = reads + 1
            if reads == 1 and env.clock >= 1795400001 and not letter.changed then
                letter.changed = env.clock
                change(env)
            end
        end
        Run(ns, env, 10, true)
        H.eq(letter.changed ~= nil, true, name .. ": it changed")
        -- (a letter that took the place of the one looked at has to look empty for a second of its own)
        if name == "other" then
            H.eq(#seen.deletes == 1 and seen.deletes[1].at - letter.changed >= 0.999, true, "not in the other one's place")
        end
        H.eq(wrong, 0, name .. ": nothing that holds something or comes from a player")
        if name == "gold" or name == "item" then H.eq(#seen.deletes, 0, name .. ": it stays") end
    end
end)

H.test("the stop sign, /fem stop, the mailbox closing, the Send Mail tab, Open All and /fem off stop it", function()
    local stops = {
        { "the stop sign", function(env)
            H.eq(env.ForeverEnhancedMailboxButton.normalTexture, "Interface\\Buttons\\UI-GroupLoot-Pass-Up", "a stop sign")
            env.ForeverEnhancedMailboxButton.scripts.OnClick(env.ForeverEnhancedMailboxButton)
        end, "you stopped it" },
        { "/fem stop", function(env) Slash(env, "stop") end, "you stopped it" },
        { "closing", function(env) env.FireEvent("MAIL_CLOSED") end, "the mailbox closed" },
        { "Send Mail", function(env) env.InboxFrame.shown = false env.InboxFrame.hooks.OnHide(env.InboxFrame) end,
            "you left the inbox" },
        { "Open All", function(env) env.OpenAllMail:StartOpening() end, "Open All started" },
        { "a loading screen", function(env) env.FireEvent("PLAYER_LEAVING_WORLD") end, "a loading screen came" },
        { "/fem off", function(env) Slash(env, "off") end, "Forever Enhanced Mailbox was turned off" }
    }
    for _, stop in ipairs(stops) do
        local ns, env, seen = Load({ settings = LettersOn(), mails = { Letter({ subject = "A" }), Letter({ subject = "B" }),
            Letter({ subject = "C" }) } })
        OpenMailbox(env)
        while #seen.deletes < 2 do Run(ns, env, 0.05, true) end
        H.eq(ns.IsClearing(), true, stop[1] .. ": it runs")
        stop[2](env)
        H.eq(ns.IsClearing(), false, stop[1] .. ": stopped")
        Run(ns, env, 10, true)
        env.FireEvent("MAIL_INBOX_UPDATE")
        Run(ns, env, 10, true)
        H.eq(#seen.deletes, 2, stop[1] .. ": the third stays")
        H.same(LetterLines(env), { "[FEM] Deleted 1 empty letter (Greatfather Winter), stopped: " .. stop[3] .. "." },
            stop[1] .. ": the line")
        H.eq(ns.engine.scripts.OnUpdate, nil, stop[1] .. ": nothing ticks any more")
    end
end)

H.test("the inbox hiding while the mailbox opens, or before a letter goes, ends nothing", function()
    for _, auto in ipairs({ false, true }) do
        local ns, env, seen = Load({ settings = LettersOn({ autoItems = auto, autoGold = auto }), mails = { Letter() } })
        env.FireEvent("MAIL_SHOW")
        -- MailFrame_Show's click on the first tab: the inbox of the visit before hides and shows again
        env.InboxFrame.shown = false
        env.InboxFrame.hooks.OnHide(env.InboxFrame)
        env.InboxFrame.shown = true
        Run(ns, env, 5, true)
        H.eq(#seen.deletes, 1, "the letter goes")
        -- Send Mail within the first second, then back
        ns, env, seen = Load({ settings = LettersOn({ autoItems = auto, autoGold = auto }), mails = { Letter() } })
        OpenMailbox(env)
        Run(ns, env, 0.5, true)
        env.InboxFrame.shown = false
        env.InboxFrame.hooks.OnHide(env.InboxFrame)
        Run(ns, env, 5, true)
        H.eq(#seen.deletes, 0, "not while Send Mail is open")
        env.InboxFrame.shown = true
        Run(ns, env, 5, true)
        H.eq(#seen.deletes, 1, "back in the inbox")
    end
end)

H.test("a collection the player stopped deletes no letter after it", function()
    local ns, env, seen = Load({ settings = LettersOn({ autoGold = true }), mails = { Letter(),
        Mail({ subject = "A", money = 1 }), Mail({ subject = "B", money = 2 }) } })
    OpenMailbox(env)
    Run(ns, env, 1.1, true)
    H.eq(ns.IsRunning(), true, "it collects")
    Slash(env, "stop")
    Run(ns, env, 10, true)
    H.eq(#seen.deletes, 0, "stopped is stopped")
end)

H.test("a call the game blocks is made once in the session; one without an effect once in the visit", function()
    local ns, env, seen = Load({ settings = LettersOn(), mails = { Letter({ subject = "A" }), Letter({ subject = "B" }) } })
    local calls = 0
    env.DeleteInboxItem = function()
        calls = calls + 1
        env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverEnhancedMailbox", "DeleteInboxItem()")
    end
    for _ = 1, 2 do
        OpenMailbox(env)
        Run(ns, env, 10, true)
        env.FireEvent("MAIL_CLOSED")
    end
    H.eq(calls, 1, "one call")
    H.same(LetterLines(env), { "[FEM] No empty letter deleted, stopped: the game blocked the mail call." }, "one line")
    -- a call that raises an error
    ns, env = Load({ settings = LettersOn(), mails = { Letter() } })
    env.DeleteInboxItem = function() error("no") end
    OpenMailbox(env)
    Run(ns, env, 10, true)
    H.same(LetterLines(env), { "[FEM] No empty letter deleted, stopped: the mail call failed." }, "an error")
    -- the server answers and the letter stays
    ns, env, seen = Load({ settings = LettersOn(), mails = { Letter() } })
    env.keepsLetters = true
    OpenMailbox(env)
    Run(ns, env, 10, true)
    env.FireEvent("MAIL_INBOX_UPDATE")
    Run(ns, env, 10, true)
    H.eq(#seen.deletes, 1, "not again in this visit")
    H.eq(#env.printed, 0, "nothing is claimed")
    -- and no answer at all
    ns, env, seen = Load({ settings = LettersOn(), mails = { Letter() } })
    env.neverAnswer = true
    OpenMailbox(env)
    Run(ns, env, 20, true)
    H.same(LetterLines(env), { "[FEM] No empty letter deleted, stopped: the server did not answer for 10 seconds." },
        "10 seconds")
end)

H.test("the ticks stay on their mails when a letter above them goes", function()
    local mails = { Letter(), Mail({ subject = "M1", money = 1 }), Letter({ subject = "B" }), Mail({ subject = "M2", money = 2 }),
        Mail({ subject = "M3", money = 3 }) }
    local ns, env, seen = Load({ settings = LettersOn(), mails = mails })
    Tick(env, 4)
    H.eq(Boxes(env):sub(1, 5), "-o-xo", "M2 ticked")
    OpenMailbox(env)
    Run(ns, env, 10, true)
    H.eq(#seen.deletes, 2, "both letters went")
    H.eq(Boxes(env):sub(1, 4), "oxo.", "still M2")
    ns.Start("selected")
    Run(ns, env)
    H.same(TakeTexts(seen), { "M2 money" }, "and it is what is collected")
end)

H.test("/fem debug says of each empty mail whether it goes and why not", function()
    local ns, env = Load({ settings = LettersOn(), mails = { Letter(), Letter({ sender = "Bob Builder", fromGame = false }),
        Mail({ subject = "Gold", money = 5 }) } })
    Slash(env, "debug")
    H.eq(#Printed(env, "empty letter: goes"), 1, "the letter")
    H.eq(#Printed(env, "empty letter: stays, from a player"), 1, "Bob's")
    H.eq(#Printed(env, "empty letter:"), 2, "nothing on the gold")
    H.eq(#Printed(env, "delete empty letters on"), 1, "the setting")
    H.eq(ns.IsClearing(), false, "it only reads")
end)

--------------------------------------------------------------------------------
-- The "#" button: collecting what a pick of Forever Free Market needs (FRV-1247)
--------------------------------------------------------------------------------

local RUGGED, RUNE, WARBEAR = 8170, 14341, 15419

-- A mailbox beside Forever Free Market with these picks ({ rank, itemID, name, amount, needs = { { itemID, count, name }, ... } });
-- asked: how often its picks were asked for
local function PickWorld(options, picks)
    local ns, env, seen = Load(options)
    env.market = { loaded = true, state = 2, asked = 0, on = true, picks = picks }
    env.ForeverFreeMarketAPI = {
        IsEnabled = function() return env.market.on end,
        HasPicks = function() return #env.market.picks > 0, env.market.scanned end,
        GetPickNeeds = function()
            env.market.asked = env.market.asked + 1
            local list = {}
            for i, pick in ipairs(env.market.picks) do
                local needs = {}
                for j, need in ipairs(pick.needs) do
                    needs[j] = { itemID = need[1], key = need.key or tostring(need[1]), count = need[2], name = need[3] }
                end
                list[i] = { rank = pick.rank, itemID = pick.itemID, name = pick.name, quality = 3, amount = pick.amount, needs = needs }
            end
            return list
        end,
        ItemKey = function(itemID, link) return link:match("^var:(.+)$") or tostring(itemID) end
    }
    ns.RefreshButton()
    return ns, env, seen
end

local function Leggings(needs)
    return { rank = 4, itemID = 15062, name = "Devilsaur Leggings", amount = 5,
        needs = needs or { { RUGGED, 180, "Rugged Leather" }, { RUNE, 5, "Rune Thread" } } }
end

-- Mails of stacks: { itemID, count, count, ... } each, AH mail as it comes
local function StackMails(...)
    local mails = {}
    for i, list in ipairs({ ... }) do
        local items = {}
        for slot = 2, #list do items[slot - 1] = { itemID = list[1], count = list[slot] } end
        mails[i] = Mail({ subject = "Auction won: " .. i, invoice = "buyer", items = items })
    end
    return mails
end

-- Hover the button, its tooltip's lines
local function PickTip(env)
    local button = env.ForeverEnhancedMailboxPickButton
    button.scripts.OnEnter(button)
    return table.concat(env.GameTooltip.lines, " / ")
end

-- Open the "#" menu and, with a prefix, click the entry that starts with it
local function PickMenu(env, prefix)
    local button = env.ForeverEnhancedMailboxPickButton
    assert(button.enabled, "the button is greyed")
    button.scripts.OnClick(button)
    for _, entry in ipairs(env.menu) do
        if prefix and entry.text and Plain(entry.text):sub(1, #prefix) == prefix then
            assert(entry.enabled, "menu entry is greyed: " .. entry.text)
            entry.callback()
            return entry
        end
    end
    assert(not prefix, "no menu entry " .. tostring(prefix))
    return Plain(EntryTexts(env.menu))
end

local function Units(seen, itemID)
    local units = 0
    for _, take in ipairs(seen.takes) do
        H.eq(take.kind, "item", "only items are taken")
        units = units + (take.itemID == itemID and take.count or 0)
    end
    return units
end

-- The units of an item in the bags
local function InBags(env, itemID)
    local units = 0
    for _, stack in ipairs(env.bagItems) do
        if stack.itemID == itemID then units = units + stack.count end
    end
    return units
end

H.test("the # button: each reason it is greyed for has its tooltip, a click then does nothing", function()
    local ns, env = PickWorld({ mails = StackMails({ RUGGED, 20 }) }, { Leggings() })
    local button, market, api = env.ForeverEnhancedMailboxPickButton, env.market, env.ForeverFreeMarketAPI
    H.same({ button:IsShown(), button.enabled }, { true, true }, "usable")
    local function Greyed(what, text)
        local tip = PickTip(env)
        H.same({ button:IsShown(), button.enabled, tip }, { true, false, "Collect items for a pick / " .. text }, what)
        env.menu, env.printed = nil, {}
        button.scripts.OnClick(button)
        H.same({ env.menu == nil, #env.printed, ns.IsRunning() }, { true, 0, false }, what .. ": a click does nothing")
    end
    env.market = nil
    Greyed("not installed", "Install Forever Free Market to enable collecting by item materials. You can also hide this button in options.")
    env.market = { loaded = false, state = 0 }
    Greyed("not enabled", "Forever Free Market is not enabled in the AddOns list.")
    env.market = { loaded = false, state = 2 }
    Greyed("enabled, not loaded", "Forever Free Market is enabled, but the game did not load it.")
    env.market, env.ForeverFreeMarketAPI = market, nil
    Greyed("too old", "Update Forever Free Market to collect items by pick.")
    env.ForeverFreeMarketAPI = { IsEnabled = api.IsEnabled }
    Greyed("an API without the picks", "Update Forever Free Market to collect items by pick.")
    env.ForeverFreeMarketAPI, market.on = api, false
    Greyed("switched off", "The marketplace of Forever Free Market is switched off.")
    market.on, market.picks = true, {}
    Greyed("no plan", "Free Market has no picks yet: scan the AH once.")
    market.scanned = true
    Greyed("no picks in the plan", "Free Market has no picks right now: look at its Picks tab.")
    market.picks = { Leggings() }
    env.OpenAllMail:StartOpening()
    Greyed("Open All", "Open All is running.")
    env.OpenAllMail:StopOpening()
    H.eq(PickTip(env):find("Takes what a pick", 1, true) ~= nil, true, "usable again")
    H.eq(button.enabled, true, "not greyed")
end)

H.test("the # button: its setting and the AddOn's switch hide it at once; hidden or alone it costs nothing", function()
    local ns, env, seen = PickWorld({ mails = StackMails({ RUGGED, 20 }) }, { Leggings() })
    local button = env.ForeverEnhancedMailboxPickButton
    ns.SetOption("pickButton", false)
    H.eq(button:IsShown(), false, "the setting")
    env.C_AddOns.IsAddOnLoaded = function(name) error("asked for " .. tostring(name)) end
    ns.RefreshButton()
    env.C_AddOns.IsAddOnLoaded = function() return true, true end
    ns.SetOption("pickButton", true)
    H.eq(button:IsShown(), true, "back")
    Slash(env, "off")
    H.eq(button:IsShown(), false, "the AddOn off")
    Slash(env, "on")
    env.FireEvent("MAIL_SHOW")
    env.FireEvent("MAIL_INBOX_UPDATE")
    Run(ns, env, 3, true)
    H.same({ env.market.asked, seen.links or 0 }, { 0, 0 }, "opening the mailbox asks for no picks and reads no link")
end)

H.test("the # menu: every pick with what waits, in the order of the Picks tab, those without anything greyed at the end", function()
    local gloves = { rank = 2, itemID = 7349, name = "Herbalist's Gloves", amount = 9, needs = { { 999, 3, "Kingsblood" } } }
    local other = { rank = 7, itemID = 15063, name = "Devilsaur Gauntlets", amount = 1, needs = { { RUGGED, 20, "Rugged Leather" } } }
    local ns, env = PickWorld({ mails = StackMails({ RUGGED, 20, 20, 20 }, { RUNE, 3 }) }, { gloves, Leggings({ { RUGGED, 30, "Rugged Leather" },
        { RUNE, 5, "Rune Thread" }, { WARBEAR, 2, "Warbear Leather" } }), other })
    H.eq(PickMenu(env), "Collect items for all picks: 4 items | - | #4 Collect items for Devilsaur Leggings (5): 3 items | #7 Collect items for "
        .. "Devilsaur Gauntlets (1): 1 item | #2 Collect items for Herbalist's Gloves (9): nothing waiting (off) | - | Settings", "the menu")
    H.eq(env.menu[3].text:find("|c", 1, true) ~= nil or env.ITEM_QUALITY_COLORS == nil, true, "the name in its quality's color")
    env.menu[3].tooltip(env.GameTooltip)
    H.eq(Plain(table.concat(env.GameTooltip.lines, " / ")), "Devilsaur Leggings / Rugged Leather 30 of 30 / Rune Thread: 3 of 5 in the mail / "
        .. "Warbear Leather: 0 of 2 in the mail", "what it takes")
    env.mails = {}
    H.eq(PickMenu(env), "No items for your picks in the mail (off) | - | Settings", "nothing for any pick")
    ns.Stop("stopped")
end)

H.test("collect for a pick: 180 of 320 Rugged Leather and the thread, then the line; COD, GM and other mail stay", function()
    local mails = StackMails({ RUGGED, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20 }, { RUNE, 5 }, { 1234, 1 })
    mails[#mails + 1] = Mail({ subject = "c", cod = 500, items = { { itemID = RUNE, count = 5 } } })
    mails[#mails + 1] = Mail({ subject = "g", gm = true, items = { { itemID = RUGGED, count = 20 } } })
    local settings = { keepFree = 0, autoItems = false, autoGold = false, kinds = { won = false } }
    local ns, env, seen = PickWorld({ mails = mails, free = 40, settings = settings }, { Leggings() })
    PickMenu(env, "#4 Collect items for Devilsaur Leggings (5): 10 items")
    H.eq(env.ForeverEnhancedMailboxPickButton.enabled, false, "greyed while it runs")
    H.eq(PickTip(env), "Collect items for a pick / A collection is running.", "its tooltip")
    Run(ns, env)
    H.same({ InBags(env, RUGGED), InBags(env, RUNE), InBags(env, 1234), #seen.violations }, { 180, 5, 0, 0 }, "only what it needs, also of a mail type "
        .. "that is off")
    H.same(Summaries(env), { "[FEM] Collected 180 Rugged Leather and 1 more for Devilsaur Leggings from 2 mails." }, "the line")
    H.eq(env.ForeverEnhancedMailboxPickButton.enabled, true, "usable again")
end)

H.test("collect for all picks: the sum of what they need", function()
    local other = { rank = 7, itemID = 15063, name = "Devilsaur Gauntlets", amount = 1, needs = { { RUGGED, 40, "Rugged Leather" } } }
    local ns, env = PickWorld({ mails = StackMails({ RUGGED, 20, 20, 20, 20, 20, 20 }) }, { Leggings({ { RUGGED, 30, "Rugged Leather" } }), other })
    PickMenu(env, "Collect items for all picks: 4 items")
    Run(ns, env)
    H.same(Summaries(env), { "[FEM] Collected 80 Rugged Leather for all picks from 1 mail." }, "70 of them: four stacks")
end)

H.test("collect for a pick: the free slots limit stops it with what is missing, the same entry goes on later", function()
    local needs = { { RUGGED, 60, "Rugged Leather" }, { RUNE, 5, "Rune Thread" } }
    local ns, env = PickWorld({ mails = StackMails({ RUGGED, 20, 20, 20 }, { RUNE, 5 }), free = 6, settings = { keepFree = 4, autoItems = false,
        autoGold = false } }, { Leggings(needs) })
    PickMenu(env, "#4 ")
    Run(ns, env)
    H.same({ env.free, Summaries(env)[1] }, { 4, "[FEM] Collected 40 Rugged Leather for Devilsaur Leggings from 1 mail, stopped with 4 bag slots free, still "
        .. "missing: 20 Rugged Leather and 1 more." }, "at the limit")
    -- (Free Market counts the bags: 20 and the thread are left)
    env.free, needs[1][2] = 20, 20
    PickMenu(env, "#4 Collect items for Devilsaur Leggings (5): 2 items")
    Run(ns, env)
    H.same({ InBags(env, RUGGED), InBags(env, RUNE) }, { 60, 5 }, "the rest")
end)

H.test("collect for a pick: the next inbox list is waited for only while something is missing", function()
    local function World(need)
        local ns, env = PickWorld({ mails = StackMails({ RUGGED, 20 }), serverQueue = StackMails({ RUGGED, 20 }) }, { Leggings({ { RUGGED, need, "Rugged Leather" } }) })
        PickMenu(env, "#4 ")
        Run(ns, env, 10)
        return ns, env
    end
    local ns, env = World(20)
    H.same({ ns.IsRunning(), Summaries(env)[1] }, { false, "[FEM] Collected 20 Rugged Leather for Devilsaur Leggings from 1 mail." }, "covered: no wait, no "
        .. "word of the mail on the server")
    ns, env = World(40)
    H.eq(ns.IsWaiting(), true, "20 are missing")
    env.DeliverList()
    Run(ns, env)
    H.eq(Summaries(env)[1], "[FEM] Collected 40 Rugged Leather for Devilsaur Leggings from 2 mails in 2 inbox lists.", "from the next list")
end)

H.test("collect for a pick: a refused stack is replaced; a take the inbox shows late is counted once", function()
    local ns, env = PickWorld({ mails = StackMails({ RUGGED, 20 }, { RUGGED, 20 }, { RUGGED, 20 }) }, { Leggings({ { RUGGED, 40, "Rugged Leather" } }) })
    env.mails[1].refused = true
    PickMenu(env, "#4 ")
    Run(ns, env)
    H.same({ InBags(env, RUGGED), Summaries(env) }, { 40, { "[FEM] Collected 40 Rugged Leather for Devilsaur Leggings from 2 mails." } }, "the other two")
    ns, env = PickWorld({ mails = StackMails({ RUGGED, 20 }, { RUGGED, 20 }, { RUGGED, 20 }) }, { Leggings({ { RUGGED, 40, "Rugged Leather" } }) })
    env.lateTakes[1] = { after = 3, says = true }
    PickMenu(env, "#4 ")
    Run(ns, env)
    H.same({ InBags(env, RUGGED), Summaries(env) }, { 40, { "[FEM] Collected 40 Rugged Leather for Devilsaur Leggings from 2 mails." } }, "no third one")
end)

H.test("collect for a pick: gear with other stats than the pick's is left", function()
    local mails = { Mail({ items = { { itemID = 9999, count = 1, link = "var:9999:1700" }, { itemID = 9999, count = 1, link = "var:9999:1701" } } }) }
    local ns, env = PickWorld({ mails = mails }, { { rank = 1, itemID = 9999, name = "Bandit Cloak", amount = 1, needs = { { 9999, 2, "Bandit Cloak", key = "9999:1701" } } } })
    PickMenu(env, "#1 Collect items for Bandit Cloak (1): 1 item")
    Run(ns, env)
    H.same({ mails[1].items[1] ~= nil, mails[1].items[2] }, { true, nil }, "its own variant alone")
end)

H.test("the # button while the automatic collection runs: a click stops it and opens the menu; the arrow's own run greys it", function()
    local ns, env = PickWorld({ mails = StackMails({ 1234, 1, 1, 1, 1, 1, 1, 1, 1 }, { RUGGED, 20 }), settings = { keepFree = 0, autoItems = true, autoGold = false } },
        { Leggings({ { RUGGED, 20, "Rugged Leather" } }) })
    env.FireEvent("MAIL_SHOW")
    for _ = 1, 60 do if not ns.IsRunning() then Run(ns, env, 0.05, true) end end
    H.same({ ns.IsRunning(), env.ForeverEnhancedMailboxPickButton.enabled }, { true, true }, "it started by itself: usable")
    H.eq(PickTip(env):find("A click stops the collection that started by itself", 1, true) ~= nil, true, "the tooltip says what a click does")
    PickMenu(env)
    H.same({ ns.IsRunning(), env.menu ~= nil }, { false, true }, "stopped, the menu is open")
    Run(ns, env, 1, true)
    MenuClick(env, "Collect items")
    H.eq(env.ForeverEnhancedMailboxPickButton.enabled, false, "a run of yours")
end)

H.test("the # button before the automatic collection starts: the open menu holds it back, the entry then collects", function()
    local function World()
        local ns, env = PickWorld({ mails = StackMails({ 1234, 1, 1, 1, 1, 1, 1, 1, 1 }, { RUGGED, 20 }), settings = { keepFree = 0, autoItems = true, autoGold = false } },
            { Leggings({ { RUGGED, 20, "Rugged Leather" } }) })
        env.FireEvent("MAIL_SHOW")
        return ns, env
    end
    local ns, env = World()
    Run(ns, env, 0.5, true)
    PickMenu(env)
    Run(ns, env, 5, true)
    env.FireEvent("MAIL_INBOX_UPDATE")
    Run(ns, env, 5, true)
    H.same({ ns.IsRunning(), #env.bagItems }, { false, 0 }, "nothing starts under the menu")
    PickMenu(env, "#4 ")
    Run(ns, env)
    H.same({ InBags(env, RUGGED), InBags(env, 1234) }, { 20, 0 }, "the pick's alone")
    -- /fem pick while it runs, no take open: it gives way
    ns, env = World()
    for _ = 1, 60 do if not ns.IsRunning() then Run(ns, env, 0.05, true) end end
    H.eq(ns.IsRunning(), true, "the automatic one runs")
    -- a take waits for its answer, or the pick does not exist: the automatic one goes on
    for _ = 1, 60 do if not env.pending then Run(ns, env, 0.05, true) end end
    H.eq(env.pending and true or false, true, "a take is open")
    Slash(env, "pick 4")
    H.same({ #Printed(env, "The last mail command has no answer yet"), ns.IsRunning() }, { 1, true }, "not now")
    while env.pending do Run(ns, env, 0.05, true) end
    Slash(env, "pick 9")
    H.same({ #Printed(env, "No pick number 9"), ns.IsRunning() }, { 1, true }, "no such pick")
    Slash(env, "pick 4")
    Run(ns, env)
    H.eq(InBags(env, RUGGED), 20, "/fem pick")
    H.eq(InBags(env, 1234) < 8, true, "the automatic one stopped")
end)

H.test("/fem pick: a number, all, and what is wrong", function()
    local ns, env = PickWorld({ mails = StackMails({ RUGGED, 20, 20 }) }, { Leggings({ { RUGGED, 20, "Rugged Leather" } }) })
    Slash(env, "pick 4")
    Run(ns, env)
    H.eq(Summaries(env)[1], "[FEM] Collected 20 Rugged Leather for Devilsaur Leggings from 1 mail.", "pick 4")
    Slash(env, "pick all")
    Run(ns, env)
    H.eq(Summaries(env)[2], "[FEM] Collected 20 Rugged Leather for all picks from 1 mail.", "pick all")
    env.printed = {}
    Slash(env, "pick 9")
    Slash(env, "pick x")
    local api = env.ForeverFreeMarketAPI
    local Told = api.GetPickNeeds
    api.GetPickNeeds = function() return {} end
    Slash(env, "pick all")
    H.same({ #Printed(env, "Free Market has no picks right now"), ns.IsRunning() }, { 1, false }, "all of none")
    api.GetPickNeeds = Told
    env.market = nil
    Slash(env, "pick 4")
    H.same({ #Printed(env, "No pick number 9 of this character is open."), #Printed(env, "Invalid value 'x' for 'pick' (expected a pick's number or all)"),
        #Printed(env, "Forever Free Market is not installed."), ns.IsRunning() }, { 1, 1, 1, false }, "errors")
end)

H.test("the # button trusts no answer: an error or nonsense of the other AddOn is no Lua error here", function()
    local ns, env = PickWorld({ mails = StackMails({ RUGGED, 20 }) }, { Leggings() })
    local api = env.ForeverFreeMarketAPI
    for _, answer in ipairs({ function() return nil end, function() return "x" end,
        function() return { 5, { rank = 1, name = "A", needs = { 3, { key = "1" } } }, { name = "B" } } end }) do
        api.GetPickNeeds = answer
        local told = type(answer()) == "table" and "No items for your picks in the mail" or "Free Market has no picks right now: look at its Picks tab."
        H.eq(PickMenu(env), told .. " (off) | - | Settings", "one pick without a whole need, or none")
    end
    api.GetPickNeeds = function() error("broken") end
    H.eq(PickMenu(env), "Free Market has no picks right now: look at its Picks tab. (off) | - | Settings", "an error")
    api.HasPicks = function() error("broken") end
    ns.RefreshButton()
    H.eq(env.ForeverEnhancedMailboxPickButton.enabled, false, "greyed")
end)
