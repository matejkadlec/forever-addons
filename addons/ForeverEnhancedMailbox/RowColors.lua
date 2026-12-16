local _, ns = ...

-- The background color of the inbox's rows by the days the mail has left (FRV-657; Core.lua: ns.RowBand): dark green,
-- orange under the warning threshold, red under one day. Each of Blizzard's 7 rows (MailItem1 to MailItem7) gets one
-- texture of the AddOn's, under the row's own art and texts; nothing of Blizzard's is changed and no field is written
-- onto a row. The colors are painted again after every inbox update and page turn (hooksecurefunc on InboxFrame's
-- Update), when the inbox shows and when a setting changes.

local _G = _G
local pairs = pairs
local type = type

-- The rows of one inbox page (INBOXITEMS_TO_DISPLAY in Blizzard's MailFrame.lua)
local ROWS = 7
-- Dark enough for Blizzard's gold, white, grey, green and red row texts on the parchment
local COLORS = {
    green = { 0.05, 0.22, 0.07, 0.88 },
    orange = { 0.40, 0.19, 0.00, 0.88 },
    red = { 0.30, 0.02, 0.02, 0.88 }
}

-- [row number] = its texture
local textures = {}
local hooked = false

-- The days left of the mail a row shows (the index Blizzard set on its button, only read), nil for an empty row and
-- for a secret value
local function RowDaysLeft(i)
    local button = _G["MailItem" .. i .. "Button"]
    if not (button and button:IsShown()) then
        return nil
    end
    local index = button.index
    if ns.IsSecret(index) or type(index) ~= "number" then
        return nil
    end
    local _, _, _, _, _, _, daysLeft = GetInboxHeaderInfo(index)
    if ns.IsSecret(daysLeft) or type(daysLeft) ~= "number" then
        return nil
    end
    return daysLeft
end

-- Paint every row: its color, or none (no mail, the setting or the AddOn off, a row that is not expiring while only
-- those are colored)
function ns.RefreshRowColors()
    local on = ns.IsEnabled()
    for i, texture in pairs(textures) do
        local daysLeft = on and RowDaysLeft(i)
        local color = daysLeft and COLORS[ns.RowBand(daysLeft, ns.GetDB())]
        if color then
            texture:SetColorTexture(color[1], color[2], color[3], color[4])
            texture:Show()
        else
            texture:Hide()
        end
    end
end

-- The textures and the hooks, once the inbox exists (from ns.HookMailFrame)
function ns.HookRowColors()
    if hooked or not (InboxFrame and type(InboxFrame.Update) == "function") then
        return
    end
    hooked = true
    for i = 1, ROWS do
        local row = _G["MailItem" .. i]
        if row then
            -- the lowest sublevel: the row's border, its separator line and its texts stay on top
            local texture = row:CreateTexture(nil, "BACKGROUND", nil, -8)
            texture:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
            -- the 2 px separator at the bottom of a row stays free
            texture:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 2)
            texture:Hide()
            textures[i] = texture
        end
    end
    hooksecurefunc(InboxFrame, "Update", ns.RefreshRowColors)
    InboxFrame:HookScript("OnShow", ns.RefreshRowColors)
    ns.RefreshRowColors()
end
