local _, FM = ...

-- What the settings page's search finds (FRV-1354), without frames: the index of the page's controls, which the builders of
-- the rows fill while the page is built, the choices that stand only in the marketplace's windows, and the search over both
-- (what the files of ui/settings/ share: its first one, Texts.lua)

local type = type
local ipairs = ipairs
local math_min = math.min
local math_floor = math.floor
local table_concat = table.concat

local SP = FM.SettingsParts

local index = {}       -- the page's entries in its order
local market           -- the marketplace's, made at the first search
local prepared = false -- the texts of both as the search reads them, until SP.IndexForget

-- A control of the page, noted by the builder that makes it. g: its group (Widgets.lua Group; g.sub: the part of the group
-- the row belongs to). e: label, controls (its frames, the first one tells whether it is greyed), and as far as it has
-- them: also (more words of its row), title, tip and note (its tooltip: a text or a function), choices (a dropdown's texts: a list or a
-- function), y and high (its row in the box: the group's next row when nil), x (where it begins in a row that holds more)
function SP.Index(g, e)
    e.tab, e.box, e.y, e.high = g.tab, g.box, e.y or g.y, e.high or SP.CHECK_ROW
    e.top = g.top + e.y -- from the top of the tab's content
    e.label = e.label:gsub(":$", "")
    local last = index[#index]
    if last and last.box == e.box and last.y == e.y and e.x and not last.wide then
        last.wide = e.x - (last.x or 5) - 4 -- (the row's next one begins there)
    end
    e.path = g.tab.name .. " > " .. g.title .. (g.sub and " > " .. g.sub or "")
    index[#index + 1] = e
    return e
end

function FM.SettingsIndex() return index end -- for the tests

---------------------------------------------------------------- the marketplace's choices

-- The tabs in the order their choices are listed
local MARKET_TABS = { "picks", "latest", "flips", "learn", "levelup", "farm", "upgrades", "database", "perf", "buy" }

local function TabName(id)
    local tab = FM.TableUI and FM.TableUI.TAB_BY_ID and FM.TableUI.TAB_BY_ID[id]
    return tab and tab.label or id
end

local function ChoiceTexts(choices)
    return choices and function()
        local texts = {}
        for i, choice in ipairs(choices()) do texts[i] = choice.text end
        return texts
    end
end

-- A filter's whole tooltip, its second part with it
local function FullTip(opt)
    if not opt.tip2 then return opt.tip end
    return function() return (type(opt.tip) == "function" and opt.tip() or opt.tip) .. "\n" .. opt.tip2 end
end

-- Every choice of the tabs' rows (FM.ROW_CHOICES, noted beside their tooltips) and of their filters (ui/Filters.lua, in the
-- row or in the Filters window), each with its tooltip's own text; not one that is a setting of this page too (Level up's vendor only)
local function MarketEntries()
    local list = {}
    for _, tabId in ipairs(MARKET_TABS) do
        for _, c in ipairs(FM.ROW_CHOICES) do
            if c.tabs[1] == tabId then
                local names = {}
                for i, id in ipairs(c.tabs) do names[i] = TabName(id) end
                list[#list + 1] = { market = tabId, label = c.label, tip = c.tip, choices = c.choices,
                    path = table_concat(names, ", ") .. ": " .. (c.place or "the tab's row") }
            end
        end
        for _, key in ipairs(FM.FILTER_ROW and FM.FILTER_ROW[tabId] or {}) do
            local opt = FM.FILTER_OPTIONS[key]
            list[#list + 1] = { market = tabId, label = opt.label, tip = FM.FilterRowTip(tabId, opt),
                choices = ChoiceTexts(opt.choices), path = TabName(tabId) .. ": the tab's row" }
        end
        for _, opt in ipairs(FM.FILTER_ORDER or {}) do
            if not opt.note and not SP.pageKeys[opt.setting or ""] and FM.FilterRowPresent(tabId, opt.key) then
                local over = FM.FILTER_OPTIONS[opt.parent or opt.under]
                list[#list + 1] = { market = tabId, filters = true, label = opt.title or opt.label, tip = FullTip(opt),
                    also = opt.title and opt.label, choices = ChoiceTexts(opt.choices),
                    path = TabName(tabId) .. ": Filters" .. (over and type(over.label) == "string" and " > " .. over.label or "") }
            end
        end
    end
    return list
end

function FM.SettingsMarketIndex() -- for the tests
    market = market or MarketEntries()
    return market
end

---------------------------------------------------------------- the texts

-- A text as it reads: no colors, no icons
local function Plain(text)
    if type(text) == "function" then text = text() end
    if type(text) ~= "string" then return "" end
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

local LABEL, PATH, CHOICES, TIP = 1, 2, 3, 4 -- where a word is found, the best first

-- An entry's four texts in small letters. They are as the page shows them now: a tooltip can say what is installed
local function Prepare(e)
    local choices = e.choices
    if type(choices) == "function" then choices = choices() end
    e.shown = { Plain(e.label), e.path, choices and Plain(table_concat(choices, "\n")) or "", Plain(e.tip) }
    e.find = {}
    for i, text in ipairs(e.shown) do e.find[i] = text:lower() end
    if e.also then e.find[LABEL] = e.find[LABEL] .. "\n" .. Plain(e.also):lower() end
end

-- The texts are read anew at the next search (the page was left)
function SP.IndexForget()
    prepared = false
end

-- A sentence that ends at this point: not after "Min." and "Max."
local function Ends(text, at)
    local before = text:sub(at - 3, at)
    return before ~= "Min." and before ~= "Max." and before ~= "min." and before ~= "max."
end

local LONGEST = 105 -- letters a result's line holds

-- The sentence (or the line) of a text that holds the letters from `at` on; of a long one the part around them
local function SentenceAt(text, at)
    local first, last = 1, #text
    for i = at - 1, 1, -1 do
        local c = text:sub(i, i)
        if c == "\n" or c == " " and i > 1 and text:sub(i - 1, i - 1) == "." and Ends(text, i - 1) then
            first = i + 1
            break
        end
    end
    for i = at, #text do
        local c = text:sub(i, i)
        if c == "\n" then
            last = i - 1
            break
        elseif c == "." and text:sub(i + 1, i + 1) == " " and Ends(text, i) then
            last = i
            break
        end
    end
    if last - first <= LONGEST or at - first <= LONGEST / 2 then return text:sub(first, last) end
    local from = text:find(" ", math_min(at, at - math_floor(LONGEST / 2)), true) -- (before the word, so at a word's start)
    return "... " .. text:sub(from and from < at and from + 1 or at, last)
end

---------------------------------------------------------------- the search

-- What is typed, as words in small letters
function SP.SearchWords(text)
    local words = {}
    for word in (text or ""):lower():gmatch("%S+") do words[#words + 1] = word end
    return words
end

-- How well an entry answers: the worst place among its words' best ones, nil when one is not there. Second: the line that
-- says why, where a word stands only in a choice or in the tooltip
local function Judge(e, words)
    local worst, line = 0, nil
    for _, word in ipairs(words) do
        local place, at
        for i = LABEL, TIP do
            at = e.find[i]:find(word, 1, true)
            if at then
                place = i
                break
            end
        end
        if not place then return nil end
        if place >= CHOICES and place > worst then
            line = (place == CHOICES and "Choice: " or "") .. SentenceAt(e.shown[place], at)
        end
        if place > worst then worst = place end
    end
    return worst, line
end

local function Collect(list, words)
    local found, places = {}, { {}, {}, {}, {} }
    for _, e in ipairs(list) do
        local place, line = Judge(e, words)
        if place then
            local at = places[place]
            at[#at + 1] = { entry = e, line = line }
        end
    end
    for _, at in ipairs(places) do
        for _, result in ipairs(at) do found[#found + 1] = result end
    end
    return found
end

-- The page's settings that hold every word, then the marketplace's choices: two lists of { entry, line }, each with the
-- labels first, then groups and tabs, a dropdown's choices and the tooltips
function SP.Search(words)
    FM.SettingsMarketIndex()
    if not prepared then
        for _, list in ipairs({ index, market }) do
            for _, e in ipairs(list) do Prepare(e) end
        end
        prepared = true
    end
    return Collect(index, words), Collect(market, words)
end

-- A text with every part that is one of the words in yellow
function SP.Highlight(text, words)
    local low, marked = text:lower(), {}
    for _, word in ipairs(words) do
        local from, to = low:find(word, 1, true)
        while from do
            for i = from, to do marked[i] = true end
            from, to = low:find(word, to + 1, true)
        end
    end
    local out, start = {}, 1
    while start <= #text do
        local stop = start
        while stop < #text and marked[stop + 1] == marked[start] do stop = stop + 1 end
        local part = text:sub(start, stop)
        out[#out + 1] = marked[start] and FM.COLOR.YELLOW .. part .. "|r" or part
        start = stop + 1
    end
    return table_concat(out)
end
