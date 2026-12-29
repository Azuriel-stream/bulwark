-- Briefing: casts nobody should be told to stop (kb Bulwark-Briefing.md "Audit: is the kick / stun advice right?").
-- User 2026-12-26 (BRD): the paladin was asked to stun the Anvilrage Officer's Holy Light, cast under Divine Shield.
local H = require("mark_helpers")
local BRD, BRS = 230, 229

return function(_, t)
    local sim = t.fresh(function(s) H.install(s) end)
    local MK = sim.env.Bulwark.Marking
    local B, A = MK.Briefing, MK.Abilities
    for id, name in pairs({ [13952] = "Holy Light", [15586] = "Heal", [15585] = "Prayer of Healing", [15587] = "Mind Blast",
        [14030] = "Hooked Net", [15609] = "Hooked Net", [11820] = "Electrified Net", [16497] = "Stun Bomb", [13951] = "Rebuild",
        [16637] = "Mend Dragon", [15305] = "Chain Lightning", [8994] = "Banish", [1282071] = "Frightening Howl",
        [72] = "Shield Bash", [853] = "Hammer of Justice" }) do sim.spells[id] = name end
    local function Group()
        return { { short = "Tankard", class = "WARRIOR", level = 60, tank = true, kit = B.KIT.WARRIOR[2] },
            { short = "Aldric", class = "PALADIN", level = 60, kit = B.KitFor("PALADIN", 60) } }
    end
    local function Brief(map, names)
        local mobs = {}
        for i, n in ipairs(names) do
            local entry = B.FindEntry(n, map)
            t.ok(entry ~= nil, "data: " .. n)
            mobs[i] = { name = n, count = 1, boss = entry.boss, spells = B.MobSpells(entry) }
        end
        B.Assign(mobs, Group())
        return table.concat(B.BuildLines(mobs), "\n"), mobs
    end
    local function Get(map, mob, id)
        for _, s in ipairs(A.Spells((B.FindEntry(mob, map)))) do if s.id == id then return s end end
    end

    -- 1. The user's pack: the tank keeps the Medic, nobody gets the Officer, and his heal isn't mentioned.
    local text = Brief(BRD, { "Anvilrage Captain", "Anvilrage Footman", "Anvilrage Guardsman", "Anvilrage Medic", "Anvilrage Officer" })
    t.ok(text:find("Interrupt: Anvilrage Medic: Heal, Prayer of Healing -> Tankard (Shield Bash)", 1, true) ~= nil, "tank on the Medic: " .. text)
    t.ok(not text:find("Holy Light", 1, true), "the Officer's heal: nobody can stop it, not mentioned")
    t.ok(text:find("Aldric", 1, true) == nil, "the paladin isn't asked to stun")
    local holy = Get(BRD, "Anvilrage Officer", 13952)
    t.ok(holy.unstoppable and not A.Stoppable(holy) and B.DefaultPriority(holy) == "info", "his Holy Light: nothing stops it")
    t.eq(MK.MobAbilities[BRD]["Anvilrage Officer"].stun, "yes", "the Officer himself is still stunnable")
    t.ok(Get(BRD, "Anvilrage Marshal", 15493).kicked, "the Marshal's Holy Light stays kickable")

    -- 2. Half-second nets: nobody, and no line in chat; still in the full list, never offered as a must.
    for _, m in ipairs({ { BRD, "Anvilrage Warden", 14030 }, { BRD, "Anvilrage Soldier", 14030 }, { BRS, "Scarshield Raider", 14030 },
        { BRS, "Quartermaster Zigris", 15609 }, { 349, "Spirit of Veng", 14030 }, { 3039, "Twilight Outrider", 14030 },
        { 90, "Mechanized Guardian", 11820 } }) do
        local net = Get(m[1], m[2], m[3])
        t.ok(net and net.quick and B.DefaultPriority(net) == "ignore", m[2] .. ": net ignored")
        t.eq(B.Choices(net)[1], "info", m[2] .. ": can't be set to interrupt")
        t.ok(not Brief(m[1], { m[2] }):find("Net", 1, true), m[2] .. ": no net in the message")
    end
    t.ok(Brief(BRS, { "Quartermaster Zigris" }):find("Stun Bomb -> Aldric (Hammer of Justice)", 1, true) ~= nil,
        "Zigris' 2 s Stun Bomb still goes to the stunner")
    t.ok(not A.ParseSpell("1;cc;1000;combat;0;0;N").quick, "a 1 s cast isn't too quick")
    t.ok(not A.ParseSpell("1;cc;500;combat;0;0;").quick, "a kickable short cast isn't touched")
    t.ok(not A.ParseSpell("1;cc;0;combat;0;0;CN").quick, "a channel isn't touched")

    -- 2b. Encage (Upper Blackrock Spire log, 2026-12-29): kick-proof, but any hit on the caster ends it: no stunner is sent.
    sim.spells[16045] = "Encage"
    local encage = Get(BRS, "Blackhand Incarcerator", 16045)
    t.ok(encage and encage.anyhit and encage.nokick and B.DefaultPriority(encage) == "ignore", "Encage ignored")
    t.eq(Brief(BRS, { "Blackhand Incarcerator" }), "", "nothing to say about Incarcerators")
    t.ok(not A.Unkickable("Blackhand Incarcerator", BRS, false), "no reason for a CC mark either")

    -- 3. Channels any hit ends: nobody, no line, also with a logged interrupt (flag K).
    for _, m in ipairs({ { BRD, "Doomforge Craftsman", 13951 }, { BRS, "Blackhand Dragon Handler", 16637 } }) do
        local s = Get(m[1], m[2], m[3])
        t.ok(s and s.anyhit and s.channel and B.DefaultPriority(s) == "ignore", m[2] .. ": ignored")
        t.ok(A.Describe(s):find("any hit stops it", 1, true) ~= nil, "description: " .. A.Describe(s))
        t.eq(Brief(m[1], { m[2] }), "", m[2] .. ": nothing to say")
        t.ok(not A.Stoppable(s) and B.Choices(s)[1] == "info", m[2] .. ": can't be set to interrupt")
    end

    -- 4. Bosses kicks never worked on: no kick, and no stun for Anub'shiah's Banish (her logged stun was immune).
    for _, m in ipairs({ { 129, "Amnennar the Coldbringer" }, { BRD, "Anub'shiah" }, { BRD, "Golem Lord Argelmach" },
        { 289, "Darkmaster Gandling" }, { 289, "Death Knight Darkreaver" } }) do
        local entry = MK.MobAbilities[m[1]][m[2]]
        t.eq(entry.immune, "logs", m[2] .. ": immune to kicks")
        t.eq(entry.stun, "no", m[2] .. ": immune to stuns")
        local out = Brief(m[1], { m[2] })
        t.ok(not out:find("Interrupt:", 1, true) and not out:find("Best effort:", 1, true), m[2] .. ": nobody assigned: " .. out)
    end

    -- 5. What works stays: a 2 s kick-proof howl still takes the stunner.
    local howl = { { name = "Terrorhowl", count = 1, spells = B.MobSpells({ "1282071;cc;2000;wcl;0;0;AN" }) } }
    B.Assign(howl, Group())
    t.eq(howl[1].assigned[1] and howl[1].assigned[1].short, "Aldric", "a normal kick-proof cast goes to the stunner")
    t.eq(#sim.errors, 0, "no errors")
end
