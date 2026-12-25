local H = require("harness")
local Stubs = require("wow_stubs")

-- ForeverTweaks' chat copy (FRV-1113, tweaks/ChatCopy.lua) on a faked client: a chat line turned into plain text, a
-- line the client keeps secret, lines added to the window, /ftw copy with every line of the selected chat window, the
-- click on a channel's name through the button that lies on it, and what the switches turn off. Whether the live client
-- hands the mouse over the same way is the in-game test's job.

local FOLDER = "addons/ForeverTweaks"
local SECRET = {} -- stands for a value the client keeps secret

local TRADE = "|Hchannel:channel:2|h[2. Trade]|h |Hplayer:Shapri:12:CHANNEL|h[|cff0070ddShapri|r]|h: WTS "
    .. "|cnIQ2:|Hitem:2589::::|h[Linen Cloth]|h|r"
local TRADE_TEXT = "[2. Trade] [Shapri]: WTS [Linen Cloth]"

-- A chat window that holds these messages, the oldest first
local function ChatFrame(env, messages)
    local frame = env.CreateFrame()
    frame.shown = true
    frame.strata = "LOW"
    frame.frameLevel = 5
    function frame:GetNumMessages() return #messages end
    function frame:GetMessageInfo(i) return messages[i], 1, 1, 1 end
    return frame
end

-- A line of a chat window on the screen
local function Line(env, text)
    local line = env.CreateFrame()
    line.text, line.left, line.bottom, line.visible = text, 30, 100, true
    function line:GetLeft() return self.left end
    function line:GetBottom() return self.bottom end
    function line:IsVisible() return self.visible end
    function line:GetEffectiveScale() return 2 end
    return line
end

local function Load(options)
    options = options or {}
    local env = Stubs.NewEnvironment()
    env.ForeverTweaksDB = options.db
    env.combat = options.combat or false
    env.InCombatLockdown = function() return env.combat end
    env.issecretvalue = function(value) return value == SECRET end
    env.IsMouseButtonDown = function() return env.mouseDown or false end
    env.IsModifierKeyDown = function() return env.modifier or false end
    env.EventRegistry = { RegisterCallback = function(_, event, fn, owner)
        if event == "ChatFrame.OnHyperlinkEnter" then
            env.EnterLink = function(...) fn(owner, ...) end
        end
    end }
    env.chatInput = { HasFocus = function() return env.typing or false end }
    env.ChatFrameUtil = { GetActiveWindow = function() return env.chatInput end }

    local create = env.CreateFrame
    env.CreateFrame = function(kind, name, parent, template)
        local frame = create(kind, name, parent, template)
        function frame:EnableMouse(on) self.mouse = on end
        function frame:SetPoint(...) self.point = { ... } end
        function frame:SetSize(width, height) self.width, self.height = width, height end
        if kind == "Button" and name == nil and not template then
            env.catcher = frame
            frame.over = true
            function frame:IsMouseOver() return self.over end
            function frame:SetPassThroughButtons(...)
                assert(not env.combat, "protected in combat")
                self.through = { ... }
            end
        end
        if template == "InputScrollFrameTemplate" then
            local box = create()
            env.box, frame.EditBox, frame.CharCount = box, box, create()
            box.text = ""
            function box:HookScript(script, fn) self.scripts[script] = fn end
            function box:SetFocus() self.focused = true end
            function box:HighlightText() self.selected = self.text end
            function box:SetCursorPosition(position) self.cursor = position end
        end
        return frame
    end
    env.UIParent.GetEffectiveScale = function() return 1 end

    local ns = {}
    for _, file in ipairs({ "JimsForeverAddOns.lua", "JimsForeverSettings.lua", "core/Core.lua", "core/SettingsList.lua",
        "tweaks/ChatHistory.lua", "tweaks/ChatInput.lua", "tweaks/AnonymousMode.lua", "tweaks/ChatCopy.lua",
        "core/SlashCommands.lua", "ForeverTweaks.lua" }) do
        local chunk = assert(loadfile(FOLDER .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverTweaks", ns)
    end
    -- the anonymous mode's hooks and CVars have their own test
    ns.RegisterTweak("AnonymousMode", function() end)
    ns.OnCombatEndedAnonymousMode = function() end
    ns.InitializeSavedData()
    ns.RegisterSlashCommands()
    env.SELECTED_CHAT_FRAME = ChatFrame(env, options.messages or { "one", TRADE, "three" })
    env.DEFAULT_CHAT_FRAME = ChatFrame(env, { "the default window" })
    ns.ApplyAll()

    -- the mouse comes over a link of a line, 4 px from the line's left edge
    function env.Hover(line, link)
        env.EnterLink(env.SELECTED_CHAT_FRAME, link or "channel:channel:2", "[2. Trade]", line, 4, 1, 50, 12)
    end
    function env.Update() if env.catcher.shown then env.catcher.scripts.OnUpdate(env.catcher) end end
    function env.Click()
        assert(env.catcher.shown and env.catcher.mouse ~= false, "nothing of ours to click on")
        env.catcher.scripts.OnClick(env.catcher, "LeftButton")
        env.FlushTimers()
    end
    function env.Window() return env.ForeverTweaksChatCopy end
    function env.LastPrint()
        return ((env.printed[#env.printed] or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    return ns, env
end

H.test("a chat line as plain text", function()
    local ns = Load()
    for _, case in ipairs({
        { TRADE, TRADE_TEXT },
        { "no codes at all: 100%", "no codes at all: 100%" },
        { "|cFFFF8000[FTW] |cFFFFFF00Chat copy:|r on", "[FTW] Chat copy: on" },
        { "|cnGREEN_FONT_COLOR:green|r text", "green text" },
        { "|TInterface\\Icons\\INV_Misc_Coin_02:14:14:0:0|t5 gold|A:friends-icon:11:11|a!", "5 gold!" },
        { "a||b |||cffff0000c|r", "a||b ||c" },
        { "1 |4Point:Points;, 2 |4Point:Points;", "1 Point, 2 Points" },
        { "You receive 1,001 |4Copper:Coppers;.", "You receive 1,001 Coppers." },
        { "|cffffffff1|r |4day:days; left", "1 day left" },
        { "0 |4|cffff0000hour|r:|cffff0000hours|r; left", "0 hours left" },
        { "two|nlines", "two\nlines" },
        { "|HBNplayer:|Kq1|k:3|h[|Kq1|k]|h: hi", "[|Kq1|k]: hi" },
        { "a broken |Hitem:1 and a last |", "a broken ||Hitem:1 and a last ||" },
        { "", "" },
        { nil, "" },
        { 42, "42" }
    }) do
        H.eq(ns.ToPlainText(case[1]), case[2], tostring(case[1]))
    end
end)

H.test("a secret line is never read, it stands as hidden", function()
    local ns, env = Load({ messages = { "before", SECRET, "after" } })
    H.eq(ns.ToPlainText(SECRET), "(hidden by the game)")
    H.eq(ns.ReadChatLines(env.SELECTED_CHAT_FRAME), "before\n(hidden by the game)\nafter")
end)

H.test("a line goes under the window's text", function()
    local ns = Load()
    H.eq(ns.AppendLine("", "a"), "a")
    H.eq(ns.AppendLine(nil, "a"), "a")
    H.eq(ns.AppendLine("a\nb", "c"), "a\nb\nc")
end)

H.test("/ftw copy and the key show every line of the selected chat window, selected, at its end", function()
    local _, env = Load()
    env.typing = true
    env.SlashCmdList.FTW("copy")
    H.eq(env.Window().shown, true, "open")
    H.eq(env.box.focused, nil, "the cursor is not taken while the command still runs")
    env.typing = false
    env.FlushTimers()
    local all = "one\n" .. TRADE_TEXT .. "\nthree"
    H.eq(env.box.text, all, "all lines, the oldest first")
    H.same({ env.box.focused, env.box.selected, env.box.cursor }, { true, all, #all }, "ready for Ctrl+C")

    env.SELECTED_CHAT_FRAME.shown = false
    env.ForeverTweaks_CopyChat()
    H.eq(env.box.text, "the default window", "the key; a window that is not shown is not read")
    env.Window().clear.scripts.OnClick()
    H.same({ env.box.text, env.Window().shown }, { "", true }, "Clear empties the window")
    env.box.scripts.OnEscapePressed(env.box)
    H.eq(env.Window().shown, false, "Escape closes it")
end)

H.test("the cursor stays in a chat input the player types in", function()
    local _, env = Load()
    env.typing = true
    env.SlashCmdList.FTW("copy")
    env.FlushTimers()
    H.eq(env.Window().shown, true)
    H.eq(env.box.focused, nil)
end)

H.test("a click on a channel's name copies its line, the next one goes below", function()
    local _, env = Load()
    local line = Line(env, TRADE)
    env.Hover(line)
    -- the line's scale is twice UIParent's
    H.same({ env.catcher.point[4], env.catcher.point[5], env.catcher.width, env.catcher.height }, { 68, 202, 100, 24 }, "on the name")
    H.same({ env.catcher.strata, env.catcher.frameLevel }, { "LOW", 25 }, "over the chat window")
    H.same(env.catcher.through, { "RightButton", "MiddleButton", "Button4", "Button5" }, "other buttons reach the chat")
    env.Click()
    H.eq(env.box.text, TRADE_TEXT, "the first line")
    H.eq(env.box.selected, TRADE_TEXT, "selected")

    env.Hover(Line(env, "|Hchannel:GUILD|h[Guild]|h [Estess]: hi"), "channel:GUILD")
    env.Click()
    H.eq(env.box.text, TRADE_TEXT .. "\n[Guild] [Estess]: hi", "the second one below")

    env.Window():Hide()
    env.Hover(line)
    env.Click()
    H.eq(env.box.text, TRADE_TEXT, "a closed window starts anew")
end)

H.test("the button leaves everything else to the game", function()
    local _, env = Load()
    local function IsCaught(line, link)
        env.catcher:Hide()
        env.Hover(line, link)
        return env.catcher.shown
    end
    local line = Line(env, TRADE)
    H.eq(IsCaught(line, "player:Shapri:12:CHANNEL"), false, "a player's name")
    H.eq(IsCaught(line, "item:2589"), false, "an item")
    H.eq(IsCaught(line, SECRET), false, "a secret link")
    H.eq(IsCaught(Line(env, SECRET)), false, "a secret line")
    local moved = Line(env, TRADE)
    moved.bottom = SECRET
    H.eq(IsCaught(moved), false, "a place the client hides")

    H.eq(IsCaught(line), true)
    env.modifier = true
    env.Update()
    H.eq(env.catcher.mouse, false, "Shift+click is the game's")
    env.modifier = false
    env.Update()
    H.eq(env.catcher.mouse, true)
    env.catcher.over = false
    env.Update()
    H.eq(env.catcher.shown, false, "gone with the mouse")
    env.catcher.over = true

    for what, change in pairs({
        ["another line in its place"] = function(l) l.text = "a new message" end,
        ["a secret line in its place"] = function(l) l.text = SECRET end,
        ["the line moved up"] = function(l) l.bottom = 114 end,
        ["the line faded"] = function(l) l.visible = false end
    }) do
        local changing = Line(env, TRADE)
        H.eq(IsCaught(changing), true)
        change(changing)
        env.mouseDown = true
        env.Update()
        H.eq(env.catcher.shown, true, what .. ": a click under way keeps its line")
        env.mouseDown = false
        env.Update()
        H.eq(env.catcher.shown, false, what)
    end
end)

H.test("one switch turns all copying off, the other one only the click", function()
    local ns, env = Load()
    local ftw = env.SlashCmdList.FTW
    ns.SetOption("chatCopyClick", false)
    env.Hover(Line(env, TRADE))
    H.eq(env.catcher.shown, false, "the click is the game's")
    ftw("copy")
    H.eq(env.Window().shown, true, "/ftw copy still works")

    ns.SetOption("chatCopyClick", true)
    env.Hover(Line(env, TRADE))
    ftw("copy off")
    H.eq(env.LastPrint(), "[FTW] Chat copy: off")
    H.same({ ns.GetSettings().chatCopy, env.catcher.shown, env.Window().shown }, { false, false, false }, "all of it")
    env.Hover(Line(env, TRADE))
    H.eq(env.catcher.shown, false)
    ftw("copy")
    H.eq(env.Window().shown, false)
    H.eq(env.LastPrint(), "[FTW] Chat copy is off, /ftw copy on turns it on.")
    ftw("copy on")
    ftw("copy")
    H.eq(env.Window().shown, true)

    ftw("off")
    H.eq(env.Window().shown, false, "/ftw off")
    ftw("copy")
    H.eq(env.LastPrint(), "[FTW] Forever Tweaks is disabled, chat copy works after /ftw on.")
    ftw("copy maybe")
    H.eq(env.LastPrint(), "[FTW] Failed to execute command. Invalid value 'maybe' for 'copy' (expected on or off)")
end)

H.test("a chat the anonymous mode hides is not copied", function()
    local ns, env = Load()
    env.SlashCmdList.FTW("copy")
    ns.SetAnonymousMode(true)
    H.eq(env.Window().shown, false, "closed with the chat")
    env.SlashCmdList.FTW("copy")
    H.eq(env.Window().shown, false)
    H.eq(env.LastPrint(), "[FTW] The anonymous mode hides the chat, nothing can be copied from it.")
    ns.SetAnonymousHideChat(false)
    env.SlashCmdList.FTW("copy")
    H.eq(env.Window().shown, true, "the chat windows stay: so does copying")
end)

H.test("loaded in a fight the button is made when it ends", function()
    local _, env = Load({ combat = true })
    H.eq(env.catcher, nil)
    env.Hover(Line(env, TRADE))
    env.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    env.Hover(Line(env, TRADE))
    env.Click()
    H.eq(env.box.text, TRADE_TEXT)
end)

H.test("the window keeps its place, a broken one is dropped", function()
    local place = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 10, y = 600 }
    local _, env = Load({ db = { chatCopyWindow = place } })
    env.SlashCmdList.FTW("copy")
    local point = env.Window().point
    H.same({ point[1], point[3], point[4], point[5] }, { "TOPLEFT", "BOTTOMLEFT", 10, 600 })
    env.Window().GetPoint = function() return "TOP", nil, "TOP", 5, -7 end
    env.Window().scripts.OnDragStop(env.Window())
    H.same(env.ForeverTweaksDB.chatCopyWindow, { point = "TOP", relPoint = "TOP", x = 5, y = -7 })

    _, env = Load({ db = { chatCopyWindow = { point = "TOP", x = "left" } } })
    H.eq(env.ForeverTweaksDB.chatCopyWindow, nil)
    env.SlashCmdList.FTW("copy")
    H.eq(env.Window().point[1], "CENTER")
end)
