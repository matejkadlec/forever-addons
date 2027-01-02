local _, FM = ...

-- Forever Free Market's own tabs in Blizzard's Auction House window, "Buying" (FRV-806), "Selling" and "Cancelling" (FRV-808),
-- and Auctionator's tabs next to them (FRV-807). A page is a view of the marketplace's table (T.CreateView) on a frame in the
-- Auction House window; LibAHTab (embedded, MIT, Libs/LibAHTab-1-0; Auctionator uses the same library) makes its tab, right of
-- Blizzard's.
--   * Nothing here writes a field onto AuctionHouseFrame or its children, adds to its Tabs or calls its SetDisplayMode: a tab
--     is selected by the library alone (SetSelected). What the tabs are is kept in this file (pages)
--   * A tab shows while FM.AHTabOn says so (core/Enable.lua): the marketplace on, the tab checked in Settings > Tabs and
--     "Use Auctionator tabs on the auction house" off. FM.AHTabsApply shows and hides them at every AUCTION_HOUSE_SHOW, and
--     FM.AHTabsFollow (every redraw of the table) once a setting changed, the window open or closed
--   * With one of ours in the row Auctionator's four are hidden, else shown (only those hidden here). Its pages stay: a
--     hidden tab of its own that gets selected (its default tab, Alt+click on a bag item) hands over to ours for the same
--     job, ours to its when the setting is checked (HandOver)
--   * The pages are made together, at the first Auction House that shows one of them, so their tabs keep their order
--   * The window opens on Blizzard's Buy, or on the tab chosen in "Open the Auction House on" (FRV-809): selected a frame after
--     AUCTION_HOUSE_SHOW, once Blizzard's own OnShow has set its page
--   * The library anchors each tab to the one made before it, so a hidden one would leave a gap: CloseRow anchors those that
--     show side by side, with a wider gap before the first of ours (FRV-935). It changes nothing (and none of Auctionator's is
--     hidden) when the tabs are not laid out as the library's version 5 does it

local type = type
local ipairs = ipairs
local pairs = pairs
local next = next
local pcall = pcall
local tostring = tostring
local math_abs = math.abs

local T = FM.TableUI

local LIBRARY = "LibAHTab-1-0"
local OFFSET = 3 -- the library's gap between two tabs on this client (its OFFSET_X)
local GROUP_GAP = 24 -- before the first of ours, so that the row reads as Blizzard's tabs and ours (FRV-935)

-- Our pages in the order of their tabs: { id = the tab's id in the marketplace (TAB_BY_ID), tabId = its id in the library,
-- text = the tab's label, title = the window's title on it, instead = Auctionator's tab for the same job, Make(ah) = builds
-- the page and returns its view, view and button once made }
local pages = {}

-- Auctionator's tabs by their ids in the library (its Source_ModernAH/Tabs: "AuctionatorTabs_" and the tab's name)
local THEIRS = { "AuctionatorTabs_Shopping", "AuctionatorTabs_Selling", "AuctionatorTabs_Cancelling", "AuctionatorTabs_Auctionator" }

local hidden = {} -- [button of Auctionator's] = true while it is hidden here
local placed = {} -- [tab button] = { to = what CloseRow anchored it to, x = the gap }
local applied     -- the settings as FM.AHTabsApply last had them
local hooked, making, handing = false, false, false
local left = {} -- the page of ours that hid last while the window was open: { id, at = GetTime() }

-- Blizzard's window is 800 x 538: its portrait takes the top left corner (the search box starts right of it), its gold the
-- bottom left one (the footer starts right of it)
local PAGE_W, PAGE_H = 790, 538
local PORTRAIT, MONEY = 64, 170 -- where the search box and the footer start
local SEARCH_Y = -28
local ROWS = 19 -- of the table's height: the list's, a line above it and a bar under it

-- A page (ui/ah/BuyPage.lua, SellPage.lua, AuctionsPage.lua)
function FM.AHPage(page)
    pages[#pages + 1] = page
end

-- The view a page starts with: tab id's list on a frame in the window ah, with its search box, its footer and the dark ground
-- of the marketplace's window under the list and the bar. line: the list has a line above its header. Second value: where the
-- page's own parts go (lineY = that line's center, top = the header's top, barY = the top of a bar in the last two rows, w;
-- pageW, pageH = the page's size; searchY = the middle of the search box's row, searchEnd = the box's right end)
function T.CreatePage(ah, id, line)
    local top, row = -83, T.ROW_H
    local geo = { lineY = -68, top = top + 24 - (line and row or 0), barY = top - (ROWS - 2) * row - 2, w = PAGE_W - 28,
        pageW = PAGE_W, pageH = PAGE_H }
    local v = T.CreateView(ah, id, { w = PAGE_W, rows = ROWS, top = top, lineY = geo.lineY, footerX = MONEY })
    local f = v.frame
    f:SetSize(PAGE_W, PAGE_H)
    f:SetPoint("TOPLEFT", ah, "TOPLEFT", 4, 0)
    f.footer:ClearAllPoints()
    f.footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", MONEY, 11)
    v.footerEnd = 30 -- (the red dot right of it, ui/ah/Record.lua)
    local ground = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
    ground:SetFrameLevel(f:GetFrameLevel())
    ground:SetPoint("TOPLEFT", f, "TOPLEFT", 6, geo.top + 1)
    ground:SetPoint("BOTTOMRIGHT", f, "TOPLEFT", PAGE_W - 6, geo.barY - 46)
    FM.AHInput(T.CreateSearch(v, PORTRAIT, SEARCH_Y))
    geo.searchY, geo.searchEnd = SEARCH_Y - 11, PORTRAIT + 140 -- (T.CreateSearch's box is 140 x 22)
    f:SetScript("OnShow", function()
        FM.EnsureTrade() -- the prices and lists of the trade pass, also when the marketplace was not opened yet
        FM.RefreshTable(v)
    end)
    FM.LayoutWindow(f) -- its texts are looked at like the other windows' (FRV-793)
    return v, geo
end

local function PageOf(id)
    for _, page in ipairs(pages) do
        if page.id == id then return page end
    end
    return nil
end

local function Library()
    local stub = _G.LibStub
    return type(stub) == "table" and stub(LIBRARY, true) or nil
end

-- A tab's button; nil without one (GetButton itself fails before the library has made its first tab)
local function ButtonOf(lib, tabId)
    if type(lib.GetButton) ~= "function" then return nil end
    local ok, button = pcall(lib.GetButton, lib, tabId)
    return ok and type(button) == "table" and button or nil
end

local function Visible(frame)
    return type(frame) == "table" and frame.IsVisible ~= nil and frame:IsVisible() == true
end

-- Whether the tabs of the library are anchored as its version 5 anchors them (or as CloseRow did): the first at its root
-- frame, each at the right edge of the one before
local function RowKnown(lib)
    local state = lib.internalState
    local root, tabs = type(state) == "table" and state.rootFrame, type(state) == "table" and state.Tabs
    if type(root) ~= "table" or type(tabs) ~= "table" or not tabs[1] then return false end
    for i, button in ipairs(tabs) do
        local point, to, toPoint, x, y = button:GetPoint(1)
        local at = placed[button]
        local expected = at and at.to or tabs[i - 1] or root
        if point ~= "TOPLEFT" or to ~= expected or toPoint ~= (expected == root and "TOPLEFT" or "TOPRIGHT")
            or type(x) ~= "number" or math_abs(x - (at and at.x or OFFSET)) > 0.5 or math_abs(y or 0) > 0.5 then
            return false
        end
    end
    return true
end

local function IsOurs(button)
    for _, page in ipairs(pages) do
        if page.button == button then return true end
    end
    return false
end

-- The tabs that show side by side in the order they were made, no gap for a hidden one, the wide one before the first of ours
local function CloseRow(lib)
    local root, last, ours = lib.internalState.rootFrame, nil, false
    for _, button in ipairs(lib.internalState.Tabs) do
        if button:IsShown() then
            local to = last or root
            local x = not ours and IsOurs(button) and GROUP_GAP or OFFSET
            ours = ours or x == GROUP_GAP
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", to, last and "TOPRIGHT" or "TOPLEFT", x, 0)
            placed[button] = { to = to, x = x }
            last = button
        end
    end
end

-- Auctionator's page selected while its tab is hidden: our page for the same job, else the first of ours. "Use Auctionator
-- tabs" checked with one of our pages selected: Auctionator's tab for its job, where there is one. A page of ours whose tab
-- was only turned off stays until another tab is clicked
local function HandOver(lib)
    if handing then return end
    local to
    for button in pairs(hidden) do
        if Visible(button.frameRef) then
            local first
            for _, page in ipairs(pages) do
                if page.button and page.button:IsShown() then
                    first = first or page.tabId
                    if ButtonOf(lib, page.instead) == button then to = page.tabId end
                end
            end
            to = to or first
        end
    end
    if not to and FM.UseAuctionatorTabs() then
        for _, page in ipairs(pages) do
            if page.view and Visible(page.view.frame) and ButtonOf(lib, page.instead) then to = page.instead end
        end
    end
    if not to then return end
    handing = true
    pcall(lib.SetSelected, lib, to)
    handing = false
end

-- A page and its tab, made once at the first Auction House that shows it
local function MakePage(lib, page, ah)
    if page.failed then return end
    making = true
    local ok, err = pcall(function()
        local view = page.Make(ah)
        if FM.RecordPage then FM.RecordPage(page.id, view) end -- (ui/ah/Record.lua: its clicks, the red dot)
        lib:CreateTab(page.tabId, view.frame, page.text, page.title)
        view.frame:HookScript("OnHide", function(self)
            if FM.ahOpen and not self:IsShown() then left.id, left.at = page.id, GetTime() end
            FM.AHKeyApply() -- the action key is ours only while a page shows (FRV-505, ui/ah/ActionKey.lua)
            FM.AHTitlePlace() -- and so is the title's place (FRV-1145, ui/AHButton.lua)
        end)
        view.frame:HookScript("OnShow", function()
            FM.AHKeyApply()
            FM.AHTitlePlace()
        end)
        page.view, page.button = view, lib:GetButton(page.tabId)
        if FM.LayerGuest then
            FM.LayerGuest(view.frame)
            FM.LayerGuest(page.button)
        end
    end)
    making = false
    if not ok then
        page.failed = true
        FM.PrintError("Failed to add " .. page.text .. " to the Auction House window: " .. tostring(err))
        return
    end
    FM.TableTipHook(page.button, function(self) FM.TableUI.TabTip(self, page.id) end, "shift") -- what the tab is
end

-- What the settings say about the tabs, as one word
local function Wanted()
    local sign = FM.UseAuctionatorTabs() and "a" or "f"
    for _, page in ipairs(pages) do sign = sign .. (FM.AHTabOn(page.id) and "1" or "0") end
    return sign
end

-- The tabs of the row as the settings say
function FM.AHTabsApply()
    local lib, ah = Library(), _G.AuctionHouseFrame
    if not lib or type(ah) ~= "table" or type(lib.CreateTab) ~= "function" then return end
    if not hooked and hooksecurefunc then
        hooked = true
        -- Auctionator may make its tabs after us, and selects one of them by itself
        hooksecurefunc(lib, "CreateTab", function() if not making then FM.AHTabsApply() end end)
        hooksecurefunc(lib, "SetSelected", function() HandOver(lib) end)
    end
    applied = Wanted()
    local ours, any = false, false
    for _, page in ipairs(pages) do any = any or FM.AHTabOn(page.id) end
    for _, page in ipairs(pages) do
        local on = FM.AHTabOn(page.id)
        if any and not page.button then MakePage(lib, page, ah) end
        if page.button then
            page.button:SetShown(on)
            ours = ours or on
        end
    end
    local known = RowKnown(lib)
    for _, tabId in ipairs(THEIRS) do
        local button = ButtonOf(lib, tabId)
        if button and ours and known then
            if button:IsShown() then
                hidden[button] = true
                button:Hide()
            end
        elseif button and hidden[button] then
            hidden[button] = nil
            button:Show()
        end
    end
    if known then CloseRow(lib) end
    HandOver(lib)
end

-- A setting changed since the tabs were laid out (called by every redraw of the table, FM.RefreshTable)
function FM.AHTabsFollow()
    FM.AHKeyApply() -- the action key may be another one
    if applied and applied ~= Wanted() then FM.AHTabsApply() end
end

-- Selects one of our tabs in the open Auction House window. False when it cannot show
function FM.AHTabSelect(id)
    local lib, page = Library(), PageOf(id)
    if not (lib and page and FM.ahOpen and FM.AHTabOn(id)) then return false end
    if not page.button then FM.AHTabsApply() end
    if not page.button then return false end
    if Visible(page.view.frame) then
        FM.RefreshTable(page.view)
    else
        lib:SetSelected(page.tabId)
    end
    return true
end

-- The view of a page (nil before its first Auction House)
function FM.AHPageView(id)
    local page = PageOf(id)
    return page and page.view or nil
end

-- The id of the page the open Auction House window shows, nil for none
function FM.AHPageShown()
    if not FM.ahOpen then return nil end
    for _, page in ipairs(pages) do
        if page.view and Visible(page.view.frame) then return page.id end
    end
    return nil
end

-- The id of the page of ours that hid in this very moment, nil for none: what showed before Blizzard's own page took its place
-- (its SetPostItem, ui/sell/Events.lua)
function FM.AHPageLeft()
    return FM.ahOpen and left.id and left.at == GetTime() and FM.AHPageShown() == nil and left.id or nil
end

-- Whether Auctionator's tabs are hidden here: a search sent to it then shows on Buying (FRV-812, FM.BuyShowSent)
function FM.AHTheirsHidden()
    return next(hidden) ~= nil
end

FM.On("AUCTION_HOUSE_SHOW", function()
    FM.AHTabsApply()
    if not FM.AHOpensOn() then return end
    C_Timer.After(0, function()
        local id = FM.AHOpensOn()
        if id then FM.AHTabSelect(id) end -- (not when it closed meanwhile)
    end)
end)
