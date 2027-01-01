-- ForeverFreeMarket trade/ItemLists.lua, ui/ItemListDialog.lua: the lists of items and their one dialog, "Vendor items to snipe"
-- (FRV-1320) and "Removed from Selling" (FRV-1342). Rules:
--   * an item stands on a list once; the two lists, and Ignored, know nothing of each other
--   * the lists follow the Settings scope: a character with its own settings changes its own copy
--   * the search offers at most 10 names with the text, those that start with it first; the vendor list only what a vendor sells
--   * as text a line per item, "14341, Rune Thread"; only the item ID is read, so a list of the Buying tab reads too; a line that
--     cannot be read is counted and never an error; Add to the list keeps the others, Replace the list does not
--   * the dialog: a suggestion chosen, then Add to list; Clear list asks first; Import says what it found
-- What the sniper does with its list: vendorsnipe_test.lua; Selling with its: sell_test.lua.

local H = require("harness")
local UI = require("ui_stubs")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/BuyLists.lua", "trade/ItemLists.lua", "ui/Layers.lua" }
local NAMES = { ["14341"] = "Rune Thread", ["2321"] = "Fine Thread", ["8343"] = "Heavy Silken Thread", ["2320"] = "Coarse Thread",
    ["3030"] = "Razor Arrow", ["250069"] = "Flank au Poivre" }

-- more: files of the dialog; a character is logged in
local function Load(more)
    local files = {}
    for _, list in ipairs({ FILES, more or {} }) do for _, f in ipairs(list) do files[#files + 1] = f end end
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files, more and UI.Install or nil)
    env.UnitGUID = function() return "Player-1-Ada" end
    FM.InitializeSavedData()
    env.FireEvent("PLAYER_LOGIN")
    for key, name in pairs(NAMES) do FM.R().names[key] = name end
    FM.VendorSold = function(key) if NAMES[key] and NAMES[key]:find("Thread", 1, true) then return "unlimited", 100 end end
    FM.VendorUnit = function(key) if key == "14341" then return 4500 end end
    FM.UsualPrice = function(key) if key == "2321" then return 250 end end
    return FM, env
end

local function Keys(FM, id)
    local out = {}
    for i, row in ipairs(FM.ItemListSort(FM.ItemListRows(id), "name")) do out[i] = row.key end
    return table.concat(out, " ")
end

H.test("item lists: an item once, removed, cleared; the two lists and Ignored apart", function()
    local FM = Load()
    H.same({ FM.ItemListCount("vendor"), FM.ItemListCount("sell") }, { 0, 0 }, "both start empty")
    H.same({ FM.ItemListAdd("vendor", "14341"), FM.ItemListAdd("vendor", "14341"), FM.ItemListAdd("vendor", "2321") }, { true, false, true }, "once")
    H.eq(Keys(FM, "vendor"), "2321 14341", "by name")
    H.same({ FM.ItemListHas("sell", "14341"), FM.SellRemoved("14341"), FM.GetSettings().excluded and FM.GetSettings().excluded["14341"] },
        { false, false, nil }, "on no other list")
    FM.ItemListRemove("vendor", "2321")
    H.eq(Keys(FM, "vendor"), "14341", "removed")
    FM.ItemListClear("vendor")
    H.eq(FM.ItemListCount("vendor"), 0, "cleared")
    H.eq(next(FM.DEFAULTS.snipeVendorList) == nil and next(FM.DEFAULTS.sellRemoved) == nil, true, "the defaults stay empty")
end)

H.test("item lists: a character with its own settings leaves the shared lists alone", function()
    local FM = Load()
    FM.ItemListAdd("vendor", "14341")
    FM.ItemListAdd("sell", "3030")
    H.eq(FM.SetSettingsScope("char"), true, "This character")
    H.same({ Keys(FM, "vendor"), Keys(FM, "sell") }, { "14341", "3030" }, "it starts with the shared ones")
    FM.ItemListAdd("vendor", "2321")
    FM.ItemListRemove("sell", "3030")
    H.eq(FM.SetSettingsScope("all"), true, "All characters")
    H.same({ Keys(FM, "vendor"), Keys(FM, "sell") }, { "14341", "3030" }, "the shared ones as they were")
    FM.SetSettingsScope("char")
    H.same({ Keys(FM, "vendor"), Keys(FM, "sell") }, { "2321 14341", "" }, "the character's own")
end)

H.test("item lists: the search, at most 10, the start of a name first, for vendors only what they sell", function()
    local FM = Load()
    local function Found(id, text)
        local out = {}
        for i, item in ipairs(FM.ItemListFind(id, text)) do out[i] = item.name end
        return table.concat(out, ", ")
    end
    H.eq(Found("vendor", "thread"), "Fine Thread, Rune Thread, Coarse Thread, Heavy Silken Thread", "the shorter ones first")
    H.eq(Found("vendor", "ra"), "", "no vendor sells the arrow")
    H.eq(Found("sell", " RAZOR "), "Razor Arrow", "Selling takes any item, held or not")
    H.eq(Found("sell", "r"), "", "two letters at least")
    for i = 1, 15 do FM.R().names[tostring(9000 + i)] = "Arrow " .. i end
    H.eq(#FM.ItemListFind("sell", "arrow"), 10, "10 at most")
    H.eq(FM.ItemListFind("sell", "arrow")[1].name, "Arrow 1", "a name that starts with it before Razor Arrow")
    H.same({ FM.ItemListRefuses("vendor", "3030"), FM.ItemListRefuses("sell", "3030") },
        { "No vendor is known to sell Razor Arrow.", nil }, "the same for one dragged in")
end)

H.test("item lists: export and import give the same list; a broken line is counted, a Buying list reads too", function()
    local FM, env = Load()
    FM.ItemListImport("vendor", { "14341", "2321" })
    local text = FM.ItemListExport("vendor")
    H.eq(text, "2321, Fine Thread\n14341, Rune Thread", "a line per item, by name")
    FM.ItemListClear("vendor")
    local keys, skipped = FM.ItemListRead(text)
    H.same({ keys, skipped }, { { "2321", "14341" }, 0 }, "read again")
    H.eq(FM.ItemListImport("vendor", keys), 2, "two new ones")
    H.eq(FM.ItemListExport("vendor"), text, "the same list")
    keys, skipped = FM.ItemListRead("14341\r\n\r\nRune Thread\n-5, x\n0\n99999999999, y\n 2321 ; Fine\n14341, again\n,")
    H.same({ keys, skipped }, { { "14341", "2321" }, 5 }, "only IDs, each once; the others counted")
    H.same({ FM.ItemListRead(nil) }, { {}, 0 }, "nothing at all")
    env.C_Item = { DoesItemExistByID = function(id) return id ~= 77 end }
    H.same({ FM.ItemListRead("77, gone\n78, there") }, { { "78" }, 1 }, "an item the game does not have")
    keys, skipped = FM.ItemListRead("2589, 20, 50c, Linen Cloth\n2488/1234, , , Gladius of the Bear\n2489/s61, 1, , Axe")
    H.same({ keys, skipped }, { { "2589", "2488", "2489" }, 0 }, "the Buying tab's lines: its number, price and variant say nothing")
    FM.ItemListImport("sell", { "3030" })
    H.eq(FM.ItemListImport("sell", { "3030", "2321" }), 1, "Add: one is new")
    H.eq(FM.ItemListImport("sell", { "14341", "2321" }, true), 1, "Replace: one is new")
    H.eq(Keys(FM, "sell"), "2321 14341", "and the others are gone")
end)

H.test("item lists: sorted by each column, one without a price last either way", function()
    local FM = Load()
    FM.ItemListImport("vendor", { "14341", "2321", "8343" })
    FM.VendorUnit = function(key) return ({ ["14341"] = 4500, ["2321"] = 100 })[key] end
    local function Order(by, down)
        local out = {}
        for i, row in ipairs(FM.ItemListSort(FM.ItemListRows("vendor"), by, down)) do out[i] = row.key end
        return table.concat(out, " ")
    end
    H.same({ Order("vendor"), Order("vendor", true), Order("name", true) }, { "2321 14341 8343", "14341 2321 8343", "14341 8343 2321" }, "the orders")
end)

H.test("item list dialog: a suggestion, Add to list, one listed twice, Clear list asks, Import adds or replaces", function()
    local FM, env = Load({ "ui/Filters.lua", "ui/ItemListDialog.lua" })
    env.CreateDataProvider = nil -- (the rows themselves are the in-game test's)
    local w = FM.ItemListOpen("vendor")
    H.same({ w:IsShown(), w.add:IsEnabled(), w.clear:IsEnabled(), w.export:IsEnabled(), w.import:IsEnabled() }, { true, false, false, false, true },
        "empty: nothing to add, clear or export")
    UI.Type(w.search, "rune")
    H.same({ w.hints:IsShown(), w.add:IsEnabled() }, { true, false }, "suggestions, none chosen")
    UI.Fire(w.search, "OnArrowPressed", "DOWN")
    UI.Fire(w.search, "OnEnterPressed")
    UI.Fire(w.search, "OnTextChanged", false) -- (the client tells of the name written into the box a frame later)
    H.same({ w.search:GetText(), w.hints:IsShown(), w.add:IsEnabled() }, { "Rune Thread", false, true }, "chosen")
    UI.Fire(w.add, "OnClick")
    H.same({ Keys(FM, "vendor"), w.search:GetText(), w.add:IsEnabled(), w.clear:IsEnabled() }, { "14341", "", false, true }, "on the list")
    UI.Type(w.search, "rune")
    UI.Fire(w.search, "OnEnterPressed")
    UI.Fire(w.search, "OnEnterPressed")
    H.same({ Keys(FM, "vendor"), (w.note:GetText()) }, { "14341", "Rune Thread is on the list already." }, "a second time says so")
    -- chosen, then the box's clear button, or another letter: nothing to add
    UI.Type(w.search, "rune")
    UI.Fire(w.search, "OnEnterPressed")
    w.search:SetText("")
    UI.Fire(w.search, "OnTextChanged", false)
    H.eq(w.add:IsEnabled(), false, "cleared")
    UI.Type(w.search, "rune")
    UI.Fire(w.search, "OnEnterPressed")
    UI.Type(w.search, "Rune Threa")
    H.same({ w.add:IsEnabled(), w.hints:IsShown() }, { false, true }, "typed on")
    -- dragged in
    env.GetCursorInfo, env.ClearCursor = function() return "item", 3030 end, function() end
    UI.Fire(w.search, "OnReceiveDrag")
    H.eq(w.add:IsEnabled(), false, "what no vendor sells is refused")
    H.eq(w.note:GetText():find("No vendor is known to sell Razor Arrow.", 1, true) ~= nil, true, w.note:GetText())
    -- Import
    UI.Fire(w.import, "OnClick")
    local t = env.ForeverMarketItemListText
    H.same({ t:IsShown(), t.addAll:IsEnabled() }, { true, false }, "nothing pasted yet")
    UI.Type(t.text.EditBox, "2321, Fine Thread\nnonsense")
    H.eq(t.note:GetText():find("1 item found", 1, true) ~= nil and t.note:GetText():find("1 line could not be read", 1, true) ~= nil, true, t.note:GetText())
    UI.Fire(t.addAll, "OnClick")
    H.same({ Keys(FM, "vendor"), t:IsShown() }, { "2321 14341", false }, "added")
    UI.Fire(w.import, "OnClick")
    UI.Type(t.text.EditBox, "8343")
    UI.Fire(t.replace, "OnClick")
    H.eq(Keys(FM, "vendor"), "8343", "replaced")
    UI.Fire(w.export, "OnClick")
    H.eq(t.text.EditBox:GetText(), "8343, Heavy Silken Thread", "the export")
    -- Clear list
    UI.Fire(w.clear, "OnClick")
    H.same({ Keys(FM, "vendor"), w.note:GetText(), w.yes:IsShown() }, { "8343", "Remove all 1 item from the list?", true }, "it asks")
    UI.Fire(w.no, "OnClick")
    H.same({ Keys(FM, "vendor"), w.yes:IsShown() }, { "8343", false }, "Cancel")
    UI.Fire(w.clear, "OnClick")
    UI.Fire(w.yes, "OnClick")
    H.eq(Keys(FM, "vendor"), "", "Remove all")
    -- the other list in the same window, then closed by the same button
    FM.ItemListOpen("sell")
    H.eq(w.title:GetText():find("Removed from Selling", 1, true) ~= nil, true, w.title:GetText())
    FM.ItemListOpen("sell")
    H.eq(w:IsShown(), false, "a second click closes it")
end)
