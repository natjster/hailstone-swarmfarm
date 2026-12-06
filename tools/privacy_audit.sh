#!/usr/bin/env bash
# Pre-publish privacy & hygiene gate for SwarmFarm. Every check must pass; a search that fails to run
# is a failure, never a pass.
#
#   1. The mandatory grep (AGENTS.md): no shell, native code, network or environment calls in any .lua.
#   2. No local OS paths, private IPs, secrets or proprietary EQ file names anywhere in the repository.
#   3. Only text (.lua) files inside addon/.
#   4. The add-on calls only what its permissions cover, through the places meant for it:
#      mq.cmd and hailstone.use_ability only in lib/act.lua (the command gate), files only in
#      lib/storage.lua, and no chat command anywhere.
#   5. The manifest's permissions, PRIVACY.md and the Safety & Privacy tab name the same list.
#
# Inside a git work tree it checks tracked and untracked (not ignored) files; outside one, every file.
set -uo pipefail # no -e: grep's exit status (0 match, 1 none, 2+ error) is checked by hand

cd "$(dirname "$0")/.." || { echo "FAIL: cannot enter the repository folder."; exit 1; }
echo "Running SwarmFarm's privacy & hygiene audit..."

if [ ! -f addon/init.lua ]; then
    echo "FAIL: addon/init.lua is missing!"
    exit 1
fi

checked() { # $1: grep's status, $2: what failed
    case $1 in
        0) echo "FAIL: $2"; exit 1 ;;
        1) ;;
        *) echo "FAIL: the search could not run (exit $1), so nothing was checked."; exit 1 ;;
    esac
}

# 1. The mandatory grep, over every .lua file (tests included).
MANDATORY='os\.execute|io\.popen|package\.loadlib|ffi\.|loadstring|dofile|http://|https://|socket|curl|wget|webhook|os\.getenv'
grep -rnE --include='*.lua' --exclude-dir=.git "$MANDATORY" .
checked $? "shell, native code, network or environment call found in a .lua file (check 1)."
echo "  1. mandatory grep: 0 matches"

# 2. Local paths, private IPs, secrets, EQ files.
PATTERN='([A-Za-z]:\\Users\\|/home/[A-Za-z0-9._-]+|/Users/[A-Za-z0-9._-]+|192\.168\.|10\.[0-9]+\.[0-9]+\.|172\.(1[6-9]|2[0-9]|3[01])\.|BEGIN .*PRIVATE KEY|ghp_[A-Za-z0-9]+|eqgame\.exe|spells_us\.txt|eqclient\.ini)'
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git grep --untracked -nEi "$PATTERN" -- . ':(exclude)tools/privacy_audit.sh'
    status=$?
else
    grep -rnEi --exclude-dir=.git --exclude=privacy_audit.sh "$PATTERN" .
    status=$?
fi
checked $status "local path, private IP, secret or EQ file name found (check 2)."
echo "  2. no local paths, IPs, secrets or EQ files"

# 3. addon/ holds .lua text files only.
files=$(find addon -type f) || { echo "FAIL: cannot list addon/."; exit 1; }
if printf '%s\n' "$files" | grep -vE '\.lua$'; then
    echo "FAIL: only .lua files belong in addon/ (check 3)."
    exit 1
fi
echo "  3. addon/ holds only .lua files"

# 4. What each file may call. Comments are taken out first. This guards against mistakes; it is not
# proof against a call disguised on purpose, so read changes to lib/act.lua, lib/storage.lua and
# lib/world.lua too.
MQ_OK='gettime|bind|unbind|delay|imgui|pickle|configDir|TLO|cmd'
HS_OK='player|xtarget|item|spawns|spell|use_ability|server_rule|menu|chat'
OWN='constants|config|state_machine|nav_pull|combat_engine|grab|loot_cycle|telemetry|introspect|ui|lib\.[a-z_]+|presets\.[a-z_]+'
FORBID='(^|[^.:_A-Za-z])(io|package|debug)\.|(^|[^.:_A-Za-z])os\.[a-z]+[^a-z]|(^|[^.:_A-Za-z])(loadstring|dofile|setfenv|rawset|_ENV)([^A-Za-z_]|$)|(^|[^.:_A-Za-z])load[[:space:]]*\(|string\.dump|(^|[^.:_A-Za-z])(mq|hs)[[:space:]]*\[|[Cc]lipboard|OpenURL|OpenUrl|mq\._|cmdf'
CHAT='["'"'"']/(say|tell|t|ooc|shout|gu|guildsay|g|gsay|rs|rsay|auction|auc|reply|r|chat|ch|emote|em|me|lua|mac|macro|exit|quit|camp)([[:space:]"'"'"']|$)'
api_fail=0
while IFS= read -r f; do
    code=$(sed -E 's/--.*$//' "$f") || { echo "FAIL: cannot read $f."; exit 1; }
    bad=$(printf '%s\n' "$code" | grep -nE "$FORBID" | grep -vE '(^|[^.:_A-Za-z])os\.(clock|date)\(')
    bad+=$(printf '%s\n' "$code" | grep -noE '(^|[^.:_A-Za-z])mq\.[A-Za-z_]+' | grep -vE "mq\.($MQ_OK)\$")
    bad+=$(printf '%s\n' "$code" | grep -noE '(^|[^.:_A-Za-z])hs\.[A-Za-z_]+' | grep -vE "hs\.($HS_OK)\$")
    bad+=$(printf '%s\n' "$code" | grep -nE "$CHAT")
    reqs=$(printf '%s\n' "$code" | grep -noE 'require([[:space:]]*[(,]?[[:space:]]*["'"'"'][^"'"'"']*|.)')
    case $f in
        addon/init.lua|addon/introspect.lua|addon/lib/world.lua|addon/lib/act.lua|addon/lib/storage.lua)
            bad+=$(printf '%s\n' "$reqs" | grep -vE "require[[:space:]]*[(,]?[[:space:]]*[\"']($OWN|mq|hailstone)\$") ;;
        *)
            bad+=$(printf '%s\n' "$reqs" | grep -vE "require[[:space:]]*[(,]?[[:space:]]*[\"']($OWN)\$") ;;
    esac
    if [ "$f" != addon/lib/storage.lua ]; then
        bad+=$(printf '%s\n' "$code" | grep -nE '(^|[^A-Za-z_])(loadfile|pickle)([^A-Za-z_]|$)')
    fi
    if [ "$f" != addon/lib/act.lua ]; then
        bad+=$(printf '%s\n' "$code" | grep -nE '(^|[^A-Za-z_])(mq\.cmd|use_ability)([^A-Za-z_]|$)')
    fi
    if [ -n "$bad" ]; then
        echo "FAIL: $f uses something outside SwarmFarm's rules:"
        printf '%s\n' "$bad" | sed 's/^/    /'
        api_fail=1
    fi
done < <(find addon -name '*.lua' | sort)
if [ "$api_fail" -ne 0 ]; then
    echo "FAIL: see check 4 of tools/privacy_audit.sh."
    exit 1
fi
# The command gate's own allowlist holds no chat verb.
verbs=$(grep -A3 '^M.VERBS = {' addon/lib/act.lua) || { echo "FAIL: the command gate's VERBS list is missing."; exit 1; }
if printf '%s\n' "$verbs" | grep -nE '(^|[^a-z_])(say|tell|ooc|shout|gu|guildsay|g|gsay|rs|rsay|auction|reply|chat|lua|mac|macro|exit|quit|camp)[[:space:]]*='; then
    echo "FAIL: a chat or script verb is on the command gate's allowlist (check 4)."
    exit 1
fi
echo "  4. calls stay within the permissions; commands only through the gate; no chat verbs"

# 5. One permission list everywhere.
caps=$(sed -nE 's/^M\.CAPS = "([a-z,]+)".*/\1/p' addon/constants.lua)
[ -n "$caps" ] || { echo "FAIL: M.CAPS not found in addon/constants.lua."; exit 1; }
for f in .github/workflows/release.yml PRIVACY.md README.md; do
    if [ ! -f "$f" ]; then echo "FAIL: $f is missing (check 5)."; exit 1; fi
done
grep -qE -- "--caps[[:space:]]+$caps([[:space:]]|$)" .github/workflows/release.yml \
    || { echo "FAIL: release.yml does not pack --caps $caps (check 5)."; exit 1; }
grep -qF "$caps" PRIVACY.md || { echo "FAIL: PRIVACY.md does not name the permissions $caps (check 5)."; exit 1; }
grep -qF "$caps" README.md || { echo "FAIL: README.md does not name the permissions $caps (check 5)."; exit 1; }
for cap in ${caps//,/ }; do
    grep -qE "\{ \"$cap\"," addon/introspect.lua \
        || { echo "FAIL: the Safety & Privacy tab does not explain the permission $cap (check 5)."; exit 1; }
done
echo "  5. manifest, PRIVACY.md, README.md and the Safety & Privacy tab agree: $caps"

echo "PASS: Privacy & hygiene audit succeeded."
