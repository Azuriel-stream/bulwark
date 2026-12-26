-- Briefing: who removes which debuff (flags 1-4 = magic/curse/disease/poison, D = worth telling; kb references.md 5i).
-- Baroness Anastari (Stratholme, 329): her Silence can't be kicked or stunned, but a priest or paladin removes it.
local H = require("mark_helpers")
local STRAT = 329

return function(_, t)
    local sim = t.fresh(function(s) H.install(s) end)
    local MK = sim.env.Bulwark.Marking
    local B, A = MK.Briefing, MK.Abilities
    for id, name in pairs({ [18327] = "Silence", [16867] = "Banshee Curse", [13323] = "Polymorph", [16458] = "Ghoul Plague",
        [72] = "Shield Bash", [853] = "Hammer of Justice", [527] = "Dispel Magic", [4987] = "Cleanse", [1152] = "Purify",
        [475] = "Remove Lesser Curse", [2782] = "Remove Curse", [528] = "Cure Disease", [9672] = "Frostbolt" }) do sim.spells[id] = name end
    local P = A.ParseSpell
    local function knows(set) return function(ids) for _, id in ipairs(ids) do if set[id] then return true end end end end
    local function M(short, class, level) return { short = short, class = class, level = level, kit = B.KitFor(class, level) } end
    local tank = { short = "Tankard", tank = true, class = "WARRIOR", level = 60,
                   kit = B.KitFor("WARRIOR", 60, { known = knows({ [72] = true }), shield = true }) }
    local lumen, aldric, mage = M("Lumen", "PRIEST", 60), M("Aldric", "PALADIN", 60), M("Vex", "MAGE", 60)
    local function Lines(entry, members, name, count)
        local mobs = { { name = name or "Mob", count = count or 1, spells = B.MobSpells(entry) } }
        B.Assign(mobs, members)
        return B.BuildLines(mobs), mobs
    end

    -- 1. Generated data and parsing.
    local anastari = MK.MobAbilities[STRAT]["Baroness Anastari"]
    local silence
    for _, s in ipairs(A.Spells(anastari)) do if s.id == 18327 then silence = s end end
    t.ok(silence.dispel == "Magic" and silence.worthDispel, "data: Silence = magic, worth removing")
    t.eq(B.DefaultPriority(silence), "dispel", "can't be stopped, can be removed = dispel")
    t.ok(A.Describe(silence):find("magic debuff (removed by: ", 1, true) ~= nil, "description: " .. A.Describe(silence))
    t.eq(P("17467;cc;0;combat;1;1;A").dispel, nil, "no type: nobody can remove it")

    -- 2. The line: healer first, a backup because the first one can be silenced too.
    local only = { stun = "no", immune = "logs", "18327;cc;1500;tmpl;0;0;A1D" }
    local lines, mobs = Lines(only, { tank, aldric, lumen }, "Baroness Anastari")
    t.eq(lines[1], "[Bulwark] Dispel: Silence (Baroness Anastari) -> Lumen (Dispel Magic), healer first, backup Aldric (Cleanse)", "who + backup")
    t.eq(#lines, 1, "no Can't interrupt line on top")
    t.ok(B.Worth(mobs), "worth a tile")
    t.eq(Lines(only, { tank, aldric })[1], "[Bulwark] Dispel: Silence (Mob) -> Aldric (Cleanse), healer first", "one dispeller: no backup")
    t.eq(Lines(only, { tank, mage })[1], "[Bulwark] Can't interrupt: Silence (Mob)", "nobody can remove it: the warning")

    -- 3. Class and level.
    local function first(members, dtype) local d = B.Dispellers(members, dtype)[1]; return d and d.short .. " " .. d.spell end
    t.eq(first({ M("Al", "PALADIN", 41) }, "Magic"), nil, "paladin 41: no Cleanse yet")
    t.eq(first({ M("Al", "PALADIN", 41) }, "Poison"), "Al 1152", "paladin 41: Purify for poison")
    t.eq(first({ M("Al", "PALADIN", 42) }, "Disease"), "Al 4987", "paladin 42: Cleanse")
    t.eq(first({ M("Lu", "PRIEST", 60) }, "Curse"), nil, "priests don't remove curses")
    t.eq(first({ mage, M("Dru", "DRUID", 24) }, "Curse"), "Dru 2782", "druid before mage")
    local palTank = M("Shieldy", "PALADIN", 60); palTank.tank = true
    t.eq(first({ palTank, aldric }, "Magic"), "Aldric 4987", "the tank is asked last")

    -- 4. Kickable loss of control: the kicker stops it; without one, it's removed.
    local poly = { "13323;cc;1500;combat;10;10;1D" }
    lines = Lines(poly, { tank, lumen })
    t.ok(#lines == 1 and lines[1]:find("Interrupt: Mob: Polymorph -> Tankard", 1, true), "interrupted: no dispel line")
    lines = Lines(poly, { lumen })
    t.eq(lines[1], "[Bulwark] Best effort: Polymorph", "nobody to kick: best effort")
    t.eq(lines[2], "[Bulwark] Dispel: Polymorph (Mob) -> Lumen (Dispel Magic), healer first", "and removed")
    lines = Lines(poly, { tank, lumen }, "Mob", 2)
    t.ok(lines[#lines]:find("Dispel: Polymorph", 1, true), "two casters, one kicker: removed too")

    -- 5. Other debuffs: only with D (or your choice), no "healer first"; not a reason for a tile.
    local plague = { "16458;dot;0;hit;10;10;3D", "9672;dmg;1000;combat;3;3;1" }
    lines, mobs = Lines(plague, { tank, lumen })
    t.eq(lines[1], "[Bulwark] Dispel: Ghoul Plague (Mob) -> Lumen (Cure Disease)", "disease, plain line")
    t.eq(#lines, 1, "a removable slow without D isn't mentioned")
    t.ok(not B.Worth(mobs), "no tile for it alone")
    t.eq(#Lines(plague, { tank, mage }), 0, "nobody removes diseases: nothing said")
    local list = B.MobSpells(plague, function(id) if id == 9672 then return nil, { prio = "dispel" } end return nil, { prio = "ignore" } end)
    mobs = { { name = "Mob", count = 1, spells = list } }
    B.Assign(mobs, { lumen })
    t.eq(B.BuildLines(mobs)[1], "[Bulwark] Dispel: Frostbolt (Mob) -> Lumen (Dispel Magic)", "your choice: dispel")

    -- 6. One entry per dispeller for several debuffs.
    mobs = { { name = "A", count = 1, spells = B.MobSpells({ "16458;dot;0;hit;1;1;3D" }) }, { name = "B", count = 1, spells = B.MobSpells({ "16458;dot;0;hit;1;1;3D" }) } }
    B.Assign(mobs, { lumen })
    t.eq(B.BuildLines(mobs)[1], "[Bulwark] Dispel: Ghoul Plague (A), Ghoul Plague (B) -> Lumen (Cure Disease)", "grouped")

    -- 7. The page: Silence offers dispel, no must; Magistrate Barthilas (instants only) has nothing left in the short list.
    t.eq(table.concat(B.Choices(silence), " "), "warn dispel info ignore", "choices for Silence")
    local listed = {}
    for _, r in ipairs(B.AbilityRows(STRAT, true)) do listed[r.mob] = true end
    t.ok(listed["Baroness Anastari"] and not listed["Magistrate Barthilas"], "Anastari listed, Barthilas not")
    t.eq(#sim.errors, 0, "no Lua errors")
end
