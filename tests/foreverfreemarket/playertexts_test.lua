-- ForeverFreeMarket: no text a player can see names a ticket of the private board (FRV-427). Rules:
--   * no string literal of ForeverFreeMarket's Lua files holds a ticket key ("FRV-123"); comments may, they are for agents
--   * the strings are found by a small lexer of Lua 5.1: "...", '...', [[...]] and [==[...]==] are strings; --, --[[...]]
--     and --[==[...]==] are comments, also when they hold quotes

local H = require("harness")

local ADDON = "addons/ForeverFreeMarket"

-- The string literals of a Lua source with their lines: { { text, line }, ... }
local function Strings(source)
    local found = {}
    local i, line, n = 1, 1, #source
    -- the end of a long bracket that opens at i ("[", "=" * level, "["), nil when none opens there
    local function LongBracket(at)
        local eqs = source:match("^%[(=*)%[", at)
        if not eqs then return nil end
        local close = "]" .. eqs .. "]"
        local stop = source:find(close, at, true)
        return stop and (stop + #close - 1) or n, #eqs + 2
    end
    while i <= n do
        local c = source:sub(i, i)
        if c == "\n" then
            line = line + 1
            i = i + 1
        elseif source:sub(i, i + 1) == "--" then
            local stop = LongBracket(i + 2)
            if stop then
                -- a block comment: skipped, its lines counted
                local _, count = source:sub(i, stop):gsub("\n", "")
                line = line + count
                i = stop + 1
            else
                local eol = source:find("\n", i, true) or (n + 1)
                i = eol
            end
        elseif c == "[" and LongBracket(i) then
            local stop, open = LongBracket(i)
            local text = source:sub(i + open, stop - open)
            found[#found + 1] = { text, line }
            local _, count = source:sub(i, stop):gsub("\n", "")
            line = line + count
            i = stop + 1
        elseif c == '"' or c == "'" then
            local j, text = i + 1, {}
            while j <= n do
                local d = source:sub(j, j)
                if d == "\\" then
                    text[#text + 1] = source:sub(j, j + 1)
                    j = j + 2
                elseif d == c or d == "\n" then
                    break
                else
                    text[#text + 1] = d
                    j = j + 1
                end
            end
            found[#found + 1] = { table.concat(text), line }
            i = j + 1
        else
            i = i + 1
        end
    end
    return found
end

-- Every Lua file of the AddOn, sorted (tools/ holds scripts the game never loads, FRV-930)
local function LuaFiles()
    local files = {}
    local listing = assert(io.popen("cd " .. ADDON .. " && find . -name '*.lua' -not -path './tools/*' | sort"))
    for path in listing:lines() do files[#files + 1] = path:gsub("^%./", "") end
    listing:close()
    return files
end

H.test("player texts: the lexer tells strings from comments", function()
    local source = table.concat({
        'local a = "Farm log repaired (FRV-295): %d"',
        "-- a comment naming FRV-1 \"in quotes\"",
        "--[[ a block comment, FRV-2,",
        "   'still in it' ]]",
        "local b = 'single FRV-3' .. [[long FRV-4]] .. [==[deep ]] FRV-5]==]",
        'local c = "escaped \\" FRV-6" -- after a string, FRV-7',
    }, "\n")
    local keys = {}
    for _, s in ipairs(Strings(source)) do
        for key in s[1]:gmatch("FRV%-%d+") do keys[#keys + 1] = key .. "@" .. s[2] end
    end
    H.same(keys, { "FRV-295@1", "FRV-3@5", "FRV-4@5", "FRV-5@5", "FRV-6@6" }, "the strings' keys, none of the comments'")
end)

H.test("player texts: no string of ForeverFreeMarket names a ticket key", function()
    local files = LuaFiles()
    H.eq(#files > 50, true, "the AddOn's files are found (" .. #files .. ")")
    local offenders = {}
    for _, file in ipairs(files) do
        local handle = assert(io.open(ADDON .. "/" .. file, "rb"))
        local source = handle:read("*a")
        handle:close()
        for _, s in ipairs(Strings(source)) do
            local key = s[1]:match("FRV%-%d+")
            if key then offenders[#offenders + 1] = file .. ":" .. s[2] .. " " .. key end
        end
    end
    H.same(offenders, {}, "strings with a ticket key (a player reads them; keep the key in a comment)")
end)
