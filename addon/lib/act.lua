-- SwarmFarm: the one place that sends anything to the game. Every command line passes a gate first:
--   * its verb is on a short allowlist (walking, targeting, casting, attacking, the bandolier, the pet);
--     never a chat channel, never /tell, /say, /ooc, /shout, /gu, /g, /rs, never /lua or a macro;
--   * it holds no "${" (no macro data), no control character or new line, and only one "/", so it can
--     never carry a second command.
-- A dry run sends nothing: the line is only remembered for the debug list.
-- The privacy audit (tools/privacy_audit.sh) checks that no other file calls mq.cmd.

local mq = require("mq")
local hs = require("hailstone")

local M = {}

M.VERBS = {
    nav = true, target = true, cast = true, stopcast = true, melody = true, stopsong = true,
    useitem = true, attack = true, bandolier = true, pet = true, sit = true, stand = true,
}

local MAX_RECENT = 12

local Act = {}
Act.__index = Act

-- `send(line)` and `use(kind, name)` default to the client's; tests pass fakes.
function M.new(send, use)
    return setmetatable({
        dry = false,
        recent = {},      -- the last lines, newest last: {text, dry}
        refused = 0,
        _send = send or function(line) mq.cmd(line) end,
        _use = use or function(kind, name) return hs.use_ability(kind, name) == true end,
    }, Act)
end

-- Nil when `line` may be sent; else why not.
function M.check(line)
    if type(line) ~= "string" or #line > 200 then return "not a command" end
    local verb = line:match("^/(%a+)")
    if not verb or not M.VERBS[verb:lower()] then return "verb not allowed" end
    if line:find("${", 1, true) then return "macro data" end
    if line:find("[%c]") then return "control character" end
    if select(2, line:gsub("/", "")) ~= 1 then return "more than one command" end
    return nil
end

function Act:_remember(text)
    local r = self.recent
    r[#r + 1] = { text = text, dry = self.dry }
    if #r > MAX_RECENT then table.remove(r, 1) end
end

-- Sends `line` when the gate lets it through; returns true when it went (or would have, in a dry run).
function Act:cmd(line)
    if M.check(line) then
        self.refused = self.refused + 1
        return false
    end
    self:_remember(line)
    if self.dry then return true end
    self._send(line)
    return true
end

local function whole(n)
    n = tonumber(n)
    if not n or n ~= n then return nil end
    return math.floor(n)
end

function Act:nav_to_spawn(id, distance)
    id = whole(id)
    if not id or id <= 0 then return false end
    return self:cmd(string.format("/nav id %d distance=%d", id, math.max(5, whole(distance) or 15)))
end

function Act:nav_to_loc(x, y, z)
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if not (x and y and z) then return false end
    return self:cmd(string.format("/nav locxyz %.1f %.1f %.1f", x, y, z))
end

function Act:nav_stop()
    return self:cmd("/nav stop")
end

function Act:target(id)
    id = whole(id)
    if not id or id <= 0 then return false end
    return self:cmd("/target id " .. id)
end

function Act:cast_gem(gem)
    gem = whole(gem)
    if not gem or gem < 1 or gem > 14 then return false end
    return self:cmd("/cast " .. gem)
end

-- An AA ("aa") or discipline ("disc") by name, as its hot button would use it.
function Act:use(kind, name)
    if (kind ~= "aa" and kind ~= "disc") or type(name) ~= "string" or name == "" then return false end
    self:_remember("use " .. kind .. " " .. name)
    if self.dry then return true end
    return self._use(kind, name)
end

function Act:use_item(slot, sub)
    slot, sub = whole(slot), whole(sub)
    if not slot or slot < 0 then return false end
    return self:cmd("/useitem " .. slot .. (sub and (" " .. sub) or ""))
end

-- `gems`: "1 2 3" (gem numbers only).
function Act:melody(gems)
    if type(gems) ~= "string" or not gems:match("^[%d ]+$") or not gems:match("%d") then return false end
    return self:cmd("/melody " .. gems)
end

function Act:stop_song()
    return self:cmd("/stopsong")
end

function Act:bandolier(name)
    if type(name) ~= "string" or name == "" then return false end
    return self:cmd("/bandolier activate " .. name)
end

function Act:pet_hold(on)
    return self:cmd(on and "/pet hold on" or "/pet hold off")
end

function Act:attack(on)
    return self:cmd(on and "/attack on" or "/attack off")
end

function Act:sit()
    return self:cmd("/sit")
end

function Act:stand()
    return self:cmd("/stand")
end

return M
