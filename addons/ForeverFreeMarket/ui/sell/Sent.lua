local _, FM = ...

-- The posts Selling (ui/sell/) has sent to the AH, and the bar's message (FRV-1039). A post is sent and nothing waits for
-- its answer: the row moves on and the next post can go. What became of it is told by your bags alone, for no event of the AH
-- names a post: its units leave them, then it is posted.
--   * FM.SellSent(post) once the call went out: the bar says "Sent: 20 Light Leather at 2s 4c for 8h."
--   * BAG_UPDATE_DELAYED: units of the item that left your bags are those of its posts, the oldest first (one of just so many
--     units before it, one of the "of the ..." that left before both). All of a post's gone: the line says "Posted ..." in
--     green, however late, and List at knows the auction (FM.OwnPosted)
--   * STILL_WAIT seconds after the click (after the last of several auctions that was made) with units still in the bags: the
--     bar says so, with the AH's last error when one came, and these units can be posted again. Until then they are on their
--     way (FM.SellOnWay) and no click posts them a second time
--   * An error of the AH, a "created" of any post, the AH's window closing: they name no post, so none ends one. An error is
--     shown as the AH's own words
--   * FM.SellNotTaken(post): the client did not take the call at all (FRV-1041). The bar says so at once and its units can be
--     posted again; the bags may still tell that it went
--   * While several auctions are made one by one Post waits: at most until the client made none for 10 s, less once the bags
--     tell that the last one went or that no more of them do (FM.PostingSeveralOver)
--   * A post whose units stay is forgotten after LATE_WAIT seconds: what leaves the bags then is no sign of it any more
-- The bar's message (sellState.note) stays NOTE_SHOWN seconds from when the bar first shows it, so what a post did while
-- another page showed is there when you come back; "Sent" stays until the bags tell. One that a post did not go is shown its
-- whole time before the next one's.

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local math_ceil = math.ceil
local math_min = math.min
local string_format = string.format
local table_remove = table.remove

local STILL_WAIT = 5  -- seconds after its click a post's units may still be in the bags
local LATE_WAIT = 60  -- seconds after its click a post is remembered
local NOTE_SHOWN = 8  -- seconds a message of the bar stays
FM.SELL_SENT_WAIT = 0.5 -- seconds Post takes no click after one that posted, or changed what the button asks (ui/sell/Post.lua)
local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"
local GREEN = "|cFF33FF66"
local WHITE = "|cFFFFFFFF"

-- sent = the posts the bags have not shown yet, oldest first: Selling's post table ({ id, key, bonus, name, kind, units, price,
-- bid, hours, ... }) with left = its units still in the bags, at = its click or its last sign of life, clicked = its click,
-- error = the AH's last words since, still = the bar said that its units are still in the bags; unasked = the client did not
-- take its call;
-- had[key] = { n, of = { [bonus IDs] = units } }: the units of an item with such a post in the bags at the last look
local T = { sent = {}, had = {} }
FM.sellSent = T -- for the tests

---------------------------------------------------------------- the bar's message

local function Over(note)
    local p = note.open
    if p and p.left > 0 and not p.still and not p.gone then return false end -- ("Sent": until the bags tell)
    return note.seen ~= nil and GetTime() - note.seen >= NOTE_SHOWN
end

-- The bar's message, nil: none. how.post = the post it is about, whose word before it is over with it; how.bad = that one
-- did not go; how.open = the post it says "Sent" of; how.confirm = also shown
-- while a Confirm waits
function FM.SellNote(text, color, how)
    local S = FM.sellState
    local was = S.note
    S.note = text and { text = text, color = color or WHITE, bad = how and how.bad, post = how and how.post, open = how and how.open,
        confirm = how and how.confirm, made = GetTime() } or nil
    if S.note and was and not S.note.bad then
        local bad = was.bad and was or was.first
        if bad and not Over(bad) and not (how and how.post == bad.post) then S.note.first = bad end
    end
end

-- The message the bar shows now, nil without one; confirming: a post waits for its Confirm, whose own line goes before what
-- became of an earlier post
function FM.SellNoteShown(confirming)
    local S = FM.sellState
    local note = S.note
    if not note then return nil end
    if note.first and Over(note.first) then note.first = nil end
    if note.first then note = note.first end
    if confirming and not note.confirm then return nil end
    note.seen = note.seen or GetTime()
    if not Over(note) then return note end
    S.note = nil
    return nil
end

-- A new visit: a message nobody saw is not shown long after
function FM.SellNoteVisit()
    local note = FM.sellState.note
    if note and GetTime() - note.made >= LATE_WAIT then FM.sellState.note = nil end
end

---------------------------------------------------------------- the posts

-- The units of an item in your bags: all, and by the bonus IDs of their links
local function InBags(key)
    local n, of = 0, {}
    for _, s in ipairs(FM.BagSlots and FM.BagSlots() or {}) do
        if tostring(s.id) == key and not s.bound then
            local count = s.count or 1
            n = n + count
            local bonus = FM.LinkBonus and FM.LinkBonus(s.link)
            if bonus then of[bonus] = (of[bonus] or 0) + count end
        end
    end
    return n, of
end

-- "20 Light Leather at 2s 4c for 8h"
local function What(p, units)
    return string_format("%s %s at %s%s for %s", FM.FormatCount(units), p.name, FM.FormatMoney(p.price),
        p.bid and (", bids from " .. FM.FormatMoney(p.bid)) or "", p.hours)
end

local function Forget(p)
    p.gone = true
    for i, of in ipairs(T.sent) do
        if of == p then
            table_remove(T.sent, i)
            break
        end
    end
    for _, of in ipairs(T.sent) do
        if of.key == p.key then return end
    end
    T.had[p.key] = nil
end

-- The call of a post went out
function FM.SellSent(p)
    p.at, p.clicked, p.left = GetTime(), GetTime(), p.units
    p.still, p.error, p.gone, p.unasked = nil, nil, nil, nil
    if not T.had[p.key] then
        local n, of = InBags(p.key)
        T.had[p.key] = { n = n, of = of }
    end
    T.sent[#T.sent + 1] = p
    FM.RecordWait("post", "begin", p.key)
    -- its row is posted again: that an earlier post of it did not go is over
    local S = FM.sellState
    local was = S.note and (S.note.first or S.note)
    if was and was.bad and was.post.id == p.id then S.note.first, S.note.bad = nil, nil end
    FM.SellNote("Sent: " .. What(p, p.units) .. ".", nil, { open = p })
end

-- The client did not take the call of a post: nothing of it is on its way
function FM.SellNotTaken(p)
    p.still, p.unasked = true, true
    FM.RecordWait("post", "nottaken", p.key)
    FM.SellNote(FM.AH_NOT_TAKEN, ORANGE, { bad = true, post = p })
end

-- The units of a row (its id) that a post took and the bags have not lost yet
function FM.SellOnWay(id)
    local n = 0
    for _, p in ipairs(T.sent) do
        if p.id == id and not p.still then n = n + p.left end
    end
    return n
end

-- Whether a post is on its way
function FM.SellSending()
    for _, p in ipairs(T.sent) do
        if not p.still then return true end
    end
    return false
end

-- Units of a post left the bags
local function Took(p, n)
    -- List at never goes under what was just posted, also before the AH tells of it (FRV-755)
    if p.left == p.units then FM.OwnPosted(p.key, p.bonus, p.price) end
    if p.kind == "i" and p.units > 1 then FM.ListingsTouched(p.key, "post") end -- (made one by one: a list asked for meanwhile lacks some)
    local yes = FM.sellState.yes
    if yes and yes.id == p.id then FM.sellState.yes = nil end -- (a post that went after all: your yes was for that one)
    p.left = p.left - n
    p.at = GetTime() -- (several auctions are made one after another)
    if p.left > 0 then return end
    if p.kind == "i" and p.units > 1 then FM.PostingSeveralOver() end
    Forget(p)
    FM.RecordWait("post", "posted", p.key)
    FM.SellNote("Posted " .. What(p, p.units) .. ".", GREEN, { post = p })
end

-- The bags changed: what left them is posted
function FM.SellBagsChanged()
    local keys = {}
    for key in pairs(T.had) do keys[#keys + 1] = key end
    for _, key in ipairs(keys) do
        local was = T.had[key]
        local n, of = InBags(key)
        local gone = was.n - n
        T.had[key] = { n = n, of = of }
        local lost = {} -- bonus IDs -> the units of that variant that left
        for bonus, count in pairs(was.of) do lost[bonus] = count - (of[bonus] or 0) end
        local order = {} -- the oldest first, one the client did not take after all others
        for _, unasked in ipairs({ false, true }) do
            for _, p in ipairs(T.sent) do
                if (p.unasked == true) == unasked then order[#order + 1] = p end
            end
        end
        local function Give(fits)
            for _, p in ipairs(order) do
                local most = gone > 0 and not p.gone and p.key == key and fits(p) or 0
                if most > 0 then
                    local take = math_min(most, gone, p.left)
                    gone = gone - take
                    if p.bonus and lost[p.bonus] then lost[p.bonus] = lost[p.bonus] - take end
                    Took(p, take)
                end
            end
        end
        Give(function(p) return p.bonus and lost[p.bonus] or 0 end)
        Give(function(p) return p.left == gone and gone or 0 end)
        Give(function() return gone end)
    end
end

-- The AH's words for an error, nil without any
local function ErrorText(err)
    local util = _G.AuctionHouseUtil
    if not (util and util.GetErrorText) then return nil end
    local ok, text = pcall(util.GetErrorText, err)
    if not (ok and type(text) == "string") or FM.IsSecret(text) or text == "" then return nil end
    return (text:gsub("%.$", ""))
end

-- An error of the AH while a post is on its way or waits for its Confirm: it names neither, so it ends neither
local function OnError(text)
    local confirm = FM.sellState.confirm ~= nil
    if not confirm and not FM.SellSending() then return end
    for _, p in ipairs(T.sent) do
        if not p.still then p.error = text or p.error end
    end
    FM.SellNote("The AH says: " .. (text or "a post had an error") .. ".", ORANGE, { confirm = true })
    FM.SellUpdateBar()
end

FM.On("AUCTION_HOUSE_SHOW_ERROR", function(err) OnError(ErrorText(err)) end)

FM.On("AUCTION_HOUSE_POST_ERROR", function()
    local text = _G.AUCTION_POSTING_ERROR_TEXT -- (what Blizzard's own popup says to it)
    if type(text) ~= "string" or FM.IsSecret(text) or text == "" then text = nil end
    OnError(text and (text:gsub("%.$", "")))
end)

-- A post of several auctions comes on: its wait begins again
FM.On("AUCTION_MULTISELL_UPDATE", function()
    for _, p in ipairs(T.sent) do
        if p.kind == "i" and p.units > 1 and not p.still then
            p.at = GetTime()
            break
        end
    end
    FM.SellUpdateBar()
end)
FM.On("AUCTION_MULTISELL_START", function() FM.SellUpdateBar() end)
FM.On("AUCTION_MULTISELL_FAILURE", function() FM.SellUpdateBar() end)

-- Why Post takes no click for a moment, nil when it does. sentAt: when the last click posted. While several auctions are made
-- one by one no other post goes out, as on Blizzard's page (multisellInProgress); the rows and boxes stay free
function FM.SellPostPause(sentAt)
    if sentAt and GetTime() - sentAt < FM.SELL_SENT_WAIT then return "Sent. The next post in a moment." end
    local left = FM.PostingSeveral()
    if not left then return nil end
    return string_format("Several auctions are being posted one by one: Post waits for the last, at most %d s.", math_ceil(left))
end

-- The selected row's list is from before a post, a cancel or a purchase of the item (FRV-1040): a new one is asked for, a few
-- times while no answer comes. The bar keeps its price and Post does not wait for it: that is a check's (FRV-933)
function FM.SellAskTouched()
    local S = FM.sellState
    local h = FM.ahOpen and S.bar and S.bar:IsVisible() and FM.SellHeld(S.selected)
    if not h or S.check or S.confirm or FM.SellSending() then return end
    local bonus = h.variants and h.bonus or nil
    if FM.SearchRequestState(h.key, "sell", bonus) then return end
    local live = FM.LiveAnswer(h.key, bonus, S.asked and S.asked.key == h.key and S.asked.t or nil)
    if not FM.TouchedDue(h.key, bonus, live) then return end
    local kind, told = FM.SearchKind(h.key, nil, bonus ~= nil)
    FM.SearchRequest(h.key, kind, "sell", true, told, true, bonus)
end

-- Whether a post is not forgotten yet
function FM.SellSentWaits()
    return T.sent[1] ~= nil
end

-- Once a second (Events.lua): a post whose units are still in the bags after its time
function FM.SellSentTick()
    FM.SellAskTouched()
    if not T.sent[1] then return end
    FM.SellBagsChanged()
    local now = GetTime()
    for _, p in ipairs({ unpack(T.sent) }) do
        if not p.still and now - p.at >= STILL_WAIT then
            p.still = true
            if p.kind == "i" and p.units > 1 then FM.PostingSeveralOver() end
            local n = math_min(p.left, (InBags(p.key)))
            if n < 1 then
                Forget(p) -- (they left with another post of the item)
                FM.RecordWait("post", "left", p.key)
                if FM.sellState.note and FM.sellState.note.open == p then FM.SellNote(nil) end
            else
                local some = n < p.units and (FM.FormatCount(n) .. " of " .. FM.FormatCount(p.units) .. " ") or ""
                local one = some == "" or n == 1
                FM.RecordWait("post", p.error and "refused" or "still", p.key)
                FM.SellNote(some .. p.name .. (one and " is" or " are") .. " still in your bags: the AH did not take "
                    .. (one and "it" or "them") .. (p.error and (" (" .. p.error .. ")") or "") .. ".", RED, { bad = true, post = p })
            end
        elseif p.still and now - p.clicked >= LATE_WAIT then
            Forget(p)
        end
    end
end

-- The game blocked the call of the newest post: that one is known, nothing of it went out. Returns it, nil without one
function FM.SellNotSent()
    local p = T.sent[#T.sent]
    if not p or p.still then return nil end
    Forget(p)
    FM.RecordWait("post", "blocked", p.key)
    FM.SellNote("Failed to post " .. p.name .. ": the game blocked the click.", RED, { bad = true, post = p })
    return p
end
