-- SwarmFarm: the farming loop as a state machine. Pure: it reads a world snapshot (lib/world.lua)
-- and acts only through `act` (lib/act.lua), so the tests drive it with fakes.
--
--   IDLE           stopped. Start records where I stand as the start point (the camp).
--   PREP           buffs back up, pet held, pull bandolier set; rest first if low.
--   PULL_SWEEP     walk to the nearest mob that may be pulled, until it comes; then the next one,
--                  until `target_count` mobs are on me (or none are left in reach).
--   GATHER_STACK   back to the start point (or stand still), let the pack bunch up, fire the
--                  pre-burn entries.
--   SWARM_BURN     the Kill Rotation Queue (or passive melee / damage shield) until no mob is on me.
--   LOOT           wait for the server's auto-loot; stop if the bags are nearly full.
--   RECOVER_WAIT   recovery entries, rest, and wait for respawns when nothing was left to pull.
--   EMERGENCY_RECOVER  health fell below the emergency line: emergency entries, keep killing, and
--                  stop for good once no mob is on me. It never starts pulling again by itself.
--
-- A death, leaving the game or a zone change stops the loop at once. Errors are caught by init.lua's
-- pcall around tick(), which stops the loop too.

local C = require("constants")
local nav_pull = require("nav_pull")
local combat = require("combat_engine")
local cycle = require("loot_cycle")

local S = C.STATES
local M = {}

local MAX_EVENTS = 30

function M.new()
    return {
        state = S.IDLE,
        entered = 0,
        fresh = false,       -- the state's first tick is still to come
        running = false,
        dry_run = false,
        camp = nil,          -- {x, y, z}: where Start was pressed
        zone = nil,          -- the zone Start was pressed in
        pull = nil,          -- the mob being pulled (nav_pull.new_pull)
        skip = {},           -- spawn id -> skip until (ms)
        last_scan = -1e12,
        last_nav = -1e12,
        last_sit = -1e12,
        last_target = -1e12,
        settle_from = nil,
        clear_since = nil,
        low_spawns = false,
        resting = false,
        pet_held = false,
        attack_on = false,
        bandolier = nil,     -- the set SwarmFarm last switched to
        emergency_hp = nil,
        singing = nil,       -- the song still playing after its cast bar (lib/world.lua), from the last tick
        pulls = 0,           -- fights finished this session
        preview = nil,       -- dry run: what it would pull next
        status = "Stopped",
        reason = nil,        -- why it stopped last
        events = {},         -- {t, text}, newest last
        E = combat.new(),
    }
end

function M.note(F, now, text)
    local ev = F.events
    F.seq = (F.seq or 0) + 1
    ev[#ev + 1] = { t = now, text = text, seq = F.seq }
    if #ev > MAX_EVENTS then table.remove(ev, 1) end
end

local function enter(F, state, now, why)
    if F.state ~= state and why then M.note(F, now, state .. ": " .. why) end
    F.state, F.entered, F.fresh = state, now, true
end
M.enter = enter

local function swap(F, act, name)
    if name ~= "" and F.bandolier ~= name then
        act:bandolier(name)
        F.bandolier = name
    end
end

local function dist2d(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

local function hater_set(w)
    local set = {}
    for _, h in ipairs(w.haters) do set[h.id] = true end
    return set
end

-- ------------------------------------------------------------------ start and stop

-- Starts farming here. Returns true, or false and why.
function M.start(F, w, P, now, dry_run)
    if F.running then return false, "already running" end
    if not w.in_game then return false, "not in the game" end
    if w.me.dead then return false, "you are dead" end
    F.running, F.dry_run = true, dry_run == true
    F.camp = { x = w.me.x, y = w.me.y, z = w.me.z }
    F.zone = w.zone
    F.pull, F.preview, F.reason, F.emergency_hp = nil, nil, nil, nil
    F.skip, F.low_spawns, F.resting, F.bandolier = {}, false, false, nil
    F.E = combat.new()
    M.note(F, now, (F.dry_run and "Dry run started" or "Started") .. string.format(" (start point %.0f, %.0f)", w.me.y, w.me.x))
    enter(F, F.dry_run and S.PULL or S.PREP, now)
    return true
end

-- Stops farming: the walk, the auto attack and a melody SwarmFarm started all stop.
function M.stop(F, act, now, reason)
    local was = F.running
    F.running = false
    if act then
        act:nav_stop()
        if F.attack_on then act:attack(false) end
        -- A melody, or a song SwarmFarm sang that still plays, stops too.
        if F.E.melody or (F.E.sang and F.singing) then act:stop_song() end
        F.E.melody = nil
    end
    F.attack_on = false
    F.pull = nil
    F.state, F.entered, F.fresh = S.IDLE, now, false
    F.reason = reason
    F.status = reason and ("Stopped: " .. reason) or "Stopped"
    if was then M.note(F, now, F.status) end
end

-- Moves the start point to where I stand now.
function M.set_camp(F, w, now)
    F.camp = { x = w.me.x, y = w.me.y, z = w.me.z }
    M.note(F, now, string.format("Start point moved here (%.0f, %.0f)", w.me.y, w.me.x))
end

-- ------------------------------------------------------------------ states

local H = {}

H[S.PREP] = function(F, w, P, act, now)
    if F.fresh then
        F.fresh = false
        swap(F, act, P.bandolier.pull)
        if P.pull.pet == "hold" and w.pet_id ~= 0 and not F.pet_held then
            act:pet_hold(true)
            F.pet_held = true
        end
    end
    F.status = "Getting ready"
    if cycle.bags_full(w.me, P.loot) then return M.stop(F, act, now, "bags are nearly full") end
    if #w.haters == 0 and cycle.needs_rest(w.me, P.recover) then
        return enter(F, S.RECOVER, now, "resting first")
    end
    local b = combat.next_buff(F.E, P.buffs, w, P.burn.action_gap, now)
    if b then
        combat.fire_buff(F.E, b, w, act, now)
        F.status = "Buffing: " .. b.name
        return
    end
    -- Let a cast finish before walking (walking would interrupt it), for at most 15 seconds.
    if w.me.casting and now - F.entered < 15000 then return end
    enter(F, S.PULL, now)
end

local function pull_tick(F, w, P, act, now, hater_ids, dry)
    local pp = P.pull
    if F.pull and not dry then
        local id = F.pull.id
        local step = nav_pull.step(F.pull, w.mob(id), hater_ids[id], w.nav_active, pp, now)
        if step == "pulled" then
            F.pull, F.last_scan = nil, -1e12
        elseif step == "gone" then
            F.pull = nil
        elseif step == "give_up" then
            F.skip[id] = now + C.SKIP_MS
            M.note(F, now, "Gave up on " .. F.pull.name)
            act:nav_stop()
            F.pull = nil
        elseif step == "tag" then
            local e = { kind = pp.tag_kind, name = pp.tag_name, gem = pp.tag_gem, gems = "", phase = "tag",
                needs_target = true }
            if w.ready(e) and not (w.me.casting and e.kind ~= "aa" and e.kind ~= "disc") then
                act:nav_stop()
                combat.fire(F.E, e, w, act, now, id)
            end
            F.pull.tagged = true
            F.pull.arrived_at = now -- give the tagged mob the wait again
        elseif step == "renav" then
            act:nav_to_spawn(id, pp.approach)
            F.pull.last_nav = now
        end
        if F.pull then return end
    end
    if now - F.last_scan < C.SCAN_MS then return end
    F.last_scan = now
    nav_pull.expire(F.skip, now)
    local around = pp.leash == "camp" and F.camp or nil
    local candidates = w.candidates(pp, around)
    local c = nav_pull.choose(candidates, pp, hater_ids, F.skip, now)
    if dry then
        F.preview = c and { name = c.name, dist = c.dist, level = c.level, count = #candidates } or { count = #candidates }
        F.status = c and string.format("Dry run: would pull %s (%.0f away)", c.name, c.dist)
            or "Dry run: nothing in reach to pull"
        return
    end
    if c then
        F.pull = nav_pull.new_pull(c, now)
        act:nav_to_spawn(c.id, pp.approach)
        F.status = "Pulling " .. c.name
        return
    end
    if #w.haters > 0 then
        return enter(F, S.GATHER, now, "no more mobs in reach; burning " .. #w.haters)
    end
    F.low_spawns = true
    enter(F, S.RECOVER, now, "no mobs in reach; waiting for respawns")
end

H[S.PULL] = function(F, w, P, act, now)
    local hater_ids = hater_set(w)
    if F.dry_run then return pull_tick(F, w, P, act, now, hater_ids, true) end
    if F.fresh then
        F.fresh = false
        F.pull, F.last_scan = nil, -1e12
    end
    -- The pull melody, again whenever a cast (the pull action) ended it.
    if P.pull.melody ~= "" and F.E.melody ~= P.pull.melody and not w.me.casting then
        combat.start_melody(F.E, P.pull.melody, w, act)
    end
    local n = #w.haters
    if n >= P.pull.target_count then
        act:nav_stop()
        F.pull = nil
        return enter(F, S.GATHER, now, n .. " mobs on me")
    end
    if n > 0 and w.me.hp < P.pull.early_burn_hp then
        act:nav_stop()
        F.pull = nil
        return enter(F, S.BURN, now, "health " .. w.me.hp .. "% while pulling")
    end
    if F.pull then F.status = string.format("Pulling %s (%d/%d on me)", F.pull.name, n, P.pull.target_count) end
    pull_tick(F, w, P, act, now, hater_ids, false)
end

H[S.GATHER] = function(F, w, P, act, now)
    local walk = P.gather.at == "camp" and F.camp
    if F.fresh then
        F.fresh = false
        F.settle_from = nil
        act:nav_stop()
        if walk then
            act:nav_to_loc(F.camp.x, F.camp.y, F.camp.z)
            F.last_nav = now
        end
    end
    local n = #w.haters
    if n == 0 then return enter(F, S.LOOT, now, "nothing left on me") end
    if w.me.hp < P.pull.early_burn_hp then return enter(F, S.BURN, now, "health " .. w.me.hp .. "%") end
    local gap = P.burn.action_gap
    local nearest = w.haters[1]
    local e = combat.pick(F.E, P.rotation, "pre_burn", w, gap, now)
    if e then combat.fire(F.E, e, w, act, now, nearest and nearest.id) end
    if walk and not F.settle_from then
        if dist2d(w.me, F.camp) > 12 and now - F.entered < 30000 then
            if not w.nav_active and now - F.last_nav >= C.RENAV_MS then
                act:nav_to_loc(F.camp.x, F.camp.y, F.camp.z)
                F.last_nav = now
            end
            F.status = string.format("Bringing %d mobs back", n)
            return
        end
        act:nav_stop()
    end
    F.settle_from = F.settle_from or now
    local stacked = 0
    for _, h in ipairs(w.haters) do
        if h.dist <= P.gather.stack_radius then stacked = stacked + 1 end
    end
    local pct = math.floor(stacked * 100 / n)
    F.status = string.format("Letting %d mobs bunch up (%d%% close)", n, pct)
    if pct >= P.gather.stacked_pct or now - F.settle_from >= P.gather.settle_s * 1000 then
        enter(F, S.BURN, now, string.format("%d mobs, %d%% bunched up", n, pct))
    end
end

-- Auto attack on the nearest mob (passive kill mode, or melee switched on).
local function melee(F, w, P, act, now)
    if P.burn.mode ~= "passive" and not P.burn.melee then return end
    local nearest = w.haters[1]
    if not nearest then return end
    if w.target_id ~= nearest.id and now - F.last_target >= 1000 then
        act:target(nearest.id)
        F.last_target = now
    end
    if not F.attack_on then
        act:attack(true)
        F.attack_on = true
    end
end

H[S.BURN] = function(F, w, P, act, now)
    if F.fresh then
        F.fresh = false
        F.clear_since = nil
        act:nav_stop()
        combat.stop_melody(F.E, act)
        swap(F, act, P.bandolier.burn)
        if F.pet_held then
            act:pet_hold(false)
            F.pet_held = false
        end
    end
    local n = #w.haters
    if n == 0 then
        F.clear_since = F.clear_since or now
        F.status = "Burn: clear"
        if now - F.clear_since >= C.CLEAR_MS then
            F.pulls = F.pulls + 1
            return enter(F, S.LOOT, now, "pack down")
        end
        return
    end
    F.clear_since = nil
    F.status = string.format("Burning %d mobs", n)
    melee(F, w, P, act, now)
    if P.burn.mode == "rotation" then
        local e = combat.pick(F.E, P.rotation, "burn", w, P.burn.action_gap, now)
        if e then combat.fire(F.E, e, w, act, now, w.haters[1] and w.haters[1].id) end
    end
end

H[S.LOOT] = function(F, w, P, act, now)
    if F.fresh then
        F.fresh = false
        if F.attack_on then
            act:attack(false)
            F.attack_on = false
        end
        swap(F, act, P.bandolier.idle)
        -- A burn song that still plays would keep hitting (and pulling) whatever comes near; a buff song
        -- plays on.
        if F.E.sang and w.me.singing and not combat.is_buff(P.buffs, w.me.singing) then
            act:stop_song()
            F.E.melody = nil
        end
    end
    F.status = "Waiting for the loot"
    if #w.haters > 0 then return enter(F, S.BURN, now, "more mobs came") end
    if cycle.loot_done(F.entered, now, P.loot) then
        if cycle.bags_full(w.me, P.loot) then return M.stop(F, act, now, "bags are nearly full") end
        enter(F, S.RECOVER, now)
    end
end

H[S.RECOVER] = function(F, w, P, act, now)
    if F.fresh then
        F.fresh = false
        F.resting = false
        -- Wait for respawns at the start point, not wherever the last pull ended.
        if F.low_spawns and F.camp and P.pull.leash == "camp" and dist2d(w.me, F.camp) > 30 then
            act:nav_to_loc(F.camp.x, F.camp.y, F.camp.z)
        end
    end
    if #w.haters > 0 then
        if w.me.sitting then act:stand() end
        F.low_spawns = false
        return enter(F, S.BURN, now, #w.haters .. " mobs came to me")
    end
    local e = combat.pick(F.E, P.rotation, "recover", w, P.burn.action_gap, now)
    if e then
        combat.fire(F.E, e, w, act, now, nil)
        return
    end
    local r = P.recover
    if cycle.needs_rest(w.me, r) or (F.resting and not cycle.rested(w.me, r)) then
        F.resting = true
        F.status = string.format("Resting (health %d%%, mana %d%%, endurance %d%%)", w.me.hp, w.me.mana, w.me.endurance)
        if r.sit and not w.me.sitting and not w.me.moving and not w.me.casting and not w.nav_active
            and now - F.last_sit >= 2000 then
            act:sit()
            F.last_sit = now
        end
        return
    end
    F.resting = false
    if F.low_spawns then
        if not cycle.rescan_due(F.entered, now, r) then
            F.status = "Waiting for respawns"
            return
        end
        F.low_spawns = false
    end
    if w.me.sitting then act:stand() end
    enter(F, S.PREP, now)
end

H[S.EMERGENCY] = function(F, w, P, act, now)
    if F.fresh then
        F.fresh = false
        F.emergency_hp = w.me.hp
        act:nav_stop()
        combat.stop_melody(F.E, act)
        if F.pet_held then
            act:pet_hold(false)
            F.pet_held = false
        end
    end
    if #w.haters == 0 then
        return M.stop(F, act, now, string.format("emergency at %d%% health; the fight is over", F.emergency_hp or 0))
    end
    F.status = string.format("EMERGENCY: health %d%%, %d mobs on me", w.me.hp, #w.haters)
    melee(F, w, P, act, now)
    local target = w.haters[1] and w.haters[1].id
    local e = combat.pick(F.E, P.rotation, "emergency", w, P.burn.action_gap, now)
    if not e and P.burn.mode == "rotation" then e = combat.pick(F.E, P.rotation, "burn", w, P.burn.action_gap, now) end
    if e then combat.fire(F.E, e, w, act, now, target) end
end

H[S.IDLE] = function() end

-- ------------------------------------------------------------------ the tick

function M.tick(F, w, P, act, now)
    F.singing = w.in_game and w.me.singing or nil
    if not F.running then return end
    if not w.in_game then return M.stop(F, act, now, "left the game") end
    if w.me.dead then return M.stop(F, act, now, "you died") end
    if P.safety.halt_on_zone_change and F.zone and w.zone ~= F.zone then
        return M.stop(F, act, now, "the zone changed")
    end
    if not F.dry_run then
        local n = #w.haters
        if F.state ~= S.EMERGENCY and n > 0 and P.safety.emergency_hp > 0 and w.me.hp < P.safety.emergency_hp then
            enter(F, S.EMERGENCY, now, "health " .. w.me.hp .. "%")
        elseif n > P.pull.hard_cap and F.state ~= S.BURN and F.state ~= S.EMERGENCY then
            act:nav_stop()
            F.pull = nil
            enter(F, S.BURN, now, n .. " mobs on me, over the cap: burning now")
        end
    end
    local h = H[F.state]
    if h then h(F, w, P, act, now) end
end

return M
