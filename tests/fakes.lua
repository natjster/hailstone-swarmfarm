-- Fakes for the tests: the client's "mq" and "hailstone" modules, the `ui` table, a world snapshot and
-- an act recorder.

local M = {}

-- ------------------------------------------------------------------ mq and hailstone

local mq = {
    configDir = "C:/Games/Hailstone/scripts/config",
    now = 0,
    sent = {},       -- mq.cmd lines
    pickled = {},    -- path -> table
}
function mq.cmd(line) mq.sent[#mq.sent + 1] = line end
function mq.gettime() return mq.now end
function mq.pickle(path, t) mq.pickled[path] = t end
function mq.delay() end
function mq.bind() end
function mq.unbind() end
mq.imgui = { init = function() end }

local hs = {
    used = {},       -- {kind, name}
    chat_lines = {},
}
function hs.use_ability(kind, name)
    hs.used[#hs.used + 1] = { kind, name }
    return true
end
function hs.chat(text) hs.chat_lines[#hs.chat_lines + 1] = text end
function hs.server_rule() return nil end
function hs.menu() end

M.mq, M.hs = mq, hs

-- ------------------------------------------------------------------ ui
-- Every widget returns what it was given (nothing pressed, nothing changed); `M.press[label]` makes a
-- button or selectable report a press. Begin/End pairs are counted to catch an unbalanced window.

M.press = {}
M.depth = 0

local function flags()
    return setmetatable({}, { __index = function() return 1 end })
end

local fake_ui = {
    Cond = flags(), TableFlags = flags(), InputTextFlags = flags(), TreeNodeFlags = flags(),
    WindowFlags = flags(), TableColumnFlags = flags(),
}
function fake_ui.Begin() M.depth = M.depth + 1 return true, true end
function fake_ui.End() M.depth = M.depth - 1 end
function fake_ui.BeginTabBar() M.depth = M.depth + 1 return true end
function fake_ui.EndTabBar() M.depth = M.depth - 1 end
function fake_ui.BeginTabItem() M.depth = M.depth + 1 return true end
function fake_ui.EndTabItem() M.depth = M.depth - 1 end
function fake_ui.BeginCombo() M.depth = M.depth + 1 return true end
function fake_ui.EndCombo() M.depth = M.depth - 1 end
function fake_ui.BeginTable() M.depth = M.depth + 1 return true end
function fake_ui.EndTable() M.depth = M.depth - 1 end
function fake_ui.TreeNode() M.depth = M.depth + 1 return true end
function fake_ui.TreePop() M.depth = M.depth - 1 end
function fake_ui.PushID() M.depth = M.depth + 1 end
function fake_ui.PopID() M.depth = M.depth - 1 end
function fake_ui.PushTextWrapPos() M.depth = M.depth + 1 end
function fake_ui.PopTextWrapPos() M.depth = M.depth - 1 end
function fake_ui.BeginPopup() M.depth = M.depth + 1 return true end
function fake_ui.EndPopup() M.depth = M.depth - 1 end
function fake_ui.CollapsingHeader() return true end  -- every folded section drawn, so every one is tested
function fake_ui.Button(label) return M.press[label] == true end
fake_ui.SmallButton = fake_ui.Button
function fake_ui.Selectable(label) return M.press[label] == true end
function fake_ui.MenuItem(label) return M.press[label] == true end
function fake_ui.Checkbox(_, v) return v, false end
function fake_ui.SliderInt(_, v) assert(math.type(v) == "integer" or v % 1 == 0, "SliderInt needs a whole number") return v, false end
function fake_ui.SliderFloat(_, v) assert(type(v) == "number", "SliderFloat needs a number") return v, false end
function fake_ui.InputText(_, t) assert(type(t) == "string", "InputText needs a string") return t, false end
function fake_ui.InputTextMultiline(_, t) assert(type(t) == "string", "InputTextMultiline needs a string") return t, false end
M.texts = {}
local function text(s)
    assert(type(s) == "string", "text must be a string, got " .. type(s))
    M.texts[#M.texts + 1] = s
end
function fake_ui.Text(s) text(s) end
function fake_ui.TextColored(_, _, _, _, s) text(s) end
function fake_ui.BulletText(s) text(s) end
function fake_ui.SeparatorText(s) text(s) end
setmetatable(fake_ui, { __index = function() return function() end end })

function M.install()
    package.loaded.mq = mq
    package.loaded.hailstone = hs
    _G.ui = fake_ui
end

-- mq.TLO as MacroQuest shapes it: a member is reached by name, a call with an argument picks one
-- (Spawn("id 5"), Me.Gem("x")), and a call without one gives the value: values["Me.PctHPs"],
-- values["Spawn(id 5).Type"] ... (nil when not given).
function M.tlo(values)
    local function proxy(path)
        return setmetatable({}, {
            __index = function(_, k) return proxy(path == "" and k or path .. "." .. k) end,
            __call = function(_, arg)
                if arg ~= nil then return proxy(path .. "(" .. tostring(arg) .. ")") end
                return values[path]
            end,
        })
    end
    return proxy("")
end

local default_tlo = M.tlo({}) -- out of the game: every value nil
mq.TLO = default_tlo
local defaults = { bind = mq.bind, delay = mq.delay, init = mq.imgui.init }
local hs_defaults = {
    player = function() return { xtarget_slots = 0 } end,
    xtarget = function() return nil end,
    item = function() return nil end,
    spawns = function() return {} end,
    spell = function() return nil end,
}
for k, f in pairs(hs_defaults) do hs[k] = f end

function M.reset()
    mq.now = 0
    mq.sent, mq.pickled = {}, {}
    mq.configDir = "C:/Games/Hailstone/scripts/config"
    mq.TLO = default_tlo
    mq.bind, mq.delay, mq.imgui.init = defaults.bind, defaults.delay, defaults.init
    hs.used, hs.chat_lines = {}, {}
    for k, f in pairs(hs_defaults) do hs[k] = f end
    M.press, M.depth, M.texts = {}, 0, {}
end

-- ------------------------------------------------------------------ a world snapshot

function M.world(o)
    o = o or {}
    local w = {
        in_game = true,
        zone = "umbral",
        me = { id = 1, x = 0, y = 0, z = 0, hp = 100, mana = 100, endurance = 100, dead = false, casting = false,
            sitting = false, moving = false, free_slots = 20, coin = 0 },
        haters = {},
        xt = {},         -- the game's list (on_me); fresh() copies it to haters
        xt_slots = 20,
        npcs = {},       -- what scan() lists: {id, name, level, x, y, z, owned}
        players = {},    -- other players near: {id, x, y, z}
        named_ids = {},  -- id -> true: named
        hidden = {},     -- id -> true: out of sight
        grab = nil,      -- what grab_item() returns: {name, slot, ready_in, charges, max_charges, spell_info}
        target_id = 0,
        pet_id = 0,
        nav_active = false,
        mobs = {},       -- id -> {dist, alive}
        cands = {},      -- what candidates() returns
        not_ready = {},  -- name -> true
        gems = {},       -- spell name -> gem
        items = {},      -- item name -> {slot, sub}
        buffs = {},      -- name -> true
    }
    for k, v in pairs(o) do w[k] = v end
    function w.mob(id) return w.mobs[id] end
    function w.alive(id)
        local m = w.mobs[id]
        return m ~= nil and m.alive ~= false
    end
    function w.candidates(_, around)
        w.last_around = around
        return w.cands
    end
    function w.ready(e)
        if w.not_ready[e.name] then return false, "not ready" end
        return true
    end
    function w.gem_of(name) return w.gems[name] end
    function w.item(name) return w.items[name] end
    function w.has_buff(name) return w.buffs[name] == true end
    function w.scan()
        w.scans = (w.scans or 0) + 1
        return { me = { x = w.me.x, y = w.me.y, z = w.me.z }, npcs = w.npcs, players = w.players }
    end
    function w.named(id) return w.named_ids[id] == true end
    function w.seen(id) return not w.hidden[id] end
    function w.grab_item(name)
        if w.grab and w.grab.name == name then return w.grab end
        return nil
    end
    return w
end

-- A mob in the zone for scan(): at (x, y), with mobs[id] kept in step for w.mob().
function M.npc(w, id, x, y, o)
    local n = { id = id, name = "a mob " .. id, level = 50, x = x, y = y, z = 0, owned = false }
    for k, v in pairs(o or {}) do n[k] = v end
    w.npcs[#w.npcs + 1] = n
    w.mobs[id] = { dist = math.sqrt((x - w.me.x) ^ 2 + (y - w.me.y) ^ 2), alive = true }
    return n
end

-- Moves a scan mob (and its w.mob distance).
function M.move_npc(w, id, x, y)
    for _, n in ipairs(w.npcs) do
        if n.id == id then n.x, n.y = x, y end
    end
    if w.mobs[id] then w.mobs[id].dist = math.sqrt((x - w.me.x) ^ 2 + (y - w.me.y) ^ 2) end
end

-- Takes a mob out of the zone (it died).
function M.kill_npc(w, id)
    for i, n in ipairs(w.npcs) do
        if n.id == id then table.remove(w.npcs, i) break end
    end
    if w.mobs[id] then w.mobs[id].alive = false end
end

-- A grab clicky: "pb" (every mob within `reach` of me), "aoe" or "single".
function M.grab_item(w, kind, reach, radius)
    local tt = ({ pb = 4, aoe = 8, single = 5 })[kind]
    w.grab = { name = "Staff of Temperate Flux", slot = 13, ready_in = 0, charges = 0, max_charges = -1,
        spell = 999, spell_info = { name = "Temperate Flux", target_type = tt,
            range = kind == "pb" and 0 or reach, ae_range = kind == "pb" and reach or (radius or 0) } }
    w.items["Staff of Temperate Flux"] = w.grab
    return w.grab
end

-- Puts mobs on me, on the game's list: {id, dist} each.
function M.on_me(w, list)
    w.xt = {}
    for _, m in ipairs(list) do
        w.xt[#w.xt + 1] = { id = m[1], name = "a mob " .. m[1], x = 0, y = 0, z = 0, dist = m[2] or 10 }
        w.mobs[m[1]] = { dist = m[2] or 10, alive = true }
    end
    M.fresh(w)
end

-- As a new read of the game would give it: the loop puts the whole pack in w.haters each tick
-- (state_machine.track); the game's list is w.xt.
function M.fresh(w)
    w.haters = {}
    for i, h in ipairs(w.xt) do w.haters[i] = h end
end

-- The real act (lib/act.lua) with recording fakes for sending.
function M.act()
    local sent, used = {}, {}
    local act = require("lib.act").new(function(line) sent[#sent + 1] = line end,
        function(kind, name)
            used[#used + 1] = kind .. ":" .. name
            return true
        end)
    return act, sent, used
end

-- True when `list` holds `line`.
function M.sent(list, line)
    for _, l in ipairs(list) do
        if l == line then return true end
    end
    return false
end

return M
