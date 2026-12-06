# SwarmFarm for Hailstone

A swarm-farming add-on for the [Hailstone](https://github.com/projecthailstone/hailstone-client) EverQuest client, made for Project Triune's multiclass characters. It works like a simple auto-hunter:

1. It walks to the **nearest mob** it may pull, waits for it to come, then goes for the next nearest.
2. Once **enough mobs are on you** (you choose how many), it brings them back to your start point and lets them bunch up.
3. It **burns them down** with your own abilities list (or lets melee, riposte and damage shields do it).
4. It waits for the server's auto-loot, rests if you need to, keeps your buffs up, and goes again.

No waypoints, no coordinates to type: press **Start here** where you want to farm.

With a **grab clicky** (an item that hits every mob in its range, like the Staff of Temperate Flux) it pulls far faster: it fires the clicky the moment a mob not yet on you is in range, without waiting for it to notice you, keeps walking to the next mob while the clicky recharges, and burns the whole pack (up to 400) where you stand.

**Privacy first:** no network, no other programs, no chat, files only in its own folder. See [PRIVACY.md](PRIVACY.md).

## Install

In Hailstone's **Add-ons** screen, paste this repository's link and press **Look**, then install SwarmFarm. Hailstone shows the permissions it asks for: `read,commands,target,actions,move,ui` (what each is for: [PRIVACY.md](PRIVACY.md#permissions-it-asks-for)).

Then type `/swarmfarm`, or open it from the Hailstone menu.

## Quick start

1. On **Abilities**, open **Add from what I have** and pick what kills the pack: it lists your memorized spells and songs, your AAs and disciplines, and the clickies you carry. Or press **Use the DDD-Swarm sample** on the Farm tab. Abilities your character does not have are skipped.
2. On **Farm**, set **Mobs to gather**, **How far to look** and **Farm style** (bring them back to your start point, or fight where you stand). Have a grab clicky? Pick it under **Grab clicky** (see below). **Safety** (Careful, Normal or Bold) sets when it burns early, when it goes into emergency and when it rests; Normal suits most.
3. Press **Dry run**: it shows which mob it would pull, and sends nothing.
4. Stand where you want to farm and press **Start here**.

It needs the zone's navigation map (Hailstone builds it as you explore). If something stops it from starting, the Farm tab says so next to the Start button.

Bard songs that keep playing after their cast bar (like Denon's Desperate Dirge) count as gone off once the bar ends; to sing again, or to cast anything else, SwarmFarm stops the song first (`/stopsong`). Give a song a wait before firing again to let it play on longer. When the pack is dead, a burn song still playing is stopped, so it does not pull mobs on its own; buff songs play on.

## The loop

| State | What happens |
|---|---|
| `PREP` | Buffs back up, pet held, pull bandolier set. Rests first if you are low. |
| `PULL_SWEEP` | Walks to the nearest mob it may pull (not named, not someone's pet, not near another player, in your level band, not on your ignore list); if it does not come after a few seconds, uses your pull action on it; gives up on mobs it cannot reach. Repeats until enough mobs are on you. With a [grab clicky](#grab-clicky), it fires that at every new mob in range instead and walks on. |
| `GATHER_STACK` | Back to the start point (or stays put), fires the pre-burn entries, waits until most mobs are close or the settle time ends. |
| `SWARM_BURN` | Your abilities list, top to bottom, one action at a time, until nothing is on you. |
| `LOOT` | Waits for the server to loot (Project Triune loots and sells for you). Stops if your bags are nearly full. |
| `RECOVER_WAIT` | Recovery entries, sits to rest, waits for respawns when nothing was left to pull. |
| `EMERGENCY_RECOVER` | Below the emergency health line: emergency entries, keeps killing, then **stops for good** once nothing is on you. |

It also burns at once if more mobs than your cap are on you (set for you a little above **Mobs to gather**), burns early if your health drops while pulling, and stops at once if you die, leave the game or change zone.

## Grab clicky

Pick the item under **Farm → Grab clicky** (an item you do not see there can be typed under **More pulling settings**). SwarmFarm reads from the item itself how it hits (every mob around you, around a target, or one mob) and how far; the Farm tab shows it. Picking one also sets **Farm style** to **Fight where I stand** (change it back if you like).

While pulling, with a grab clicky:

- It walks toward the nearest mob not yet on you, only until it is in the clicky's range.
- A clicky that needs a target only targets a mob you can see (no "You cannot see your target"); when the mob it walks to is in range but out of sight, it walks up close.
- It **fires as soon as a mob not yet on you is in range**. Mobs already on you never count: they never set it off, and a named mob already on you does not hold it.
- While the clicky **recharges** it keeps walking to the next mob; when the clicky is ready again, it fires on whatever new is in range.
- It **holds** while a named mob, someone's pet, a mob on your ignore list or outside your level band would be hit too, or while another player is within your "player distance" (with **Skip mobs with another player near** on, under **More pulling settings**). A mob it cannot grab because of that is pulled the old way (walk up, wait for it, your pull action).
- Once the pack reaches **Mobs to gather** (up to 400), it burns. Your **Safety** level's burn-early health line still stops the pull and burns at once.

The game's extended target list only holds 20 mobs, so SwarmFarm keeps its own count of the mobs on you: everything on that list plus every mob the clicky hit. A mob leaves the count when it dies, when it stays far away for 20 seconds, or when it never moved after the hit (it did not take it). The Farm tab shows both numbers while it runs.

Try **Dry run** first: it shows what the clicky would hit, or why it would hold, and sends nothing.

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

- **Profile options** (next to the profile picker): new, copy, rename, share, import, add the sample, delete.
- **Farm:** Start here / Dry run (Stop / Burn now while running), anything that stops it from starting, what it is doing, how many mobs are on you, and the settings most players change: how many, how far, the farm style, the grab clicky, the safety level and when to rest. Each of those sets several settings at once; everything is still there one by one, folded away below (a choice reads "Custom" once you change its settings there): more pulling settings, gathering, resting and looting, safety, bandolier sets, notes, and this session's numbers (PP/hr, kills/hr, the time split, the last things it did).
- **Abilities:** what kills the pack, top to bottom, with why each would or would not fire right now; the buffs it keeps up. Add either from **Add from what I have** (it knows a song from a spell) or by name.
- **Privacy:** what it does and does not do, its permissions, checks, the debug-log switch.

## Sharing profiles

**Profile options → Share this profile** turns a profile into one line you can paste anywhere; your character's, server's and group's names and folder paths are taken out first. **Import a shared profile** reads such text as data only. See [PRIVACY.md](PRIVACY.md#safe-profile-sharing).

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
