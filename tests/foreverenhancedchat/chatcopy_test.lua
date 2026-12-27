local H = require("harness")
local Stubs = require("wow_stubs")

-- ForeverEnhancedChat's chat copy (FRV-1113, FRV-1156, ChatCopy.lua) on a faked client: a chat line turned into plain
-- text, a line the client keeps secret, lines added to the window, /fec copy with every line of the selected chat window,
-- the click into a line through the button that lies on its text, what it leaves to the game, and what the switches turn
-- off. Whether the live client measures its lines and hands the mouse over the same way is the in-game test's job.

local FOLDER = "addons/ForeverEnhancedChat"
local SECRET = {} -- stands for a value the client keeps secret

local TRADE = "|Hchannel:channel:2|h[2. Trade]|h |Hplayer:Shapri:12:CHANNEL|h[|cff0070ddShapri|r]|h: WTS "
    .. "|cnIQ2:|Hitem:2589::::|h[Linen Cloth]|h|r"
local TRADE_TEXT = "[2. Trade] [Shapri]: WTS [Linen Cloth]"

-- The fake font: every character this wide and high; the chat's scale is twice UIParent's
local CHAR, ROW, SCALE = 10, 12, 2

-- How many characters are shown before each byte of a text with codes
local function ShownBefore(text)
    local before, shown, at = {}, 0, 1
    while at <= #text do
        local last
        for _, code in ipairs({ "^|c%x%x%x%x%x%x%x%x", "^|cn[%w_]-:", "^|H.-|h", "^|[rh]" }) do
            last = last or select(2, text:find(code, at))
        end
        local stop = last or select(2, text:find("^||", at)) or at
        for i = at, stop do before[i] = shown end
        if not last then shown = shown + 1 end
        at = stop + 1
    end
    before[#text + 1] = shown
    return before
end

-- A chat window that holds these messages, the oldest first. env.Add puts a line on the screen, above the ones before it
local function ChatFrame(env, messages)
    local frame = env.CreateFrame()
    frame.shown = true
    frame.strata = "LOW"
    frame.frameLevel = 5
    frame.visibleLines = {}
    -- the corner to resize the window and the arrow down, not on the screen
    frame.ResizeButton, frame.ScrollToBottomButton = env.CreateFrame(), env.CreateFrame()
    function frame:GetNumMessages() return #messages end
    function frame:GetMessageInfo(i) return messages[i], 1, 1, 1 end
    function frame:IsVisible() return self.shown end
    function frame:GetEffectiveScale() return SCALE end
    function frame:GetTop() return 300 end
    -- 400 wide and 200 high
    function frame:IsMouseOver()
        local x, y = env.cursor[1] / SCALE, env.cursor[2] / SCALE
        return x >= 30 and x < 430 and y >= 100 and y < 300
    end
    return frame
end

-- A line of a chat window on the screen, wrapped after this many characters (40 fill the window)
local function Line(env, text, columns)
    local line = env.CreateFrame()
    columns = columns or 40
    line.text, line.left, line.bottom, line.visible, line.measured, line.looked = text, 30, 100, true, 0, 0
    local before = text ~= SECRET and ShownBefore(text)
    line.rows = before and math.max(1, math.ceil(before[#text + 1] / columns)) or 1
    function line:GetBottom() return self.bottom end
    function line:IsVisible() return self.visible end
    function line:GetRect()
        self.looked = self.looked + 1
        return self.left, self.bottom, 400, self.rows * ROW
    end
    -- one place per row the characters from first up to before last take
    function line:CalculateScreenAreaFromCharacterSpan(first, last)
        assert(self.text ~= SECRET, "a secret text is not measured")
        self.measured = self.measured + 1
        local from, to, areas = before[first], before[last], {}
        for row = math.floor(from / columns), math.floor(math.max(from, to - 1) / columns) do
            local left, right = math.max(from, row * columns), math.min(to, (row + 1) * columns)
            areas[#areas + 1] = { left = (left - row * columns) * CHAR, bottom = (self.rows - 1 - row) * ROW,
                width = (right - left) * CHAR, height = ROW }
        end
        return areas
    end
    -- the cursor on the shown character with this number (from 0), also past the text's end
    function line:Point(index)
        local row = math.min(math.floor(index / columns), self.rows - 1)
        env.cursor = { (self.left + (index - row * columns + 0.5) * CHAR) * SCALE,
            (self.bottom + (self.rows - 1 - row + 0.5) * ROW) * SCALE }
    end
    -- the cursor on the first character of this part of the shown text
    function line:PointAt(part)
        local plain = self.text:gsub("||", "/"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]-:", ""):gsub("|H.-|h", ""):gsub("|[rh]", "")
        self:Point(assert(plain:find(part, 1, true), part .. " is not in the line") - 1)
    end
    return line
end

local function Load(options)
    options = options or {}
    local env = Stubs.NewEnvironment()
    env.ForeverEnhancedChatSettings = options.db
    env.combat = options.combat or false
    env.InCombatLockdown = function() return env.combat end
    env.issecretvalue = function(value) return value == SECRET end
    env.IsMouseButtonDown = function() return env.mouseDown or false end
    env.cursor = { 0, 0 }
    env.GetCursorPosition = function() return env.cursor[1], env.cursor[2] end
    env.C_Timer.NewTicker = function(_, fn)
        local ticker = { fn = fn }
        function ticker:Cancel() env.ticker = nil end
        env.ticker = ticker
        return ticker
    end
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
            -- a place on the screen in UIParent's scale, 1
            function frame:IsMouseOver()
                local x, y = env.cursor[1] - self.point[4], env.cursor[2] - self.point[5]
                return x >= 0 and x < self.width and y >= 0 and y < self.height
            end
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
    for _, file in ipairs({ "JimsForeverAddOns.lua", "JimsForeverSettings.lua", "Core.lua", "SettingsList.lua",
        "ChatInput.lua", "ChatHistory.lua", "ChatCopy.lua", "SlashCommands.lua", "ForeverEnhancedChat.lua" }) do
        local chunk = assert(loadfile(FOLDER .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverEnhancedChat", ns)
    end
    env.ForeverAnonymousScreenshotsAPI = options.anonymous
    ns.InitializeSavedData()
    ns.RegisterSlashCommands()
    env.SELECTED_CHAT_FRAME = ChatFrame(env, options.messages or { "one", TRADE, "three" })
    env.DEFAULT_CHAT_FRAME = ChatFrame(env, { "the default window" })
    env.DEFAULT_CHAT_FRAME.shown = false
    env.CHAT_FRAMES = { "ChatFrame1", "ChatFrame2" }
    env.ChatFrame1, env.ChatFrame2 = env.DEFAULT_CHAT_FRAME, env.SELECTED_CHAT_FRAME
    ns.ApplyAll()

    -- the chat window shows only this line, or these from the bottom up
    function env.Show(...)
        for _, line in ipairs(env.SELECTED_CHAT_FRAME.visibleLines) do line.visible = false end
        env.SELECTED_CHAT_FRAME.visibleLines = { ... }
        for _, line in ipairs({ ... }) do line.visible = true end
        return ...
    end
    -- a frame of the game: the button's own update, then the look when it is due
    function env.Frame()
        if env.catcher and env.catcher.shown then env.catcher.scripts.OnUpdate(env.catcher) end
        if env.ticker then env.ticker.fn() end
    end
    -- whether a left click would be ours with the cursor where it is
    function env.IsOurs()
        env.Frame()
        return env.catcher ~= nil and env.catcher.shown == true and env.catcher:IsMouseOver()
    end
    function env.Press()
        assert(env.IsOurs(), "nothing of ours to click on")
        env.catcher.scripts.OnMouseDown(env.catcher, "LeftButton")
        env.mouseDown = true
        env.Frame()
    end
    function env.Release()
        env.mouseDown = false
        if env.catcher.shown and env.catcher:IsMouseOver() then env.catcher.scripts.OnClick(env.catcher, "LeftButton") end
        env.FlushTimers()
    end
    function env.Click()
        env.Press()
        env.Release()
    end
    function env.Window() return env.ForeverEnhancedChatCopy end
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
        { "|cFFFF8000[FEC] |cFFFFFF00Chat copy:|r on", "[FEC] Chat copy: on" },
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

H.test("/fec copy and the key show every line of the selected chat window, selected, at its end", function()
    local _, env = Load()
    env.typing = true
    env.SlashCmdList.FEC("copy")
    H.eq(env.Window().shown, true, "open")
    H.eq(env.box.focused, nil, "the cursor is not taken while the command still runs")
    env.typing = false
    env.FlushTimers()
    local all = "one\n" .. TRADE_TEXT .. "\nthree"
    H.eq(env.box.text, all, "all lines, the oldest first")
    H.same({ env.box.focused, env.box.selected, env.box.cursor }, { true, all, #all }, "ready for Ctrl+C")

    env.SELECTED_CHAT_FRAME.shown = false
    env.ForeverEnhancedChat_CopyChat()
    H.eq(env.box.text, "the default window", "the key; a window that is not shown is not read")
    env.Window().clear.scripts.OnClick()
    H.same({ env.box.text, env.Window().shown }, { "", true }, "Clear empties the window")
    env.box.scripts.OnEscapePressed(env.box)
    H.eq(env.Window().shown, false, "Escape closes it")
end)

H.test("the cursor stays in a chat input the player types in", function()
    local _, env = Load()
    env.typing = true
    env.SlashCmdList.FEC("copy")
    env.FlushTimers()
    H.eq(env.Window().shown, true)
    H.eq(env.box.focused, nil)
end)

local ADDON_LINE = "|cFFFF8000[FCF]|r Channel order: your last other channel 9"
local ADDON_TEXT = "[FCF] Channel order: your last other channel 9"

H.test("a click into the text of a line copies it, the next one goes below", function()
    local _, env = Load()
    -- what an AddOn printed: no channel and no link in it
    local line = env.Show(Line(env, ADDON_LINE, 60))
    line:PointAt("order")
    env.Click()
    H.eq(env.box.text, ADDON_TEXT, "the first line")
    H.eq(env.box.selected, ADDON_TEXT, "selected")
    H.same({ env.catcher.strata, env.catcher.frameLevel }, { "LOW", 25 }, "over the chat window")
    H.same(env.catcher.through, { "RightButton", "MiddleButton", "Button4", "Button5" }, "other buttons reach the chat")

    local loot = Line(env, "You receive loot: |cffffffff|Hitem:2589::::|h[Linen Cloth]|h|r.")
    env.Show(loot):PointAt("receive")
    env.Click()
    H.eq(env.box.text, ADDON_TEXT .. "\nYou receive loot: [Linen Cloth].", "the second one below")

    env.Window():Hide()
    env.Click()
    H.eq(env.box.text, "You receive loot: [Linen Cloth].", "a closed window starts anew")
end)

H.test("on a channel's line its name and the message copy, the player and the item stay the game's", function()
    local _, env = Load()
    local line = env.Show(Line(env, TRADE))
    for part, isOurs in pairs({ ["2. Trade"] = true, ["Shapri"] = false, [": WTS"] = true, ["Linen"] = false }) do
        line:PointAt(part)
        H.eq(env.IsOurs(), isOurs, part)
    end
    line:PointAt("2. Trade")
    env.Click()
    line:PointAt("WTS")
    env.Click()
    H.eq(env.box.text, TRADE_TEXT .. "\n" .. TRADE_TEXT)

    -- the button ends where the links begin, so it lies on none of them also before it moves: "]: WTS [" is ours
    -- between the player's link, which ends after 20 characters, and the item's, which begins after 26
    line:PointAt("WTS")
    env.Frame()
    H.same({ env.catcher.point[4], env.catcher.point[5], env.catcher.width, env.catcher.height },
        { (30 + 19 * CHAR) * SCALE, 100 * SCALE, 6 * CHAR * SCALE, ROW * SCALE })
end)

H.test("a \"|\" the chat shows starts no link", function()
    local _, env = Load()
    local line = env.Show(Line(env, "a||Hb |Hitem:1|h[Ore]|h c"))
    line:PointAt("b ")
    H.eq(env.IsOurs(), true, "beside it")
    line:PointAt("Ore")
    H.eq(env.IsOurs(), false, "the item behind it")
end)

H.test("a wrapped line is one line, also where a link goes over its end", function()
    local _, env = Load()
    -- rows of 20: "one two three [Linen", " Cloth] four five six" and the rest
    local line = env.Show(Line(env, "one two three |Hitem:1|h[Linen Cloth]|h four five six", 20))
    H.eq(line.rows, 3)
    for part, isOurs in pairs({ one = true, ["Linen"] = false, ["Cloth"] = false, five = true }) do
        line:PointAt(part)
        H.eq(env.IsOurs(), isOurs, part)
    end
    line:PointAt("five")
    env.Click()
    H.eq(env.box.text, "one two three [Linen Cloth] four five six")
    line:Point(line.rows * 20 - 1)
    H.eq(env.IsOurs(), false, "behind the end of its last row")
end)

H.test("the empty part of the window is the game's", function()
    local _, env = Load()
    local line, above = env.Show(Line(env, "short"), Line(env, "gone"))
    above.bottom, above.visible = 112, false
    line:Point(4)
    H.eq(env.IsOurs(), true, "its last character")
    line:Point(5)
    H.eq(env.IsOurs(), false, "right of the text")
    above:Point(1)
    H.eq(env.IsOurs(), false, "a line that has faded")
    env.cursor = { 300, 500 }
    H.eq(env.IsOurs(), false, "above the lines")
    env.Show(Line(env, "")):Point(0)
    H.eq(env.IsOurs(), false, "an empty line")
    -- the corner to resize the window lies on its last line
    env.Show(line):Point(1)
    H.eq(env.IsOurs(), true)
    local corner = env.SELECTED_CHAT_FRAME.ResizeButton
    corner.IsVisible, corner.IsMouseOver = function() return true end, function() return true end
    H.eq(env.IsOurs(), false, "a button of the chat window")
end)

H.test("the line the window cuts off at its top takes no click above the window", function()
    local _, env = Load()
    local line = env.Show(Line(env, "the top line"))
    line.bottom = 292
    env.cursor = { 45 * SCALE, 295 * SCALE }
    H.eq(env.IsOurs(), true)
    H.eq(env.catcher.height, 8 * SCALE)
end)

H.test("a line or a place the client hides is left alone", function()
    local ns, env = Load()
    env.Show(Line(env, SECRET)):Point(0)
    H.eq(env.IsOurs(), false, "a secret line")
    H.eq(select(4, ns.GetChatCopyStatus()), "a line hidden by the game")
    local line = Line(env, "above a secret line")
    env.Show(line):Point(0)
    local GetRect = line.GetRect
    line.GetRect = function() return SECRET, SECRET, SECRET, SECRET end
    H.eq(env.IsOurs(), false, "a secret place")
    line.GetRect = function() end
    H.eq(env.IsOurs(), false, "no place")
    line.GetRect = GetRect
    local Calculate = line.CalculateScreenAreaFromCharacterSpan
    line.CalculateScreenAreaFromCharacterSpan = function() end
    H.eq(env.IsOurs(), false, "a line the client does not measure")
    line.CalculateScreenAreaFromCharacterSpan = function() return SECRET end
    H.eq(env.IsOurs(), false, "a line whose measures are hidden")
    line.CalculateScreenAreaFromCharacterSpan = Calculate
    H.eq(env.IsOurs(), true, "until it does")
end)

H.test("a press that is dragged copies nothing", function()
    local _, env = Load()
    local line = env.Show(Line(env, ADDON_LINE, 60))
    line:PointAt("order")
    env.Press()
    env.cursor[1] = env.cursor[1] + 30
    env.Frame()
    env.cursor[1] = env.cursor[1] - 30
    env.Release()
    H.eq(env.Window(), nil, "also when it comes back")
    env.Press()
    env.cursor[1] = env.cursor[1] + 30
    env.Release()
    H.eq(env.Window(), nil, "a quick one")
    env.Press()
    env.cursor[1] = env.cursor[1] + 3
    env.Release()
    H.eq(env.box.text, ADDON_TEXT, "a hand that shakes still clicks")
end)

H.test("clicks with Shift, Ctrl or Alt and buttons held from elsewhere are the game's", function()
    local _, env = Load()
    local line = env.Show(Line(env, ADDON_LINE, 60))
    line:PointAt("order")
    env.modifier = true
    H.eq(env.IsOurs(), false, "Shift held")
    env.modifier = false
    H.eq(env.IsOurs(), true)
    env.modifier = true
    H.eq(env.IsOurs(), false, "Shift pressed on the text")
    env.modifier, env.mouseDown = false, true
    H.eq(env.IsOurs(), false, "the camera turned over the chat")
    env.mouseDown = false
    H.eq(env.IsOurs(), true)
end)

H.test("a chat window made uninteractable lets every click through", function()
    local _, env = Load()
    env.Show(Line(env, ADDON_LINE, 60)):PointAt("order")
    env.SELECTED_CHAT_FRAME.isUninteractable = true
    H.eq(env.IsOurs(), false)
    env.SELECTED_CHAT_FRAME.isUninteractable = false
    H.eq(env.IsOurs(), true)
end)

H.test("a line that changes under the mouse", function()
    local _, env = Load()
    for what, change in pairs({
        ["another line in its place"] = function(l) l.text = "" end,
        ["a secret line in its place"] = function(l) l.text = SECRET end,
        ["the line faded"] = function(l) l.visible = false end
    }) do
        env.cursor = { 0, 0 }
        env.Frame()
        if env.Window() then env.Window():Hide() end
        local line = env.Show(Line(env, ADDON_LINE, 60))
        line:PointAt("order")
        env.Press()
        change(line)
        env.Frame()
        H.eq(env.catcher.shown, true, what .. ": a click under way keeps its line")
        env.Release()
        H.eq(env.box.text, ADDON_TEXT, what)
        H.eq(env.IsOurs(), false, what)
    end
    -- a new message moves the line up: the one below it is under the mouse now
    local old, new = Line(env, "the old line"), Line(env, "the new line")
    env.Show(old):Point(1)
    H.eq(env.IsOurs(), true)
    old.bottom = 112
    env.Show(new, old)
    env.Window():Hide()
    env.Click()
    H.eq(env.box.text, "the new line")
end)

H.test("looking costs nothing away from the chat, and a line is measured once", function()
    local _, env = Load()
    local line = env.Show(Line(env, TRADE))
    for _ = 1, 5 do env.Frame() end
    H.same({ line.looked, line.measured }, { 0, 0 }, "the mouse is elsewhere")
    for _ = 1, 5 do
        line:PointAt("Shapri")
        env.Frame()
        line:PointAt("WTS")
        env.Frame()
    end
    H.eq(line.measured, 3, "the text and its two links, one time each")
end)

H.test("a link under the mouse is looked at once, before the next look is due", function()
    local _, env = Load()
    env.Show(Line(env, TRADE)):PointAt("2. Trade")
    env.EnterLink(env.SELECTED_CHAT_FRAME, "channel:channel:2", "[2. Trade]")
    H.eq(env.catcher.shown, true)
end)

H.test("one switch turns all copying off, the other one only the click", function()
    local ns, env = Load()
    local fec = env.SlashCmdList.FEC
    local line = env.Show(Line(env, TRADE))
    line:PointAt("WTS")
    H.eq(env.IsOurs(), true)
    ns.SetOption("chatCopyClick", false)
    H.same({ env.catcher.shown, env.ticker }, { false, nil }, "the click is the game's, nothing looks any more")
    env.EnterLink(env.SELECTED_CHAT_FRAME, "channel:channel:2", "[2. Trade]")
    H.eq(env.catcher.shown, false)
    fec("copy")
    H.eq(env.Window().shown, true, "/fec copy still works")

    ns.SetOption("chatCopyClick", true)
    H.eq(env.IsOurs(), true, "on again")
    fec("copy off")
    H.eq(env.LastPrint(), "[FEC] Chat copy: off")
    H.same({ ns.GetSettings().chatCopy, env.catcher.shown, env.Window().shown }, { false, false, false }, "all of it")
    H.eq(env.IsOurs(), false)
    fec("copy")
    H.eq(env.Window().shown, false)
    H.eq(env.LastPrint(), "[FEC] Chat copy is off, /fec copy on turns it on.")
    fec("copy on")
    fec("copy")
    H.eq(env.Window().shown, true)

    fec("off")
    H.eq(env.Window().shown, false, "/fec off")
    fec("copy")
    H.eq(env.LastPrint(), "[FEC] Forever Enhanced Chat is disabled, chat copy works after /fec on.")
    fec("copy maybe")
    H.eq(env.LastPrint(), "[FEC] Failed to execute command. Invalid value 'maybe' for 'copy' (expected on or off)")
end)

H.test("a chat the anonymous mode hides is not copied", function()
    -- what Forever Anonymous Screenshots tells (together_test.lua has the real one)
    local isHidden, Tell = false, nil
    local _, env = Load({ anonymous = { version = 1, IsChatHidden = function() return isHidden end,
        OnChatChanged = function(callback) Tell = callback end } })
    env.SlashCmdList.FEC("copy")
    H.eq(env.Window().shown, true, "the chat is not hidden")
    isHidden = true
    Tell()
    H.eq(env.Window().shown, false, "closed with the chat")
    env.SlashCmdList.FEC("copy")
    H.eq(env.Window().shown, false)
    H.eq(env.LastPrint(), "[FEC] The anonymous mode hides the chat, nothing can be copied from it.")
    isHidden = false
    Tell()
    env.SlashCmdList.FEC("copy")
    H.eq(env.Window().shown, true, "the chat windows stay: so does copying")
end)

H.test("another version of the anonymous mode's AddOn, or none, hides nothing from chat copy", function()
    for _, anonymous in ipairs({ false, { version = 9 }, "text" }) do
        local _, env = Load({ anonymous = anonymous or nil })
        env.SlashCmdList.FEC("copy")
        H.eq(env.Window().shown, true, tostring(anonymous))
        H.eq(#env.printed, 0, "no error")
    end
end)

H.test("loaded in a fight the button is made when it ends", function()
    local _, env = Load({ combat = true })
    env.Show(Line(env, TRADE)):PointAt("WTS")
    H.eq(env.IsOurs(), false)
    H.eq(env.catcher, nil)
    env.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    env.Click()
    H.eq(env.box.text, TRADE_TEXT)
end)

H.test("the window keeps its place, a broken one is dropped", function()
    local place = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 10, y = 600 }
    local _, env = Load({ db = { chatCopyWindow = place } })
    env.SlashCmdList.FEC("copy")
    local point = env.Window().point
    H.same({ point[1], point[3], point[4], point[5] }, { "TOPLEFT", "BOTTOMLEFT", 10, 600 })
    env.Window().GetPoint = function() return "TOP", nil, "TOP", 5, -7 end
    env.Window().scripts.OnDragStop(env.Window())
    H.same(env.ForeverEnhancedChatSettings.chatCopyWindow, { point = "TOP", relPoint = "TOP", x = 5, y = -7 })

    _, env = Load({ db = { chatCopyWindow = { point = "TOP", x = "left" } } })
    H.eq(env.ForeverEnhancedChatSettings.chatCopyWindow, nil)
    env.SlashCmdList.FEC("copy")
    H.eq(env.Window().point[1], "CENTER")
end)
