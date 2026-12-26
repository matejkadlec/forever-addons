-- Blizzard's Auction House window for the tests of our tabs in it (FRV-806): AuctionHouseFrame with its three tabs, its
-- display mode and its title, as Blizzard_AuctionHouseFrame.lua has them, for the embedded LibAHTab, which the test loads
-- from the AddOn itself (AH.FILES: every file of ForeverFreeMarket.toc, the library too). On top of UI.Install.
--   AH.Frame(env)   makes the window (shown); the test fires AUCTION_HOUSE_SHOW
--   AH.Reopen(env)  closes it and opens it again as the client does: on Blizzard's Buy page
--   ah.Give         what SetPostItem does with the item once Blizzard's Sell page shows
--   AH.Leave(env)   a click on Blizzard's own Buy tab: our page hides
--   AH.Title(env)   the left and right end of the title's text and the window's left edge (real ones with
--                   UI.Install(env, { geometry = true }), tests/lib/geometry.lua)
--   AH.Row(env)     the labels of the library's tabs that show, left to right by their anchors
-- What the real window draws and whether the client stays free of taint is in-game QA.

local AH = {}

-- Every file of the AddOn in the .toc's order
AH.FILES = {}
for line in io.lines("addons/ForeverFreeMarket/ForeverFreeMarket.toc") do
    local file = line:match("^([%w_%-\\]+%.lua)%s*$")
    if file then AH.FILES[#AH.FILES + 1] = (file:gsub("\\", "/")) end
end

function AH.Frame(env)
    local ah = env.CreateFrame("Frame", "AuctionHouseFrame", env.UIParent, "PortraitFrameTemplate")
    env.AuctionHouseFrame = ah
    ah:SetSize(800, 538)
    ah:SetPoint("TOPLEFT", env.UIParent, "TOPLEFT", 16, -116)
    ah.Tabs = {}
    for i, text in ipairs({ "Buy", "Sell", "Auctions" }) do
        local tab = env.CreateFrame("Button", nil, ah, "AuctionHouseFrameDisplayModeTabTemplate")
        tab:SetText(text)
        tab:SetSize(80, 32)
        if i == 1 then
            tab:SetPoint("TOPLEFT", ah, "BOTTOMLEFT", 20, 2)
        else
            tab:SetPoint("TOPLEFT", ah.Tabs[i - 1], "TOPRIGHT", 3, 0)
        end
        ah.Tabs[i] = tab
    end
    local modes = { Buy = { "BrowseResultsFrame" }, ItemSell = { "ItemSellFrame" }, Auctions = { "AuctionsFrame" } }
    env.AuctionHouseFrameDisplayMode = modes
    ah.displayMode = modes.Buy
    ah.title = "Auction House"
    function ah:SetDisplayMode(mode)
        self.displayMode = mode
        if #mode > 0 then self:SetTitle("Auction House") end
    end
    function ah:GetDisplayMode() return self.displayMode end
    -- the title as PortraitFrameTemplate has it (Blizzard_SharedXML: SharedUIPanelTemplates.xml, PortraitFrame.lua): a
    -- container between the portrait and the X, its text centered in it
    ah.TitleContainer = env.CreateFrame("Frame", nil, ah)
    ah.TitleContainer:SetHeight(20)
    ah.TitleContainer.TitleText = ah.TitleContainer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    ah.TitleContainer.TitleText:SetPoint("TOP", ah.TitleContainer, "TOP", 0, -5)
    ah.TitleContainer.TitleText:SetText(ah.title)
    ah.TitleContainer.moves = 0 -- how often its place was set
    function ah:SetTitleOffsets(left, right)
        self.TitleContainer.moves = self.TitleContainer.moves + 1
        self.TitleContainer:SetPoint("TOPLEFT", self, "TOPLEFT", left or 58, -1)
        self.TitleContainer:SetPoint("TOPRIGHT", self, "TOPRIGHT", right or -24, -1)
    end
    ah:SetTitleOffsets()
    function ah:SetTitle(text)
        self.title = text
        self.TitleContainer.TitleText:SetText(text)
    end
    -- a right-click on a bag item: Blizzard's Sell page first, then the item into its slot and its search (Give: the test's)
    function ah:SetPostItem(location)
        self:SetDisplayMode(modes.ItemSell)
        if self.Give then self.Give(location) end
    end
    return ah
end

function AH.Reopen(env)
    local ah = env.AuctionHouseFrame
    ah:Hide()
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    ah:Show()
    ah:SetDisplayMode(env.AuctionHouseFrameDisplayMode.Buy) -- (its OnShow)
    env.FireEvent("AUCTION_HOUSE_SHOW")
end

function AH.Leave(env)
    env.AuctionHouseFrame:SetDisplayMode(env.AuctionHouseFrameDisplayMode.Buy)
end

function AH.Title(env)
    local ah = env.AuctionHouseFrame
    local text, from = ah.TitleContainer.TitleText, ah:GetLeft()
    return text:GetLeft() - from, text:GetRight() - from
end

-- "Buying,Shopping": each shown tab must be anchored at the root frame or at the shown tab before it, 3 px from it; the first
-- of ForeverFreeMarket's 24 px (FRV-935)
function AH.Row(env)
    local lib = env.LibStub("LibAHTab-1-0")
    local state = lib.internalState
    local names, last = {}, state.rootFrame
    local first
    for _, id in ipairs({ "Buy", "Sell", "Auctions" }) do
        local ok, tab = pcall(lib.GetButton, lib, "ForeverMarket_" .. id)
        if not first and ok and tab and tab:IsShown() then first = tab end
    end
    for _, tab in ipairs(state.Tabs) do
        if tab:IsShown() then
            local _, to, _, x = tab:GetPoint(1)
            names[#names + 1] = tab:GetText() .. ((to ~= last or x ~= (tab == first and 24 or 3)) and " (a gap before it)" or "")
            last = tab
        end
    end
    return table.concat(names, ",")
end

return AH
