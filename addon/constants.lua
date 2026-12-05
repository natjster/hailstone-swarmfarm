-- SwarmFarm: names and fixed values shared by every module. Pure: no Hailstone globals.

local M = {}

M.NAME = "swarmfarm"
M.TITLE = "SwarmFarm"
M.VERSION = "0.1.0"

-- What the add-on manifest asks for. The Safety & Privacy tab shows this list, and
-- tools/privacy_audit.sh checks that the release workflow packs the same one.
M.CAPS = "read,commands,target,actions,move,ui"

-- The states of the farming loop (state_machine.lua).
M.STATES = {
    IDLE = "IDLE",
    PREP = "PREP",
    PULL = "PULL_SWEEP",
    GATHER = "GATHER_STACK",
    BURN = "SWARM_BURN",
    LOOT = "LOOT",
    RECOVER = "RECOVER_WAIT",
    EMERGENCY = "EMERGENCY_RECOVER",
}

-- Each state counts towards one phase of the time split on the dashboard.
M.PHASE_OF = {
    PREP = "recover",
    PULL_SWEEP = "pull",
    GATHER_STACK = "gather",
    SWARM_BURN = "burn",
    EMERGENCY_RECOVER = "burn",
    LOOT = "loot",
    RECOVER_WAIT = "recover",
}
M.PHASES = { "pull", "gather", "burn", "loot", "recover" }
M.PHASE_LABEL = { pull = "Pull", gather = "Gather", burn = "Burn", loot = "Loot", recover = "Recover / wait" }

-- Kill Rotation Queue entries.
M.ENTRY_KINDS = { "spell", "song", "aa", "disc", "item", "melody" }
M.ENTRY_KIND_LABEL = { spell = "Spell", song = "Song", aa = "AA", disc = "Discipline", item = "Clicky item",
    melody = "Melody (gems)" }
M.ENTRY_PHASES = { "pre_burn", "burn", "emergency", "recover" }
M.ENTRY_PHASE_LABEL = { pre_burn = "Pre-burn (pack settling)", burn = "Burn", emergency = "Emergency",
    recover = "Recovery" }

M.BURN_MODES = { "rotation", "passive" }
M.BURN_MODE_LABEL = { rotation = "Kill Rotation Queue", passive = "Passive (melee / riposte / damage shield)" }
M.LEASH_MODES = { "camp", "roam" }
M.LEASH_LABEL = { camp = "Around my start point", roam = "Anywhere near me" }
M.GATHER_AT = { "camp", "here" }
M.GATHER_LABEL = { camp = "Back at my start point", here = "Where I stand" }
M.PET_MODES = { "hold", "ignore" }
M.PET_LABEL = { hold = "Hold the pet back while pulling", ignore = "Leave the pet alone" }

-- Timing (milliseconds unless named otherwise).
M.TICK_MS = 100
M.SCAN_MS = 500            -- how often a pull looks for the next mob
M.SKIP_MS = 300000         -- a mob given up on is left alone this long
M.SAVE_DEBOUNCE_MS = 1500
M.RENAV_MS = 2000          -- a pull walk that stopped is sent again at most this often
M.CLEAR_MS = 1500          -- the extended target list must stay empty this long to end a burn

M.MAX_PROFILES = 50
M.MAX_ENTRIES = 40
M.MAX_IGNORE = 200
M.MAX_CANDIDATES = 12      -- nearest mobs looked at per scan

return M
