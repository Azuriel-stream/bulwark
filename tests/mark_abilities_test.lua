-- Mob abilities (Areas/Marking/Abilities.lua) over the generated Data/MobAbilities.lua (tools/gen-mob-abilities.ps1).
-- Ragefire Chasm (389) is checked against the 2026-11-15 in-game probe: Healing Wave 11986, Lightning Bolt 9532,
-- Shadow Bolt 20791 and Immolate 20800 are the spells the damage meter showed as interrupted.
local RFC = 389

return function(sim, t)
    local env = sim.env
    local MK = env.Bulwark.Marking
    local A = MK.Abilities
    sim.spells[11986] = "Healing Wave"
    sim.spells[9532] = "Lightning Bolt"
    sim.spells[20791] = "Shadow Bolt"
    sim.spells[12746] = "Summon Voidwalker"

    -- Generated data: present and shaped as the generator documents.
    t.ok(type(MK.MobAbilities) == "table" and MK.MobAbilities[RFC], "RFC in the data")
    t.eq(MK.MobAbilityInstances[RFC], "Ragefire Chasm", "instance name")
    local shaman = MK.MobAbilities[RFC]["Ragefire Shaman"]
    t.ok(shaman and shaman.ids[1] == 11319 and shaman.cls == 2, "Ragefire Shaman entry (creature 11319, paladin class)")
    local function has(entry, id)
        for _, s in ipairs(A.Spells(entry)) do if s.id == id then return s end end
    end
    local hw = has(shaman, 11986)
    t.ok(hw and hw.kind == "heal" and hw.trigger == "allyhp" and hw.cast > 0, "Healing Wave: heal on a hurt ally, cast")
    t.ok(has(shaman, 9532), "Lightning Bolt")
    local warlock = MK.MobAbilities[RFC]["Searing Blade Warlock"]
    t.ok(has(warlock, 20791) and has(warlock, 20791).kind == "dmg", "Warlock: Shadow Bolt")
    t.eq(has(warlock, 12746).trigger, "ooc", "Warlock summons its Voidwalker out of combat")
    t.ok(MK.MobAbilities[RFC]["Jergosh the Invoker"].boss, "Jergosh flagged as encounter boss")
    t.ok(has(MK.MobAbilities[RFC]["Jergosh the Invoker"], 20800), "Jergosh: Immolate")

    -- Forever-only dungeons from Warcraft Logs runs: Ruins of Lordaeron (2999). No wiki data ships (dropped 2026-11-15).
    local ROL = 2999
    t.eq(MK.MobAbilityInstances[ROL], "Ruins of Lordaeron", "Forever-only instance named")
    local rath = MK.MobAbilities[ROL] and MK.MobAbilities[ROL]["Rath'mael"]
    t.ok(rath and rath.wcl and rath.boss and not rath.wiki, "Rath'mael: from the logs, boss")
    local fs = has(rath, 18399)
    t.ok(fs and fs.trigger == "wcl" and fs.cast > 0 and fs.kicked, "Flamestrike: from the logs, cast time from the game's data, interrupted")
    t.eq(A.Describe(fs):find("wcl", 1, true), nil, "no trigger text for wcl spells")
    sim.spells[18399] = "Flamestrike"
    sim:Slash("/bwk mark abilities Rath'mael")
    t.contains(sim.output, "Rath'mael %(Ruins of Lordaeron%)", "Forever mob found by name")
    for _, mobs in pairs(MK.MobAbilities) do
        for name, entry in pairs(mobs) do t.ok(not entry.wiki, "no wiki entries left: " .. name) end
    end

    -- Bosses scripted in the server's C++ code: spells their AI class uses (cmangos/mangos-classic).
    local doan = MK.MobAbilities[189] and MK.MobAbilities[189]["Arcanist Doan"]
    t.ok(doan, "Arcanist Doan (Scarlet Monastery) has data now")
    local poly = has(doan, 13323)
    t.ok(poly and poly.trigger == "script" and poly.kind == "cc", "Polymorph from his script, crowd control")
    t.ok(has(doan, 9433), "Arcane Explosion")
    t.eq(A.Describe(poly):find("script", 1, true), nil, "no trigger text for script spells")

    -- Classic dungeons, logs first: the name on Forever, mobs the 1.12 DB has no casts for, no objects or quest NPCs.
    local strat = MK.MobAbilities[329]
    t.ok(strat["Crimson Conjuror"] and not strat["Risen Conjuror"], "the game's name, not the logs' (Retail's)")
    t.ok(strat["Cannon Master Willey"] and strat["Cannon Master Willey"].boss, "bosses too")
    t.ok(strat["Crimson Conjuror"].stun and #strat["Crimson Conjuror"].ids > 0, "with what the logs know about it")
    t.ok(strat["Ezra Grimm"] and not strat["Fras Siabi"], "a logs' name met in play counts")
    t.ok(strat["Ramstein the Gorger"] and MK.MobAbilities[43]["Mutanus the Devourer"], "bosses only the logs have")
    t.ok(MK.MobAbilities[349]["Sister of Celebrian"] and not MK.MobAbilities[349]["Sister of Celebras"], "a name met in play stays")
    local logs, game = 0, 0      -- names by body, used while names are hidden, must match the ability data's names
    for _, variants in pairs(MK.InstanceMobs[329]) do
        for _, v in ipairs(variants) do
            if v:find("Crimson Conjuror", 1, true) then game = game + 1 elseif v:find("Risen Conjuror", 1, true) then logs = logs + 1 end
        end
    end
    t.ok(logs == 0 and game > 0, "the instance data uses the game's names too")
    t.eq(strat["Ash'ari Crystal"], nil, "objects aren't mobs")
    t.eq(MK.MobAbilities[229]["Acride"], nil, "quest NPCs aren't mobs")

    -- Seen in play (tools/data/learned-abilities.json): Dire Maul East run 2026-12-05.
    local DM = 429
    local pus = MK.MobAbilities[DM] and MK.MobAbilities[DM]["Pusillin"]
    t.ok(pus and pus.wcl and pus.boss and #pus.ids > 0, "Pusillin: not in the 1.12 DB's casts, from the logs, boss, with ID")
    local fb = has(pus, 15228)
    t.ok(fb and fb.trigger == "wcl" and fb.kicked and fb.cast > 0, "Pusillin's Fireball: from the logs, interrupted, cast time")
    local blast = has(pus, 14145)
    sim.spells[14145] = "Fire Blast"
    t.ok(blast and blast.trigger == "seen", "his Fire Blast: only seen in play")
    t.ok(A.Describe(blast):find("seen in play", 1, true), "trigger text for seen spells")
    t.eq(has(pus, 22735), nil, "Spirit of Runn Tum (2-hour aura) filtered out")
    t.ok(has(MK.MobAbilities[DM]["Death Lash"], 16427), "Death Lash: Virulent Poison added to its data entry")
    t.eq(MK.MobAbilities[2994] and MK.MobAbilities[2994]["Zarla Ober"], nil, "Zarla Ober (only Blazeroar's spells) filtered out")
    t.ok(has(MK.MobAbilities[DM]["Fel Lash"], 15230).kicked, "Fel Lash's Arcane Bolt: K from play")

    -- Every spell string in the whole file parses (catches a generator format change).
    local n = 0
    for _, mobs in pairs(MK.MobAbilities) do
        for name, entry in pairs(mobs) do
            -- Mobs only seen in play may lack IDs (Forever-only mobs not in the logs).
            t.ok(type(entry.ids) == "table" and (#entry.ids > 0 or entry.play), "ids for " .. name)
            for _, s in ipairs(entry) do
                local p = A.ParseSpell(s)
                t.ok(p and p.id > 0 and p.kind ~= "" and p.trigger ~= "", "parses: " .. s)
                n = n + 1
            end
        end
    end
    t.ok(n > 1000, "over 1000 spells in the data (got " .. n .. ")")

    -- Parsing details: flags and the trailing argument.
    local p = A.ParseSpell("123;dot;0;hp;5;10;CA;30")
    t.ok(p.channel and p.area and p.arg == 30 and p.rmin == 5 and p.rmax == 10, "flags and arg parsed")
    t.ok(A.Interruptible(p), "channelled = interruptible")
    t.ok(not A.Interruptible(A.ParseSpell("1;dmg;0;combat;1;2;")), "instant = not interruptible")
    t.eq(A.ParseSpell("x;dmg"), nil, "garbage refused")
    local k = A.ParseSpell("20787;dmg;0;wcl;0;0;K")
    t.ok(k.kicked and not k.channel and A.Interruptible(k), "flag K: interrupted in logs or play = interruptible")
    t.ok(A.Describe(k):find("seen interrupting", 1, true) ~= nil, "K shown in the description")

    -- Lookup: case-insensitive; current instance first.
    local entry, real, where = A.Find("ragefire shaman", RFC)
    t.ok(entry == shaman and real == "Ragefire Shaman" and where == RFC, "found by lowercase name")
    t.eq(A.Find("Nobody Special"), nil, "unknown name")
    t.eq(A.Find(""), nil, "empty name")

    -- Description text.
    local text = A.Describe(hw)
    t.ok(text:find("^Healing Wave: heal, 3%.0 s cast, when an ally is hurt, every 24 s") ~= nil, "describe: " .. text)
    t.ok(text:find("interruptible") ~= nil, "Healing Wave marked interruptible")

    -- Command: by name (case kept), by target, nothing to go on, unknown mob.
    sim:Slash("/bwk mark abilities Ragefire Shaman")
    t.contains(sim.output, "Ragefire Shaman %(Ragefire Chasm%): 2 abilities", "header by name")
    t.contains(sim.output, "Healing Wave: heal", "Healing Wave line")
    sim.units.target = { name = "Searing Blade Warlock", friendly = false, level = 14 }
    sim:Slash("/bwk mark abilities")
    t.contains(sim.output, "Searing Blade Warlock %(Ragefire Chasm%)", "target used when no name given")
    t.contains(sim.output, "Summon Voidwalker: summon, instant, out of combat", "Voidwalker line")
    sim.units.target = nil
    sim:Slash("/bwk mark abilities")
    t.contains(sim.output, "Target a mob or give its name", "usage without target or name")
    sim:Slash("/bwk mark abilities Nobody Special")
    t.contains(sim.output, "No ability data for Nobody Special", "unknown mob: no data")

    -- Forever-only dungeons from Warcraft Logs runs (tools/export-wcl-abilities.ps1): Krol'dok Stronghold (3039).
    t.eq(MK.MobAbilityInstances[3039], "Krol'dok Stronghold", "Krol'dok has data")
    local ks = MK.MobAbilities[3039]["Krol'dok Shaman"]
    local bolt = ks and has(ks, 12167)
    t.ok(ks and ks.wcl and bolt and bolt.trigger == "wcl" and bolt.kicked, "Krol'dok Shaman: Lightning Bolt, interrupted in logs")
    t.ok(MK.MobAbilities[3039]["Overlord Mugg"].boss, "boss flag from the logs")
    sim:Slash("/bwk mark abilities Twilight Grunt")
    t.contains(sim.output, "Twilight Grunt %(Krol'dok Stronghold%)", "a Forever-only mob found")
end
