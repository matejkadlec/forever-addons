local _, ns = ...

-- The selection of mails (FRV-352): a checkbox on each of the inbox's 7 rows (Blizzard's MailItem1 to MailItem7).
-- The checkboxes are AddOn frames of their own, children of a layer of the AddOn's over the inbox and anchored to the
-- rows: nothing is written onto a Blizzard frame and no Blizzard script is replaced. They are painted again after
-- every inbox update and page turn (hooksecurefunc on InboxFrame's Update, which Blizzard's MailFrame calls at
-- MAIL_INBOX_UPDATE and at each page turn). The selection follows a mail by its identity (CoreSelection.lua: ns.Identity,
-- ns.PruneSelection), not by its index, and is cleared when the mailbox closes. Collect selected
-- (Collect.lua, mode "selected") takes everything in those mails. "Show the selection boxes on the mail
-- rows" off hides the boxes and empties the selection (FRV-593).

local L = ns.L

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local string_format = string.format
local table_remove = table.remove
local CreateFrame = CreateFrame

-- The rows of one inbox page (INBOXITEMS_TO_DISPLAY in Blizzard's MailFrame.lua)
local ROWS = 7
local BOX_SIZE = 22
local BOX_PREFIX = "ForeverEnhancedMailboxSelect"

-- Why a checkbox cannot be ticked (CoreSelection.lua: ns.SelectBlock)
local BLOCK_TEXTS = {
    cod = L.SELECT_COD,
    gm = L.SELECT_GM,
    unread = L.SELECT_UNREAD,
    empty = L.SELECT_EMPTY
}

-- The selected mails in the order they were ticked: identities (CoreSelection.lua: ns.Identity)
local selection = {}
-- The checkboxes, one per row
local boxes = {}
local hooked = false

-- The selection itself (a run of Collect selected keeps it in step with the mails it takes from)
function ns.GetSelection()
    return selection
end

-- The checkboxes show while the AddOn and their setting are on, the inbox is on screen and no run goes
local function Showing()
    return ns.IsEnabled() and ns.GetDB().selectBoxes and ns.InboxOpen() and not ns.IsRunning()
end

-- Match the selection to the inbox now (headers only): an entry whose mail left, changed or was emptied drops out.
-- Not during a run (it keeps the selection in step itself), and not on a list in transit (no mail shown while the
-- server holds some). Returns the inbox read, or nil outside the inbox or during a run
local function Prune()
    if ns.IsRunning() or not ns.InboxOpen() then
        return nil
    end
    local snapshot = ns.ReadInbox(true)
    ns.MatchInbox(selection, snapshot)
    return snapshot
end

-- The number of selected mails (the menu's "Collect selected (N)"), matched to the inbox first
function ns.SelectedCount()
    Prune()
    return #selection
end

-- The mail index of a row (the field Blizzard's InboxMixin:Update sets on MailItem<i>Button, only read); nil for an
-- empty row
local function RowIndex(i)
    local button = _G["MailItem" .. i .. "Button"]
    if not (button and button:IsShown()) then
        return nil
    end
    local index = button.index
    if ns.IsSecret(index) or type(index) ~= "number" then
        return nil
    end
    return index
end

-- A checkbox's tooltip: what a tick does, or why it cannot be ticked
local function ShowBoxTooltip(box)
    if not GameTooltip then
        return
    end
    GameTooltip:SetOwner(box, "ANCHOR_RIGHT")
    GameTooltip:SetText(L.SELECT_TITLE)
    if box.block then
        GameTooltip:AddLine(BLOCK_TEXTS[box.block] or L.SELECT_UNREAD, 1, 0.5, 0.25, true)
    else
        GameTooltip:AddLine(box:GetChecked() and L.SELECT_ON or L.SELECT_OFF, 1, 1, 1, true)
    end
    GameTooltip:Show()
end

-- Take every entry out of the selection
local function Empty()
    for i = #selection, 1, -1 do
        selection[i] = nil
    end
end

-- Paint the checkboxes: shown on the rows that hold a mail, ticked for a selected one, greyed (with the reason in the
-- tooltip) on a COD, GM, unreadable or empty mail; hidden with the AddOn or their setting off, the inbox hidden and
-- during a run
function ns.RefreshSelection()
    if not hooked then
        return
    end
    -- without the boxes nobody could see or change a selection (a run that goes on keeps its own until it ends)
    if not (ns.GetDB().selectBoxes or ns.IsRunning()) then
        Empty()
    end
    local snapshot = Showing() and Prune() or nil
    for i, box in ipairs(boxes) do
        local index = snapshot and RowIndex(i)
        local mail = index and snapshot.mails[index]
        if mail then
            local block = ns.SelectBlock(mail)
            box.index, box.block = index, block
            box:SetChecked(type(mail.selected) == "table")
            box:SetEnabled(block == nil)
            box:SetAlpha(block and 0.4 or 1)
            box:Show()
        else
            box.index, box.block = nil, nil
            box:SetChecked(false)
            box:Hide()
        end
        if GameTooltip and GameTooltip:IsOwned(box) then
            if box:IsShown() then
                ShowBoxTooltip(box)
            else
                GameTooltip:Hide()
            end
        end
    end
end

-- Empty the selection (/fem clear, Clear selection, the mailbox closing); the number of mails it held
function ns.ClearSelection()
    local count = #selection
    Empty()
    ns.RefreshSelection()
    return count
end

-- A click on a row's checkbox: the mail of that row, read again, is selected or unselected (never one that cannot be
-- selected); the boxes are painted again either way
local function Toggle(box)
    local index = box.index
    local snapshot = index and Showing() and Prune()
    local mail = snapshot and snapshot.mails[index]
    if mail and ns.SelectBlock(mail) == nil then
        if type(mail.selected) == "table" then
            for i, entry in ipairs(selection) do
                if entry == mail.selected then
                    table_remove(selection, i)
                    break
                end
            end
        else
            selection[#selection + 1] = ns.Identity(mail)
        end
    end
    ns.RefreshSelection()
end

-- The checkboxes: a layer of the AddOn's over the inbox (a child of InboxFrame, so it hides with the inbox), one box
-- in the bottom right corner of each row, below the row's days left and right of its icon (none of the row's controls
-- is covered)
local function CreateBoxes()
    local layer = CreateFrame("Frame", nil, InboxFrame)
    layer:SetAllPoints(InboxFrame)
    layer:SetFrameLevel(InboxFrame:GetFrameLevel() + 10)
    for i = 1, ROWS do
        local row = _G["MailItem" .. i]
        if row then
            local box = CreateFrame("CheckButton", BOX_PREFIX .. i, layer, "UICheckButtonArtTemplate")
            box:SetSize(BOX_SIZE, BOX_SIZE)
            box:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -2, 2)
            -- a greyed box still shows why in its tooltip
            box:SetMotionScriptsWhileDisabled(true)
            box:SetScript("OnClick", Toggle)
            box:SetScript("OnEnter", ShowBoxTooltip)
            box:SetScript("OnLeave", function()
                if GameTooltip then
                    GameTooltip:Hide()
                end
            end)
            box:Hide()
            boxes[#boxes + 1] = box
        end
    end
end

-- Hook the inbox once it exists (from ns.HookMailFrame): the boxes, and a repaint after Blizzard's InboxFrame:Update
-- (every inbox update and page turn) and when the inbox shows again (back from the Send Mail tab)
function ns.HookSelection()
    if hooked or not (InboxFrame and type(InboxFrame.Update) == "function") then
        return
    end
    hooked = true
    CreateBoxes()
    hooksecurefunc(InboxFrame, "Update", ns.RefreshSelection)
    InboxFrame:HookScript("OnShow", ns.RefreshSelection)
    ns.RefreshSelection()
end

-- The selection as lines of /fem debug: each entry and the mail it matches now (the selection is not changed)
function ns.SelectionLines(snapshot)
    local lines = { string_format("selection: %d %s", #selection, #selection == 1 and L.MAIL or L.MAILS) }
    local indexOf = {}
    for mail, entry in pairs(ns.MatchSelection(selection, snapshot.mails)) do
        indexOf[entry] = mail.index
    end
    for n, entry in ipairs(selection) do
        lines[#lines + 1] = string_format("  %d. %s | %s | money %s | %d items | %s days left | %s", n,
            tostring(entry.sender), tostring(entry.subject), ns.FormatMoney(entry.money), entry.itemCount or 0,
            tostring(entry.daysLeft), indexOf[entry] and ("mail " .. indexOf[entry]) or "no mail matches")
    end
    return lines
end
