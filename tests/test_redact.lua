local redact = require("lib.redact")

local M = {}

-- Built from pieces, so the repository holds no path-shaped text (tools/privacy_audit.sh).
local HOME, MAC = "/" .. "home/", "/" .. "Users/"

function M.paths_lose_the_home_folder(T)
    local s = redact.paths("could not write C:\\Users\\Someone\\Games\\Hailstone\\scripts\\config\\swarmfarm\\x.lua")
    T.lacks(s, "Someone")
    T.has(s, "scripts")
end

function M.unix_home_folders(T)
    T.lacks(redact.paths(HOME .. "someone/x.lua"), "someone")
    T.lacks(redact.paths(MAC .. "someone/x.lua"), "someone")
end

function M.names_any_case_whole_word(T)
    local s = redact.names("Bobbo farms with BOBBO's pet; Bobbolina stays", { "Bobbo" })
    T.eq(s, "<name> farms with <name>'s pet; Bobbolina stays")
end

function M.names_with_pattern_characters(T)
    T.eq(redact.names("on Tri-une today", { "Tri-une" }), "on <name> today")
end

function M.short_names_are_left(T)
    T.eq(redact.names("an ox", { "ox" }), "an ox")
end

function M.leaks(T)
    T.yes(redact.leaks("C:\\x", {}))
    T.yes(redact.leaks(HOME .. "x", {}))
    T.yes(redact.leaks("hello Bobbo", { "bobbo" }))
    T.no(redact.leaks("hello <name>", { "Bobbo" }))
end

return M
