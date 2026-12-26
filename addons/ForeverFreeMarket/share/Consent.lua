local _, FM = ...

-- Whether this account shares market data (FRV-1171): one answer for both directions, share yours and get everyone's, or
-- neither. It is asked once per account (ui/ShareAsk.lua) and changed in the settings ("Share market data").
-- Only a yes joins the channel. Without an answer and after a no the channel is not joined, nothing is sent, the hello
-- included, and nothing that arrives is read: share/Channel.lua and share/Share.lua ask FM.ShareOn().
-- Saved as ForeverMarketDB.shareAnswer = { answer = "yes" | "no", terms }; nil = not asked. The versions before 1.237
-- were always on and saved no answer, so their players are asked too.

local type = type

-- What a yes was given to: the number of the text in FM.GUIDE.shareAsk (core/Guide.lua). A version that sends anything
-- beyond that text raises it with the text: a yes to a lower one counts as not asked. A no stays a no
FM.SHARE_TERMS = 1

-- "yes", "no", or nil while there is no answer to this version's text
function FM.ShareAnswer()
    local saved = FM.db and FM.db.shareAnswer
    if type(saved) ~= "table" then return nil end
    if saved.answer == "no" then return "no" end
    if saved.answer == "yes" and type(saved.terms) == "number" and saved.terms >= FM.SHARE_TERMS then return "yes" end
    return nil
end

-- Whether the shared channel is used now: the answer is yes and the marketplace is on
function FM.ShareOn()
    return FM.ShareAnswer() == "yes" and FM.MarketEnabled()
end

-- The answer, from the dialog or the settings' checkbox: the channel is joined or left at once, without a /reload
function FM.SetShareAnswer(yes)
    if not FM.db then return end
    FM.db.shareAnswer = { answer = yes and "yes" or "no", terms = FM.SHARE_TERMS }
    FM.ShareFollow()
    if FM.ShareAskClose then FM.ShareAskClose() end
    if FM.RefreshSettingsPanel then FM.RefreshSettingsPanel() end
end
