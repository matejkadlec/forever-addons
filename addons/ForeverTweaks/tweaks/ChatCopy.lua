local _, FTW = ...

-- Copy text from the chat (FRV-1113), after WarmaneChatCopy: a click on a channel's name puts that line into a small
-- window as plain text, /ftw copy and a key open it with every line the chat window holds.
-- The chat itself is only read. The game opens the chat input on a click on a channel's name, and closing that input
-- again from an AddOn would taint it (messages could no longer be sent while the chat is locked). So the click never
-- gets there: while the mouse is over a channel's name, an invisible button of ours lies on that name and takes the left
-- click. For the same reason the window never takes the cursor away from a chat input that has it.

local type = type
local tostring = tostring
local string_format = string.format
local table_concat = table.concat

local WINDOW_NAME = "ForeverTweaksChatCopy"
local WINDOW_WIDTH, WINDOW_HEIGHT = 560, 300
local HIDDEN_LINE = "(hidden by the game)" -- in place of a line the client keeps secret

local window, box        -- the copy window and its edit box, made at the first use
local catcher            -- the invisible button over a channel's name
local namesSeen, namesClicked = 0, 0 -- for /ftw debug

--------------------------------------------------------------------------------
-- A chat line as plain text
--------------------------------------------------------------------------------

-- What each code stands for that only starts or ends something and shows nothing itself
local EMPTY_CODES = { r = true, R = true, h = true, W = true, w = true }
-- Codes with their data up to where the shown text goes on
local DATA_CODES = {
    c = { "^|c%x%x%x%x%x%x%x%x", "^|cn[%w_]-:" },
    C = { "^|C%x%x%x%x%x%x%x%x" },
    H = { "^|H.-|h" },
    T = { "^|T.-|t" },
    A = { "^|A.-|a" }
}

local function FindEnd(text, patterns, at)
    for i = 1, #patterns do
        local _, last = text:find(patterns[i], at)
        if last then
            return last
        end
    end
    return nil
end

-- The form of "|4one:many;" for the last number of the text before it
local function PickPlural(before, forms)
    local one, many = forms:match("^([^:]*):([^:]*)")
    if not one then
        return forms
    end
    local number = before:match("(%d[%d.,]*)%D*$")
    return number and tonumber((number:gsub("[.,]", ""))) == 1 and one or many
end

-- The text a chat line shows, without colors, links and textures. It is written for an edit box, which reads the same
-- codes: a "|" the chat shows stays "||", and a Battle.net name (|K...|k), which only the game can write out, stays as it is
function FTW.ToPlainText(text)
    if issecretvalue(text) then
        return HIDDEN_LINE
    end
    if text == nil then
        return ""
    end
    text = tostring(text)
    local out, position = {}, 1
    while true do
        local at = text:find("|", position, true)
        if not at then
            out[#out + 1] = text:sub(position)
            return table_concat(out)
        end
        out[#out + 1] = text:sub(position, at - 1)
        local code = text:sub(at + 1, at + 1)
        local last
        if code == "|" then
            out[#out + 1] = "||"
            last = at + 1
        elseif code == "n" then
            out[#out + 1] = "\n"
            last = at + 1
        elseif EMPTY_CODES[code] then
            last = at + 1
        elseif DATA_CODES[code] then
            last = FindEnd(text, DATA_CODES[code], at)
        elseif code == "K" then
            local _, stop = text:find("^|K.-|k", at)
            if stop then
                out[#out + 1] = text:sub(at, stop)
                last = stop
            end
        elseif code == "4" then
            local _, stop, forms = text:find("^|4([^;]*);", at)
            if stop then
                -- the form is read on like the rest, it may hold codes of its own
                text = PickPlural(table_concat(out), forms) .. text:sub(stop + 1)
                last = 0
            end
        end
        if last then
            position = last + 1
        else
            -- no code the game knows: the character itself
            out[#out + 1] = "||"
            position = at + 1
        end
    end
end

-- The window's text with one more line under it
function FTW.AppendLine(text, line)
    if text == nil or text == "" then
        return line
    end
    return text .. "\n" .. line
end

-- Every line a chat window still holds as plain text, the oldest first
function FTW.ReadChatLines(chatFrame)
    local lines = {}
    for i = 1, chatFrame:GetNumMessages() do
        lines[i] = FTW.ToPlainText((chatFrame:GetMessageInfo(i)))
    end
    return table_concat(lines, "\n")
end

--------------------------------------------------------------------------------
-- The copy window
--------------------------------------------------------------------------------

-- Whether the player types in a chat input right now
local function IsChatInputFocused()
    local editBox = ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow()
    return editBox and editBox.HasFocus and editBox:HasFocus() or false
end

-- Select the whole text for Ctrl+C. On the next frame: /ftw copy runs while the chat input still has the cursor, and a
-- key binding's own letter would land in the box
local function SelectText()
    C_Timer.After(0, function()
        if not window:IsShown() then
            return
        end
        if not IsChatInputFocused() then
            box:SetFocus()
        end
        box:HighlightText()
    end)
end

local function BuildWindow()
    window = CreateFrame("Frame", WINDOW_NAME, UIParent, "BasicFrameTemplateWithInset")
    window:SetSize(WINDOW_WIDTH, WINDOW_HEIGHT)
    window:SetFrameStrata("HIGH")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:SetDontSavePosition(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        FTW.GetSaved().chatCopyWindow = { point = point, relPoint = relPoint, x = x, y = y }
    end)
    tinsert(UISpecialFrames, WINDOW_NAME)

    -- one place for all characters
    local place = FTW.GetSaved().chatCopyWindow
    if place then
        window:SetPoint(place.point, UIParent, place.relPoint, place.x, place.y)
    else
        window:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end

    local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", window, "TOP", 0, -6)
    title:SetText("Chat copy")

    local scroll = CreateFrame("ScrollFrame", nil, window, "InputScrollFrameTemplate")
    scroll:SetSize(WINDOW_WIDTH - 48, WINDOW_HEIGHT - 86)
    scroll:SetPoint("TOPLEFT", window, "TOPLEFT", 24, -38)
    if scroll.CharCount then
        scroll.CharCount:Hide()
    end
    box = scroll.EditBox
    box:SetWidth(WINDOW_WIDTH - 70)
    box:SetFontObject("ChatFontNormal")
    box:SetAutoFocus(false)
    box:HookScript("OnEscapePressed", function()
        window:Hide()
    end)

    local clear = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    clear:SetSize(90, 24)
    clear:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -14, 12)
    clear:SetText("Clear")
    clear:SetScript("OnClick", function()
        box:SetText("")
    end)
    window.clear = clear

    local hint = window:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hint:SetPoint("LEFT", window, "BOTTOMLEFT", 20, 24)
    hint:SetText("Ctrl+C copies the selected text, Ctrl+A selects all of it.")
    window:Hide()
end

-- Show the window with this text, scrolled to its end
local function ShowText(text)
    window:Show()
    window:Raise()
    box:SetText(text)
    box:SetCursorPosition(#text)
    SelectText()
end

-- Put one chat line into the window: under the lines it shows, or as the first one when it was closed
local function CopyLine(line)
    if not window then
        BuildWindow()
    end
    ShowText(FTW.AppendLine(window:IsShown() and box:GetText() or "", FTW.ToPlainText(line)))
end

-- Whether text can be copied from the chat now, else why not. A chat that the anonymous mode hides stays hidden
local function CanCopy()
    if not FTW.IsAddonEnabled() then
        return false, string_format("%s is disabled, chat copy works after %s on.", FTW.ADDON_FULL_NAME, FTW.SLASH_COMMAND)
    elseif not FTW.GetSettings().chatCopy then
        return false, string_format("Chat copy is off, %s copy on turns it on.", FTW.SLASH_COMMAND)
    elseif FTW.IsChatHidden() then
        return false, "The anonymous mode hides the chat, nothing can be copied from it."
    end
    return true
end

-- /ftw copy and the key binding: every line of the selected chat window
function FTW.OpenChatCopy()
    local canCopy, reason = CanCopy()
    if not canCopy then
        FTW.Print(reason)
        return
    end
    local chatFrame = SELECTED_CHAT_FRAME
    if not (chatFrame and chatFrame:IsShown()) then
        chatFrame = DEFAULT_CHAT_FRAME
    end
    if not window then
        BuildWindow()
    end
    ShowText(FTW.ReadChatLines(chatFrame))
end

--------------------------------------------------------------------------------
-- The click on a channel's name
--------------------------------------------------------------------------------

local function IsClickOn()
    return CanCopy() and FTW.GetSettings().chatCopyClick
end

local function IsAnySecret(...)
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then
            return true
        end
    end
    return false
end

-- Whether the chat still shows the caught line where the button lies: a new message moves the lines
local function IsLineInPlace()
    local region = catcher.region
    local text, bottom, isVisible = region:GetText(), region:GetBottom(), region:IsVisible()
    return not IsAnySecret(text, bottom, isVisible) and isVisible and text == catcher.line and bottom == catcher.bottom
end

local function OnCatcherUpdate(self)
    if IsMouseButtonDown("LeftButton") then
        -- a click under way keeps the line it began on
        return
    end
    if not self:IsMouseOver() or not IsLineInPlace() then
        self:Hide()
        return
    end
    -- a click with Shift, Ctrl or Alt held is the game's
    local isTaking = not IsModifierKeyDown()
    if isTaking ~= self.isTaking then
        self.isTaking = isTaking
        self:EnableMouse(isTaking)
    end
end

-- The button lets every other mouse button through to the chat, which can only be set out of combat
local function CreateCatcher()
    if catcher or InCombatLockdown() then
        return
    end
    catcher = CreateFrame("Button", nil, UIParent)
    catcher:Hide()
    catcher:RegisterForClicks("LeftButtonUp")
    catcher:SetPassThroughButtons("RightButton", "MiddleButton", "Button4", "Button5")
    catcher.isTaking = true
    catcher:SetScript("OnUpdate", OnCatcherUpdate)
    catcher:SetScript("OnClick", function(self)
        namesClicked = namesClicked + 1
        self:Hide()
        CopyLine(self.line)
    end)
end

-- The mouse came over a link in a chat window: left, bottom, width and height are the link's in its line (region)
local function OnChatLinkEnter(_, chatFrame, link, _, region, left, bottom, width, height)
    if not catcher or IsAnySecret(link, left, bottom, width, height) then
        return
    end
    if type(link) ~= "string" or not link:find("^channel:") or not (region and region.GetText) or not IsClickOn() then
        return
    end
    local line, regionLeft, regionBottom = region:GetText(), region:GetLeft(), region:GetBottom()
    -- a hidden line below this one makes its place a secret too: that click stays the game's
    if IsAnySecret(line, regionLeft, regionBottom) or not (line and regionLeft and regionBottom) then
        return
    end
    namesSeen = namesSeen + 1
    catcher.region, catcher.line, catcher.bottom = region, line, regionBottom
    local scale = region:GetEffectiveScale() / UIParent:GetEffectiveScale()
    catcher:ClearAllPoints()
    catcher:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", (regionLeft + left) * scale, (regionBottom + bottom) * scale)
    catcher:SetSize(width * scale, height * scale)
    catcher:SetFrameStrata(chatFrame:GetFrameStrata())
    catcher:SetFrameLevel(chatFrame:GetFrameLevel() + 20)
    catcher:Show()
end

EventRegistry:RegisterCallback("ChatFrame.OnHyperlinkEnter", OnChatLinkEnter, {})

local function ApplyChatCopy()
    CreateCatcher()
    if catcher and not IsClickOn() then
        catcher:Hide()
    end
    if window and not CanCopy() then
        window:Hide()
    end
end

-- Called when combat ends: make the button if the UI was loaded in a fight
FTW.OnCombatEndedChatCopy = CreateCatcher

-- For /ftw debug: whether the button is made, how many channel names the mouse was on and how many were clicked
function FTW.GetChatCopyStatus()
    return catcher ~= nil, namesSeen, namesClicked
end

FTW.RegisterTweak("ChatCopy", ApplyChatCopy)
