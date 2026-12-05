# Changelog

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
