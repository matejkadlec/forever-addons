local _, FEC = ...

-- Copy text from the chat (FRV-1113, FRV-1156), after WarmaneChatCopy: a click into the text of a line puts that line
-- into a small window as plain text, /fec copy and a key open it with every line the chat window holds.
-- The chat itself is only read, and it takes no mouse of its own: while the mouse is on a line's text, an invisible button
-- of ours lies there and takes the left click. It covers one row between two links, never a player's name, an item or
-- the empty part of the window, so all of those stay the game's. Only a channel's name is ours too: the game opens the
-- chat input on a click on it, and closing that input again from an AddOn would taint it (messages could no longer be
-- sent while the chat is locked). For the same reason the window never takes the cursor away from a chat input that has it.

local type = type
local tostring = tostring
local string_format = string.format
local table_concat = table.concat
local math_abs, math_max, math_min = math.abs, math.max, math.min

local WINDOW_NAME = "ForeverEnhancedChatCopy"
local WINDOW_WIDTH, WINDOW_HEIGHT = 560, 300
local HIDDEN_LINE = "(hidden by the game)" -- in place of a line the client keeps secret
local LOOK_INTERVAL = 0.1 -- seconds between two looks at what the mouse is on
local DRAG_LIMIT = 5      -- a press that moves the cursor further than this is no click

local window, box        -- the copy window and its edit box, made at the first use
local catcher            -- the invisible button over a line's text
local ticker             -- looks for the line under the mouse while clicks copy
local linesSeen, linesClicked, lastLook = 0, 0, "none" -- for /fec debug
local isListening = false -- Forever Anonymous Screenshots tells when it hides or shows the chat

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
function FEC.ToPlainText(text)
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
function FEC.AppendLine(text, line)
    if text == nil or text == "" then
        return line
    end
    return text .. "\n" .. line
end

-- Every line a chat window still holds as plain text, the oldest first
function FEC.ReadChatLines(chatFrame)
    local lines = {}
    for i = 1, chatFrame:GetNumMessages() do
        lines[i] = FEC.ToPlainText((chatFrame:GetMessageInfo(i)))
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

-- Select the whole text for Ctrl+C. On the next frame: /fec copy runs while the chat input still has the cursor, and a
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
        FEC.GetSaved().chatCopyWindow = { point = point, relPoint = relPoint, x = x, y = y }
    end)
    tinsert(UISpecialFrames, WINDOW_NAME)

    -- one place for all characters
    local place = FEC.GetSaved().chatCopyWindow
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
    ShowText(FEC.AppendLine(window:IsShown() and box:GetText() or "", FEC.ToPlainText(line)))
end

-- Whether the anonymous mode of Forever Anonymous Screenshots hides the chat now. Neither AddOn needs the other: without
-- that one, or with a version that has no such API, nothing is hidden
local function IsChatHidden()
    local api = _G.ForeverAnonymousScreenshotsAPI
    return type(api) == "table" and type(api.IsChatHidden) == "function" and api.IsChatHidden() == true
end

-- Whether text can be copied from the chat now, else why not. A chat that the anonymous mode hides stays hidden
local function CanCopy()
    if not FEC.IsAddonEnabled() then
        return false, string_format("%s is disabled, chat copy works after %s on.", FEC.ADDON_FULL_NAME, FEC.SLASH_COMMAND)
    elseif not FEC.GetSettings().chatCopy then
        return false, string_format("Chat copy is off, %s copy on turns it on.", FEC.SLASH_COMMAND)
    elseif IsChatHidden() then
        return false, "The anonymous mode hides the chat, nothing can be copied from it."
    end
    return true
end

-- /fec copy and the key binding: every line of the selected chat window
function FEC.OpenChatCopy()
    local canCopy, reason = CanCopy()
    if not canCopy then
        FEC.Print(reason)
        return
    end
    local chatFrame = SELECTED_CHAT_FRAME
    if not (chatFrame and chatFrame:IsShown()) then
        chatFrame = DEFAULT_CHAT_FRAME
    end
    if not window then
        BuildWindow()
    end
    ShowText(FEC.ReadChatLines(chatFrame))
end

--------------------------------------------------------------------------------
-- The click on a line
--------------------------------------------------------------------------------

local function IsClickOn()
    return CanCopy() and FEC.GetSettings().chatCopyClick
end

local function IsAnySecret(...)
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then
            return true
        end
    end
    return false
end

-- The chat window under the mouse. One the player made uninteractable lets every click through
local function FindChatFrame()
    for i = 1, #CHAT_FRAMES do
        local chatFrame = _G[CHAT_FRAMES[i]]
        if chatFrame and chatFrame:IsVisible() and not chatFrame.isUninteractable then
            local isOver = chatFrame:IsMouseOver()
            if not issecretvalue(isOver) and isOver then
                return chatFrame
            end
        end
    end
    return nil
end

-- Whether the mouse is on a button that lies on the chat window's last lines: its corner to resize it, the arrow down
local function IsOnChatButton(chatFrame)
    local resize, down = chatFrame.ResizeButton, chatFrame.ScrollToBottomButton
    return resize and resize:IsVisible() and resize:IsMouseOver() or down and down:IsVisible() and down:IsMouseOver() or false
end

-- The line (font string) at a point of the chat window, with its place. A line above a hidden one has a secret place
local function FindLine(chatFrame, x, y)
    local lines = chatFrame.visibleLines
    for i = 1, type(lines) == "table" and #lines or 0 do
        local region = lines[i]
        local isVisible = region:IsVisible()
        if not issecretvalue(isVisible) and isVisible then
            local left, bottom, width, height = region:GetRect()
            if not IsAnySecret(left, bottom, width, height) and left
                and x >= left and x < left + width and y >= bottom and y < bottom + height then
                return region, left, bottom, width, height
            end
        end
    end
    return nil
end

-- Where the text of the line looked at last lies: rows and links are places { left, bottom, width, height } measured from
-- the line's bottom left corner. Read once per line, not at every look
local measured = { links = {} }

local function Measure(region, text, width, height)
    if measured.region == region and measured.text == text and measured.width == width and measured.height == height then
        return measured
    end
    measured.region, measured.text, measured.width, measured.height = region, text, width, height
    local rows = region:CalculateScreenAreaFromCharacterSpan(1, #text + 1)
    if issecretvalue(rows) then
        rows = nil
    end
    measured.rows = rows
    wipe(measured.links)
    -- "||" is a "|" the chat shows and starts no code
    local codes = text:gsub("||", "  ")
    local first, last, link = codes:find("|H(.-)|h.-|h")
    while first do
        if not link:find("^channel:") then
            local areas = region:CalculateScreenAreaFromCharacterSpan(first, last + 1)
            if issecretvalue(areas) or not areas then
                -- a link that cannot be placed could be anywhere in the line
                measured.rows = nil
                break
            end
            for i = 1, #areas do
                tinsert(measured.links, areas[i])
            end
        end
        first, last, link = codes:find("|H(.-)|h.-|h", last + 1)
    end
    if not measured.rows then
        -- the client could not tell (yet): the next look asks again
        measured.region = nil
    end
    return measured
end

-- The stretch of text around a point of a line, up to the links beside it: left, right, bottom, top. Nothing and why when
-- the point is on a link or beside the text
local function FindStretch(places, x, y)
    local rows = places.rows
    if not rows then
        return nil, "a line without a place"
    end
    for i = 1, #rows do
        local row = rows[i]
        local left, right, bottom, top = row.left, row.left + row.width, row.bottom, row.bottom + row.height
        if x >= left and x < right and y >= bottom and y < top then
            for j = 1, #places.links do
                local link = places.links[j]
                local middle = link.bottom + link.height / 2
                if middle >= bottom and middle < top then
                    if x >= link.left + link.width then
                        left = math_max(left, link.left + link.width)
                    elseif x < link.left then
                        right = math_min(right, link.left)
                    else
                        return nil, "a link"
                    end
                end
            end
            return left, right, bottom, top
        end
    end
    return nil, "beside the text"
end

-- Lay the button on the text under the mouse, when there is some to click on
local function Look()
    if not catcher or catcher:IsShown() or IsMouseButtonDown() or IsModifierKeyDown() then
        -- a press under way and a click with Shift, Ctrl or Alt are the game's
        return
    end
    local chatFrame = FindChatFrame()
    if not chatFrame then
        return
    elseif IsOnChatButton(chatFrame) then
        lastLook = "a button of the chat window"
        return
    end
    local scale, chatTop = chatFrame:GetEffectiveScale(), chatFrame:GetTop()
    if IsAnySecret(scale, chatTop) or not chatTop then
        lastLook = "a chat window without a place"
        return
    end
    local x, y = GetCursorPosition()
    x, y = x / scale, y / scale
    local region, regionLeft, regionBottom, width, height = FindLine(chatFrame, x, y)
    if not region then
        lastLook = "no line"
        return
    end
    local text = region:GetText()
    if issecretvalue(text) then
        lastLook = "a line hidden by the game"
        return
    elseif not text or text == "" then
        lastLook = "an empty line"
        return
    end
    local left, right, bottom, top = FindStretch(Measure(region, text, width, height), x - regionLeft, y - regionBottom)
    if not left then
        lastLook = right
        return
    end
    lastLook = "text"
    if catcher.region ~= region or catcher.line ~= text then
        linesSeen = linesSeen + 1
    end
    catcher.chatFrame, catcher.region, catcher.line, catcher.bottom = chatFrame, region, text, regionBottom
    -- the window cuts off its top line
    top = math_min(top, chatTop - regionBottom)
    scale = scale / UIParent:GetEffectiveScale()
    catcher:ClearAllPoints()
    catcher:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", (regionLeft + left) * scale, (regionBottom + bottom) * scale)
    catcher:SetSize((right - left) * scale, (top - bottom) * scale)
    catcher:SetFrameStrata(chatFrame:GetFrameStrata())
    catcher:SetFrameLevel(chatFrame:GetFrameLevel() + 20)
    catcher:Show()
end

-- Whether the chat still shows the caught line where the button lies: a new message moves the lines
local function IsLineInPlace()
    local region = catcher.region
    local text, bottom, isVisible = region:GetText(), region:GetBottom(), region:IsVisible()
    return not IsAnySecret(text, bottom, isVisible) and isVisible and text == catcher.line and bottom == catcher.bottom
end

-- Whether the cursor has left the place where the button was pressed
local function IsDragged(self)
    local x, y = GetCursorPosition()
    return math_abs(x - self.pressX) > DRAG_LIMIT or math_abs(y - self.pressY) > DRAG_LIMIT
end

local function OnCatcherUpdate(self)
    if self.pressX and IsMouseButtonDown("LeftButton") then
        -- a click under way keeps the line it began on
        self.isDragged = self.isDragged or IsDragged(self)
        return
    end
    if IsModifierKeyDown() or not self:IsMouseOver() or not IsLineInPlace() or IsOnChatButton(self.chatFrame) then
        self:Hide()
        -- at once: the next stretch of text can begin right beside this one
        Look()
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
    catcher:SetScript("OnUpdate", OnCatcherUpdate)
    catcher:SetScript("OnMouseDown", function(self)
        self.pressX, self.pressY = GetCursorPosition()
        self.isDragged = false
    end)
    catcher:SetScript("OnClick", function(self)
        local isClick = self.pressX and not self.isDragged and not IsDragged(self)
        self.pressX = nil
        if isClick then
            linesClicked = linesClicked + 1
            CopyLine(self.line)
        end
    end)
end

-- The mouse came over a link: look at once, a quick click on a channel's name would open the chat input
EventRegistry:RegisterCallback("ChatFrame.OnHyperlinkEnter", function()
    if ticker then
        Look()
    end
end, {})

-- Follow the anonymous mode: the window with the copied names closes with the chat. Asked at the first apply, when the
-- world is entered and every AddOn is loaded
local function ListenToAnonymousMode()
    local api = _G.ForeverAnonymousScreenshotsAPI
    if not isListening and type(api) == "table" and type(api.OnChatChanged) == "function" then
        isListening = true
        api.OnChatChanged(function()
            FEC.ApplyTweak("ChatCopy")
        end)
    end
end

local function ApplyChatCopy()
    ListenToAnonymousMode()
    CreateCatcher()
    if IsClickOn() then
        ticker = ticker or C_Timer.NewTicker(LOOK_INTERVAL, Look)
    else
        if ticker then
            ticker:Cancel()
            ticker = nil
        end
        if catcher then
            catcher:Hide()
        end
    end
    if window and not CanCopy() then
        window:Hide()
    end
end

-- Called when combat ends: make the button if the UI was loaded in a fight
FEC.OnCombatEndedChatCopy = CreateCatcher

-- For /fec debug: whether the button is made, on how many lines it lay, how many were clicked and what the last look at a
-- chat window found under the mouse
function FEC.GetChatCopyStatus()
    return catcher ~= nil, linesSeen, linesClicked, lastLook
end

FEC.RegisterTweak("ChatCopy", ApplyChatCopy)
