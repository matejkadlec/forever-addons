local _, ns = ...

-- What the PvP vendors ask (FRV-677), written by hand: the client's tables do not tell which reward has which price.
-- One price per kind and slot, the same for every class and both factions. Seen in game at the Alliance vendors on a
-- hunter (2026-12-15); that the other classes and the Horde pay the same is from other players' records. So each is
-- "not confirmed" until this player's vendor showed it (Vendor.lua), and a price seen there counts in its place.
-- honor, marks = { [mark item] = how many }, gold in copper. An epic armor piece has no price of its own: it is the
-- blue piece and its seal

local WARSONG, ARATHI, ALTERAC, DARKSPEAR = 20558, 20559, 20560, 274895

ns.PRICES = {
    armor = {
        head = { honor = 9000, marks = { [ALTERAC] = 15 } },
        shoulder = { honor = 6350, marks = { [ARATHI] = 10 } },
        chest = { honor = 9350, marks = { [ARATHI] = 15 } },
        wrist = { honor = 4500, marks = { [WARSONG] = 10 } },
        hands = { honor = 7500, marks = { [WARSONG] = 10 } },
        waist = { honor = 6000, marks = { [ARATHI] = 10 } },
        legs = { honor = 9000, marks = { [WARSONG] = 15 } },
        feet = { honor = 7500, marks = { [DARKSPEAR] = 10 } }
    },
    seal = {
        head = { honor = 2650 },
        shoulder = { honor = 2250 },
        chest = { honor = 2650 },
        wrist = { honor = 1200 },
        hands = { honor = 2250 },
        waist = { honor = 1500 },
        legs = { honor = 2650 },
        feet = { honor = 1500 }
    },
    accessory = {
        trinket = { honor = 5250, gold = 15000 },
        back = { honor = 4500, marks = { [ARATHI] = 10 } },
        neck = { honor = 7500, marks = { [DARKSPEAR] = 10 } }
    },
    weapon = {
        onehand = { honor = 12000, marks = { [DARKSPEAR] = 10 } },
        mainhand = { honor = 12000, marks = { [DARKSPEAR] = 10 } },
        offhand = { honor = 12000, marks = { [DARKSPEAR] = 10 } },
        twohand = { honor = 22500, marks = { [ALTERAC] = 20 } },
        ranged = { honor = 12000, marks = { [DARKSPEAR] = 10 } },
        shield = { honor = 10500, marks = { [DARKSPEAR] = 10 } },
        held = { honor = 10500, marks = { [DARKSPEAR] = 10 } }
    }
}
