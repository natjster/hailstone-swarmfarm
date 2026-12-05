-- The window drawn with a fake `ui` (tests/fakes.lua): every tab, with every list open, must draw
-- without an error and leave every Begin/Push matched by its End/Pop.

local config = require("config")
local SM = require("state_machine")
local telemetry = require("telemetry")
local preset = require("presets.ddd_swarm")
local ui_mod = require("ui")
local fakes = require("fakes")

local M = {}

local function app()
    local p = config.repair(preset)
    local a = {
        version = "test",
        settings = config.repair_settings({}),
        store = { list = { [p.name] = p } },
        P = p,
        F = SM.new(),
        T = telemetry.new(),
        why = { rotation = { "ready", "needs 4 mobs" } },
        pickers = { gems = { "Selo's Accelerating Chorus" }, clickies = { "Shadowsong Cloak" } },
        checks = { { label = "The server allows SwarmFarm", ok = true, note = "" }, { label = "Mesh", ok = false, note = "x" } },
        text = { state = "State: IDLE", pack = "On me: 0", camp = "Start point", preview = "" },
        requests = {},
        changed = 0,
        log = function(m) print("    log: " .. tostring(m)) end,
    }
    function a.profile_changed() a.changed = a.changed + 1 end
    function a.settings_changed() end
    function a.request(what) a.requests[#a.requests + 1] = what end
    function a.export() return config.export(a.P, {}) end
    function a.import() return nil, "nope" end
    function a.select_profile() end
    function a.new_profile() end
    function a.clone_profile() end
    function a.add_preset() return "x" end
    function a.rename_profile() return false, "no" end
    function a.delete_profile() return false, "no" end
    return a
end

function M.every_tab_draws_balanced(T)
    local a = app()
    local w = ui_mod.new(a)
    w:render()
    T.eq(w.guard:error_count(), 0, "drawing errors")
    T.eq(fakes.depth, 0, "unbalanced Begin/End or Push/Pop")
end

function M.draws_while_running(T)
    local a = app()
    a.F.running, a.F.dry_run = true, true
    a.F.preview = { name = "a bat", dist = 10, level = 3, count = 4 }
    a.F.events = { { t = 0, text = "Started", seq = 1 } }
    local w = ui_mod.new(a)
    w:render()
    T.eq(w.guard:error_count(), 0)
    T.eq(fakes.depth, 0)
end

function M.buttons_queue_requests(T)
    local a = app()
    fakes.press["Start here##sf_start"] = true
    local w = ui_mod.new(a)
    w:render()
    T.eq(a.requests[1], "start")
end

function M.add_entry_button(T)
    local a = app()
    local before = #a.P.rotation
    fakes.press["Add an entry"] = true
    ui_mod.new(a):render()
    T.eq(#a.P.rotation, before + 1)
    T.yes(a.changed > 0)
end

function M.export_button_fills_the_box(T)
    local a = app()
    fakes.press["Make share text for DDD-Swarm"] = true
    local w = ui_mod.new(a)
    w:render()
    T.has(w.export_text, config.EXPORT_PREFIX)
end

function M.closed_window_draws_nothing(T)
    local a = app()
    a.settings.ui.open = false
    ui_mod.new(a):render()
    T.eq(#fakes.texts, 0)
end

return M
