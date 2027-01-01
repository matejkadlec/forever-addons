local _, ns = ...

-- The "#" button left of Open All (FRV-1247): its menu collects from the mail what a pick of Forever Free Market still needs
-- ("Collect items for Devilsaur Leggings (5)", mode "pick"; CorePick.lua chooses the attachments, Collect.lua takes them).
-- Without that AddOn the button is greyed and only its tooltip says why: a click then does nothing at all. Like the arrow it is
-- the AddOn's own child of Open All, nothing of Blizzard's is moved or written to
local L = ns.L
local S = ns.shared

local ipairs = ipairs
local type = type
local math_min = math.min
local string_format = string.format
local CreateFrame = CreateFrame

local BUTTON_NAME = "ForeverEnhancedMailboxPickButton"
local BUTTON_SIZE = 22
-- Needs an entry's tooltip lists at most
local TOOLTIP_NEEDS = 12
local TEXTURES = {
    normal = "Interface\\Buttons\\UI-SquareButton-Up",
    pushed = "Interface\\Buttons\\UI-SquareButton-Down",
    disabled = "Interface\\Buttons\\UI-SquareButton-Disabled"
}
local HIGHLIGHT = "Interface\\Buttons\\UI-Common-MouseHilight"

-- Why there are no picks to collect for (Picks.lua: ns.PicksBlocked): the button's tooltip, and behind "Failed to" for
-- /fem pick
local BLOCKED = {
    missing = { tip = L.PICK_TIP_MISSING, err = L.PICK_ERROR_MISSING },
    disabled = { tip = L.PICK_TIP_DISABLED, err = L.PICK_TIP_DISABLED },
    unloaded = { tip = L.PICK_TIP_UNLOADED, err = L.PICK_TIP_UNLOADED },
    old = { tip = L.PICK_TIP_OLD, err = L.PICK_TIP_OLD },
    off = { tip = L.PICK_TIP_OFF, err = L.PICK_TIP_OFF },
    empty = { tip = L.PICK_TIP_EMPTY, err = L.PICK_TIP_EMPTY },
    none = { tip = L.PICK_TIP_NONE, err = L.PICK_TIP_NONE }
}

local button

--------------------------------------------------------------------------------
-- Starting a collection for a pick
--------------------------------------------------------------------------------

-- The collection that started by itself gives way, as at a click on the button, but not while its take waits for an answer:
-- this one could not start then, and nothing would be collected at all
local function Begin(pick)
    if S.run and S.run.auto then
        if ns.CommandPending() then
            ns.PrintError(L.ERROR_START_PENDING)
            return
        end
        ns.Stop("stopped")
    end
    ns.Start("pick", pick)
end

-- Collect for the pick of a number in Free Market's list, or for all (rank nil). itemID: the pick the menu showed there. What
-- it needs is asked now: the bags may have changed since the menu opened
function ns.StartPick(rank, itemID)
    local blocked = BLOCKED[ns.PicksBlocked() or ""]
    if blocked then
        ns.PrintError(string_format(L.ERROR_START_PICK, blocked.err))
        return
    end
    local picks = ns.ReadPicks()
    if #picks == 0 then
        ns.PrintError(string_format(L.ERROR_START_PICK, L.PICK_TIP_NONE))
        return
    end
    if not rank then
        Begin(ns.NewPick(picks, true))
        return
    end
    for _, pick in ipairs(picks) do
        if itemID and pick.itemID == itemID or not itemID and pick.rank == rank then
            Begin(ns.NewPick({ pick }))
            return
        end
    end
    ns.PrintError(string_format(L.ERROR_START_PICK, string_format(L.PICK_ERROR_GONE, rank)))
end

--------------------------------------------------------------------------------
-- The menu
--------------------------------------------------------------------------------

-- A pick's name in the color of its quality
local function ColoredName(pick)
    local color = type(ITEM_QUALITY_COLORS) == "table" and type(pick.quality) == "number" and ITEM_QUALITY_COLORS[pick.quality]
    return color and type(color.hex) == "string" and color.hex .. pick.name .. "|r" or pick.name
end

-- "9 items", "nothing waiting"
local function WaitingText(amount)
    return amount > 0 and amount .. " " .. (amount == 1 and L.ITEM or L.ITEMS) or L.PICK_NOTHING_WAITING
end

-- An entry's tooltip: what of each need is in the mail. All of it white, a part of it orange, none of it grey
local function FillTooltip(tooltip, title, needs)
    tooltip:SetText(title)
    for i = 1, math_min(#needs, TOOLTIP_NEEDS) do
        local need = needs[i]
        if need.there >= need.count then
            tooltip:AddLine(string_format(L.PICK_NEED_ALL, need.name, need.there, need.count), 1, 1, 1)
        elseif need.there > 0 then
            tooltip:AddLine(string_format(L.PICK_NEED_PART, need.name, need.there, need.count), 1, 0.5, 0.25)
        else
            tooltip:AddLine(string_format(L.PICK_NEED_PART, need.name, need.there, need.count), 0.6, 0.6, 0.6)
        end
    end
    if #needs > TOOLTIP_NEEDS then
        tooltip:AddLine(string_format(L.PICK_NEED_MORE, #needs - TOOLTIP_NEEDS), 0.6, 0.6, 0.6)
    end
    if #needs == 0 then
        tooltip:AddLine(L.PICK_NEED_NONE, 1, 1, 1)
    end
end

-- What the menu shows: { entries = { { text, title, amount, needs, rank, itemID }, ... }, all = amount }, the picks something
-- waits for first, in the order of Free Market's list, then the others
local function Entries()
    local picks = ns.ReadPicks()
    local every = ns.NewPick(picks, true)
    local snapshot = ns.ReadInbox(false, every)
    local entries, rest = {}, {}
    for _, pick in ipairs(picks) do
        local one = ns.NewPick({ pick })
        local amount = ns.Waiting(snapshot, "pick", ns.PickLook(one)).amount
        local list = amount > 0 and entries or rest
        list[#list + 1] = {
            text = string_format(L.PICK_ENTRY, pick.rank, ColoredName(pick), pick.amount, WaitingText(amount)),
            title = ColoredName(pick), amount = amount, needs = ns.PickInMail(snapshot, one), rank = pick.rank, itemID = pick.itemID
        }
    end
    local all = #entries > 0 and ns.Waiting(snapshot, "pick", ns.PickLook(every)).amount or 0
    for _, entry in ipairs(rest) do
        entries[#entries + 1] = entry
    end
    return { entries = entries, all = all, needs = ns.PickInMail(snapshot, every), none = #picks == 0 }
end

-- The menu: Collect items for all picks, one entry per pick (greyed when nothing waits for it), then Settings
function ns.ShowPickMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    local shown = Entries()
    MenuUtil.CreateContextMenu(owner, function(_, root)
        local function Add(text, title, needs, amount, Click)
            local element = root:CreateButton(text, Click)
            element:SetEnabled(amount > 0)
            element:SetTooltip(function(tooltip)
                FillTooltip(tooltip, title, needs)
            end)
        end
        if shown.all > 0 then
            Add(string_format(L.PICK_ENTRY_ALL, WaitingText(shown.all)), L.PICK_ENTRY_ALL_TITLE, shown.needs, shown.all, function()
                ns.StartPick()
            end)
            root:CreateDivider()
            for _, entry in ipairs(shown.entries) do
                Add(entry.text, entry.title, entry.needs, entry.amount, function()
                    ns.StartPick(entry.rank, entry.itemID)
                end)
            end
        else
            root:CreateButton(shown.none and L.PICK_TIP_NONE or L.PICK_MENU_NONE, function() end):SetEnabled(false)
        end
        root:CreateDivider()
        root:CreateButton(L.MENU_SETTINGS, function()
            if ns.OpenSettings then
                ns.OpenSettings()
            end
        end)
    end)
end

--------------------------------------------------------------------------------
-- The button
--------------------------------------------------------------------------------

-- Why the button cannot be used now, as a line for its tooltip, nil when it can. The collection that started by itself when the
-- mailbox opened does not hold it: a click stops that one
local function BlockedText()
    local why = ns.PicksBlocked()
    if why then
        return BLOCKED[why].tip
    elseif ns.OpenAllRunning() then
        return L.ARROW_OPEN_ALL
    elseif ns.IsClearing() then
        return L.PICK_TIP_LETTERS
    elseif S.run and not S.run.auto then
        return L.PICK_TIP_RUNNING
    end
    return nil
end

local function ShowTooltip(self)
    if not GameTooltip then
        return
    end
    local blocked = BlockedText()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(L.PICK_TITLE)
    if blocked then
        GameTooltip:AddLine(blocked, 1, 0.82, 0, true)
    else
        GameTooltip:AddLine(L.PICK_TEXT, 1, 1, 1, true)
        if S.run then
            GameTooltip:AddLine(L.PICK_TIP_AUTO, 1, 0.82, 0, true)
        end
    end
    GameTooltip:Show()
end

-- Show or hide the button and grey it while it cannot be used. Switched off it asks nothing of any AddOn
function ns.RefreshPickButton()
    if not button then
        return
    end
    local on = ns.IsEnabled() and ns.GetDB().pickButton
    button:SetShown(on)
    if not on then
        return
    end
    button:SetEnabled(BlockedText() == nil)
    if GameTooltip and GameTooltip:IsOwned(button) then
        ShowTooltip(button)
    end
end

-- A click: the menu; the collection that started by itself stops first, one that is still to start in this visit does not
local function OnClick(self)
    if BlockedText() then
        ns.RefreshPickButton()
        return
    end
    if S.run then
        ns.Stop("stopped")
    end
    S.auto = nil
    ns.ShowPickMenu(self)
end

-- The same size and distance as the arrow on Open All's other side. Its tooltip shows while it is greyed too
function ns.HookPickButton()
    if button then
        return
    end
    button = CreateFrame("Button", BUTTON_NAME, OpenAllMail)
    button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
    button:SetPoint("RIGHT", OpenAllMail, "LEFT", -1, 0)
    button:SetNormalTexture(TEXTURES.normal)
    button:SetPushedTexture(TEXTURES.pushed)
    button:SetDisabledTexture(TEXTURES.disabled)
    button:SetHighlightTexture(HIGHLIGHT, "ADD")
    button:SetNormalFontObject("GameFontNormalLarge")
    button:SetDisabledFontObject("GameFontDisableLarge")
    button:SetText("#")
    button:SetMotionScriptsWhileDisabled(true)
    button:SetScript("OnClick", OnClick)
    button:SetScript("OnEnter", function(self)
        -- (a plan may have come since the last look)
        ns.RefreshPickButton()
        ShowTooltip(self)
    end)
    button:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    button:SetScript("OnShow", ns.RefreshPickButton)
end
