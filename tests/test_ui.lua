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
        pickers = {
            abilities = {
                { kind = "song", name = "Selo's Accelerating Chorus" }, { kind = "spell", name = "Lightning Bolt" },
                { kind = "aa", name = "Puretone" }, { kind = "disc", name = "Deftdance Discipline" },
                { kind = "item", name = "Shadowsong Cloak" },
            },
            clickies = { "Shadowsong Cloak" },
        },
        checks = { { label = "The server allows SwarmFarm", ok = true, note = "" }, { label = "Mesh", ok = false, note = "x" } },
        text = { state = "Stopped", pack = "Mobs on you: 0 of 8", camp = "Start point", preview = "" },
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
    function a.use_sample() a.sampled = true return "DDD-Swarm" end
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

function M.add_by_name_button(T)
    local a = app()
    local before = #a.P.rotation
    fakes.press["Add by name"] = true
    ui_mod.new(a):render()
    T.eq(#a.P.rotation, before + 1)
    T.yes(a.changed > 0)
end

function M.share_menu_fills_the_box(T)
    local a = app()
    fakes.press["Share this profile"] = true
    local w = ui_mod.new(a)
    w:render()
    T.eq(w.panel, "share")
    T.has(w.export_text, config.EXPORT_PREFIX)
    T.eq(fakes.depth, 0)
end

-- Every profile tool opens its panel and draws balanced.
function M.every_profile_panel_draws(T)
    for _, item in ipairs({ "Rename this profile", "Import a shared profile", "Delete this profile" }) do
        fakes.reset()
        local a = app()
        fakes.press[item] = true
        local w = ui_mod.new(a)
        w:render()
        T.yes(w.panel ~= nil, item)
        T.eq(w.guard:error_count(), 0, item)
        T.eq(fakes.depth, 0, item)
    end
end

function M.delete_asks_first(T)
    local a = app()
    local deleted = false
    function a.delete_profile() deleted = true return true end
    fakes.press["Delete this profile"] = true
    local w = ui_mod.new(a)
    w:render()
    T.no(deleted, "the menu only asks")
    fakes.press = { ["Delete it##sf_do_delete"] = true }
    w:render()
    T.yes(deleted)
    T.eq(w.panel, nil)
end

function M.empty_profile_shows_getting_started(T)
    local a = app()
    a.P.rotation = {}
    fakes.press["Use the DDD-Swarm sample##sf_sample"] = true
    local w = ui_mod.new(a)
    w:render()
    T.yes(a.sampled, "the sample button switches profile")
    local seen = false
    for _, t in ipairs(fakes.texts) do if t == "Getting started" then seen = true end end
    T.yes(seen)
end

function M.no_getting_started_with_abilities(T)
    local a = app()
    ui_mod.new(a):render()
    for _, t in ipairs(fakes.texts) do T.no(t == "Getting started") end
end

function M.problems_show_next_to_start(T)
    local a = app()
    a.text.problem = "Not started: you are dead"
    a.checks = { { label = "This zone has a navigation mesh", ok = false, note = "", problem = "No map here." } }
    ui_mod.new(a):render()
    local found = 0
    for _, t in ipairs(fakes.texts) do
        if t == a.text.problem or t == "No map here." then found = found + 1 end
    end
    T.eq(found, 2)
end

function M.closed_window_draws_nothing(T)
    local a = app()
    a.settings.ui.open = false
    ui_mod.new(a):render()
    T.eq(#fakes.texts, 0)
end

function M.picking_a_grab_clicky_sets_burn_where_i_stand(T)
    local a = app()
    a.P.gather.at, a.P.pull.leash = "camp", "camp"
    fakes.press["Shadowsong Cloak"] = true
    local w = ui_mod.new(a)
    w:render()
    T.eq(w.guard:error_count(), 0)
    T.eq(a.P.pull.grab_item, "Shadowsong Cloak")
    T.eq(a.P.gather.at, "here")
    T.eq(a.P.pull.leash, "roam")
    T.has(w.message.text, "Fight where I stand")
end

function M.farm_style_and_safety_pick_their_settings(T)
    local a = app()
    fakes.press["Fight where I stand"] = true
    fakes.press["Careful"] = true
    local w = ui_mod.new(a)
    w:render()
    T.eq(w.guard:error_count(), 0)
    T.eq(a.P.pull.leash, "roam")
    T.eq(a.P.gather.at, "here")
    T.eq(a.P.safety.emergency_hp, 45)
    T.yes(a.changed > 0)
end

function M.custom_settings_draw_as_custom(T)
    local a = app()
    a.P.gather.at = "here"         -- leash stays "camp": no farm style matches
    a.P.safety.emergency_hp = 20   -- no safety level matches
    a.P.recover.med_end = 10       -- mana and endurance set apart
    local w = ui_mod.new(a)
    w:render()
    T.eq(w.guard:error_count(), 0)
    T.eq(fakes.depth, 0)
    local apart = false
    for _, t in ipairs(fakes.texts) do
        if t:find("set apart under Resting", 1, true) then apart = true end
    end
    T.yes(apart)
end

function M.draws_the_grab_clicky_lines(T)
    local a = app()
    a.P.pull.grab_item = "Staff of Temperate Flux"
    a.F.running = true -- what it did last shows while farming
    a.text.grab = "Staff of Temperate Flux: ready; held: a player is near"
    a.text.grab_info = "Staff of Temperate Flux: hits every mob within 45 of you (Temperate Flux); ready"
    a.text.grab_ok = true
    local w = ui_mod.new(a)
    w:render()
    T.eq(w.guard:error_count(), 0)
    T.eq(fakes.depth, 0)
    local found = 0
    for _, t in ipairs(fakes.texts) do
        if t == a.text.grab or t == a.text.grab_info then found = found + 1 end
    end
    T.eq(found, 2)
end

function M.add_from_what_i_have(T)
    local a = app()
    local rot, buffs = #a.P.rotation, #a.P.buffs
    fakes.press["Disc: Deftdance Discipline##rot_disc"] = true
    fakes.press["Spell: Lightning Bolt##buff_spell"] = true
    local w = ui_mod.new(a)
    w:render()
    T.eq(w.guard:error_count(), 0)
    T.eq(fakes.depth, 0)
    T.eq(#a.P.rotation, rot + 1)
    local e = a.P.rotation[#a.P.rotation]
    T.eq(e.kind, "disc")
    T.eq(e.name, "Deftdance Discipline")
    T.eq(e.phase, "burn")
    T.eq(#a.P.buffs, buffs + 1)
    T.eq(a.P.buffs[#a.P.buffs].kind, "spell")
    T.eq(a.P.buffs[#a.P.buffs].name, "Lightning Bolt")
    T.yes(a.changed > 0)
end

-- The DDD-Swarm sample holds Puretone: the list marks it (the press only matches the marked label),
-- and it can still be added again.
function M.what_is_listed_is_marked(T)
    local a = app()
    local before = #a.P.rotation
    fakes.press["AA: Puretone  (in the list)##rot_aa"] = true
    ui_mod.new(a):render()
    T.eq(#a.P.rotation, before + 1)
end

function M.name_picker_tells_a_song_from_a_spell(T)
    local a = app()
    a.P.rotation = { config.entry({ kind = "spell", name = "x", phase = "burn" }) }
    a.P.buffs = {}
    fakes.press["Selo's Accelerating Chorus"] = true
    local w = ui_mod.new(a)
    w:render()
    T.eq(w.guard:error_count(), 0)
    T.eq(a.P.rotation[1].kind, "song", "picked from the gems: a song")
    T.eq(a.P.rotation[1].name, "Selo's Accelerating Chorus")
end

function M.empty_picker_says_how_to_fill_it(T)
    local a = app()
    a.pickers.abilities = {}
    ui_mod.new(a):render()
    local said = false
    for _, t in ipairs(fakes.texts) do
        if t:find("press Refresh", 1, true) then said = true end
    end
    T.yes(said)
end

return M
