-- SwarmFarm: names and fixed values shared by every module. Pure: no Hailstone globals.

local M = {}

M.NAME = "swarmfarm"
M.TITLE = "SwarmFarm"
M.VERSION = "0.3.0"

-- What the add-on manifest asks for. The Privacy tab shows this list, and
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
-- What the window calls each state.
M.STATE_LABEL = {
    IDLE = "Stopped",
    PREP = "Getting ready",
    PULL_SWEEP = "Pulling",
    GATHER_STACK = "Gathering the pack",
    SWARM_BURN = "Burning",
    LOOT = "Looting",
    RECOVER_WAIT = "Resting",
    EMERGENCY_RECOVER = "EMERGENCY",
}
M.PHASES = { "pull", "gather", "burn", "loot", "recover" }
M.PHASE_LABEL = { pull = "Pull", gather = "Gather", burn = "Burn", loot = "Loot", recover = "Recover / wait" }

-- The abilities list (the Kill Rotation Queue) entries.
M.ENTRY_KINDS = { "spell", "song", "aa", "disc", "item", "melody" }
M.ENTRY_KIND_LABEL = { spell = "Spell", song = "Song", aa = "AA", disc = "Discipline", item = "Clicky item",
    melody = "Bard melody (gem numbers)" }
M.ENTRY_PHASES = { "pre_burn", "burn", "emergency", "recover" }
M.ENTRY_PHASE_LABEL = { pre_burn = "Before the fight (while the pack bunches up)", burn = "During the fight",
    emergency = "Emergency (below the emergency health line)", recover = "While resting" }
M.ENTRY_PHASE_SHORT = { pre_burn = "before the fight", burn = "during the fight", emergency = "emergency",
    recover = "while resting" }

M.BURN_MODES = { "rotation", "passive" }
M.BURN_MODE_LABEL = { rotation = "With my abilities list", passive = "Let them hit me (melee, riposte, damage shield)" }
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

-- Limits of the pull settings.
M.MAX_TARGET = 400         -- "Mobs to gather"
M.MAX_HARD_CAP = 500       -- "Burn at once above"
M.MAX_RADIUS = 5000        -- "Range" (how far it looks)

-- The pack: mobs on me beyond the 20 the game's extended target list holds (grab.lua).
M.PACK_MAX = 600           -- mobs tracked at most
M.PACK_FAR = 250           -- a tracked mob farther than this ...
M.PACK_FAR_MS = 20000      -- ... for this long has lost interest
M.PACK_STILL_MS = 6000     -- a mob hit this long ago that has not moved and is not next to me was not pulled
M.PACK_STILL_MOVE = 3      -- "not moved": within this of where it was hit
M.PACK_NEAR = 40           -- "next to me"
M.PASS_MS = 20000          -- a mob walked past while the grab clicky recharged is not walked to again this long

return M
