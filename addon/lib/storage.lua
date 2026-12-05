-- SwarmFarm: saving and loading, only inside SwarmFarm's own config folder.
--
-- Writes go through mq.pickle and reads through loadfile(path, "t", {}): plain data in an empty
-- environment, so a saved file can never run code. Paths are relative, so the client puts them under
-- mq.configDir and nowhere else; the names are fixed here (no profile name ever becomes a file name),
-- so nothing a player types can reach a path.
--
-- A store-installed add-on's mq.configDir is already its own folder (scripts/config/swarmfarm/). A
-- script copied in by hand shares scripts/config/, so SwarmFarm adds "swarmfarm/" itself.
--
--   settings.lua    the window's state, and which profile each character last used. Characters are
--                   kept as a short code worked out from the server and character name, never the names.
--   profiles.lua    every profile.
--   debug_log.lua   only when the player switches the debug log on (off by default): the last lines of
--                   SwarmFarm's own log, scrubbed of folder paths and names. Rewritten, never appended.

local mq = require("mq")
local config = require("config")
local redact = require("lib.redact")

local M = {}

M.FILES = { settings = "settings.lua", profiles = "profiles.lua", debug = "debug_log.lua" }

local function base()
    local dir = type(mq.configDir) == "string" and mq.configDir:gsub("[/\\]+$", "") or ""
    local last = dir:match("([^/\\]+)$") or ""
    if last:lower() == "swarmfarm" or last:lower() == "swarmfarm-dev" then return "" end
    return "swarmfarm/"
end

function M.path(which)
    return base() .. M.FILES[which]
end

local function read(which)
    local chunk = loadfile(M.path(which), "t", {})
    if not chunk then return nil end
    local ok, data = pcall(chunk)
    if ok and type(data) == "table" then return data end
    return nil
end

local warned = false

-- Saves `data` (a table of plain values). `log` gets one line the first time a save fails.
local function write(which, data, log)
    local ok, err = pcall(mq.pickle, M.path(which), data)
    if not ok and not warned and log then
        warned = true
        log("Could not save SwarmFarm's " .. which .. " (" .. redact.paths(tostring(err)) .. ").")
    end
    return ok
end

function M.load_settings()
    return config.repair_settings(read("settings"))
end

function M.load_profiles()
    return config.repair_store(read("profiles"))
end

function M.save_settings(s, log)
    return write("settings", s, log)
end

function M.save_profiles(store, log)
    return write("profiles", store, log)
end

-- The debug log: `lines` are scrubbed again here, whatever the caller did.
function M.save_debug(lines, names, log)
    local out = {}
    for i, l in ipairs(lines) do out[i] = redact.all(tostring(l), names) end
    return write("debug", { lines = out }, log)
end

-- A character's key in settings.active: a 32-bit FNV-1a code of "<server>/<character>" in hex, so the
-- file never holds either name.
function M.character_key(server, name)
    if type(name) ~= "string" or name == "" then return nil end
    local h = 2166136261
    local s = (server or "") .. "/" .. name
    for i = 1, #s do
        h = ((h ~ s:byte(i)) * 16777619) & 0xffffffff
    end
    return string.format("c%08x", h)
end

-- Debounced saving: mark() after a change, tick() every loop.
function M.saver(save, delay_ms)
    local S = { dirty_at = nil }
    function S.mark(now) S.dirty_at = S.dirty_at or now end
    function S.tick(now)
        if S.dirty_at and now - S.dirty_at >= delay_ms then
            S.dirty_at = nil
            save()
        end
    end
    function S.flush()
        if S.dirty_at then
            S.dirty_at = nil
            save()
        end
    end
    return S
end

return M
