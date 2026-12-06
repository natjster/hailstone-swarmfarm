-- SwarmFarm: what this client and server allow, for the Privacy tab and the Farm tab's Start button.
-- Read only, and only about the game: the server's SwarmFarm rule, whether the zone has a navigation
-- mesh, and whether the client answers the calls SwarmFarm uses.

local mq = require("mq")
local hs = require("hailstone")
local C = require("constants")

local M = {}

-- The server may switch SwarmFarm off with "[swarmfarm] enabled = off" in its hailstone.cfg.
function M.server_allows()
    local ok, v = pcall(hs.server_rule, "swarmfarm", "enabled")
    if not ok or type(v) ~= "string" then return true end
    v = v:lower()
    return not (v == "off" or v == "no" or v == "0" or v == "false")
end

-- One line per check: {label, ok, note}.
function M.checks()
    local out = {}
    -- `problem`: what the Farm tab says, next to Start, when the check fails.
    local function add(label, ok, note, problem)
        out[#out + 1] = { label = label, ok = ok, note = note or "", problem = problem }
    end
    add("The server allows SwarmFarm", M.server_allows(), "[swarmfarm] enabled in the server's rules",
        "This server has switched SwarmFarm off.")
    local nav = mq.TLO.Navigation
    local mesh = nav and nav.MeshLoaded() == true
    add("This zone has a navigation mesh", mesh, mesh and "" or "pulls need one; Hailstone builds it as you explore",
        "This zone has no navigation map yet, so SwarmFarm cannot walk to mobs. Hailstone builds one as you explore.")
    local okx = pcall(hs.xtarget, 1)
    add("The extended target list can be read", okx, okx and "" or "kills and the pack size come from it",
        "The extended target list cannot be read, so SwarmFarm cannot count the mobs on you.")
    return out
end

-- The facts the Privacy tab lists. They describe the code in this folder; the privacy audit
-- (tools/privacy_audit.sh) keeps them true.
M.FACTS = {
    "No network: SwarmFarm never connects anywhere, and has no updater of its own (the add-on store updates it).",
    "No other programs: it never starts a program or a shell.",
    "Files: only settings.lua, profiles.lua and (when you switch it on) debug_log.lua, in SwarmFarm's own config folder.",
    "Saved files are read as plain data, never run as code. Imported profiles too.",
    "Silent: it never types in any chat channel or sends a tell. Its messages show only on your screen.",
    "Commands it sends go through one gate: walking, targeting, casting, attacking, sitting, the bandolier and the pet. Nothing else gets through.",
    "Shared profiles carry no character names, server or account details, or folder paths.",
    "The debug log is off unless you switch it on, and is scrubbed of names and folder paths.",
    "Permissions it asks for: " .. C.CAPS .. ".",
}

M.PERMISSIONS = {
    { "read", "see your character (its memorized spells, AAs, disciplines and items too, for the Abilities tab), the mobs and players in your zone, and your extended target list" },
    { "commands", "add the /swarmfarm command" },
    { "target", "target the mob it pulls or burns" },
    { "actions", "cast, use AAs, discs and clickies, sing a melody, attack, switch the bandolier, hold the pet" },
    { "move", "walk to a mob and back (/nav), sit and stand" },
    { "ui", "its window and its entry in the Hailstone menu" },
}

return M
