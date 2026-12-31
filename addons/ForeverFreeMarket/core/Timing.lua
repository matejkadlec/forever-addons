local _, FM = ...

-- How much work a frame gets (FRV-567, FM.FrameTimeLeft below) and what the marketplace's own work costs in the game
-- (FRV-564, /ffm perf): the pass that computes the tabs and the plan
-- (trade/calc/), a plan made again after an edit (FM.ReplanPicks), a deep scan being saved (scan/Snapshot.lua
-- FM.FinalizeSnapshot), the Items tab's pass (trade/Database.lua) and a scoring run of Upgrades (trade/Upgrades.lua)
-- each leave one record of what they took.
--   * A run (the table FM.TimingStart returns) is one such piece of work, worked in slices: what it does in one frame.
--     FM.TimingIn and FM.TimingOut stand around a slice, FM.TimingFrame(run, fn) is fn with both around it, for
--     C_Timer.After. The work is read with debugprofilestop() (milliseconds), the wall time with GetTime(): two clock
--     reads per slice and no table, so the timing costs far under 1% of what it times
--   * Within a run the work belongs to the step FM.TimingStep named last (the pass: its steps, the last one the table
--     drawn and what follows a pass). A slice counts as a frame of the step it ends in, so the steps' frames and work add
--     up to the run's; a short step done in the frame of the ones around it has no frame of its own (FRV-567)
--   * FM.TimingDone(run) ends it: its record (a line of text, below) joins ForeverMarketDB.timings, which keeps the last
--     ones of each kind (KEEP; the passes are three kinds, FRV-772), so many light passes push no whole one out; /ffm perf
--     prints the last pass, the last new plan and the last scoring run from there, then the passes counted, also after a
--     /reload. Nothing else reads them: no row, price, plan or score depends on the timing
--   * Beside its work a record says what it needs to be judged (FRV-866): the frame rate at its start, the seconds the run was
--     held (FM.TimingHold), why a pass computed more than it was asked for, the tab shown at its end, and of a scoring run what
--     had dropped the scores and how many rows it scored again
--   * Without debugprofilestop nothing is timed: FM.TimingStart returns nil, and every other function takes nil

local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tonumber = tonumber
local tostring = tostring
local math_floor = math.floor
local string_format = string.format
local string_gmatch = string.gmatch
local table_concat = table.concat

-- Records kept of each kind (KindOf), its oldest goes. Light passes come with every purchase, mail, craft and loot: more
-- of them, whose lines are short
local KEEP, KEEP_LIGHT = 50, 200

-- The steps of a pass in their order (trade/calc/), the last one everything around them: the table drawn at its
-- start and its end, the AH searches and the sniper that follow it
FM.TIMING_STEPS = { "Recipes, vendors, material prices", "Craft rows", "Price caps, history of this scan",
    "History of earlier scans", "Past averages", "Sold rates", "Sold rates on the rows", "Learn",
    "Other characters' recipes", "Vendor resells", "Flips", "Your set picks' rows", "Deposits", "The plan",
    "Table and sniper" }

-- What asked for a pass or a plan, as the caller of FM.RequestPass names it; what changed the data as FM.DataMoved's
-- caller does (FRV-673); tab, questie, level, gear and farm: what computes Farm and Upgrades (FRV-950). Never again
-- (records of before 1.175: input, dropdown, auto and edit; of before 1.184: first, FRV-721)
FM.TIMING_WHY = { open = "the marketplace opened", late = "item data that came late", scan = "a deep scan",
    feed = "a feed import", refresh = "Refresh", inputs = "a changed filter", reputation = "your reputation",
    skill = "your skill", recipes = "your recipes", legacy = "your Legacy perks", spec = "your specialization",
    forget = "a character you forgot", buy = "a purchase", craft = "a craft", post = "a post", cancel = "a cancelled auction",
    sale = "a sale or an ended auction", mail = "your mail", stock = "your bags, bank or gold", login = "the login",
    tab = "the tab opened", level = "your level", gear = "your gear", farm = "your gathers, kills or dungeon runs",
    first = "Picks shown", input = "a Picks input", dropdown = "the profession or character dropdown", auto = "Auto-refresh",
    edit = "an amount you changed", questie = "Questie's data" }

-- The counts of a record in their order: the plan's planning passes, candidate evaluations and the crafts its candidates
-- were made of (what the plan before kept is in neither, FRV-770); the scoring run's rows,
-- those inside its filter, the rows whose item was asked for, loaded and left out without data, the rows scored, then the
-- calls and milliseconds of C_Item.GetItemInfo and of Pawn's functions; varies = the rows loaded of items whose "of the
-- ..." variants differ in required level or rarity (FRV-571). Since 1.267 (FRV-866): fps = the frame rate as the run started, held =
-- the seconds it was held (FM.TimingHold), own = the milliseconds the marketplace drew outside a pass's slices while it ran
-- (FM.TimingOwnIn), rescored = the rows scored that had a score before in this session, scales = the scales a row is scored for
local COUNTS = { "plans", "evals", "cands", "rows", "inside", "asked", "loaded", "nodata", "scored", "info", "infoms", "pawn", "pawnms",
    "varies", "fps", "held", "own", "rescored", "scales" }

-- The words of a record in their order (FRV-866), each one or several joined by "+": moved = the first part of what the rows are
-- made of that had changed, so a pass asked to keep them computed everything, or one that ran started again (TIMING_MOVED);
-- light = why the plan shown could not be kept for a change of what you hold (TIMING_LIGHT); tab = the tab shown as a pass ended,
-- none with the window closed; dropped = what had dropped the scores since the scoring run before
local WORDS = { "moved", "light", "tab", "dropped" }

-- moved: the names of FM.RowsSignature, any other is a setting; none, error and later: FM.RowsStand looked no further
FM.TIMING_MOVED = { realm = "another realm", char = "another character", last = "a newer snapshot", t = "a newer snapshot",
    data = "the market's data", recipes = "your recipes", spec = "your specialization", reputation = "your reputation",
    visits = "a vendor or trainer you visited", items = "item data", listings = "your auctions", posts = "your posts",
    sales = "your sales", step = "the hours the prices are counted over", sources = "the recipes and vendors were read again",
    held = "units of yours a turn-in needs", none = "there were none", error = "they had an error", later = "they were of a later moment" }

-- light: the checks of FM.LightStands; owed = another trigger is owed a new plan, again = the plan shown changed each time
FM.TIMING_LIGHT = { plan = "there was none", rows = "it was made on other rows", waits = "something waits for the next plan",
    market = "the market's data had changed", setting = "a setting of the rows had changed", later = "it was of a later moment",
    pick = "one of its picks had changed", owed = "another change needs a new one", again = "it kept changing" }

local DROPPED = { gear = "your gear", level = "your level", scales = "Pawn's scales" }

local function Clock()
    return GetTime and GetTime() or 0
end

-- What a record is kept and counted as (FRV-772): a pass is "light" (the plan shown read again), "plan" (a new plan on the
-- rows shown; until 1.174 also the kind of one made again after an edit) or "whole" (everything computed), any other run
-- its own kind
local function KindOf(kind, flags)
    if kind ~= "pass" then return kind end
    return flags:find("l", 1, true) and "light" or flags:find("k", 1, true) and "plan" or "whole"
end

---------------------------------------------------------------- the frame's time (FRV-567)
-- Long work is cut into slices, one a frame, so the game goes on drawing. A frame's slices share one deadline: the first
-- of them sets it, the budget from then, and every one works until it (FM.RunSliced, the steps of a pass, those of a
-- plan, the feed's import), so two pieces of work side by side do not add up. The order of the work never depends on it:
-- only where a frame ends moves, and the results are the same for every budget
--   * loader: you look at a loader of the marketplace (ui/table/Busy.lua) and wait for this work. 8 ms is decided (the
--     maintainer, 2026-12-13: the game stays smooth while it shows, also when the work then takes longer)
--     The reading of a deep scan's list takes as much without a loader (FRV-1224, the maintainer: at the open Auction House, the
--     sooner it is read the fresher it is): it asks for it
--   * quiet: nobody waits for it (the window closed or on a tab that waits for nothing, a deep scan being saved, an
--     import at login), and always in combat
-- Milliseconds of work in one frame; a block that cannot be cut (one entry, one step) may take longer
FM.FRAME_BUDGET = { loader = 8, quiet = 4 }

local frame = { at = nil, from = 0, till = 0 } -- the frame the deadline belongs to (its GetTime()), its first look at the clock

local function InFight()
    return InCombatLockdown and InCombatLockdown() and true or false
end

-- Whether this frame's sliced work may go on: before the deadline, which the frame's first call sets. nil without the
-- client's clock: the caller keeps its fixed count then. loader: the caller's frame has the loader's budget in any case (never
-- in combat), counted from the frame's first look too
function FM.FrameTimeLeft(loader)
    if type(debugprofilestop) ~= "function" or type(GetTime) ~= "function" then return nil end
    local at, now = GetTime(), debugprofilestop()
    -- (a clock behind the frame's first look: another AddOn started the client's one profiling clock again)
    if frame.at ~= at or now < frame.from then
        local waits = (loader or FM.TableLoading and FM.TableLoading()) and not InFight()
        frame.at, frame.from = at, now
        frame.till = now + (waits and FM.FRAME_BUDGET.loader or FM.FRAME_BUDGET.quiet)
    elseif loader and now >= frame.till and now < frame.from + FM.FRAME_BUDGET.loader and not InFight() then
        frame.till = frame.from + FM.FRAME_BUDGET.loader -- (other work set the frame's deadline by the small one)
    end
    return now < frame.till
end

-- fn in the next frame, as a slice of its run (below). alive, when given, is asked then: false = the work was given up, fn is
-- dropped; a number = it is held, asked again so many seconds later (the first pass of a session, FRV-569)
-- A slice goes on in the Auction House it was started for (FM.KeepHouse, core/House.lua)
function FM.NextFrame(fn, run, alive)
    fn = FM.KeepHouse(fn)
    if not alive then return C_Timer.After(0, FM.TimingFrame(run, fn)) end
    local function Go()
        local go = alive()
        if type(go) == "number" then
            FM.TimingHold(run)
            return C_Timer.After(go, Go)
        end
        if go then FM.TimingFrame(run, fn)() end
    end
    C_Timer.After(0, Go)
end

---------------------------------------------------------------- work nobody waits for (FRV-1217)
-- FM.InPieces works through a long function over many frames: it is a coroutine that stops where it calls FM.PieceBreak
-- and goes on there in the next frame. The same function called by anybody else, who needs its result at once, runs
-- through: its breaks do nothing then

local working -- the coroutine FM.InPieces has at work now

-- Between two entries of work that may run in pieces: the rest waits for the next frame once this one's time is up; step:
-- between two of its steps, where it always waits. Returns whether it waited: what the work has read may be others now.
-- (Lua 5.1 cannot leave a pcall, a sort's comparison or an iterator like this)
function FM.PieceBreak(step)
    if not working or coroutine.running() ~= working then return false end
    if not step and FM.FrameTimeLeft() ~= false then return false end
    coroutine.yield()
    return true
end

-- Runs work in pieces from the next frame on (now: from this one), then done(). alive as in FM.NextFrame: false drops the rest
-- (no done()), a number holds it that many seconds. An error in the work is reported and ends it with done(err). run: the
-- pieces are slices of it (a step of a pass, FRV-867)
function FM.InPieces(work, alive, done, run, now)
    local co = coroutine.create(work)
    local function Go()
        local outer = working
        working = co
        local ok, err = coroutine.resume(co)
        working = outer
        if not ok and geterrorhandler then geterrorhandler()(err) end
        if coroutine.status(co) ~= "dead" then return FM.NextFrame(Go, run, alive) end
        if done then done(not ok and (err or "error") or nil) end
    end
    if now then return Go() end
    FM.NextFrame(Go, run, alive)
end

local afterFight, fightOrder = {}, {} -- [key] = the work that waits for the end of the fight; the keys in their order

-- One of them a frame, the first at the fight's end
local function RunAfterFight()
    if InFight() then return end -- in a fight again: its end comes back here
    local key = table.remove(fightOrder, 1)
    if not key then return end
    local fn = afterFight[key]
    afterFight[key] = nil
    if fightOrder[1] then C_Timer.After(0, RunAfterFight) end
    fn()
end

-- fn now, or in a fight once it is over. key names the work: asked for again meanwhile it still runs once, the last fn
function FM.AfterFight(key, fn)
    if not InFight() then return fn() end
    if not afterFight[key] then fightOrder[#fightOrder + 1] = key end
    afterFight[key] = fn
end
FM.On("PLAYER_REGEN_ENABLED", RunAfterFight)

---------------------------------------------------------------- a run

local passRun            -- the pass that runs, for what the marketplace draws beside it (FM.TimingOwnIn)
local ownAt              -- GetTime() of the drawing that is being timed: one inside it counts once
local dropped = {}       -- what dropped the scores of Upgrades since the last scoring run that was done
local scoredBefore = {}  -- [row id] = true: scored in this session

-- The frame rate now, nil when the client does not tell
local function Framerate()
    local rate = type(GetFramerate) == "function" and GetFramerate()
    if FM.IsSecret(rate) or type(rate) ~= "number" then return nil end
    return rate
end

local function AddWord(list, word)
    for _, there in ipairs(list) do
        if there == word then return end
    end
    list[#list + 1] = word
end

-- Starts a run: kind "pass", "plan", "save", "items" or "upgrades", why = what asked for it (a word of FM.TIMING_WHY,
-- several joined by "+"), flags as FM.TimingRecords documents them. nil without debugprofilestop
function FM.TimingStart(kind, why, flags)
    if type(debugprofilestop) ~= "function" then return nil end
    local run = { kind = kind, why = why or "", flags = flags or "", at = FM.Now(), since = Clock(), frames = 0, work = 0,
        longest = 0, slice = 0, part = 0, step = 0, stepFrames = {}, stepWork = {}, stepLongest = {},
        count = { fps = Framerate() }, again = {}, took = {}, moved = {}, light = {}, tab = {}, dropped = {} }
    if kind == "pass" then passRun = run end
    return run
end

-- A request that came while a pass ran (FRV-568), a word of FM.TIMING_WHY: field "again" = the pass started again for it,
-- "took" = it took the request along; "moved", "light": a word of FM.TIMING_MOVED or FM.TIMING_LIGHT (WORDS)
function FM.TimingNote(run, field, why)
    if not run or run.done or not why then return end
    AddWord(run[field], why)
end

-- The run waits for something else from now on, until its next slice (FRV-866): a fight, a deep scan or a feed import its work
-- stays out of the way of (FM.BackgroundHeld), another pass (the Items tab's), Questie's data
function FM.TimingHold(run)
    if run and not run.done then run.heldAt = run.heldAt or Clock() end
end

local function HoldOver(run)
    if not run.heldAt then return end
    run.count.held = (run.count.held or 0) + Clock() - run.heldAt
    run.heldAt = nil
end

-- Around what the marketplace draws by itself, a table or the loader (FRV-866): outside a slice of the pass that runs its time
-- is that pass's count "own", inside one it is the pass's work already. Without a pass nothing is read
function FM.TimingOwnIn()
    if not passRun or passRun.mark or ownAt == Clock() then return nil end
    ownAt = Clock()
    return debugprofilestop()
end
function FM.TimingOwnOut(started)
    if not started then return end
    ownAt = nil
    local ms = debugprofilestop() - started
    if passRun and ms > 0 then passRun.count.own = (passRun.count.own or 0) + ms end
end

-- The scores of Upgrades go (trade/Upgrades.lua): why = "gear", "level" or nil, scales = how often Pawn's scales changed
function FM.ScoresDropped(why, scales)
    if why then AddWord(dropped, why) end
    if (scales or 0) > 0 then AddWord(dropped, "scales") end
end

-- A scoring run scored a row (its id) for so many scales
function FM.TimingScored(run, id, scales)
    if not run then return end
    FM.TimingCount(run, "scored")
    if scoredBefore[id] then FM.TimingCount(run, "rescored") end
    scoredBefore[id], run.count.scales = true, scales
end

-- The work since the last look at the clock goes to the step of now
local function Account(run)
    local now = debugprofilestop()
    local ms = now - run.mark
    if ms < 0 then ms = 0 end -- another AddOn started the client's one profiling clock again
    run.mark = now
    run.slice, run.part = run.slice + ms, run.part + ms
    local s = run.step
    run.stepWork[s] = (run.stepWork[s] or 0) + ms
    if run.part > (run.stepLongest[s] or 0) then run.stepLongest[s] = run.part end
end

-- A slice of the run starts; true when it does (false inside one that is open already, or without a run: the caller
-- then leaves it alone)
function FM.TimingIn(run)
    if not run or run.done or run.mark then return false end
    HoldOver(run)
    run.mark = debugprofilestop()
    run.slice, run.part = 0, 0
    return true
end

-- The slice that is open ends
function FM.TimingOut(run)
    if not (run and run.mark) then return end
    Account(run)
    run.mark = nil
    run.frames, run.work = run.frames + 1, run.work + run.slice
    run.stepFrames[run.step] = (run.stepFrames[run.step] or 0) + 1
    if run.slice > run.longest then run.longest = run.slice end
end

-- The work from now on belongs to this step (its number in FM.TIMING_STEPS)
function FM.TimingStep(run, step)
    if not run or run.done or run.step == step then return end
    if run.mark then Account(run) end
    run.step, run.part = step, 0
end

-- fn as a slice of the run, for C_Timer.After; fn itself without a run
function FM.TimingFrame(run, fn)
    if not run then return fn end
    return function()
        local opened = FM.TimingIn(run)
        fn()
        if opened then FM.TimingOut(run) end
    end
end

-- One more of a count of the run (COUNTS), n of them
function FM.TimingCount(run, name, n)
    if run then run.count[name] = (run.count[name] or 0) + (n or 1) end
end

local function Called(run, calls, ms, started, ...)
    local took = debugprofilestop() - started
    run.count[calls] = (run.count[calls] or 0) + 1
    run.count[ms] = (run.count[ms] or 0) + (took > 0 and took or 0)
    return ...
end

-- pcall(fn, ...) with its call and its time counted (calls and ms name the two counts) while a slice of the run is open
function FM.TimingCall(run, calls, ms, fn, ...)
    if not (run and run.mark) then return pcall(fn, ...) end
    return Called(run, calls, ms, debugprofilestop(), pcall(fn, ...))
end

---------------------------------------------------------------- the records

-- "208", "9.9", "0": milliseconds, whole from 10 on
local function Ms(ms)
    if ms >= 9.95 then return string_format("%d", math_floor(ms + 0.5)) end
    return (string_format("%.1f", ms):gsub("%.0$", ""))
end

-- A run as its line of ForeverMarketDB.timings (FM.TimingRecords reads it back)
local function Line(run)
    local counts = {}
    for _, name in ipairs(COUNTS) do
        local n = run.count[name]
        if n then counts[#counts + 1] = name .. "=" .. Ms(n) end
    end
    local steps = {}
    for s = 1, #FM.TIMING_STEPS do
        local work = run.stepWork[s]
        -- a step worked on in one frame: its longest frame is its work; one under 0.05 ms is left out
        if work and work >= 0.05 then
            local took, longest = Ms(work), Ms(run.stepLongest[s] or 0)
            steps[#steps + 1] = s .. ":" .. (run.stepFrames[s] or 0) .. ":" .. took .. (longest ~= took and ":" .. longest or "")
        end
    end
    local words = {}
    for _, name in ipairs(WORDS) do
        if run[name][1] then words[#words + 1] = name .. "=" .. table_concat(run[name], "+") end
    end
    return table_concat({ run.kind, tostring(run.at), FM.GetVersion(), run.why, run.flags, tostring(run.frames),
        Ms(run.work), string_format("%.2f", run.wall), Ms(run.longest), table_concat(counts, " "), table_concat(steps, " ") }, ",")
        .. ((run.again[1] or run.took[1] or words[1]) and "," .. table_concat(run.again, "+") .. "," .. table_concat(run.took, "+") or "")
        .. (words[1] and "," .. table_concat(words, " ") or "")
end

-- A line of the saved data as a record, nil for anything else: kind ("pass", "plan", "save", "items", "upgrades"),
-- at (FM.Now() at its start), version, why (a word of FM.TIMING_WHY or several joined by "+"), flags (w = the window
-- was shown, b = it started right behind another pass, q = asked for while another ran, a = Auto-refresh was on as it
-- started, k = the rows were kept and only the plan made, p = it made a new Picks plan, e = it ended with an error; a and p
-- since 1.184; l = a light pass: the plan shown was only read again, x = and it ended in a new plan or gave way to a pass,
-- both since 1.210, FRV-768; behind them c, g, r or n = the rule that asked for the new plan, FM.TIMING_BROKE, FRV-769, or
-- since 1.213 o = it gave way to another pass, FRV-772; neither = the plan shown could not be read again, in records of
-- before 1.213 also that it gave way, of 1.210 any reason; z = you cancelled it, since 1.252, FRV-1208),
-- frames, work (ms), wall (seconds), longest (ms), count = { [name] = n },
-- steps = { { step, frames, work, longest }, ... }, again and took = the requests that came while it ran (FM.TimingNote;
-- words as why has them, "" for none): it started again for those of again and took those of took along (FRV-568). The
-- frames and the work are those of all its starts. moved, light, tab, dropped = WORDS (since 1.267, FRV-866), "" for none and in
-- records of before
local function Record(line)
    if type(line) ~= "string" then return nil end
    local f = {}
    for field in string_gmatch(line .. ",", "([^,]*),") do f[#f + 1] = field end
    if #f < 11 then return nil end
    local record = { kind = f[1], at = tonumber(f[2]) or 0, version = f[3], why = f[4], flags = f[5],
        frames = tonumber(f[6]) or 0, work = tonumber(f[7]) or 0, wall = tonumber(f[8]) or 0, longest = tonumber(f[9]) or 0,
        count = {}, steps = {}, again = f[12] or "", took = f[13] or "" }
    for _, name in ipairs(WORDS) do record[name] = "" end
    for name, words in string_gmatch(f[14] or "", "(%a+)=(%S+)") do
        if record[name] == "" then record[name] = words end
    end
    for name, n in string_gmatch(f[10], "(%a+)=([%d%.]+)") do record.count[name] = tonumber(n) end
    for step, frames, work, longest in string_gmatch(f[11], "(%d+):(%d+):([%d%.]+):?([%d%.]*)") do
        record.steps[#record.steps + 1] = { tonumber(step), tonumber(frames), tonumber(work), tonumber(longest) or tonumber(work) }
    end
    return record
end

-- The records kept, oldest first
function FM.TimingRecords()
    local list = {}
    for _, line in ipairs(FM.db and type(FM.db.timings) == "table" and FM.db.timings or {}) do list[#list + 1] = Record(line) end
    return list
end

-- The newest record of a kind, nil without one
function FM.TimingLast(kind)
    local records = FM.TimingRecords()
    for i = #records, 1, -1 do
        if records[i].kind == kind then return records[i] end
    end
    return nil
end

-- Drops what a kind has past its number (KEEP), its oldest first, and every line that is no record (as Record reads it)
local function Trim(log, mine)
    local n, keep = 0, mine == "light" and KEEP_LIGHT or KEEP
    for i = #log, 1, -1 do
        local kind, flags
        if type(log[i]) == "string" then
            kind, flags = log[i]:match("^([^,]*),[^,]*,[^,]*,[^,]*,([^,]*),[^,]*,[^,]*,[^,]*,[^,]*,[^,]*,")
        end
        kind = kind and KindOf(kind, flags)
        if kind == mine then n = n + 1 end
        if not kind or kind == mine and n > keep then table.remove(log, i) end
    end
end

-- Ends a run: its record is kept (the last ones of its kind, Trim), and with /ffm perf on a pass or a scoring run says in
-- the chat what it took. flags: more of them
function FM.TimingDone(run, flags)
    if not run or run.done then return end
    FM.TimingOut(run)
    HoldOver(run)
    run.done, run.wall = true, Clock() - run.since
    if flags then run.flags = run.flags .. flags end
    if run == passRun then passRun = nil end
    if run.kind == "pass" then
        run.tab[1] = FM.TableTabShown and FM.TableTabShown() or nil
    elseif run.kind == "upgrades" then
        run.dropped = dropped
        if not run.flags:find("z", 1, true) then dropped = {} end -- (one you cancelled has rows left to score for the same reason)
    end
    if not FM.db then return end
    if type(FM.db.timings) ~= "table" then FM.db.timings = {} end
    local log, line = FM.db.timings, Line(run)
    log[#log + 1] = line
    Trim(log, KindOf(run.kind, run.flags))
    if (run.kind == "pass" or run.kind == "upgrades") and FM.GetSettings().timingChat == true then
        FM.Print(FM.TimingSummary(Record(line)))
    end
end

---------------------------------------------------------------- /ffm perf

local function Count(n)
    return FM.FormatCount and FM.FormatCount(n) or tostring(n)
end

-- "a deep scan and Refresh": what asked for it
local function WhyText(why)
    local parts = {}
    for word in string_gmatch(why, "[^+]+") do parts[#parts + 1] = FM.TIMING_WHY[word] or word end
    return table_concat(parts, " and ")
end
FM.CauseText = WhyText -- the loader's (ui/table/Busy.lua, FRV-950)

local function Has(record, flag)
    return record.flags:find(flag, 1, true) ~= nil
end

-- The words of a field as texts, "item data and your recipes"; other: what stands before a word without one
local function WordsText(words, texts, other)
    local parts = {}
    for word in string_gmatch(words, "[^+]+") do parts[#parts + 1] = texts[word] or other .. word end
    return table_concat(parts, " and ")
end

-- "started again for Questie's data", "took along a changed filter": the requests that came while a pass ran, and why it
-- computed more than it was asked for (FRV-866), "everything computed: the rows had changed (item data)", added to list
local function Requests(record, list)
    if record.light ~= "" then
        list[#list + 1] = "the plan shown couldn't be kept (" .. WordsText(record.light, FM.TIMING_LIGHT, "") .. ")"
    end
    if record.again ~= "" then list[#list + 1] = "started again for " .. WhyText(record.again) end
    if record.took ~= "" then list[#list + 1] = "took along " .. WhyText(record.took) end
    if record.moved ~= "" then -- (one that started again had not been asked to keep its rows)
        local none = record.moved == "none" or record.moved == "error" or record.moved == "later"
        list[#list + 1] = (record.again == "" and "everything computed: " or "") .. "the rows "
            .. (none and "couldn't be kept" or "had changed") .. " (" .. WordsText(record.moved, FM.TIMING_MOVED, "the setting ") .. ")"
    end
    return list
end

-- "220 frames, 4458 ms of work in 5.2 s, longest frame 80 ms"; of a run that was held also the time it worked, "in 24.0 s (6.2 s
-- without the 17.8 s it was held)", and what else a record since 1.267 has
local function Totals(record)
    local c = record.count
    local held = c.held and string_format(" (%.1f s without the %.1f s it was held)", math.max(0, record.wall - c.held), c.held) or ""
    return string_format("%s %s, %s ms of work in %.1f s%s, longest frame %s ms%s%s", Count(record.frames),
        record.frames == 1 and "frame" or "frames", Ms(record.work), record.wall, held, Ms(record.longest),
        c.own and string_format(", %s ms of drawing beside it", Ms(c.own)) or "",
        c.fps and string_format(", %s frames a second as it started", Ms(c.fps)) or "")
end

-- One record in one line, the chat's after a pass or a scoring run
function FM.TimingSummary(record)
    local c = record.count
    if Has(record, "z") then
        return string_format("%s cancelled: %s", record.kind == "upgrades" and "Scoring of Upgrades" or "Computing", Totals(record))
    end
    if record.kind == "upgrades" then
        return string_format("Upgrades scored %s of %s rows: %s; Pawn %s ms, item data %s ms", Count(c.scored or 0),
            Count(c.rows or 0), Totals(record), Ms(c.pawnms or 0), Ms(c.infoms or 0))
    end
    local why, came = WhyText(record.why), Requests(record, {})
    return string_format("%s%s%s: %s", Has(record, "l") and "The plan shown read again"
        or Has(record, "k") and "A new plan on the rows shown" or "Everything computed",
        why ~= "" and " for " .. why or "", came[1] and " (" .. table_concat(came, ", ") .. ")" or "", Totals(record))
end

-- Why a light pass ended in a new plan (FRV-769, the rules of trade/calc/), by the letter in its flags
FM.TIMING_BROKE = { c = "a pick can't keep its number", g = "the gold doesn't fit", r = "there is room for another pick",
    n = "something new to sell or make" }

-- How a light pass ended: nil = the plan was held, a letter of FM.TIMING_BROKE, "o" = it gave way to another pass (the
-- plan is read by that one or the next), "" = the plan shown could not be read again (it changed meanwhile, an error)
local function Broke(record)
    return record.flags:match("x(%a?)")
end

-- "the plan shown read again, then a new one was needed: there is room for another pick"
local function LightText(record)
    local text, broke = "the plan shown read again", Broke(record)
    if not broke then return text end
    if broke == "o" then return text .. ", given up for another pass" end
    local why = FM.TIMING_BROKE[broke]
    return text .. ", then a new one was needed" .. (why and ": " .. why or "")
end

-- The last passes, newest first: when, what asked for each, whether it made a new Picks plan and whether Auto-refresh was
-- on (FRV-721): what started a plan you did not expect. Then the whole passes before those (FRV-772): a mailbox and a few
-- crafts are eight light ones
local PASSES, WHOLE = 8, 5
local function PassLines(records, Add)
    local n, whole = 0, 0
    for i = #records, 1, -1 do
        local record = records[i]
        local older = n >= PASSES
        if record.kind == "pass" and (not older or whole < WHOLE and KindOf(record.kind, record.flags) == "whole") then
            if n == 0 then Add("What started the last passes (newest first):") end
            if older then
                if whole == 0 then Add("And the last ones before them that computed everything:") end
                whole = whole + 1
            end
            n = n + 1
            local said = { Has(record, "z") and "cancelled" or Has(record, "l") and LightText(record)
                or (Has(record, "p") or (record.count.plans or 0) > 0) and "a new Picks plan" or "no new plan" }
            if Has(record, "a") then said[2] = "Auto-refresh on" end
            if not Has(record, "w") then said[#said + 1] = "the window was closed" end
            Add("  %s %s  %s: %s", FM.FormatDate(record.at, true), date("%H:%M:%S", record.at), WhyText(record.why),
                table_concat(Requests(record, said), ", "))
        end
    end
end

-- The passes kept, counted by kind and by what started them (FRV-772): one line each with how many, the median and the most
-- of their work and of the time until they were done, and the longest frame; then what became of the light ones
local KINDS = { { "light", "Light pass" }, { "plan", "New plan on the rows shown" }, { "whole", "Everything computed" } }
local RULES = { "c", "g", "r", "n", "" } -- how a light pass ends in a new plan (Broke), in the order of the line

-- What a pass counts under: the triggers its causes belong to (FM.AUTO_TRIGGERS), a cause without one by its own words
local function TriggerText(why)
    local names, seen = {}, {}
    for word in string_gmatch(why, "[^+]+") do
        local name = FM.TIMING_WHY[word] or word
        for _, trigger in ipairs(FM.AUTO_TRIGGERS) do
            for _, cause in ipairs(trigger.why) do
                if cause == word then name = trigger.label end
            end
        end
        if not seen[name] then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    table.sort(names)
    return names[1] and table_concat(names, " + ") or "no cause kept"
end

-- The median of a list of numbers and its highest (the list is sorted)
local function Median(list)
    table.sort(list)
    return (list[math_floor((#list + 1) / 2)] + list[math_floor(#list / 2) + 1]) / 2, list[#list]
end

local function CountLines(records, Add)
    local by, ended, light = {}, {}, 0
    for _, record in ipairs(records) do
        local kind = KindOf(record.kind, record.flags)
        if (record.kind == "pass" or kind == "plan") and not Has(record, "z") then -- (one you cancelled tells nothing of its length)
            by[kind] = by[kind] or {}
            local trigger = TriggerText(record.why)
            local of = by[kind][trigger] or { trigger = trigger, work = {}, wall = {}, longest = 0 }
            by[kind][trigger] = of
            of.work[#of.work + 1], of.wall[#of.wall + 1] = record.work, record.wall
            of.longest = math.max(of.longest, record.longest)
        end
        if kind == "light" then
            light = light + 1
            local broke = Broke(record)
            if broke and broke ~= "o" and not FM.TIMING_BROKE[broke] then broke = "" end
            if broke then ended[broke] = (ended[broke] or 0) + 1 end
        end
    end
    if not next(by) then return end
    Add("The passes counted (the last %d light ones, %d of each other kind), the median and the most:", KEEP_LIGHT, KEEP)
    for _, kind in ipairs(KINDS) do
        local list = {}
        for _, of in pairs(by[kind[1]] or {}) do list[#list + 1] = of end
        table.sort(list, function(a, b)
            if #a.work ~= #b.work then return #a.work > #b.work end
            return a.trigger < b.trigger
        end)
        for _, of in ipairs(list) do
            local work, mostWork = Median(of.work)
            local wall, mostWall = Median(of.wall)
            Add("  %s, %s: %s %s, %s ms of work (most %s), done in %.2f s (most %.2f), longest frame %s ms", kind[2], of.trigger,
                Count(#of.work), #of.work == 1 and "time" or "times", Ms(work), Ms(mostWork), wall, mostWall, Ms(of.longest))
        end
    end
    if light == 0 then return end
    local whys, new = {}, 0
    for _, letter in ipairs(RULES) do
        if ended[letter] then
            new = new + ended[letter]
            whys[#whys + 1] = (FM.TIMING_BROKE[letter] or "the plan shown couldn't be read again") .. ": " .. Count(ended[letter])
        end
    end
    Add("  Of %s light %s %s became a new plan%s%s", Count(light), light == 1 and "pass" or "passes", new > 0 and Count(new) or "none",
        whys[1] and " (" .. table_concat(whys, "; ") .. ")" or "",
        ended.o and "; " .. Count(ended.o) .. " gave way to another pass" or "")
end

-- The lines of /ffm perf: the last passes and what started each, the last one that computed everything (one per step that
-- took over 1 ms, then its totals), the last new plan made on the rows shown, the last light pass, the last scoring run,
-- then the passes counted
function FM.TimingLines()
    local lines = {}
    local function Add(text, ...)
        lines[#lines + 1] = select("#", ...) > 0 and string_format(text, ...) or text
    end
    if type(debugprofilestop) ~= "function" then
        Add("The client's profiling clock is missing: nothing is timed.")
        return lines
    end
    local whole, plan, light, scoring
    local records = FM.TimingRecords()
    PassLines(records, Add)
    for _, record in ipairs(records) do
        if Has(record, "z") then
            -- cancelled: the last one that was done tells more
        elseif record.kind == "upgrades" then
            scoring = record
        elseif Has(record, "l") then
            light = record
        elseif record.kind == "plan" or Has(record, "k") then
            plan = record
        elseif record.kind == "pass" then
            whole = record
        end
    end
    if whole then
        local said = {}
        if Has(whole, "q") then said[#said + 1] = "asked for while another one ran" end
        if Has(whole, "b") then said[#said + 1] = "right behind another one" end
        Requests(whole, said)
        if not Has(whole, "w") then said[#said + 1] = "the window was closed" end
        if whole.tab ~= "" then said[#said + 1] = "tab at its end: " .. whole.tab end
        if Has(whole, "e") then said[#said + 1] = "stopped by an error" end
        Add("Last pass, %s (version %s): everything computed%s%s", date("%H:%M", whole.at), whole.version,
            whole.why ~= "" and " for " .. WhyText(whole.why) or "", said[1] and " (" .. table_concat(said, ", ") .. ")" or "")
        for _, s in ipairs(whole.steps) do
            if s[3] > 1 then
                Add("  %s: %s ms %s, longest %s ms", FM.TIMING_STEPS[s[1]] or tostring(s[1]), Ms(s[3]),
                    s[2] == 0 and "in the frames of the steps around it" or "in " .. Count(s[2]) .. (s[2] == 1 and " frame" or " frames"), Ms(s[4]))
            end
        end
        local c = whole.count
        Add("  In all: %s%s", Totals(whole), c.plans and string_format("; the plan: %s planning %s, %s candidates judged",
            Count(c.plans), c.plans == 1 and "pass" or "passes", Count(c.evals or 0)) or "")
    else
        Add("No pass timed yet: open the marketplace.")
    end
    if plan then
        local came = Requests(plan, {})
        Add("Last new plan, %s (version %s): on the rows shown, for %s%s: %s; %s candidates judged", date("%H:%M", plan.at),
            plan.version, WhyText(plan.why), came[1] and " (" .. table_concat(came, ", ") .. ")" or "", Totals(plan),
            Count(plan.count.evals or 0))
    end
    if light then
        local came = Requests(light, {})
        Add("Last light pass, %s (version %s): the plan shown read again, for %s%s: %s; %s candidates judged", date("%H:%M", light.at),
            light.version, WhyText(light.why), came[1] and " (" .. table_concat(came, ", ") .. ")" or "", Totals(light),
            Count(light.count.evals or 0))
    end
    if scoring then
        local c = scoring.count
        Add("Last scoring run of Upgrades, %s (version %s): %s rows, %s inside the filters", date("%H:%M", scoring.at),
            scoring.version, Count(c.rows or 0), Count(c.inside or 0))
        Add("  Item data: %s asked for, %s loaded (%s a second), %s left out without data, %s calls in %s ms", Count(c.asked or 0),
            Count(c.loaded or 0), Ms(scoring.wall > 0 and (c.loaded or 0) / scoring.wall or 0), Count(c.nodata or 0),
            Count(c.info or 0), Ms(c.infoms or 0))
        if c.varies then Add("  %s loaded of items whose variants differ in level or rarity", Count(c.varies)) end
        Add("  Pawn: %s rows scored, %s calls in %s ms%s", Count(c.scored or 0), Count(c.pawn or 0), Ms(c.pawnms or 0),
            (c.scored or 0) > 0 and string_format(", %s ms a row", Ms((c.pawnms or 0) / c.scored)) or "")
        if c.scales then -- (since 1.267, FRV-866)
            Add("  Started by: %s; %s of the rows had a score before%s; %s %s a row", WhyText(scoring.why), Count(c.rescored or 0),
                scoring.dropped ~= "" and ", dropped by " .. WordsText(scoring.dropped, DROPPED, "") or "", Count(c.scales),
                c.scales == 1 and "scale" or "scales")
        end
        Add("  In all: %s", Totals(scoring))
    else
        Add("No scoring run of Upgrades timed yet: open the Upgrades tab (it needs Pawn).")
    end
    CountLines(records, Add)
    return lines
end
