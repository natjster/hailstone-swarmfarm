# AGENTS.md — Privacy, Security & Engineering Guardrails (`hailstone-swarmfarm`)

Every AI coding agent and contributor working in this repository **must** follow these rules before proposing, writing or changing any code. They come before convenience or feature requests unless the repository owner changes this file.

## 1. Non-Negotiable Privacy & Security Rules

### Forbidden APIs and patterns
Never add any of these to a `.lua` file or the add-on manifest:
- **Shell / process execution:** `os.execute`, `io.popen`, `os.exit`, or starting other scripts or programs.
- **Native / dynamic code loading:** `package.loadlib`, LuaJIT `ffi`, `load` / `loadstring` on anything, `dofile`.
- **Networking & exfiltration:** HTTP/HTTPS clients, sockets, `curl`/`wget`, Discord webhooks, telemetry pings, analytics, or an updater of its own (updates come only through Hailstone's Add-on Store).
- **Host / environment probing:** `os.getenv`, the clipboard API (`GetClipboardText` / `SetClipboardText`), listing folders, or reading EQ/Hailstone `.ini`, credential or log files.
- **Obfuscation:** no minified, encoded or compiled Lua; no binary files (`.dll`, `.so`, `.dylib`, `.exe`). `addon/` holds `.lua` files only.

### Files
- Hailstone has no `io`. Files are written only with `mq.pickle` and read only with `loadfile(path, "t", {})` (data in an empty environment), and only in `addon/lib/storage.lua`.
- The file names are fixed there (`settings.lua`, `profiles.lua`, `debug_log.lua`), relative, so they land in SwarmFarm's own config folder. Nothing a player types may ever become part of a path.
- Profile names match `^[%w_%-]+$`, at most 32 characters (`config.valid_name`), and live only as keys inside `profiles.lua`.

### No leaks
- **No chat:** never send `/say`, `/ooc`, `/shout`, `/gu`, `/g`, `/rs`, `/tell` or any other channel command. Messages go to the player's own chat window through `hailstone.chat` (local) or SwarmFarm's window.
- **One command gate:** every game command goes through `addon/lib/act.lua`. Its `VERBS` allowlist holds only walking, targeting, casting, attacking, sitting, the bandolier and the pet; it refuses macro data (`${`), control characters and a second `/`. Never call `mq.cmd` or `hailstone.use_ability` anywhere else.
- **Game names stay plain:** spell, AA, item and bandolier names pass `config.clean_game_name`, which keeps only letters, digits and `` -'`:,.() `` and spaces.
- **Sanitized export:** share text is JSON data with character, server and group names and folder paths removed (`config.export`), and refused if anything name- or path-shaped is left (`redact.leaks`).
- **Safe import:** share text is parsed only by `lib/json.lua` (a strict data parser with size, depth and node limits), then every field is checked and clamped by `config.repair`.
- **Logging:** the debug log file is off by default (`settings.debug_log_file`); when on, lines are scrubbed of names and paths (`lib/redact.lua`) before they are written. Chat lines lose folder paths too.
- **No names on disk:** characters are keyed in `settings.lua` by `storage.character_key` (a hash), never by name.

### Least-privilege manifest
- Permissions: `read,commands,target,actions,move,ui` (`M.CAPS` in `addon/constants.lua`). Ask only for what the code uses; when a feature goes, its permission goes in the same change.
- `PRIVACY.md`, `README.md`, the Privacy tab (`addon/introspect.lua`) and `.github/workflows/release.yml` must name the same list. `tools/privacy_audit.sh` checks this.

## 2. Repository layout

- `addon/init.lua` — entry point: the loop (`mq.delay(100)`, every tick in `pcall`), `/swarmfarm`, the Hailstone menu entry, profiles, saving.
- Pure modules (no Hailstone globals, offline-testable): `constants.lua`, `config.lua`, `choices.lua` (the Farm tab's Farm style, Safety, Rest and burn cap, each written into the profile's own settings), `state_machine.lua`, `nav_pull.lua`, `grab.lua` (the grab clicky and the pack of mobs on me), `combat_engine.lua`, `loot_cycle.lua`, `telemetry.lua`, `lib/json.lua`, `lib/redact.lua`, `lib/guard.lua`, `presets/*.lua` (data only).
- Game side: `lib/world.lua` (reads the game, sends nothing), `lib/act.lua` (the command gate), `lib/storage.lua` (the only file access), `introspect.lua` (server rule, mesh, the Privacy tab's facts).
- `ui.lua` — the `mq.imgui` window: three tabs (Farm, Abilities, Privacy) and a Profile options menu. Keep the Farm tab short: only what most players change shows; the rest goes in a folded section (`ui.CollapsingHeader`). It edits settings and queues requests (`app.request`); the loop carries them out. Draw text with `ui.Text` (never as a format string); pass whole numbers to `ui.SliderInt`.
- `tests/` — `run_tests.lua` and its suites; `fakes.lua` fakes `mq`, `hailstone`, `ui` and the world.

## 3. Hailstone engineering rules

- **Verify before coding:** check `mq` bindings, `ui` widgets and manifest keys against `projecthailstone/hailstone-client` (`src/mq/lua_mq.cpp`, `src/mq/lua_hailstone.cpp`, `src/ui/lua/lua_imgui.cpp`, `src/plugin/policy.cpp`). Do not assume desktop MacroQuest APIs exist unchanged. Known: `/nav locxyz x y z`, `/nav id N distance=D`, `NearestSpawn("N,search")`, `ui.Begin` returns `visible, open`, no `InputInt`, no `RadioButton`; `ui.CollapsingHeader(label [, flags])`, `ui.BeginPopup`/`ui.EndPopup`, `ui.MenuItem(label [, selected [, enabled]])` exist. `hailstone.alt_abilities()` (read: `name`, `rank` held, `activated`), `Me.Gem(n).Skill()` (bard songs: 12, 41, 49, 54, 70) and `Me.CombatAbility(n)` (n up to 300) feed the Abilities tab's pickers.
- **Lua 5.5:** no `io`, `load`, `string.dump`; `os` has only `clock`, `time`, `date`, `difftime`.
- **Never block:** a script that does not yield within 5 s is stopped. Only `mq.delay` in the main loop.
- **Paced:** spawn search and the zone scan (`hailstone.spawns`, `w.scan`) at most every 500 ms (`C.SCAN_MS`), dashboard strings rebuilt every 500 ms; nothing heavy in the draw callback.
- **Fail safe:** an error in a tick is reported once and stops farming (`init.lua`); an error in a tab is reported and the rest of the window still draws (`lib/guard.lua`).

## 4. Mandatory pre-completion audit

Before marking any task or PR complete, run and confirm all of these:

1. **Forbidden pattern scan** over all `.lua` files — zero matches:
   `grep -rnE "os\.execute|io\.popen|package\.loadlib|ffi\.|loadstring|dofile|http://|https://|socket|curl|wget|webhook|os\.getenv" --include="*.lua" .`
2. **Path safety:** file access only in `lib/storage.lua`, through its fixed relative names.
3. **Manifest & docs sync:** the permissions match across `constants.lua`, `release.yml`, `PRIVACY.md`, `README.md` and the Privacy tab.
4. **Silent chat:** no `/tell`, `/gu`, `/ooc`, `/shout`, `/say` (or any chat command) in the code; the gate's `VERBS` holds none.
5. **Tests:** `python tools/run_tests.py` (or `lua tests/run_tests.lua`) passes, and `bash tools/privacy_audit.sh` prints PASS (it runs checks 1–4).
6. Include a brief **Privacy Audit Pass** note in the final response confirming checks 1–4 passed.

## 5. Releasing

- Set `M.VERSION` in `addon/constants.lua` and add a `## <version>` heading to `CHANGELOG.md`, commit, then push a tag `v<version>`. `.github/workflows/release.yml` tests, packs `addon/` with Hailstone's `tools/make_addon.py`, and makes a **draft** release with `hailstone-addon.txt` and `swarmfarm-<version>.zip`.
- Sign and publish from the maintainer's computer: `python tools/sign_manifest.py release v<version> <secret-key-file>`. Never commit a secret key (`*.secret` is ignored), and never change the signing key once released: Hailstone refuses updates signed with another key.
- In game testing: `python tools/install_dev.py <hailstone-folder>`, then `/lua run swarmfarm-dev`. Never copy files into the store's install folder.
