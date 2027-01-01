# Bulwark

A tanking suite for **WoW: Forever** (interface 16001): combat alerts, a pre-pull audit, one-key raid marking and
tank utilities (avoidance calculator, enchant check), in one addon with one window.

Bulwark replaces three standalone addons, one tab each (Utilities is new):

| Tab | Replaces |
|---|---|
| Alerts | TankAlertForever |
| Audit | TankAuditForever |
| Marking | TankMarkForever |

Coming from one of them? Disable it in the AddOns list. While it's still loaded, Bulwark keeps that tab's area
switched off, so nothing runs twice. Settings start fresh in Bulwark; set the
marking keys again under Keybindings > AddOns > Bulwark.

## Opening Bulwark

- `/bwk` (or `/bulwark`) opens and closes the window. Esc closes it too.
- Everything that deletes something you saved (a mob, an enchant pick, the team setup, recorded errors) asks first.
- The minimap button: left-click opens or closes the window, right-click opens Settings, drag to move it.

## Commands

| Command | What it does |
|---|---|
| `/bwk` | open or close the window |
| `/bwk alerts`, `/bwk audit`, `/bwk mark`, `/bwk utilities` | open that tab |
| `/bwk settings` | open Settings |
| `/bwk status` | show which areas are on |
| `/bwk minimap` | show or hide the minimap button |
| `/bwk reset` | reset the window's size and position |
| `/bwk debug [on\|off]` | debug trace in chat (kept in the saved variables) |
| `/bwk debug cvars on\|off` | the game's Lua error popups and taint log |
| `/bwk errors [clear]` | list or clear errors Bulwark recorded |
| `/bwk tests [on\|off\|list\|ask <id>\|reset <id>\|all]` | field tests: in-game checks for features in development (off by default) |
| `/bwk alerts test miss\|cc\|disarm\|whisper [name]` | send a test alert through the real channel |
| `/bwk alerts status` | show the Alerts settings |
| `/bwk audit lock\|unlock\|reset` | lock, unlock (drag) or reset the Audit tiles |
| `/bwk audit scan\|dump\|status\|voice` | scan now, list your auras with spell IDs, show what's checked, preview your chat messages |
| `/bwk audit mana [self\|status]` | announce a mana break (for the group, or yourself), or say why nothing is shown |
| `/bwk audit carrot` | say why the Carrot on a Stick tile is or isn't shown |
| `/bwk mark announce\|plan\|status` | post the kill order, print the pack plan, show status |
| `/bwk mark select clear`, `/bwk mark overlay` | clear the Shift-hover selection, toggle planned icons |
| `/bwk mark abilities [name]` | what a dungeon mob casts and when (your target, or by name) |
| `/bwk mark brief [preview\|status\|test]` | post the interrupt briefing for the pack in view; `preview` prints it only, `status` says why the tile is hidden, `test` shows the tile solo |
| `/bwk utilities avoid` | print your attack table (same as the Avoidance page) |
| `/bwk utilities tracker [reset]` | show or hide the enchant mats tracker; `reset` moves it back under the minimap |
| `/bwk utilities bank` | show the bank panel again while your bank is open |
| `/bwk utilities prepare` | open the Prepare page |
| `/bwk utilities boss [test]` | which boss Bulwark sees and the gear set for it; `test` shows the tile anywhere |

## Alerts

Tells your group when a taunt or threat ability fails (missed, dodged, parried, resisted, immune...), when you're
stunned, feared, incapacitated or disarmed, and whispers players whose threat gets close to yours.
A message calls the mob by its raid mark, or by its name when it has no mark. In dungeons this works best with Marking
on and enemy nameplates shown. Boss fights: the game blocks addon chat, so nothing is announced.

- **General:** quiet while threat is solid (non-taunt failures aren't announced while you're well ahead on
  threat or another tank holds the mob; taunts always are), test buttons.
- **Abilities:** which of your class's abilities are tracked (Warrior, Paladin, Druid). Only abilities that
  exist on Forever. Paladin: Judgement counts as a taunt while Seal of Fury is up (that's when it taunts), otherwise
  as a threat ability; Holy Strike.
- **CC & Disarm:** what to announce, quiet while every fighting mob in view is held safely (by you with a solid lead,
  or by another tank; needs enemy nameplates), and the time between alerts.
- **Threat whispers:** on/off, only while tanking, threshold, time between whispers. Other tanks are never whispered.
- **Channel:** Auto (Raid Warning when you lead or assist a raid, else Raid or Party), Say, Party, Raid,
  Raid Warning. Solo, alerts are shown only to you.

## Audit

Pre-pull tiles for Warrior and Paladin tanks. A tile shows only when something needs attention: no tiles means
all good. Each tile shows the live buff and timer even in combat.

- **Self buffs and stance:** Battle Shout and Defensive Stance, or Righteous Fury. Click to cast. In combat a
  sound plays (and the tile glows) about 15 s before your own buff fades.
- **Group buffs and blessings:** from the classes in your group; click to ask in party/raid chat. When the buff
  arrives, the caster gets a thank-you whisper. Requests name the one player who can answer (or the class, plural,
  when several can) and speak in your race's voice: each of Forever's races, High Order and Windshaper Skyborne
  included, has its own lines (Audit > Checks > Messages; off = plain lines).
- **Consumables:** Well Fed and the weapon buff, optionally an elixir or a flask; click to open your bags. Food and the
  weapon buff each have their own "where": everywhere, dungeons and raids, raids only or never (Audit > Checks).
- **Scrolls:** a scroll in your bags for a buff nobody in the group gives you (Stamina without a priest; Intellect
  and Spirit for paladins without a mage or priest; Strength, Agility and Protection always); click to use your best
  one on yourself.
- **Drinks:** a drink that raises Stamina in your bags (any Rumsey Rum, Gordok Green Grog; Kreeg's Stout Beatdown for
  paladins) while no drink's buff is up; click to drink your best one.
- **Elemental Attractor:** in a dungeon or raid with it in your bags, a tile while Magical Awareness is missing (or in its
  last minute); click to use it (Audit > Items).
- **Crystals:** in a group with a Crystal Force, Ward or Spire in your bags, a tile while its buff is missing (or in its last minute),
  anywhere; click to use it on yourself (Audit > Items). No tile when something that doesn't stack covers it: Spire with a
  druid in the group or Thorns / an imp's Fire Shield on you, Force with a priest in the group or Divine Spirit on you, Ward with
  a defense elixir on you. Of a crystal and a scroll with the same effect you're offered the stronger one.
- **Healthstone:** when a warlock is in the group and you carry none.
- **Debuffs:** one tile per debuff type you or your group can remove; click to dispel yourself or ask. They sit in
  their own row: keep it near your character and the buff tiles somewhere else, each with its own size.
- **Gear:** defense skill not maxed (in a group), tanking without a shield, low durability.
- **Resting:** in a city or an inn, buff and consumable tiles stay hidden; gear warnings and debuffs still show
  (Audit > Tiles > Hide while resting, on by default).
- **Mana break (5-player groups, between pulls):** when *your* mana drops below the threshold (default 40%), a
  tile appears; click it to tell the group you need a drink (in your race's voice, like the requests). It stays
  until you're back to 90% or you pull. Next to it, the **healer's** name and mana appear by themselves when their
  mana drops below the threshold, and stay while they drink. Forever hides other players' mana from addons, so
  Bulwark never sees the number: that prompt can't be clicked, and the **Announce mana break** key (Key Bindings >
  AddOns > Bulwark) or `/bwk audit mana` posts a message: if the healer is
  drinking it says so, otherwise it calls a break for anyone low on mana. The healer is the group finder's healer role, else the
  only Priest, Druid, Shaman or Paladin, else the player you pick on Audit > Mana break. Not in raids: the raid
  leader calls mana breaks there.
- **Carrot on a Stick:** mounted with the Carrot in your bags, a green tile puts it into the trinket slot you choose
  (Audit > Items). A few seconds after you get off with it on, an orange tile lists the trinkets in your bags; the one
  the Carrot replaced comes first. Not in combat: the game doesn't allow trinket swaps then.

Pages: Checks, Gear (warnings, Carrot on a Stick), Blessings (priority per tank class), Mana break, Tiles (lock, sizes, positions, hide while resting), Sound, Tools. While the window
shows the Audit tab, every tile is shown as a preview. Both rows, the mana break prompt and the Carrot tile can also be moved in Blizzard's HUD Edit Mode.

## Marking

Plans raid marks for the pack in front of you and puts them on with one key. The game doesn't let addons mark by
themselves, so marking always happens on a key press (bind the keys under Keybindings > AddOns > Bulwark):

- **Mark planned pack:** marks the planned pack (faint icons above the nameplates show the plan).
- **Next skull on target** and **next free icon on target:** in-combat overrides on your target.
- **Clear all marks:** follow marks come back on.
- **Pick mob under the mouse:** adds the mob under your mouse to the pack selection (like Shift-hover; the order doesn't matter) and learns its real
  name in dungeons, without changing your target. Made for Shift + mouse wheel: sweep over the pack and scroll one notch on
  each mob. It sets your focus to that mob. Out of combat only.
- **Post briefing:** posts the briefing for the pack in view (see Briefing below).

- **Team page:** the kill order (top first), each mark's role (Tank, CC or Follow) and player; Announce posts it,
  naming the marked mobs (`Kill order: {skull} Searing Blade Cultist > {cross} Searing Blade Enforcer`). Saved per
  character.
- **Kill order:** the mob that hurts your group most for the health it takes to kill it dies first, melee or caster. Danger is what
  its casts do in a 20-second fight (a cast you can kick counts half, a cleave counts for the extra players it hits, a summon you can stop
  counts for the mobs it brings) plus how hard it swings. Healers get a bonus, because they keep the others alive. Mobs that die in seconds come last, so they don't
  waste a mark. The mob's level doesn't matter.
- **Bosses** come last: the other mobs in the pull die first (Kill last still comes after them).
- **Mobs without data** (open world, some Forever dungeons, or a mob Bulwark can't tell yet): they rate like the average of the
  pack, and among them healers come first, then casters (mana), then melee.
- **Your own choice** on the Mobs page beats all of this (see Mobs page below).
  `/bwk mark plan` shows each mob's danger and health (x3 = an ordinary elite) and why it's marked early.
- **Crowd control first:** a CC mark with a player in the group is used in every pack of two or more, before the tank marks
  are handed out: on a mob you set to CC, else one with a cast no kick stops, else the most dangerous one that player can
  control. Elite healers and mobs you set to Kill first get a tank mark instead, unless the tank marks run out. Never on
  bosses, rares or (unless you set them to CC) non-elite mobs while tank marks are free. Don't want it for a pack? Switch
  the CC mark off in the HUD.
- **How Bulwark knows which mob is which:** inside dungeons the game hides mob names from addons, so Bulwark works in two steps.
  1. **Before you target a mob: an estimate.** Bulwark sees the mob's body, level, elite or not, and mana or rage. In dungeons
     and raids it has data for (classic ones, Ruins of Lordaeron, Blackmaw Hold, The Shaper's Terrace), that is often enough: only one mob there looks
     like that. If several do, the mobs around it help to tell them apart. Bulwark acts on such a guess only when it's at least
     90 % sure; otherwise it goes by mana (caster) or rage (melee), elite or not.
  2. **Once you target it: its real name.** The game then fills in the name for Bulwark (a hidden whisper to yourself with `%t`).
     That's exact and always beats the estimate. It decides whether the mob is a boss (killed after his adds, never crowd-controlled),
     a healer, how dangerous it is, its creature type and what it's immune to. It also helps to recognise the mobs around it.
     If the data lacks that mob's body, Bulwark remembers it: from then on, others that look like it are judged by what that
     mob does, without being targeted (never by name, since something else could look the same). Target such a mob before the
     pull: in a fight Bulwark doesn't note the body.

  **For the best marks, Tab through a pack before you mark it**, or sweep over it with the pick key (Marking > Keys), which keeps
  your target. Some mobs can't be told apart any other way: the Scarlets in Stratholme all share one look, healers included. In
  dungeons without data, targeting is the only way to know more than caster or melee. The name belongs to that one mob while
  its nameplate is in view, so target each new pack.

  Limits: names can't be learned during boss fights (the game blocks it), so target the adds before the pull. While your character
  is drunk the game slurs names; Bulwark cleans up the ones it can and doesn't save the rest. You normally don't see the
  whispers (one can show up if a boss fight starts just as it's sent).
  `/bwk mark plan` says how each mob is known: `name` (targeted), `body` (only one mob looks like that), `pack` (recognised by
  its pack) for a mob on your Mobs page, plus "(likely)" behind a guessed name.
- **Marks in dungeons:** marks other players put on are learned the same way, when you target the mob: the announcement names
  those mobs too, `/bwk mark plan` shows who wears an icon, and an icon on a mob Bulwark saw die is reused even when its
  corpse is out of range.
- **Mobs page:** the mobs known in each zone, by name, page by page. Type part of a name in the search field to see only those
  mobs of the zone; it stays while you switch zones. In dungeons the list fills itself as you target mobs, and
  after each fight from the game's damage meter. Mobs that only appear when another mob summons them in a fight (Scorching Totem)
  are left out: there's nothing to mark before the pull. Each mob has one choice:
  - **Auto** (every mob starts here): Bulwark decides from what it knows about the mob; "Auto (boss)" means it's killed after the other mobs in the pull.
  - **Kill first:** before everything else.
  - **Kill last:** after everything else.
  - **CC:** gets a CC mark if one fits, else a tank mark.
  - **Ignore:** no mark.
- **Briefing page:** per dungeon, every mob's casts with Bulwark's default priority; set your own (must, should,
  info, ignore) and a note for the group. Saved by mob name, for every dungeon. The search field works as on the Mobs page. A green check marks casts seen in
  play; grey text in a note box is a curated hint. See Briefing below.
- **Options:** planned icons above nameplates, Shift-hover to select a pack, only nearby mobs in view, record new
  mob types in dungeons, learn mob names and marks in dungeons.
- **Keys:** the current bindings.
- **HUD:** a small always-on list of the marks; click a mark to switch it off for the next pulls, right-click to
  open the Team page, click the title to collapse it.
- **CC mark suggestion:** in a dungeon Bulwark has data for, when nobody in the group has a CC mark but someone's crowd
  control works on at least a quarter of its elites, a line under the HUD offers one ("Lumen: add a Polymorph mark?").
  Left-click adds it, on a mark you had switched off if there is one; right-click hides it for that dungeon until you
  reload. Bulwark never adds it by itself. Warlocks are only suggested for Banish: feared mobs fetch others.
- **Pack list (experimental, off by default: Options):** out of combat, the mobs of the pack in view under the HUD, each
  with its planned mark. Click two mobs to swap their marks; right-click one to choose a mark, no mark or automatic;
  hover one to light up its nameplate. Changes count for this pack only and are never saved: they're gone once a mob's
  nameplate disappears, or with **Reset**. The pack key puts the marks on.

### Briefing

Before a pull, tell the group who interrupts what. Out of combat, in a dungeon and in a group, a tile appears when
the pack in view (or a boss you target) has casts worth stopping; click it or press **Post briefing**:

```
[Bulwark] Interrupt: {skull} Ragefire Shaman: Healing Wave -> Tankard (Shield Bash); Ragefire Shaman: Healing Wave -> Kira (Earth Shock)
[Bulwark] Tremor Totem -> Kira: Frightening Howl (Terrorhowl)
[Bulwark] Interrupt: Crypt Beast: Encasing Webs -> Tankard (Concussion Blow), then Vex (Kidney Shot)
[Bulwark] Best effort: Shadow Bolt, Lightning Bolt
[Bulwark] Dispel: Silence (Baroness Anastari) -> Lumen (Dispel Magic), healer first, backup Aldric (Cleanse)
[Bulwark] Note: Curse of Weakness (Jergosh the Invoker): Curse on the tank: remove it.
```

- **What matters:** heals and crowd control with a cast time are *must*, and so are casts that summon an elite (Blackhand
  Summoner); other casts, weaker summons included, of 2 seconds or more are *should*
  (best effort), the most damaging first; curated hints and your own choices on the Briefing page change that.
- **Who interrupts:** you (the tank) take the most important cast; then one player per caster, fastest interrupt
  first (Earth Shock, Kick, Pummel, Shield Bash, Counterspell), stuns (Hammer of Justice, Bash) only when nobody else
  is free. Other players' interrupts come from their class and level; yours from your spellbook and shield.
- **Casts kicks can't stop** (the game's own spell data says so): a heal, crowd control or an elite's summoning goes to a stun if someone
  has one; other such casts are left out. What nobody in the group can stop or remove isn't posted at all, unless it has a note.
  Your own Concussion Blow comes first if you have learned it (Bulwark can't know it of other warriors), then up to two others
  as *then X*, since stuns have long cooldowns: a rogue's Kidney Shot, Hammer of Justice, Bash.
  A cast that stuns everyone around the moment it starts (Landslide's Summon Shardlings in Maraudon) can't be stopped
  even by a stun: it's never assigned. The same goes for a heal cast under the mob's own immunity shield
  (Anvilrage Officer). Nets thrown in half a second (Hooked Net) are left out: nobody can react in time.
- **Channels any hit ends** (Rebuild, Mend Dragon) are left out too: just hit the mob.
- **Mobs immune to interrupts** (Baron Rivendare) are treated the same way, whatever they cast. Bulwark knows them from
  public logs (many kickable casts, not one interrupted, or kicks that landed and never worked) or, with too few logs, from the classic world database. If your
  group ever does interrupt one, Bulwark goes back to briefing it.
- **Mobs immune to stuns** never get a stun assigned. Where public logs tell, the Briefing
  page and `/bwk mark abilities` say *stunnable* or *immune to stuns* next to the mob.
- **Debuffs worth removing** that nobody is assigned to stop: Bulwark names who removes them, by class and level (magic,
  curse, disease or poison, from the game's data). Loss of control over 5 seconds, and debuffs groups usually remove in
  public logs; others only if you choose *dispel*. Loss of control also gets a backup, since the first one can be hit too.
  It's a plan for the pull: in combat the game hides debuffs from addons, so Bulwark can't call them out as they land.
- **The Briefing page** opens on the dungeon or raid you are in, elsewhere on the last one you looked at. It lists what Briefing would mention and what you changed; **Show all abilities** adds the rest (mostly
  instant casts). Each ability only offers choices that can work: nobody can be told to interrupt an instant.
- **Fears, charms and sleeps:** with a shaman in the group (level 18+), they're told to drop **Tremor Totem**, and
  those casts need no interrupter (instant fears too, which nobody could kick). Without a shaman, they're handled like
  any other cast.
- **Mobs** are named by Marking (Tab through the pack first); unnamed mobs are never guessed. Marks show as icons.
- **Learns in play:** after each fight the game's damage meter tells Bulwark which enemy spells hit your group and
  which ones you interrupted; new ones join that mob's casts (Forever-only dungeons fill up this way).
- The tile hides in combat and boss encounters (the game blocks addon chat there anyway), and after posting until
  the pack changes. Move it in Edit Mode; switch it off on the Briefing page.

## Utilities

Tank helpers for Warrior and Paladin tanks that read your character (out of combat: in combat the game hides
these values, so the pages keep the last ones).

- **Avoidance:** your attack table against a mob 0-3 levels above you (+3 = raid boss): miss, dodge, parry, block,
  crit, crushing blows and hits; whether you're uncrushable and crit immune, and how much defense you still need.
  Tick Shield Block or Holy Shield to count it.
- **What if:** sliders for defense, agility, dodge, parry and block show how the table would change.
- **Buffs:** what missing buffs and consumables (Kings, Mark of the Wild, Mongoose, Greater Agility, Grace of Air)
  would add.
- **Stat values:** how much total avoidance one point of each stat gives you, and how many points make 1 %.
- **Gear:** an enchant check for each gear set saved in the game's Equipment Manager (or what you wear, when it
  matches no saved set). Red slot: no enchant. Yellow slot: another enchant adds more total avoidance.
  **Suggestions are ranked by avoidance gain, not Best-in-Slot**; stamina is shown second. For a Warrior with
  Shield Block and a shield, block chance doesn't count: used on cooldown, Shield Block already blocks almost every
  swing that isn't dodged or parried. Give each set a purpose:
  Avoidance (missing and weaker enchants), Threat (missing only; use it for high-stamina sets too), Resistance
  (missing only, resistance enchants count as correct) or Don't check. Hover a slot for the reason;
  right-click marks a slot as intentional for that set; left-click lists the enchants that fit, with their mats.
  Paladins also see spell power enchants (their threat stat: Mystic armor kits, Necklace - Spell Power, Weapon -
  Revelation...), with the spell power in the tooltip; other classes don't.
  Tick enchants to put them on the Enchant list. Item-level and level requirements are respected (armor kits need
  item level 15-45), and so are class and faction. Enchants from raids that aren't open yet (Zul'Gurub, Naxxramas)
  aren't suggested. For enchants you can't buy (arcanums, shoulder mantles) the tooltip says so, with the quest or
  vendor, what to hand in and what it costs.
- **Gear sets in the bank:** on the Gear page, tick "Keep this set in the bank" for a set you rarely need (fire resistance, for example).
  At the bank a panel takes it out, stores it, or swaps it with another one. Pieces your other sets use stay with you, and missing
  pieces are named. If you're wearing the set you store, Bulwark offers to change you into another one, your default set first.
  Tick "Ignore this set" for temporary sets the panel should leave alone.
- **Equip:** the Gear page puts the shown set on. While your bank is open, pieces in the bank are taken out first; pieces that
  can't be put on are named in chat.
- **Better pieces for resistance sets:** give a set the purpose Resistance and its school on the Gear page. When you own a piece
  with more of that resistance than the saved one (or the saved one is gone), Bulwark says so once in chat and lists it on the Gear
  page and beside the bank, with what you gain and lose. **Use it** updates the saved set: the game can only save what you're
  wearing, so Bulwark puts the set on, saves it and changes you back. **No thanks** drops the suggestion.
- **Prepare:** choose where you're going (The Barrow Deeps, Hyjal Summit, Onyxia's Lair or dungeons) and see what's missing and
  where it is. Each place has its own list of gear sets, flasks, elixirs, potions, food, weapon stones and oils, with amounts; it
  starts as a suggestion for your class, and **Edit list** makes it yours. What you already have is listed
  below what's missing. **Add** offers what makes sense for your class, level and weapons: the best of each kind and
  what comes close. That includes special items such as jujus, Blasted Lands
  buffs and rum, and explosives if you have the Engineering skill for them. Its search field finds everything else you could use. Food and stones can be "any", or one you pick; items
  Bulwark doesn't know can be dropped from your bags on **Add**. At the bank, the panel lists what it can hand you: **Take out**,
  **Take all**, or **Not needed** when plans changed (for the next 12 hours). If you enter the place without something on
  the list, an Audit tile says so; click it to hide it for that run (switch: Audit > Gear).
  **With CourierForever installed** (optional, never required) it also counts your mailbox and your other characters, and
  **Order** asks them to send what you're missing.
- **Boss gear:** some raid bosses hit the tank mostly with one magic school. Stand in front of one and an Audit tile offers your
  resistance set of that school; one click puts it on, and after the kill the tile changes you back. The page lists every boss of
  The Barrow Deeps, Hyjal Summit and Onyxia's Lair with its school and how much of the damage tanks take comes from it (measured
  from public [Warcraft Logs](https://www.warcraftlogs.com) kills), plus some dungeon bosses. Ten raid bosses with about 40% or
  more are suggested from the start; pick another set or "No change" for any of them. No boss needs a resistance set: it's your
  call. Target the boss and Marking learns its name; with Marking off, or from its nameplate alone, Bulwark goes by its looks and
  by who is dead already. Gear can't change in combat, so the tile is gone during fights (switch: Audit > Gear).
- **Enchant list:** the enchants you ticked and the mats they still need, have/need counted over bags and bank.
  An enchant drops off once it's on the item. For a quest reward such as an arcanum, the list shows what the quest
  takes instead. Things nobody can sell are marked "can't be bought" (hover for where to get them) and never go to
  Auctionator. **Track on screen** shows the mats in a quest-tracker style list
  that greys each line out once you have enough (drag its title to move it, shift-click a line to link the item).
  **With [Auctionator](https://www.curseforge.com/wow/addons/auctionator) installed** (optional, never required): what
  the missing mats cost (the cheaper of the last auction house scan and a vendor that sells them), each enchant's cost in
  its tooltip, and **Send to Auctionator**, which puts the missing amounts into the shopping list "Bulwark Enchants".
- **Options:** an item tooltip line showing how an item changes your total avoidance, and a mob tooltip line when
  a mob can crush you. Both off by default.

## Settings

- **Areas:** turn Alerts, Audit, Marking and Utilities on or off (also with the switch at the top of each tab).
  Not available in combat.
- **Window:** window size (60-140 %), reset size and position, show or hide the minimap button.
- **Debug:** debug trace, Lua error popups and taint log, recorded errors, last blocked action.

Settings are saved account-wide (`BulwarkDB`); the last tab and page, the Briefing page's last zone, Marking's team, and the Gear page's set
purposes, enchant list and tracker position are saved per character (`BulwarkCharDB`).

## Credits

Mob bodies and packs (`Areas/Marking/Data/InstanceMobs.lua`, `InstancePacks.lua`): the cMaNGOS classic-db world database;
for Ruins of Lordaeron and Blackmaw Hold the game client's own creature cache and recorded combat logs.

Mob ability data (`Areas/Marking/Data/MobAbilities.lua`):

- Classic dungeons and raids: the [cMaNGOS classic-db](https://github.com/cmangos/classic-db) world database (GPL-3.0), checked
  against the game's own spell data; for bosses scripted in code, the spells their
  [cMaNGOS mangos-classic](https://github.com/cmangos/mangos-classic) boss scripts use (GPL-2).
- Forever-only dungeons: what each mob cast, and which casts players interrupted, in public
  [Warcraft Logs](https://www.warcraftlogs.com) reports of completed runs (a few per dungeon), read through the Warcraft
  Logs API. Runs of the classic dungeons are used to correct the
  database above (abilities that never happen are left out, missing mobs and abilities are added,
  renamed mobs get their Forever name), to find mobs nobody can interrupt (`immune = "logs"`)
  or stun (`stun = "no"`), and to see which debuffs groups usually remove (flag `D`).
  Only mob and spell data is kept. Entries are marked `wcl = true`, spells from it trigger `wcl`.
- Seen in play: casts Bulwark's Briefing recorded in the author's own dungeon runs (which mob hit the group with which
  spell, and which casts the group interrupted), filling gaps the sources above miss, plus the
  enemy casts, interrupts and stuns in the author's recorded combat logs. Only mob and spell data is kept.
  Spells from it trigger `seen`; mobs only known from it are marked `play = true`.
- Briefing hints (`MK.BriefingHints`, from `tools/data/briefing-hints.json` in the development workspace): ability
  flags of the Ruins of Lordaeron and Hall of Thanes bosses adapted from
  ForeverDungeonTools 1.0.1 by Samy Khayat (a modified
  MythicDungeonTools by Nnoggie, GPL-2.0); facts only, notes in our own words. Ragefire Chasm boss hints are Bulwark's own, and
  so are the Blackmaw Hold, Stratholme, Dire Maul, Scholomance, The Shaper's Terrace, Blackrock Spire, The Barrow Deeps and some Ruins of Lordaeron ones (from the author's recorded combat logs).

## License

Copyright (C) 2026 Azuriel-stream

Bulwark is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License
as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version.
It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See [LICENSE](LICENSE) for the full text.
