-- ForeverFreeMarket trade/Sources.lua: a vendor price is the logged-in character's, whoever saw it (FRV-409).
-- Rules:
--   * a vendor whose faction the visitor was Honored with or above (reaction 6+) sold 10% cheaper: the base price is
--     seen / 0.9 then, else what was seen; the price for the logged-in character is the base x 0.9 when its own
--     reaction to that vendor is known to be 6 or more, else the base (a vendor it never opened: no discount assumed)
--   * its own reaction: recorded whenever it opens a merchant (R.vendorRep[char][npc] = UnitReaction("npc", "player")),
--     else a Contacts entry whose seenBy is this character (its reaction)
--   * the same for ForeverArtisan's Trade Contacts (seenBy, reaction) and FM's own R.vendorSeen lines, whose new lines
--     carry the reader and the reaction as their last fields; a line of three fields and a Contacts entry without
--     reaction or seenBy read at their saved price, and no saved line is rewritten
--   * a character's own visits change nothing for it: an account with one character shows what it showed before
--   * a secret or nil UnitReaction records nothing and leaves the reaction field empty
--   * the tooltip's Shift note names the visitor and the standing when the reputation changed the price
-- Prices are copper.

local H = require("harness")
local F = require("fixtures")
local B = F.Base36

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Legacy.lua", "trade/Sources.lua" }
local NOW_MINUTES = 400000
local ITEM = "2678" -- Mild Spices

-- A session of `char`; the merchant (when opened) is `npc` at `reaction`
local function Load(char)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    local session = { char = char or "Bob", npc = nil, reaction = nil }
    env.UnitName = function(unit)
        if unit == "npc" then return session.npc end
        return session.char
    end
    env.UnitReaction = function(unit, other)
        if unit == "npc" and other == "player" then return session.reaction end
        return nil
    end
    return FM, env, session
end

-- ForeverArtisan's Trade Contacts with one vendor: Alice saw it at `reaction` selling Mild Spices for `price`
local function Contacts(env, seenBy, reaction, price, name)
    env.ForeverArtisanContactsDB = { entries = { ["vendor:1"] = { kind = "vendor", name = name or "Innkeeper Allison",
        zone = "Stormwind City", seenBy = seenBy, reaction = reaction, lastSeen = env.clock - 3600,
        items = { { itemId = tonumber(ITEM), priceCopper = price, stack = 1, name = "Mild Spices" } } } } }
end

-- The logged-in character opens the merchant `npc` at `reaction`, which sells `sells` (item ID -> price, unlimited)
local function Open(FM, env, session, npc, reaction, sells)
    session.npc, session.reaction = npc, reaction
    local list = {}
    for id, price in pairs(sells or {}) do list[#list + 1] = { id = id, price = price } end
    env.GetMerchantNumItems = function() return #list end
    env.C_MerchantFrame = { GetItemInfo = function(i)
        return list[i] and { price = list[i].price, stackCount = 1, numAvailable = -1, hasExtendedCost = false }
    end }
    env.GetMerchantItemLink = function(i) return list[i] and ("|Hitem:" .. list[i].id .. "::::|h[x]|h") end
    FM.ReadMerchant()
end

-- The price the logged-in character reads now (the sources built again, as a pass does)
local function Unit(FM, key)
    FM.sources = nil
    return (FM.VendorUnit(key or ITEM, false))
end

local function Sold(FM, key)
    FM.sources = nil
    return { FM.VendorSold(key or ITEM) }
end

H.test("vendor rep: 90c seen at Honored is 1s for a character that never opened the vendor, 90c once it did, 90c for the visitor", function()
    local FM, env, session = Load("Bob")
    Contacts(env, "Alice-Realm", 6, 90)
    H.eq(Unit(FM), 100, "Bob never opened it: the base price")
    H.same(Sold(FM), { "unlimited", 100 }, "the flip rule reads the same")
    Open(FM, env, session, "Innkeeper Allison", 6, {})
    H.eq(FM.R().vendorRep.Bob["Innkeeper Allison"], 6, "Bob's reaction recorded")
    H.eq(Unit(FM), 90, "Bob is Honored there too: 90c")
    Open(FM, env, session, "Innkeeper Allison", 8, {})
    H.eq(Unit(FM), 90, "Exalted: the same 10%")
    session.char = "Alice"
    H.eq(Unit(FM), 90, "Alice's own visit: 90c")
end)

H.test("vendor rep: 1s seen at Neutral or Friendly is 1s for a character not Honored there, 90c for one that is", function()
    for _, seenAt in ipairs({ 4, 5 }) do
        local FM, env, session = Load("Bob")
        Contacts(env, "Alice-Realm", seenAt, 100)
        H.eq(Unit(FM), 100, "Bob not known there: 1s (seen at " .. seenAt .. ")")
        Open(FM, env, session, "Innkeeper Allison", 5, {})
        H.eq(Unit(FM), 100, "Bob is Friendly there: 1s")
        Open(FM, env, session, "Innkeeper Allison", 6, {})
        H.eq(Unit(FM), 90, "Bob is Honored there: 90c (seen at " .. seenAt .. ")")
    end
end)

H.test("vendor rep: a character's own visits change nothing for it (one character, as before)", function()
    -- seen by Tester at Honored and at Friendly, with and without its reaction recorded by FM
    for _, case in ipairs({ { 6, 90 }, { 5, 100 }, { 4, 100 }, { 7, 90 } }) do
        local FM, env, session = Load("Tester")
        Contacts(env, "Tester-Realm", case[1], case[2])
        H.eq(Unit(FM), case[2], "the Contacts' visit alone: as saved")
        Open(FM, env, session, "Innkeeper Allison", case[1], {})
        H.eq(Unit(FM), case[2], "with FM's record of the same visit: as saved")
    end
    -- FM's own line of its own visit
    local FM, env, session = Load("Tester")
    Open(FM, env, session, "Drac Roughcut", 6, { [4289] = 45 })
    H.eq(FM.R().vendorSeen["4289"], "45," .. B(NOW_MINUTES) .. ",Drac Roughcut,Tester,6", "the line with its reader and reaction")
    H.eq(Unit(FM, "4289"), 45, "read as saved by its reader")
end)

H.test("vendor rep: FM's own merchant lines are read for the logged-in character too", function()
    local FM, _, session = Load("Bob")
    FM.R().vendorSeen = { [ITEM] = "90," .. B(NOW_MINUTES) .. ",Drac Roughcut,Alice,6",
        ["4289"] = "100," .. B(NOW_MINUTES) .. ",Drac Roughcut,Alice,5" }
    H.eq(Unit(FM), 100, "seen by Alice at Honored: 1s for Bob")
    H.same(Sold(FM), { "unlimited", 100 }, "the flip rule too")
    H.eq(Unit(FM, "4289"), 100, "seen at Friendly: 1s")
    FM.R().vendorRep = { Bob = { ["Drac Roughcut"] = 7 } }
    H.eq(Unit(FM), 90, "Bob Revered there: 90c")
    H.eq(Unit(FM, "4289"), 90, "and 90c for the one seen at Friendly")
    session.char = "Alice"
    H.eq(Unit(FM), 90, "Alice: as she saw it")
end)

H.test("vendor rep: old lines and Contacts without reaction or seenBy read at their saved price; nothing is rewritten", function()
    local FM, env = Load("Bob")
    local old = "90," .. B(NOW_MINUTES) .. ",Drac Roughcut"
    FM.R().vendorSeen = { ["4289"] = old, ["159"] = "90," .. B(NOW_MINUTES) .. "," }
    FM.R().vendorRep = { Bob = { ["Drac Roughcut"] = 6 } }
    H.eq(Unit(FM, "4289"), 90, "a line of three fields: its saved price")
    H.eq(Unit(FM, "159"), 90, "one without a name too")
    H.eq(FM.R().vendorSeen["4289"], old, "not rewritten")
    -- Contacts without reaction, without seenBy
    Contacts(env, "Alice-Realm", nil, 90)
    H.eq(Unit(FM), 90, "no reaction saved: as saved")
    Contacts(env, nil, 6, 90)
    H.eq(Unit(FM), 90, "no visitor saved: as saved")
    -- a line whose reaction was not known: its saved price for the reputation
    FM.R().vendorSeen[ITEM] = "90," .. B(NOW_MINUTES) .. ",Drac Roughcut,Alice,"
    env.ForeverArtisanContactsDB = nil
    H.eq(Unit(FM), 90, "reaction not known: as saved")
end)

H.test("vendor rep: a secret or nil UnitReaction records nothing and leaves the reaction empty", function()
    local FM, env, session = Load("Bob")
    local SECRET = {}
    local isSecret = FM.IsSecret
    FM.IsSecret = function(v) return v == SECRET or isSecret(v) end
    Open(FM, env, session, "Drac Roughcut", SECRET, { [4289] = 45 })
    H.eq(FM.R().vendorRep, nil, "nothing recorded")
    H.eq(FM.R().vendorSeen["4289"], "45," .. B(NOW_MINUTES) .. ",Drac Roughcut,Bob,", "the line without a reaction")
    Open(FM, env, session, "Drac Roughcut", nil, { [4289] = 45 })
    H.eq(FM.R().vendorRep, nil, "nil: nothing recorded either")
    env.UnitReaction = function() error("no unit") end
    Open(FM, env, session, "Drac Roughcut", 6, { [4289] = 45 })
    H.eq(FM.R().vendorRep, nil, "an error: nothing recorded, no error")
    -- a secret NPC name: the price kept, no reaction for a nameless vendor
    env.UnitReaction = function() return 6 end
    Open(FM, env, session, SECRET, 6, { [4289] = 45 })
    H.eq(FM.R().vendorRep, nil, "no name: nothing to record under")
end)

H.test("vendor rep: opening a vendor builds the sources again only when the reaction changed", function()
    local FM, env, session = Load("Bob")
    Open(FM, env, session, "Innkeeper Allison", 5, {})
    FM.sources = { built = 1 }
    Open(FM, env, session, "Innkeeper Allison", 5, {})
    H.eq(FM.sources ~= nil, true, "the same reaction: the sources stay")
    Open(FM, env, session, "Innkeeper Allison", 6, {})
    H.eq(FM.sources, nil, "Honored now: built again")
end)

H.test("vendor rep: the offer says who saw it at which standing, for the tooltip's Shift note", function()
    local FM, env, session = Load("Bob")
    Contacts(env, "Alice-Realm", 6, 90)
    FM.sources = nil
    local _, offer = FM.VendorUnit(ITEM, false)
    H.eq((FM.VendorPriceNotes(offer)), "seen by Alice at Honored: 10% more for you", "Alice was Honored, Bob not known")
    Contacts(env, "Alice-Realm", 5, 100)
    Open(FM, env, session, "Innkeeper Allison", 6, {})
    FM.sources = nil
    _, offer = FM.VendorUnit(ITEM, false)
    H.eq((FM.VendorPriceNotes(offer)), "seen by Alice at Friendly: 10% less for you (you are Honored)", "the other way")
    Contacts(env, "Alice-Realm", 6, 90)
    FM.sources = nil
    _, offer = FM.VendorUnit(ITEM, false)
    H.eq((FM.VendorPriceNotes(offer)), nil, "both Honored: the price as seen, no note")
end)

H.test("vendor rep: /ffm forget drops a character's reactions and Legacy history, the logged-in one's stay", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "trade/Legacy.lua", "trade/Sources.lua", "scan/Characters.lua" })
    FM.InitializeSavedData()
    local r = FM.R()
    local me = FM.PlayerName()
    r.vendorRep = { Bee = { ["Innkeeper Allison"] = 6 }, [me] = { ["Innkeeper Allison"] = 5 } }
    r.legacy = { Bee = { bartering = { { 100, 2 } } }, [me] = { bartering = { { 100, 1 } } } }
    H.eq(FM.ForgetCharacter("Bee"), true, "forgotten")
    H.eq(r.vendorRep.Bee, nil, "its reactions")
    H.eq(r.legacy.Bee, nil, "its Legacy history")
    H.eq(r.vendorRep[me]["Innkeeper Allison"], 5, "the logged-in character's reactions stay")
    H.eq(r.legacy[me].bartering[1][2], 1, "and its history")
    H.eq(FM.LegacyRankAt("Bee", "bartering", 200), nil, "Bee's rank is not known any more: its prices stay as seen")
end)
