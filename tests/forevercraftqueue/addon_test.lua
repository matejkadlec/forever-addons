local H = require("harness")

-- ForeverCraftQueue loaded whole on stubs: Add All to Queue and Add to Queue on a faked profession window, Process
-- queue as one press that crafts row after row and across two professions (FRV-220), Stop, a batch that ends early,
-- a craft started outside the queue, a game that wants a key press for a craft or for opening a profession (the wait
-- for a press, the mouse wheel, what is remembered), the window closed under a waiting run (FRV-1000), an edit that wants
-- fewer crafts than the running batch makes (FRV-1001), blocked calls, crafts leaving the queue on
-- UNIT_SPELLCAST_SUCCEEDED, short materials, each row's materials in the panel (FRV-789) and what a click on a row keeps
-- of its promise (FRV-998), recipes no longer known (FRV-999), combat, requirements, cooldowns and recipes that have one
-- (FRV-1002), the crafting station a row needs (FRV-1061), Clear queue with its confirmation, the saved queue at load and the slash commands. The client's answers are
-- faked here; whether the live client gives them like this is the in-game test's job.

local FILES = { "JimsForeverSettings.lua", "Locale.lua", "SettingsList.lua", "Core.lua", "Space.lua",
    "ForeverCraftQueue.lua", "Queue.lua", "Process.lua", "Events.lua", "Commands.lua", "Bags.lua", "StationData.lua",
    "Stations.lua", "Api.lua", "ProfessionButton.lua", "Panel.lua", "SettingsPanel.lua" }

local LEATHERWORKING, COOKING, ALCHEMY = 165, 185, 171
local BOOTS, CLOAK, MEAT = 9207, 3760, 6680
local HIDE, HELMET = 10482, 10546
local OTHER_HIDE, SHOULDERS, ARMOR, TRANSMUTE, FLASK = 10483, 10547, 10548, 17187, 17635
-- two recipes that need a Sewing Machine (FRV-1061)
local LEGGINGS, SECOND = 19097, 19107
local LIGHT_LEATHER, THREAD, BEAR_FLANK = 2318, 2320, 3173
local THICK_HIDE, SALT, CURED = 8169, 8150, 8172
local THORIUM, CRYSTAL, ARCANITE, LOTUS = 12359, 12363, 12360, 13468

local PROFESSION_NAMES = { [LEATHERWORKING] = "Leatherworking", [COOKING] = "Cooking", [ALCHEMY] = "Alchemy" }
local RECIPES = {
    [BOOTS] = { name = "Dusky Boots", skillLine = LEATHERWORKING,
        reagents = { { LIGHT_LEATHER, 8 }, { THREAD, 2 } } },
    [CLOAK] = { name = "Hillman's Cloak", skillLine = LEATHERWORKING, reagents = { { LIGHT_LEATHER, 4 } } },
    [MEAT] = { name = "Smoked Bear Meat", skillLine = COOKING, reagents = { { BEAR_FLANK, 1 } } },
    -- output: the item it makes, for the tests that need to know (FRV-789); makes: units a craft (1)
    [HIDE] = { name = "Cured Thick Hide", skillLine = LEATHERWORKING, output = CURED,
        reagents = { { THICK_HIDE, 1 }, { SALT, 1 } } },
    [HELMET] = { name = "Wild Leather Helmet", skillLine = LEATHERWORKING, reagents = { { CURED, 1 } } },
    [OTHER_HIDE] = { name = "Quick Cured Hide", skillLine = LEATHERWORKING, output = CURED, makes = 2,
        reagents = { { LIGHT_LEATHER, 3 } } },
    [SHOULDERS] = { name = "Wild Leather Shoulders", skillLine = LEATHERWORKING, reagents = { { CURED, 1 } } },
    [ARMOR] = { name = "Wild Leather Vest", skillLine = LEATHERWORKING, reagents = { { CURED, 3 } } },
    [TRANSMUTE] = { name = "Transmute: Arcanite", skillLine = ALCHEMY, output = ARCANITE,
        reagents = { { THORIUM, 1 }, { CRYSTAL, 1 } } },
    [LEGGINGS] = { name = "Devilsaur Leggings", skillLine = LEATHERWORKING, reagents = { { CURED, 1 } } },
    [SECOND] = { name = "Black Dragonscale Leggings", skillLine = LEATHERWORKING, reagents = { { LIGHT_LEATHER, 1 } } },
    [FLASK] = { name = "Arcanite Flask", skillLine = ALCHEMY, reagents = { { ARCANITE, 1 }, { LOTUS, 1 } } }
}
local ITEM_NAMES = { [LIGHT_LEATHER] = "Light Leather", [THREAD] = "Coarse Thread", [BEAR_FLANK] = "Bear Meat",
    [THICK_HIDE] = "Thick Hide", [SALT] = "Deeprock Salt", [CURED] = "Cured Thick Hide", [THORIUM] = "Thorium Bar",
    [CRYSTAL] = "Arcane Crystal", [ARCANITE] = "Arcanite Bar", [LOTUS] = "Black Lotus" }

-- Load the AddOn with the faked client (options.before(env): a change of it before the files load); returns ns, env and what the fakes recorded
local function Load(options)
    options = options or {}
    local ns, env = H.LoadAddon("addons/ForeverCraftQueue", FILES, options.page and function(env)
        -- the game's settings window, for the AddOn's page
        local category = { GetID = function() return 1 end }
        env.Settings = {
            RegisterCanvasLayoutCategory = function() return category end,
            RegisterCanvasLayoutSubcategory = function() return category end,
            RegisterAddOnCategory = function() end
        }
        local create = env.CreateFrame
        env.CreateFrame = function(...)
            local frame = create(...)
            frame.Text = create()
            function frame:SetChecked(on) self.checked = on end
            function frame:GetChecked() return self.checked end
            frame.hooks = {}
            function frame:HookScript(name, fn) self.hooks[name] = fn end
            return frame
        end
    end or options.before)
    -- asked / openAsked: every call of the AddOn with "press" or "auto"; crafted / opened: what the game took
    local seen = { opened = {}, crafted = {}, sounds = {}, asked = {}, openAsked = {} }
    env.clock = 1795400000
    env.Enum = { CraftingReagentType = { Basic = 1 } }
    env.bags = {}
    env.C_Item = {
        GetItemCount = function(id) return env.bags[id] or 0 end,
        GetItemNameByID = function(id) return ITEM_NAMES[id] end
    }
    -- the profession window: env.profession is the open one (nil: none), env.selected the recipe it shows
    env.requirements = {}
    env.cooldowns = {}
    env.C_TradeSkillUI = {
        GetBaseProfessionInfo = function()
            local id = env.profession or 0
            return { professionID = id, professionName = PROFESSION_NAMES[id] or "" }
        end,
        IsDataSourceChanging = function() return false end,
        IsNPCCrafting = function() return false end,
        IsTradeSkillLinked = function() return env.linked == true end,
        IsTradeSkillGuild = function() return false end,
        GetRemainingRecasts = function() return env.recasts or 0 end,
        GetRecipeRequirements = function(id) return env.requirements[id] or {} end,
        -- cooldown, isDayCooldown, charges, maxCharges (env.cooldowns[recipeID] = { seconds, charges })
        -- with env.cooldownOpenOnly the game answers only for the open profession's recipes
        GetRecipeCooldown = function(id)
            local cooldown = env.cooldowns[id]
            if env.cooldownOpenOnly and RECIPES[id].skillLine ~= env.profession then return nil end
            if cooldown then return cooldown[1], false, cooldown[2] or 0, cooldown[2] and 2 or 0 end
        end,
        GetRecipeSchematic = function(id)
            local slots = {}
            for _, reagent in ipairs(RECIPES[id].reagents) do
                slots[#slots + 1] = { reagentType = 1, quantityRequired = reagent[2], reagents = { { itemID = reagent[1] } } }
            end
            -- a slot of another type (a finishing reagent) is not a normal material
            slots[#slots + 1] = { reagentType = 2, quantityRequired = 1, reagents = { { itemID = 99999 } } }
            local output, makes = RECIPES[id].output, RECIPES[id].makes or 1
            return { reagentSlotSchematics = slots, outputItemID = output, quantityMin = output and makes,
                quantityMax = output and makes }
        end,
        -- the window's list (env.listed, every one learned but env.unlearned); with env.learnedOpenOnly the game calls a
        -- closed profession's recipes not learned
        GetFilteredRecipeIDs = function() return env.listed or {} end,
        GetRecipeInfo = function(id)
            local closed = env.learnedOpenOnly and RECIPES[id].skillLine ~= env.profession
            return { recipeID = id, name = RECIPES[id].name, icon = 132539, learned = env.unlearned ~= id and not closed }
        end,
        -- the faked game opens a profession inside the call (the old one closes, the new one shows), unless
        -- env.openLater (the test opens it), options.openFails (it answers false) or env.openNeedsPress outside a
        -- press (it answers yes and does nothing)
        OpenTradeSkill = function(skillLine)
            seen.openAsked[#seen.openAsked + 1] = { skillLine, env.pressing and "press" or "auto" }
            if env.openNeedsPress and not env.pressing then return true end
            seen.opened[#seen.opened + 1] = skillLine
            if options.openFails then return false end
            if not env.openLater then
                if env.profession then env.FireEvent("TRADE_SKILL_CLOSE") end
                env.profession = skillLine
                env.FireEvent("TRADE_SKILL_SHOW")
            end
            return true
        end,
        -- the faked game starts a batch (env.batch, a cast shows), unless outside a press env.blockCraft (it blocks
        -- the call) or env.needsPress (it does nothing), or env.refuse (its error text, no cast)
        CraftRecipe = function(recipeID, casts)
            seen.asked[#seen.asked + 1] = { recipeID, casts, env.pressing and "press" or "auto" }
            if env.blockCraft and not env.pressing then
                env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverCraftQueue", "C_TradeSkillUI.CraftRecipe()")
                return
            end
            if env.needsPress and not env.pressing then return end
            if env.refuse then
                env.FireEvent("UI_ERROR_MESSAGE", 51, env.refuse)
                return
            end
            seen.crafted[#seen.crafted + 1] = { recipeID, casts }
            env.batch = { recipeID = recipeID, left = casts }
            env.casting = true
            env.FireEvent("UNIT_SPELLCAST_START", "player", "Cast-1", recipeID, 1)
        end
    }
    env.casting = false
    env.UnitCastingInfo = function()
        if env.casting then
            return "Dusky Boots", "Dusky Boots", 1, 0, 45000, true
        end
        if env.otherCast then
            return "Hearthstone", "Hearthstone", 1, 0, 10000, false
        end
    end
    env.UnitChannelInfo = function() end
    env.IsPlayerMoving = function() return env.moving == true end
    env.combat = false
    env.InCombatLockdown = function() return env.combat end
    env.SOUNDKIT = { IG_QUEST_LIST_COMPLETE = 878, READY_CHECK = 8960, MAP_PING = 3175 }
    env.PlaySound = function(kit) seen.sounds[#seen.sounds + 1] = kit end
    env.C_AddOns.IsAddOnLoaded = function() return false end
    env.GameTooltip = env.CreateFrame()
    -- Blizzard's scroll list, enough for the panel to build
    env.CreateScrollBoxListLinearView = function() return env.CreateFrame() end
    env.ScrollUtil = { InitScrollBoxListWithScrollBar = function() end, AddManagedScrollBarVisibilityBehavior = function() end }
    -- Blizzard's drag behavior: what the panel sets on it (drag.set.NotifyDragStart, ...); a test plays the mouse with
    -- drag.Start, Over, Drop and Out
    env.DragIntersectionArea = { Below = 1, Above = 2, Inside = 3 }
    env.ScrollUtil.AddLinearDragBehavior = function(box)
        local drag = { set = {}, candidate = {}, scrollBox = box, delegate = env.CreateFrame(), aborted = 0 }
        env.drag = drag
        for _, name in ipairs({ "Reorderable", "DragRelativeToCursor", "AreaIntersectMargin", "CursorFactory",
            "NotifyDragStart", "DropEnter", "PostDrop" }) do
            drag["Set" .. name] = function(_, value) drag.set[name] = value end
        end
        local source
        function drag:GetDragging() return source ~= nil end
        function drag:ClearCandidate() for key in pairs(self.candidate) do self.candidate[key] = nil end end
        function drag:AbortDrag() self.aborted = self.aborted + 1 end
        function drag.Start(rowFrame)
            source = { elementData = rowFrame.element }
            drag.set.NotifyDragStart(rowFrame, true)
        end
        function drag.Over(rowFrame, area)
            drag.candidate.frame, drag.candidate.elementData, drag.candidate.area = rowFrame, rowFrame.element, area
        end
        function drag.Drop()
            local dropped, target = source, drag.candidate.elementData
            source = nil
            if target then drag.set.PostDrop({ sourceData = dropped, destinationData = { elementData = target } }) end
            drag:ClearCandidate()
        end
        function drag.delegate:GetScript(name) return name == "OnDragStop" and drag.Drop or nil end
        return drag
    end
    env.CreateAnchor = function() return {} end
    env.CreateDataProvider = function(data) return data end
    env.ScrollBoxConstants = { RetainScrollPosition = true }
    if options.saved then
        env.ForeverCraftQueueDB = options.saved
    end
    if options.settings then
        env.ForeverCraftQueueSettings = options.settings
    end
    -- the playing character: { first name, surname }
    if options.name then
        env.UnitNameUnmodified = function() return options.name[1], options.name[2] end
        env.RegionalUniqueNamesEnabled = function() return true end
        env.UnitClass = function() return "Hunter", "HUNTER", 3 end
    end
    env.FlashClientIcon = function() seen.flashes = (seen.flashes or 0) + 1 end
    -- the client build (GetBuildInfo's version and build), when the test needs one
    if options.build then
        env.GetBuildInfo = function() return options.build[1], options.build[2] end
    end
    env.FireEvent("ADDON_LOADED", "ForeverCraftQueue")
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    env.printed = {}
    return ns, env, seen
end

-- The profession window of Blizzard_Professions, loaded on demand: its crafting page with the selected recipe, the
-- count box, Create and the count Create All shows (env.craftable, the page's GetCraftableCount); the window keeps
-- the scripts hooked onto it (frame.hooks.OnShow runs what its OnShow would)
local function LoadProfessionWindow(env)
    local frame = env.CreateFrame(nil, "ProfessionsFrame")
    frame.hooks = {}
    function frame:HookScript(name, fn) self.hooks[name] = fn end
    -- the side tabs the docked panel steps past (hidden: the panel takes its fallback room)
    frame.ProfessionsOverviewTab = env.CreateFrame()
    local page = env.CreateFrame()
    frame.CraftingPage = page
    page.SchematicForm = env.CreateFrame()
    page.SchematicForm.TrackRecipeCheckbox = env.CreateFrame()
    page.SchematicForm.GetRecipeInfo = function()
        local recipe = RECIPES[env.selected]
        return { recipeID = env.selected, name = recipe.name, icon = 132539, learned = true }
    end
    env.countBox = 1
    page.CreateMultipleInputBox = env.CreateFrame()
    page.CreateMultipleInputBox:Show()
    page.CreateMultipleInputBox.GetValue = function() return env.countBox end
    page.CreateButton = env.CreateFrame()
    page.CreateButton:Show()
    page.CreateAllButton = env.CreateFrame()
    env.craftable = 1
    page.GetCraftableCount = function() return env.craftable end
    page.ValidateControls = function() end
    env.FireEvent("ADDON_LOADED", "Blizzard_Professions")
    return page
end

-- Open a profession window (the game's answer to OpenTradeSkill or a cast)
local function OpenWindow(env, skillLine)
    env.profession = skillLine
    env.FireEvent("TRADE_SKILL_SHOW")
end

local function CloseWindow(env)
    env.profession = nil
    env.FireEvent("TRADE_SKILL_CLOSE")
end

-- A successful cast of a recipe
local function Crafted(env, recipeID, times)
    for _ = 1, times or 1 do
        env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", recipeID, 1)
    end
end

-- A press of Process queue (the button, the key)
local function Press(ns, env)
    env.pressing = true
    ns.Process()
    env.pressing = false
end

-- The running batch makes count crafts (all that are left by default); with none left its cast is over
local function Make(env, count)
    local batch = env.batch
    for _ = 1, count or batch.left do
        batch.left = batch.left - 1
        env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", batch.recipeID, 1)
    end
    if batch.left < 1 then
        env.casting = false
        env.batch = nil
    end
end

-- The running batch is cut short (moving, another cast); the game says why
local function Interrupt(env, message)
    local batch = env.batch
    env.casting = false
    env.batch = nil
    env.FireEvent("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-1", batch.recipeID, "Player-1", 1)
    if message then env.FireEvent("UI_ERROR_MESSAGE", 51, message) end
end

-- Seconds pass: a going run looks at the game from its OnUpdate (none is set while no run goes), delayed redraws run
local function Wait(env, seconds)
    env.clock = env.clock + seconds
    local frame = env.ForeverCraftQueueEventFrame
    if frame.scripts.OnUpdate then
        frame.scripts.OnUpdate(frame, 1)
    end
    env.FlushTimers()
end

-- What the game allowed without a key press, as saved: craft, open, the blocked call
local function AutoState(env)
    local auto = env.ForeverCraftQueueSettings.auto
    return auto.craft, auto.open, auto.blocked
end

-- The queue's rows as "name xcount"
local function Rows(ns)
    local rows = {}
    for _, row in ipairs(ns.Queue()) do
        rows[#rows + 1] = row.name .. " x" .. row.count
    end
    return table.concat(rows, ", ")
end

-- The chat lines that contain a text
local function Printed(env, text)
    local found = {}
    for _, line in ipairs(env.printed) do
        if line:find(text, 1, true) then found[#found + 1] = line end
    end
    return found
end

-- Queue a recipe from the profession window with Add All to Queue while Create All shows count (opens that
-- profession first)
local function Queue(ns, env, recipeID, count)
    OpenWindow(env, RECIPES[recipeID].skillLine)
    env.selected = recipeID
    env.craftable = count
    env.ForeverCraftQueueAddAllButton.scripts.OnClick()
end

--------------------------------------------------------------------------------
-- Add All to Queue and Add to Queue
--------------------------------------------------------------------------------

H.test("Add All to Queue queues the count Create All shows (not the count box's) with the normal materials", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    H.eq(env.ForeverCraftQueueAddAllButton.text, "Add All to Queue", "label")
    OpenWindow(env, LEATHERWORKING)
    env.selected = BOOTS
    env.countBox = 3
    env.craftable = 19
    env.ForeverCraftQueueAddAllButton.scripts.OnClick()
    H.eq(Rows(ns), "Dusky Boots x19", "queue")
    local row = ns.Queue()[1]
    H.eq(row.skillLine, LEATHERWORKING, "skill line")
    H.eq(row.profession, "Leatherworking", "profession")
    H.same(row.reagents, { { itemID = LIGHT_LEATHER, need = 8, name = "Light Leather" },
        { itemID = THREAD, need = 2, name = "Coarse Thread" } }, "materials")
    H.eq(#Printed(env, "Added to the craft queue: |cFFFF8000Dusky Boots x19"), 1, "chat")
end)

H.test("a second click sets the queued count to Create All's: 19 stays 19, not 38; fewer materials lower it", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 19)
    Queue(ns, env, BOOTS, 19)
    H.eq(Rows(ns), "Dusky Boots x19", "not 38")
    H.eq(#Printed(env, "Craft queue updated: |cFFFF8000Dusky Boots x19 (was x19)"), 1, "chat says it was set")
    Queue(ns, env, BOOTS, 7)
    H.eq(Rows(ns), "Dusky Boots x7", "lowered")
    H.eq(#Printed(env, "Dusky Boots x7 (was x19)"), 1, "chat")
end)

H.test("with materials for none the button is off, its tooltip says why, and a click queues nothing", function()
    local ns, env = Load()
    local page = LoadProfessionWindow(env)
    local button = env.ForeverCraftQueueAddAllButton
    button.SetEnabled = function(self, on) self.enabled = on end
    local lines = {}
    env.GameTooltip.AddLine = function(_, text) lines[#lines + 1] = text end
    OpenWindow(env, LEATHERWORKING)
    env.selected = BOOTS
    env.craftable = 0
    page:ValidateControls()
    H.eq(button:IsShown(), true, "still shown")
    H.eq(button.enabled, false, "disabled at 0")
    button.scripts.OnEnter(button)
    H.eq(#lines, 2, "description and reason")
    H.eq(lines[2], "Your bags hold the materials for none.", "the reason")
    button.scripts.OnClick()
    H.eq(#ns.Queue(), 0, "nothing queued")
    H.eq(#Printed(env, "Your bags hold the materials for none"), 1, "the error")
    -- Blizzard runs ValidateControls on bag updates; a tooltip open on the button follows
    env.GameTooltip.IsOwned = function(_, frame) return frame == button end
    lines = {}
    env.craftable = 2
    page:ValidateControls()
    H.eq(button.enabled, true, "usable again")
    H.eq(#lines, 1, "the open tooltip lost its reason")
end)

H.test("when the page cannot count, the game's count of the recipe list is used", function()
    local ns, env = Load()
    local page = LoadProfessionWindow(env)
    page.GetCraftableCount = function() error("no transaction") end
    env.C_TradeSkillUI.GetCraftableCount = function(recipeID) return recipeID == BOOTS and 5 or 0 end
    OpenWindow(env, LEATHERWORKING)
    env.selected = BOOTS
    env.ForeverCraftQueueAddAllButton.scripts.OnClick()
    H.eq(Rows(ns), "Dusky Boots x5", "the game's count")
end)

H.test("Add to Queue queues the count box's number (what Create would make), not Create All's", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    H.eq(env.ForeverCraftQueueAddButton.text, "Add to Queue", "label")
    OpenWindow(env, LEATHERWORKING)
    env.selected = BOOTS
    env.craftable = 23
    env.countBox = 13
    env.ForeverCraftQueueAddButton.scripts.OnClick()
    H.eq(Rows(ns), "Dusky Boots x13", "the box's number")
    H.eq(ns.Queue()[1].skillLine, LEATHERWORKING, "the row's data, as Add All to Queue reads it")
    H.eq(#ns.Queue()[1].reagents, 2, "materials")
    H.eq(#Printed(env, "Added to the craft queue: |cFFFF8000Dusky Boots x13"), 1, "chat")
end)

H.test("Add to Queue sets a queued recipe to the box's number, and Add All to Queue back to Create All's", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 23)
    H.eq(Rows(ns), "Dusky Boots x23", "queued by Add All to Queue")
    env.countBox = 13
    env.ForeverCraftQueueAddButton.scripts.OnClick()
    H.eq(Rows(ns), "Dusky Boots x13", "set to 13, not 36")
    H.eq(#Printed(env, "Craft queue updated: |cFFFF8000Dusky Boots x13 (was x23)"), 1, "chat says it was set")
    env.countBox = 40
    env.ForeverCraftQueueAddButton.scripts.OnClick()
    H.eq(Rows(ns), "Dusky Boots x40", "queued as the box says, no cap of our own (Blizzard clamps the box)")
    env.ForeverCraftQueueAddAllButton.scripts.OnClick()
    H.eq(Rows(ns), "Dusky Boots x23", "Add All to Queue sets it to Create All's count")
end)

H.test("a count box that cannot answer queues 1, the box's lowest number", function()
    local ns, env = Load()
    local page = LoadProfessionWindow(env)
    page.CreateMultipleInputBox.GetValue = function() error("no box") end
    OpenWindow(env, LEATHERWORKING)
    env.selected = BOOTS
    env.craftable = 5
    env.ForeverCraftQueueAddButton.scripts.OnClick()
    H.eq(Rows(ns), "Dusky Boots x1", "one")
    env.countBox = 0
    page.CreateMultipleInputBox.GetValue = function() return env.countBox end
    env.ForeverCraftQueueAddButton.scripts.OnClick()
    H.eq(Rows(ns), "Dusky Boots x1", "a 0 in the box is no count either")
end)

H.test("with materials for none Add to Queue is off like Add All to Queue, its tooltip says why, a click queues nothing",
    function()
        local ns, env = Load()
        local page = LoadProfessionWindow(env)
        local add, all = env.ForeverCraftQueueAddButton, env.ForeverCraftQueueAddAllButton
        add.SetEnabled = function(self, on) self.enabled = on end
        all.SetEnabled = add.SetEnabled
        local title
        local lines = {}
        env.GameTooltip.SetText = function(_, text) title = text end
        env.GameTooltip.AddLine = function(_, text) lines[#lines + 1] = text end
        OpenWindow(env, LEATHERWORKING)
        env.selected = BOOTS
        env.countBox = 13
        env.craftable = 0
        page:ValidateControls()
        H.eq(add:IsShown(), true, "still shown")
        H.eq(add.enabled, false, "disabled at 0")
        H.eq(all.enabled, false, "Add All to Queue too")
        add.scripts.OnEnter(add)
        H.eq(title, "Add to Queue", "its own title")
        H.eq(#lines, 2, "description and reason")
        H.eq(lines[1]:find("the number in the box next to Create All", 1, true) ~= nil, true, "what it does")
        H.eq(lines[2], "Your bags hold the materials for none.", "the reason")
        add.scripts.OnClick()
        H.eq(#ns.Queue(), 0, "nothing queued")
        H.eq(#Printed(env, "Your bags hold the materials for none"), 1, "the error")
        -- an open tooltip follows the bags (Blizzard runs ValidateControls on bag updates)
        env.GameTooltip.IsOwned = function(_, frame) return frame == add end
        lines = {}
        env.craftable = 2
        page:ValidateControls()
        H.eq(add.enabled, true, "usable again")
        H.eq(all.enabled, true, "both")
        H.eq(#lines, 1, "the open tooltip lost its reason")
    end)

H.test("both add buttons show only while Blizzard shows Create; Open Queue stays while the AddOn is on", function()
    local _, env = Load()
    local page = LoadProfessionWindow(env)
    H.eq(env.ForeverCraftQueueAddButton:IsShown(), true, "Add to Queue")
    H.eq(env.ForeverCraftQueueAddAllButton:IsShown(), true, "Add All to Queue")
    H.eq(env.ForeverCraftQueueOpenButton.text, "Open Queue", "Open Queue's label")
    page.CreateButton:Hide()
    page:ValidateControls()
    H.eq(env.ForeverCraftQueueAddButton:IsShown(), false, "Add to Queue hidden with Create")
    H.eq(env.ForeverCraftQueueAddAllButton:IsShown(), false, "Add All to Queue hidden with Create")
    H.eq(env.ForeverCraftQueueOpenButton:IsShown(), true, "Open Queue stays")
    page.CreateButton:Show()
    env.SlashCmdList.FCQ("off")
    H.eq(env.ForeverCraftQueueAddButton:IsShown(), false, "off: Add to Queue hidden")
    H.eq(env.ForeverCraftQueueOpenButton:IsShown(), false, "off: Open Queue hidden")
end)

H.test("the panel opens only when asked for: Open Queue, not Add All to Queue or the profession window", function()
    local ns, env = Load({ settings = { autoOpen = false, openOnAdd = false } })
    LoadProfessionWindow(env)
    H.eq(env.ForeverCraftQueueOpenButton:IsShown(), true, "Open Queue shown")
    Queue(ns, env, BOOTS, 3)
    env.ProfessionsFrame:Show()
    env.ProfessionsFrame.hooks.OnShow()
    H.eq(env.ForeverCraftQueueFrame, nil, "no panel yet")
    env.ForeverCraftQueueOpenButton.scripts.OnClick()
    H.eq(env.ForeverCraftQueueFrame:IsShown(), true, "Open Queue shows it")
    H.eq(env.ForeverCraftQueueFrame.docked, true, "docked to the open window")
    env.ProfessionsFrame.hooks.OnHide()
    H.eq(env.ForeverCraftQueueFrame:IsShown(), false, "hides with the window")
    env.clock = env.clock + 5
    env.ProfessionsFrame.hooks.OnShow()
    H.eq(env.ForeverCraftQueueFrame:IsShown(), false, "the window does not reopen it")
end)

H.test("a profession window that hides and shows again at once (a switch of professions) keeps its docked panel", function()
    local ns, env = Load({ settings = { autoOpen = false } })
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 3)
    env.ProfessionsFrame:Show()
    env.ForeverCraftQueueOpenButton.scripts.OnClick()
    H.eq(env.ForeverCraftQueueFrame.docked, true, "docked")
    env.ProfessionsFrame.hooks.OnHide()
    H.eq(env.ForeverCraftQueueFrame:IsShown(), false, "hides with the window")
    env.clock = env.clock + 0.2
    env.ProfessionsFrame.hooks.OnShow()
    H.eq(env.ForeverCraftQueueFrame:IsShown(), true, "back with the window")
    -- a panel you closed yourself stays closed
    env.ForeverCraftQueueFrame:Hide()
    env.ProfessionsFrame.hooks.OnHide()
    env.ProfessionsFrame.hooks.OnShow()
    H.eq(env.ForeverCraftQueueFrame:IsShown(), false, "not reopened")
end)

H.test("a panel that is open docks when the profession window opens", function()
    local _, env = Load({ settings = { autoOpen = false } })
    LoadProfessionWindow(env)
    env.ForeverCraftQueueOpenButton.scripts.OnClick()
    H.eq(env.ForeverCraftQueueFrame.docked, false, "free while no window is open")
    env.ProfessionsFrame:Show()
    env.ProfessionsFrame.hooks.OnShow()
    H.eq(env.ForeverCraftQueueFrame:IsShown(), true, "still shown")
    H.eq(env.ForeverCraftQueueFrame.docked, true, "docked")
end)

-- What opens the panel with these settings: { the profession window, Add All to Queue, another AddOn's recipe }
local function OpenedBy(settings)
    local ns, env = Load({ settings = settings })
    LoadProfessionWindow(env)
    local function TakeShown()
        local panel = env.ForeverCraftQueueFrame
        local shown = panel ~= nil and panel:IsShown() == true
        if panel then panel:Hide() end
        return shown
    end
    env.ProfessionsFrame:Show()
    env.ProfessionsFrame.hooks.OnShow()
    local byWindow = TakeShown()
    Queue(ns, env, BOOTS, 1)
    local byButton = TakeShown()
    env.ForeverCraftQueueAPI.SetRecipe({ recipeID = MEAT, name = "Smoked Bear Meat", skillLine = COOKING,
        profession = "Cooking", reagents = { { itemID = BEAR_FLANK, need = 1 } } }, 2)
    H.eq(#ns.Queue(), 2, "both queued")
    return { byWindow, byButton, TakeShown() }
end

H.test("the profession window and an added recipe open the panel each by its own option (FRV-1209)", function()
    H.same(OpenedBy({ autoOpen = true, openOnAdd = false }), { true, false, false }, "only the window")
    H.same(OpenedBy({ autoOpen = false, openOnAdd = true }), { false, true, true }, "only adding")
    H.same(OpenedBy({ autoOpen = true, openOnAdd = true }), { true, true, true }, "both")
    H.same(OpenedBy({ autoOpen = false, openOnAdd = false }), { false, false, false }, "none")
    H.same(OpenedBy(nil), { true, false, false }, "a new install")
end)

H.test("a window that is not your own crafting (a linked list) adds nothing", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    env.linked = true
    Queue(ns, env, BOOTS, 3)
    H.eq(#ns.Queue(), 0, "rows")
    H.eq(#Printed(env, "Failed to add the recipe"), 1, "error")
end)

--------------------------------------------------------------------------------
-- Process queue: one press crafts the queue (FRV-220)
--------------------------------------------------------------------------------

local PLENTY = { [LIGHT_LEATHER] = 1000, [THREAD] = 1000, [BEAR_FLANK] = 1000 }

H.test("two rows of one profession: one press crafts both, the second starts when the first batch ends", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, CLOAK, 1)
    env.bags = PLENTY
    env.printed = {}
    H.eq(select(1, ns.ProcessState()), "Process queue", "button before")
    Press(ns, env)
    H.same(seen.crafted, { { BOOTS, 2 } }, "the first row as one batch")
    local label, status = ns.ProcessState()
    H.eq(label, "Stop", "the button while it runs")
    H.eq(status, "Crafting 2 Dusky Boots (row 1 of 2), next: 1 Hillman's Cloak", "status")
    Make(env, 1)
    H.eq(select(2, ns.ProcessState()), "Crafting 1 Dusky Boots (row 1 of 2), next: 1 Hillman's Cloak", "one made")
    Make(env)
    H.eq(Rows(ns), "Hillman's Cloak x1", "boots done")
    Wait(env, 0.3)
    H.eq(#seen.crafted, 1, "the last product is still on its way")
    Wait(env, 0.3)
    H.same(seen.crafted[2], { CLOAK, 1 }, "the next row by itself")
    H.same(seen.asked[2], { CLOAK, 1, "auto" }, "without a press")
    H.eq(select(2, ns.ProcessState()), "Crafting 1 Hillman's Cloak (row 2 of 2)", "status of the last row")
    Make(env)
    H.eq(#ns.Queue(), 0, "empty")
    H.eq(#Printed(env, "Craft queue done: |cFFFF80002 recipes, 3 crafts"), 1, "done line")
    local enabled
    label, status, enabled = ns.ProcessState()
    H.eq(label, "Process queue", "the button afterwards")
    H.eq(status, "Queue done: 2 recipes, 3 crafts", "status at the end")
    H.eq(enabled, false, "off for an empty queue")
    H.same(seen.sounds, { 878 }, "done sound")
    H.eq(#Printed(env, "The game starts the next row without a key press"), 1, "said once what the game allows")
    H.eq(env.ForeverCraftQueueSettings.auto.craft, true, "and kept")
    H.eq(env.ForeverCraftQueueEventFrame.scripts.OnUpdate, nil, "the run's clock stops")
    H.eq(#Printed(env, "waits for a key press"), 0, "no press asked for")
end)

H.test("three rows of two professions: one press opens, crafts, opens the other profession and crafts on", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, MEAT, 3)
    Queue(ns, env, CLOAK, 1)
    CloseWindow(env)
    env.bags = PLENTY
    env.printed = {}
    H.eq(select(2, ns.ProcessState()), "Next: Dusky Boots. Opens Leatherworking first.", "status before")
    -- no window open: the press opens Leatherworking and, with its window there inside the call, crafts
    Press(ns, env)
    H.same(seen.opened, { LEATHERWORKING }, "opened")
    H.same(seen.crafted, { { BOOTS, 2 } }, "boots with the same press")
    Make(env)
    -- the meat needs Cooking: opened without a press (the old window closes, the new one shows)
    Wait(env, 0.6)
    H.same(seen.openAsked[2], { COOKING, "auto" }, "Cooking asked for without a press")
    H.eq(select(1, ns.ProcessState()), "Stop", "still running")
    Wait(env, 0.2)
    H.same(seen.crafted[2], { MEAT, 3 }, "meat")
    H.same(seen.asked[2], { MEAT, 3, "auto" }, "without a press")
    Make(env)
    Wait(env, 0.6)
    H.same(seen.opened[3], LEATHERWORKING, "Leatherworking again")
    Wait(env, 0.2)
    H.same(seen.crafted[3], { CLOAK, 1 }, "cloak")
    Make(env)
    H.eq(#ns.Queue(), 0, "empty")
    H.eq(#Printed(env, "Craft queue done: |cFFFF80003 recipes, 6 crafts"), 1, "done line")
    H.same(seen.sounds, { 878 }, "done sound only")
    H.eq(#Printed(env, "The game opens another profession without a key press"), 1, "said once")
    H.eq(env.ForeverCraftQueueSettings.auto.open, true, "kept")
    H.eq(#Printed(env, "Craft queue stopped"), 0, "a window that only switches ends nothing")
end)

H.test("a profession that opens a moment after the press: the status says so and the row is crafted once it is open", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, MEAT, 3)
    CloseWindow(env)
    env.bags = PLENTY
    env.openLater = true
    Press(ns, env)
    H.same(seen.opened, { COOKING }, "asked")
    local label, status = ns.ProcessState()
    H.eq(label, "Stop", "running")
    H.eq(status, "Opening Cooking for 3 Smoked Bear Meat...", "status")
    Wait(env, 1)
    H.eq(#seen.crafted, 0, "not before it is open")
    OpenWindow(env, COOKING)
    Wait(env, 0.2)
    H.same(seen.crafted, { { MEAT, 3 } }, "crafted")
    H.same(seen.opened, { COOKING }, "asked once")
end)

H.test("Stop halts after the current batch; Process queue goes on from there", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, CLOAK, 1)
    env.bags = PLENTY
    env.printed = {}
    Press(ns, env)
    H.eq(select(1, ns.ProcessState()), "Stop", "running")
    Press(ns, env)
    local label, status = ns.ProcessState()
    H.eq(label, "Process queue", "the button takes the stop back")
    H.eq(status, "Stopping after this batch. Press Process queue to go on instead.", "status")
    H.eq(#Printed(env, "The craft queue stops after this batch"), 1, "chat")
    H.eq(#seen.asked, 1, "the batch is left alone")
    Make(env)
    Wait(env, 0.6)
    H.eq(#seen.crafted, 1, "nothing more starts")
    label, status = ns.ProcessState()
    H.eq(label, "Process queue", "button")
    H.eq(status, "Stopped. Process queue goes on from here.", "status")
    H.eq(Rows(ns), "Hillman's Cloak x1", "the rest stays queued")
    H.same(seen.sounds, {}, "your own Stop calls no one")
    Press(ns, env)
    H.same(seen.crafted[2], { CLOAK, 1 }, "goes on")
end)

H.test("a Stop taken back lets the run go on", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, CLOAK, 1)
    env.bags = PLENTY
    env.printed = {}
    Press(ns, env)
    Press(ns, env)
    Press(ns, env)
    H.eq(#Printed(env, "The craft queue goes on"), 1, "chat")
    H.eq(select(1, ns.ProcessState()), "Stop", "running again")
    Make(env)
    Wait(env, 0.6)
    H.same(seen.crafted[2], { CLOAK, 1 }, "the next row by itself")
end)

H.test("a batch that ends early (an interrupt) stops the run with the game's words; the rest stays queued", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 5)
    Queue(ns, env, CLOAK, 1)
    env.bags = PLENTY
    env.printed = {}
    Press(ns, env)
    H.same(seen.crafted[1], { BOOTS, 5 }, "batch")
    Make(env, 2)
    Interrupt(env, "Interrupted")
    Wait(env, 0.6)
    local label, status = ns.ProcessState()
    H.eq(label, "Process queue", "button")
    H.eq(status, "Stopped: the batch of Dusky Boots ended early, 2 of 5 made (Interrupted). "
        .. "Process queue goes on from here.", "status")
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000the batch of Dusky Boots ended early, 2 of 5 made (Interrupted)"),
        1, "chat")
    H.same(seen.sounds, { 3175 }, "a sound calls you")
    H.eq(Rows(ns), "Dusky Boots x3, Hillman's Cloak x1", "rest")
    Wait(env, 10)
    H.eq(#seen.crafted, 1, "nothing starts by itself")
    Press(ns, env)
    H.same(seen.crafted[2], { BOOTS, 3 }, "the rest as the next batch")
    H.eq(select(2, ns.ProcessState()), "Crafting 3 Dusky Boots (row 1 of 2), next: 1 Hillman's Cloak", "status")
end)

H.test("a batch from the game's own Create does not lock the queue: its crafts count, a press joins it", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 3)
    Queue(ns, env, CLOAK, 1)
    env.bags = PLENTY
    env.printed = {}
    -- Create All of the boots, not started by the queue
    env.casting = true
    env.batch = { recipeID = BOOTS, left = 3 }
    local label, status, enabled = ns.ProcessState()
    H.eq(label, "Process queue", "button")
    H.eq(status, "A craft is running. Press Process queue and the queue goes on when it ends.", "status")
    H.eq(enabled, true, "the press is taken")
    Make(env)
    H.eq(Rows(ns), "Hillman's Cloak x1", "its crafts leave the queue")
    Wait(env, 5)
    H.eq(#seen.asked, 0, "its end starts nothing by itself")
    H.eq(select(2, ns.ProcessState()), "Next: Hillman's Cloak x1", "the queue is free")
    -- a press during a craft that is not the queue's
    env.casting = true
    env.batch = { recipeID = 12345, left = 1 }
    Press(ns, env)
    H.eq(#seen.asked, 0, "the running craft is left alone")
    label, status = ns.ProcessState()
    H.eq(label, "Stop", "the run goes")
    H.eq(status, "Crafting (started outside the queue). The queue goes on when this batch ends.", "status")
    H.eq(#Printed(env, "The craft queue goes on when the running batch ends"), 1, "chat")
    Make(env)
    Wait(env, 0.6)
    H.same(seen.crafted, { { CLOAK, 1 } }, "then the queue's row")
end)

H.test("casts left of a batch keep it running between two casts; a count that stays without a cast is stale", function()
    local ns, env = Load()
    env.recasts = 4
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 12345, 1)
    H.eq(ns.IsCrafting(), true, "between two casts")
    env.clock = env.clock + 2
    H.eq(ns.IsCrafting(), true, "the next cast may come late")
    env.clock = env.clock + 2
    H.eq(ns.IsCrafting(), false, "no cast for too long: the batch ended early")
    env.casting = true
    H.eq(ns.IsCrafting(), true, "a cast shows")
end)

H.test("the game wants a key press for every craft: the run waits with Continue, the wheel does it, and it is learned", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    env.needsPress = true
    env.bags = PLENTY
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, CLOAK, 1)
    env.printed = {}
    Press(ns, env)
    H.same(seen.crafted, { { BOOTS, 2 } }, "the press crafts")
    Make(env)
    Wait(env, 0.6)
    H.same(seen.asked[2], { CLOAK, 1, "auto" }, "tried without a press")
    H.eq(#seen.crafted, 1, "the game does nothing")
    Wait(env, 2)
    local label, status = ns.ProcessState()
    H.eq(label, "Stop", "the game gets its time")
    H.eq(status, "Starting 1 Hillman's Cloak (row 2 of 2)", "no cast yet: starting, not crafting")
    Wait(env, 1.1)
    label, status = ns.ProcessState()
    H.eq(label, "Continue", "the press is ready")
    H.eq(status, "The game wants a key press here: press Continue, your Process queue key or scroll the mouse wheel "
        .. "to craft 1 Hillman's Cloak.", "status")
    H.eq(#Printed(env, "The craft queue waits for a key press: |cFFFF8000Continue crafts 1 Hillman's Cloak"), 1, "chat")
    H.same(seen.sounds, { 3175 }, "a sound calls you")
    local catcher = env.ForeverCraftQueueWheelCatcher
    H.eq(catcher:IsShown(), true, "the mouse wheel is taken")
    -- one wheel step is the key press
    env.pressing = true
    catcher.scripts.OnMouseWheel(catcher, 1)
    env.pressing = false
    H.same(seen.crafted[2], { CLOAK, 1 }, "crafted")
    H.eq(catcher:IsShown(), false, "the wheel is free again")
    H.eq(env.ForeverCraftQueueSettings.auto.craft, nil, "once is not enough to stop trying")
    Make(env)
    H.eq(#Printed(env, "Craft queue done:"), 1, "done")
    -- the second time ends the trying
    Queue(ns, env, BOOTS, 1)
    Queue(ns, env, CLOAK, 1)
    Press(ns, env)
    Make(env)
    Wait(env, 0.6)
    Wait(env, 3.1)
    Press(ns, env)
    H.eq(env.ForeverCraftQueueSettings.auto.craft, false, "learned")
    H.eq(#Printed(env, "The game starts a craft only on a key press or click"), 1, "said once")
    Make(env)
    -- from now on the press is ready the moment a batch ends, without a try
    Queue(ns, env, BOOTS, 1)
    Queue(ns, env, CLOAK, 1)
    Press(ns, env)
    Make(env)
    local asked = #seen.asked
    Wait(env, 0.6)
    H.eq(select(1, ns.ProcessState()), "Continue", "ready at once")
    H.eq(#seen.asked, asked, "no try")
    Press(ns, env)
    H.same(seen.crafted[#seen.crafted], { CLOAK, 1 }, "one press per row")
end)

H.test("with the wheel option off a waiting run takes no wheel and says so", function()
    local ns, env = Load({ settings = { wheel = false, auto = { craft = false } } })
    LoadProfessionWindow(env)
    env.needsPress = true
    env.bags = PLENTY
    Queue(ns, env, BOOTS, 1)
    Queue(ns, env, CLOAK, 1)
    Press(ns, env)
    Make(env)
    Wait(env, 0.6)
    local label, status = ns.ProcessState()
    H.eq(label, "Continue", "waiting")
    H.eq(status, "The game wants a key press here: press Continue or your Process queue key to craft 1 Hillman's Cloak.",
        "status")
    H.eq(env.ForeverCraftQueueWheelCatcher, nil, "no wheel catcher")
    -- the option switched on while it waits
    ns.SetOption("wheel", true)
    H.eq(env.ForeverCraftQueueWheelCatcher:IsShown(), true, "taken now")
    ns.SetOption("wheel", false)
    H.eq(env.ForeverCraftQueueWheelCatcher:IsShown(), false, "and free again")
end)

H.test("the game wants a key press to open a profession: Continue opens it and crafts with the same press", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    env.openNeedsPress = true
    env.bags = PLENTY
    Queue(ns, env, BOOTS, 1)
    Queue(ns, env, MEAT, 3)
    OpenWindow(env, LEATHERWORKING)
    env.printed = {}
    Press(ns, env)
    Make(env)
    Wait(env, 0.6)
    H.same(seen.openAsked[1], { COOKING, "auto" }, "tried without a press")
    H.eq(#seen.opened, 0, "the game does nothing")
    Wait(env, 5.1)
    local label, status = ns.ProcessState()
    H.eq(label, "Continue", "the press is ready")
    H.eq(status, "The game wants a key press here: press Continue, your Process queue key or scroll the mouse wheel "
        .. "to open Cooking for 3 Smoked Bear Meat.", "status")
    H.eq(#Printed(env, "The craft queue waits for a key press: |cFFFF8000Continue opens Cooking for 3 Smoked Bear Meat"),
        1, "chat")
    Press(ns, env)
    H.same(seen.opened, { COOKING }, "opened by the press")
    H.same(seen.crafted[2], { MEAT, 3 }, "and crafted with it")
    H.eq(env.ForeverCraftQueueSettings.auto.openStrikes, 1, "counted")
end)

H.test("a craft the game blocks without a press is learned at once and its message kept", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    env.blockCraft = true
    env.bags = PLENTY
    Queue(ns, env, BOOTS, 1)
    Queue(ns, env, CLOAK, 1)
    env.printed = {}
    Press(ns, env)
    Make(env)
    Wait(env, 0.6)
    H.eq(select(1, ns.ProcessState()), "Continue", "the press is ready at once")
    local auto = env.ForeverCraftQueueSettings.auto
    H.eq(auto.craft, false, "learned")
    H.eq(auto.blocked, "ADDON_ACTION_BLOCKED: C_TradeSkillUI.CraftRecipe()", "the game's message")
    H.eq(#Printed(env, "The game starts a craft only on a key press or click"), 1, "said")
    Press(ns, env)
    H.same(seen.crafted[2], { CLOAK, 1 }, "the press crafts")
    -- a blocked call of another AddOn is not ours
    env.FireEvent("ADDON_ACTION_BLOCKED", "SomeOtherAddOn", "C_TradeSkillUI.CraftRecipe()")
    H.eq(auto.blocked, "ADDON_ACTION_BLOCKED: C_TradeSkillUI.CraftRecipe()", "unchanged")
end)

H.test("what the game allowed is kept over a reload, and forgotten by /fcq debug retry", function()
    local ns, env, seen = Load({ settings = { auto = { craft = false, open = true, craftStrikes = 2 } } })
    LoadProfessionWindow(env)
    env.bags = PLENTY
    H.same({ AutoState(env) }, { false, true }, "kept")
    Queue(ns, env, BOOTS, 1)
    Queue(ns, env, CLOAK, 1)
    Press(ns, env)
    Make(env)
    Wait(env, 0.6)
    H.eq(#seen.asked, 1, "no try without a press")
    -- the chat line of what the game allows comes with the run (Load clears what was said at load)
    H.eq(#Printed(env, "only on a key press or click"), 0, "what was kept is not said again")
    env.SlashCmdList.FCQ("debug retry")
    H.eq(#Printed(env, "Forgot what the game allowed without a key press"), 1, "chat")
    H.same({ AutoState(env) }, {}, "forgotten")
    H.eq(env.ForeverCraftQueueSettings.auto.craftStrikes, 0, "counts too")
    -- the waiting run goes on with a press; the next row is tried without one again
    Press(ns, env)
    Make(env)
    H.eq(#Printed(env, "Craft queue done:"), 1, "done")
    Queue(ns, env, BOOTS, 1)
    Queue(ns, env, CLOAK, 1)
    Press(ns, env)
    Make(env)
    Wait(env, 0.6)
    H.same(seen.asked[#seen.asked], { CLOAK, 1, "auto" }, "tried again")
end)

H.test("a client update keeps a craft the game blocked: no new try, so no new blocked call (FRV-238)", function()
    local ns, env, seen = Load({ build = { "1.60.1", "71346" }, settings = { auto = { craft = false, craftStrikes = 2,
        open = true, build = "1.60.1.71139", blocked = "ADDON_ACTION_BLOCKED: UNKNOWN()" } } })
    LoadProfessionWindow(env)
    env.blockCraft = true
    env.bags = PLENTY
    local craft, open, blocked = AutoState(env)
    H.eq(craft, false, "the blocked craft stays")
    H.eq(open, nil, "what worked is tried again on the new build")
    H.eq(blocked, "ADDON_ACTION_BLOCKED: UNKNOWN()", "with the game's message")
    H.eq(env.ForeverCraftQueueSettings.auto.build, "1.60.1.71346", "seen on the new build from now on")
    Queue(ns, env, BOOTS, 1)
    Queue(ns, env, CLOAK, 1)
    Press(ns, env)
    Make(env)
    Wait(env, 0.6)
    H.same(seen.asked, { { BOOTS, 1, "press" } }, "no try without a press")
    H.eq(select(1, ns.ProcessState()), "Continue", "the press is ready the moment the batch ends")
    -- the chat line of what the game allows comes with the run (Load clears what was said at load)
    H.eq(#Printed(env, "only on a key press or click"), 0, "the kept refusal is not said again")
end)

H.test("the trace names what pressed (button, key, mouse wheel) and the casts left when a batch stops (FRV-238)", function()
    local ns, env = Load({ settings = { debugTrace = true, auto = { craft = false, craftStrikes = 2 } } })
    LoadProfessionWindow(env)
    env.bags = PLENTY
    Queue(ns, env, BOOTS, 3)
    Queue(ns, env, CLOAK, 1)
    env.ForeverCraftQueueOpenButton.scripts.OnClick()
    local process = env.ForeverCraftQueueFrame.process
    env.pressing = true
    process.scripts.OnClick(process, "LeftButton", false)
    env.pressing = false
    Make(env, 1)
    -- the batch stops early: the game's event comes while two casts are still counted, the count is gone a moment later
    env.recasts = 2
    env.FireEvent("UPDATE_TRADESKILL_CAST_STOPPED", false)
    Interrupt(env, "Interrupted")
    env.recasts = 0
    Wait(env, 0.6)
    env.pressing = true
    env.ForeverCraftQueue_Process()
    env.pressing = false
    Make(env)
    Wait(env, 0.6)
    local catcher = env.ForeverCraftQueueWheelCatcher
    env.pressing = true
    catcher.scripts.OnMouseWheel(catcher, 1)
    env.pressing = false
    Make(env)
    local trace = table.concat(env.ForeverCraftQueueDB.trace, "\n")
    for _, text in ipairs({ "press (idle) by button", "CraftRecipe(9207, 3) ran, from a press",
        "UPDATE_TRADESKILL_CAST_STOPPED, casts left 2", "run ended: early (Interrupted), casts left 0",
        "press (idle) by key", "CraftRecipe(9207, 2) ran, from a press", "waits for a press: craft (known)",
        "press (press) by wheel", "CraftRecipe(3760, 1) ran, from a press", "run ended: empty" }) do
        H.eq(trace:find(text, 1, true) ~= nil, true, text)
    end
end)

H.test("short materials: a row is crafted as far as the bags allow, a row without any is passed over, the end names what is missing", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 10)
    Queue(ns, env, CLOAK, 4)
    -- leather for one pair of boots, the thread for two
    env.bags = { [LIGHT_LEATHER] = 8, [THREAD] = 4 }
    env.printed = {}
    local _, status = ns.ProcessState()
    H.eq(status, "Next: Dusky Boots x1 of 10 (materials for 1)", "status")
    Press(ns, env)
    H.same(seen.crafted[1], { BOOTS, 1 }, "one pair")
    -- no thread left: the cloaks are next
    env.bags = { [LIGHT_LEATHER] = 8 }
    Make(env)
    Wait(env, 0.6)
    H.same(seen.crafted[2], { CLOAK, 2 }, "cloaks")
    env.bags = {}
    Make(env)
    Wait(env, 0.6)
    H.eq(#seen.crafted, 2, "nothing left to craft")
    H.eq(Rows(ns), "Dusky Boots x9, Hillman's Cloak x2", "the rest stays queued")
    H.eq(select(2, ns.ProcessState()), "Stopped: missing 72 Light Leather, 18 Coarse Thread for Dusky Boots. "
        .. "Process queue goes on from here.", "status")
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000missing 72 Light Leather, 18 Coarse Thread for Dusky Boots"), 1,
        "chat")
    H.same(seen.sounds, { 3175 }, "a sound calls you")
end)

H.test("no row with materials: the press crafts nothing and names what the first row lacks", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 10)
    env.bags = { [LIGHT_LEATHER] = 3, [THREAD] = 10 }
    env.printed = {}
    Press(ns, env)
    H.eq(#seen.asked + #seen.openAsked, 0, "no call")
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000missing 77 Light Leather, 10 Coarse Thread for Dusky Boots"), 1,
        "chat")
    H.eq(select(1, ns.ProcessState()), "Process queue", "button")
    -- a change of the queue takes the old reason away
    ns.SetQueueCount(1, 1)
    H.eq(select(2, ns.ProcessState()), "No row can be crafted now (materials or a cooldown). Hover a row to see why.",
        "status")
end)

H.test("in combat the button is off and says why; a press does nothing", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 1)
    env.bags = { [LIGHT_LEATHER] = 8, [THREAD] = 2 }
    env.combat = true
    local label, status, enabled = ns.ProcessState()
    H.eq(label, "In combat", "label")
    H.eq(status, "Process queue works again after the fight.", "status")
    H.eq(enabled, false, "enabled")
    Press(ns, env)
    H.eq(#seen.asked, 0, "no craft")
    H.eq(#Printed(env, "Not available in combat"), 1, "error")
end)

H.test("a fight during a run stops it; after the fight the status says why", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, CLOAK, 1)
    env.bags = PLENTY
    env.printed = {}
    Press(ns, env)
    env.FireEvent("PLAYER_REGEN_DISABLED")
    env.combat = true
    H.eq(select(1, ns.ProcessState()), "In combat", "button in the fight")
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000a fight came up"), 1, "chat")
    Make(env)
    Wait(env, 0.6)
    env.combat = false
    Wait(env, 5)
    H.eq(#seen.crafted, 1, "nothing starts by itself")
    H.eq(select(2, ns.ProcessState()), "Stopped: a fight came up. Process queue goes on from here.", "status")
    Press(ns, env)
    H.same(seen.crafted[2], { CLOAK, 1 }, "goes on")
end)

H.test("moving or another cast when the next row would start stops the run", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 1)
    Queue(ns, env, CLOAK, 2)
    env.bags = PLENTY
    Press(ns, env)
    Make(env)
    env.moving = true
    Wait(env, 0.6)
    H.eq(#seen.asked, 1, "no try while moving")
    H.eq(select(2, ns.ProcessState()), "Stopped: you were moving. Process queue goes on from here.", "status")
    env.moving = false
    Queue(ns, env, BOOTS, 1)
    ns.MoveQueueRow(2, -1)
    Press(ns, env)
    Make(env)
    env.otherCast = true
    Wait(env, 0.6)
    H.eq(#seen.asked, 2, "no try during another cast")
    H.eq(select(2, ns.ProcessState()), "Stopped: you were casting something else. Process queue goes on from here.",
        "status")
end)

H.test("a profession window you switch by hand during a run (closed, back 2 s later) does not stop it", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, CLOAK, 1)
    env.bags = PLENTY
    env.printed = {}
    Press(ns, env)
    CloseWindow(env)
    Make(env)
    Wait(env, 2.2)
    H.eq(#seen.asked, 1, "nothing starts while it is closed")
    OpenWindow(env, LEATHERWORKING)
    Wait(env, 0.2)
    H.same(seen.crafted[2], { CLOAK, 1 }, "the run goes on with the window back")
    H.eq(#Printed(env, "Craft queue stopped"), 0, "not stopped")
end)

H.test("the profession window closed during a run stops it", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, CLOAK, 1)
    env.bags = PLENTY
    env.printed = {}
    Press(ns, env)
    CloseWindow(env)
    -- the batch ends right then: nothing starts while the window is closed
    Make(env)
    Wait(env, 0.7)
    Wait(env, 1.8)
    H.eq(#seen.openAsked, 0, "the window is not opened again under you")
    H.eq(#Printed(env, "Craft queue stopped"), 0, "a window that only switches professions gets its 3 s")
    Wait(env, 0.6)
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000the profession window was closed"), 1, "chat")
    Wait(env, 1)
    H.eq(#seen.asked, 1, "nothing more starts")
    H.eq(#seen.openAsked, 0, "not opened again")
    H.eq(select(2, ns.ProcessState()), "Stopped: the profession window was closed. Process queue goes on from here.",
        "status")
    -- a window closed before a run is nothing to it
    Press(ns, env)
    H.same(seen.opened, { LEATHERWORKING }, "the press opens it again")
    H.same(seen.crafted[2], { CLOAK, 1 }, "and crafts")
    Wait(env, 1)
    H.eq(select(1, ns.ProcessState()), "Stop", "still running")
end)

H.test("a craft the game refuses with its own words (full bags) stops the run with them", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    env.bags = PLENTY
    env.refuse = "Inventory is full."
    env.printed = {}
    Press(ns, env)
    H.eq(#seen.asked, 1, "asked")
    Wait(env, 2)
    H.eq(select(1, ns.ProcessState()), "Stop", "the game gets its time")
    Wait(env, 1.1)
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000the game did not start Dusky Boots (Inventory is full.)"), 1,
        "chat")
    H.eq(Rows(ns), "Dusky Boots x2", "the row stays queued")
    H.eq(env.ForeverCraftQueueSettings.auto.craft, nil, "nothing learned about key presses")
end)

H.test("an unmet requirement (a fire, an anvil) is named and nothing is crafted", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, MEAT, 3)
    env.bags = { [BEAR_FLANK] = 3 }
    env.requirements[MEAT] = { { name = "Cooking Fire", met = false, type = 0 } }
    env.printed = {}
    Press(ns, env)
    H.eq(#seen.asked, 0, "no craft")
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000Smoked Bear Meat requires Cooking Fire"), 1, "chat")
    env.requirements[MEAT] = { { name = "Cooking Fire", met = true, type = 0 } }
    Press(ns, env)
    H.same(seen.crafted[1], { MEAT, 3 }, "crafted at the fire")
end)

H.test("a recipe the game says you do not know is named and nothing is crafted", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 3)
    env.bags = PLENTY
    env.C_TradeSkillUI.GetRecipeInfo = function(recipeID) return { recipeID = recipeID, learned = false } end
    env.printed = {}
    Press(ns, env)
    H.eq(#seen.asked, 0, "no craft")
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000you do not know Dusky Boots"), 1, "chat")
end)

H.test("a recipe on cooldown (a transmute) is passed over until it is ready; charges left mean ready", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 3)
    Queue(ns, env, CLOAK, 2)
    env.bags = PLENTY
    env.cooldowns[BOOTS] = { 3 * 3600 + 5 * 60 }
    Press(ns, env)
    H.same(seen.crafted[1], { CLOAK, 2 }, "the cloak first")
    Make(env)
    Wait(env, 0.6)
    H.eq(#seen.crafted, 1, "the boots wait")
    H.eq(select(2, ns.ProcessState()), "Stopped: Dusky Boots is on cooldown (3 h 05 min left). "
        .. "Process queue goes on from here.", "status")
    -- a cooldown with a charge left does not stop the craft: one a charge
    env.cooldowns[BOOTS] = { 3600, 2 }
    Press(ns, env)
    H.same(seen.crafted[2], { BOOTS, 2 }, "boots with two charges")
end)

H.test("a transmute queued 5 times: its one craft is no early end, the run goes on with the row below (FRV-1002)", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    env.bags = { [THORIUM] = 5, [CRYSTAL] = 5, [LOTUS] = 5 }
    Queue(ns, env, TRANSMUTE, 5)
    -- no bar in the bags: Create All shows 0 for the flask, the queue's bars cover it
    Queue(ns, env, FLASK, 0)
    H.eq(Rows(ns), "Transmute: Arcanite x5, Arcanite Flask x5", "never seen with a cooldown: all five count")
    Press(ns, env)
    H.same(seen.crafted[1], { TRANSMUTE, 5 }, "and are asked for")
    -- the game makes one bar, the cooldown starts with it and the batch's second cast cannot start
    Make(env, 1)
    env.bags = { [THORIUM] = 4, [CRYSTAL] = 4, [LOTUS] = 5, [ARCANITE] = 1 }
    env.cooldowns[TRANSMUTE] = { 169200 }
    env.casting, env.batch = false, nil
    env.FireEvent("UI_ERROR_MESSAGE", 51, "Spell is not ready yet.")
    env.FireEvent("BAG_UPDATE_DELAYED")
    Wait(env, 1)
    Wait(env, 1)
    H.eq(Rows(ns), "Transmute: Arcanite x4, Arcanite Flask x5", "four wait for the cooldown")
    H.eq(#Printed(env, "ended early"), 0, "no early end")
    H.same(seen.crafted[2], { FLASK, 1 }, "the flask the new bar allows")
    H.same(env.ForeverCraftQueueDB.cooldowns, { [TRANSMUTE] = true }, "remembered over a reload")
end)

H.test("a recipe seen on cooldown before is one craft while it is ready: the rows, the status line, the ask (FRV-1002)", function()
    local ns, env, seen = Load({ saved = { cooldowns = { [TRANSMUTE] = true, x = true, [0] = 1 } } })
    LoadProfessionWindow(env)
    H.same(env.ForeverCraftQueueDB.cooldowns, { [TRANSMUTE] = true }, "cleaned at load")
    env.bags = { [THORIUM] = 5, [CRYSTAL] = 5, [LOTUS] = 5 }
    Queue(ns, env, TRANSMUTE, 5)
    Queue(ns, env, FLASK, 5)
    local rows = ns.Materials(true).rows
    H.eq(rows[TRANSMUTE].status, "ready", "materials for all five")
    H.eq(rows[FLASK].craftable, 1, "one bar for the flasks")
    H.eq(select(2, ns.ProcessState()), "Next: Transmute: Arcanite x1 of 5 (then it is on cooldown)", "status")
    Press(ns, env)
    H.same(seen.crafted[1], { TRANSMUTE, 1 }, "one asked for")
    -- a recipe never seen with a cooldown keeps its whole count
    H.eq(ns.CastsOf(FLASK), nil, "the flask")
end)

H.test("a wait of a moment is no cooldown to remember, and an interrupted batch still ends early (FRV-1002)", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 3)
    env.bags = PLENTY
    env.printed = {}
    Press(ns, env)
    Make(env, 1)
    env.cooldowns[BOOTS] = { 1.5 }
    Interrupt(env, "Interrupted")
    Wait(env, 1)
    H.eq(#Printed(env, "the batch of Dusky Boots ended early, 1 of 3 made (Interrupted)"), 1, "an early end")
    H.same(env.ForeverCraftQueueDB.cooldowns, {}, "not remembered")
end)

H.test("a cooldown the game shows only in its own profession is remembered: no switching back and forth", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 3)
    Queue(ns, env, MEAT, 2)
    env.bags = PLENTY
    env.cooldownOpenOnly = true
    env.cooldowns[BOOTS] = { 3600 }
    -- Leatherworking open: the boots' cooldown is seen, the meat is next: the press opens Cooking and crafts it
    OpenWindow(env, LEATHERWORKING)
    Press(ns, env)
    H.same(seen.opened, { COOKING }, "opens Cooking")
    -- Cooking open: the game says nothing about the boots, the remembered cooldown passes them over
    H.eq(ns.CooldownOf(BOOTS, LEATHERWORKING), 3600, "remembered")
    H.same(seen.crafted, { { MEAT, 2 } }, "the meat")
    Make(env)
    Wait(env, 0.6)
    H.same(seen.opened, { COOKING }, "Leatherworking not opened for a row on cooldown")
    H.eq(select(1, ns.ProcessState()), "Process queue", "the run ended")
    -- an hour later the remembered cooldown is over: the boots are next again
    env.clock = env.clock + 3601
    H.eq(ns.Step().action, "open", "boots again")
    H.eq(ns.Step().row.recipeID, BOOTS, "the boots")
end)

H.test("its own profession open and ready: a remembered cooldown is forgotten", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 3)
    env.cooldowns[BOOTS] = { 3600 }
    H.eq(ns.CooldownOf(BOOTS, LEATHERWORKING), 3600, "seen")
    env.cooldowns[BOOTS] = nil
    H.eq(ns.CooldownOf(BOOTS, LEATHERWORKING), nil, "ready in its own window")
    CloseWindow(env)
    H.eq(ns.CooldownOf(BOOTS, LEATHERWORKING), nil, "still forgotten when closed")
end)

H.test("only a row on cooldown left: the press names its time left", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 3)
    env.bags = PLENTY
    env.cooldowns[BOOTS] = { 3 * 3600 + 5 * 60 }
    env.printed = {}
    Press(ns, env)
    H.eq(#seen.asked, 0, "no craft")
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000Dusky Boots is on cooldown (3 h 05 min left)"), 1, "chat")
end)

H.test("a profession the game does not open is reported: at once when it says no, after 5 s when nothing happens", function()
    local ns, env, seen = Load({ openFails = true })
    LoadProfessionWindow(env)
    Queue(ns, env, MEAT, 3)
    CloseWindow(env)
    env.bags = PLENTY
    env.printed = {}
    Press(ns, env)
    H.same(seen.opened, { COOKING }, "asked")
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000Cooking did not open (open it yourself)"), 1, "chat")
    H.eq(select(1, ns.ProcessState()), "Process queue", "button")

    ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, MEAT, 3)
    CloseWindow(env)
    env.bags = PLENTY
    env.openLater = true
    env.printed = {}
    Press(ns, env)
    Wait(env, 4)
    H.eq(select(1, ns.ProcessState()), "Stop", "the game gets its time")
    Wait(env, 1.1)
    H.same(seen.opened, { COOKING }, "asked once")
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000Cooking did not open (open it yourself)"), 1, "chat")
end)

H.test("a secret or unknown spell ID changes nothing", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    env.issecretvalue = function(value) return value == BOOTS end
    Crafted(env, BOOTS)
    env.FireEvent("UNIT_SPELLCAST_START", "player", "Cast-1", BOOTS, 1)
    env.issecretvalue = function() return false end
    Crafted(env, 12345)
    H.eq(Rows(ns), "Dusky Boots x2", "queue")
end)

-- A run of two rows that has made the first and waits for a press for the second, its profession window open
local function WaitingRun()
    local ns, env, seen = Load({ settings = { auto = { craft = false, open = false } } })
    LoadProfessionWindow(env)
    env.needsPress, env.openNeedsPress = true, true
    env.bags = PLENTY
    Queue(ns, env, BOOTS, 1)
    Queue(ns, env, CLOAK, 1)
    Press(ns, env)
    Make(env)
    Wait(env, 0.6)
    H.eq(select(1, ns.ProcessState()), "Continue", "the run waits")
    H.eq(env.ForeverCraftQueueWheelCatcher:IsShown(), true, "and takes the wheel")
    env.printed = {}
    return ns, env, seen
end

H.test("the window closed under a waiting run gives the wheel back; no wheel step opens it again (FRV-1000)", function()
    local ns, env, seen = WaitingRun()
    local catcher = env.ForeverCraftQueueWheelCatcher
    CloseWindow(env)
    H.eq(catcher:IsShown(), false, "at once")
    H.eq(select(2, ns.ProcessState()):find("mouse wheel", 1, true), nil, "the status line names no wheel")
    Wait(env, 1)
    H.eq(catcher:IsShown(), false, "1 s later")
    -- a step that still reaches it does nothing
    env.pressing = true
    catcher.scripts.OnMouseWheel(catcher, 1)
    env.pressing = false
    H.eq(#seen.openAsked, 0, "not opened again")
    H.eq(#seen.asked, 1, "nothing crafted")
    H.eq(#Printed(env, "Craft queue stopped"), 0, "the run still has its 3 s")
    Wait(env, 2.2)
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000the profession window was closed"), 1, "then it ends")
    H.eq(catcher:IsShown(), false, "the wheel stays yours")
end)

H.test("a profession switched by hand under a waiting run (closed, back 0.7 s later): the wheel is back too (FRV-1000)", function()
    local ns, env, seen = WaitingRun()
    CloseWindow(env)
    Wait(env, 0.7)
    OpenWindow(env, LEATHERWORKING)
    H.eq(env.ForeverCraftQueueWheelCatcher:IsShown(), true, "the catcher")
    Wait(env, 4)
    H.eq(select(1, ns.ProcessState()), "Continue", "still waiting")
    env.pressing = true
    env.ForeverCraftQueueWheelCatcher.scripts.OnMouseWheel(env.ForeverCraftQueueWheelCatcher, 1)
    env.pressing = false
    H.same(seen.crafted[2], { CLOAK, 1 }, "a step crafts")
end)

H.test("the button and the key open a window closed under a waiting run, as before (FRV-1000)", function()
    for _, source in ipairs({ "button", "key" }) do
        local ns, env, seen = WaitingRun()
        CloseWindow(env)
        Wait(env, 1)
        env.pressing = true
        ns.Process(source)
        env.pressing = false
        H.same(seen.opened, { LEATHERWORKING }, source .. ": opened")
        H.same(seen.crafted[2], { CLOAK, 1 }, source .. ": crafted")
    end
end)

-- A run whose batch of 10 boots has made its first (rows: more recipes queued below)
local function RunningBatch(rows)
    local ns, env, seen = Load({ settings = { confirmClear = false } })
    LoadProfessionWindow(env)
    env.bags = PLENTY
    Queue(ns, env, BOOTS, 10)
    for _, recipeID in ipairs(rows or {}) do Queue(ns, env, recipeID, 1) end
    Press(ns, env)
    Make(env, 1)
    env.printed = {}
    return ns, env, seen
end
local GOES_ON = "The game finishes its batch: %d more Dusky Boots (Escape or a step stops it)."
local CHAT_GOES_ON = "The game finishes its batch (Escape or a step stops it): |cFFFF8000%d more Dusky Boots"

H.test("a count lowered under the running batch: the player is told, the done line comes at its end (FRV-1001)", function()
    local ns, env, seen = RunningBatch()
    ns.SetQueueCount(1, 2)
    H.eq(#Printed(env, CHAT_GOES_ON:format(9)), 1, "chat")
    local label, status, enabled = ns.ProcessState()
    H.same({ label, status, enabled }, { "Stop", GOES_ON:format(9), true }, "status")
    Make(env, 2)
    H.eq(#ns.Queue(), 0, "the row is done for the queue")
    label, status, enabled = ns.ProcessState()
    H.same({ label, status, enabled }, { "Process queue", GOES_ON:format(7), false }, "the batch is not")
    Wait(env, 1)
    H.eq(#Printed(env, "Craft queue done"), 0, "not done while the game crafts")
    Make(env)
    H.eq(#Printed(env, "Craft queue done: |cFFFF80001 recipe, 10 crafts"), 1, "every craft counts")
    H.same(seen.sounds, { 878 }, "the done sound, once")
    H.eq(select(2, ns.ProcessState()), "Queue done: 1 recipe, 10 crafts", "status at the end")
    H.eq(env.ForeverCraftQueueEventFrame.scripts.OnUpdate, nil, "the run is over")
end)

H.test("the rest of a batch the queue no longer wants, stopped by the player, is no early end (FRV-1001)", function()
    local ns, env = RunningBatch()
    ns.SetQueueCount(1, 2)
    Make(env, 3)
    Interrupt(env, "Interrupted")
    Wait(env, 0.6)
    H.eq(#Printed(env, "Craft queue done: |cFFFF80001 recipe, 4 crafts"), 1, "done with what was made")
    H.eq(#Printed(env, "Craft queue stopped"), 0, "nothing ended early")
    -- while the row still wants some it is one, as before
    ns, env = RunningBatch()
    ns.SetQueueCount(1, 5)
    Make(env, 1)
    Interrupt(env, "Interrupted")
    Wait(env, 0.6)
    H.eq(#Printed(env, "the batch of Dusky Boots ended early, 2 of 10 made (Interrupted)"), 1, "4 are missing")
    H.eq(Rows(ns), "Dusky Boots x4", "and stay queued")
end)

H.test("a row removed under its running batch: told, its crafts count, the next row follows (FRV-1001)", function()
    local ns, env, seen = RunningBatch({ CLOAK })
    ns.RemoveQueueRow(1)
    H.eq(#Printed(env, CHAT_GOES_ON:format(9)), 1, "chat")
    H.eq(select(2, ns.ProcessState()), GOES_ON:format(9), "status")
    Make(env)
    Wait(env, 0.6)
    H.same(seen.crafted[2], { CLOAK, 1 }, "the next row")
    Make(env)
    H.eq(#Printed(env, "Craft queue done: |cFFFF80002 recipes, 11 crafts"), 1, "all 10 boots and the cloak")
end)

H.test("the queue emptied under its running batch: told, and the run ends after it without a done line (FRV-1001)", function()
    for _, empty in ipairs({ function(ns) ns.ClearQueue(false) end, function(ns) ns.RemoveQueueRow(1) end }) do
        local ns, env, seen = RunningBatch()
        empty(ns)
        H.eq(#Printed(env, CHAT_GOES_ON:format(9)), 1, "chat")
        local label, status, enabled = ns.ProcessState()
        H.same({ label, status, enabled }, { "Process queue", GOES_ON:format(9), false }, "status")
        Make(env)
        Wait(env, 1)
        H.eq(#Printed(env, "Craft queue done"), 0, "you emptied it")
        H.eq(#Printed(env, "Craft queue stopped"), 0, "nothing stopped")
        H.eq(#seen.asked, 1, "nothing more starts")
        H.eq(env.ForeverCraftQueueEventFrame.scripts.OnUpdate, nil, "the run is over")
        H.eq(select(2, ns.ProcessState()), "Add recipes from your profession window.", "status at the end")
        -- a new queue counts from nothing
        Queue(ns, env, CLOAK, 1)
        Press(ns, env)
        Make(env)
        H.eq(#Printed(env, "Craft queue done: |cFFFF80001 recipe, 1 craft|r"), 1, "the next queue's done line")
    end
end)

H.test("a recipe queued while an emptied queue's batch goes on waits for a press and counts with it (FRV-1001)", function()
    local ns, env, seen = RunningBatch()
    ns.ClearQueue(false)
    Queue(ns, env, CLOAK, 1)
    H.eq(select(2, ns.ProcessState()), GOES_ON:format(9), "the batch still goes on")
    Make(env)
    Wait(env, 0.6)
    H.eq(#seen.asked, 1, "the run ends after the batch")
    H.eq(Rows(ns), "Hillman's Cloak x1", "the new row stays")
    Press(ns, env)
    Make(env)
    H.eq(#Printed(env, "Craft queue done: |cFFFF80002 recipes, 11 crafts"), 1, "every craft of the batch counts")
end)

H.test("a fight or a closed window does not lose count of a batch beyond the queue (FRV-1001)", function()
    local ns, env = RunningBatch({ CLOAK })
    ns.RemoveQueueRow(1)
    CloseWindow(env)
    env.FireEvent("PLAYER_REGEN_DISABLED")
    env.combat = true
    Wait(env, 4)
    H.eq(#Printed(env, "Craft queue stopped"), 0, "the batch goes on first")
    H.eq(select(3, ns.ProcessState()), false, "the button is off in a fight")
    Make(env)
    env.combat = false
    Wait(env, 1)
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000the profession window was closed"), 1, "then the run ends")
    Press(ns, env)
    Make(env)
    H.eq(#Printed(env, "Craft queue done: |cFFFF80002 recipes, 11 crafts"), 1, "nothing was lost")
end)

H.test("the add buttons lower a count under the running batch too; other edits say nothing (FRV-1001)", function()
    local ns, env = RunningBatch({ CLOAK })
    env.selected, env.craftable = BOOTS, 3
    env.ForeverCraftQueueAddAllButton.scripts.OnClick()
    H.eq(#Printed(env, CHAT_GOES_ON:format(9)), 1, "Add All to Queue")
    env.printed = {}
    -- back to what the batch makes and more: as before
    ns.SetQueueCount(1, 9)
    H.eq(select(2, ns.ProcessState()), "Crafting 9 Dusky Boots (row 1 of 2), next: 1 Hillman's Cloak", "the same count")
    ns.SetQueueCount(1, 12)
    ns.SetQueueCount(1, 11)
    ns.SetQueueCount(2, 5)
    ns.SetQueueCount(2, 4)
    ns.RemoveQueueRow(2)
    H.eq(#Printed(env, "The game finishes"), 0, "a raised count, a count the batch does not reach, another row")
    Make(env)
    Wait(env, 0.6)
    H.eq(#Printed(env, "Craft queue done"), 0, "the row wants 2 more")
    H.eq(Rows(ns), "Dusky Boots x2", "the next batch makes them")
end)

H.test("emptying the queue or turning the AddOn off ends a run without a word", function()
    local ns, env, seen = Load({ settings = { confirmClear = false } })
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, CLOAK, 1)
    env.bags = PLENTY
    env.printed = {}
    Press(ns, env)
    Make(env)
    ns.ClearQueue(false)
    H.eq(env.ForeverCraftQueueEventFrame.scripts.OnUpdate, nil, "the run is over")
    H.eq(#Printed(env, "Craft queue stopped"), 0, "no word")
    Wait(env, 1)
    H.eq(#seen.asked, 1, "nothing more starts")
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, CLOAK, 1)
    Press(ns, env)
    env.SlashCmdList.FCQ("off")
    H.eq(env.ForeverCraftQueueEventFrame.scripts.OnUpdate, nil, "the run is over")
    H.eq(#Printed(env, "Craft queue stopped"), 0, "no word")
    Make(env)
    Wait(env, 1)
    H.eq(#seen.asked, 2, "nothing more starts")
    H.eq(Rows(ns), "Dusky Boots x2, Hillman's Cloak x1", "the AddOn is off: the casts do not count")
end)

H.test("with /fcq debug trace on a run leaves a trace in the saved data, and /fcq debug prints its end", function()
    local ns, env = Load({ settings = { debugTrace = true } })
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, CLOAK, 1)
    env.bags = PLENTY
    Press(ns, env)
    Make(env)
    Wait(env, 0.6)
    Make(env)
    local trace = table.concat(env.ForeverCraftQueueDB.trace, "\n")
    for _, text in ipairs({ "press (idle)", "CraftRecipe(9207, 2) ran, from a press",
        "CraftRecipe(3760, 1) ran, without a press", "without a press, craft: works", "queue done: 2 recipes, 3 crafts",
        "run ended: empty" }) do
        H.eq(trace:find(text, 1, true) ~= nil, true, text)
    end
    H.eq(#env.ForeverCraftQueueDB.trace, 6, "one line each")
    env.printed = {}
    env.SlashCmdList.FCQ("debug")
    H.eq(#Printed(env, "run: not going"), 1, "the run")
    H.eq(#Printed(env, "without a key press: craft works (0 refused), open not tried (0 refused)"), 1, "what the game allowed")
    H.eq(#Printed(env, "  |cFFFFFF00trace: "), 6, "the trace's end")
    H.eq(#Printed(env, "/fcq debug retry: "), 1, "names the retry")
    H.eq(#Printed(env, "(now on)"), 1, "and that the trace is saved")
end)

H.test("the trace is saved only while /fcq debug trace is on; without it the session still has it (FRV-582)", function()
    local ns, env = Load({ saved = { queue = {}, trace = { "an old line" } } })
    H.eq(env.ForeverCraftQueueDB.trace, nil, "what every version until 1.7.9 saved is gone")
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    env.bags = PLENTY
    Press(ns, env)
    H.eq(env.ForeverCraftQueueDB.trace, nil, "nothing saved")
    env.SlashCmdList.FCQ("debug")
    H.eq(#Printed(env, "  |cFFFFFF00trace: "), 2, "printed all the same")
    H.eq(#Printed(env, "(now off)"), 1, "and that it is not saved")
    env.SlashCmdList.FCQ("debug trace")
    H.eq(#env.ForeverCraftQueueDB.trace, 2, "saved from now on, with what the session has")
    H.eq(env.ForeverCraftQueueSettings.debugTrace, true, "remembered")
    Make(env)
    H.eq(#env.ForeverCraftQueueDB.trace, 4, "and it grows")
    env.SlashCmdList.FCQ("debug trace")
    H.eq(env.ForeverCraftQueueDB.trace, nil, "off: out of the saved data")
    H.eq(env.ForeverCraftQueueSettings.debugTrace, nil, "remembered")
end)

H.test("the saved trace keeps its newest 80 lines and only text", function()
    local old = { 5, "kept" }
    for index = 1, 100 do old[#old + 1] = "line " .. index end
    local _, env = Load({ saved = { queue = {}, trace = old }, settings = { debugTrace = true } })
    local trace = env.ForeverCraftQueueDB.trace
    H.eq(#trace, 80, "lines")
    H.eq(trace[1], "line 21", "the oldest kept")
    H.eq(trace[80], "line 100", "the newest")
end)

--------------------------------------------------------------------------------
-- The panel, Clear queue, saved data, on / off
--------------------------------------------------------------------------------

H.test("Clear queue asks first while the option is on, then empties the queue", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, MEAT, 3)
    env.ForeverCraftQueueOpenButton.scripts.OnClick()
    local panel = env.ForeverCraftQueueFrame
    panel.clear.scripts.OnClick()
    H.eq(#ns.Queue(), 2, "kept until confirmed")
    H.eq(panel.confirm:IsShown(), true, "confirmation shown")
    H.eq(panel.confirm.text:GetText(), "Remove all 2 rows from the queue?", "question")
    ns.ClearQueue(true)
    H.eq(#ns.Queue(), 0, "empty")
    H.eq(#Printed(env, "Craft queue cleared: |cFFFF80002 recipes, 5 crafts"), 1, "chat")
end)

H.test("without the confirmation option Clear queue empties at once", function()
    local ns, env = Load({ settings = { confirmClear = false } })
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    env.ForeverCraftQueueOpenButton.scripts.OnClick()
    env.ForeverCraftQueueFrame.clear.scripts.OnClick()
    H.eq(#ns.Queue(), 0, "empty")
end)

H.test("the panel shows the next step and turns Process off for an empty queue", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, MEAT, 3)
    OpenWindow(env, LEATHERWORKING)
    env.bags = { [BEAR_FLANK] = 3 }
    env.ForeverCraftQueueOpenButton.scripts.OnClick()
    local panel = env.ForeverCraftQueueFrame
    panel.process.SetEnabled = function(self, on) self.enabled = on end
    ns.UpdatePanel()
    H.eq(panel.process:GetText(), "Process queue", "button")
    H.eq(panel.status:GetText(), "Next: Smoked Bear Meat. Opens Cooking first.", "status")
    H.eq(panel.process.enabled, true, "enabled")
    ns.RemoveQueueRow(1)
    H.eq(panel.process:GetText(), "Process queue", "button empty")
    H.eq(panel.process.enabled, false, "off when empty")
end)

-- Bags for the bag space check (FRV-653): containers[bag] = { slots, family, classID, subclassID, { slot = { itemID,
-- count } } }; stack sizes of 20, boots and cloaks 1; leather and thread are reagents
local DUSKY, HILLMAN, MEAT_ITEM = 7390, 3719, 6890
local PRODUCTS = { [BOOTS] = DUSKY, [CLOAK] = HILLMAN, [MEAT] = MEAT_ITEM }
local function FakeBags(env, containers)
    env.containers = containers
    env.C_Container = {
        GetContainerNumSlots = function(bag) return containers[bag] and containers[bag][1] or 0 end,
        GetContainerNumFreeSlots = function(bag)
            local container = containers[bag]
            if not container then return 0, 0 end
            local free = container[1]
            for _ in pairs(container[5]) do free = free - 1 end
            return free, container[2]
        end,
        GetContainerItemInfo = function(bag, slot)
            local item = containers[bag][5][slot]
            return item and { itemID = item[1], stackCount = item[2] } or nil
        end,
        ContainerIDToInventoryID = function(bag) return 30 + bag end
    }
    env.GetInventoryItemID = function(_, slot) return 90000 + slot - 30 end
    env.C_Item.GetItemInfoInstant = function(itemID)
        local container = containers[itemID - 90000]
        if container then return itemID, "", "", "", 1, container[3], container[4] end
        return itemID, "", "", "", 1, 7, 0
    end
    env.C_Item.GetItemMaxStackSizeByID = function(itemID)
        if env.notLoaded == itemID then return nil end
        return (itemID == DUSKY or itemID == HILLMAN) and 1 or 20
    end
    env.C_Item.RequestLoadItemDataByID = function(itemID) env.asked = (env.asked or 0) + 1 env.askedItem = itemID end
    env.C_Item.GetItemInfo = function(itemID)
        local info = {}
        info[17] = itemID == LIGHT_LEATHER or itemID == THREAD
        return unpack(info, 1, 18)
    end
    env.C_Item.GetItemCount = function(itemID)
        local count = 0
        for _, container in pairs(containers) do
            for _, item in pairs(container[5]) do
                if item[1] == itemID then count = count + item[2] end
            end
        end
        return count
    end
    local schematic = env.C_TradeSkillUI.GetRecipeSchematic
    env.C_TradeSkillUI.GetRecipeSchematic = function(recipeID)
        local result = schematic(recipeID)
        result.outputItemID, result.quantityMin, result.quantityMax = PRODUCTS[recipeID], 1, 1
        return result
    end
end

H.test("the panel's bag space line: orange with what to do, gone once it is done, red with the slots missing (FRV-653)", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    -- the backpack (4 slots, full), a quiver with room that never counts, the Reagent Bag with one free slot
    local backpack = { { LIGHT_LEATHER, 20 }, { LIGHT_LEATHER, 20 }, { LIGHT_LEATHER, 20 }, { THREAD, 20 } }
    local reagentBag = {}
    FakeBags(env, { [0] = { 4, 0, nil, nil, backpack }, [1] = { 10, 1, 11, 2, {} }, [5] = { 1, 0, 1, 11, reagentBag } })
    Queue(ns, env, BOOTS, 1)
    ns.ShowPanel()
    ns.UpdatePanel()
    local panel = env.ForeverCraftQueueFrame
    local space = panel.space
    local lines, colors, bottom = {}, nil, nil
    env.GameTooltip.AddLine = function(_, text) lines[#lines + 1] = text end
    space.text.SetTextColor = function(_, r, g) colors = { r, g } end
    panel.area.SetPoint = function(_, point, _, _, _, y) if point == "BOTTOMRIGHT" then bottom = y end end
    H.eq(space:IsShown(), true, "shown")
    H.eq(space.text:GetText(), "Not enough bag space: move a stack of Light Leather to the Reagent Bag.", "the line")
    space.scripts.OnEnter(space)
    H.eq(lines[4], "Move a stack of Light Leather to the Reagent Bag", "the tooltip names it")
    -- moved: the game tells with BAG_UPDATE_DELAYED
    reagentBag[1], backpack[3] = backpack[3], nil
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FlushTimers()
    H.eq(space:IsShown(), false, "enough room")
    H.eq(bottom, 100, "the list has its place back")
    -- the Reagent Bag is full now: two more boots have no room
    backpack[3] = { MEAT_ITEM, 20 }
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FlushTimers()
    H.eq(space.text:GetText(), "Not enough bag space for the queue: 1 slot missing.", "red")
    H.same(colors, { 1, 0.3 }, "in red")
    H.eq(bottom > 100, true, "the list makes room for the line")
    ns.RemoveQueueRow(1)
    H.eq(space:IsShown(), false, "no line for an empty queue")
end)

H.test("a craft keeps the bag space line until its product is in the bags; a run's trace names the free slots", function()
    local ns, env = Load({ settings = { debugTrace = true } })
    LoadProfessionWindow(env)
    local backpack = { { LIGHT_LEATHER, 16 }, { THREAD, 4 } }
    FakeBags(env, { [0] = { 3, 0, nil, nil, backpack } })
    Queue(ns, env, BOOTS, 2)
    ns.ShowPanel()
    ns.UpdatePanel()
    local space = env.ForeverCraftQueueFrame.space
    H.eq(space:IsShown(), true, "the second boots lack a slot")
    H.eq(ns.Space().missing, 1, "one")
    Press(ns, env)
    local trace = env.ForeverCraftQueueDB.trace
    H.eq(trace[#trace]:find("from a press, free slots 1, missing 1", 1, true) ~= nil, true, "the trace: " .. trace[#trace])
    -- the craft leaves the queue first, the bags change a moment later
    Make(env, 1)
    H.eq(ns.Queue()[1].count, 1, "one left")
    H.eq(ns.Space().missing, 1, "the last answer stays")
    backpack[1], backpack[2], backpack[3] = { LIGHT_LEATHER, 8 }, { THREAD, 2 }, { DUSKY, 1 }
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.clock = env.clock + 1
    H.eq(ns.Space().missing, 1, "worked out again: still no slot for the last boots")
    backpack[3] = nil
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.eq(ns.Space(), nil, "the boots are gone: enough room")
end)

H.test("an item the client has not loaded is asked for once, its answer brings the line", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    FakeBags(env, { [0] = { 2, 0, nil, nil, { { LIGHT_LEATHER, 8 }, { THREAD, 3 } } } })
    env.notLoaded = DUSKY
    Queue(ns, env, BOOTS, 1)
    ns.ShowPanel()
    ns.UpdatePanel()
    local space = env.ForeverCraftQueueFrame.space
    H.eq(space:IsShown(), false, "no answer yet")
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FlushTimers()
    H.eq(env.asked, 1, "asked once")
    H.eq(env.askedItem, DUSKY, "for the boots")
    env.FireEvent("ITEM_DATA_LOAD_RESULT", THREAD, true)
    env.FlushTimers()
    H.eq(space:IsShown(), false, "another item changes nothing")
    env.notLoaded = nil
    env.FireEvent("ITEM_DATA_LOAD_RESULT", DUSKY, true)
    env.FlushTimers()
    H.eq(space:IsShown(), true, "now it is known")
    -- an item you only hold: the line is red without it, its answer names it
    local CLOTH = 2592
    FakeBags(env, { [0] = { 4, 0, nil, nil, { { LIGHT_LEATHER, 20 }, { THREAD, 20 }, { CLOTH, 5 }, { CLOTH, 8 } } } })
    env.notLoaded = CLOTH
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FlushTimers()
    H.same(ns.Space(), { missing = 1, stack = {}, move = {} }, "red while the cloth is not known")
    env.notLoaded = nil
    env.FireEvent("ITEM_DATA_LOAD_RESULT", CLOTH, true)
    env.FlushTimers()
    H.same(ns.Space(), { missing = 1, stack = { CLOTH }, move = {} }, "then stack it")
end)

--------------------------------------------------------------------------------
-- Each row's materials in the panel (FRV-789)
--------------------------------------------------------------------------------

-- The panel with its rows built: rows[index] is a row's frame, filled anew by each redraw; tip holds the lines of the
-- tooltip shown last ("left   right" for a double line)
local function ShowRows(ns, env)
    local rows, tip, init = {}, {}, nil
    env.CreateScrollBoxListLinearView = function()
        local view = env.CreateFrame()
        view.SetElementInitializer = function(_, _, fn) init = fn end
        return view
    end
    env.GameTooltip.SetText = function(_, text) tip = { text } end
    env.GameTooltip.AddLine = function(_, text) tip[#tip + 1] = text end
    env.GameTooltip.AddDoubleLine = function(_, left, right) tip[#tip + 1] = left .. "   " .. right end
    ns.ShowPanel()
    local scrollBox = env.ForeverCraftQueueFrame.scrollBox
    scrollBox.SetDataProvider = function(_, data)
        rows = {}
        for index, entry in ipairs(data) do
            rows[index] = env.CreateFrame("Button")
            rows[index].element = entry
            rows[index].SetAlpha = function(self, alpha) self.alpha = alpha end
            rows[index].HasFocus = function() return false end
            init(rows[index], entry)
            -- filled once more, now with its color kept
            rows[index].sub.SetTextColor = function(self, red, green, blue)
                self.color = table.concat({ red, green, blue }, " ")
            end
            init(rows[index], entry)
            rows[index].count.HasFocus = function() return false end
        end
    end
    scrollBox.ForEachFrame = function(_, fn) for _, row in ipairs(rows) do fn(row) end end
    local function Sub(index) return rows[index].sub:GetText() end
    local function Tip(index)
        rows[index].scripts.OnEnter(rows[index])
        return table.concat(tip, "\n")
    end
    local function Click(index) rows[index].scripts.OnClick(rows[index]) end
    local function Color(index) return rows[index].sub.color end
    local function Frame(index) return rows[index] end
    return Sub, Tip, Click, Color, Frame
end

local function Has(text, part, what)
    H.eq(text:find(part, 1, true) ~= nil, true, (what or part) .. " in:\n" .. text)
end

H.test("a dragged row goes from the last place to the first in one move, and Process queue names it next (FRV-1246)", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    local _, Tip, _, _, Frame = ShowRows(ns, env)
    env.bags = { [LIGHT_LEATHER] = 500, [THREAD] = 100, [BEAR_FLANK] = 10, [CURED] = 100, [THICK_HIDE] = 10, [SALT] = 10 }
    for _, recipeID in ipairs({ BOOTS, CLOAK, MEAT, HIDE, SHOULDERS, ARMOR, HELMET }) do Queue(ns, env, recipeID, 1) end
    H.eq(#ns.Queue(), 7, "seven rows")
    local drag = env.drag
    H.eq(drag.set.Reorderable, true, "rows can be reordered")
    -- a row is 36 high: at 18 or less its middle would swap the two rows
    H.eq(drag.set.AreaIntersectMargin > 18, true, "never dropped onto a row")
    Tip(7)
    local hidden = 0
    env.GameTooltip.Hide = function() hidden = hidden + 1 end
    drag.Start(Frame(7))
    H.eq(Frame(7).alpha, 0.4, "dimmed")
    H.eq(hidden, 1, "its tooltip is gone")
    local owned = 0
    env.GameTooltip.SetOwner = function() owned = owned + 1 end
    Frame(3).scripts.OnEnter(Frame(3))
    H.eq(owned, 0, "no tooltip of the rows it passes")
    drag.Over(Frame(1), env.DragIntersectionArea.Above)
    drag.Drop()
    H.eq(ns.Queue()[1].recipeID, HELMET, "first")
    H.eq(ns.Queue()[2].recipeID, BOOTS, "the others after it, in their order")
    H.eq(ns.Queue()[7].recipeID, ARMOR, "the last one now")
    H.eq(Frame(1).name:GetText(), "Wild Leather Helmet", "the list shows it")
    local _, status = ns.ProcessState()
    H.eq(status:find("Wild Leather Helmet", 1, true) ~= nil, true, "named next: " .. status)
    Frame(3).scripts.OnEnter(Frame(3))
    H.eq(owned, 1, "tooltips are back")
end)

H.test("a drag is no click, dropped outside the list or with the panel closed under it nothing moves", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    local _, _, Click, _, Frame = ShowRows(ns, env)
    env.bags = { [CURED] = 8, [THICK_HIDE] = 5, [SALT] = 5, [BEAR_FLANK] = 1 }
    Queue(ns, env, MEAT, 1)
    Queue(ns, env, HELMET, 10)
    env.listed = { HIDE, HELMET }
    env.FireEvent("TRADE_SKILL_LIST_UPDATE")
    env.FlushTimers()
    env.FlushTimers()
    local before = Rows(ns)
    local drag = env.drag
    Frame(2).scripts.OnMouseDown(Frame(2))
    drag.Start(Frame(2))
    drag.Drop()
    Click(2)
    H.eq(Rows(ns), before, "dropped outside, no material queued")
    drag.Start(Frame(2))
    drag.Over(Frame(1), env.DragIntersectionArea.Above)
    env.ForeverCraftQueueFrame.scripts.OnHide(env.ForeverCraftQueueFrame)
    H.eq(drag:GetDragging(), false, "ended with the panel")
    H.eq(drag.aborted, 1, "the game's drag too")
    H.eq(Rows(ns), before, "without a drop")
    Frame(2).scripts.OnMouseDown(Frame(2))
    Click(2)
    H.eq(Rows(ns), "Smoked Bear Meat x1, Cured Thick Hide x2, Wild Leather Helmet x10", "a plain click still queues it")
end)

H.test("the queue changes during a drag: the drop goes by the recipes", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    local _, _, _, _, Frame = ShowRows(ns, env)
    local Above, Below = env.DragIntersectionArea.Above, env.DragIntersectionArea.Below
    env.bags = { [LIGHT_LEATHER] = 500, [THREAD] = 100, [BEAR_FLANK] = 10, [CURED] = 100 }
    for _, recipeID in ipairs({ BOOTS, CLOAK, MEAT, HELMET }) do Queue(ns, env, recipeID, 1) end
    local drag = env.drag
    -- the first row is crafted and leaves: the dragged row keeps its element, the place it was over is forgotten
    local element = Frame(4).element
    drag.Start(Frame(4))
    drag.Over(Frame(1), Above)
    ns.RemoveQueueRow(1)
    H.eq(Frame(3).element, element, "still the dragged one in the new list")
    H.eq(next(drag.candidate), nil, "no place until the next look")
    drag.Over(Frame(1), Below)
    drag.Drop()
    H.eq(Rows(ns), "Hillman's Cloak x1, Wild Leather Helmet x1, Smoked Bear Meat x1", "below the cloak")
    -- the dragged recipe leaves the queue: nothing moves, and the list is the queue's again
    drag.Start(Frame(3))
    ns.RemoveQueueRow(3)
    drag.Over(Frame(1), Above)
    local built = Frame(1)
    drag.Drop()
    H.eq(Rows(ns), "Hillman's Cloak x1, Wild Leather Helmet x1", "nothing moved")
    H.eq(Frame(1) ~= built, true, "built again")
    H.eq(Frame(3), nil, "without the row that is gone")
end)

H.test("a dragged row scrolls the list near its edges, faster further out", function()
    local ns, env = Load()
    ns.ShowPanel()
    local offset
    local box = env.drag.scrollBox
    function box:GetTop() return 500 end
    function box:GetBottom() return 200 end
    function box:GetDerivedScrollRange() return 360 end
    function box:GetDerivedScrollOffset() return offset end
    function box:ScrollToOffset(value) offset = value end
    -- a tenth of a second with the cursor at a height, from the middle of the list
    local function Moved(cy, from)
        offset = from or 180
        env.drag:TryVerticalEdgeScroll(0.1, 0, cy)
        return offset - (from or 180)
    end
    H.eq(Moved(350), 0, "the middle")
    H.eq(Moved(479), 0, "not near enough")
    H.eq(Moved(495) < 0, true, "up, still inside the list")
    H.eq(Moved(205) > 0, true, "down, still inside the list")
    H.eq(Moved(520) < Moved(495), true, "faster past the edge")
    H.eq(Moved(900), Moved(520), "with a limit")
    H.eq(Moved(520, 5), -5, "not past the first row")
    H.eq(Moved(180, 358), 2, "nor past the last")
end)

H.test("the ticket's queue: the helmets count the hides the row above still makes", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    local Sub, Tip = ShowRows(ns, env)
    env.bags = { [CURED] = 8, [THICK_HIDE] = 3, [SALT] = 3 }
    Queue(ns, env, HIDE, 3)
    Queue(ns, env, HELMET, 10)
    H.eq(Sub(2), "Leatherworking", "not short")
    local tip = Tip(2)
    Has(tip, "Cured Thick Hide   10 / 10")
    Has(tip, "8 in your bags + 2 from Cured Thick Hide (row 1)")
    Has(tip, "Your bags and the rows above cover every craft.")
    -- a craft leaves the queue before its product is in the bags: no moment of "missing"
    ns.SetQueueCount(1, 2)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", HIDE, 1)
    ns.Refresh()
    H.eq(Sub(2), "Leatherworking", "the last answer stays")
    env.bags = { [CURED] = 9, [THICK_HIDE] = 2, [SALT] = 2 }
    env.clock = env.clock + 1
    ns.Refresh()
    H.eq(Sub(2), "Leatherworking", "and the product is there")
    Has(Tip(2), "9 in your bags + 1 from Cured Thick Hide (row 1)")
    -- the row below makes them too late
    ns.MoveQueueRow(2, -1)
    H.eq(Sub(1), "Leatherworking: materials for 9 of 10", "above the hides")
end)

H.test("two rows share a material: the tooltip says what the rows above take, /fcq debug counts the same", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    local Sub, Tip = ShowRows(ns, env)
    env.bags = { [LIGHT_LEATHER] = 20, [THREAD] = 4 }
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, CLOAK, 3)
    H.eq(Sub(1), "Leatherworking", "the boots have theirs")
    H.eq(Sub(2), "Leatherworking: materials for 1 of 3", "the cloaks the rest")
    local tip = Tip(2)
    Has(tip, "Light Leather   4 / 12")
    Has(tip, "16 of your 20 go to the rows above")
    Has(tip, "Your bags and the rows above allow 1 of 3 crafts.")
    env.printed = {}
    env.SlashCmdList.FCQ("debug")
    H.eq(#Printed(env, "materials for 1 (short)"), 1, "debug")
end)

H.test("a material you can craft from your bags: orange, and a click queues it above the row", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    local Sub, Tip, Click = ShowRows(ns, env)
    env.bags = { [CURED] = 8, [THICK_HIDE] = 5, [SALT] = 5, [BEAR_FLANK] = 1 }
    Queue(ns, env, MEAT, 1)
    Queue(ns, env, HELMET, 10)
    H.eq(Sub(2), "Leatherworking: materials for 8 of 10", "the recipe was not seen yet")
    -- the profession window lists what you know; a recipe you have not learned is no offer
    env.listed = { HIDE, HELMET }
    env.unlearned = HIDE
    env.FireEvent("TRADE_SKILL_LIST_UPDATE")
    env.FlushTimers()
    env.FlushTimers()
    H.eq(Sub(2), "Leatherworking: materials for 8 of 10", "not learned")
    env.unlearned = nil
    env.FireEvent("TRADE_SKILL_LIST_UPDATE")
    env.FlushTimers()
    env.FlushTimers()
    H.same(env.ForeverCraftQueueDB.known, { [LEATHERWORKING] = { name = "Leatherworking",
        recipes = { [HIDE] = true, [HELMET] = true } } }, "kept per character")
    H.eq(Sub(2), "Leatherworking: craft materials first", "orange")
    local tip = Tip(2)
    Has(tip, "Cured Thick Hide   8 / 10")
    Has(tip, "2 more can be crafted: Thick Hide, Deeprock Salt in your bags")
    Has(tip, "Click: queue 2 Cured Thick Hide above this row")
    env.printed = {}
    Click(2)
    H.eq(Rows(ns), "Smoked Bear Meat x1, Cured Thick Hide x2, Wild Leather Helmet x10", "right above it")
    H.eq(ns.Queue()[2].skillLine, LEATHERWORKING, "a whole row")
    H.eq(#ns.Queue()[2].reagents, 2, "with its materials")
    H.eq(#Printed(env, "Added to the craft queue: |cFFFF8000Cured Thick Hide x2"), 1, "said in the chat")
    H.eq(Sub(3), "Leatherworking", "nothing missing now")
    Click(3)
    H.eq(#ns.Queue(), 3, "nothing left to offer")
end)

-- The recipes of Leatherworking this character was seen to know
local function Known(...)
    local recipes = {}
    for _, recipeID in ipairs({ ... }) do recipes[recipeID] = true end
    return { known = { [LEATHERWORKING] = { name = "Leatherworking", recipes = recipes } } }
end

H.test("what a row could craft goes to a row above: not 'craft materials first', the part is offered (FRV-998)", function()
    local ns, env = Load({ saved = Known(HIDE) })
    LoadProfessionWindow(env)
    local Sub, Tip, Click = ShowRows(ns, env)
    -- 2 cured hides and thick hide and salt for 2 more: 4 in all, the two rows want 6
    env.bags = { [CURED] = 2, [THICK_HIDE] = 2, [SALT] = 2 }
    Queue(ns, env, HELMET, 4)
    Queue(ns, env, SHOULDERS, 2)
    H.eq(Sub(1), "Leatherworking: craft materials first", "the helmets get them")
    H.eq(Sub(2), "Leatherworking: missing materials", "the shoulders do not")
    Has(Tip(2), "Click: queue 2 Cured Thick Hide above this row", "the part")
    Click(1)
    H.eq(Rows(ns), "Cured Thick Hide x2, Wild Leather Helmet x4, Wild Leather Shoulders x2", "above the helmets")
    H.eq(Sub(2), "Leatherworking", "the row that said 'craft materials first' lacks nothing")
end)

H.test("a click that would cost the row crafts it has is not offered (FRV-998)", function()
    local ns, env = Load({ saved = Known(HIDE, OTHER_HIDE) })
    LoadProfessionWindow(env)
    local Sub, Tip, Click = ShowRows(ns, env)
    env.bags = { [CURED] = 1, [THICK_HIDE] = 4, [SALT] = 4, [LIGHT_LEATHER] = 6 }
    Queue(ns, env, ARMOR, 3)
    Queue(ns, env, HIDE, 4)
    Queue(ns, env, SHOULDERS, 4)
    -- one vest of 1 + 4 hides, 2 are left; 2 more would make a second vest and leave 1
    H.eq(Sub(3), "Leatherworking: materials for 2 of 4", "2 of 4, and no more to get")
    H.eq(Tip(3):find("Click:", 1, true), nil, "no offer")
    Click(3)
    H.eq(Rows(ns), "Wild Leather Vest x3, Cured Thick Hide x4, Wild Leather Shoulders x4", "the click changes nothing")
    H.eq(ns.Materials(true).rows[SHOULDERS].craftable, 2, "still 2")
end)

-- The open profession window's list is read
local function ReadList(ns, env)
    env.FireEvent("TRADE_SKILL_LIST_UPDATE")
    env.FlushTimers()
    env.FlushTimers()
    ns.Refresh()
end

H.test("a profession given up and learned again: a recipe the game says you do not know leaves the saved ones (FRV-999)", function()
    local ns, env = Load({ saved = Known(HIDE, HELMET, OTHER_HIDE) })
    LoadProfessionWindow(env)
    local Sub, _, Click = ShowRows(ns, env)
    env.GetProfessions = function() return 5 end
    env.GetProfessionInfo = function() return "Leatherworking", 1, 75, 150, 1, 1, LEATHERWORKING end
    env.unlearned = HIDE
    env.listed = { HELMET }
    env.bags = { [CURED] = 1, [THICK_HIDE] = 5, [SALT] = 5 }
    Queue(ns, env, HELMET, 3)
    -- before the list is read the open window's answer already counts
    H.eq(ns.KnownRecipes()[LEATHERWORKING].recipes[HIDE], true, "still saved")
    H.eq(Sub(1), "Leatherworking: materials for 1 of 3", "but not offered")
    ReadList(ns, env)
    H.same(ns.KnownRecipes()[LEATHERWORKING].recipes, { [HELMET] = true, [OTHER_HIDE] = true },
        "gone; one the window's search hides stays")
    H.eq(Sub(1), "Leatherworking: materials for 1 of 3", "short")
    Click(1)
    H.eq(Rows(ns), "Wild Leather Helmet x3", "nothing unknown queued")
    -- learned at the trainer again
    env.unlearned = nil
    env.listed = { HIDE, HELMET }
    ReadList(ns, env)
    H.eq(Sub(1), "Leatherworking: craft materials first", "offered again")
end)

H.test("a closed profession's recipes are offered as saved, whatever the game says of them then (FRV-999)", function()
    local ns, env = Load({ saved = Known(HIDE, HELMET) })
    LoadProfessionWindow(env)
    local Sub = ShowRows(ns, env)
    env.learnedOpenOnly = true
    env.bags = { [CURED] = 1, [THICK_HIDE] = 5, [SALT] = 5, [BEAR_FLANK] = 1 }
    Queue(ns, env, HELMET, 3)
    H.eq(Sub(1), "Leatherworking: craft materials first", "its window open")
    CloseWindow(env)
    ns.Refresh()
    H.eq(Sub(1), "Leatherworking: craft materials first", "closed")
    OpenWindow(env, COOKING)
    env.listed = { MEAT }
    ReadList(ns, env)
    H.eq(Sub(1), "Leatherworking: craft materials first", "another one open")
    H.same(ns.KnownRecipes()[LEATHERWORKING].recipes, { [HIDE] = true, [HELMET] = true }, "both kept")
end)

H.test("a run that ends for a material you can craft says so instead of missing; a profession given up offers nothing", function()
    local known = { [LEATHERWORKING] = { name = "Leatherworking", recipes = { [HIDE] = true } } }
    local ns, env = Load({ saved = { known = known } })
    LoadProfessionWindow(env)
    env.bags = { [THICK_HIDE] = 5, [SALT] = 5 }
    Queue(ns, env, HELMET, 2)
    env.printed = {}
    Press(ns, env)
    H.eq(#Printed(env, "Wild Leather Helmet needs 2 Cured Thick Hide first. You can craft that"), 1, "chat")
    -- the client names your professions: Cooking alone
    env.GetProfessions = function() return nil, nil, nil, nil, 7 end
    env.GetProfessionInfo = function() return "Cooking", 1, 1, 300, 1, 1, COOKING end
    env.printed = {}
    Press(ns, env)
    H.eq(#Printed(env, "missing 2 Cured Thick Hide for Wild Leather Helmet"), 1, "not yours any more")
end)

H.test("the add buttons work for a recipe only the queue's products cover", function()
    local ns, env = Load()
    local page = LoadProfessionWindow(env)
    local button = env.ForeverCraftQueueAddAllButton
    button.SetEnabled = function(self, on) self.enabled = on end
    local lines = {}
    env.GameTooltip.AddLine = function(_, text) lines[#lines + 1] = text end
    env.bags = { [THICK_HIDE] = 4, [SALT] = 4 }
    Queue(ns, env, HIDE, 4)
    env.selected, env.craftable, env.countBox = HELMET, 0, 0
    page:ValidateControls()
    H.eq(button.enabled, true, "usable")
    button.scripts.OnEnter(button)
    H.eq(lines[2], "Your bags hold the materials for none yet, but the queue makes them for 4.", "the tooltip")
    button.scripts.OnClick()
    H.eq(Rows(ns), "Cured Thick Hide x4, Wild Leather Helmet x4", "Add All: what the hides make")
    env.ForeverCraftQueueAddButton.scripts.OnClick()
    H.eq(Rows(ns), "Cured Thick Hide x4, Wild Leather Helmet x1", "Add to Queue: one, the box has no number")
    ns.RemoveQueueRow(1)
    page:ValidateControls()
    H.eq(button.enabled, false, "off without the hides")
end)

H.test("the saved queue is cleaned at load and stays the saved table", function()
    local saved = { queue = {
        { recipeID = BOOTS, name = "Dusky Boots", count = 10, skillLine = LEATHERWORKING, profession = "Leatherworking" },
        { recipeID = "x", count = 1, skillLine = 1 },
        { recipeID = MEAT, name = "Smoked Bear Meat", count = 60, skillLine = COOKING, profession = "Cooking" }
    } }
    local ns, env = Load({ saved = saved })
    H.eq(Rows(ns), "Dusky Boots x10, Smoked Bear Meat x60", "queue")
    H.eq(env.ForeverCraftQueueDB.queue, ns.Queue(), "saved table")
    H.eq(env.ForeverCraftQueueSettings.enabled, true, "settings filled in")
    H.eq(env.ForeverCraftQueueSettings.autoOpen, true, "the panel opens with the profession window")
    H.eq(env.ForeverCraftQueueSettings.openOnAdd, false, "not when a recipe is added")
    H.eq(env.ForeverCraftQueueSettings.wheel, true, "the mouse wheel continues a waiting queue")
    H.same(env.ForeverCraftQueueSettings.auto, { craftStrikes = 0, openStrikes = 0 }, "nothing known about the game yet")
    H.eq(env.ForeverCraftQueueDB.trace, nil, "no trace")
end)

H.test("/fcq off ignores presses and crafts and adds nothing; /fcq on brings it back", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 2)
    env.bags = { [LIGHT_LEATHER] = 80, [THREAD] = 20 }
    env.SlashCmdList.FCQ("off")
    H.eq(#Printed(env, "Forever Craft Queue disabled"), 1, "off")
    H.eq(env.ForeverCraftQueueOpenButton:IsShown(), false, "no Open Queue")
    Press(ns, env)
    Crafted(env, BOOTS)
    Queue(ns, env, BOOTS, 1)
    H.eq(#seen.asked, 0, "no craft")
    H.eq(Rows(ns), "Dusky Boots x2", "queue unchanged")
    env.SlashCmdList.FCQ("on")
    Press(ns, env)
    H.same(seen.crafted[1], { BOOTS, 2 }, "crafts again")
end)

H.test("the slash commands: help, unknown, wrong argument count", function()
    local _, env = Load()
    env.SlashCmdList.FCQ("help")
    H.eq(#Printed(env, "/fcq clear"), 1, "help lists clear")
    env.SlashCmdList.FCQ("dance")
    H.eq(#Printed(env, "Failed to find subcommand 'dance'. Use /fcq help"), 1, "unknown")
    env.SlashCmdList.FCQ("clear now")
    H.eq(#Printed(env, "Wrong number of arguments for 'clear' (expected 0)"), 1, "arguments")
    env.SlashCmdList.FCQ("debug")
    H.eq(#Printed(env, "Forever Craft Queue v0.0.0-test debug:"), 1, "debug")
    env.SlashCmdList.FCQ("debug dance")
    H.eq(#Printed(env, "Invalid value 'dance' for 'debug' (expected retry or trace)"), 1, "no such form of debug")
    env.SlashCmdList.FCQ("debug trace now")
    H.eq(#Printed(env, "Wrong number of arguments for 'debug' (expected 0 to 1)"), 1, "one form at most")
    env.SlashCmdList.FCQ("debug retry")
    H.eq(#Printed(env, "Forgot what the game allowed without a key press"), 1, "the retry")
end)

H.test("the API for other AddOns: sets a count, places a material first, reads the queue, says nothing (FRV-647)", function()
    local ns, env, seen = Load()
    local api = env.ForeverCraftQueueAPI
    H.same({ api.version, api.IsEnabled() }, { 2, true }, "its version, on")
    local function Info(id)
        local r = RECIPES[id]
        return { recipeID = id, name = r.name, skillLine = r.skillLine, profession = PROFESSION_NAMES[r.skillLine],
            reagents = { { itemID = r.reagents[1][1], need = r.reagents[1][2] } } }
    end
    H.same({ api.SetRecipe(Info(BOOTS), 7) }, { true, 7 }, "a new row")
    H.same({ api.SetRecipe(Info(BOOTS), 4) }, { true, 4, 7 }, "set, not added on top")
    H.same({ api.SetRecipe(Info(MEAT), 2) }, { true, 2 }, "another")
    H.same({ api.SetRecipe(Info(CLOAK), 3, BOOTS) }, { true, 3 }, "a material of the boots")
    H.same({ api.SetRecipe(Info(MEAT), 2, CLOAK) }, { true, 2, 2 }, "a queued row moves before the recipe that needs it")
    H.same({ api.SetRecipe(Info(MEAT), 2, BOOTS) }, { true, 2, 2 }, "one that is before it stays")
    local list = api.GetQueue()
    H.same({ list[1].recipeID, list[2].recipeID, list[3].recipeID, #list }, { MEAT, CLOAK, BOOTS, 3 }, "the order")
    H.same({ list[3].name, list[3].count, list[3].skillLine, list[3].profession }, { "Dusky Boots", 4, LEATHERWORKING, "Leatherworking" },
        "a row")
    list[3].count = 99
    H.same({ api.GetCount(BOOTS), api.GetCount(12345) }, { 4, nil }, "a copy: the queue stays")
    H.same({ api.SetRecipe({ name = "broken" }, 2) }, { false, "invalid" }, "no recipe")
    H.same({ api.SetRecipe(Info(BOOTS), 0) }, { false, "invalid" }, "no count")
    H.eq(#env.printed, 0, "no chat line of its own")
    -- the profession window
    H.eq(api.OpenProfession("x"), false, "no skill line")
    H.eq(api.OpenProfession(COOKING), true, "opened")
    H.eq(api.OpenProfession(COOKING), true, "open already")
    H.same(seen.opened, { COOKING }, "asked once")
    -- switched off
    env.ForeverCraftQueueSettings.enabled = false
    H.same({ api.IsEnabled(), api.SetRecipe(Info(BOOTS), 9) }, { false, false, "off" }, "off: nothing changes")
    H.eq(ns.Queue()[3].count, 4, "the queue as it was")
end)

--------------------------------------------------------------------------------
-- A recipe not learned yet (FRV-1306)
--------------------------------------------------------------------------------

-- What another AddOn says of a recipe; more: the fields of version 2
local function ApiInfo(id, more)
    local r = RECIPES[id]
    local info = { recipeID = id, name = r.name, skillLine = r.skillLine, profession = PROFESSION_NAMES[r.skillLine], reagents = {} }
    for index, reagent in ipairs(r.reagents) do
        info.reagents[index] = { itemID = reagent[1], need = reagent[2] }
    end
    for key, value in pairs(more or {}) do info[key] = value end
    return info
end

local UNLEARNED = { learned = false, needSkill = 120, where = "Pattern on the AH" }

H.test("a recipe not learned yet: its row says so in red, with the skill it needs and where to get it", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    local Sub, Tip = ShowRows(ns, env)
    env.bags = { [LIGHT_LEATHER] = 100, [THREAD] = 100 }
    local api = env.ForeverCraftQueueAPI
    H.same({ api.SetRecipe(ApiInfo(BOOTS, UNLEARNED), 5) }, { true, 5 }, "taken")
    ns.Refresh()
    H.eq(Sub(1), "Leatherworking: recipe not learned", "with all its materials in the bags")
    Has(Tip(1), "Process queue passes over it until you learn it")
    Has(Tip(1), "Needs Leatherworking 120. Pattern on the AH")
    env.GetProfessions = function() return 5 end
    env.GetProfessionInfo = function() return "Leatherworking", 1, 58, 75, 1, 1, LEATHERWORKING end
    Has(Tip(1), "Needs Leatherworking 120, you have 58. Pattern on the AH")
    env.GetProfessionInfo = function() return "Cooking", 1, 58, 75, 1, 1, COOKING end
    Has(Tip(1), "Needs Leatherworking 120, you do not have the profession. Pattern on the AH")
    -- a caller that knows no more
    api.SetRecipe(ApiInfo(BOOTS, { learned = false }), 5)
    ns.Refresh()
    H.eq(Sub(1), "Leatherworking: recipe not learned", "as well")
    H.eq(table.concat({ Tip(1) }):find("Needs", 1, true), nil, "nothing made up")
    -- it is a row as any other
    api.SetRecipe(ApiInfo(CLOAK), 2)
    ns.MoveQueueRow(1, 1)
    ns.SetQueueCount(2, 9)
    H.eq(Rows(ns), "Hillman's Cloak x2, Dusky Boots x9", "moved and changed")
    ns.RemoveQueueRow(2)
    H.eq(Rows(ns), "Hillman's Cloak x2", "removed")
end)

H.test("a call of the API's version 1, and Add to Queue, make a normal row, also of one that waited", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    local Sub = ShowRows(ns, env)
    env.bags = { [LIGHT_LEATHER] = 100, [THREAD] = 100 }
    env.ForeverCraftQueueAPI.SetRecipe(ApiInfo(BOOTS), 5)
    ns.Refresh()
    H.eq(Sub(1), "Leatherworking", "version 1's fields")
    env.ForeverCraftQueueAPI.SetRecipe(ApiInfo(CLOAK, UNLEARNED), 5)
    ns.Refresh()
    H.eq(Sub(2), "Leatherworking: recipe not learned", "waits")
    env.learnedOpenOnly = true
    Queue(ns, env, CLOAK, 3)
    H.eq(Sub(2), "Leatherworking", "queued from the window that knows it")
end)

H.test("a run passes over a recipe not learned, stops when only such rows are left and says which to learn", function()
    local ns, env, seen = Load()
    LoadProfessionWindow(env)
    env.bags = { [LIGHT_LEATHER] = 100, [THREAD] = 100, [BEAR_FLANK] = 10 }
    env.unlearned = BOOTS
    local api = env.ForeverCraftQueueAPI
    api.SetRecipe(ApiInfo(BOOTS, UNLEARNED), 5)
    api.SetRecipe(ApiInfo(CLOAK), 2)
    H.eq(select(2, ns.ProcessState()), "Next: Hillman's Cloak. Opens Leatherworking first.", "the status names the row below")
    Press(ns, env)
    H.same(seen.crafted, { { CLOAK, 2 } }, "the row below, not the boots")
    Make(env)
    Wait(env, 1)
    H.eq(Rows(ns), "Dusky Boots x5", "it stays queued")
    H.eq(#Printed(env, "learn Dusky Boots first"), 1, "the chat says why")
    H.eq(select(2, ns.ProcessState()), "Stopped: learn Dusky Boots first. Process queue goes on from here.", "and the panel")
    H.eq(#seen.crafted, 1, "nothing more crafted")
    -- a row that lacks materials is named before one to learn
    env.bags = {}
    api.SetRecipe(ApiInfo(MEAT), 2)
    Press(ns, env)
    H.eq(#Printed(env, "missing 2 Bear Meat for Smoked Bear Meat"), 1, "what you can do something about")
    ns.RemoveQueueRow(2)
    H.eq(select(2, ns.ProcessState()), "Learn Dusky Boots first. Hover its row to see how.", "before a press")
end)

H.test("a recipe learned makes its row a normal one at its place, by the game's event or its window", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    local Sub = ShowRows(ns, env)
    env.bags = { [LIGHT_LEATHER] = 100, [THREAD] = 100 }
    env.learnedOpenOnly = true
    env.unlearned = BOOTS
    CloseWindow(env)
    local api = env.ForeverCraftQueueAPI
    api.SetRecipe(ApiInfo(BOOTS, UNLEARNED), 5)
    api.SetRecipe(ApiInfo(CLOAK, UNLEARNED), 2)
    ns.Refresh()
    Press(ns, env)
    H.eq(select(2, ns.ProcessState()):find("Stopped: learn Dusky Boots first", 1, true), 1, "both wait")
    -- a pattern read or a trainer visited, no window open
    env.FireEvent("NEW_RECIPE_LEARNED", MEAT)
    H.eq(Sub(1), "Leatherworking: recipe not learned", "another recipe")
    env.unlearned = nil
    env.FireEvent("NEW_RECIPE_LEARNED", BOOTS)
    env.FlushTimers()
    H.eq(Sub(1), "Leatherworking", "learned")
    H.eq(Sub(2), "Leatherworking: recipe not learned", "the other one not")
    H.eq(Rows(ns), "Dusky Boots x5, Hillman's Cloak x2", "at its place")
    H.eq(select(2, ns.ProcessState()), "Next: Dusky Boots. Opens Leatherworking first.", "no old reason left")
    H.eq(ns.KnownRecipes()[LEATHERWORKING].recipes[BOOTS], true, "kept as known")
    -- the caller that has not heard of it yet
    api.SetRecipe(ApiInfo(BOOTS, UNLEARNED), 6)
    ns.Refresh()
    H.eq(Sub(1), "Leatherworking", "what is known counts")
    -- without the event: its open window answers at once, and after its closing it stays, also when the window's search
    -- hid the recipe
    OpenWindow(env, LEATHERWORKING)
    env.listed = {}
    ns.Refresh()
    H.eq(Sub(2), "Leatherworking", "the window knows it")
    ReadList(ns, env)
    CloseWindow(env)
    ns.Refresh()
    H.eq(Sub(2), "Leatherworking", "closed again")
end)

H.test("a saved recipe the open window says you do not know waits, and is no longer known", function()
    local ns, env, seen = Load({ saved = Known(BOOTS) })
    LoadProfessionWindow(env)
    local Sub = ShowRows(ns, env)
    env.bags = { [LIGHT_LEATHER] = 100, [THREAD] = 100 }
    env.unlearned = BOOTS
    env.ForeverCraftQueueAPI.SetRecipe(ApiInfo(BOOTS, UNLEARNED), 5)
    ns.Refresh()
    H.eq(Sub(1), "Leatherworking", "known as saved")
    Press(ns, env)
    H.same({ #seen.opened, #seen.crafted }, { 1, 0 }, "its window opened, nothing crafted")
    ns.Refresh()
    H.eq(Sub(1), "Leatherworking: recipe not learned", "the game's word")
    ReadList(ns, env)
    CloseWindow(env)
    ns.Refresh()
    H.eq(Sub(1), "Leatherworking: recipe not learned", "and after it")
end)

H.test("a recipe not learned is saved with the queue", function()
    local ns, env = Load()
    env.ForeverCraftQueueAPI.SetRecipe(ApiInfo(BOOTS, UNLEARNED), 5)
    env.ForeverCraftQueueAPI.SetRecipe(ApiInfo(CLOAK), 2)
    local again, client = Load({ saved = env.ForeverCraftQueueDB })
    H.same(again.Queue()[1].unlearned, { skill = 120, where = "Pattern on the AH" }, "after a reload")
    H.same({ again.NotLearned(again.Queue()[1]), again.NotLearned(again.Queue()[2]) }, { true, false }, "only that one")
    client.bags = { [LIGHT_LEATHER] = 100, [THREAD] = 100 }
    H.eq(again.Step().row.name, "Hillman's Cloak", "still passed over")
end)

H.test("a recipe not learned neither uses nor makes anything for the other rows and the bag space", function()
    local ns, env = Load()
    LoadProfessionWindow(env)
    local Sub, Tip = ShowRows(ns, env)
    local api = env.ForeverCraftQueueAPI
    env.bags = { [LIGHT_LEATHER] = 20, [THREAD] = 4, [THICK_HIDE] = 9, [SALT] = 9 }
    api.SetRecipe(ApiInfo(BOOTS, UNLEARNED), 2)
    api.SetRecipe(ApiInfo(CLOAK), 5)
    ns.Refresh()
    H.eq(Sub(2), "Leatherworking", "all 20 leather are the cloaks'")
    api.SetRecipe(ApiInfo(HIDE, UNLEARNED), 9)
    api.SetRecipe(ApiInfo(HELMET), 3)
    ns.Refresh()
    H.eq(Sub(4), "Leatherworking: missing materials", "no hides from the row above")
    Has(Tip(4), "Cured Thick Hide   0 / 3")
    -- the bag space: 2 free slots and the one the third craft frees take 3 boots
    ns, env = Load()
    FakeBags(env, { [0] = { 6, 0, nil, nil, { { LIGHT_LEATHER, 20 }, { THREAD, 20 }, { LIGHT_LEATHER, 20 }, { THREAD, 20 } } } })
    api = env.ForeverCraftQueueAPI
    api.SetRecipe(ApiInfo(BOOTS, UNLEARNED), 4)
    H.eq(ns.Space(), nil, "nothing made, nothing missing")
    api.SetRecipe(ApiInfo(BOOTS), 4)
    H.eq(ns.Space() ~= nil, true, "learned: its 4 boots do not fit")
end)

--------------------------------------------------------------------------------
-- The settings (FRV-582, FRV-592)
--------------------------------------------------------------------------------

local DONE, PING = 878, 3175

-- Three rows on a client that is known to want a press for each: one waits, the next too, then the queue is done
local function CraftThree(settings)
    settings.auto = { craft = false }
    local ns, env, seen = Load({ settings = settings })
    LoadProfessionWindow(env)
    env.bags = { [LIGHT_LEATHER] = 80, [THREAD] = 20, [CURED] = 5 }
    Queue(ns, env, BOOTS, 1)
    Queue(ns, env, CLOAK, 1)
    Queue(ns, env, HELMET, 1)
    env.printed = {}
    for _ = 1, 3 do
        Press(ns, env)
        Make(env)
        Wait(env, 0.6)
        Wait(env, 0.6)
    end
    H.eq(#ns.Queue(), 0, "crafted")
    return seen, env
end

-- A run that stops by itself: no materials
local function StopShort(settings)
    local ns, env, seen = Load({ settings = settings })
    LoadProfessionWindow(env)
    Queue(ns, env, BOOTS, 1)
    env.printed = {}
    Press(ns, env)
    return seen, env
end

H.test("which sound plays for done, waiting and stopped with each switch (FRV-582)", function()
    H.same((CraftThree({})).sounds, { PING, PING, DONE }, "both on: a ping per wait, never the ready check")
    H.same((StopShort({})).sounds, { PING }, "stopped")
    H.same((CraftThree({ doneSound = false, alertSound = true })).sounds, { PING, PING }, "no done sound")
    H.same((StopShort({ doneSound = false, alertSound = true })).sounds, { PING }, "stopped still calls")
    H.same((CraftThree({ doneSound = true, alertSound = false })).sounds, { DONE }, "only done")
    H.same((StopShort({ doneSound = true, alertSound = false })).sounds, {}, "stopped is silent")
end)

H.test("the one sound switch of 1.7.9 and older counts for both new ones, once (FRV-582)", function()
    local seen, env = CraftThree({ doneSound = false })
    H.same(seen.sounds, {}, "off: both off")
    H.eq(env.ForeverCraftQueueSettings.alertSound, false, "saved")
    seen = CraftThree({ doneSound = true })
    H.same(seen.sounds, { PING, PING, DONE }, "on: both on")
    seen = CraftThree({ doneSound = "broken" })
    H.same(seen.sounds, { PING, PING, DONE }, "no switch at all: the defaults")
end)

H.test("the one autoOpen of 1.9.4 and older counts for openOnAdd too, once and in every set (FRV-1209)", function()
    local function Both(set) return { set.autoOpen, set.openOnAdd } end
    local settings = { autoOpen = true, characters = { ["Elfiehu Ntress"] = { autoOpen = false },
        ["Shapri Estess"] = { autoOpen = true }, ["Third One"] = { wheel = false } } }
    local function Check(all, elfiehu, shapri, third, message)
        Load({ settings = settings })
        local sets = settings.characters
        H.same({ Both(settings), Both(sets["Elfiehu Ntress"]), Both(sets["Shapri Estess"]), Both(sets["Third One"]) },
            { all, elfiehu, shapri, third }, message)
    end
    local ON, OFF = { true, true }, { false, false }
    Check(ON, OFF, ON, ON, "on: both on, off: both off, a set without it: as All characters")
    settings.openOnAdd = false
    settings.characters["Elfiehu Ntress"].openOnAdd = true
    Check({ true, false }, { false, true }, ON, ON, "a later login changes nothing")
    settings = { autoOpen = false, characters = { ["Elfiehu Ntress"] = { autoOpen = true } } }
    Load({ settings = settings })
    H.same({ Both(settings), Both(settings.characters["Elfiehu Ntress"]) }, { OFF, ON }, "All characters off")
    -- nothing to carry over
    settings = { wheel = true, characters = "broken" }
    Load({ settings = settings })
    H.same(Both(settings), { true, false }, "no autoOpen saved: the defaults")
    settings = { autoOpen = "broken", characters = { "broken" } }
    Load({ settings = settings })
    H.same(Both(settings), { true, false }, "a broken one: the defaults")
end)

H.test("Defaults and an export from before the second option (FRV-1209)", function()
    local ns, env = Load({ settings = { autoOpen = false, openOnAdd = true } })
    ns.settings:OnGameDefaults()
    H.same({ ns.GetDB().autoOpen, ns.GetDB().openOnAdd }, { true, false }, "Defaults")
    H.eq(ns.settings:GetPart("*").settings.openOnAdd, false, "part of an export")
    local JFA = env.JimsForeverAddOns
    local data = JFA:ReadExport('{ "format": 1, "date": "2026-12-20", "from": "All characters", "addons": '
        .. '{ "ForeverCraftQueue": { "version": "1.9.4", "settings": { "autoOpen": false, "wheel": false } } } }')
    local result = ns.settings:Compare(data.addons.ForeverCraftQueue.settings, "*")
    H.same({ #result.changes, #result.skipped }, { 2, 0 }, "both of its settings are known")
    H.same({ result.changes[1].entry.path, result.changes[1].new }, { "autoOpen", false }, "the first")
end)

H.test("the chat lines of a run with the switch on and off (FRV-592)", function()
    local _, env = CraftThree({})
    H.eq(#Printed(env, "The craft queue waits for a key press:"), 2, "on: each wait")
    H.eq(#env.printed, 3, "and the done line")
    _, env = CraftThree({ stepChat = false })
    H.eq(#Printed(env, "Craft queue done: |cFFFF80003 recipes, 3 crafts"), 1, "off: done")
    H.eq(#env.printed, 1, "nothing else")
    _, env = StopShort({ stepChat = false })
    H.eq(#Printed(env, "Craft queue stopped: |cFFFF8000missing 8 Light Leather, 2 Coarse Thread for Dusky Boots"), 1, "why it stopped")
    H.eq(#env.printed, 1, "nothing else")
end)

H.test("with the chat switch off stop, go on, join and what the game allows are silent, errors are not (FRV-592)", function()
    local ns, env = Load({ settings = { stepChat = false } })
    LoadProfessionWindow(env)
    env.bags = PLENTY
    Queue(ns, env, BOOTS, 2)
    Queue(ns, env, CLOAK, 1)
    env.printed = {}
    Press(ns, env)
    Press(ns, env)
    Press(ns, env)
    Make(env)
    Wait(env, 0.6)
    H.eq(env.ForeverCraftQueueSettings.auto.craft, true, "learned")
    H.eq(#env.printed, 0, "without a word")
    env.combat = true
    ns.Process()
    H.eq(#Printed(env, "Failed to process the craft queue. Not available in combat"), 1, "an error")
end)

H.test("the taskbar icon flashes once per wait, stop and done while its switch is on, off by default (FRV-592)", function()
    H.eq((CraftThree({})).flashes, nil, "off by default")
    H.eq((CraftThree({ flash = true })).flashes, 3, "two waits and done")
    H.eq((CraftThree({ flash = true, doneSound = false, alertSound = false })).flashes, 3, "also without the sounds")
    H.eq((StopShort({ flash = true })).flashes, 1, "stopped by itself")
end)

H.test("a character's own set counts for that character only; what belongs to the account stays there (FRV-582)", function()
    local settings = { wheel = true, panelPos = { point = "TOP", relPoint = "TOP", x = 1, y = 2 },
        characters = { ["Elfiehu Ntress"] = { wheel = false, dock = false } } }
    local ns, env = Load({ settings = settings, name = { "Elfiehu", "Ntress" } })
    H.eq(ns.GetDB().wheel, false, "its own")
    H.eq(ns.GetDB().alertSound, true, "what its set lacks comes from All characters")
    env.SlashCmdList.FCQ("off")
    H.eq(ns.IsEnabled(), false, "off for it")
    H.eq(settings.enabled, true, "on for the others")
    ns.SetOption("flash", true, "*")
    H.eq(settings.flash, true, "All characters changed")
    H.eq(ns.GetDB().flash, false, "not this one")
    H.eq(ns.PanelPosition().x, 1, "one place for the account")
    H.eq(settings.characters["Elfiehu Ntress"].auto, nil, "nothing else in the set")
    local other = Load({ settings = settings, name = { "Shapri", "Estess" } })
    H.same({ other.IsEnabled(), other.GetDB().wheel, other.GetDB().flash }, { true, true, true }, "another character")
end)

H.test("removing a character's set with the AddOn on ends its run when All characters has it off (FRV-582)", function()
    local ns, env = Load({ settings = { enabled = false, characters = { ["Elfiehu Ntress"] = { enabled = true } } },
        name = { "Elfiehu", "Ntress" } })
    LoadProfessionWindow(env)
    env.bags = PLENTY
    Queue(ns, env, BOOTS, 2)
    ns.ShowPanel()
    Press(ns, env)
    H.eq(select(1, ns.ProcessState()), "Stop", "a run goes")
    ns.settings:RemoveSet("Elfiehu Ntress")
    H.eq(env.ForeverCraftQueueEventFrame.scripts.OnUpdate, nil, "ended")
    H.eq(env.ForeverCraftQueueFrame:IsShown(), false, "the panel too")
    H.eq(#ns.Queue(), 1, "the queue stays")
end)

H.test("the settings page: a checkbox with a tooltip per setting, the panel above the Options window (FRV-582)", function()
    local ns, env = Load({ page = true })
    local tip
    function env.GameTooltip:SetText(text) tip = { text } end
    function env.GameTooltip:AddLine(text) tip[#tip + 1] = text end
    for _, entry in ipairs(ns.settings.def.list) do
        local box = env["ForeverCraftQueueSettings" .. entry.path]
        H.eq(box ~= nil, true, "on the page: " .. entry.path)
        box.hooks.OnEnter(box)
        H.same({ tip[1], tip[2] }, { entry.label, entry.tip }, "its tooltip: " .. entry.path)
        H.eq(box:GetChecked(), entry.default, "its value: " .. entry.path)
        box:SetChecked(not entry.default)
        box.scripts.OnClick(box)
        H.eq(ns.GetDB()[entry.path], not entry.default, "changed: " .. entry.path)
        box:SetChecked(entry.default)
        box.scripts.OnClick(box)
        H.eq(ns.GetDB()[entry.path], entry.default, "and back: " .. entry.path)
    end
    ns.SetPanelPosition({ point = "TOP", relPoint = "TOP", x = 1, y = 2 })
    local strata
    ns.ShowPanel()
    env.ForeverCraftQueueFrame.SetFrameStrata = function(_, value) strata = value end
    local show = env.ForeverCraftQueueSettingsShow
    show.scripts.OnClick(show)
    H.eq(env.ForeverCraftQueueFrame:IsShown(), true, "a shown panel stays")
    H.eq(strata, "DIALOG", "above the Options window")
    env.ForeverCraftQueueFrame.scripts.OnHide(env.ForeverCraftQueueFrame)
    H.eq(strata, "MEDIUM", "as before once it closes")
    -- Defaults leaves the switch and the panel's place alone; the page's button resets the place
    ns.SetOption("enabled", false)
    ns.SetOption("wheel", false)
    ns.settings:OnGameDefaults()
    H.same({ ns.GetDB().enabled, ns.GetDB().wheel, ns.PanelPosition().x }, { false, true, 1 }, "Defaults")
    env.ForeverCraftQueueSettingswheel.hooks.OnEnter(env.ForeverCraftQueueSettingswheel)
    H.eq(tip[#tip], 'Needs "Enable Forever Craft Queue".', "why it is greyed")
    ns.SetOption("enabled", true)
    local reset = env.ForeverCraftQueueSettingsResetPosition
    reset.scripts.OnClick(reset)
    H.eq(ns.PanelPosition(), nil, "the middle of the screen")
end)

--------------------------------------------------------------------------------
-- Each row's crafting station (FRV-1061)
--------------------------------------------------------------------------------

local SEWING_MACHINE, TANNING_RACK = 279945, 279941
local PLACE_SEWING_MACHINE, PLACE_TANNING_RACK = 1307391, 1307395
local YELLOW, ORANGE, RED, GREY = "1 1 0.2", "1 0.6 0.1", "1 0.3 0.3", "0.62 0.62 0.62"

-- The panel with Devilsaur Leggings x4 queued, all materials there: Leatherworking 300, no station near or held.
-- env.near: whether the game says the recipes' station is near (nil: no answer); env.bank: units in the bank;
-- env.itemCooldown = { start, duration } of every camp feature. Returns ns, env and Line(index) ("text / color"), Tip,
-- Second (one second passes on the panel)
local function Leggings(options)
    local ns, env = Load(options)
    LoadProfessionWindow(env)
    env.rank, env.modifier, env.near, env.bank = 300, 0, false, {}
    env.GetProfessions = function() return 5 end
    env.GetProfessionInfo = function() return "Leatherworking", 1, env.rank, 300, 1, 1, LEATHERWORKING, env.modifier end
    env.C_Item.GetItemCount = function(id, bank) return (env.bags[id] or 0) + (bank and env.bank[id] or 0) end
    env.C_Container = { GetItemCooldown = function()
        if env.itemCooldown then return env.itemCooldown[1], env.itemCooldown[2], 1 end
    end }
    env.C_TradeSkillUI.GetRecipeRequirements = function()
        env.askedNear = (env.askedNear or 0) + 1
        if env.near == nil then return {} end
        return { { name = "Knife", met = false, type = 1 }, { name = "Sewing Machine", met = env.near, type = 0 } }
    end
    local Sub, Tip, _, Color = ShowRows(ns, env)
    env.bags = { [CURED] = 100 }
    Queue(ns, env, LEGGINGS, 4)
    local function Line(index) return Sub(index or 1) .. " / " .. Color(index or 1) end
    local function Second(seconds)
        env.clock = env.clock + (seconds or 1)
        local panel = env.ForeverCraftQueueFrame
        panel.scripts.OnUpdate(panel, 1)
    end
    return ns, env, Line, Tip, Second
end

H.test("a row with its materials names its station: yellow in your bags, orange without, red below its skill", function()
    local ns, env, Line, Tip = Leggings()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. ORANGE, "none in the bags")
    Has(Tip(1), "Sewing Machine: none in your bags")
    env.bank[SEWING_MACHINE] = 1
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FlushTimers()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. ORANGE, "one in the bank")
    Has(Tip(1), "Sewing Machine: none in your bags (1 in your bank)")
    env.bags[SEWING_MACHINE] = 1
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FlushTimers()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. YELLOW, "one in the bags")
    Has(Tip(1), "Sewing Machine: in your bags")
    env.rank = 285
    env.FireEvent("SKILL_LINES_CHANGED")
    env.FlushTimers()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. RED, "the skill")
    Has(Tip(1), "Sewing Machine: needs Leatherworking 300 to place (you have 285)")
    env.modifier = 15
    env.FireEvent("SKILL_LINES_CHANGED")
    env.FlushTimers()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. YELLOW, "a bonus to the skill counts")
    env.GetProfessionInfo = function() return "Cooking", 1, 300, 300, 1, 1, COOKING, 0 end
    ns.Refresh()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. RED, "no Leatherworker")
    Has(Tip(1), "(you do not have the profession)")
    env.GetProfessions = nil
    ns.Refresh()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. YELLOW, "a skill the client does not tell is no reason")
end)

H.test("a station near you leaves the row as before, also while the cooldown runs", function()
    local _, env, Line, Tip, Second = Leggings()
    env.bags[TANNING_RACK] = 1
    env.itemCooldown = { env.clock, 3600 }
    Second()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. RED, "the cooldown")
    env.near = true
    Second()
    H.eq(Line(), "Leatherworking / " .. GREY, "near: found by the check of each second")
    local tip = Tip(1)
    Has(tip, "Sewing Machine: near you")
    H.eq(tip:find("cooldown", 1, true), nil, "no word of the cooldown")
    env.near = false
    Second()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. RED, "walked away")
end)

H.test("the cooldown of camp features: red with a station and without, its time in the tooltip, gone by itself", function()
    local _, env, Line, Tip, Second = Leggings()
    env.bags[SEWING_MACHINE] = 1
    env.itemCooldown = { env.clock - 1555, 3600 }
    Second()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. RED, "with one in the bags")
    Has(Tip(1), "Sewing Machine: in your bags\nCamp features on cooldown: 34 min")
    Second(60)
    Has(Tip(1), "Camp features on cooldown: 33 min", "the time goes on")
    Second(3600)
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. YELLOW, "over")
    -- the global cooldown right after a cast, and a start before the computer's (the client's clock wraps)
    env.itemCooldown = { env.clock, 1.5 }
    Second()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. YELLOW, "the global cooldown is none")
    env.itemCooldown = { env.clock - 600 + 4294967.296, 3600 }
    Second()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. RED, "a wrapped start")
end)

H.test("the only station placed: the cooldown is known from your own cast, also after a reload", function()
    local ns, env, Line, Tip, Second = Leggings()
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", PLACE_TANNING_RACK, 1)
    env.FlushTimers()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. RED, "no camp feature held, the game says nothing")
    Has(Tip(1), "Sewing Machine: none in your bags\nCamp features on cooldown: 1 h 00 min")
    H.same(env.ForeverCraftQueueDB.placed, { item = TANNING_RACK, at = env.clock }, "saved for the character")
    Second(1800)
    Has(Tip(1), "Camp features on cooldown: 30 min")
    -- the game's own answer wins (the Field Guide's shorter hour)
    env.bags[TANNING_RACK] = 1
    env.itemCooldown = { env.clock - 1800, 2700 }
    Second()
    Has(Tip(1), "Camp features on cooldown: 14 min")
    -- a reload within the hour (the saved table, a later clock)
    local saved = { queue = ns.Queue(), placed = { item = TANNING_RACK, at = 1795400000 - 600 } }
    local _, _, again = Leggings({ saved = saved })
    H.eq(again(), "Leatherworking: requires Sewing Machine / " .. RED, "still known")
    saved = { queue = ns.Queue(), placed = { item = TANNING_RACK, at = 1795400000 - 3600 } }
    _, env, again = Leggings({ saved = saved })
    H.eq(again(), "Leatherworking: requires Sewing Machine / " .. ORANGE, "over")
    H.eq(env.ForeverCraftQueueDB.placed, nil, "and dropped")
end)

H.test("the game does not say whether the station is near: your own stands 15 minutes", function()
    local _, env, Line, _, Second = Leggings()
    env.near = nil
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", PLACE_SEWING_MACHINE, 1)
    env.FlushTimers()
    H.eq(Line(), "Leatherworking / " .. GREY, "just placed")
    Second(899)
    H.eq(Line(), "Leatherworking / " .. GREY, "it stands")
    Second(1)
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. RED, "gone, the cooldown runs on")
    Second(2700)
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. ORANGE, "and is over")
end)

H.test("missing materials and the recipe's own cooldown come first in the line, the tooltip names the station", function()
    local ns, env, Line, Tip = Leggings()
    env.bags = { [SEWING_MACHINE] = 1 }
    ns.Refresh()
    H.eq(Line(), "Leatherworking: missing materials / " .. RED, "no materials")
    Has(Tip(1), "Sewing Machine: in your bags")
    env.bags[CURED] = 100
    env.cooldowns[LEGGINGS] = { 7200, 0 }
    ns.Refresh()
    H.eq(Line(), "Leatherworking: on cooldown (2 h 00 min) / " .. RED, "the recipe's cooldown")
    Has(Tip(1), "Sewing Machine: in your bags")
end)

H.test("one station serves every row that needs it; a recipe without a station stays as it was", function()
    local ns, env, Line, Tip = Leggings()
    env.bags[SEWING_MACHINE] = 1
    env.bags[LIGHT_LEATHER] = 100
    Queue(ns, env, SECOND, 2)
    Queue(ns, env, CLOAK, 1)
    H.eq(Line(1), "Leatherworking: requires Sewing Machine / " .. YELLOW, "the first")
    H.eq(Line(2), "Leatherworking: requires Sewing Machine / " .. YELLOW, "the second")
    H.eq(Line(3), "Leatherworking / " .. GREY, "none needed")
    H.eq(Tip(3):find("Sewing", 1, true), nil, "nor in its tooltip")
    env.printed = {}
    env.SlashCmdList.FCQ("debug")
    H.eq(#Printed(env, "station Sewing Machine: bags (near false, skill 300 of 300, bags 1, bank 0, cooldown none)"), 2, "debug")
end)

H.test("hidden answers count as none, and nothing is asked in a fight", function()
    local ns, env, Line, _, Second = Leggings()
    env.bags[SEWING_MACHINE] = 1
    local hidden = {}
    env.issecretvalue = function(value) return hidden[value] == true end
    env.itemCooldown = { 77777, 3600 }
    hidden[77777] = true
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 77777, 1)
    Second()
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. YELLOW, "a secret cooldown and cast")
    env.combat = true
    env.near = true
    local before = env.askedNear
    Second()
    ns.Refresh()
    H.eq(env.askedNear, before, "not asked")
    H.eq(Line(), "Leatherworking: requires Sewing Machine / " .. YELLOW, "the last answer stays")
    env.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    env.FlushTimers()
    H.eq(Line(), "Leatherworking / " .. GREY, "after the fight")
end)

H.test("the panel is as wide as the longest text of a row's second line, at least 340", function()
    -- shown on a client whose font strings are width units a letter (0: it cannot measure)
    local function Width(unit)
        local ns, env = Load({ before = function(env)
            local create = env.CreateFrame
            env.CreateFrame = function(...)
                local frame = create(...)
                frame.CreateFontString = function()
                    local text = create()
                    function text:SetText(value) self.value = value end
                    function text:GetStringWidth() return #(self.value or "") * unit end
                    return text
                end
                function frame:SetSize(width) self.width = width end
                return frame
            end
        end })
        ns.ShowPanel()
        return env.ForeverCraftQueueFrame.width
    end
    -- the longest: "Engineering: requires Anarchist's Workbench", 43 letters; 155 beside it in a row, 36 beside the rows
    H.eq(Width(6), 43 * 6 + 4 + 155 + 36, "the station's text")
    H.eq(Width(1), 340, "never narrower than before")
    H.eq(Width(0), 440, "not measured")
end)
