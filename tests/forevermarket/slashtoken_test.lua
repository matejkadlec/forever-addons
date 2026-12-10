-- ForeverMarket core/SlashCommands.lua: /fm stays Forever Marketplace's when another AddOn claims it too (FRV-483).
-- Rules:
--   * the chat moves new SlashCmdList entries into hash_SlashCmdList in ChatFrameUtil.ImportAllListsToHash, in no fixed
--     order, so a token two AddOns claim goes to whichever was moved last; after every import /FM is ours again
--   * the other AddOn keeps its other tokens (FarmMap's /farmmap); /forevermarket stays ours
--   * without ChatFrameUtil (outside the client) the command still registers as before
local H = require("harness")

-- A stand-in of Blizzard's import (Blizzard_ChatFrameBase/Shared/ChatFrameUtil.lua, ImportListToHash): each entry's
-- SLASH_<name><i> tokens, upper case, into hash_SlashCmdList, the entries in the order given (the last wins a token)
local function Chat(env, order)
    env.hash_SlashCmdList = {}
    env.ChatFrameUtil = {
        ImportAllListsToHash = function()
            for _, name in ipairs(order) do
                local handler = env.SlashCmdList[name]
                local i = 1
                local tag = env["SLASH_" .. name .. i]
                while handler and tag do
                    env.hash_SlashCmdList[string.upper(tag)] = handler
                    i = i + 1
                    tag = env["SLASH_" .. name .. i]
                end
            end
        end,
    }
end

H.test("slash: /fm reaches Forever Marketplace although FarmMap claims it too (FRV-483)", function()
    local S, env = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua", "core/SlashCommands.lua" })
    Chat(env, { "FOREVERMARKET", "FARMMAP" }) -- FarmMap moved last: without the fix it would own /fm
    local farm = {}
    env.SLASH_FARMMAP1, env.SLASH_FARMMAP2 = "/fm", "/farmmap"
    env.SlashCmdList.FARMMAP = function(msg) farm[#farm + 1] = msg end
    S.RegisterSlashCommands()
    env.ChatFrameUtil.ImportAllListsToHash()
    local opened
    S.OpenTable = function(id) opened = id end
    env.hash_SlashCmdList["/FM"]("upgrades")
    H.eq(opened, "upgrades", "/fm reaches the marketplace")
    H.eq(#farm, 0, "and not FarmMap")
    env.hash_SlashCmdList["/FARMMAP"]("help")
    H.eq(farm[1], "help", "/farmmap still reaches FarmMap")
    H.eq(env.hash_SlashCmdList["/FOREVERMARKET"] == env.hash_SlashCmdList["/FM"], true, "/forevermarket is ours too")
    -- another AddOn that registers /fm again later loses it at the next import
    env.SlashCmdList.FARMMAP = function(msg) farm[#farm + 1] = "again " .. msg end
    env.ChatFrameUtil.ImportAllListsToHash()
    opened = nil
    env.hash_SlashCmdList["/FM"]("upgrades")
    H.eq(opened, "upgrades", "still ours after a later import")
    H.eq(#farm, 1, "FarmMap got nothing more")
end)

H.test("slash: without the chat's import /fm registers as before (FRV-483)", function()
    local S, env = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua", "core/SlashCommands.lua" })
    S.RegisterSlashCommands()
    H.eq(env.SLASH_FOREVERMARKET1, "/fm", "the token")
    H.eq(type(env.SlashCmdList.FOREVERMARKET), "function", "the handler")
end)
