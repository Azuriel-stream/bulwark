-- Boss gear: which boss stands there (boss flag + body + who is dead; names hidden), the tile that puts on its gear set, the one
-- that changes back after the kill, the player's own choices, Prepare's suggestion, the page and the test mode.
local B, M = require("bank_helpers"), require("mark_helpers")
local HYJAL, BARROW, ONYXIA, DM = 2981, 3052, 249, 429

return function(_, t)
    local place = { "raid", HYJAL }
    local sim = t.fresh(function(s)
        M.install(s)
        local realName = s.env.UnitName
        s.env.UnitName = function(u) if u:find("^nameplate") or u == "target" then return nil end return realName(u) end
        s.env.GetInstanceInfo = function() return "Somewhere", place[1], 9, "Normal", 40, 0, false, place[2], 5 end
        s.env.IsInInstance = function() return place[1] ~= "none", place[1] end
        s.units.target = nil
    end)
    local env = sim.env
    local NS = env.Bulwark
    local BG, c = NS.BossGear, env.BulwarkCharDB.bossGear
    local m = B.Install(sim, { bags = 16, bank = 20 })
    local now = 1000000
    env.time = function() return now end
    local lock = {}         -- the raid lock: [encounter ID] = true
    env.C_RaidLocks = { IsEncounterComplete = function(map, id, difficulty)
        t.ok(map == place[2] and difficulty == 9, "raid lock asked for this raid")
        return lock[id] == true
    end }
    local id = 0
    local function Set(name, purpose, school, where)
        id = id + 1
        local helm, chest = m.Item(id * 10 + 1, name .. " Helm"), m.Item(id * 10 + 2, name .. " Chest")
        if where == "worn" then m.Wear(helm, 1); m.Wear(chest, 5) else m.Put(helm, where or 0); m.Put(chest, where or 0) end
        m.Set(id, name, { [1] = helm, [5] = chest })
        local g = NS.GearAudit.Config(name)
        g.purpose, g.school = purpose, school
    end
    Set("Tank", "avoidance", nil, "worn")
    Set("Threat", "threat")
    Set("Green", "resistance", "nature")
    Set("Purple", "resistance", "arcane")
    Set("Dark", "resistance", "shadow", 6)      -- in the bank

    local function See(token, model, boss)
        sim.units[token] = model and { friendly = false, level = -1, boss = boss ~= false, tier = "elite", power = "RAGE", model = model,
                                       guid = "Creature-0-1-0-1-1-" .. model } or nil
        if token == "target" then sim:Fire("PLAYER_TARGET_CHANGED")
        else sim:Fire(model and "NAME_PLATE_UNIT_ADDED" or "NAME_PLATE_UNIT_REMOVED", token) end
        sim:Advance(1)
    end
    -- "wear Green", "back Tank" or "-"
    local function Tile()
        local r = BG:Reminder()
        return r and r.kind .. " " .. r.set.name or "-"
    end
    local function Kill(enc) lock[enc] = true end
    local function Fight(enc, won)
        sim:Fire("ENCOUNTER_START", enc, "x", 9, 20)
        sim:Fire("ENCOUNTER_END", enc, "x", 9, 20, won and 1 or 0, {})
        if won then Kill(enc) end
    end
    local NE_M, NE_F, KATHRIS, NYTHUS = 974343, 921844, 1252028, 7581805

    ---------------------------------------------------------------- one body, one boss
    t.eq(Tile(), "-", "nobody there")
    See("nameplate1", 7581813, false)
    t.eq(Tile(), "-", "that body without the boss flag: trash")
    See("nameplate1", 7581813)
    t.eq(Tile(), "wear Green", "Bandalar: Nature")
    local r = BG:Reminder()
    t.ok(r.detail:find("Bandalar: Nature is about 40%", 1, true) and r.detail:find("Green", 1, true), "says why: " .. r.detail)
    -- What the set does: only what is with you, only for the boss's school
    sim.itemStats[31] = { RESISTANCE3_NAME = 60 }; sim.itemStats[32] = { RESISTANCE3_NAME = 40, RESISTANCE6_NAME = 90 }
    sim.itemStats[12] = { RESISTANCE3_NAME = 10 }
    env.UnitResistance = function() return 15, 15, 15, 0 end        -- 10 from the worn chest, 5 from a buff
    local function Detail() return BG:Reminder().detail end
    t.ok(Detail():find("Green. 105 Nature: about 25% less nature damage from a raid boss.", 1, true), "what it does: " .. Detail())
    local chest = m.sets[3].slots[5]
    local _, _, at = m.Where(chest); m.bags[0][at] = nil; m.Put(chest, 6)
    t.ok(Detail():find(" 75 Nature: about 18% less", 1, true), "the chest is in the bank: the worn one stays on: " .. Detail())
    m.bags[6] = { size = m.bags[6].size }; m.Put(chest, 0)
    for i = 1, 2 do m.Put(m.sets[5].slots[i == 1 and 1 or 5], 6) end
    c.choice[3337] = "Purple"
    t.ok(not Detail():find("raid boss", 1, true), "a set for another school: nothing about it")
    c.choice[3337] = "Threat"
    NS.GearAudit.Config("Threat").school = "nature"
    t.ok(not Detail():find("raid boss", 1, true), "nor for a set that isn't for resistance")
    NS.GearAudit.Config("Threat").school = "fire"
    c.choice[3337] = nil
    sim.itemStats[31], sim.itemStats[32], sim.itemStats[12], env.UnitResistance = nil, nil, nil, nil

    See("nameplate1", nil)
    t.eq(Tile(), "-", "out of view")
    See("target", 7581813)
    t.eq(Tile(), "wear Green", "as target, without a nameplate")
    sim.units.target.dead = true; env.UnitIsDead = function(u) return sim.units[u] and sim.units[u].dead or false end
    sim:Fire("PLAYER_TARGET_CHANGED")
    t.eq(Tile(), "-", "a corpse")
    sim.units.target = nil; sim:Fire("PLAYER_TARGET_CHANGED")

    ---------------------------------------------------------------- one body, several bosses: kill order
    See("nameplate1", NE_M)
    t.eq(Tile(), "-", "Minderel, Tracker, Council or Wild King: Minderel comes first, no set")
    Kill(3342)
    t.eq(Tile(), "-", "Tracker: a borderline boss, nothing suggested")
    Kill(3343)
    t.eq(Tile(), "wear Purple", "Council: Arcane")
    Kill(3347)
    t.eq(Tile(), "wear Green", "The Wild King: Nature")
    Kill(3349)
    t.eq(Tile(), "-", "all of them dead")
    See("nameplate1", NE_F)
    t.eq(Tile(), "-", "Sylvestris first")
    Kill(3340)
    t.eq(Tile(), "wear Purple", "then Anara")
    lock = {}
    -- SD character models (Options): the classic file of the same body
    Kill(3342); Kill(3343); Kill(3347)
    See("nameplate1", 120791)
    t.eq(Tile(), "wear Green", "classic model file")
    lock = {}
    -- Several bosses in view: the first in kill order, unless the target leaves no doubt
    See("nameplate1", NYTHUS); See("nameplate2", NE_F)
    Kill(3340)
    t.eq(Tile(), "wear Purple", "Anara before Nythus")
    See("target", NYTHUS)
    t.eq(Tile(), "wear Green", "Nythus targeted")
    See("target", nil); See("nameplate1", NE_F); See("nameplate2", NYTHUS)
    t.eq(Tile(), "wear Purple", "whichever nameplate came first")
    lock = {}
    See("nameplate1", 7581813); See("nameplate2", nil); See("target", NE_M)
    t.eq(Tile(), "wear Green", "a target that could be several bosses doesn't hide Bandalar")
    See("target", nil); See("nameplate1", nil)
    -- Kathris also stands with Gharalis; her set is in the bank
    c.choice[3346] = "Threat"
    See("nameplate1", KATHRIS)
    t.eq(Tile(), "-", "not her fight yet")
    Kill(3345)
    t.eq(Tile(), "wear Threat", "her own fight, a set I chose")
    c.choice[3346] = "Sold set"
    t.eq(Tile(), "-", "chosen set is gone: the suggestion, but all of it is in the bank")
    t.eq(BG:SetFor(BG.byID[3346]).name, "Dark", "the suggestion")
    c.choice[3346] = nil
    See("nameplate1", nil)
    lock = {}

    ---------------------------------------------------------------- the name beats the body: Marking whispers "%t" to itself
    lock = {}
    -- Targets a nameplate; the whisper comes back with `name`
    local function Target(token, name)
        sim.units.target = sim.units[token]
        sim:Advance(1)
        local n = #sim.chat
        sim:Fire("PLAYER_TARGET_CHANGED"); sim:Advance(1)
        if name then
            t.ok(#sim.chat > n, "asked for the name of " .. name)
            sim:Fire("CHAT_MSG_WHISPER_INFORM", (sim.chat[#sim.chat].msg:gsub("%%t", name)), "Tankard Stoneforge")
        end
        sim:Advance(1)
    end
    env.UnitIsUnit = function(a, b) return sim.units[a] ~= nil and sim.units[a] == sim.units[b] end
    See("nameplate1", NE_M)
    t.eq(Tile(), "-", "not targeted: Minderel by the order")
    Target("nameplate1", "Valdrus Blackthorne")
    t.eq(Tile(), "wear Green", "targeted: The Wild King, whoever is still alive")
    sim.units.target = nil; sim:Fire("PLAYER_TARGET_CHANGED")
    t.eq(Tile(), "wear Green", "his nameplate keeps the name")
    NS.Marking.Plates.records.nameplate1.dead = true
    See("target", nil)
    t.ok(Tile() ~= "wear Green", "not once he's dead")
    See("nameplate1", nil); See("nameplate1", NE_F)
    Target("nameplate1", "Anara Chillwind")
    t.eq(Tile(), "wear Purple", "Anara with Sylvestris alive")
    See("nameplate1", nil); See("nameplate1", NE_F)
    Target("nameplate1", "Shylvestris Dushkshong ...hic!")
    t.eq(BG:Reminder(), nil, "Sylvestris, whispered drunk: no set")
    c.choice[3340] = "Threat"
    t.eq(Tile(), "wear Threat", "still her")
    c.choice[3340] = nil
    See("nameplate1", nil); See("nameplate1", 424242)
    c.choice[3339] = "Threat"
    t.eq(Tile(), "-", "a body nobody knows")
    local queued, queue = 0, NS.AuditScanner.Queue
    Target("nameplate1")
    NS.AuditScanner.Queue = function(...) queued = queued + 1; return queue(...) end
    sim:Fire("CHAT_MSG_WHISPER_INFORM", (sim.chat[#sim.chat].msg:gsub("%%t", "Vaelorian")), "Tankard Stoneforge")
    t.ok(queued > 0, "the tile is updated at once, not at the next round")
    NS.AuditScanner.Queue = queue
    t.eq(Tile(), "wear Threat", "Time-Lost Battalion, by name")
    c.choice[3339] = nil
    See("nameplate1", nil); See("nameplate1", 7581813); See("nameplate2", NE_F)
    Target("nameplate2", "Lady Starsong")
    t.eq(Tile(), "wear Green", "the Council standing with Bandalar: it's his fight")
    for _, id_ in ipairs({ 3337, 3342, 3343 }) do Kill(id_) end
    See("nameplate1", nil)
    t.eq(Tile(), "wear Purple", "their own fight")
    See("nameplate2", nil); See("nameplate1", 7581805)
    Target("nameplate1", "Dream Warden")
    t.eq(Tile(), "-", "a name that is no boss: its body doesn't count")
    See("nameplate1", nil); sim.units.target = nil; sim:Fire("PLAYER_TARGET_CHANGED")
    lock = {}
    -- Marking off: bodies alone
    NS:SetAreaEnabled("marking", false)
    See("nameplate1", 7581813)
    t.eq(Tile(), "wear Green", "works without Marking")
    See("nameplate1", nil)
    NS:SetAreaEnabled("marking", true)

    ---------------------------------------------------------------- choices
    local wild = BG.byID[3349]
    See("nameplate1", 7581813)
    BG:Choose(BG.byID[3337], false)
    t.eq(Tile(), "-", "no change for this one")
    BG:Choose(BG.byID[3337], "Threat")
    t.eq(Tile(), "wear Threat", "another set")
    BG:Choose(BG.byID[3337], nil)
    t.eq(Tile(), "wear Green", "back to the suggestion")
    NS.GearBank:SetIgnored("Green", true)
    t.eq(Tile(), "-", "a set Bulwark should leave alone isn't suggested")
    NS.GearBank:SetIgnored("Green", false)
    t.eq(BG:SetFor(BG.byID[3344]), nil, "borderline: off until chosen")

    ---------------------------------------------------------------- the tile itself: click, fight, kill, change back
    local audit = env.BulwarkDB.audit
    t.eq(audit.checkBossSet, true, "on by default")
    local A = require("audit_helpers")
    A.Rescan(sim)
    local tile = A.Find(sim, "GEAR:BOSS_SET")
    t.ok(tile and tile.item.label == "Put on: Green", "Audit tile: " .. A.Keys(sim))
    audit.checkBossSet = false; A.Rescan(sim)
    t.ok(not A.Find(sim, "GEAR:BOSS_SET"), "switched off")
    audit.checkBossSet = true; A.Rescan(sim)
    tile = A.Find(sim, "GEAR:BOSS_SET")
    sim.inCombat = true; sim:Advance(1)
    t.ok(not A.Find(sim, "GEAR:BOSS_SET"), "gone during a fight")
    local calls = #m.wearCalls
    local said = #sim.output
    tile:Click(); t.eq(#m.wearCalls, calls, "and a stray click does nothing")
    t.eq(#sim.output, said, "without a word")
    sim.inCombat = false; sim:Advance(1); A.Rescan(sim)
    tile = A.Find(sim, "GEAR:BOSS_SET")
    t.ok(tile, "back after the fight")
    tile:Click(); sim:Advance(6)
    t.eq(m.worn[1].id, 31, "one click: Green is on")
    A.Rescan(sim)
    t.eq(Tile(), "-", "worn: nothing left to do")
    t.eq(c.back, "Tank", "remembers what to change back into")

    Fight(3337, false)
    t.eq(Tile(), "-", "wiped, still wearing it")
    m.Wear(m.sets[1].slots[1], 1); m.Put(m.sets[3].slots[1], 0)
    c.back = "Threat"
    See("nameplate1", nil)
    t.eq(Tile(), "wear Green", "wiped, a piece not on: the tile without seeing the boss")
    t.eq(c.back, "Threat", "no whole set worn: nothing new to remember")
    c.back = "Tank"
    sim.units.player.ghost = true; env.UnitIsDeadOrGhost = function(u) return u == "player" and sim.units.player.ghost == true end
    t.eq(Tile(), "-", "not while dead")
    sim.units.player.ghost = nil
    place[2] = 1; t.eq(Tile(), "-", "nor outside"); place[2] = HYJAL
    BG:Click(BG:Reminder()); sim:Advance(6)
    Fight(3337, true)
    t.eq(Tile(), "back Tank", "dead: change back")
    A.Rescan(sim); tile = A.Find(sim, "GEAR:BOSS_SET")
    t.ok(tile and tile.item.label == "Change back: Tank", "same tile")
    -- The remembered set was marked Resistance later on: the default set instead, or none
    c.back = "Purple"
    t.eq(Tile(), "-", "no default set: nothing, never another resistance set")
    NS.GearBank:SetDefault("Threat", true)
    t.eq(Tile(), "back Threat", "the default set")
    NS.GearAudit.Config("Threat").purpose = "resistance"
    t.eq(Tile(), "-", "unless that is one too")
    NS.GearAudit.Config("Threat").purpose = "threat"
    NS.GearBank:SetDefault("Threat", false)
    c.back = "Tank"
    See("nameplate1", NE_M)
    t.eq(Tile(), "back Tank", "a boss without a set in view: still")
    tile:Click(); sim:Advance(6)
    t.eq(m.worn[1].id, 11, "Tank is on")
    t.eq(Tile(), "-", "done")

    -- Killed in the usual set: nothing to change back
    Fight(3348, true)
    t.eq(Tile(), "-", "never changed: no tile")
    -- The next boss wants the same set: stay in it
    lock = {}; c.kills = {}
    for _, e in ipairs(BG.PlaceByKey("hyjal")) do if e.id ~= 3348 and e.id ~= 3349 then Kill(e.id) end end
    BG:Click({ set = BG:SetFor(wild) }); sim:Advance(6)
    See("nameplate1", nil)
    Fight(3348, true)
    t.eq(Tile(), "-", "The Wild King is Nature too")
    Fight(3349, true)
    t.eq(Tile(), "back Tank", "after the last one")
    BG:Click(BG:Reminder()); sim:Advance(6)

    -- A wipe on a boss whose body was taken for another one
    lock = {}; c.kills = {}
    See("nameplate1", NE_F)
    t.eq(Tile(), "-", "Anara taken for Sylvestris")
    Fight(3341, false)
    t.eq(Tile(), "wear Purple", "the wipe says who it is")
    See("nameplate1", 7581813)
    t.eq(Tile(), "wear Green", "clearly another boss now")
    See("nameplate1", nil)
    -- Own kills count without the raid lock, for this run
    Fight(3341, true); lock = {}
    t.eq(c.kills[3341], now, "own kill noted")
    See("nameplate1", NE_F)
    c.kills[3340], c.kills[3341] = now, nil
    t.eq(Tile(), "wear Purple", "Sylvestris killed: Anara")
    c.kills[3341] = now
    t.eq(Tile(), "-", "both dead")
    now = now + 13 * 3600
    c.choice[3340] = "Threat"
    t.eq(Tile(), "wear Threat", "next week they're back")
    c.choice[3340] = nil
    See("nameplate1", nil)

    ---------------------------------------------------------------- which worn set is remembered
    local threat = NS.GearAudit.Config("Threat")
    NS.GearBank:Equip({ key = "Threat", id = 2 }); sim:Advance(6)
    c.back = "Tank"
    threat.purpose, threat.school = "resistance", "frost"
    Tile(); t.eq(c.back, "Tank", "not a resistance set, though no boss here asks for it")
    threat.purpose = "threat"
    c.choice[3344] = "Threat"
    Tile(); t.eq(c.back, "Tank", "nor one chosen for a boss here")
    c.choice[3344] = nil
    Tile(); t.eq(c.back, "Threat", "any other: yes")
    NS.GearBank:Equip({ key = "Tank", id = 1 }); sim:Advance(6)
    Tile(); t.eq(c.back, "Tank", "and the next one worn")

    ---------------------------------------------------------------- Barrow Deeps, Onyxia, a dungeon
    place[2] = BARROW; sim:Fire("PLAYER_ENTERING_WORLD"); sim:Advance(1)
    Set("Red", "resistance", "fire")
    See("nameplate1", 555555)
    t.eq(Tile(), "-", "a boss with an unknown body")
    Kill(3490)
    t.eq(Tile(), "wear Red", "Sonya dead: it's Umbrinoth")
    lock = {}
    sim.modelsBlocked = true; See("nameplate1", 126547)
    t.eq(Tile(), "-", "body can't be read: nothing, no guess")
    sim.modelsBlocked = false
    place[2] = ONYXIA; See("nameplate1", 123465)
    t.eq(Tile(), "wear Red", "Onyxia: Fire")
    See("nameplate1", nil)
    place[1], place[2] = "party", DM; sim:Fire("PLAYER_ENTERING_WORLD"); sim:Advance(1)
    local plates = NS.Marking.Plates
    sim.units.nameplate1 = { friendly = false, level = 57, tier = "elite", power = "MANA", model = 126426, guid = "Creature-0-1-0-1-1-2" }
    sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate1"); sim:Advance(1)
    t.eq(plates.records.nameplate1.dataName, "Hydrospawn", "Marking knows it")
    t.eq(Tile(), "-", "dungeon bosses: nothing suggested")
    BG:Choose(BG.byID[344], "Threat")
    t.eq(Tile(), "wear Threat", "chosen: tile")
    sim:Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1"); sim:Advance(1)
    t.eq(Tile(), "-", "gone")
    Fight(344, false)
    t.eq(Tile(), "wear Threat", "after a wipe")
    place[1], place[2] = "none", 1
    t.eq(Tile(), "-", "not out in the world")

    ---------------------------------------------------------------- Prepare suggests bringing them
    local function Sets(key)
        local out = {}
        for _, row in ipairs(NS.Prepare:List(key)) do if row.set then out[#out + 1] = row.set end end
        return table.concat(out, " ")
    end
    t.eq(Sets("hyjal"), "Green Dark Purple", "Hyjal, in boss order")
    t.eq(Sets("onyxia"), "Red", "Onyxia")
    t.eq(Sets("dungeons"), "Threat", "a dungeon boss I chose")

    ---------------------------------------------------------------- page
    NS.Window:Open("utilities", "bosses")
    local page
    for _, p in ipairs(NS:GetArea("utilities").pages) do if p.key == "bosses" then page = p end end
    page.at = "barrow"; page:refresh()
    t.eq(page.list.rows[2].name:GetText(), "Chillhowl", "bosses listed")
    t.eq(page.list.rows[2].where:GetText(), "Frost: about 54% of the damage tanks take", "with their school")
    t.eq(page.list.rows[2].drop.label:GetText(), "Suggested: no Frost set yet", "no set for it yet")
    t.eq(page.list.rows[4].where:GetText(), "Mostly physical (Arcane 12%)", "nothing to dress for")
    t.eq(page.list.rows[4].drop.label:GetText(), "No change", "so nothing")
    t.eq(page.list.rows[8].drop.label:GetText(), "Suggested: Dark", "Sonya")
    local function Pick(row, label)
        row.drop:Click()
        for _, r in ipairs(env.Bulwark_DropdownList.rows) do
            if r:IsShown() and r.option and r.option.label == label then r:Click() return row.drop.label:GetText() end
        end
        return "not offered: " .. label
    end
    t.eq(Pick(page.list.rows[8], "No change"), "No change", "Sonya: nothing")
    t.eq(c.choice[3490], false, "kept as a decision")
    t.eq(Pick(page.list.rows[8], "Suggested: Dark"), "Suggested: Dark", "and back")
    t.eq(c.choice[3490], nil, "no choice stored")
    t.eq(Pick(page.list.rows[4], "Purple"), "Purple", "a set for a mostly physical boss")
    t.eq(c.choice[3484], "Purple", "stored by name")
    t.eq(Pick(page.list.rows[4], "No change"), "No change", "and none again")
    t.eq(c.choice[3484], nil, "nothing stored")
    audit.checkBossSet = false; page:refresh()
    t.ok(page.hint:GetText():find("The reminder is off", 1, true), "says when it's off")
    audit.checkBossSet = true
    page.at = "dungeons"; page:refresh()
    t.ok(page.list.rows[1].where:GetText():find("Blackrock Spire. Fire", 1, true), "dungeon named: " .. page.list.rows[1].where:GetText())

    ---------------------------------------------------------------- test mode, anywhere
    c.back = nil
    sim:Slash("/bwk utilities boss test")
    t.eq(Tile(), "wear Red", "the first boss with a set")
    t.ok(BG:Reminder().detail:find(" 0 Fire: about 0% less", 1, true), "with what it does")
    local red = m.sets[id].slots
    for _, x in pairs(red) do local _, bag, at = m.Where(x); m.bags[bag][at] = nil end
    m.Put(red[1], 6); m.Put(red[5], 6)
    local choice = c.choice
    c.choice = {}
    for key, g in pairs(NS.char.gear.sets) do if key ~= "Red" then g.was, g.purpose = g.purpose, "threat" end end
    t.eq(Tile(), "wear Red", "all of it in the bank: test mode still shows it")
    t.ok(not BG:Reminder().detail:find("raid boss", 1, true), "but nothing about a set you don't have with you")
    for key, g in pairs(NS.char.gear.sets) do if key ~= "Red" then g.purpose, g.was = g.was, nil end end
    c.choice = choice
    m.bags[6] = { size = m.bags[6].size }; m.Put(red[1], 0); m.Put(red[5], 0)
    BG:Click(BG:Reminder()); sim:Advance(6)
    t.eq(Tile(), "back Tank", "then the way back")
    BG:Click(BG:Reminder()); sim:Advance(6)
    t.eq(m.worn[1].id, 11, "worn again")
    t.eq(Tile(), "-", "test over")
    local n = #sim.output
    sim:Slash("/bwk utilities boss")
    t.ok(table.concat(sim.output, "\n", n + 1):find("no bosses with a gear set in this place", 1, true), "report")
end
