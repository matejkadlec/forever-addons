local _, FM = ...

-- When you posted, to the second: how much of an item a character listed since a plan (FM.PostedSince). It came out of
-- scan/Ledger.lua (FRV-893), whose post log it reads and whose RecordPost tells it of each post (FM.ledger.NotePost)

local Dec = FM.Dec
local ipairs = ipairs

local L = FM.ledger -- (scan/Ledger.lua)

-- Your posts of this session with their second (the log's stamps are minutes)
local postedNow = {}

function L.NotePost(post)
    postedNow[#postedNow + 1] = post
end

-- The units of an item a character listed since `since` (time()): a Stock pick's progress (FRV-626). The log from the
-- next minute on, this session's posts for the minute of `since` itself
function FM.PostedSince(key, since, char)
    local from = math.floor((since - FM.EPOCH) / 60)
    local n = 0
    for _, p in ipairs(postedNow) do
        if p.key == key and p.t >= since and math.floor((p.t - FM.EPOCH) / 60) == from then n = n + p.n end
    end
    char = char or FM.PlayerName()
    for _, r in ipairs(FM.Ledgers(FM.R())) do -- at any Auction House (FRV-896)
        local posts = r.posts or {}
        for i = #posts, 1, -1 do
            local stamp, who, k, qty = posts[i]:match("^([^,]*),([^,]*),([^,]*),([^,]*)")
            local t = stamp and Dec(stamp)
            if t and t <= from then break end
            if t and k == key and who == char then n = n + (Dec(qty) or 0) end
        end
    end
    return n
end
