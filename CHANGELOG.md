# Changelog

## 0.3.0

A simpler window. Nothing was removed, and saved and shared profiles work as before.

- Three tabs instead of five: **Farm**, **Abilities** and **Privacy**.
- **Farm** holds Start here and Dry run (Stop, Burn now and Move the start point here while running), what SwarmFarm is doing, and the settings most players change: Mobs to gather, How far to look, Look for mobs, Fight the pack, and the grab clicky picked from the items you carry. Everything else is folded into sections below it: more pulling settings, gathering, resting and looting, safety, bandolier sets, notes, and this session's numbers.
- **Abilities** (was Kill Rotation) holds the buffs too. Each ability shows when it fires and how many mobs it needs; health, mana, endurance, wait and gem are folded under **More conditions**.
- **Profile options** menu next to the profile picker: new, copy, rename, share, import, add the sample, delete (which asks first).
- **Getting started** steps on the Farm tab while a profile has no abilities, with a button to use the DDD-Swarm sample.
- Why SwarmFarm did not start (not in the game, the server switched it off, no navigation map in the zone ...) now shows next to the Start button, not only in chat.
- Plain words: "Pulling", "Burning", "Resting" instead of PULL_SWEEP and the like; "Before the fight" and "During the fight" instead of Pre-burn and Burn.
- Fewer settings to think about. On the Farm tab:
  - **Farm style** (Bring them back to my start point, or Fight where I stand) sets where it looks for mobs and where it fights them.
  - **Safety** (Careful, Normal or Bold) sets the four health lines: burn early, emergency, rest, and go on after resting. Normal is what profiles had before.
  - **Rest when mana or endurance below %** sets both lines, and when to go on.
  - **Burn at once above** follows Mobs to gather (a few more than the pack, half again for big packs).
  Every setting is still there one by one in the folded sections; a choice reads "Custom" once its settings were changed there.
- **Add from what I have** on the Abilities tab, for abilities and for buffs: it lists your memorized spells and songs (it tells them apart), the AAs you own that can be activated, your disciplines and the clickies you carry, marks what is already in the list, and fills in the kind for you. The **pick...** list next to a name offers the same, by kind. **Add by name** still adds a blank one.
- A shorter README: install, four quick-start steps, the window, and what to know. How the loop and the grab clicky work is further down.
- New profiles rest for endurance at the same line as mana (40%, on to 85%), and burn at once above 12 instead of 15. Saved profiles keep their own numbers.

## 0.2.0

- Grab clicky: pick an item that hits mobs (every mob around you, around a target, or one mob; read from the item) under Pull. While pulling, SwarmFarm fires it the moment a mob not yet on you is in range, without waiting for it to notice you, keeps walking to the next mob while it recharges, and holds while a named mob, someone's pet, a mob on the ignore list or outside the level band would be hit, or another player is near. Mobs already on you never count either way. Picking one sets gathering to where you stand and the search to anywhere near you.
- A grab clicky that needs a target only targets a mob in sight, and walks up close to one in range but behind a wall or hill (it no longer stalls on "You cannot see your target").
- Packs past 20: SwarmFarm keeps its own count of the mobs on you (the game's extended target list holds 20 at most), so pulling, the over-the-cap burn and the end of a burn all count the whole pack.
- Mobs to gather goes up to 400, Burn at once above to 500, the search range to 5000.
- Fixed: out of a group, "Skip mobs with another player near" counted you as that player, so mobs close to you were never picked to pull.
- The dashboard shows the mobs on the game's list next to the whole count, and what the grab clicky did last (hit, recharging, or why it holds).

## 0.1.0

First version.

- Auto-hunter loop: pulls the nearest mob it may pull until the chosen number is on you, gathers them at the start point, burns them with the Kill Rotation Queue, waits for the server's loot, rests and repeats.
- Skips named mobs, other players' pets, mobs near other players, mobs outside your level band and your ignore list; gives up on mobs it cannot reach.
- Kill Rotation Queue: spells, songs, AAs, disciplines, clickies and melodies, each with its own conditions (mobs on you, health, mana, endurance, recast) and phase (pre-burn, burn, emergency, recovery).
- Bard songs that keep playing after their cast bar (Denon's Desperate Dirge and the like) no longer hold the rotation up: the game keeps such a song as the current cast, so SwarmFarm now counts it as gone off once its bar ends, and stops it (`/stopsong`) before the next cast. A burn song still playing is stopped once the pack is dead, and Stop ends a song SwarmFarm sang.
- Buffs kept up between pulls, bandolier sets per phase, pet held while pulling, a pull action for mobs that do not come.
- Safety: burns at once over a cap, burns early on low health, emergency mode that stops for good, stops on death, leaving the game, a zone change or full bags.
- Dashboard: platinum and PP/hr, kills/hr, pulls, time split per phase, recent events. Dry run shows what it would pull without sending anything.
- Profiles with sanitized share text and data-only import; the DDD-Swarm sample profile.
- Privacy: no network, no other programs, no chat, three fixed files in its own config folder, debug log off by default. Permissions: read,commands,target,actions,move,ui.
