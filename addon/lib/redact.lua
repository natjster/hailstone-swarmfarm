-- Takes the player's own details out of text before it leaves SwarmFarm's memory: shared profile
-- text, the optional debug log file, and the lines it prints in the chat window (which screenshots,
-- streams and Hailstone's own log can carry).
--
-- paths(text)        cuts file paths down to the part inside Hailstone's folder, and home folders to ~
--                    (taken from hailstone-fct's core/redact.lua).
-- names(text, list)  replaces each listed name (the character's, the server's, other players') with
--                    "<name>", as a whole word, in any case.
-- all(text, list)    both.
-- Pure: no Hailstone globals.

local M = {}

local IN_PATH = '[^:\r\n"<>|?*]'
local IN_NAME = '[^/\\:\r\n"<>|?*]'

function M.paths(text)
    local s = tostring(text)
    s = s:gsub("%a:[/\\]" .. IN_PATH .. "-[/\\](scripts[/\\])", "%1")
    s = s:gsub("\\\\" .. IN_PATH .. "-[/\\](scripts[/\\])", "%1")
    s = s:gsub("%.%.%." .. IN_PATH .. "-[/\\](scripts[/\\])", "%1")
    s = s:gsub("%a:[/\\][Uu][Ss][Ee][Rr][Ss][/\\]" .. IN_NAME .. "+", "~")
    s = s:gsub("/var/home/[^/%s]+", "~")
    s = s:gsub("/home/[^/%s]+", "~")
    s = s:gsub("/Users/[^/%s]+", "~")
    s = s:gsub("/run/media/[^/%s]+", "/run/media/~")
    s = (" " .. s):gsub("([%s\"'(=])~?/[^:\r\n\"]-/(scripts/)", "%1%2")
    return s:sub(2)
end

-- A Lua pattern that matches `name` in any case: "Bob" -> "[Bb][Oo][Bb]".
local function any_case(name)
    return (name:gsub("%a", function(c) return "[" .. c:upper() .. c:lower() .. "]" end)
        :gsub("[%^%$%(%)%%%.%+%-%*%?]", "%%%0"))
end

function M.names(text, list)
    local s = tostring(text)
    for _, name in ipairs(list or {}) do
        -- Very short names would hit ordinary words; EQ names are at least 4 letters.
        if type(name) == "string" and #name >= 3 then
            s = s:gsub("%f[%w]" .. any_case(name) .. "%f[^%w]", "<name>")
        end
    end
    return s
end

function M.all(text, list)
    return M.names(M.paths(text), list)
end

-- True when the text still holds something path-shaped or one of the names: the export checks its
-- own output with this before showing it.
function M.leaks(text, list)
    local s = tostring(text)
    -- "//" also catches a network path whose backslashes became slashes.
    if s:find("%a:[/\\]") or s:find("/home/") or s:find("/Users/") or s:find("\\\\") or s:find("//", 1, true) then
        return true
    end
    for _, name in ipairs(list or {}) do
        if type(name) == "string" and #name >= 3 and s:find("%f[%w]" .. any_case(name) .. "%f[^%w]") then
            return true
        end
    end
    return false
end

return M
