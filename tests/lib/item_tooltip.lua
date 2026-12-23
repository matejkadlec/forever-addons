-- GameTooltip as the client fills and rebuilds an item's tooltip (FRV-961; read in Blizzard's GameTooltip.lua and
-- TooltipDataHandler.lua, and in Pawn.lua). On top of the stubs a test has:
--   ItemTip.Install(env, w)  puts it into env.GameTooltip; w.tip: what it shows now (owner, anchor, item, info, lines, shown),
--                            w.compared: how often the worn item was asked for, w.asked: how often an item was
--   w.unknown                true: the client raises an error for an item, "hides": it hides the tooltip and says false
--   env.GameTooltip:RefreshData()  the item's data arrived: the client's own line alone, in the same info table, as long as the
--                            tooltip has one; a tooltip without an item keeps its lines
--   w.pawn = true            before Install: Pawn, one line per call, by its hooks on SetHyperlink and SetItemKey only
-- The lines are plain text without colors. Call it before the AddOn's PLAYER_LOGIN

local ItemTip = {}

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

function ItemTip.Install(env, w)
    w.tip, w.compared, w.asked = { lines = {} }, 0, 0
    local function Add(text) w.tip.lines[#w.tip.lines + 1] = Plain(text) end
    local function Fill(self, item)
        w.asked = w.asked + 1
        if w.unknown == "hides" then
            self:Hide()
            return false
        end
        if w.unknown then error("no such item") end
        w.tip.item, w.tip.info, w.tip.lines, w.tip.shown = item, { item = item }, { "(item)" }, true
        return true
    end
    local tooltip = setmetatable({
        SetOwner = function(_, owner, anchor) w.tip = { owner = owner, anchor = anchor, lines = {} } end,
        SetHyperlink = function(self, link) return Fill(self, link) end,
        SetItemKey = function(self, id, level, suffix, required) return Fill(self, table.concat({ id, level, suffix, required }, "/")) end,
        AddLine = function(_, text) Add(text) end,
        AddDoubleLine = function(_, l, r) Add(Plain(l) .. ": " .. Plain(r)) end,
        Show = function() w.tip.shown = true end,
        Hide = function() w.tip = { lines = {} } end,
        IsOwned = function(_, frame) return w.tip.owner == frame end,
        IsShown = function() return w.tip.shown == true end,
        GetPrimaryTooltipInfo = function() return w.tip.info end,
        RefreshData = function() if w.tip.info then w.tip.lines = { "(the item's data)" } end end,
    }, { __index = function() return function() end end })
    env.GameTooltip = tooltip
    env.GameTooltip_ShowCompareItem = function() w.compared = w.compared + 1 end
    if w.pawn then
        env.PawnUpdateTooltip = function(name, method, item) env[name]:AddLine("Pawn: " .. method .. " " .. tostring(item)) end
        for _, method in ipairs({ "SetHyperlink", "SetItemKey" }) do
            env.hooksecurefunc(tooltip, method, function(_, ...) env.PawnUpdateTooltip("GameTooltip", method, ...) end)
        end
    end
end

-- How many of the lines hold a text
function ItemTip.Count(w, text)
    local n = 0
    for _, line in ipairs(w.tip.lines) do if line:find(text, 1, true) then n = n + 1 end end
    return n
end

return ItemTip
