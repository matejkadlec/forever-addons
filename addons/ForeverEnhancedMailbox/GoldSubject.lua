local _, ns = ...

-- The subject of a mail that sends only gold (FRV-672): the game sends no mail without a subject, and fills one in
-- only for an item. With gold entered, nothing attached and no subject, "gold" goes into the subject box. The subject
-- filled in stays marked as automatic until the player types in the box: gold back to 0 clears it, an attached item
-- replaces it with the item's name, as the game itself would have filled it.
-- Looked at after each change of the three money boxes (HookScript) and after Blizzard's SendMailFrame_Update (every
-- MAIL_SEND_INFO_UPDATE) and SendMailFrame_Reset (hooksecurefunc); no Blizzard function is called to fill the box.

local L = ns.L

local _G = _G
local ipairs = ipairs
local type = type
local pcall = pcall
local string_format = string.format

-- Attachment slots of a mail to send (ATTACHMENTS_MAX_SEND in Blizzard's MailFrame.lua)
local SEND_SLOTS = 12

-- The subject this AddOn filled in, nil when the box holds none of its own
local automatic
local hooked = false

-- What the subject box should hold, and the automatic subject after it (nil: the subject is the player's or the
-- game's). subject: what it holds now; auto: the subject filled in last; copper: the money entered; itemTitle: the
-- subject the game gives the attached items ("" while it knows no name), nil with nothing attached. Pure logic
function ns.NextSubject(subject, auto, copper, itemTitle)
    if auto ~= subject then
        auto = nil
    end
    if itemTitle then
        -- the game fills an empty subject itself, but takes the automatic one for a typed one
        if not auto then
            return subject, nil
        end
        return itemTitle, itemTitle ~= "" and itemTitle or nil
    end
    if copper > 0 and (auto or subject == "") then
        return L.GOLD_SUBJECT, L.GOLD_SUBJECT
    end
    if auto then
        return "", nil
    end
    return subject, nil
end

-- The subject the game gives the attached items: the first one with a name, with its count above 1 (as Blizzard's
-- SendMailFrame_Update builds it); "" when no name is known, nil with nothing attached
local function ItemTitle()
    local attached = false
    for slot = 1, _G.ATTACHMENTS_MAX_SEND or SEND_SLOTS do
        if HasSendMailItem(slot) then
            attached = true
            local name, _, _, count = GetSendMailItem(slot)
            if not ns.IsSecret(name) and type(name) == "string" and name ~= "" then
                if not ns.IsSecret(count) and type(count) == "number" and count > 1 then
                    return string_format("%s (%d)", name, count)
                end
                return name
            end
        end
    end
    return attached and "" or nil
end

-- The money entered to send, in copper; 0 while the amount is a COD price, nil when it cannot be read
local function MoneyEntered()
    if _G.SendMailCODButton and SendMailCODButton:GetChecked() then
        return 0
    end
    local ok, copper = pcall(MoneyInputFrame_GetCopper, SendMailMoney)
    if not ok or ns.IsSecret(copper) or type(copper) ~= "number" then
        return nil
    end
    return copper
end

-- Bring the subject box in step with the money and the attachments
local function Update()
    if not (ns.IsEnabled() and ns.GetDB().goldSubject) then
        automatic = nil
        return
    end
    local box = SendMailSubjectEditBox
    local subject, copper = box:GetText(), MoneyEntered()
    if ns.IsSecret(subject) or type(subject) ~= "string" or not copper then
        return
    end
    local wanted, auto = ns.NextSubject(subject, automatic, copper, ItemTitle())
    automatic = auto
    if wanted ~= subject then
        box:SetText(wanted)
        -- a long item name is cut to the box's letters: what it holds now is the automatic subject
        automatic = auto and box:GetText()
    end
end

-- The hooks, once the mail frame exists (from ns.HookMailFrame)
function ns.HookGoldSubject()
    local money, subject = _G.SendMailMoney, _G.SendMailSubjectEditBox
    if hooked or not (money and subject and type(_G.MoneyInputFrame_GetCopper) == "function"
        and type(_G.SendMailFrame_Update) == "function") then
        return
    end
    hooked = true
    for _, key in ipairs({ "gold", "silver", "copper" }) do
        if money[key] then
            money[key]:HookScript("OnTextChanged", Update)
        end
    end
    -- typed in by the player: the subject is theirs from now on, also when it reads the same
    subject:HookScript("OnTextChanged", function(_, userInput)
        if userInput then
            automatic = nil
        end
    end)
    hooksecurefunc("SendMailFrame_Update", Update)
    if type(_G.SendMailFrame_Reset) == "function" then
        hooksecurefunc("SendMailFrame_Reset", Update)
    end
end
