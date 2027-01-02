local _, FM = ...

-- Settings > About, "Realms": what is saved of each realm and faction, its size and when it was last written, and a button
-- that deletes its market data and logs, asked first (FRV-881; core/OtherRealms.lua deletes). The rows are as many as there
-- are realms when the page is built, and one more for a neutral Auction House first read afterwards
-- (what the files of ui/settings/ share: its first one, Texts.lua)

local ipairs = ipairs
local math_max = math.max

local SP = FM.SettingsParts
local CONTENT_W, GROUP_X = SP.CONTENT_W, SP.GROUP_X

local ROW_H = 34
local BUTTON_W = 150
local TITLE = "Delete this realm's market data"

local rows = {}
local ask -- the question's frame: text, realm, delete, cancel

---------------------------------------------------------------- the question

local BOX_W, BOX_H = 460, 210

local function CreateQuestion(page)
    local f = CreateFrame("Frame", nil, page)
    f:Hide()
    f:SetAllPoints(page)
    f:SetFrameLevel(page:GetFrameLevel() + 100) -- over every control of the page, which waits under it
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function() end) -- guide: none, the page under the question does not scroll
    f:SetScript("OnHide", function(self) self:Hide() end) -- the settings closed: gone when they open again
    local shade = f:CreateTexture(nil, "BACKGROUND")
    shade:SetAllPoints(f)
    shade:SetColorTexture(0, 0, 0, 0.6)
    local box = CreateFrame("Frame", nil, f, "TooltipBackdropTemplate")
    box:SetSize(BOX_W, BOX_H)
    box:SetPoint("TOP", f, "TOP", 0, -130)
    if FM.OpaqueBack then FM.OpaqueBack(box) end
    local title = box:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOPLEFT", box, "TOPLEFT", 18, -16)
    title:SetText(TITLE .. "?")
    f.text = box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    f.text:SetPoint("TOPLEFT", box, "TOPLEFT", 18, -40)
    f.text:SetWidth(BOX_W - 36)
    f.text:SetJustifyH("LEFT")
    f.delete = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
    f.delete:SetSize(100, 22)
    f.delete:SetPoint("BOTTOMRIGHT", box, "BOTTOM", -6, 14)
    f.delete:SetText("Delete")
    f.delete:SetScript("OnClick", function()
        local realm = f.realm
        f:Hide()
        if FM.DeleteRealmData(realm.key) then
            if FM.RefreshTable then FM.RefreshTable() end
            SP.Refresh()
        end
    end)
    f.cancel = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
    f.cancel:SetSize(100, 22)
    f.cancel:SetPoint("BOTTOMLEFT", box, "BOTTOM", 6, 14)
    f.cancel:SetText("Cancel")
    f.cancel:SetScript("OnClick", function() f:Hide() end)
    return f
end

local function Ask(realm)
    ask = ask or CreateQuestion(SP.page)
    ask.realm = realm
    ask.text:SetText(FM.COLOR.ORANGE .. realm.label .. "|r\n\n" .. FM.WipeText(realm) .. "\n\n" .. FM.COLOR.ORANGE .. "There is no undo.|r")
    ask:Show()
end

-- The question's frame, nil until it was asked, and the rows (the tests)
function FM.RealmQuestion() return ask, rows end

---------------------------------------------------------------- the rows

local function Row(g)
    local row = {}
    row.label = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.label:SetPoint("TOPLEFT", g.box, "TOPLEFT", 16, g.y - 2)
    row.info = g.box:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    row.info:SetPoint("TOPLEFT", g.box, "TOPLEFT", 16, g.y - 16)
    for _, text in ipairs({ row.label, row.info }) do
        text:SetWidth(CONTENT_W - 2 * GROUP_X - BUTTON_W - 40)
        text:SetJustifyH("LEFT")
        if text.SetWordWrap then text:SetWordWrap(false) end
    end
    row.button = CreateFrame("Button", nil, g.box, "UIPanelButtonTemplate")
    row.button:SetSize(BUTTON_W, 22)
    row.button:SetPoint("TOPRIGHT", g.box, "TOPRIGHT", -14, g.y - 4)
    row.button:SetText("Delete market data...")
    row.button:SetScript("OnClick", function() Ask(row.realm) end)
    row.button:SetScript("OnEnter", function(self)
        SP.ShowTip(self, nil, TITLE, row.realm and (row.realm.holds and FM.WipeText(row.realm) .. " Asks first."
            or "Nothing is left to delete: only its characters and settings are saved."))
    end)
    row.button:SetScript("OnLeave", SP.HideTip)
    if row.button.SetMotionScriptsWhileDisabled then row.button:SetMotionScriptsWhileDisabled(true) end
    return row
end

-- The rows as the saved data is now; size: as measured (core/SavedSize.lua), nil before that. More realms than rows: the
-- last row says so
function SP.ShowRealms(size)
    if not (rows[1] and FM.SavedRealms) then return end
    local realms = FM.SavedRealms()
    for i, row in ipairs(rows) do
        local realm = realms[i]
        local more = i == #rows and #realms > #rows
        row.realm = not more and realm or nil
        row.label:SetText(more and (#realms - #rows + 1) .. " more, listed after the next /reload" or realm and realm.label or "")
        row.info:SetText(row.realm and FM.SavedRealmText(realm, size) or "")
        row.button:SetShown(row.realm ~= nil)
        row.button:SetEnabled(row.realm ~= nil and realm.holds)
    end
end

-- The group of the About tab
function SP.RealmRows(tab)
    local g = SP.Group(tab, "Realms")
    SP.Text(g, "What is saved of each realm and faction. Its detailed price records older than " .. FM.LIMITS.detailHours
        .. " hours go into daily lines at every login, also those of the realms you do not play now.")
    local top, n = g.y, FM.SavedRealms and #FM.SavedRealms() or 0
    local buttons = {}
    for i = 1, math_max(n, 1) + 1 do
        rows[i] = Row(g)
        buttons[i] = rows[i].button
        g.y = g.y - ROW_H
    end
    SP.Index(g, { label = TITLE, tip = FM.WipeText and FM.WipeText(), controls = buttons, y = top, high = ROW_H * #rows })
    SP.EndGroup(g)
end
