-- Briefing step 5 (kb/addons/Bulwark-Briefing.md): casts seen in play, from the damage meter after each fight.
-- DamageTaken rows name the enemy; Interrupts rows only give the stopped spell, pinned to a mob when the pull allows.
local H = require("mark_helpers")
local RFC = 389
local GUID_ME, GUID_LUMEN = "Player-1-00000001", "Player-1-00000002"

return function(_, t)
    local enemies, spells = {}, {}   -- meter content of the fight that just ended
    local sim = t.fresh(function(s)
        H.install(s)
        s.zone = "Ragefire Chasm"
        s.env.IsInInstance = function() return true, "party" end
        s.env.GetInstanceInfo = function() return "Ragefire Chasm", "party", 1, "Normal", 5, 0, false, RFC, 5, nil, false end
        s.env.C_DamageMeter = {
            GetCombatSessionFromType = function(_, meterType)
                if s.inCombat then error("secret in combat") end
                return { combatSources = meterType == 10 and enemies or {} }
            end,
            GetCombatSessionSourceFromType = function(_, meterType, guid)
                if s.inCombat then error("secret in combat") end
                return { combatSpells = (spells[meterType] or {})[guid] or {} }
            end,
        }
    end)
    local env = sim.env
    env.Enum.DamageMeterSessionType = env.Enum.DamageMeterSessionType or { Overall = 0, Current = 1 }
    env.Enum.DamageMeterType = env.Enum.DamageMeterType or { DamageDone = 0, Interrupts = 5, DamageTaken = 7, EnemyDamageTaken = 10 }
    local MK = env.Bulwark.Marking
    local B = MK.Briefing
    sim.spells[9532], sim.spells[11986], sim.spells[20791] = "Lightning Bolt", "Healing Wave", "Shadow Bolt"
    sim.spells[99001], sim.spells[99002] = "Mystery Mend", "Puzzling Bolt"
    sim.spells[99003], sim.spells[99004] = "Grunt Smash", "Shadow Hex"

    local function hit(id, mob) return { spellID = id, combatSpellDetails = { unitName = mob, isMob = true } } end
    local function kick(id) return { spellID = id, combatSpellDetails = { unitName = "", isMob = false } } end
    local function fight()
        sim:EnterCombat()
        sim:Fire("PLAYER_REGEN_DISABLED")
        sim:LeaveCombat()
        sim:Fire("PLAYER_REGEN_ENABLED")
        sim:Advance(3)
    end
    local function rec(inst, mob, id)
        local m = B.LearnedMobs(inst)[mob]
        return m and m[id]
    end

    -- 1. RFC: Shaman + Trogg. I take Lightning Bolt (known) and Strike, I kick Healing Wave (known, Shaman's);
    --    Lumen kicks an unknown spell: the Shaman is the only caster in the pull.
    enemies = { { name = "Ragefire Shaman", classFilename = "PALADIN", classification = "elite", sourceCreatureID = 11319 },
                { name = "Ragefire Trogg", classFilename = "WARRIOR", classification = "elite", sourceCreatureID = 11318 },
                -- A mind-controlled paladin (hostile, no creature ID): not a second caster in the pull.
                { name = "Dragon Thunder", classFilename = "PALADIN", classification = "normal" },
                { name = "Tankard", isLocalPlayer = true, classFilename = "WARRIOR" } }
    spells = {
        [7] = { [GUID_ME] = { hit(9532, "Ragefire Shaman"), hit(11976, "Ragefire Trogg"), hit(6603, "Ragefire Trogg") } },
        [5] = { [GUID_ME] = { kick(11986) }, [GUID_LUMEN] = { kick(99001) } },
    }
    fight()
    t.ok(rec(RFC, "Ragefire Shaman", 9532) and rec(RFC, "Ragefire Shaman", 9532).how == "hit", "Lightning Bolt seen (hit)")
    t.ok(rec(RFC, "Ragefire Trogg", 11976), "Strike seen")
    t.eq(rec(RFC, "Ragefire Trogg", 6603), nil, "melee swings not recorded")
    t.ok(rec(RFC, "Ragefire Shaman", 11986) and rec(RFC, "Ragefire Shaman", 11986).how == "kick",
        "kicked Healing Wave pinned to the Shaman (the only mob that casts it)")
    t.ok(rec(RFC, "Ragefire Shaman", 99001), "unknown kicked spell pinned to the only caster in the pull")
    local entry = B.FindEntry("Ragefire Shaman", RFC)
    local new
    for _, s in ipairs(MK.Abilities.Spells(entry)) do if s.id == 99001 then new = s end end
    t.ok(new and new.kind == "cast" and new.trigger == "seen", "new spell joins the Shaman's casts")
    t.eq(B.DefaultPriority(new), "should", "interrupted in play: should by default")
    t.ok(entry.seen[9532] ~= nil, "known spell marked seen")
    t.eq(#MK.Abilities.Spells(entry), 3, "data spells kept, the new one added once")

    -- Same fight again: counts go up, nothing new.
    t.eq(B.ReadMeter(), 0, "re-read: nothing new")
    t.eq(rec(RFC, "Ragefire Shaman", 9532).n, 3, "seen count grows (fight + 2 reads)")

    -- 2. Two casters in the pull: an unknown kick stays unattributed; a known one still lands.
    enemies = { { name = "Searing Blade Cultist", classFilename = "PALADIN", sourceCreatureID = 11322 },
               { name = "Searing Blade Warlock", classFilename = "MAGE", sourceCreatureID = 11324 } }
    spells = { [5] = { [GUID_ME] = { kick(99002), kick(20791) } } }
    fight()
    t.eq(rec(RFC, "Searing Blade Cultist", 99002), nil, "ambiguous: not given to the Cultist")
    t.eq(rec(RFC, "Searing Blade Warlock", 99002), nil, "nor to the Warlock")
    t.ok(rec(RFC, "Searing Blade Warlock", 20791), "Shadow Bolt: only the Warlock casts it")

    -- 3. A dungeon without data (fictional: every Forever dungeon has data since the Warcraft Logs merge) fills from play.
    local NODATA = 9999
    MK.Plates.instanceID = NODATA
    env.GetInstanceInfo = function() return "Test Dungeon", "party", 1, "Normal", 5, 0, false, NODATA, 5, nil, false end
    enemies = { { name = "Test Grunt", classFilename = "WARRIOR", sourceCreatureID = 1 },
               { name = "Test Shaman", classFilename = "MAGE", sourceCreatureID = 2 } }
    spells = { [7] = { [GUID_ME] = { hit(99003, "Test Grunt") } }, [5] = { [GUID_LUMEN] = { kick(99004) } } }
    fight()
    t.ok(rec(NODATA, "Test Grunt", 99003), "no data: hit recorded")
    t.ok(rec(NODATA, "Test Shaman", 99004), "no data: kick pinned to the only caster")
    t.eq(B.LearnedInstances()[NODATA], "Test Dungeon", "instance name kept")
    local rows = B.AbilityRows(NODATA)
    t.ok(#rows == 4 and rows[1].mob == "Test Grunt" and rows[3].mob == "Test Shaman", "page rows for learned mobs")
    t.ok(rows[4].seen and rows[4].auto == "should", "Shadow Hex: seen, should")
    t.eq(rows[2].auto, "ignore", "Grunt Smash (instant hit): ignore")
    -- In the briefing: a Test Shaman in view brings Shadow Hex under best effort.
    sim.units.nameplate1 = { name = "Test Shaman", friendly = false, level = 30, tier = "elite", power = "MANA" }
    sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    sim:Advance(1)
    MK.Plates.instanceID = NODATA
    local lines = B.BuildLines((B.Plan()))
    t.eq(lines[1], "[Bulwark] Best effort: Shadow Hex", "learned cast briefed")

    -- 3b. A summoned creature's hit is listed under its owner, with the creature in creatureName (Alcaz Prison:
    --     the Conjurer got its servitors' bolts): credit the creature. "Unknown" (unresolved name) is never a mob.
    local function petHit(id, owner, creature)
        local row = hit(id, owner)
        row.creatureName = creature
        return row
    end
    local PETS = 9998   -- its own dungeon, so the page checks below keep their rows
    MK.Plates.instanceID = PETS
    enemies = { { name = "Test Conjurer", classFilename = "MAGE", sourceCreatureID = 3 },
               { name = "Test Servitor", classFilename = "MAGE", sourceCreatureID = 4 },
               { name = "Unknown", classFilename = "MAGE", sourceCreatureID = 5 } }
    spells = { [7] = { [GUID_ME] = { petHit(99002, "Test Conjurer", "Test Servitor"), petHit(99003, "Test Conjurer", ""),
                                     hit(99001, "Unknown") } } }
    fight()
    t.ok(rec(PETS, "Test Servitor", 99002), "pet's spell credited to the creature")
    t.eq(rec(PETS, "Test Conjurer", 99002), nil, "not to its owner")
    t.ok(rec(PETS, "Test Conjurer", 99003), "empty creatureName: the owner's own spell")
    t.eq(B.LearnedMobs(PETS)["Unknown"], nil, "an Unknown mob is not recorded")
    MK.Plates.instanceID = NODATA

    -- 3c. Wrong attackers (Stratholme combat log, 2026-12-26). A player the Baroness took over: their attacks are listed under
    --     her. A Rifleman's Shoot is listed under Cannon Master Willey, who summoned it, without a creatureName.
    local STRAT = 329
    MK.Plates.instanceID = STRAT
    enemies = { { name = "Baroness Anastari", classFilename = "PALADIN", sourceCreatureID = 10436 },
               { name = "Cannon Master Willey", classFilename = "WARRIOR", sourceCreatureID = 10997 },
               { name = "Forever Charmer", classFilename = "MAGE", sourceCreatureID = 6 } }
    spells = {
        [0] = { [GUID_LUMEN] = { { spellID = 99010 } } },   -- DamageDone: Lumen's own attack
        [7] = { [GUID_ME] = { hit(2643, "Baroness Anastari"), hit(16565, "Baroness Anastari"), hit(17353, "Cannon Master Willey"),
                              hit(15615, "Cannon Master Willey"), hit(99011, "Cannon Master Willey"),
                              hit(99010, "Forever Charmer"), hit(99012, "Forever Charmer") } },
    }
    fight()
    t.eq(rec(STRAT, "Baroness Anastari", 2643), nil, "Multi-Shot isn't the Baroness's")
    t.ok(rec(STRAT, "Baroness Anastari", 16565), "her Banshee Wail is still seen")
    t.eq(rec(STRAT, "Cannon Master Willey", 17353), nil, "the Riflemen's Shoot isn't Willey's")
    t.ok(rec(STRAT, "Cannon Master Willey", 15615), "his own Pistol Shot is")
    t.ok(rec(STRAT, "Cannon Master Willey", 99011), "a spell no other mob has can still be learned for a summoner")
    t.eq(rec(STRAT, "Forever Charmer", 99010), nil, "a mob without data: the group's own attack isn't learned")
    t.ok(rec(STRAT, "Forever Charmer", 99012), "its own spell is")
    -- Saved by an earlier version: hidden, not deleted. A kick always counts.
    B.RecordSeen(STRAT, "Stratholme", "Baroness Anastari", 2643, "hit")
    B.RecordSeen(STRAT, "Stratholme", "Baroness Anastari", 99013, "kick")
    local her = B.FindEntry("Baroness Anastari", STRAT)
    local ids = {}
    for _, s in ipairs(MK.Abilities.Spells(her)) do ids[s.id] = true end
    t.ok(not ids[2643] and not her.seen[2643], "old wrong cast not listed")
    t.ok(ids[99013], "an interrupted one is")
    t.ok(rec(STRAT, "Baroness Anastari", 2643), "but still saved")
    B.LearnedMobs(STRAT)["Baroness Anastari"] = nil
    MK.db.learnedSpells[STRAT] = nil
    MK.Plates.instanceID = NODATA

    -- 4. Guards: open world, combat.
    MK.Plates.inInstance = false
    t.eq(B.ReadMeter(), 0, "open world: not read")
    MK.Plates.inInstance = true
    sim:EnterCombat()
    t.eq(B.ReadMeter(), 0, "in combat: not read")
    sim:LeaveCombat()

    -- 5. Page: the learned dungeon is offered; seen spells carry the mark.
    local page = H.page(sim, "briefing")
    page.instance, page.all = NODATA, true
    page:refresh()
    t.contains({ page.zoneDrop.label:GetText() }, "Test Dungeon", "learned dungeon in the picker")
    t.contains({ page.rows[4].spell:GetText() }, "ReadyCheck%-Ready", "seen mark on Shadow Hex")
    t.eq(#sim.errors, 0, "no Lua errors")
end
