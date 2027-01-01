local _, ns = ...

-- The inbox and the bags as the collection reads them: the snapshot of the mails (Core.lua describes it), the free slots
-- and the room in stacks of the normal bags, and whether the inbox is open, Open All runs or a command is pending
local S = ns.shared

local ipairs = ipairs
local type = type
local math_max = math.max

local IsSecret = ns.IsSecret
local Num, Str = S.Num, S.Str

--------------------------------------------------------------------------------
-- The inbox as the collection sees it (every value checked with issecretvalue before it is compared)
--------------------------------------------------------------------------------

-- The subjects of AH mail as patterns (Core.lua: ns.PatternFromFormat), built at the first reading. Expired and
-- cancelled are what ForeverFreeMarket's mail log reads in game; outbid, and sold and won (read from the invoice first),
-- are not yet verified in game
local subjectPatterns
local function SubjectPatterns()
    if not subjectPatterns then
        subjectPatterns = {
            sold = ns.PatternFromFormat(AUCTION_SOLD_MAIL_SUBJECT),
            won = ns.PatternFromFormat(AUCTION_WON_MAIL_SUBJECT),
            expired = ns.PatternFromFormat(AUCTION_EXPIRED_MAIL_SUBJECT),
            cancelled = ns.PatternFromFormat(AUCTION_REMOVED_MAIL_SUBJECT),
            outbid = ns.PatternFromFormat(AUCTION_OUTBID_MAIL_SUBJECT)
        }
    end
    return subjectPatterns
end

-- The invoice type of a mail ("seller", "seller_temp_invoice", "buyer"; nil for any other mail or a secret value)
local function InvoiceType(index)
    if not GetInboxInvoiceInfo then
        return nil
    end
    return Str((GetInboxInvoiceInfo(index)))
end

-- One mail of the inbox (Core.lua describes the fields); unsafe when a value the decisions need is secret or missing;
-- its kind from the invoice and the subject (a secret one: other mail); its days left and first item's link and count
-- for its identity (FRV-352; noIdentity when one of them is secret). headersOnly: the header alone, no attachment
-- read (the selection's checkboxes)
function ns.ReadMail(index, headersOnly)
    local _, _, sender, subject, money, cod, daysLeft, itemCount, _, _, _, _, isGM, firstQuantity, firstLink =
        GetInboxHeaderInfo(index)
    local mail = { index = index, sender = Str(sender), subject = Str(subject), money = 0, cod = 0, isGM = false,
        itemCount = 0, items = {}, slots = {} }
    mail.kind = ns.KindOf(InvoiceType(index), mail.subject, SubjectPatterns())
    if IsSecret(sender) or IsSecret(subject) or IsSecret(money) or IsSecret(cod) or IsSecret(itemCount)
        or IsSecret(isGM) or Num(cod) == nil then
        mail.unsafe = true
        return mail
    end
    mail.money = Num(money) or 0
    mail.cod = Num(cod)
    mail.isGM = isGM == true
    mail.itemCount = Num(itemCount) or 0
    mail.daysLeft = Num(daysLeft)
    mail.firstLink = Str(firstLink)
    mail.firstQuantity = Num(firstQuantity)
    if mail.daysLeft == nil or IsSecret(firstLink) or IsSecret(firstQuantity) then
        mail.noIdentity = true
    end
    if mail.itemCount <= 0 or headersOnly then
        return mail
    end
    -- the attachments from the highest slot down, as Open All takes them
    for slot = ns.SLOTS, 1, -1 do
        local has = HasInboxItem(index, slot)
        if IsSecret(has) then
            mail.unsafe = true
        elseif has then
            local name, itemID, _, count = GetInboxItem(index, slot)
            if IsSecret(itemID) or IsSecret(count) then
                mail.unsafe = true
            end
            local item = { slot = slot, itemID = Num(itemID), count = Num(count) or 1, name = Str(name) }
            mail.items[#mail.items + 1] = item
            mail.slots[slot] = item
            if #mail.items >= mail.itemCount then
                break
            end
        end
    end
    -- what the header counts and the game does not list (yet)
    mail.unread = math_max(0, mail.itemCount - #mail.items)
    return mail
end

-- Every mail the inbox shows, and how many the server holds in all (headersOnly: as ns.ReadMail). pick: what a run of mode
-- "pick" is for, its items get the keys it goes by (Picks.lua)
function ns.ReadInbox(headersOnly, pick)
    local shown, total = GetInboxNumItems()
    shown = Num(shown) or 0
    total = Num(total) or shown
    local mails = {}
    for index = 1, shown do
        mails[index] = ns.ReadMail(index, headersOnly)
    end
    local snapshot = ns.AddPlaces({ shown = shown, total = total, mails = mails })
    if pick then
        ns.KeyItems(snapshot, pick)
    end
    return snapshot
end

-- The item class and subclass of the bag in a bag slot (1, 0 for a normal bag), nil for the backpack (no item) and
-- when the game does not tell
local function BagClass(bag)
    local container, item = C_Container, C_Item
    if bag == (BACKPACK_CONTAINER or 0) or not (container and container.ContainerIDToInventoryID and GetInventoryItemID
        and item and item.GetItemInfoInstant) then
        return nil
    end
    local slot = Num(container.ContainerIDToInventoryID(bag))
    local itemID = slot and Num((GetInventoryItemID("player", slot)))
    if not itemID then
        return nil
    end
    local _, _, _, _, _, classID, subclassID = item.GetItemInfoInstant(itemID)
    return Num(classID), Num(subclassID)
end

-- The normal bags (FRV-656): { { bag, free }, ... }, the backpack and the bags in the normal bag slots that hold any
-- item (Core.lua: ns.IsNormalBag). The reagent bag has a slot of its own past NUM_BAG_SLOTS, which is never looked at
local function NormalBags()
    local api = C_Container
    local bags = {}
    if not (api and api.GetContainerNumFreeSlots) then
        return bags
    end
    for bag = BACKPACK_CONTAINER or 0, NUM_BAG_SLOTS or 4 do
        local free, family = api.GetContainerNumFreeSlots(bag)
        free, family = Num(free), Num(family)
        if free and ns.IsNormalBag(family, BagClass(bag)) then
            bags[#bags + 1] = { bag = bag, free = free }
        end
    end
    return bags
end

-- The free slots of the normal bags
function ns.FreeSlots()
    local free = 0
    for _, normal in ipairs(NormalBags()) do
        free = free + normal.free
    end
    return free
end

-- The largest room of one stack per item ID in the normal bags (those FreeSlots counts), for the item IDs of wanted
-- (a set): the most of that item one more attachment may bring without a new slot (FRV-349). A locked stack is
-- passed over
function ns.StackRoom(wanted)
    local container, item = C_Container, C_Item
    local room = {}
    if not (container and container.GetContainerNumSlots and container.GetContainerItemInfo and item
        and item.GetItemMaxStackSizeByID) then
        return room
    end
    local maxStack = {}
    for _, normal in ipairs(NormalBags()) do
        for slot = 1, Num(container.GetContainerNumSlots(normal.bag)) or 0 do
            local info = container.GetContainerItemInfo(normal.bag, slot)
            local itemID = type(info) == "table" and Num(info.itemID)
            local count = itemID and Num(info.stackCount)
            local locked = itemID and (IsSecret(info.isLocked) or info.isLocked == true)
            if itemID and count and not locked and wanted[itemID] then
                if maxStack[itemID] == nil then
                    maxStack[itemID] = Num(item.GetItemMaxStackSizeByID(itemID)) or 0
                end
                local free = maxStack[itemID] - count
                if free > (room[itemID] or 0) then
                    room[itemID] = free
                end
            end
        end
    end
    return room
end

-- The item IDs of the attachments the inbox shows (a set)
local function InboxItemIDs(snapshot)
    local ids = {}
    for _, mail in ipairs(snapshot.mails) do
        for _, attached in ipairs(mail.items) do
            if attached.itemID then
                ids[attached.itemID] = true
            end
        end
    end
    return ids
end

-- C_Mail.CanCheckInbox(): whether the game lets the inbox ask for a new list now, and the seconds until it does
-- (nil for a secret or missing value)
local function CanCheckInbox()
    local api = C_Mail
    if not (api and api.CanCheckInbox) then
        return nil, nil
    end
    local canCheck, seconds = api.CanCheckInbox()
    if IsSecret(canCheck) or type(canCheck) ~= "boolean" then
        canCheck = nil
    end
    return canCheck, Num(seconds)
end

-- The inbox tab of a mailbox is on screen
function ns.InboxOpen()
    return InboxFrame ~= nil and InboxFrame:IsVisible() == true
end

-- Blizzard's Open All runs (its button is disabled exactly between StartOpening and StopOpening)
function ns.OpenAllRunning()
    return OpenAllMail ~= nil and OpenAllMail:IsEnabled() == false
end

-- A mail command waits for the server's answer (a secret answer counts as pending)
function ns.CommandPending()
    local api = C_Mail
    if not (api and api.IsCommandPending) then
        return false
    end
    local pending = api.IsCommandPending()
    return IsSecret(pending) or pending == true
end

-- The player's money, 0 when secret
local function Money()
    return Num(GetMoney and GetMoney()) or 0
end

-- Handed on to the files after this one
S.BagClass, S.NormalBags, S.InboxItemIDs = BagClass, NormalBags, InboxItemIDs
S.CanCheckInbox, S.Money, S.SubjectPatterns = CanCheckInbox, Money, SubjectPatterns
