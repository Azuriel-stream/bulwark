-- Briefing step 6 (kb/addons/Bulwark-Briefing.md): curated hints, generated into Data/MobAbilities.lua as
-- MK.BriefingHints[map][mob][spellID or "@mechanic"] = { flags, note } from tools/data/briefing-hints.json.
local H = require("mark_helpers")
local RFC, ROL = 389, 2999

local function setup(s)
    H.install(s)
    s.zone = "Ruins of Lordaeron"
    s.env.IsInInstance = function() return true, "party" end
    s.env.GetInstanceInfo = function() return "Ruins of Lordaeron", "party", 1, "Normal", 5, 0, false, ROL, 5, nil, false end
    s.known[72] = true
    s.equipped[17] = "|cffffffff|Hitem:4975::::::::|h[Vigilant Buckler]|h|r"
    s.itemInfo[4975] = { classID = 4, subClassID = 6, equipLoc = "INVTYPE_SHIELD" }
    s.spells[72], s.spells[20800], s.spells[18267] = "Shield Bash", "Immolate", "Curse of Weakness"
    s.spells[17307], s.spells[5568] = "Knockout", "Trample"
end

return function(_, t)
    local sim = t.fresh(setup)
    local env = sim.env
    local MK = env.Bulwark.Marking
    local B, A = MK.Briefing, MK.Abilities
    local hints = MK.BriefingHints

    -- Generated table: shape, and every hinted spell is among its mob's casts (the generator adds missing ones).
    t.ok(type(hints) == "table" and hints[RFC] and hints[ROL], "hints generated for RFC and Ruins of Lordaeron")
    t.eq(hints[RFC]["Jergosh the Invoker"][20800].flags[1], "interrupt", "Jergosh: Immolate interrupt")
    for map, mobs in pairs(hints) do
        for mob, byKey in pairs(mobs) do
            local entry = B.FindEntry(mob, map)
            t.ok(entry ~= nil, "hinted mob has an entry: " .. mob)
            for key, h in pairs(byKey) do
                t.ok(type(h.flags) == "table" and #h.flags > 0, "flags for " .. mob .. " " .. tostring(key))
                local found = false
                for _, s in ipairs(B.EntrySpells(entry)) do if s.id == key then found = true end end
                t.ok(found, "hinted cast listed for " .. mob .. ": " .. tostring(key))
            end
        end
    end

    -- Mechanics: The Baron's Patrol (no spell behind it) shows and posts as a note, next to the note of a real cast.
    local baron = B.FindEntry("The Baron", ROL)
    t.eq(table.concat(baron.mechanics, ","), "@Patrol", "mechanics from the hints")
    local list = B.MobSpells(baron, function(id) return hints[ROL]["The Baron"][id] end)
    local patrol
    for _, item in ipairs(list) do if item.spell.id == "@Patrol" then patrol = item end end
    t.ok(patrol and patrol.prio == "info" and patrol.source == "hint", "Patrol: info from the hint")
    t.eq(A.Describe(patrol.spell), "Patrol: a mechanic to know (curated hint)", "mechanic description")
    t.eq(B.SpellName("@Patrol"), "Patrol", "mechanic name")

    -- In view: The Baron's notes are posted.
    sim.units.nameplate1 = { name = "The Baron", friendly = false, level = 30, tier = "elite", power = "RAGE" }
    sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    sim:Advance(1)
    local lines = B.BuildLines((B.Plan()))
    t.contains(lines, "Knockout %(The Baron%): Knocks the tank away and stuns them for 6 s", "Knockout note posted")
    t.contains(lines, "Patrol %(The Baron%): Patrols: watch his path", "mechanic note posted")
    -- Your override silences a mechanic.
    B.SetOverride("The Baron", "@Patrol", "ignore")
    lines = B.BuildLines((B.Plan()))
    t.eq(table.concat(lines, "\n"):find("Patrol", 1, true), nil, "ignored mechanic not posted")
    t.contains(lines, "Knockout %(The Baron%)", "the other one still is")
    B.SetOverride("The Baron", "@Patrol", nil)

    -- Ruins of Lordaeron (recorded combat log): the two events are waves, Rath'mael burns, Bjork's shield isn't to be purged.
    local function rol(name)
        local entry = B.FindEntry(name, ROL)
        return B.BuildLines({ { name = name, count = 1, boss = true,
            spells = B.MobSpells(entry, function(id) return hints[ROL][name][id] end) } })
    end
    sim.spells[13376], sim.spells[1301635], sim.spells[14099] = "Fire Shield", "Anti-Magic Shield", "Mighty Blow"
    t.contains(rol("Viktor the Vile"), "Grim Campfire %(Viktor the Vile%): Five waves of undead", "Viktor's waves")
    t.contains(rol("The Abandoned"), "Statue waves %(The Abandoned%): Three waves of undead", "statue waves")
    t.contains(rol("Rath'mael"), "Fire Shield %(Rath'mael%): Burns everyone near him", "Fire Shield note")
    t.contains(rol("Bjork"), "Anti%-Magic Shield %(Bjork%): Immune to spells for 3 s", "Bjork's shield: hold spells")
    t.eq(hints[ROL]["Bjork"][1301635].flags[1], "important", "no purge flag on a magic immunity")
    t.eq(hints[ROL]["Bjork"]["@Knockback"], nil, "Knockback is Mighty Blow, listed once")

    -- Jergosh alone (RFC): the hint makes Immolate a must the tank takes; the curse note follows.
    local jergosh = B.FindEntry("Jergosh the Invoker", RFC)
    local mobs = { { name = "Jergosh the Invoker", count = 1, boss = true,
                     spells = B.MobSpells(jergosh, function(id) return hints[RFC]["Jergosh the Invoker"][id] end) } }
    B.Assign(mobs, { { short = "Tankard", tank = true, kit = B.KitFor("WARRIOR", 20, { known = function(ids) return ids[1] == 72 end, shield = true }) } })
    lines = B.BuildLines(mobs)
    t.eq(lines[1], "[Bulwark] Interrupt: Jergosh the Invoker: Immolate -> Tankard (Shield Bash)", "hinted must")
    t.eq(lines[2], "[Bulwark] Note: Curse of Weakness (Jergosh the Invoker): Curse on the tank: remove it.", "hint note")

    -- Blackmaw Hold (from a recorded combat log): boss mechanics are noted, and a note doesn't cost a mob its other lines.
    local BMH = 2974
    local function brief(name)
        local entry = B.FindEntry(name, BMH)
        local one = { { name = name, count = 1, boss = entry.boss == true,
                        spells = B.MobSpells(entry, function(id) return hints[BMH][name][id] end) } }
        B.Assign(one, { { short = "Priesty", class = "PRIEST", level = 60, kit = B.KitFor("PRIEST", 60) } })
        return B.BuildLines(one), one[1].spells
    end
    t.contains(brief("Bonesnout the Unbroken"), "Legashi Ritualists %(Bonesnout the Unbroken%): Each one near him", "Bonesnout note")
    t.contains(brief("Blackmaw Behemoth"), "Kill Clawbert first %(Blackmaw Behemoth%): Clawbert keeps healing", "Behemoth note")
    t.contains(brief("Unbound Spirit"), "Profane Totems %(Unbound Spirit%): It takes no damage", "Unbound Spirit note")
    local grizzly, casts = brief("Bloated Grizzly")
    t.contains(grizzly, "Death explosion %(Bloated Grizzly%): Explodes as it dies", "Bloated Grizzly note")
    local disease
    for _, item in ipairs(casts) do if item.spell.id == 1302497 then disease = item.prio end end
    t.eq(disease, "dispel", "Corpse Explosion's disease is still one to remove")

    -- Blackmaw Hold, second run (2027-01-01): Withermaw's fear, and one cast under 19 names.
    sim.spells[1242884], sim.spells[1244981], sim.spells[29626] = "Intimidating Roar", "Lightning Bolt", "Shadowbolt"
    t.contains(brief("Withermaw"), "Intimidating Roar %(Withermaw%): Fears everyone for up to 8 s", "Withermaw note")
    for name, cast in pairs({ ["Clawbert"] = "Lightning Bolt", ["Impaan the Imprisoner"] = "Shadowbolt" }) do
        local one = { { name = name, count = 1, spells = B.MobSpells(B.FindEntry(name, BMH), function(id) return hints[BMH][name][id] end) } }
        B.Assign(one, { { short = "Tankard", tank = true, kit = B.KitFor("WARRIOR", 60, { known = function(ids) return ids[1] == 72 end, shield = true }) } })
        local out = B.BuildLines(one)
        t.eq(out[1], "[Bulwark] Interrupt: " .. name .. ": " .. cast .. " -> Tankard (Shield Bash)", name .. ": someone is assigned")
        t.eq(#out, 1, name .. ": one line, no list of names")
    end
    t.eq(A.SameCast(1243071), 29626, "Impossible Shadowbolt = Shadowbolt, a name never listed before")
    t.eq(A.SameCast(1244981), 1244981, "other spells stay")
    local bolts, mine = 0, MK.MobAbilities[BMH]["Impaan the Imprisoner"]
    for _, s in ipairs(A.Spells(mine)) do if s.id == 29626 then bolts = bolts + 1; t.ok(s.kicked and s.damage > 0, "kickable, with its damage") end end
    t.eq(bolts, 1, "listed once")
    for _, s in ipairs(A.Spells(mine)) do t.eq(A.SameCast(s.id), s.id, "no variant left in the data") end

    -- Learned in play under its many names: one record; older saved ones are joined when read, the saved data stays.
    MK.db.learnedSpells = { [BMH] = { name = "Blackmaw Hold", mobs = { ["Impaan the Imprisoner"] = {
        [1243070] = { n = 1, how = "kick", at = 5 }, [1243090] = { n = 2, how = "hit", at = 9 } } } } }
    local seen = B.FindEntry("Impaan the Imprisoner", BMH).seen
    t.ok(seen[29626] and seen[29626].n == 3 and seen[29626].how == "kick" and seen[29626].at == 9, "older records joined")
    t.eq(seen[1243070], nil, "not under the old ID")
    t.eq(MK.db.learnedSpells[BMH].mobs["Impaan the Imprisoner"][1243090].n, 2, "saved data unchanged by reading")
    t.eq(#B.FindEntry("Impaan the Imprisoner", BMH), #mine, "no extra casts from learned names")
    t.eq(B.Attribute(1243081, { ["Impaan the Imprisoner"] = {}, ["Withermaw"] = {} }, BMH), "Impaan the Imprisoner", "a kick under any name is his")
    t.eq(B.RecordSeen(BMH, "Blackmaw Hold", "Impaan the Imprisoner", 1243071, "kick"), true, "first record under the shared ID")
    t.eq(B.RecordSeen(BMH, "Blackmaw Hold", "Impaan the Imprisoner", 1243072, "kick"), false, "another name isn't new")
    MK.db.learnedSpells = {}

    -- Stratholme (recorded combat log): boss notes; player attacks the meter credited to a boss that takes over players
    -- (Rend, Cleave, Deep Wound, Seal of Righteousness) and the Riflemen's Shoot are not the bosses' casts.
    local STRAT = 329
    local function strat(name)
        local entry = B.FindEntry(name, STRAT)
        return B.BuildLines({ { name = name, count = 1, boss = true,
            spells = B.MobSpells(entry, function(id) return hints[STRAT][name][id] end) } })
    end
    sim.spells[17244] = "Possess"
    t.contains(strat("Baroness Anastari"), "Possess %(Baroness Anastari%): Takes over a player", "Possess note")
    t.contains(strat("Baron Rivendare"), "Raise Dead %(Baron Rivendare%): Raises 6 skeletons", "Raise Dead note")
    t.contains(strat("Grand Crusader Dathrohan"), "Balnazzar %(Grand Crusader Dathrohan%): Below 40%% he turns", "Balnazzar note")
    local function casts329(name)
        local ids = {}
        for _, s in ipairs(A.Spells(MK.MobAbilities[STRAT][name])) do ids[s.id] = s end
        return ids
    end
    local baroness = casts329("Baroness Anastari")
    for _, id in ipairs({ 11574, 20569, 25737, 412613 }) do t.eq(baroness[id], nil, "a player's attack isn't hers: " .. id) end
    t.ok(baroness[16565] and baroness[17244], "her own casts are kept")
    t.eq(casts329("Cannon Master Willey")[17353], nil, "Shoot isn't Willey's")
    t.ok(casts329("Crimson Rifleman")[17353], "Shoot is the Rifleman's")
    t.ok(casts329("Skul")[16799].kicked, "Skul's Frostbolt was interrupted")

    -- Dire Maul North and West (recorded combat log): boss notes; the summons' own casts are the Doomguard's, not the Warlock's.
    local DM = 429
    local function dm(name)
        local entry = B.FindEntry(name, DM)
        return B.BuildLines({ { name = name, count = 1, boss = true,
            spells = B.MobSpells(entry, function(id) return hints[DM][name][id] end) } })
    end
    sim.spells[7645], sim.spells[22860], sim.spells[22857], sim.spells[22920] = "Dominate Mind", "Call Reavers", "Retaliation", "Arcane Blast"
    t.contains(dm("Magister Kalendris"), "Dominate Mind %(Magister Kalendris%): Takes over a player for 10 s, the tank too", "Dominate Mind note")
    t.contains(dm("Captain Kromcrush"), "Call Reavers %(Captain Kromcrush%): Calls 2 Gordok Reavers", "Reavers note")
    t.contains(dm("Captain Kromcrush"), "Retaliation %(Captain Kromcrush%): Near the end he strikes back", "Retaliation note")
    t.contains(dm("Immol'thar"), "Highborne Summoners %(Immol'thar%): The Highborne Summoners fight him first", "Summoners note")
    t.contains(dm("Prince Tortheldrin"), "Arcane Blast %(Prince Tortheldrin%): Hits the tank for about 2,300", "Arcane Blast note")
    local function castsDM(name)
        local ids = {}
        for _, s in ipairs(A.Spells(MK.MobAbilities[DM][name])) do ids[s.id] = s end
        return ids
    end
    t.ok(castsDM("Doomguard Minion")[19482] and not castsDM("Gordok Warlock")[19482], "War Stomp is the Doomguard's")
    t.ok(castsDM("Petrified Guardian")[22695].kicked, "the Petrified Guardian's Regrowth was interrupted")
    -- Tendris: his 1 s Grasping Vines can't be stopped (user, 2026-12-28): named, given to nobody.
    local vines = B.FindEntry("Tendris Warpwood", DM)
    sim.spells[22924] = "Grasping Vines"
    t.ok(castsDM("Tendris Warpwood")[22924].unstoppable, "Grasping Vines: nothing stops it")
    local one = { { name = "Tendris Warpwood", count = 1, boss = true, spells = B.MobSpells(vines, function() end) } }
    B.Assign(one, { { short = "Tankard", tank = true, kit = B.KitFor("WARRIOR", 60, { known = function(ids) return ids[1] == 72 end, shield = true }) } })
    local vineText = table.concat(B.BuildLines(one), "\n")
    t.ok(not vineText:find("Tankard", 1, true) and not vineText:find("Grasping Vines", 1, true), "nobody is sent to kick it: " .. vineText)
    t.eq(castsDM("Eldreth Phantasm")[17831].damage, 0, "Call of the Grave's first tick comes after 60 s: no danger")

    -- The Shaper's Terrace and Scholomance (recorded combat log): boss notes, and data for mobs only that log knows.
    local function notes(map, name, id, ability, text)
        sim.spells[id] = ability
        local entry = B.FindEntry(name, map)
        local lines = B.BuildLines({ { name = name, count = 1, boss = entry.boss == true,
            spells = B.MobSpells(entry, function(spell) return hints[map][name][spell] end) } })
        t.contains(lines, ability .. " %(" .. name .. "%): " .. text, name .. " note")
    end
    local SHAPER, SCHOLO = 3001, 289
    notes(SHAPER, "Vitrix", 1312870, "Poison Shock", "Hits a player and everyone within 10 yards")
    notes(SHAPER, "Snowtalon", 1310514, "Howling Blast", "Hits the tank and everyone within 8 yards")
    notes(SHAPER, "Bolt", 15588, "Thunderclap", "Hits everyone within 10 yards")
    notes(SHAPER, "Venomridge", 1310365, "Poison Bolt Volley", "Hits the whole group for about 1,200, then the poison does about 1,750 more")
    notes(SHAPER, "Titanosaur", 1294313, "Terrifying Roar", "Fears everyone for 5 s, about 16 to 19 s into the fight")
    notes(SHAPER, "Tor'Rel", 1287756, "Fiery Talons", "Stacks on the tank")
    notes(SCHOLO, "Darkmaster Gandling", 17950, "Shadow Portal", "Sends one player alone")
    notes(SCHOLO, "Doctor Theolen Krastinov", 8269, "Enrage", "Enrages at half health")
    -- Upper Blackrock Spire (recorded combat log, 2026-12-29).
    local BRS = 229
    notes(BRS, "Pyroguard Emberseer", 16079, "Fire Nova", "Hits everyone near him for about 2,000")
    notes(BRS, "Warchief Rend Blackhand", 13736, "Whirlwind", "Hits everyone near him for up to 2,000")
    notes(BRS, "Warchief Rend Blackhand", "@Arena waves", "Arena waves", "Seven waves about 70 s apart, then Gyth")
    notes(BRS, "The Beast", 16785, "Flamebreak", "Hits everyone near him for about 1,900")
    notes(BRS, "General Drakkisath", 16805, "Conflagration", "Takes the tank out for 10 s")
    -- Lower Blackrock Spire (recorded combat log, 2026-12-30).
    notes(BRS, "Mother Smolderweb", 16104, "Crystallize", "Stuns everyone in front of her for 6 s")
    notes(BRS, "Halycon", "@Gizrul the Slavener", "Gizrul the Slavener", "Gizrul the Slavener attacks about 5 s after")
    notes(BRS, "Overlord Wyrmthalak", "@Adds", "Adds", "Two adds join at about 70%% health")
    notes(BRS, "War Master Voone", 16075, "Throw Axe", "Hits the tank for up to 1,300")
    t.eq(MK.MobAbilities[BRS]["Lord Victor Nefarius"], nil, "Nefarius only watches: a log doesn't bring him back")
    -- The Barrow Deeps (recorded combat log, 2026-12-29): a raid. The statues and the Avatar aren't there before the pull, so
    -- all five notes are Sonya's; nobody was seen interrupting her, so nobody is assigned.
    local BARROW, SONYA = 3052, "Sonya Darkhallow"
    t.eq(MK.MobAbilityInstances[BARROW], "The Barrow Deeps", "the raid has its name")
    notes(BARROW, SONYA, "@Mark of the Raven", "Mark of the Raven", "Each statue beams one of the 3 players farthest from it")
    notes(BARROW, SONYA, 1292387, "Shadow Strike", "Cuts the tank's armor by 95%%")
    notes(BARROW, SONYA, 1292396, "Fan of Knives", "She jumps to a player far from her")
    notes(BARROW, SONYA, 1305053, "Shadow Barrage", "Three times, 6 s apart")
    notes(BARROW, SONYA, "@Avatar of Vengeance", "Avatar of Vengeance", "At about 22%%")
    local sonya = { { name = SONYA, count = 1, boss = true,
        spells = B.MobSpells(B.FindEntry(SONYA, BARROW), function(id) return hints[BARROW][SONYA][id] end) } }
    B.Assign(sonya, { { short = "Tankard", tank = true, kit = B.KitFor("WARRIOR", 60, { known = function(ids) return ids[1] == 72 end, shield = true }) } })
    local sonyaLines = B.BuildLines(sonya)
    for _, l in ipairs(sonyaLines) do
        t.ok(l:find("^%[Bulwark%] Note: ") or not l:find("^%[Bulwark%]"), "Sonya: notes only: " .. l)
        t.ok(#l <= 255, "fits a chat line: " .. #l)
    end
    -- Ordinary mob, but nobody can finish it with weapons (user's exception to "no notes for trash", 2026-12-28).
    local occultist = { { name = "Scholomance Occultist", count = 2, boss = false,
        spells = B.MobSpells(B.FindEntry("Scholomance Occultist", SCHOLO), function(id) return hints[SCHOLO]["Scholomance Occultist"][id] end) } }
    t.contains(B.BuildLines(occultist), "Dark Shade %(Scholomance Occultist%): At low health it turns", "Occultist note")
    t.ok(MK.MobMelee[SHAPER]["Tor'Rel"] > MK.MobMelee[SHAPER]["Izha'Rel"], "melee strength from the log")
    t.eq(MK.MobHealth[SHAPER]["Ravasaur Juvenile"], 1.7, "health from the log: the client's cache doesn't have it")
    t.ok(MK.MobHealth[ROL]["Broodwidow"], "a mob the client dropped from its cache stays known")

    -- Page: mechanic rows with the hint's note as the grey placeholder.
    local rows = B.AbilityRows(ROL)
    local row
    for _, r in ipairs(rows) do if r.spell and r.spell.id == "@Patrol" then row = r end end
    t.ok(row and row.auto == "info" and row.autoSource == "hint" and row.hintNote:find("^Patrols"), "Patrol row on the page")
    local page = H.page(sim, "briefing")
    page.instance = ROL
    page:refresh()
    local shown
    for _ = 1, 10 do
        for _, r in ipairs(page.rows) do
            if r:IsShown() and r.spellBtn:IsShown() and r.spell:GetText() == "Patrol" then shown = r end
        end
        if shown then break end
        page.nextPage:Click()
    end
    t.ok(shown, "Patrol listed on the page")
    t.contains({ shown.note.placeholder:GetText() }, "^hint: Patrols", "hint note shown in grey")
    t.eq(#sim.errors, 0, "no Lua errors")
end
