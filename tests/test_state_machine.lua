local SM = require("state_machine")
local C = require("constants")
local config = require("config")
local fakes = require("fakes")

local S = C.STATES
local M = {}

local function profile(o)
    local p = config.repair({
        pull = { target_count = 2, hard_cap = 5 },
        gather = { settle_s = 1 },
        loot = { settle_s = 3 },
        rotation = { { kind = "aa", name = "Bigboom", phase = "burn", min_mobs = 1 } },
    })
    for section, values in pairs(o or {}) do
        for k, v in pairs(values) do p[section][k] = v end
    end
    return p
end

-- A loop to drive: start at t=0, then step(ms) moves time and ticks.
local function rig(p, dry)
    local r = { F = SM.new(), w = fakes.world(), P = p or profile(), now = 0 }
    r.act, r.sent, r.used = fakes.act()
    function r.step(ms)
        r.now = r.now + (ms or 100)
        r.act.dry = r.F.dry_run
        fakes.fresh(r.w)
        SM.tick(r.F, r.w, r.P, r.act, r.now)
    end
    function r.run_until(state, max_ms)
        local limit = r.now + (max_ms or 30000)
        while r.F.state ~= state and r.now < limit do r.step(100) end
        return r.F.state == state
    end
    assert(SM.start(r.F, r.w, r.P, 0, dry))
    return r
end

function M.full_cycle(T)
    local r = rig()
    r.w.cands = { { id = 10, name = "a bat", level = 5, dist = 100 } }
    r.w.mobs[10] = { dist = 100, alive = true }
    T.eq(r.F.state, S.PREP)
    r.step()
    T.eq(r.F.state, S.PULL)
    r.step()
    T.yes(fakes.sent(r.sent, "/nav id 10 distance=15"), "walks to the nearest mob")
    -- It comes; the next one is pulled.
    fakes.on_me(r.w, { { 10, 60 } })
    r.w.cands = { { id = 10, name = "a bat", dist = 60 }, { id = 11, name = "a rat", dist = 120 } }
    r.w.mobs[11] = { dist = 120, alive = true }
    r.step()
    T.yes(fakes.sent(r.sent, "/nav id 11 distance=15"), "then the next nearest")
    -- Two on me: gather at the start point, let them bunch up, burn.
    fakes.on_me(r.w, { { 10, 50 }, { 11, 50 } })
    r.step()
    T.eq(r.F.state, S.GATHER)
    T.yes(r.run_until(S.BURN, 3000), "burns after the settle time")
    r.step()
    T.eq(r.used[1], "aa:Bigboom")
    -- The pack dies: loot, recover, prep.
    fakes.on_me(r.w, {})
    T.yes(r.run_until(S.LOOT, 3000), "loot once clear")
    T.eq(r.F.pulls, 1)
    T.yes(r.run_until(S.RECOVER, 5000), "recover after the loot wait")
    T.yes(r.run_until(S.PREP, 2000), "then the next round")
    T.yes(r.F.running)
end

function M.hard_cap_burns_at_once(T)
    local r = rig(profile({ pull = { target_count = 10, hard_cap = 10 } }))
    r.step()
    fakes.on_me(r.w, { { 1 }, { 2 }, { 3 }, { 4 }, { 5 }, { 6 }, { 7 }, { 8 }, { 9 }, { 10 }, { 11 } })
    r.step()
    T.eq(r.F.state, S.BURN)
end

function M.early_burn_on_low_health(T)
    local r = rig(profile({ pull = { target_count = 5, early_burn_hp = 60 } }))
    r.step()
    fakes.on_me(r.w, { { 1 } })
    r.w.me.hp = 50
    r.step()
    T.eq(r.F.state, S.BURN)
end

function M.emergency_then_stop(T)
    local r = rig()
    r.step()
    fakes.on_me(r.w, { { 1 }, { 2 } })
    r.w.me.hp = 20
    r.step()
    T.eq(r.F.state, S.EMERGENCY)
    T.yes(r.F.running)
    fakes.on_me(r.w, {})
    r.step()
    T.no(r.F.running, "stops once the fight is over")
    T.has(r.F.status, "emergency")
end

function M.death_stops(T)
    local r = rig()
    r.step()
    r.w.me.dead = true
    r.step()
    T.no(r.F.running)
    T.has(r.F.status, "died")
end

function M.zone_change_stops(T)
    local r = rig()
    r.step()
    r.w.zone = "elsewhere"
    r.step()
    T.no(r.F.running)
    T.has(r.F.status, "zone")
end

function M.leaving_the_game_stops(T)
    local r = rig()
    r.w.in_game = false
    r.step()
    T.no(r.F.running)
end

function M.stop_undoes_what_it_started(T)
    local r = rig(profile({ burn = { mode = "passive" } }))
    r.step()
    fakes.on_me(r.w, { { 1 }, { 2 } })
    r.run_until(S.BURN, 5000)
    r.step()
    T.yes(fakes.sent(r.sent, "/attack on"))
    SM.stop(r.F, r.act, r.now, nil)
    T.yes(fakes.sent(r.sent, "/attack off"))
    T.eq(r.sent[#r.sent], "/attack off")
    T.eq(r.F.state, S.IDLE)
end

function M.nothing_to_pull_waits_for_respawns(T)
    local r = rig(profile({ recover = { rescan_s = 5 } }))
    r.w.cands = {}
    r.step()
    r.step()
    T.eq(r.F.state, S.RECOVER)
    T.yes(r.F.low_spawns)
    r.step()
    T.has(r.F.status, "respawns")
    T.yes(r.run_until(S.PREP, 6000), "looks again after rescan_s")
end

function M.mobs_left_but_none_to_pull_burns_what_is_on_me(T)
    local r = rig(profile({ pull = { target_count = 5 } }))
    r.step()
    fakes.on_me(r.w, { { 1 } })
    r.w.cands = {}
    r.step()
    T.eq(r.F.state, S.GATHER)
end

function M.gives_up_and_skips(T)
    local r = rig(profile({ pull = { give_up_s = 5 } }))
    r.w.cands = { { id = 10, name = "a stuck bat", dist = 100 } }
    r.w.mobs[10] = { dist = 100, alive = true }
    r.w.nav_active = true
    r.step()
    r.step()
    T.eq(r.F.pull.id, 10)
    for _ = 1, 60 do r.step() end
    T.yes(r.F.skip[10], "skipped after giving up")
    T.yes(r.F.pull == nil or r.F.pull.id ~= 10)
end

function M.camp_leash_searches_around_the_start_point(T)
    local r = rig()
    r.w.me.x, r.w.me.y = 50, 60
    r.step()
    r.step()
    T.eq(r.w.last_around.x, 0)
    local r2 = rig(profile({ pull = { leash = "roam" } }))
    r2.step()
    r2.step()
    T.eq(r2.w.last_around, nil)
end

function M.dry_run_sends_nothing(T)
    local r = rig(nil, true)
    r.w.cands = { { id = 10, name = "a bat", level = 5, dist = 100 } }
    for _ = 1, 20 do r.step() end
    T.eq(#r.sent, 0)
    T.eq(#r.used, 0)
    T.eq(r.F.state, S.PULL)
    T.has(r.F.status, "would pull a bat")
    SM.stop(r.F, r.act, r.now, nil)
    T.eq(#r.sent, 0, "stopping a dry run sends nothing either")
end

function M.rest_before_pulling(T)
    local r = rig()
    r.w.me.mana = 10
    r.step()
    T.eq(r.F.state, S.RECOVER)
    r.step()
    T.yes(fakes.sent(r.sent, "/sit"))
    r.w.me.sitting = true
    r.w.me.mana = 100
    r.step()
    T.yes(fakes.sent(r.sent, "/stand"))
    T.eq(r.F.state, S.PREP)
end

function M.full_bags_stop(T)
    local r = rig()
    r.w.me.free_slots = 0
    r.step()
    T.no(r.F.running)
    T.has(r.F.status, "bags")
end

function M.events_are_numbered(T)
    local r = rig()
    r.step()
    local last = r.F.events[#r.F.events]
    T.eq(last.seq, r.F.seq)
end

function M.burn_song_stops_after_the_fight(T)
    local r = rig()
    r.step()
    fakes.on_me(r.w, { { 1 }, { 2 } })
    T.yes(r.run_until(S.BURN, 5000))
    r.F.E.sang = true
    r.w.me.singing = "Denon's Desperate Dirge"
    fakes.on_me(r.w, {})
    T.yes(r.run_until(S.LOOT, 3000))
    r.step() -- LOOT's first tick
    T.yes(fakes.sent(r.sent, "/stopsong"), "a burn song still playing is stopped")
end

function M.buff_song_plays_on_after_the_fight(T)
    local r = rig()
    r.P.buffs = { config.buff({ kind = "song", name = "Selo's Accelerating Chorus" }) }
    r.w.buffs["Selo's Accelerating Chorus"] = true
    r.step()
    fakes.on_me(r.w, { { 1 }, { 2 } })
    T.yes(r.run_until(S.BURN, 5000))
    r.F.E.sang = true
    r.w.me.singing = "Selo's Accelerating Chorus"
    fakes.on_me(r.w, {})
    T.yes(r.run_until(S.LOOT, 3000))
    r.step() -- LOOT's first tick
    T.eq(r.F.state, S.LOOT)
    T.no(fakes.sent(r.sent, "/stopsong"))
end

function M.stop_ends_a_song_swarmfarm_sang(T)
    local r = rig()
    r.step()
    r.F.E.sang = true
    r.w.me.singing = "Denon's Desperate Dirge"
    r.step()
    SM.stop(r.F, r.act, r.now, nil)
    T.yes(fakes.sent(r.sent, "/stopsong"))
end

function M.stop_leaves_the_players_own_song(T)
    local r = rig()
    r.w.me.singing = "Selo's Accelerating Chorus"
    r.step()
    SM.stop(r.F, r.act, r.now, nil)
    T.no(fakes.sent(r.sent, "/stopsong"))
end

function M.pull_melody_comes_back_after_a_cast_ends_it(T)
    local r = rig(profile({ pull = { target_count = 5, melody = "1 2 3" } }))
    r.w.cands = { { id = 10, name = "a far bat", dist = 200 } }
    r.w.mobs[10] = { dist = 200, alive = true }
    r.w.nav_active = true
    local function melodies()
        local n = 0
        for _, l in ipairs(r.sent) do if l == "/melody 1 2 3" then n = n + 1 end end
        return n
    end
    r.step()
    r.step()
    T.eq(r.F.state, S.PULL)
    T.eq(melodies(), 1)
    r.step()
    T.eq(melodies(), 1, "not sent again while it plays")
    r.F.E.melody = nil -- a cast (the pull action) ended it
    r.step()
    T.eq(melodies(), 2)
end

function M.casting_bar_holds_prep_but_a_playing_song_does_not(T)
    local r = rig()
    r.w.me.singing = "Denon's Desperate Dirge"
    r.step()
    T.eq(r.F.state, S.PULL, "a song still playing is not a cast to wait for")
    local r2 = rig()
    r2.w.me.casting = true
    r2.step()
    T.eq(r2.F.state, S.PREP)
end

-- ------------------------------------------------------------------ the grab clicky

local function grab_rig(o, pb_reach)
    local pr = profile(o or { pull = { target_count = 50, hard_cap = 100, grab_item = "Staff of Temperate Flux",
        leash = "roam" }, gather = { at = "here" } })
    local r = { F = SM.new(), w = fakes.world(), P = pr, now = 0 }
    r.act, r.sent, r.used = fakes.act()
    fakes.grab_item(r.w, "pb", pb_reach or 50)
    function r.step(ms)
        r.now = r.now + (ms or 100)
        r.act.dry = r.F.dry_run
        fakes.fresh(r.w)
        SM.tick(r.F, r.w, r.P, r.act, r.now)
    end
    function r.run_until(state, max_ms)
        local limit = r.now + (max_ms or 30000)
        while r.F.state ~= state and r.now < limit do r.step(100) end
        return r.F.state == state
    end
    function r.uses()
        local n = 0
        for _, l in ipairs(r.sent) do if l == "/useitem 13" then n = n + 1 end end
        return n
    end
    return r
end

local function start(r, dry)
    assert(SM.start(r.F, r.w, r.P, r.now, dry))
    r.step() -- PREP -> PULL
    r.step() -- PULL's first tick
end

function M.grab_fires_as_soon_as_a_mob_is_in_reach(T)
    local r = grab_rig()
    fakes.npc(r.w, 10, 30, 0)
    fakes.npc(r.w, 11, 35, 5)
    fakes.npc(r.w, 12, 200, 0) -- more to pull, out of reach
    start(r)
    T.eq(r.F.state, S.PULL)
    T.eq(r.uses(), 1, "fired without walking up or waiting")
    T.eq(r.F.K.n, 2)
    r.step()
    T.eq(#r.w.haters, 2, "both counted as on me")
    for _ = 1, 10 do r.step() end
    T.eq(r.uses(), 1, "not again: they are on me")
end

function M.grab_walks_to_the_nearest_new_mob(T)
    local r = grab_rig()
    fakes.npc(r.w, 10, 200, 0)
    start(r)
    T.eq(r.uses(), 0)
    T.yes(fakes.sent(r.sent, "/nav id 10 distance=30"), "walks until it is well in reach")
    fakes.move_npc(r.w, 10, 25, 0) -- arrived
    r.step(500)
    T.eq(r.uses(), 1)
    T.yes(r.F.K.ids[10])
end

function M.grab_walks_on_while_it_recharges(T)
    local r = grab_rig()
    fakes.npc(r.w, 10, 30, 0)
    fakes.npc(r.w, 11, 200, 0)
    r.w.grab.ready_in = 10
    start(r)
    T.eq(r.uses(), 0)
    for _ = 1, 10 do r.step() end
    T.yes(r.F.passed[10], "walked past the one in reach")
    T.yes(fakes.sent(r.sent, "/nav id 11 distance=30"), "on to the next")
    -- Ready again: it fires on what is in reach.
    r.w.grab.ready_in = 0
    r.step(500)
    T.eq(r.uses(), 1)
    T.eq(next(r.F.passed), nil, "past mobs may be walked to again")
end

function M.grab_waits_when_only_walked_past_mobs_are_left(T)
    local r = grab_rig()
    fakes.npc(r.w, 10, 30, 0)
    r.w.grab.ready_in = 10
    start(r)
    for _ = 1, 15 do r.step() end
    T.eq(r.F.state, S.PULL, "does not give up on the pull")
    T.has(r.F.status, "Waiting for Staff of Temperate Flux")
end

function M.grab_holds_for_a_named_mob_and_pulls_the_old_way(T)
    local r = grab_rig()
    fakes.npc(r.w, 10, 30, 0)
    fakes.npc(r.w, 9, 40, 0, { name = "Lord Bob" })
    r.w.named_ids[9] = true
    start(r)
    r.step(500)
    T.eq(r.uses(), 0)
    T.has(r.F.grab.hold, "Lord Bob")
    r.step()
    T.yes(fakes.sent(r.sent, "/nav id 10 distance=15"), "walks up to it as without the clicky")
end

function M.grab_holds_while_a_player_is_near(T)
    local r = grab_rig()
    fakes.npc(r.w, 10, 30, 0)
    r.w.players = { { id = 77, x = 50, y = 0, z = 0 } }
    start(r)
    r.step(500)
    T.eq(r.uses(), 0)
    T.eq(r.F.grab.hold, "a player is near")
end

function M.grab_gathers_a_pack_bigger_than_the_games_list(T)
    local r = grab_rig({ pull = { target_count = 30, hard_cap = 100, grab_item = "Staff of Temperate Flux", leash = "roam" },
        gather = { at = "here", settle_s = 60 } })
    for i = 1, 30 do fakes.npc(r.w, 100 + i, 20 + (i % 5), i % 7) end
    fakes.npc(r.w, 500, 200, 0) -- more to pull, out of reach
    start(r)
    T.eq(r.uses(), 1)
    T.eq(r.F.K.n, 30)
    r.step()
    T.eq(r.F.state, S.GATHER, "30 on me, though the game's list holds 20")
    T.has(r.F.events[#r.F.events].text, "30 mobs on me")
    T.no(fakes.sent(r.sent, "/nav locxyz 0 0 0"), "burns where it stands")
end

function M.grab_burn_lasts_until_the_whole_pack_is_dead(T)
    local r = grab_rig({ pull = { target_count = 25, hard_cap = 100, grab_item = "Staff of Temperate Flux", leash = "roam" },
        gather = { at = "here", settle_s = 0 } })
    for i = 1, 25 do fakes.npc(r.w, 100 + i, 10, 0) end
    start(r)
    T.yes(r.run_until(S.BURN, 3000))
    for i = 1, 24 do fakes.kill_npc(r.w, 100 + i) end
    for _ = 1, 30 do r.step() end
    T.eq(r.F.state, S.BURN, "one is left")
    T.eq(#r.w.haters, 1)
    fakes.kill_npc(r.w, 125)
    T.yes(r.run_until(S.LOOT, 3000))
end

function M.grab_over_the_cap_burns_at_once(T)
    local r = grab_rig({ pull = { target_count = 50, hard_cap = 60, grab_item = "Staff of Temperate Flux", leash = "roam" } })
    for i = 1, 70 do fakes.npc(r.w, 100 + i, 10, 0) end
    start(r)
    r.step()
    T.eq(r.F.state, S.BURN)
end

function M.grab_dry_run_sends_nothing(T)
    local r = grab_rig()
    fakes.npc(r.w, 10, 30, 0)
    start(r, true)
    for _ = 1, 10 do r.step() end
    T.eq(#r.sent, 0)
    T.eq(r.F.K.n, 0)
    T.has(r.F.status, "would hit 1 new mob")
end

function M.grab_clicky_not_carried_pulls_one_by_one(T)
    local r = grab_rig()
    r.w.grab = nil
    r.w.cands = { { id = 10, name = "a bat", dist = 100 } }
    r.w.mobs[10] = { dist = 100, alive = true }
    start(r)
    T.eq(r.F.grab_why, "not carried")
    T.yes(fakes.sent(r.sent, "/nav id 10 distance=15"))
end

function M.grab_targeted_clicky_walks_closer_when_out_of_sight(T)
    local r = grab_rig()
    fakes.grab_item(r.w, "single", 150)
    fakes.npc(r.w, 10, 80, 0)
    r.w.hidden[10] = true -- behind a wall
    start(r)
    r.step(500)
    T.eq(r.uses(), 0, "never fires at a mob it cannot see")
    T.yes(fakes.sent(r.sent, "/nav id 10 distance=15"), "walks around to it")
    r.w.hidden[10] = nil
    r.step(500)
    T.eq(r.uses(), 1)
    T.yes(fakes.sent(r.sent, "/target id 10"))
end

return M
