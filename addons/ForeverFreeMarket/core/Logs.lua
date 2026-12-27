local _, FM = ...

-- The append-only logs of a bucket (R.events, R.gold, R.scans, ...): a line added, the oldest dropped at the log's limit
-- (FM.LIMITS, core/Core.lua). Out of core/Store.lua (FRV-926)

-- Keep only the newest max entries of an append-only list (trimmed in batches)
function FM.CapList(list, max)
    local n = #list
    if n <= max + 100 then return end
    local drop = n - max
    for i = 1, max do
        list[i] = list[i + drop]
    end
    for i = n, max + 1, -1 do
        list[i] = nil
    end
end

function FM.Log(listName, record, max)
    local list = FM.R()[listName]
    list[#list + 1] = record
    FM.CapList(list, max)
end
