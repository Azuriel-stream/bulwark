-- Briefing: casts only a stun stops, with your own Concussion Blow (talent, 45 s cooldown) first and the next stunner after it
-- (user 2026-12-26, Stratholme: Crypt Beasts finished 5 of 7 Encasing Webs).
local H = require("mark_helpers")
local STRAT = 329

return function(_, t)
    local sim = t.fresh(function(s) H.install(s) end)
    local MK = sim.env.Bulwark.Marking
    local B = MK.Briefing
    for id, name in pairs({ [4962] = "Encasing Webs", [11986] = "Healing Wave", [72] = "Shield Bash", [12809] = "Concussion Blow",
        [408] = "Kidney Shot", [853] = "Hammer of Justice", [1766] = "Kick" }) do sim.spells[id] = name end
    local function knows(...)
        local set = {}
        for _, id in ipairs({ ... }) do set[id] = true end
        return { shield = true, known = function(ids) for _, id in ipairs(ids) do if set[id] then return true end end return false end }
    end
    local function Member(short, class, own)
        return { short = short, class = class, level = 60, tank = own ~= nil, kit = B.KitFor(class, 60, own), stun = B.KitFor(class, 60, own, "stun") }
    end
    local talented, plain = Member("Tankard", "WARRIOR", knows(72, 12809)), Member("Tankard", "WARRIOR", knows(72))
    local rogue, pally, other = Member("Vex", "ROGUE"), Member("Aldric", "PALADIN"), Member("Bruno", "WARRIOR")

    -- 1. Who has which stun.
    t.ok(talented.kit.id == 72 and talented.stun.id == 12809, "you know it: Shield Bash and Concussion Blow")
    t.eq(plain.stun, nil, "you didn't learn it: no Concussion Blow")
    t.eq(other.stun, nil, "another warrior: never assumed (a talent)")
    t.eq(other.kit.id, 6552, "another warrior still has Pummel")
    t.ok(rogue.kit.id == 1766 and rogue.stun.id == 408, "rogue: Kick, and Kidney Shot as a stun")
    t.eq(B.KitFor("ROGUE", 29, nil, "stun"), nil, "Kidney Shot from level 30")
    t.eq(pally.stun, pally.kit, "a paladin's stun is their interrupt")

    -- 2. Crypt Beast (Stratholme data).
    local entry = MK.MobAbilities[STRAT]["Crypt Beast"]
    local function Brief(members, count, extra)
        local mobs = { { name = "Crypt Beast", count = count or 1, spells = B.MobSpells(entry) } }
        for _, m in ipairs(extra or {}) do mobs[#mobs + 1] = m end
        local left = B.Assign(mobs, members)
        return B.BuildLines(mobs), left, mobs
    end
    local WEBS = "[Bulwark] Interrupt: Crypt Beast: Encasing Webs -> "
    t.eq(Brief({ talented })[1], WEBS .. "Tankard (Concussion Blow)", "you alone")
    t.eq(Brief({ plain })[1], "[Bulwark] Can't interrupt: Encasing Webs (Crypt Beast)", "not learned: not suggested")
    t.eq(Brief({ plain, other })[1], "[Bulwark] Can't interrupt: Encasing Webs (Crypt Beast)", "nor for another warrior")
    t.eq(Brief({ pally, rogue, talented })[1], WEBS .. "Tankard (Concussion Blow), then Vex (Kidney Shot), then Aldric (Hammer of Justice)",
        "you first, then the others by cooldown")
    t.eq(Brief({ plain, rogue })[1], WEBS .. "Vex (Kidney Shot)", "a rogue takes it when you can't")
    local lines, left = Brief({ talented, rogue, pally, Member("Zed", "ROGUE") })
    t.ok(lines[1]:find("then Vex %(Kidney Shot%), then Zed %(Kidney Shot%)$") ~= nil and #left == 2, "2 backups at most: " .. lines[1])
    t.ok(not table.concat(lines, "\n"):find("Can.t interrupt"), "covered: no heads-up: " .. table.concat(lines, " / "))
    t.eq(Brief({ talented, rogue }, 2)[1], "[Bulwark] Interrupt: 2x Crypt Beast: Encasing Webs -> Tankard (Concussion Blow), Vex (Kidney Shot)",
        "two of them: one stunner each")

    -- 3. Your kick stays on the heal; your stun is a second job. A kicker busy elsewhere isn't a backup.
    local function Healer() return { name = "Healer", icon = 8, count = 1, spells = B.MobSpells({ "11986;heal;3000;allyhp;24;24;" }) } end
    lines = Brief({ talented }, 1, { Healer() })
    t.ok(lines[1]:find("{rt8} Healer: Healing Wave -> Tankard (Shield Bash)", 1, true) and lines[1]:find("Encasing Webs -> Tankard (Concussion Blow)", 1, true),
        "both of your jobs: " .. lines[1])
    lines = Brief({ talented, rogue }, 1, { Healer(), Healer() })
    t.ok(lines[1]:find("Vex (Kick)", 1, true) and not lines[1]:find("Kidney", 1, true), "the rogue kicks the second healer: " .. lines[1])

    -- 4. One mob with a kickable and a stun-only cast: two entries, nothing left as a heads-up.
    local mobs = { { name = "Twin", count = 1, spells = B.MobSpells({ "11986;heal;3000;allyhp;24;24;", "4962;cc;2000;range;11;15;N" }) } }
    B.Assign(mobs, { talented, pally })
    lines = B.BuildLines(mobs)
    t.eq(lines[1], "[Bulwark] Interrupt: Twin: Healing Wave -> Tankard (Shield Bash); Twin: Encasing Webs -> Tankard (Concussion Blow), then Aldric (Hammer of Justice)",
        "kick and stuns named apart")
    t.eq(#lines, 1, "no heads-up")

    -- 5. A mob immune to stuns: nobody is asked.
    mobs = { { name = "Rock", count = 1, spells = B.MobSpells({ stun = "no", "4962;cc;2000;range;11;15;N" }) } }
    B.Assign(mobs, { talented, rogue, pally })
    t.eq(B.BuildLines(mobs)[1], "[Bulwark] Can't interrupt: Encasing Webs (Rock)", "immune to stuns: a heads-up")

    -- 6. Roster reads your spellbook.
    local me
    sim.known[72], sim.known[12809] = nil, nil
    for _, m in ipairs(B.Roster()) do if m.tank then me = m end end
    t.eq(me and me.stun, nil, "roster: not learned")
    sim.known[12809] = true
    for _, m in ipairs(B.Roster()) do if m.tank then me = m end end
    t.eq(me and me.stun and me.stun.id, 12809, "roster: learned")
    t.eq(#sim.errors, 0, "no Lua errors")
end
