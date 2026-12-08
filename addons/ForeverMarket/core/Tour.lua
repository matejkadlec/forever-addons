local _, FM = ...

-- The guided tour (FRV-159 to FRV-161; the design: docs/forevermarket-introduction.md, section 4): its chapters and
-- steps in one table, the rules that decide what shows now, where a bubble sits next to its widget, the anchor
-- registry and the saved state. Tables and functions only: no frame and no client call, so tests/ loads it with
-- core/Core.lua and core/Guide.lua alone (tests/forevermarket/tour_test.lua). The bubble and the driver that runs the
-- tour are ui/Tour.lua.
--
-- The texts name keys, clicks and tabs only through placeholders read from the help source (core/Guide.lua), so a
-- renamed tab or a moved key changes the tour with it. A step points at a widget by an anchor id that the UI file
-- creating the widget registers (FM.TourAnchor); the test fails while a step names an id nobody registers.

local ipairs = ipairs
local pairs = pairs
local type = type
local math_max = math.max
local math_min = math.min

FM.TOUR_VERSION = 1

---------------------------------------------------------------- chapters and steps

-- The chapters in their order: the bubble's top line names the current one and has one pip per chapter
FM.TOUR_CHAPTERS = {
    { id = "start", title = "Welcome" },
    { id = "ah", title = "Auction House" },
    { id = "table", title = "Marketplace" },
    { id = "picks", title = "Picks" },
    { id = "sniper", title = "Sniper" },
    { id = "finish", title = "Help" },
}

-- The steps in the tour's order. Fields:
--   id        unique and stable: it is saved (tour.step, tour.seen)
--   chapter   a chapter id
--   title, text   what the bubble says, with placeholders (FM.TourText)
--   variants  optional { when = "<predicate>", title, text, button }: the first whose predicate holds replaces those
--   needs     optional, all must hold for the step to show: "ah" (the Auction House open), "table" (the marketplace
--             shown), "tab:<id>" (that tab selected), "snipe" (the sniper window shown), "idle" (the marketplace is
--             not computing: its busy overlay is not up)
--   anchor    optional anchor id (FM.TourAnchor); none: a bubble at the top center without an arrow
--   sides, align  where the bubble may sit next to its anchor, in order of preference ("top", "bottom", "left",
--             "right"), and along that edge ("start", "center", "end"): FM.TourPlace
--   advance   "next" (a button ends the step) or a predicate of FM.TOUR_WHEN (the step ends by itself when it holds)
--   button    the primary button's label (default "Next"; "OK" on a step with ok; none on a step that ends by itself)
--   ok        true: an OK button hides the step while it keeps waiting for its advance predicate
--   missing   the needs met but the anchor not on screen: "skip" (the default) or "float" (shown without an arrow)
--   extra     optional second button { label, action }: action runs and the step stays up
--   status    optional function(w) returning a line under the text and its color { r, g, b }
FM.TOUR_STEPS = {
    { id = "welcome", chapter = "start", advance = "next", button = "Start the tour",
        title = "Welcome to Forever Marketplace",
        text = "Forever Marketplace records the Auction House and works out from it what to craft, buy and resell, and what your items are worth. A short tour shows you around: about three minutes, and you can close it at any time. Everything it says is also on the help page." },
    { id = "done", chapter = "finish", advance = "next", button = "Done",
        anchor = "table.help", sides = { "bottom", "left" }, align = "end", missing = "float",
        extra = { label = "Open help", action = function() if FM.HelpOpen then FM.HelpOpen() end end },
        title = "That's the tour",
        text = "The help page lists every tab, every click and key, and every command: the ? in the marketplace's title bar, or /fm help. The gear next to it opens the settings. /fm tour starts this tour again. Good luck at the Auction House!" },
}

-- The named predicates of advance and variants, each a function of the world state w (below)
FM.TOUR_WHEN = {
    ah = function(w) return w.ah == true end,
    snapshot = function(w) return w.snapshot == true end,
    noSnapshot = function(w) return w.snapshot ~= true end,
    table = function(w) return w.table == true end,
    snipe = function(w) return w.snipe == true end,
    noPicks = function(w) return (w.picks or 0) == 0 end,
}

-- The needs a step can have besides "tab:<id>"
FM.TOUR_NEEDS = { ah = true, table = true, snipe = true, idle = true }

-- The needs and advances that are a window the player opens: what the tour waits for, and what a Skip declines
local WINDOWS = { ah = true, table = true, snipe = true }

-- The world state w, built a few times a second by ui/Tour.lua (FM.TourWorld) and by hand in the tests:
--   ah, snapshot (a scan is saved), scans (how many, the scan log's lines), table, tab (the tab shown), busy (the marketplace computes), snipe, picks (picks
--   in the plan, nil without a plan), combat, buying (the sniper holds an offer or buys, a buy window or a Blizzard
--   popup is up), anchors (set of anchor ids on screen now), keys = { [binding] = key }

---------------------------------------------------------------- lookups

-- A step's index by its id (rebuilt when the step table is replaced, as the tests do)
local indexOf, indexFor = {}, nil
local function Index(id)
    if indexFor ~= FM.TOUR_STEPS then
        indexOf, indexFor = {}, FM.TOUR_STEPS
        for i, step in ipairs(FM.TOUR_STEPS) do indexOf[step.id] = i end
    end
    return id ~= nil and indexOf[id] or nil
end

-- A step by its id, nil for an unknown one
function FM.TourStep(id)
    local i = Index(id)
    return i and FM.TOUR_STEPS[i] or nil
end

-- A chapter's index and entry by its id
local function Chapter(id)
    for i, chapter in ipairs(FM.TOUR_CHAPTERS) do
        if chapter.id == id then return i, chapter end
    end
    return nil, nil
end

local function When(name, w)
    local fn = FM.TOUR_WHEN[name]
    return fn ~= nil and fn(w) and true or false
end

---------------------------------------------------------------- placeholders

-- The key a binding has ("U"), else the command that does the same ("/fm", "/fm snipe"); nil for no key entry
local function KeyText(binding, w)
    local entry = FM.GUIDE.keys[binding]
    if not entry then return nil end
    local key = type(w) == "table" and type(w.keys) == "table" and w.keys[binding] or nil
    if type(key) == "string" and key ~= "" then return key end
    return FM.SLASH_COMMAND .. ((entry.command or "") ~= "" and (" " .. entry.command) or "")
end

-- A tab's label as the strip has it (a list of Items too), nil for an unknown tab or with the window's files absent
local function TabText(id)
    local byId = FM.TableUI and FM.TableUI.TAB_BY_ID
    local tab = byId and byId[id]
    if not (tab and FM.GUIDE.tabs[id]) then return nil end
    return tab.label
end

-- The four group lines of the help source, each after its group's name, in the strip's order
local function GroupsText()
    local groups = FM.TableTabGroups and FM.TableTabGroups()
    if type(groups) ~= "table" or not groups[1] then return nil end
    local lines = {}
    for _, group in ipairs(groups) do
        local entry = FM.GUIDE.groups[group.id]
        if not entry then return nil end
        lines[#lines + 1] = group.name .. ": " .. entry.text:sub(1, 1):lower() .. entry.text:sub(2)
    end
    return table.concat(lines, "\n")
end

local PLACEHOLDERS = {
    key = function(arg, w) return KeyText(arg, w) end,
    click = function(arg) local entry = FM.GuideClick(arg); return entry and entry.keys or nil end,
    tab = function(arg) return TabText(arg) end,
}

-- A title or text with its placeholders filled: {key:<BINDING>} the bound key or its command, {click:<id>} the keys of
-- that click entry, {tab:<id>} the tab's label, {groups} the four group lines. Returns the text and the list of the
-- placeholders it could not fill (left as they are; the tests fail on one)
function FM.TourText(text, w)
    local missing = {}
    if type(text) ~= "string" then return "", missing end
    local out = text:gsub("{(%a+):?([%w_%.]*)}", function(kind, arg)
        local value
        if kind == "groups" and arg == "" then
            value = GroupsText()
        elseif PLACEHOLDERS[kind] and arg ~= "" then
            value = PLACEHOLDERS[kind](arg, w)
        end
        if value == nil then
            missing[#missing + 1] = "{" .. kind .. (arg ~= "" and (":" .. arg) or "") .. "}"
            return nil -- the placeholder stays
        end
        return value
    end)
    return out, missing
end

-- What the tour waits for, as a chat line says it: "open the marketplace (U)"
function FM.TourWaitText(waitsFor, w)
    if waitsFor == "ah" then return "open the Auction House" end
    if waitsFor == "table" then return "open the marketplace (" .. (KeyText("FOREVERMARKET_TABLE", w) or FM.SLASH_COMMAND) .. ")" end
    if waitsFor == "snipe" then
        return "open the sniper (" .. (KeyText("FOREVERMARKET_SNIPE", w) or (FM.SLASH_COMMAND .. " snipe")) .. ")"
    end
    return nil
end

---------------------------------------------------------------- the view

-- A step's view as the bubble shows it: its variant and placeholders applied. anchored: the anchor is on screen (the
-- view points at it), else it floats. Fields: show, step, chapter, chapterTitle, chapterIndex, chapters, title, text,
-- button, ok, skippable, extra, anchor, sides, align, status, statusColor
function FM.TourStepView(step, w, anchored)
    w = w or {}
    local title, text, button = step.title, step.text, step.button
    for _, variant in ipairs(step.variants or {}) do
        if When(variant.when, w) then
            title = variant.title or title
            text = variant.text or text
            button = variant.button or button
            break
        end
    end
    if not button then
        if step.ok then button = "OK" elseif step.advance == "next" then button = "Next" end
    end
    local chapterIndex, chapter = Chapter(step.chapter)
    local view = {
        show = true, step = step.id, chapter = step.chapter, chapterTitle = chapter and chapter.title or "",
        chapterIndex = chapterIndex or 1, chapters = #FM.TOUR_CHAPTERS,
        title = (FM.TourText(title, w)), text = (FM.TourText(text, w)), button = button, ok = step.ok == true,
        -- a step that ends by itself can be skipped; one with OK cannot (it waits for its window, OK hides it)
        skippable = step.advance ~= "next" and not step.ok,
        extra = step.extra, sides = step.sides, align = step.align,
    }
    if anchored and step.anchor then view.anchor = step.anchor end
    if type(step.status) == "function" then view.status, view.statusColor = step.status(w) end
    return view
end

-- The first need of a step that w does not meet, nil when all hold. A tab need also needs the marketplace shown:
-- the tour never opens the window for it
local function Unmet(step, w)
    for _, need in ipairs(step.needs or {}) do
        local tab = need:match("^tab:(.+)$")
        if tab then
            if w.table ~= true then return "table" end
            if w.tab ~= tab then return need end
        elseif need == "idle" then
            if w.busy == true then return need end
        elseif w[need] ~= true then
            return need
        end
    end
    return nil
end

-- Whether a step needs a window (a tab need counts as the marketplace)
local function NeedsWindow(step, window)
    for _, need in ipairs(step.needs or {}) do
        if need == window or (window == "table" and need:find("^tab:")) then return true end
    end
    return false
end

-- What to show now, or nil. Nothing in combat or while buying (and nothing advances), nothing while the tour is not
-- active. Else from tour.step on: a step whose advance predicate already holds is passed (seen); a step whose needs
-- are not met shows nothing and says what the tour waits for (waitsFor "ah", "table" or "snipe"), is passed when it
-- needs the Auction House and a scan is saved, selects its tab (selectTab) or waits for the computing to end (idle);
-- a step with OK that was acknowledged waits silently (acked); a step whose anchor is not on screen floats
-- (missing = "float") or is passed (seen "skipped"); else its view (FM.TourStepView). Passing the last step ends the
-- tour (state "done")
function FM.TourView(tour, w)
    if type(tour) ~= "table" or tour.state ~= "active" then return nil end
    w = w or {}
    if w.combat or w.buying then return nil end
    local steps = FM.TOUR_STEPS
    local index = Index(tour.step)
    if not index then return nil end
    if type(tour.seen) ~= "table" then tour.seen = {} end
    if type(tour.ack) ~= "table" then tour.ack = {} end
    while true do
        local step = steps[index]
        if not step then
            tour.state = "done"
            return nil
        end
        tour.step = step.id
        local pass = false
        if step.advance ~= "next" and When(step.advance, w) then
            tour.seen[step.id] = true
            pass = true
        else
            local need = Unmet(step, w)
            if need == "ah" and w.snapshot == true then
                -- the Auction House chapter has done its job
                tour.seen[step.id] = "skipped"
                pass = true
            elseif need and WINDOWS[need] then
                return { step = step.id, waitsFor = need }
            elseif need and need:find("^tab:") then
                return { step = step.id, selectTab = need:sub(5) }
            elseif need == "idle" then
                return { step = step.id, idle = true }
            elseif step.ok and tour.ack[step.id] then
                return { step = step.id, acked = true, waitsFor = WINDOWS[step.advance] and step.advance or nil }
            elseif step.anchor and not (type(w.anchors) == "table" and w.anchors[step.anchor]) then
                if step.missing == "float" then return FM.TourStepView(step, w, false) end
                tour.seen[step.id] = "skipped"
                pass = true
            else
                return FM.TourStepView(step, w, true)
            end
        end
        if pass then index = index + 1 end
    end
end

-- Next or Skip was pressed: the step is seen ("skipped" when it ends by itself) and the next one is current; after the
-- last one the tour is done. Skip on a step that waits for a window ("ah", "table", "snipe") means "not now": every
-- following step that needs that window is passed too ("skipped"), so the tour never waits for a window just declined
function FM.TourNext(tour, w)
    if type(tour) ~= "table" then return end
    if type(tour.seen) ~= "table" then tour.seen = {} end
    local steps = FM.TOUR_STEPS
    local index = Index(tour.step) or 1
    local step = steps[index]
    if not step then
        tour.state = "done"
        return
    end
    local skipped = step.advance ~= "next"
    tour.seen[step.id] = skipped and "skipped" or true
    local window = skipped and WINDOWS[step.advance] and step.advance or nil
    index = index + 1
    while window and steps[index] and NeedsWindow(steps[index], window) do
        tour.seen[steps[index].id] = "skipped"
        index = index + 1
    end
    if steps[index] then
        tour.step = steps[index].id
    else
        tour.state = "done"
    end
end

-- OK was pressed on a step with ok: it hides while it keeps waiting for its advance predicate
function FM.TourOk(tour)
    if type(tour) ~= "table" or not tour.step then return end
    if type(tour.ack) ~= "table" then tour.ack = {} end
    tour.ack[tour.step] = true
end

-- The tour from its first step
function FM.TourStart(tour)
    if type(tour) ~= "table" then return end
    tour.state = "active"
    tour.step = FM.TOUR_STEPS[1] and FM.TOUR_STEPS[1].id or nil
    tour.seen, tour.ack = {}, {}
    tour.how = nil
end

-- The tour closed; how: "x" (its close button), "command" (/fm tour stop), "settings" (the settings page's button)
function FM.TourStop(tour, how)
    if type(tour) ~= "table" then return end
    tour.state = "closed"
    tour.how = how
end

---------------------------------------------------------------- placement

-- The bubble's edge stays this far from its widget: the arrow (GlowBoxArrowTemplate, 21 px deep, its center 5 px
-- outside the edge as HelpTip's ArrowOffsets have it) then ends about 4 px from the widget
FM.TOUR_GAP = 20
-- The arrow's center stays this far from a corner of the bubble while the widget leaves room for it
local ARROW_MARGIN = 30
local ARROW_MIN = 14 -- and never closer than this

local function Clamp(value, low, high)
    if high < low then return low end
    return math_max(low, math_min(high, value))
end

-- The bubble next to target on one side, aligned along that edge
local function SideRect(target, w, h, side, align)
    local gap = FM.TOUR_GAP
    if side == "top" or side == "bottom" then
        local left
        if align == "start" then
            left = target.left
        elseif align == "end" then
            left = target.right - w
        else
            left = (target.left + target.right) / 2 - w / 2
        end
        local top = side == "bottom" and (target.bottom - gap) or (target.top + gap + h)
        return { left = left, right = left + w, top = top, bottom = top - h }
    end
    local top
    if align == "start" then
        top = target.top
    elseif align == "end" then
        top = target.bottom + h
    else
        top = (target.top + target.bottom) / 2 + h / 2
    end
    local left = side == "right" and (target.right + gap) or (target.left - gap - w)
    return { left = left, right = left + w, top = top, bottom = top - h }
end

-- A rectangle moved into the screen along x and/or y (the left and the top win when it is larger than the screen)
local function Slide(rect, screen, alongX, alongY)
    local dx, dy = 0, 0
    if alongX then
        if rect.right > screen.right then dx = screen.right - rect.right end
        if rect.left + dx < screen.left then dx = screen.left - rect.left end
    end
    if alongY then
        if rect.bottom < screen.bottom then dy = screen.bottom - rect.bottom end
        if rect.top + dy > screen.top then dy = screen.top - rect.top end
    end
    return { left = rect.left + dx, right = rect.right + dx, top = rect.top + dy, bottom = rect.bottom + dy }
end

local function Inside(rect, screen)
    return rect.left >= screen.left and rect.right <= screen.right and rect.top <= screen.top and rect.bottom >= screen.bottom
end

-- Where on the bubble's edge the arrow sits: on a top or bottom side its x from the bubble's left, on a left or right
-- side its y down from the bubble's top. It points at the widget's middle, kept off the bubble's corners, and always
-- into the widget where the two overlap
local function ArrowAt(target, rect, side)
    local low, high, wLow, wHigh, center
    if side == "top" or side == "bottom" then
        low, high, wLow, wHigh = rect.left, rect.right, target.left, target.right
        center = (target.left + target.right) / 2
    else
        -- along y, measured downward from the top
        low, high, wLow, wHigh = -rect.top, -rect.bottom, -target.top, -target.bottom
        center = -(target.top + target.bottom) / 2
    end
    local at = Clamp(center, low + ARROW_MARGIN, high - ARROW_MARGIN)
    if at < wLow or at > wHigh then
        at = Clamp(Clamp(center, wLow, wHigh), low + ARROW_MIN, high - ARROW_MIN)
    end
    return at - low
end

-- Where the bubble sits next to its widget. target and screen are rectangles { left, right, top, bottom } (y up, as
-- GetTop / GetBottom), size { w, h }. The first side of sides where the bubble fits on the screen (moved along that
-- edge where it would cross the screen's edge); none fits: the first side, pushed back inside the screen. Returns the
-- side, the bubble's rectangle and the arrow's place on its edge (ArrowAt)
function FM.TourPlace(target, size, screen, sides, align)
    if type(sides) ~= "table" or not sides[1] then sides = { "bottom", "top", "right", "left" } end
    local w, h = size.w, size.h
    for _, side in ipairs(sides) do
        local vertical = side == "top" or side == "bottom"
        local rect = Slide(SideRect(target, w, h, side, align), screen, vertical, not vertical)
        if Inside(rect, screen) then return side, rect, ArrowAt(target, rect, side) end
    end
    local side = sides[1]
    local rect = Slide(SideRect(target, w, h, side, align), screen, true, true)
    return side, rect, ArrowAt(target, rect, side)
end

---------------------------------------------------------------- the anchor registry

-- A UI file registers each widget a step points at, once, where it creates it: a frame, texture or font string, or a
-- function that returns one (a list whose rows are pooled). The rule (addons/ForeverMarket/AGENTS.md): a change that
-- moves, renames or removes such a widget keeps its FM.TourAnchor line and checks the step's text
local anchors = {}
function FM.TourAnchor(id, region)
    anchors[id] = region
end

-- The region of an anchor id, nil when it is not registered or its function fails
function FM.TourRegion(id)
    local region = anchors[id]
    if type(region) == "function" then
        local ok, got = pcall(region)
        if ok then return got end
        return nil
    end
    return region
end

-- Whether an anchor id is registered (/fm tour check)
function FM.TourRegistered(id)
    return anchors[id] ~= nil
end

-- Every registered anchor id
function FM.TourAnchorIds()
    local ids = {}
    for id in pairs(anchors) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
end

---------------------------------------------------------------- the saved state

-- ForeverMarketDB.tour = { v, state = "new" | "active" | "done" | "closed", step, seen = {}, ack = {}, news, how }, at
-- the root of the saved data (one for the account; the settings' Defaults and /fm wipe confirm leave it). Called by
-- FM.InitializeSavedData with whether ForeverMarketDB existed before it: a new install gets "new" (the tour offers
-- itself), an account that already used the AddOn "closed" with news (one chat line about the tour, never pushed into
-- it). A broken record is mended: not a table, an unknown state ("closed"), a step that no longer exists (the first
-- one). /fm tour reset leaves db.tourReset, which reads as no saved data. On saved data of a newer build
-- (FM.SavedDataNewer) a record is only made where there is none. A second run changes nothing
local STATES = { new = true, active = true, done = true, closed = true }
function FM.TourInit(db, existed)
    if type(db) ~= "table" then return nil end
    local tour = db.tour
    if tour == nil then
        local fresh = not existed or db.tourReset ~= nil
        db.tour = { v = FM.TOUR_VERSION, state = fresh and "new" or "closed", seen = {}, ack = {}, news = (not fresh) or nil }
        db.tourReset = nil
        return db.tour
    end
    db.tourReset = nil
    if FM.SavedDataNewer and FM.SavedDataNewer() and type(tour) == "table" then return tour end
    if type(tour) ~= "table" then
        tour = { state = "closed" }
        db.tour = tour
    end
    if type(tour.v) ~= "number" then tour.v = FM.TOUR_VERSION end
    if not STATES[tour.state] then tour.state = "closed" end
    if type(tour.seen) ~= "table" then tour.seen = {} end
    if type(tour.ack) ~= "table" then tour.ack = {} end
    if tour.news ~= true then tour.news = nil end
    if tour.step ~= nil and not FM.TourStep(tour.step) then tour.step = nil end
    if tour.step == nil and tour.state == "active" then tour.step = FM.TOUR_STEPS[1] and FM.TOUR_STEPS[1].id or nil end
    return tour
end

-- The saved state, nil before the saved data is loaded or after /fm tour reset
function FM.Tour()
    local db = FM.db
    if type(db) ~= "table" or type(db.tour) ~= "table" then return nil end
    return db.tour
end
