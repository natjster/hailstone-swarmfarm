-- SwarmFarm for the Hailstone client: pulls the nearest mobs until enough are on you, gathers them,
-- burns them down with your abilities list, waits for the loot, rests, and goes again.
--
--   /swarmfarm            open or close the window
--   /swarmfarm start      start farming here (this spot becomes the start point)
--   /swarmfarm dryrun     start without sending anything: shows what it would pull
--   /swarmfarm stop       stop (also: pause)
--   /swarmfarm camp       move the start point to where you stand
--   /swarmfarm burn       burn what is on you now
--   /swarmfarm status     print the state in your chat window
--   /swarmfarm unload     stop and unload SwarmFarm
--
-- Privacy: see PRIVACY.md. In short: no network, no other programs, files only in its own config folder
-- (read back as plain data), silent in every chat channel, and shared profiles carry no names or paths.

local mq = require("mq")
local hs = require("hailstone")

local C = require("constants")
local config = require("config")
local SM = require("state_machine")
local combat = require("combat_engine")
local telemetry = require("telemetry")
local grab = require("grab")
local redact = require("lib.redact")
local guard_mod = require("lib.guard")
local world = require("lib.world")
local act_mod = require("lib.act")
local storage = require("lib.storage")
local introspect = require("introspect")
local ui_mod = require("ui")
local preset = require("presets.ddd_swarm")

local S = C.STATES

-- ------------------------------------------------------------------ messages
-- Only to this player's own chat window (hailstone.chat is local), never to a channel. Folder paths
-- are cut out first; the debug log gets the same lines, with names taken out too.

local DEBUG_LINES = 200
local debug_lines, debug_dirty_at = {}, nil
local names = {}           -- this character's and server's names (and the group's), to scrub
local settings             -- forward

local function log(msg)
    local line = redact.paths(tostring(msg))
    debug_lines[#debug_lines + 1] = os.date("%H:%M:%S ") .. line
    if #debug_lines > DEBUG_LINES then table.remove(debug_lines, 1) end
    if settings and settings.debug_log_file then debug_dirty_at = debug_dirty_at or mq.gettime() end
    if not pcall(hs.chat, "[SwarmFarm] " .. line) then print("[SwarmFarm] " .. line) end
end

local guard = guard_mod.new(log)

-- ------------------------------------------------------------------ state

settings = storage.load_settings()
local store = storage.load_profiles()
local fresh_install = next(store.list) == nil
if fresh_install then
    local d = config.repair({ name = "Default" })
    store.list[d.name] = d
    local p = config.repair(preset)
    store.list[p.name] = p
end

local app = {
    version = C.VERSION,
    settings = settings,
    store = store,
    P = nil,
    F = SM.new(),
    T = telemetry.new(),
    A = act_mod.new(),
    log = log,
    why = { rotation = {} },
    pickers = { abilities = {}, clickies = {} },  -- what I could pick (world.ability_choices, clicky_names)
    checks = {},
    text = { state = "", pack = "", camp = "", preview = "", problem = nil },  -- problem: why Start did not start
    requests = {},
}

local char_key = nil       -- this character's code in settings.active (storage.character_key)

local save_profiles = storage.saver(function() storage.save_profiles(store, log) end, C.SAVE_DEBOUNCE_MS)
local save_settings = storage.saver(function() storage.save_settings(settings, log) end, C.SAVE_DEBOUNCE_MS)

function app.profile_changed() save_profiles.mark(mq.gettime()) end
function app.settings_changed() save_settings.mark(mq.gettime()) end
function app.request(what) app.requests[#app.requests + 1] = what end
if fresh_install then app.profile_changed() end -- keep the starter profiles

-- ------------------------------------------------------------------ profiles

local function remember_active()
    settings.active[char_key or "_"] = app.P.name
    app.settings_changed()
end

local function pick_active()
    local want = settings.active[char_key or "_"]
    if not (want and store.list[want]) then
        want = fresh_install and store.list[preset.name] and preset.name or config.names(store)[1]
    end
    if not want then
        local d = config.repair({ name = "Default" })
        store.list[d.name] = d
        want = d.name
        app.profile_changed()
    end
    app.P = store.list[want]
    if settings.active[char_key or "_"] ~= want then
        settings.active[char_key or "_"] = want
        app.settings_changed()
    end
end

function app.select_profile(name)
    if not store.list[name] then return end
    app.P = store.list[name]
    app.why.rotation = {}
    remember_active()
end

local function add_profile(p)
    local n = 0
    for _ in pairs(store.list) do n = n + 1 end
    if n >= C.MAX_PROFILES then return nil, "at most " .. C.MAX_PROFILES .. " profiles" end
    store.list[p.name] = p
    app.profile_changed()
    app.select_profile(p.name)
    return p.name
end

function app.new_profile()
    local p = config.repair({})
    p.name = config.unique_name(store.list, "Profile")
    return add_profile(p)
end

function app.clone_profile()
    local p = config.copy(app.P)
    p.name = config.unique_name(store.list, app.P.name)
    if not p.name then return nil, "too many copies" end
    return add_profile(p)
end

function app.add_preset()
    local p = config.repair(preset)
    p.name = config.unique_name(store.list, preset.name)
    if not p.name then return nil end
    return add_profile(p)
end

-- The sample profile: switches to it, or adds it when there is none. Returns its name.
function app.use_sample()
    if store.list[preset.name] then
        app.select_profile(preset.name)
        return preset.name
    end
    return app.add_preset()
end

function app.rename_profile(new)
    new = tostring(new or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if not config.valid_name(new) then return false, "Use letters, digits, - and _ only (1 to 32)." end
    if store.list[new] then return false, "A profile of that name exists." end
    local old = app.P.name
    store.list[old] = nil
    app.P.name = new
    store.list[new] = app.P
    for k, v in pairs(settings.active) do
        if v == old then settings.active[k] = new end
    end
    app.profile_changed()
    app.settings_changed()
    return true
end

function app.delete_profile()
    if app.F.running then return false, "Stop farming first." end
    local count = 0
    for _ in pairs(store.list) do count = count + 1 end
    if count <= 1 then return false, "This is the only profile." end
    local old = app.P.name
    store.list[old] = nil
    for k, v in pairs(settings.active) do
        if v == old then settings.active[k] = nil end
    end
    app.profile_changed()
    pick_active()
    remember_active()
    return true
end

-- The names to take out of share text and the debug log: mine, the server's, my group's.
local function scrub_names()
    local out = {}
    for _, n in ipairs(names) do out[#out + 1] = n end
    local g = mq.TLO.Group
    local count = tonumber(g and g.Members and g.Members()) or 0
    for i = 1, count do
        local m = g.Member(i)
        local n = m and m.Name and m.Name()
        if type(n) == "string" and n ~= "" then out[#out + 1] = n end
    end
    return out
end

function app.export()
    return config.export(app.P, scrub_names())
end

function app.import(text)
    local p, err = config.import(text, store.list)
    if not p then return nil, err end
    return add_profile(p)
end

pick_active()

-- ------------------------------------------------------------------ the loop's helpers

local function refresh_pickers()
    app.pickers.clickies = world.clicky_names()
    app.pickers.abilities = world.ability_choices(app.pickers.clickies)
end

local function refresh_checks()
    app.checks = introspect.checks()
end

local running = true
local last_w = nil

local function handle(what, now)
    local F, w = app.F, last_w
    if what == "start" or what == "dryrun" then
        -- Why it did not start shows next to the Start button, and in the chat window.
        local why
        if not introspect.server_allows() then
            why = "This server has switched SwarmFarm off."
        elseif not (w and w.in_game) then
            why = "Not started: you are not in the game yet."
        else
            app.A.dry = what == "dryrun"
            local ok, err = SM.start(F, w, app.P, now, what == "dryrun")
            if not ok then why = "Not started: " .. err end
        end
        app.text.problem = why
        if why then log(why) end
    elseif what == "stop" then
        SM.stop(F, app.A, now, nil)
    elseif what == "camp" then
        if w and w.in_game then SM.set_camp(F, w, now) end
    elseif what == "burn" then
        if F.running and not F.dry_run then
            app.A:nav_stop()
            F.pull = nil
            SM.enter(F, S.BURN, now, "Burn now pressed")
        end
    elseif what == "reset" then
        telemetry.reset(app.T)
        F.pulls = 0
    elseif what == "checks" then
        refresh_checks()
    elseif what == "pickers" then
        refresh_pickers()
    end
end

local function update_text(w)
    local F, P, t = app.F, app.P, app.text
    t.state = (C.STATE_LABEL[F.state] or F.state) .. (F.dry_run and F.running and " (dry run)" or "")
    t.song = F.singing and ("Song playing: " .. F.singing) or nil
    local listed = w.on_list or #w.haters
    t.pack = string.format("Mobs on you: %d of %d", #w.haters, P.pull.target_count)
        .. (listed ~= #w.haters and string.format("   (%d on the game's list)", listed) or "")
    -- The grab clicky: what it is, and what it did last.
    local name = P.pull.grab_item
    t.grab, t.grab_info, t.grab_ok = nil, nil, false
    if name ~= "" then
        local it = w.grab_item(name)
        local g, why = grab.info(it)
        if not g then
            t.grab_info = name .. ": " .. why .. " (pulling one mob at a time)"
            t.grab = "Grab clicky: " .. t.grab_info
        else
            t.grab_ok = true
            local ready = grab.readiness(it)
            local when = ready == "ready" and "ready" or string.format("ready in %ds", it.ready_in)
            t.grab_info = string.format("%s: %s (%s); %s", name, grab.describe(g), g.spell, when)
            local d, last = F.grab, ""
            if d and d.hold then
                last = "; held: " .. d.hold
            elseif F.grab_fired then
                last = string.format("; last hit %d mob%s, %ds ago", F.grab_fired.n, F.grab_fired.n == 1 and "" or "s",
                    math.floor((w.now - F.grab_fired.at) / 1000))
            end
            t.grab = string.format("%s: %s%s", name, when, last)
        end
    end
    if F.camp then
        local dx, dy = w.me.x - F.camp.x, w.me.y - F.camp.y
        t.camp = string.format("Start point: loc %.0f, %.0f   (%.0f away)", F.camp.y, F.camp.x, math.sqrt(dx * dx + dy * dy))
    else
        t.camp = "Start point: where you stand when you press Start"
    end
    local pv = F.preview
    if pv and pv.name then
        t.preview = string.format("Next pull: %s (level %d, %.0f away); %d in reach", pv.name, pv.level or 0, pv.dist or 0, pv.count)
    elseif pv then
        t.preview = string.format("Nothing to pull in reach (%d mobs looked at)", pv.count)
    end
end

-- Why each ability would or would not fire now, for the Abilities tab.
local function update_why(w, now)
    local why = {}
    for i, e in ipairs(app.P.rotation) do
        local b = combat.blocker(app.F.E, e, e.phase, w, 0, now)
        why[i] = b or "ready"
    end
    app.why.rotation = why
end

local last_seq, last_slow, last_debug_save = 0, -1e12, -1e12

local function tick(now)
    local w = world.read()
    last_w = w

    if w.in_game then
        local me_name = mq.TLO.Me.CleanName() or ""
        local server = mq.TLO.EverQuest.Server() or ""
        local key = storage.character_key(server, me_name)
        if key and key ~= char_key then
            char_key = key
            names = { me_name, server }
            if not app.F.running then pick_active() end
            refresh_pickers()
            refresh_checks()
        end
    end

    while #app.requests > 0 do
        handle(table.remove(app.requests, 1), now)
    end

    local F = app.F
    app.A.dry = F.dry_run
    SM.tick(F, w, app.P, app.A, now)
    telemetry.tick(app.T, now, F.state, F.running and not F.dry_run, w)
    if F.pulls ~= app.T.pulls then app.T.pulls = F.pulls end

    -- New events: all go to the debug log; stops and emergencies also to the chat window.
    for _, ev in ipairs(F.events) do
        if ev.seq > last_seq then
            last_seq = ev.seq
            if ev.text:find("^Stopped") or ev.text:find("^" .. S.EMERGENCY) then
                log(ev.text)
            else
                debug_lines[#debug_lines + 1] = os.date("%H:%M:%S ") .. ev.text
                if #debug_lines > DEBUG_LINES then table.remove(debug_lines, 1) end
                if settings.debug_log_file then debug_dirty_at = debug_dirty_at or now end
            end
        end
    end

    if now - last_slow >= 500 then
        last_slow = now
        if w.in_game then
            update_text(w)
            if settings.ui.open then update_why(w, now) end
        end
    end

    save_profiles.tick(now)
    save_settings.tick(now)
    if settings.debug_log_file and debug_dirty_at and now - last_debug_save >= 10000 then
        last_debug_save, debug_dirty_at = now, nil
        storage.save_debug(debug_lines, scrub_names(), log)
    end
end

-- ------------------------------------------------------------------ the command and the window

local function command(first)
    -- The first word, whether the client hands over words or the whole line.
    local sub = tostring(first or ""):match("^%s*(%S*)"):lower()
    if sub == "" then
        settings.ui.open = not settings.ui.open
        app.settings_changed()
    elseif sub == "ui" or sub == "show" then
        settings.ui.open = true
        app.settings_changed()
    elseif sub == "hide" then
        settings.ui.open = false
        app.settings_changed()
    elseif sub == "start" or sub == "dryrun" or sub == "camp" or sub == "burn" then
        app.request(sub)
    elseif sub == "stop" or sub == "pause" then
        app.request("stop")
    elseif sub == "status" then
        log(app.F.status .. " | " .. app.text.state .. " | " .. app.T.text.pph .. ", " .. app.T.text.kills)
    elseif sub == "unload" then
        running = false
    else
        log("Commands: /swarmfarm [ui|hide|start|dryrun|stop|camp|burn|status|unload]")
    end
end

pcall(mq.bind, "/swarmfarm", command)
pcall(hs.menu, "SwarmFarm", "/swarmfarm ui")

local window = ui_mod.new(app)
mq.imgui.init("swarmfarm", function()
    guard:call("the window", window.render, window)
end)

log("Loaded v" .. C.VERSION .. ". Type /swarmfarm to open the window.")

while running do
    local now = mq.gettime()
    local ok, err = pcall(tick, now)
    if not ok then
        guard:report("the farming loop", err)
        if app.F.running then pcall(SM.stop, app.F, app.A, now, "an error (see the chat window)") end
    end
    mq.delay(C.TICK_MS)
end

-- ------------------------------------------------------------------ unloading

local now = mq.gettime()
if app.F.running then pcall(SM.stop, app.F, app.A, now, "unloaded") end
save_profiles.flush()
save_settings.flush()
if settings.debug_log_file then pcall(storage.save_debug, debug_lines, scrub_names(), log) end
pcall(mq.unbind, "/swarmfarm")
log("Unloaded.")
