local storage = require("lib.storage")
local fakes = require("fakes")

local M = {}

function M.shared_config_folder_gets_its_own_subfolder(T)
    fakes.mq.configDir = "C:/Games/Hailstone/scripts/config"
    T.eq(storage.path("settings"), "swarmfarm/settings.lua")
    fakes.mq.configDir = "C:/Games/Hailstone/scripts/config/"
    T.eq(storage.path("profiles"), "swarmfarm/profiles.lua")
end

function M.own_config_folder_is_used_as_it_is(T)
    fakes.mq.configDir = "C:/Games/Hailstone/scripts/config/swarmfarm"
    T.eq(storage.path("settings"), "settings.lua")
    fakes.mq.configDir = "C:\\Games\\Hailstone\\scripts\\config\\swarmfarm-dev\\"
    T.eq(storage.path("debug"), "debug_log.lua")
end

function M.paths_are_relative_and_fixed(T)
    for _, which in ipairs({ "settings", "profiles", "debug" }) do
        local p = storage.path(which)
        T.no(p:find("^[/\\]") or p:find("%a:") or p:find("%.%."), "relative: " .. p)
    end
end

function M.character_key_holds_no_name(T)
    local k = storage.character_key("Triune", "Bobbo")
    T.lacks(k, "Bobbo")
    T.lacks(k, "Triune")
    T.eq(k, storage.character_key("Triune", "Bobbo"))
    T.yes(k ~= storage.character_key("Triune", "Alice"))
    T.yes(k:match("^c%x%x%x%x%x%x%x%x$"))
    T.eq(storage.character_key("Triune", ""), nil)
end

function M.debug_log_is_scrubbed(T)
    storage.save_debug({ "Bobbo stopped", "could not read C:\\Users\\Bob\\x" }, { "Bobbo" })
    local t = fakes.mq.pickled[storage.path("debug")]
    T.yes(t)
    T.lacks(t.lines[1], "Bobbo")
    T.lacks(t.lines[2], "Users")
end

function M.missing_files_load_as_defaults(T)
    fakes.mq.configDir = "C:/nowhere/scripts/config"
    local s = storage.load_settings()
    T.eq(s.debug_log_file, false)
    local st = storage.load_profiles()
    T.yes(st.list)
end

function M.saver_debounces(T)
    local count = 0
    local s = storage.saver(function() count = count + 1 end, 1500)
    s.mark(0)
    s.mark(1000)
    s.tick(1000)
    T.eq(count, 0)
    s.tick(1500)
    T.eq(count, 1)
    s.tick(5000)
    T.eq(count, 1)
    s.mark(6000)
    s.flush()
    T.eq(count, 2)
end

return M
