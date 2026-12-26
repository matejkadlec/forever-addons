-- What Buying, Selling and Cancelling show on the test Auction House (tests/lib/test_ah.lua), read the way a player sees it:
-- a button's text and state, the bar's line, the listing lines, the cells of your auctions; and a scene's report. FRV-1038.
--   Sc.Buy(w)      { row, text, enabled, line, bar, refresh }; Sc.BuyLines(w), Sc.BuyLine(w, auctionID), Sc.PressBuy(w)
--   Sc.Sell(w)     { post, text, enabled, note }
--   Sc.Running(w)  the running rows of Cancelling, read anew; Sc.Cells(w, row) their cells by column title;
--                  Sc.Icons(w) the ban icons that show; Sc.ScanButton(w)
--   Sc.Scene(name, fn)  a test of one story: fn(r) states rules with r.Rule(held, rule, detail) and hands its world to
--                  r.World(w). Every rule is stated before the test fails, and a failure prints them all and the trace

local H = require("harness")

local Sc = {}

local function Plain(text)
    return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|H.-|h(.-)|h", "%1"))
end
Sc.Plain = Plain

---------------------------------------------------------------- Buying

-- The Buying tab as the player sees it
function Sc.Buy(w)
    local FM = w.FM
    local page = FM.AHPageView("buy")
    local bar = page.frame.buyBar
    local selected
    for _, row in ipairs(page.rowsCache or {}) do
        if row.key and FM.BuyIsSelected(row) then selected = row end
    end
    return { page = page, bar = bar, row = selected, text = Plain(bar.buy:GetText()), enabled = bar.buy.enabled ~= false,
        line = Plain(bar.line:GetText()), refresh = page.frame.buyPanel and page.frame.buyPanel.refresh }
end

-- The panel's lines of the selected row: { auctionID, state ("buy", "gone", "own", ...), unit }
function Sc.BuyLines(w)
    local b = Sc.Buy(w)
    if not (b.row and b.row.p) then return {} end
    return w.FM.BuyListingLines(b.row.p, nil, nil, true) or {}
end

function Sc.BuyLine(w, auctionID)
    for _, line in ipairs(Sc.BuyLines(w)) do
        if line.auctionID == auctionID then return line end
    end
    return nil
end

function Sc.PressBuy(w, what) return w.Click(Sc.Buy(w).bar.buy, what or "Buy") end

---------------------------------------------------------------- Selling

function Sc.Sell(w)
    local FM = w.FM
    local post = FM.SellPostButton and FM.SellPostButton()
    local page = FM.AHPageView("sell")
    local bar = post and post:GetParent()
    return { page = page, bar = bar, post = post, text = post and Plain(post:GetText()) or "", enabled = post ~= nil and post.enabled ~= false,
        note = bar and bar.line and Plain(bar.line:GetText()) or "" }
end

---------------------------------------------------------------- Cancelling

-- The running rows of Cancelling, after a new draw
function Sc.Running(w)
    local page = w.FM.AHPageView("auctions")
    if page then w.FM.RefreshTable(page) end
    local rows = {}
    for _, row in ipairs(page and page.rowsCache or {}) do
        if row.state == "run" then rows[#rows + 1] = row end
    end
    return rows
end

-- The cells of a row by column title
function Sc.Cells(w, row)
    local out = {}
    for _, col in ipairs(w.FM.AUCTIONS_COLUMNS) do out[col.title] = Plain(col.text(row)) end
    return out
end

-- The ban icons that show, each with its row (icon.row)
function Sc.Icons(w)
    local list = {}
    for _, icon in ipairs(w.icons) do
        if icon.row and icon.shown ~= false and icon.row.state == "run" then list[#list + 1] = icon end
    end
    return list
end

-- The Undercut scan button of the Cancelling tab's bar (the bar is the parent of Cancel undercut)
function Sc.ScanButton(w)
    local nextButton = w.FM.AuctionsNextButton and w.FM.AuctionsNextButton()
    local bar = nextButton and nextButton:GetParent()
    return bar and bar.scan or nil
end

---------------------------------------------------------------- a scene

function Sc.Scene(name, fn)
    H.test(name, function()
        local r = { lines = {}, broken = 0 }
        -- A rule: ok = it held
        function r.Rule(ok, rule, detail)
            if not ok then r.broken = r.broken + 1 end
            r.lines[#r.lines + 1] = (ok and "holds   " or "BROKEN  ") .. rule .. (not ok and detail and ("\n                " .. detail) or "")
        end
        function r.Note(text) r.lines[#r.lines + 1] = "note    " .. text end
        function r.World(w)
            r.w = w
            return w
        end
        fn(r)
        for i, e in ipairs(r.w and r.w.errors or {}) do
            r.Rule(false, "no Lua error", i <= 3 and e.what .. ": " .. tostring(e.err) or nil)
        end
        for _, call in ipairs(r.w and r.w.outside or {}) do r.Rule(false, "no restricted call outside a click", call.name) end
        if r.broken > 0 then
            error(r.broken .. " rule(s) broken\n        " .. table.concat(r.lines, "\n        ")
                .. (r.w and "\n      what happened (seconds since login)\n" .. r.w.Tail(80) or ""), 0)
        end
    end)
end

-- How many units of an item the server sold to the player
function Sc.Bought(w, item)
    local n = 0
    for _, b in ipairs(w.server.bought) do
        if b.item == item then n = n + b.qty end
    end
    return n
end

return Sc
