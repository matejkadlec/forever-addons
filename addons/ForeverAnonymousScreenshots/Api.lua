local _, FAS = ...

-- What other AddOns may use (FRV-1181; Forever Enhanced Chat copies nothing from a chat that is hidden): the global
-- ForeverAnonymousScreenshotsAPI. version goes up when a function is added or changes; one that is here keeps its meaning.
--   IsChatHidden(): whether the anonymous mode hides the chat windows now
--   OnChatChanged(callback): calls callback() each time the mode or "Also hide the chat windows" was applied, and at
--     every loading screen. What it needs to know it asks with IsChatHidden()

local ipairs = ipairs
local pcall = pcall
local type = type

local callbacks = {}

local API = { version = 1 }

function API.IsChatHidden()
    return FAS.IsChatHidden() and true or false
end

function API.OnChatChanged(callback)
    if type(callback) == "function" then
        callbacks[#callbacks + 1] = callback
    end
end

-- Called after each apply; an error of another AddOn's function stops neither the mode nor the next one
function FAS.TellChatChanged()
    for _, callback in ipairs(callbacks) do
        pcall(callback)
    end
end

ForeverAnonymousScreenshotsAPI = API
