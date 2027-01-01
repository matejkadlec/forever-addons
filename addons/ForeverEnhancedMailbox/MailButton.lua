local _, ns = ...

-- The parts in Blizzard's mail frame (Blizzard_MailFrame, loaded with the game): the arrow right of Open All with its
-- menu (Collect gold, Collect items, Collect gold and items, Collect selected and Clear selection, the mail types
-- they take from; a stop sign while a collection runs), the line in an inbox row's tooltip that names the modified
-- click taking the whole mail, and the hooks that stop a collection when the inbox hides or Open All starts (the
-- selection's checkboxes are in Selection.lua, the row colors in RowColors.lua, the recipient list on Send Mail in
-- Recipients.lua, the "#" button left of Open All in PickButton.lua). A right-click on the arrow starts the run picked in the settings (FRV-593).
-- Nothing is written onto
-- Blizzard's frames: the arrow is the AddOn's own child of Open All, the rest are hooksecurefunc and HookScript.

local L = ns.L

local type = type
local ipairs = ipairs
local string_format = string.format
local CreateFrame = CreateFrame

local ARROW_NAME = "ForeverEnhancedMailboxButton"
local ARROW_SIZE = 22

-- The arrow (the dropdown arrow of Blizzard's old dropdowns) and the stop sign (the group loot "pass" X)
local TEXTURES = {
    arrow = {
        normal = "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up",
        pushed = "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down",
        disabled = "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Disabled"
    },
    stop = {
        normal = "Interface\\Buttons\\UI-GroupLoot-Pass-Up",
        pushed = "Interface\\Buttons\\UI-GroupLoot-Pass-Down",
        disabled = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"
    }
}
local HIGHLIGHT = "Interface\\Buttons\\UI-Common-MouseHilight"
-- The recipient arrow on Send Mail looks the same (Recipients.lua)
ns.ARROW_TEXTURES = { normal = TEXTURES.arrow.normal, pushed = TEXTURES.arrow.pushed, highlight = HIGHLIGHT }

local arrow
local hooked = false

--------------------------------------------------------------------------------
-- The arrow and its menu
--------------------------------------------------------------------------------

-- The line of the arrow's tooltip while a run of a mode goes
local STOP_LINES = {
    gold = L.ARROW_STOP_GOLD,
    items = L.ARROW_STOP_ITEMS,
    all = L.ARROW_STOP_ALL,
    selected = L.ARROW_STOP_SELECTED,
    pick = L.ARROW_STOP_PICK
}

-- What the arrow's tooltip says a right-click does, per setting (nothing for the default)
local RIGHT_CLICK_LINES = {
    gold = L.ARROW_RIGHT_GOLD,
    items = L.ARROW_RIGHT_ITEMS,
    all = L.ARROW_RIGHT_ALL
}

-- The arrow's tooltip: what it does, or how to stop the run
local function ShowArrowTooltip(button)
    if not GameTooltip then
        return
    end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    local mode = ns.RunMode()
    if ns.IsClearing() then
        GameTooltip:SetText(L.ARROW_STOP_LETTERS_TITLE)
        GameTooltip:AddLine(L.ARROW_STOP_LETTERS, 1, 1, 1, true)
    elseif mode then
        GameTooltip:SetText(L.ARROW_STOP_TITLE)
        GameTooltip:AddLine(STOP_LINES[mode] or L.ARROW_STOP_ITEMS, 1, 1, 1, true)
        if ns.IsWaiting() then
            GameTooltip:AddLine(L.ARROW_WAITING, 1, 0.82, 0, true)
        end
    else
        GameTooltip:SetText(L.ARROW_TITLE)
        local db = ns.GetDB()
        GameTooltip:AddLine(db.selectBoxes and L.ARROW_TEXT or L.ARROW_TEXT_NO_BOXES, 1, 1, 1, true)
        if RIGHT_CLICK_LINES[db.rightClick] then
            GameTooltip:AddLine(RIGHT_CLICK_LINES[db.rightClick], 1, 1, 1, true)
        end
        if ns.OpenAllRunning() then
            GameTooltip:AddLine(L.ARROW_OPEN_ALL, 1, 0.5, 0.25, true)
        end
    end
    GameTooltip:Show()
end

-- What a mode would take from the inbox now, from the mail types switched on
local function WaitingNow(mode)
    return ns.Waiting(ns.ReadInbox(), mode, nil, ns.GetDB().kinds)
end

-- ", keeps 4 slots free" after what an entry that takes items finds (nothing while Keep free bag slots is 0)
local function KeepText()
    local keep = ns.GetDB().keepFree
    if keep == 1 then
        return L.MENU_ITEMS_KEEP_ONE
    elseif keep > 1 then
        return string_format(L.MENU_ITEMS_KEEP, keep)
    end
    return ""
end

-- "18 items"
local function ItemsText(count)
    return count .. " " .. (count == 1 and L.ITEM or L.ITEMS)
end

-- The label of "Collect items": what waits, and the free slots it keeps
local function ItemsLabel(waiting)
    if waiting.amount <= 0 then
        return L.MENU_ITEMS_NONE
    end
    return string_format(L.MENU_ITEMS, ItemsText(waiting.amount)) .. KeepText()
end

-- The label of "Collect gold and items" (FRV-351): the gold and the items that wait, and the free slots it keeps
local function AllLabel(waiting)
    local gold = waiting.gold > 0 and ns.FormatMoney(waiting.gold) or nil
    local items = waiting.items > 0 and ItemsText(waiting.items) or nil
    if not (gold or items) then
        return L.MENU_ALL_NONE
    end
    local found = gold or items
    if gold and items then
        found = string_format(L.GOLD_AND_ITEMS, gold, items)
    end
    return string_format(L.MENU_ALL, found) .. (items and KeepText() or "")
end

-- Whether anything waits for a mode
local function AnyWaiting(mode, waiting)
    if mode == "all" then
        return waiting.gold > 0 or waiting.items > 0
    end
    return waiting.amount > 0
end

-- The label of a mode's entry: what waits (greyed when nothing does)
local function CollectLabel(mode, waiting)
    if mode == "gold" then
        return waiting.amount > 0 and string_format(L.MENU_GOLD, ns.FormatMoney(waiting.amount)) or L.MENU_GOLD_NONE
    elseif mode == "all" then
        return AllLabel(waiting)
    end
    return ItemsLabel(waiting)
end

-- "Collect gold", "Collect items" or "Collect gold and items": a mail type switched in the submenu draws the menu
-- again (the checkbox's MenuResponse.Refresh runs the initializers of every open level), and the initializer reads
-- what waits again, so the label and the greyed state follow the types; the final initializer of Blizzard's button
-- reads the enabled state after it
local function AddCollectButton(root, mode)
    local waiting = WaitingNow(mode)
    local button = root:CreateButton(CollectLabel(mode, waiting), function()
        ns.Start(mode)
    end)
    button:SetEnabled(AnyWaiting(mode, waiting))
    button:AddInitializer(function(frame, description)
        local now = WaitingNow(mode)
        description:SetEnabled(AnyWaiting(mode, now))
        if frame.fontString then
            frame.fontString:SetTextToFit(CollectLabel(mode, now))
        end
    end)
end

-- "Collect selected (N)" and "Clear selection" (FRV-352), both greyed with nothing selected; the selection does not
-- change while the menu is open (a click on a row's checkbox closes it). Without the boxes there is no selection
local function AddSelectionButtons(root)
    local count = ns.SelectedCount and ns.SelectedCount() or 0
    local collect = root:CreateButton(string_format(L.MENU_SELECTED, count), function()
        ns.Start("selected")
    end)
    collect:SetEnabled(count > 0)
    local clear = root:CreateButton(L.MENU_CLEAR, function()
        if ns.ClearSelection then
            ns.ClearSelection()
        end
    end)
    clear:SetEnabled(count > 0)
end

-- A mail type's checkbox in the submenu
local function IsKindSelected(kind)
    return ns.IsKindOn(kind)
end

local function ToggleKind(kind)
    ns.SetKind(kind, not ns.IsKindOn(kind))
end

-- The menu: Collect gold, Collect items and Collect gold and items with what waits (greyed when nothing does),
-- Collect selected and Clear selection, the mail types the first three take from, then Settings
function ns.ShowMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        AddCollectButton(root, "gold")
        AddCollectButton(root, "items")
        AddCollectButton(root, "all")
        if ns.GetDB().selectBoxes then
            AddSelectionButtons(root)
        end
        root:CreateDivider()
        local kinds = root:CreateButton(L.MENU_TYPES)
        for _, kind in ipairs(ns.KINDS) do
            kinds:CreateCheckbox(ns.KindLabel(kind), IsKindSelected, ToggleKind, kind)
        end
        root:CreateButton(L.MENU_SETTINGS, function()
            if ns.OpenSettings then
                ns.OpenSettings()
            end
        end)
    end)
end

-- Show or hide the arrow and set its look: hidden while the AddOn is off, a stop sign while a run goes or empty
-- letters are being deleted, greyed while Blizzard's Open All runs. The "#" button goes along (PickButton.lua)
function ns.RefreshButton()
    ns.RefreshPickButton()
    if not arrow then
        return
    end
    arrow:SetShown(ns.IsEnabled())
    local running = ns.IsRunning() or ns.IsClearing()
    local textures = running and TEXTURES.stop or TEXTURES.arrow
    arrow:SetNormalTexture(textures.normal)
    arrow:SetPushedTexture(textures.pushed)
    arrow:SetDisabledTexture(textures.disabled)
    arrow:SetEnabled(running or not ns.OpenAllRunning())
    if GameTooltip and GameTooltip:IsOwned(arrow) then
        ShowArrowTooltip(arrow)
    end
end

-- A click on the arrow: the menu; a right-click the run picked in the settings, as its menu entry starts it (nothing by
-- default). While a run goes either of them stops it
local function OnArrowClick(self, button)
    local mode
    if button == "RightButton" then
        mode = ns.GetDB().rightClick
        if mode == ns.CLICK_NOTHING then
            return
        end
    end
    if ns.IsRunning() or ns.IsClearing() then
        ns.Stop("stopped")
    elseif mode then
        ns.Start(mode)
    else
        ns.ShowMenu(self)
    end
end

-- The AddOn's own button, a child of Open All so it hides with it (also in gamepad mode), right of its right edge
local function CreateArrow()
    local button = CreateFrame("Button", ARROW_NAME, OpenAllMail)
    button:SetSize(ARROW_SIZE, ARROW_SIZE)
    button:SetPoint("LEFT", OpenAllMail, "RIGHT", 1, 0)
    button:SetHighlightTexture(HIGHLIGHT, "ADD")
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetScript("OnClick", OnArrowClick)
    button:SetScript("OnEnter", ShowArrowTooltip)
    button:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    return button
end

--------------------------------------------------------------------------------
-- The line in an inbox row's tooltip
--------------------------------------------------------------------------------

-- The hint line of the mail at an index, read from its header (secret values: no line)
function ns.HintFor(index)
    if ns.IsSecret(index) or type(index) ~= "number" then
        return nil
    end
    local _, _, _, _, money, cod, _, itemCount = GetInboxHeaderInfo(index)
    if ns.IsSecret(money) or ns.IsSecret(cod) or ns.IsSecret(itemCount) then
        return nil
    end
    local modifier = GetModifiedClick and GetModifiedClick("MAILAUTOLOOTTOGGLE")
    if ns.IsSecret(modifier) then
        modifier = nil
    end
    return ns.HintLine({ money = money, cod = cod, itemCount = itemCount }, ns.ModifierText(modifier))
end

-- After Blizzard's InboxFrameItem_OnEnter built a row's tooltip (again every frame while it shows: the row's
-- OnUpdate calls it), add the hint line; row.index is Blizzard's own field, only read
local function OnInboxItemEnter(row)
    if not (ns.IsEnabled() and ns.GetDB().hint and GameTooltip and type(row) == "table") then
        return
    end
    local text, kind = ns.HintFor(row.index)
    if not text then
        return
    end
    if kind == "cod" then
        GameTooltip:AddLine(text, 1, 0.5, 0.25, true)
    else
        GameTooltip:AddLine(text, 0.1, 1, 0.1, true)
    end
    GameTooltip:Show()
end

--------------------------------------------------------------------------------
-- Hooks into the mail frame (once, when it exists)
--------------------------------------------------------------------------------

function ns.HookMailFrame()
    if hooked or not (OpenAllMail and InboxFrame) then
        return
    end
    hooked = true
    arrow = CreateArrow()
    ns.HookPickButton()
    if type(InboxFrameItem_OnEnter) == "function" then
        hooksecurefunc("InboxFrameItem_OnEnter", OnInboxItemEnter)
    end
    -- Blizzard's Open All starting stops a collection; its end makes the arrow usable again
    if type(OpenAllMail.StartOpening) == "function" then
        hooksecurefunc(OpenAllMail, "StartOpening", function()
            ns.Stop("openAll")
            ns.RefreshButton()
        end)
    end
    if type(OpenAllMail.StopOpening) == "function" then
        hooksecurefunc(OpenAllMail, "StopOpening", ns.RefreshButton)
    end
    -- the inbox hiding (the mailbox closing, the Send Mail tab) stops a collection
    InboxFrame:HookScript("OnHide", function()
        if MailFrame and MailFrame:IsShown() then
            ns.Stop("inbox")
        else
            ns.Stop("closed")
        end
    end)
    -- the selection's checkboxes on the inbox rows (Selection.lua)
    if ns.HookSelection then
        ns.HookSelection()
    end
    -- the colors of those rows, and the recipient list on Send Mail
    if ns.HookRowColors then
        ns.HookRowColors()
    end
    if ns.HookRecipients then
        ns.HookRecipients()
    end
    -- the subject of a mail that sends only gold
    if ns.HookGoldSubject then
        ns.HookGoldSubject()
    end
    ns.RefreshButton()
end
