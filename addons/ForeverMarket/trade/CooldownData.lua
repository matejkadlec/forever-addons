local _, FM = ...

-- Recipe cooldowns (FRV-520), from the WoW: Forever client's own tables (build 1.60.1.71346, read through wago.tools,
-- product wowf): the recipes (SpellEffect Effect 24) of the professions in SkillLineAbility
-- (Alchemy, Blacksmithing, Cooking, Engineering, First Aid, Leatherworking, Tailoring)
-- whose cooldown (SpellCooldowns: RecoveryTime, or CategoryRecoveryTime) is a minute or more, and the use crafts'
-- below.
-- Made by tools/build_cooldowns.py: never edit by hand, run it again after a client patch.
-- [recipe spell ID] = its cooldown in seconds
FM.RECIPE_COOLDOWN = {
    [11479] = 3600,
    [11480] = 3600,
    [17187] = 169200,
    [17559] = 82800,
    [17560] = 82800,
    [17561] = 82800,
    [17562] = 82800,
    [17563] = 82800,
    [17564] = 82800,
    [17565] = 82800,
    [17566] = 82800,
    [18560] = 342000,
    [19566] = 255600,
    [22430] = 7200,
    [25146] = 600,
    [1317279] = 169200,
}

-- The recipes whose cooldown is their spell category's (SpellCategories): a cast of one puts every recipe of the
-- category on cooldown for the cast recipe's time (trade/Cooldowns.lua). [recipe spell ID] = the category
FM.RECIPE_COOLDOWN_GROUP = {
    [17187] = 310,
    [17559] = 310,
    [17560] = 310,
    [17561] = 310,
    [17562] = 310,
    [17563] = 310,
    [17564] = 310,
    [17565] = 310,
    [17566] = 310,
    [22430] = 310,
    [25146] = 310,
    [1317279] = 310,
}

-- The crafts made by using an item (FRV-544), which no profession window lists: the items of these professions
-- whose use makes an item the AH takes from reagents and leaves the item (tools/build_cooldowns.py use_crafts).
-- trade/Sources.lua makes each a craft of its profession. [item ID] = { name, spell = the use's, line = the skill
-- line it asks for, skill = the rank, cast = ms, product, productName, makes, reagents }, the names in English;
-- its cooldown is its spell's in FM.RECIPE_COOLDOWN
FM.USE_CRAFTS = {
    [15846] = { name = "Salt Shaker", spell = 19566, line = 165, skill = 250, cast = 25000,
        product = 15409, productName = "Refined Deeprock Salt", makes = 1,
        reagents = { { id = 8150, n = 1, name = "Deeprock Salt" } } },
}
