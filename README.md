# SwarmFarm for Hailstone

An auto-hunter for the [Hailstone](https://github.com/projecthailstone/hailstone-client) EverQuest client, made for Project Triune. Stand where you want to farm and press **Start here**. SwarmFarm pulls the nearest mobs until enough are on you, kills them with your own spells and abilities, waits for the server's auto-loot, rests, and goes again.

**Privacy first:** no network, no other programs, no chat, files only in its own folder. See [PRIVACY.md](PRIVACY.md).

## Install

In Hailstone's **Add-ons** screen, paste this repository's link and press **Look**, then install SwarmFarm. It asks for these permissions: `read,commands,target,actions,move,ui` ([what each is for](PRIVACY.md#permissions-it-asks-for)).

Then type `/swarmfarm`, or open it from the Hailstone menu.

## Quick start

1. **Abilities tab:** open **Add from what I have** and pick what kills the pack. Or start from the **DDD-Swarm** sample profile: pick it at the top of the window (or **Profile options → Add the DDD-Swarm sample**).
2. **Farm tab:** set **Mobs to gather** and **How far to look**.
3. Press **Dry run** to see what it would pull. It sends nothing.
4. Stand where you want to farm and press **Start here**.

That is all most players need. The other settings start at safe values.

## The window

- **Farm:** Start and Stop, what SwarmFarm is doing, and the main settings:
  - **Mobs to gather** and **How far to look**
  - **Farm style:** bring the mobs back to your start point, or fight where you stand
  - **Grab clicky:** optional, see [Grab clicky](#grab-clicky)
  - **Safety:** Careful, Normal or Bold (Normal suits most)
  - **Rest when mana or endurance below**

  Every other setting is folded away underneath. If you change one there, the choice it belongs to shows **Custom**.
- **Abilities:** what kills the pack, tried top to bottom, and the buffs it keeps up. **Add from what I have** lists your memorized spells and songs, AAs, disciplines and clickies; **Add by name** is for anything else. Abilities your character does not have are skipped.
- **Privacy:** what SwarmFarm does and does not do, and why it needs each permission.
- **Profile options** (next to the profile name): new, copy, rename, share, import, add the sample, delete.

## Good to know

- It needs the zone's navigation map, which Hailstone builds as you explore. If something stops SwarmFarm from starting, the Farm tab says why.
- It skips named mobs, other players' pets, and mobs with another player near them, so it does not steal or train.
- It stops at once if you die, leave the game or change zone. After an emergency (very low health) it finishes the fight, then stops for good.
- Project Triune loots and sells for you. SwarmFarm only waits for that, and stops when your bags are nearly full.

## Commands

| Command | |
|---|---|
| `/swarmfarm` | open or close the window |
| `/swarmfarm start` | start farming here |
| `/swarmfarm dryrun` | start without sending anything |
| `/swarmfarm stop` | stop (also `pause`) |
| `/swarmfarm camp` | move the start point to where you stand |
| `/swarmfarm burn` | burn what is on you now |
| `/swarmfarm status` | print what it is doing in your chat window |
| `/swarmfarm unload` | stop and unload |

## Sharing profiles

**Profile options → Share this profile** gives you one line of text you can paste anywhere. Your character's, server's and group's names and folder paths are taken out first. **Import a shared profile** reads such text as data only, never as code. See [PRIVACY.md](PRIVACY.md#safe-profile-sharing).

---

## How it works

### The loop

| What the window says | What happens |
|---|---|
| Getting ready | Buffs back up, pet held, pull bandolier set. Rests first if you are low. |
| Pulling | Walks to the nearest mob it may pull (not named, not someone's pet, not near another player, in your level band, not on your Never pull list). If it does not come after a few seconds, uses your pull action on it. Gives up on mobs it cannot reach. Repeats until enough mobs are on you. With a [grab clicky](#grab-clicky), it fires that at every new mob in range instead and walks on. |
| Gathering the pack | Back to the start point (or stays put, with **Fight where I stand**), fires your "before the fight" abilities, and waits until most mobs are close or the settle time ends. |
| Burning | Your abilities list, top to bottom, one action at a time, until nothing is on you. |
| Looting | Waits for the server to loot. Stops if your bags are nearly full. |
| Resting | Your "while resting" abilities, sits to rest, and waits for respawns when nothing was left to pull. |
| EMERGENCY | Below the emergency health line: your emergency abilities, keeps killing, then **stops for good** once nothing is on you. |

It also burns at once if more mobs than your cap are on you (set for you a little above **Mobs to gather**), and burns early if your health drops while pulling (your **Safety** level sets where).

### Grab clicky

A grab clicky is an item that hits every mob in its range, like the Staff of Temperate Flux. With one, SwarmFarm pulls far faster and can burn a pack of up to 400 where you stand.

Pick it under **Farm → Grab clicky**. An item the list does not show can be typed under **More pulling settings**. SwarmFarm reads from the item itself how it hits (every mob around you, around a target, or one mob) and how far; the Farm tab shows it. Picking one also sets **Farm style** to **Fight where I stand** (change it back if you like).

While pulling, with a grab clicky:

- It walks toward the nearest mob not yet on you, only until it is in the clicky's range.
- A clicky that needs a target only targets a mob you can see. When the mob it walks to is in range but out of sight, it walks up close.
- It **fires as soon as a mob not yet on you is in range**. Mobs already on you never count: they never set it off, and a named mob already on you does not hold it.
- While the clicky **recharges** it keeps walking to the next mob, and fires on whatever new is in range once it is ready again.
- It **holds** while a named mob, someone's pet, a mob on your Never pull list or outside your level band would be hit too, or while another player is near (with **Skip mobs with another player near** on, under **More pulling settings**). A mob it cannot grab because of that is pulled the old way.
- Once the pack reaches **Mobs to gather**, it burns. Your **Safety** level's burn-early health line still stops the pull and burns at once.

The game's extended target list only holds 20 mobs, so SwarmFarm keeps its own count of the mobs on you: everything on that list plus every mob the clicky hit. A mob leaves the count when it dies, when it stays far away for 20 seconds, or when it never moved after the hit (it did not take it). The Farm tab shows both numbers while it runs.

Try **Dry run** first: it shows what the clicky would hit, or why it would hold, and sends nothing.

### Bard songs

A song that keeps playing after its cast bar (like Denon's Desperate Dirge) counts as gone off once the bar ends. To sing again, or to cast anything else, SwarmFarm stops the song first (`/stopsong`). Give a song a wait before firing again (under **More conditions**) to let it play on longer. When the pack is dead, a burn song still playing is stopped, so it does not pull mobs on its own; buff songs play on.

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
