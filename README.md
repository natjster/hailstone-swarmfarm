# SwarmFarm for Hailstone

A swarm-farming add-on for the [Hailstone](https://github.com/projecthailstone/hailstone-client) EverQuest client, made for Project Triune's multiclass characters. It works like a simple auto-hunter:

1. It walks to the **nearest mob** it may pull, waits for it to come, then goes for the next nearest.
2. Once **enough mobs are on you** (you choose how many), it brings them back to your start point and lets them bunch up.
3. It **burns them down** with your own Kill Rotation Queue (or lets melee, riposte and damage shields do it).
4. It waits for the server's auto-loot, rests if you need to, keeps your buffs up, and goes again.

No waypoints, no coordinates to type: press **Start here** where you want to farm.

**Privacy first:** no network, no other programs, no chat, files only in its own folder. See [PRIVACY.md](PRIVACY.md).

## Install

In Hailstone's **Add-ons** screen, paste this repository's link and press **Look**, then install SwarmFarm. Hailstone shows the permissions it asks for: `read,commands,target,actions,move,ui` (what each is for: [PRIVACY.md](PRIVACY.md#permissions-it-asks-for)).

Then type `/swarmfarm`, or open it from the Hailstone menu.

## Quick start

1. Pick a profile at the top of the window. **DDD-Swarm** is a sample for a bard-style AE burn with Denon's Desperate Dirge; **Default** is empty. Entries your character does not have are skipped.
2. On **Kill Rotation**, add what kills the pack: spells, songs, AAs, disciplines, clickies or a melody. Each entry fires only when its conditions hold (mobs on you, your health, mana, endurance, its own recast).
   Bard songs that keep playing after their cast bar (like Denon's Desperate Dirge) count as gone off once the bar ends; to sing again, or to cast anything else, SwarmFarm stops the song first (`/stopsong`). Give a song a wait before firing again to let it play on longer. When the pack is dead, a burn song still playing is stopped, so it does not pull mobs on its own; buff songs play on.
3. On **Pull**, set **Mobs to gather** and how far to look.
4. Press **Dry run** first: it shows which mob it would pull, and sends nothing.
5. Stand where you want to farm and press **Start here**.

It needs the zone's navigation mesh (Hailstone builds it as you explore; the Safety & Privacy tab says whether this zone has one).

## The loop

| State | What happens |
|---|---|
| `PREP` | Buffs back up, pet held, pull bandolier set. Rests first if you are low. |
| `PULL_SWEEP` | Walks to the nearest mob it may pull (not named, not someone's pet, not near another player, in your level band, not on your ignore list); if it does not come after a few seconds, uses your pull action on it; gives up on mobs it cannot reach. Repeats until enough mobs are on you. |
| `GATHER_STACK` | Back to the start point (or stays put), fires the pre-burn entries, waits until most mobs are close or the settle time ends. |
| `SWARM_BURN` | The Kill Rotation Queue, top to bottom, one action at a time, until nothing is on you. |
| `LOOT` | Waits for the server to loot (Project Triune loots and sells for you). Stops if your bags are nearly full. |
| `RECOVER_WAIT` | Recovery entries, sits to rest, waits for respawns when nothing was left to pull. |
| `EMERGENCY_RECOVER` | Below the emergency health line: emergency entries, keeps killing, then **stops for good** once nothing is on you. |

It also burns at once if more mobs than your cap are on you, burns early if your health drops while pulling, and stops at once if you die, leave the game or change zone.

## Commands

| Command | |
|---|---|
| `/swarmfarm` | open or close the window |
| `/swarmfarm start` | start farming here |
| `/swarmfarm dryrun` | start without sending anything |
| `/swarmfarm stop` | stop (also `pause`) |
| `/swarmfarm camp` | move the start point to where you stand |
| `/swarmfarm burn` | burn what is on you now |
| `/swarmfarm status` | print the state in your chat window |
| `/swarmfarm unload` | stop and unload |

## The window

- **Dashboard:** start/stop, the state, how many mobs are on you, platinum and PP/hr, kills/hr, the time split per phase, and the last things it did.
- **Pull:** how many, where to look, what to skip, the pull action, a melody while pulling, the pet, gathering.
- **Kill Rotation:** the queue, with why each entry would or would not fire right now.
- **Buffs & Recovery:** buffs kept up, resting, the loot wait, bandolier sets, the emergency line.
- **Safety & Privacy:** what it does and does not do, its permissions, checks, the debug-log switch, profile sharing (share text and import), renaming.

## Sharing profiles

**Make share text** turns a profile into one line you can paste anywhere; your character's, server's and group's names and folder paths are taken out first. **Import** reads such text as data only. See [PRIVACY.md](PRIVACY.md#safe-profile-sharing).

## For developers

```sh
python tools/run_tests.py        # syntax check of every .lua and the offline tests (Lua 5.5 via lupa)
lua tests/run_tests.lua          # the tests alone, with a Lua 5.4/5.5 interpreter
bash tools/privacy_audit.sh      # the privacy gate; must pass
python tools/install_dev.py <hailstone-folder>   # installs addon/ as the test script swarmfarm-dev
```

In game: `/lua run swarmfarm-dev`. A script put in by hand runs with every permission, so check permission changes with the signed release installed through Add-ons. Releases: see [AGENTS.md](AGENTS.md#5-releasing).

## License

MIT. See [LICENSE](LICENSE).
