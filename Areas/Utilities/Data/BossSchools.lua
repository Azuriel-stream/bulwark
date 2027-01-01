local ADDON_NAME, NS = ...

-- Which magic school hits the tank on a boss, and how to recognise the boss before the pull (BossGear.lua).
-- school, share: the biggest magic school and its percentage of the damage tanks took. Raids: median of 6-8 public
--   Warcraft Logs kills per boss, 2026-12-31 (workspace: tools/export-wcl-raid-schools.py); dungeons: the author's own
--   combat logs, one or two runs.
-- on = the set of that school is suggested without the player choosing anything (about 40 % and more, raids only).
-- names = what the boss's NPCs are called, where it isn't the encounter's name [ref: Warcraft Logs]. The name decides; the body is for
--   bosses nobody has targeted yet, and for when Marking is off.
-- body = model files (HD files, Rules.Body) [data: creature cache / display ID -> CreatureDisplayInfo -> CreatureModelData]. Raid bosses that share a body are told apart by the kill order: the first one in this list still alive (120 of 120
--   Hyjal logs; only Sylvestris and Anara were swapped in 7 of 116).
-- after = not before that boss is dead. unknown = body not known yet: any boss with an unlisted one is this one, once `after` is dead.
NS.BossSchools = {
    { key = "barrow", instance = 3052,
        { id = 3483, name = "Well of Sorrow", school = "frost", share = 32, body = { 7579236 } },
        { id = 3491, name = "Chillhowl", school = "frost", share = 54, on = true, body = { 126547 } },
        { id = 3489, name = "Khalith the Dreadspinner", school = "nature", share = 10, body = { 124166 }, names = { "Broodweaver Arrax" } },
        { id = 3484, name = "Amethrax", school = "arcane", share = 12, body = { 124957 } },
        { id = 3486, name = "Elder Tangleclaw", school = "fire", share = 5, body = { 7579238 } },
        { id = 3487, name = "Del'lynar Songwood", school = "arcane", share = 35, body = { 974343 } },
        { id = 3485, name = "Ravus and Darlissa", school = "shadow", share = 9, body = { 4382565, 126081 }, names = { "Ravus", "Darlissa" } },
        { id = 3490, name = "Sonya Darkhallow", school = "shadow", share = 53, on = true, body = { 7581814 } },
        { id = 3488, name = "Umbrinoth", school = "fire", share = 49, on = true, unknown = true, after = 3490 },
    },
    { key = "hyjal", instance = 2981,
        { id = 3337, name = "Bandalar", school = "nature", share = 40, on = true, body = { 7581813 }, names = { "Bandalar, Summit Guardian" } },
        { id = 3338, name = "Old Gloomlurker", school = "nature", share = 17, body = { 586057 } },
        { id = 3345, name = "Gharalis the Abyssal", school = "shadow", share = 7, body = { 7579699 } },
        -- A Kathris stands with Gharalis too
        { id = 3346, name = "Kathris the Haunted", school = "shadow", share = 58, on = true, body = { 1252028 }, names = { "Kathris" }, after = 3345 },
        { id = 3344, name = "Ancient of Decay", school = "nature", share = 29, body = { 122895 } },
        { id = 3339, name = "Time-Lost Battalion", school = "fire", share = 26, names = { "Vaelorian", "Basaltus", "Astraea" } },
        { id = 3340, name = "Sylvestris and Stormwraith", school = "nature", share = 5, body = { 921844 }, names = { "Sylvestris Dusksong", "Stormwraith" } },
        { id = 3341, name = "Anara Chillwind", school = "arcane", share = 42, on = true, body = { 921844 } },
        { id = 3342, name = "Elder Minderel", school = "arcane", share = 11, body = { 974343 } },
        { id = 3343, name = "Tracker Stillwind", school = "frost", share = 29, body = { 974343 } },
        -- The four stand with Bandalar too
        { id = 3347, name = "Council of Thorns", school = "arcane", share = 42, on = true, body = { 974343 }, after = 3343,
          names = { "Lady Starsong", "Elder Sendariel", "Mave Whisperwind", "Baelin Ashleaf" } },
        { id = 3348, name = "Nythus the Dreambound", school = "nature", share = 55, on = true, body = { 7581805 } },
        { id = 3349, name = "The Wild King", school = "nature", share = 61, on = true, body = { 974343 }, names = { "Valdrus Blackthorne" } },
    },
    { key = "onyxia", instance = 249,
        { id = 1084, name = "Onyxia", school = "fire", share = 39, on = true, body = { 123465 } },
    },
    -- Recognised by name only, else after a wipe.
    { key = "dungeons",
        { id = 3062, instance = 229, name = "Pyroguard Emberseer", school = "fire", share = 100 },
        { id = 3068, instance = 229, name = "The Beast", school = "fire", share = 50 },
        { id = 344, instance = 429, name = "Hydrospawn", school = "frost", share = 100 },
        { id = 348, instance = 429, name = "Magister Kalendris", school = "shadow", share = 64 },
        { id = 347, instance = 429, name = "Illyanna Ravenoak", school = "arcane", share = 46 },
        { id = 361, instance = 429, name = "Prince Tortheldrin", school = "arcane", share = 42 },
        { id = 2801, instance = 289, name = "Darkmaster Gandling", school = "arcane", share = 93 },
        { id = 2796, instance = 329, name = "Crimson Hammersmith", school = "fire", share = 46 },
        { id = 477, instance = 329, name = "Archivist Galford", school = "fire", share = 70 },
        { id = 479, instance = 329, name = "Baroness Anastari", school = "shadow", share = 100 },
        { id = 481, instance = 329, name = "Maleki the Pallid", school = "shadow", share = 88 },
        { id = 484, instance = 329, name = "Baron Rivendare", school = "shadow", share = 65 },
        { id = 3499, instance = 3001, name = "Ravasaur Hunters", names = { "Tor'Rel", "Izha'Rel" }, school = "fire", share = 67 },
        { id = 3597, instance = 3001, name = "Snowtalon", school = "frost", share = 72 },
        { id = 3505, instance = 3001, name = "Bolt", school = "nature", share = 67 },
    },
}
