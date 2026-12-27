-- Pack recognition (Packs.lua: what a mob probably is, by its body and the mobs around it) and CC first (Planner.lua).
local H = require("mark_helpers")
local TEST, BRD = 99230, 230
local BODY, OTHER, THIRD, SOLO = 1, 2, 3, 4   -- made-up models

return function(_, t)
    local sim = t.fresh(function(s) H.install(s) end)
    local MK = sim.env.Bulwark.Marking
    local Packs, Planner, Rules, MobDB = MK.Packs, MK.Planner, MK.Rules, MK.MobDB

    -- "Medic" and "Guard" share a body; Medics stand with Footmen, Guards with Dogs. Rows: type;power;min;max;immune;flags;name.
    MK.InstanceMobs[TEST] = {
        [BODY] = { "H;M;50;54;P;;Medic", "H;M;50;54;;;Guard", "H;M;50;54;;B;Chief" },
        [OTHER] = { "H;R;50;54;;;Footman" }, [THIRD] = { "B;R;50;54;;;Dog" },
        [SOLO] = { "H;M;50;54;;;Twin A", "H;M;50;54;;;Twin B" },
    }
    MK.InstancePacks[TEST] = {
        { "Medic", 20, 1, "3:40" }, { "Guard", 20, 1, "4:40" }, { "Footman", 40, 1, "1:40,3:20" }, { "Dog", 40, 1, "2:40,4:20" },
        { "Chief", 1, 1, "" }, { "Twin A", 10, 1, "" }, { "Twin B", 10, 1, "" },
    }
    MK.MobAbilities[TEST] = {
        ["Medic"] = { cls = 1, rank = 1, "1;heal;2000;allyhp;0;0;KO" },
        ["Twin A"] = { cls = 8, rank = 1, "5;dmg;3000;range;0;0;K;;100" },
        ["Twin B"] = { cls = 8, rank = 1, "5;dmg;3000;range;0;0;K;;300" },
    }
    local function mob(i, model, o)
        o = o or {}
        local r = H.rec("nameplate" .. i, { level = o.level or 52, power = o.power or "MANA", tier = o.tier })
        r.model, r.unitTier, r.learnedName = model, o.tier or "elite", o.learnedName
        return r
    end
    local function foot(i) return mob(i, OTHER, { power = "RAGE" }) end
    local function dog(i) return mob(i, THIRD, { power = "RAGE" }) end
    local function guess(rec, ...) local view = { rec, ... }; return Packs.Guess(view, view, TEST)[rec] end

    -- 1. The neighbours decide.
    local g = guess(mob(1, BODY), foot(2), foot(3), foot(4), foot(5))
    t.eq(g.name, "Medic", "with Footmen: the Medic")
    t.ok(g.sure >= 0.9 and g.role == "HEALER" and g.ctype == "Humanoid" and g.immune == "P", "its role, type and immunities")
    t.eq(guess(mob(1, BODY), dog(2), dog(3), dog(4), dog(5)).name, "Guard", "with Dogs: the Guard")
    g = guess(mob(1, BODY))
    t.eq(g.name, nil, "alone: no name")
    t.eq(g.role, nil, "nor a role (healer or not?)")
    g = guess(mob(1, SOLO))
    t.eq(g.name, nil, "two that always look alike: no name")
    t.eq(g.role, "CASTER", "but both are casters")
    t.ok(g.danger > MK.Abilities.DangerOf("Twin A", TEST) and g.danger < MK.Abilities.DangerOf("Twin B", TEST), "danger between the two")

    -- 2. What it never says.
    t.eq(guess(mob(1, BODY, { learnedName = "Guard" }), foot(2), foot(3), foot(4), foot(5)), nil, "a learned name is never guessed over")
    t.eq(guess(mob(1, BODY, { level = 40 }), foot(2)), nil, "a level the data doesn't have")
    t.eq(guess(mob(1, 77), foot(2)), nil, "an unknown body")
    t.eq(next(Packs.Guess({ mob(1, BODY) }, {}, 12345)), nil, "a dungeon without pack data")
    MK.InstanceMobs[TEST][5] = { "H;M;50;54;;B;Chief" }
    g = guess(mob(1, 5), foot(2))
    t.eq(g.name, nil, "never names a boss")
    t.eq(g.role, nil, "nor gives it a role")
    -- A learned neighbour is exact evidence, whatever its body says.
    local known = mob(2, 77, { learnedName = "Footman" })
    local three = guess(mob(1, BODY), known, mob(3, 77, { learnedName = "Footman" }), mob(4, 77, { learnedName = "Footman" }), mob(5, 77, { learnedName = "Footman" }))
    t.eq(three and three.name, "Medic", "learned neighbours count")

    -- 3. The planner uses it: name entry, then a tuned body entry, then the role.
    local medic = mob(1, BODY)
    medic.guess = { name = "Medic", sure = 0.95, role = "HEALER", ctype = "Humanoid", danger = 0, unkickable = false }
    local function build(recs, zone, o)
        o = o or {}
        return Planner.Build(recs, zone, { ladder = o.ladder or { 8, 7, 6 }, ccSlots = o.cc,
            role = function(r) return r.guess and r.guess.role or Rules.RoleFromPower(r.power) end,
            danger = function(r) return r.dmg or 0 end, unkickable = function(r) return r.unk or false end })
    end
    local function entry(plan, rec) for _, e in ipairs(plan.entries) do if e.rec == rec then return e end end return {} end
    t.eq(entry(build({ medic }), medic).role, "HEALER", "recognised healer")
    t.eq(entry(build({ medic }, { names = { Medic = { choice = "LAST" } } }), medic).choice, "LAST", "your entry for that name")
    t.eq(entry(build({ medic }, { names = { Medic = {} } }), medic).choice, nil, "one on auto")
    medic.learnedName = "Guard"
    t.eq(entry(build({ medic }, { names = { Medic = { choice = "LAST" }, Guard = { choice = "FIRST" } } }), medic).choice, "FIRST", "a learned name wins")

    -- 4. CC first. a = the healer, b and c = melee, c hits harder.
    local mage = { { mark = 5, class = "MAGE", alive = true } }
    local two = { { mark = 5, class = "MAGE", alive = true }, { mark = 4, class = "MAGE", alive = true } }
    local function hum(i, o)
        local r = H.rec("nameplate" .. i, { ctype = "Humanoid", power = o.power, tier = o.tier, level = o.level })
        r.dmg, r.unk, r.pick, r.guess = o.dmg, o.unk, o.pick, o.healer and { role = "HEALER" } or nil
        return r
    end
    local function marks(recs, zone, o)
        local plan, out = build(recs, zone, o), {}
        for _, r in ipairs(recs) do local e = entry(plan, r); out[#out + 1] = (e.icon or 0) .. (e.reason == "cc" and "c" or "") end
        return table.concat(out, " ")
    end
    local a, b, c = hum(1, { healer = true, power = "MANA", dmg = 900 }), hum(2, { dmg = 100 }), hum(3, { dmg = 500 })
    t.eq(marks({ a, b, c }), "8 6 7", "no CC player: tank marks for all, as before")
    t.eq(marks({ a, b, c }, nil, { cc = mage }), "8 7 5c", "the most dangerous is sheeped although tank marks are free; the healer dies")
    t.eq(marks({ a, b, c }, nil, { cc = two }), "8 4c 5c", "two CC players: two controlled")
    t.eq(marks({ b, c }, nil, { cc = two }), "8 5c", "one always stays to be killed")
    t.eq(marks({ c }, nil, { cc = mage }), "8", "a lone mob is killed")
    b.unk = true
    t.eq(marks({ a, b, c }, nil, { cc = mage }), "8 5c 7", "a cast no kick stops comes before danger")
    b.unk = nil
    b.learnedName, c.learnedName = "B", "B"
    t.eq(marks({ a, b, c }, { names = { B = { choice = "FIRST" } } }, { cc = mage }):find("c"), nil, "nothing you set to Kill first is controlled")
    c.pick, b.pick = 1, 2
    t.eq(marks({ a, b, c }, nil, { cc = mage }), "8 7 5c", "the order you selected them in changes nothing")
    c.pick, b.pick = nil, nil
    local a2 = hum(4, { healer = true, power = "MANA", dmg = 0, level = 20 })
    t.eq(marks({ a, a2, c }, nil, { cc = mage, ladder = { 8 } }), "8 0 5c", "a healer the tank marks don't reach doesn't beat the most dangerous")
    t.eq(marks({ a, a2, c }, nil, { cc = mage }), "8 7 5c", "with tank marks for both healers it isn't")
    local late = hum(5, { healer = true, power = "MANA", dmg = 50 }); late.learnedName = "Late"
    t.eq(marks({ late, b, c }, { names = { Late = { choice = "LAST" } } }, { cc = mage, ladder = { 8, 7 } }), "7 8 5c",
        "a healer you put later isn't urgent: the dangerous one is controlled")
    late.dmg = 900
    t.eq(marks({ late, b, c }, { names = { Late = { choice = "LAST" } } }, { cc = mage }):sub(1, 2), "5c", "nor kept from CC when it's the most dangerous")
    t.eq(marks({ a, hum(6, { tier = "normal", dmg = 900 }) }, nil, { cc = mage }), "8 7", "not one that's dead in seconds")
    t.eq(marks({ a, hum(6, { tier = "rare", dmg = 900 }) }, nil, { cc = mage }), "8 7", "nor a rare")
    c.ctype = "Elemental"
    t.eq(marks({ a, b, c }, nil, { cc = mage }), "8 5c 7", "only what the player can control")
    c.ctype = "Humanoid"
    local x, y = hum(7, {}), hum(8, { power = "MANA" })
    t.eq(marks({ x, y, hum(9, {}) }, nil, { cc = mage }), "8 5c 7", "danger unknown: a caster")
    -- The type a guess gives makes a CC legal; its immunities forbid it.
    x.ctype, x.guess = nil, { role = "MELEE", ctype = "Humanoid" }
    t.eq(marks({ a, x }, nil, { cc = mage }), "8 5c", "type by the pack")
    x.guess.immune = "P"
    t.eq(marks({ a, x }, nil, { cc = mage }), "8 7", "immune by the pack")
    t.eq(#sim.errors, 0, "no Lua errors")

    -- 5. In the game: a Blackrock Depths pack, nothing learned. Medic and Officer share a body.
    local raw = {}
    for model, rows in pairs(MK.InstanceMobs[BRD]) do
        for _, v in ipairs(rows) do
            local row = Rules.ParseVariant(v)
            if row and row.name:find("^Anvilrage") then raw[row.name] = raw[row.name] or { model = model, row = row } end
        end
    end
    local pack = { "Anvilrage Medic", "Anvilrage Medic", "Anvilrage Footman", "Anvilrage Soldier", "Anvilrage Officer" }
    sim = t.fresh(function(s)
        H.install(s)
        s.env.IsInInstance = function() return true, "party" end
        s.env.GetInstanceInfo = function() return "Blackrock Depths", "party", 1, "Normal", 5, 0, false, BRD, 5, nil, false end
        local realName = s.env.UnitName
        s.env.UnitName = function(u) if u:find("^nameplate") then return nil end return realName(u) end
        s.units.target = nil
        for i, name in ipairs(pack) do
            local m = raw[name]
            s.units["nameplate" .. i] = { guid = "Creature-0-1-0-1-1-" .. i, friendly = false, tier = "elite", model = m.model,
                level = name:find("Officer") and m.row.hi or m.row.lo, power = m.row.p == "M" and "MANA" or "RAGE" }
        end
    end)
    MK = sim.env.Bulwark.Marking
    MK.Plates.Changed()
    sim:Advance(2)
    local recs = MK.Plates.records
    t.ok(recs.nameplate1 and recs.nameplate1.guess, "plates get a guess")
    t.eq(recs.nameplate1.guess.role, "HEALER", "the Medic is known as a healer before anyone targets it")
    t.eq(recs.nameplate1.learnedName, nil, "nothing is stored as learned")
    -- What the pack says is enough for the order: the Soldier hits hardest, the Medics come before the Footman (healer bonus).
    t.eq(table.concat(MK.Planner.plan.killOrder, " "), "nameplate4 nameplate1 nameplate2 nameplate5 nameplate3", "Soldier, Medics, Officer, Footman")
    t.ok(recs.nameplate1.guess.known and math.abs(recs.nameplate1.guess.health - 3) < 0.5, "danger and health by the pack")
    sim:Slash("/bwk mark plan")
    local said = false
    for _, line in ipairs(sim.output) do if line:find("by its pack (", 1, true) then said = true end end
    t.ok(said, "/bwk mark plan says it's recognised by the pack")
    recs.nameplate3.guess = { name = "Anvilrage Footman", sure = 0.95 }
    recs.nameplate3.dataName = nil
    t.eq(MK.MobDB:Label(recs.nameplate3), "Anvilrage Footman (likely)", "a guessed name is shown as a guess")
    MK.Plates.instanceID = nil
    MK.Packs.Update()
    t.eq(recs.nameplate1.guess, nil, "outside, guesses are gone")
    t.eq(#sim.errors, 0, "no Lua errors in the dungeon")

    -- 6. Ruins of Lordaeron (Forever only): bodies from the client's creature cache, packs from a recorded run.
    local ROL = 2999
    for map, models in pairs(MK.InstanceMobs) do
        for _, rows in pairs(models) do
            for _, v in ipairs(rows) do t.ok(Rules.ParseVariant(v), ("readable row in %d: %s"):format(map, v)) end
        end
    end
    local zone = ROL
    local function rol(i, name, level, power, tier, body)
        for model, rows in pairs(MK.InstanceMobs[zone]) do
            for _, v in ipairs(rows) do
                if Rules.ParseVariant(v).name == name and (not body or body == model) then
                    return mob(i, model, { level = level, power = power, tier = tier })
                end
            end
        end
        error(name .. " isn't in the data of " .. zone)
    end
    local function look(rec, ...) local view = { rec, ... }; return MK.Packs.Guess(view, view, zone)[rec] or {} end
    t.eq(look(rol(1, "Fallen Berserker", 18, "RAGE")).name, "Fallen Berserker", "a body with one elite melee mob at that level")
    t.eq(look(rol(1, "Skeleton", 15, "RAGE", "normal")).name, "Skeleton", "the same body, not elite")
    g = look(rol(1, "Skeletal Mage", 16, "MANA"), rol(2, "Skeletal Soldier", 15, "RAGE"))
    t.eq(g.name, nil, "Mage or Necromancer: not sure")
    t.ok(g.role == "CASTER" and g.ctype == "Undead", "but an undead caster either way")
    g = look(rol(1, "Flesh Golem", 17, "RAGE"))
    t.ok(g.name == nil and g.role == nil, "at 17 it can be The Baron: no name, no role")
    t.eq(Rules.IdentifyFromData(MK.InstanceMobs[ROL][rol(1, "Flesh Golem", 17, "RAGE").model], "RAGE", 17).boss, false, "nor called a boss")
    t.eq(look(rol(1, "Flesh Golem", 16, "RAGE")).name, "Flesh Golem", "at 16 it's the Golem")
    t.eq(Rules.IdentifyFromData(MK.InstanceMobs[ROL][rol(1, "Rath'mael", 20, "MANA").model], "MANA", 20).boss, true, "Rath'mael is a boss before you target him")

    -- 7. Blackmaw Hold: some mobs aren't in the cache, their bodies come from what Bulwark recorded there.
    zone = 2974
    t.eq(look(rol(1, "Blackmaw Devotee", 56, "MANA", "normal")).name, "Blackmaw Devotee", "the furbolg caster that isn't elite")
    g = look(rol(1, "Blackmaw Shaman", 57, "MANA"))
    t.ok(g.name ~= "Blackmaw Devotee", "an elite one isn't a Devotee")
    t.eq(look(rol(1, "Swarming Imp", 55, "MANA", "normal")).name, "Swarming Imp", "the imp that isn't elite")
    t.eq(look(rol(1, "Legashi Slayer", 56, "RAGE")).name, "Legashi Slayer", "the satyr without mana")
    g = look(rol(1, "Blackmaw Thrall", 56, "RAGE"), rol(2, "Blackmaw Headhunter", 56, "RAGE"))
    t.ok(g.name == nil and g.ctype == "Humanoid", "elite furbolgs look alike: only the type")
    t.eq(Rules.IdentifyFromData(MK.InstanceMobs[zone][124118], "MANA", 59).boss, true, "Elder Shaman Bloodmane by his level")

    -- 8. Stratholme: mobs without a spawn in the 1.12 DB. Without them these were "surely" a mob with the same body.
    zone = 329
    t.eq(look(rol(1, "Mindless Undead", 57, "RAGE", "normal", 126570)).name, "Mindless Undead", "not a Ravaged Cadaver")
    t.ok(look(rol(1, "Ravaged Cadaver", 57, "RAGE", "elite", 126570)).name ~= "Mindless Undead", "an elite one isn't surely a Mindless Undead")
    t.eq(#Rules.IdentifyFromData(MK.InstanceMobs[zone][123961], "RAGE", 61).names, 2, "Ramstein or a Venom Belcher")

    -- 9. The other classic dungeons: mobs without a spawn have a body, a mob that casts nothing too, and count as fairly common.
    for map, list in pairs({ [230] = { "Dark Keeper Ofgut", "Watchman Doomgrip", "Gorosh the Dervish", "Anvilrage Patrol" },
        [229] = { "Warchief Rend Blackhand", "Chromatic Whelp" }, [289] = { "Darkmaster Gandling" }, [209] = { "Sandfury Zealot" },
        [109] = { "Atal'alarion" }, [329] = { "Bile Slime", "Mindless Skeleton" } }) do
        zone = map
        for _, name in ipairs(list) do t.ok(rol(1, name, 50, "RAGE"), name) end
    end
    MK.InstanceMobs[TEST] = { [7] = { "H;R;50;54;;;Footman", "H;R;50;50;;;Summoned" } }
    MK.InstancePacks[TEST] = { { "Footman", 40, 1, "" } }
    zone = TEST
    t.eq(look(mob(1, 7, { level = 50, power = "RAGE" })).name, nil, "a mob without a spawn on the same body: not sure")
    zone = 329
    t.eq(#Rules.AtLevel(MK.InstanceMobs[329][125948], "RAGE", 58), 1, "Skeletal Servant at the level it's met, not its old 32")
end
