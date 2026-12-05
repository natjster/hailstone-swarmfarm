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
function fake_ui.Button(label) return M.press[label] == true end
fake_ui.SmallButton = fake_ui.Button
function fake_ui.Selectable(label) return M.press[label] == true end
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
hs.player = function() return { xtarget_slots = 0 } end
hs.xtarget = function() return nil end
hs.item = function() return nil end

function M.reset()
    mq.now = 0
    mq.sent, mq.pickled = {}, {}
    mq.configDir = "C:/Games/Hailstone/scripts/config"
    mq.TLO = default_tlo
    mq.bind, mq.delay, mq.imgui.init = defaults.bind, defaults.delay, defaults.init
    hs.used, hs.chat_lines = {}, {}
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
    return w
end

-- Puts mobs on me: {id, dist} each.
function M.on_me(w, list)
    w.haters = {}
    for _, m in ipairs(list) do
        w.haters[#w.haters + 1] = { id = m[1], name = "a mob " .. m[1], x = 0, y = 0, z = 0, dist = m[2] or 10 }
        w.mobs[m[1]] = { dist = m[2] or 10, alive = true }
    end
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
