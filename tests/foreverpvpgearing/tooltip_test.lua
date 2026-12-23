local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's "Sold by" block on a PvP item's tooltip (FRV-775): its lines (ns.SoldByLines, Advice.lua), short
-- for every item, then Tooltip.lua on a client that builds item tooltips as TooltipDataHandler.lua does (the pre-calls,
-- the lines, the post-calls), with and without a ForeverArtisan that adds its own "Sold by" as its Finder.lua does; and
-- the item's place in the plan below it (FRV-687).

local ARATHI = 20559
local HANDS, HANDS_EPIC, TRINKET, BOW, HANDS_SEAL = 272715, 272772, 274445, 272841, 275239
local DIRGEHAMMER, PALANSEER = 12777, 12792
local LINEN = 2589
-- A line of the block no longer than this many characters: an item's own "Equip:" and set lines are longer
local LONGEST = 45

local function Plain(line)
    return (line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function PlainLines(lines)
    local plain = {}
    for i, line in ipairs(lines or {}) do plain[i] = Plain(line) end
    return plain
end

-- The client's item tooltips: env.Build(tooltip, id) gives the lines it ends with. artisan: ForeverArtisan is there and
-- has met every vendor; late: its call is registered after this AddOn's
local function Client(artisan, late)
    return function(env)
        local pre, post = {}, {}
        env.Enum = { TooltipDataType = { Item = 0 } }
        env.TooltipDataProcessor = {
            AddTooltipPreCall = function(_, call) pre[#pre + 1] = call end,
            AddTooltipPostCall = function(_, call) post[#post + 1] = call end
        }
        local function Tooltip()
            local tooltip = env.CreateFrame()
            function tooltip:AddLine(text, _, _, _, wrap)
                self.lines[#self.lines + 1] = text
                self.wraps = self.wraps and (wrap == true)
            end
            function tooltip:AddDoubleLine(left, right) self.lines[#self.lines + 1] = left .. " " .. right end
            return tooltip
        end
        env.GameTooltip, env.ItemRefTooltip, env.ShoppingTooltip1 = Tooltip(), Tooltip(), Tooltip()
        function env.Build(tooltip, id, during)
            local data = { type = 0, id = id }
            tooltip.lines, tooltip.wraps = {}, true
            for _, call in ipairs(pre) do
                if call(tooltip, data) then return {} end
            end
            if during then during() end
            for _, call in ipairs(post) do call(tooltip, data) end
            return PlainLines(tooltip.lines)
        end
        if not artisan then return end
        env.ForeverArtisan = { tips = {}, asked = {} }
        function env.ForeverArtisan.TipOn(kind)
            env.ForeverArtisan.asked[#env.ForeverArtisan.asked + 1] = kind
            return env.ForeverArtisan.tips[kind] ~= false
        end
        local function SoldBy(tooltip)
            if env.ForeverArtisan.TipOn("sold") and tooltip ~= env.ShoppingTooltip1 then
                tooltip:AddDoubleLine("Sold by", "FA")
            end
        end
        function env.RegisterArtisan() post[#post + 1] = SoldBy end
        if not late then env.RegisterArtisan() end
    end
end

local BLOCK = { "Sold by: Captain Dirgehammer", "Champion's Hall, Stormwind", "10 WSG Marks + 7,500 Honor (not confirmed)" }

H.test("the block's lines: vendor, place and price, not confirmed until that vendor showed it", function()
    local ns = P.Load()
    H.same(PlainLines(ns.SoldByLines(HANDS, "Alliance", {})), BLOCK, "the shipped price")
    local seen = { [HANDS] = { honor = 7500, marks = { [20558] = 10 }, vendor = DIRGEHAMMER } }
    H.eq(ns.SoldByLines(HANDS, "Alliance", seen)[3], "10 WSG Marks + 7,500 Honor", "seen at the vendor")
    seen[HANDS] = { honor = 100, marks = { [ARATHI] = 1 }, gold = 12345, vendor = DIRGEHAMMER }
    H.eq(ns.SoldByLines(HANDS, "Alliance", seen)[3], "1 AB Mark + 100 Honor + 1g 23s 45c", "another price there")
    H.eq(PlainLines(ns.SoldByLines(TRINKET, "Alliance", nil))[3], "5,250 Honor + 1g 50s (not confirmed)", "with gold")
    H.eq(PlainLines(ns.SoldByLines(BOW, "Alliance", {}))[3], "10 DI Marks + 12,000 Honor (not confirmed)", "a weapon")
    H.eq(ns.SoldByLines(BOW, "Alliance", {})[1], "Sold by: Captain O'Neal", "its vendor")
end)

H.test("a seal has the vendor of the player's faction, a reward that of its own", function()
    local ns = P.Load()
    H.same(PlainLines(ns.SoldByLines(HANDS_SEAL, "Alliance", {})),
        { BLOCK[1], BLOCK[2], "2,250 Honor (not confirmed)" }, "Alliance")
    -- the Horde's vendors are from the web: a price seen at the Alliance's does not confirm them
    local seen = { [HANDS_SEAL] = { honor = 2250, vendor = DIRGEHAMMER } }
    H.same(PlainLines(ns.SoldByLines(HANDS_SEAL, "Horde", seen)),
        { "Sold by: Lady Palanseer", "Hall of Legends, Orgrimmar", "2,250 Honor (not confirmed)" }, "Horde")
    seen[HANDS_SEAL].vendor = PALANSEER
    H.eq(ns.SoldByLines(HANDS_SEAL, "Horde", seen)[3], "2,250 Honor", "seen at her")
    H.eq(ns.SoldByLines(HANDS_SEAL, nil, {}), nil, "the faction not known")
    H.same(PlainLines(ns.SoldByLines(HANDS, "Horde", {})), BLOCK, "an Alliance reward seen by the Horde")
    -- no vendor sells these
    H.eq(ns.SoldByLines(HANDS_EPIC, "Alliance", {}), nil, "an epic armor piece")
    H.eq(ns.SoldByLines(LINEN, "Alliance", {}), nil, "a normal item")
end)

H.test("every PvP item sold for Honor or marks has three short lines", function()
    local ns = P.Load()
    local function Check(id, faction)
        local lines = PlainLines(ns.SoldByLines(id, faction, {}))
        H.eq(#lines, 3, "lines of " .. id)
        for _, line in ipairs(lines) do
            if #line > LONGEST then error(string.format("%d: %q has %d characters", id, line, #line)) end
        end
    end
    for id in pairs(ns.ITEMS) do
        if ns.KindOf(id) then Check(id, "Alliance") end
    end
    for _, seal in pairs(ns.SEALS) do
        Check(seal.item, "Alliance")
        Check(seal.item, "Horde")
    end
end)

H.test("on a tooltip the block takes the place of ForeverArtisan's line, for PvP items only", function()
    for _, late in ipairs({ false, true }) do
        local _, env = P.Load(nil, nil, Client(true, late))
        if late then env.RegisterArtisan() end
        local order = late and ", ForeverArtisan last" or ""
        H.same(env.Build(env.GameTooltip, HANDS), BLOCK, "a PvP item" .. order)
        H.eq(env.GameTooltip.wraps, true, "every line wraps")
        H.same(env.Build(env.ItemRefTooltip, HANDS), BLOCK, "its link in the chat" .. order)
        H.same(env.Build(env.GameTooltip, LINEN), { "Sold by FA" }, "a normal item" .. order)
        H.same(env.Build(env.GameTooltip, HANDS_EPIC), { "Sold by FA" }, "an epic armor piece" .. order)
        H.same(env.Build(env.GameTooltip, P.SECRET), { "Sold by FA" }, "a hidden item" .. order)
    end
end)

H.test("the worn item's tooltip, built in between, changes nothing", function()
    local _, env = P.Load(nil, nil, Client(true))
    H.same(env.Build(env.GameTooltip, HANDS, function()
        H.same(env.Build(env.ShoppingTooltip1, LINEN), {}, "the worn item")
    end), BLOCK, "a PvP item beside a normal one")
    H.same(env.Build(env.GameTooltip, LINEN, function()
        H.same(env.Build(env.ShoppingTooltip1, HANDS), {}, "the worn item")
    end), { "Sold by FA" }, "a normal item beside a PvP one")
end)

H.test("outside such a tooltip ForeverArtisan gets its own answer", function()
    local _, env = P.Load(nil, nil, Client(true))
    local artisan = env.ForeverArtisan
    env.Build(env.GameTooltip, HANDS)
    H.eq(artisan.TipOn("price"), true, "another kind of line")
    env.Advance(1)
    H.eq(artisan.TipOn("sold"), true, "its settings page")
    -- its own switch off: the same as before, and the block still shows
    artisan.tips.sold = false
    H.eq(artisan.TipOn("sold"), false, "switched off")
    H.same(env.Build(env.GameTooltip, LINEN), {}, "a normal item")
    H.same(env.Build(env.GameTooltip, HANDS), BLOCK, "a PvP item")
end)

H.test("without ForeverArtisan, or with one that has no TipOn, the block shows", function()
    local _, env = P.Load(nil, nil, Client(false))
    H.same(env.Build(env.GameTooltip, HANDS), BLOCK, "not installed")
    H.same(env.Build(env.GameTooltip, LINEN), {}, "a normal item")
    _, env = P.Load(nil, nil, function(client)
        Client(false)(client)
        client.ForeverArtisan = {}
    end)
    H.same(env.Build(env.GameTooltip, HANDS), BLOCK, "an older ForeverArtisan")
end)

H.test("the setting off, or the AddOn: no block, and ForeverArtisan's line stays", function()
    local _, env = P.Load(nil, nil, Client(true))
    local box = env.ForeverPvPGearingSettingssoldByTooltip
    box.checked = false
    box.scripts.OnClick(box)
    H.eq(env.ForeverPvPGearingSettings.soldByTooltip, false, "unticked")
    H.same(env.Build(env.GameTooltip, HANDS), { "Sold by FA" }, "the setting off")
    P.Confirm(env, "Defaults")
    H.eq(box.checked, true, "Defaults")
    H.same(env.Build(env.GameTooltip, HANDS), BLOCK, "on again")
    env.SlashCmdList["FPG"]("off")
    H.same(env.Build(env.GameTooltip, HANDS), { "Sold by FA" }, "the AddOn off")
end)

H.test("the item's place in the plan stands below the block, for items of the plan only", function()
    local me = "6842-Elfiehu Ntress"
    local ns, env = P.Load(nil, { characters = { [me] = { pin = HANDS } } }, function(client)
        Client(true)(client)
        client.C_CurrencyInfo = { GetCurrencyInfo = function(id)
            return id == 1792 and { quantity = 5300, maxQuantity = 25000 } or nil
        end }
        client.C_Item = {
            GetItemInfo = function(id) return "Item " .. id, "|Hitem:" .. id .. "::::|h[Item]|h", 3 end,
            GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 5 } end
        }
    end)
    H.same(env.Build(env.GameTooltip, HANDS), BLOCK, "no plan yet")
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(12)
    local line = "PvP Gearing: your aim, 2,200 Honor and 10 Warsong Gulch marks to go"
    H.same(env.Build(env.GameTooltip, HANDS), { BLOCK[1], BLOCK[2], BLOCK[3], line }, "the aim")
    H.eq(env.GameTooltip.wraps, true, "it wraps")
    H.same(env.Build(env.ItemRefTooltip, HANDS), { BLOCK[1], BLOCK[2], BLOCK[3], line }, "its link in the chat")
    H.same(env.Build(env.ShoppingTooltip1, HANDS), {}, "the worn item's tooltip")
    H.same(env.Build(env.GameTooltip, LINEN), { "Sold by FA" }, "a normal item")
    H.same(env.Build(env.GameTooltip, P.SECRET), { "Sold by FA" }, "a hidden item")
    -- each switch turns off its own lines
    ns.SetOption("soldByTooltip", false)
    H.same(env.Build(env.GameTooltip, HANDS), { "Sold by FA", line }, "without the block")
    ns.SetOption("soldByTooltip", true)
    env.SlashCmdList["FPG"]("tooltip")
    H.same(env.Build(env.GameTooltip, HANDS), BLOCK, "without the line")
    env.SlashCmdList["FPG"]("tooltip")
    env.SlashCmdList["FPG"]("off")
    H.same(env.Build(env.GameTooltip, HANDS), { "Sold by FA" }, "the AddOn off")
end)

H.test("the plan's line on a seal that lies in the bank follows \"Count the bank\"", function()
    -- the blue gauntlets are in the bags, the seal that makes them epic is in the bank
    local me = { pin = HANDS_EPIC, bank = { [HANDS_SEAL] = 1 } }
    local ns, env = P.Load(nil, { characters = { ["6842-Elfiehu Ntress"] = me } }, function(client)
        Client()(client)
        client.C_Container = {
            GetContainerNumSlots = function(bag) return bag == 0 and 16 or 0 end,
            GetContainerItemID = function(bag, slot) return bag == 0 and slot == 1 and HANDS or nil end,
            GetContainerItemInfo = function() return { stackCount = 1 } end
        }
        client.C_Item = {
            GetItemInfo = function(id) return "Item " .. id, "|Hitem:" .. id .. "::::|h[Item]|h", 3 end,
            GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 5 } end
        }
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(12)
    -- the plan's line on this item's tooltip, nil without one
    local function PlanLine(id)
        local lines = env.Build(env.GameTooltip, id)
        return (lines[#lines] or ""):match("^PvP Gearing: .*")
    end
    H.eq(PlanLine(HANDS_EPIC), "PvP Gearing: your aim, use the seal you have", "counted: the seal is there")
    H.eq(PlanLine(HANDS_SEAL), nil, "counted: no line on the seal")
    ns.SetOption("countBank", false)
    env.Advance(12)
    local line = "PvP Gearing: your aim, 2,250 Honor to go, needs Rank 10"
    H.eq(PlanLine(HANDS_EPIC), line, "not counted: the seal is still to buy")
    H.eq(PlanLine(HANDS_SEAL), line, "not counted: the seal's line")
end)
