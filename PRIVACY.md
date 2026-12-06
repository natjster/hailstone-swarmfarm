# Privacy & Security Policy

**SwarmFarm** (`hailstone-swarmfarm`) is an open-source, local-only Lua add-on for the Hailstone client. You can read every line of it, and run it knowing what it does on your computer.

## At a Glance

| Area | Policy |
|---|---|
| **Network / Internet** | **None.** No HTTP, sockets, webhooks, analytics or update checks. Updates come only through Hailstone's Add-on Store. |
| **System / Shell** | **None.** It never runs a terminal command, a native library or another program. |
| **Files** | **Sandboxed.** Three fixed files in SwarmFarm's own Hailstone config folder, and nothing else. |
| **Chat** | **Silent.** It never types in any channel (say, group, guild, raid, OOC, shout, auction) and never sends a tell. Its messages show only in your own chat window and its own window. |
| **Source** | **Readable Lua only.** No minified, encoded or compiled code, no binary files. |
| **Debug log** | **Off by default.** When you switch it on, names and folder paths are taken out before anything is written. |

## Permissions it asks for

`read,commands,target,actions,move,ui` — Hailstone shows this list before you enable the add-on, and enforces it.

| Permission | Why |
|---|---|
| `read` | See your character (including its memorized spells, AAs, disciplines and items, to offer them in the Abilities tab), the mobs and players in your zone, and your extended target list. |
| `commands` | Add the `/swarmfarm` command. |
| `target` | Target the mob it pulls or burns. |
| `actions` | Cast, use AAs, disciplines and clickies, sing a melody, attack, switch the bandolier, hold the pet. |
| `move` | Walk to a mob and back (`/nav`), sit and stand. |
| `ui` | Its window and its entry in the Hailstone menu. |

It does not ask for `chat`, `events`, `packets`, `web` or `extend`.

## What it reads (and why)

All of this stays in memory while the add-on runs:

- **Your character:** health, mana, endurance, position, whether you are casting, sitting or dead, free bag slots, your memorized spells (and whether each is a song), carried clickies, the AAs you own that can be activated, your disciplines, AA and discipline readiness, and your buffs — to run the farming loop and fill the Abilities tab's **Add from what I have** list.
- **Coin (carried + banked):** only the change while farming, for the PP/hr number on the Farm tab.
- **The mobs and players in your zone, and your extended target list:** where they are, and the mobs' names and levels — to pick the nearest mob to pull, to see what a grab clicky would hit, to hold back while another player is near, and to count what is on you. Other players' names are only compared with your group's (your group is not "another player"); they are never kept, saved or shown.
- **Your grab clicky's spell:** its range and whether it hits around you or around a target.
- **Your character's, your server's and your group's names:** only to take them *out* of share text and the debug log, and to work out a short code for your character (below). They are never saved or shown.
- **The server's `[swarmfarm]` rule:** a server can switch SwarmFarm off.

## What it saves

Only in SwarmFarm's own config folder (`scripts/config/swarmfarm/`), only these files:

| File | Holds |
|---|---|
| `settings.lua` | Whether the window is open, the debug-log switch, and which profile each character last used. Characters are stored as a short code (`c1a2b3c4d`) worked out from server and character name — never the names. |
| `profiles.lua` | Your profiles: pull settings, the abilities list, buffs, rest and safety settings, notes. |
| `debug_log.lua` | Only when you switch the debug log on: SwarmFarm's own last 200 lines, with names and folder paths removed. Rewritten, never appended. |

The file names are fixed in `addon/lib/storage.lua`; nothing you type ever becomes part of a file name or path. The files are read back as plain data in an empty environment (`loadfile(path, "t", {})`), so they can never run code.

## What it never does

- Never sends anything off your computer: no telemetry, crash reports, webhooks or license checks.
- Never reads your login, account name, OS environment, clipboard, browser data or any file outside its own folder.
- Never runs code from an imported profile, chat text or a file.
- Never touches your EverQuest game folder.
- Never sends a game command except through one gate (`addon/lib/act.lua`) that allows only walking, targeting, casting, attacking, sitting, the bandolier and the pet, and refuses any line holding macro data (`${`), a line break or a second command.

## Safe profile sharing

**Share this profile** (in the **Profile options** menu) turns the current profile into one line of text you can paste on Discord or GitHub. Before it is shown, it removes:

- your character's name, your server's name and your group members' names;
- folder paths.

If anything path-shaped or a name is still in it, nothing is exported. Share text is plain JSON data with a `swarmfarm-profile:1:` prefix. **Import** reads it only as data, checks and clamps every field, and never runs it. The window uses a read-only text box for share text (select it and press Ctrl+C) and a paste box for import (Ctrl+V): SwarmFarm itself never reads or writes your clipboard.

## 2-minute code audit

You don't have to take our word for it. Every search below should return **zero matches** in `.lua` files:

```bash
grep -rnE "os\.execute|io\.popen|package\.loadlib|ffi\.|loadstring|dofile|http://|https://|socket|curl|wget|webhook|os\.getenv" --include="*.lua" .
```

Then:

1. Run `bash tools/privacy_audit.sh`. It runs the search above, checks that `addon/` holds only `.lua` files, that game commands go only through `lib/act.lua`, that files are touched only in `lib/storage.lua`, that no chat command appears anywhere, and that the permission list matches the manifest, this file and the in-game tab.
2. Open `addon/lib/act.lua` and read the `VERBS` list: those are the only commands it can send.
3. Open `addon/lib/storage.lua`: three fixed file names, relative to SwarmFarm's own folder.
4. Check the release's `hailstone-addon.txt`: `caps read,commands,target,actions,move,ui`.

## Reporting a privacy or security issue

If SwarmFarm logs something personal or asks for a permission it does not need, please open an issue on this repository. Leave personal paths and account names out of the report.
