-- grab.lua (the grab clicky and the pack) and nav_pull.grab_step.

local grab = require("grab")
local nav_pull = require("nav_pull")
local config = require("config")
local C = require("constants")

local M = {}

local function pull(o)
    local p = config.repair({}).pull
    for k, v in pairs(o or {}) do p[k] = v end
    return p
end

local function scan(npcs, players)
    return { me = { x = 0, y = 0, z = 0 }, npcs = npcs or {}, players = players or {} }
end

local function npc(id, x, y, o)
    local n = { id = id, name = "a mob " .. id, level = 50, x = x, y = y, z = 0, owned = false }
    for k, v in pairs(o or {}) do n[k] = v end
    return n
end

local function none() return false end

local function item(target_type, range, ae_range)
    return { name = "Staff of Temperate Flux", ready_in = 0, charges = 0, max_charges = -1,
        spell_info = { name = "Temperate Flux", target_type = target_type, range = range, ae_range = ae_range } }
end

local PB = { kind = "pb", reach = 50, radius = 0, spell = "x" }

-- ------------------------------------------------------------------ the clicky

function M.info_reads_how_it_hits(T)
    local g = grab.info(item(4, 0, 50))
    T.eq(g.kind, "pb")
    T.eq(g.reach, 50)
    g = grab.info(item(8, 200, 30))
    T.eq(g.kind, "aoe")
    T.eq(g.reach, 200)
    T.eq(g.radius, 30)
    T.eq(grab.info(item(5, 150, 0)).kind, "single")
    local none_g, why = grab.info(nil)
    T.eq(none_g, nil)
    T.eq(why, "not carried")
    none_g, why = grab.info(item(6, 0, 0)) -- Self
    T.eq(none_g, nil)
    T.has(why, "does not hit mobs")
    T.has(grab.describe(PB), "within 50 of you")
end

function M.readiness(T)
    local it = item(4, 0, 50)
    T.eq(grab.readiness(it), "ready")
    it.ready_in = 1
    T.eq(grab.readiness(it), "soon")
    it.ready_in = 8
    T.eq(grab.readiness(it), "recharging")
    it.ready_in, it.max_charges, it.charges = 0, 5, 0
    T.eq(grab.readiness(it), "recharging", "out of charges")
end

-- ------------------------------------------------------------------ fire or hold

function M.fires_on_one_new_mob_in_reach(T)
    local K = grab.new_pack()
    local d = grab.decide(PB, scan({ npc(1, 30, 0), npc(2, 300, 0) }), K, pull(), none)
    T.yes(d and d.fire)
    T.eq(#d.hits, 1)
    T.eq(d.hits[1].id, 1)
    T.eq(d.target, nil, "around me: no target")
end

function M.nothing_new_in_reach(T)
    T.eq(grab.decide(PB, scan({ npc(2, 300, 0) }), grab.new_pack(), pull(), none), nil)
end

function M.mobs_on_me_never_count(T)
    local K = grab.new_pack()
    grab.hit(K, { npc(1, 30, 0) }, { x = 0, y = 0, z = 0 }, 0)
    T.eq(grab.decide(PB, scan({ npc(1, 20, 0) }), K, pull(), none), nil, "only mobs already on me in reach")
    -- A named mob already on me does not hold it either.
    local named = function(id) return id == 1 end
    local d = grab.decide(PB, scan({ npc(1, 20, 0), npc(3, 25, 0) }), K, pull(), named)
    T.yes(d and d.fire)
    T.eq(#d.hits, 1)
    T.eq(d.hits[1].id, 3)
end

function M.holds_for_mobs_it_may_not_pull(T)
    local K = grab.new_pack()
    local named = function(id) return id == 9 end
    local d = grab.decide(PB, scan({ npc(1, 30, 0), npc(9, 40, 0, { name = "Lord Bob" }) }), K, pull(), named)
    T.has(d.hold, "named mob in range (Lord Bob)")
    -- Just past the clicky's reach (inside the margin) still holds.
    d = grab.decide(PB, scan({ npc(1, 30, 0), npc(9, 52, 0) }), K, pull(), named)
    T.yes(d.hold)
    -- Named mobs allowed: it fires on both.
    d = grab.decide(PB, scan({ npc(1, 30, 0), npc(9, 40, 0) }), K, pull({ skip_named = false }), named)
    T.yes(d.fire)
    T.eq(#d.hits, 2)
    T.has(grab.decide(PB, scan({ npc(1, 30, 0), npc(4, 20, 0, { owned = true, name = "Bob`s pet" }) }), K, pull(), none).hold,
        "someone's pet")
    T.has(grab.decide(PB, scan({ npc(1, 30, 0), npc(5, 20, 0, { name = "a guard" }) }), K, pull({ ignore = { "guard" } }), none).hold,
        "ignore list")
    T.has(grab.decide(PB, scan({ npc(1, 30, 0), npc(6, 20, 0, { level = 90 }) }), K, pull({ max_level = 70 }), none).hold,
        "level too high")
end

function M.a_mob_it_may_not_pull_alone_is_walked_past(T)
    local named = function(id) return id == 9 end
    T.eq(grab.decide(PB, scan({ npc(9, 30, 0) }), grab.new_pack(), pull(), named), nil)
end

function M.holds_while_a_player_is_near(T)
    local s = scan({ npc(1, 30, 0) }, { { id = 50, x = 60, y = 0, z = 0 } })
    T.eq(grab.decide(PB, s, grab.new_pack(), pull(), none).hold, "a player is near")
    T.yes(grab.decide(PB, s, grab.new_pack(), pull({ skip_near_players = false }), none).fire)
    s.players[1].x = 500
    T.yes(grab.decide(PB, s, grab.new_pack(), pull(), none).fire)
end

function M.targeted_area_picks_the_biggest_hit(T)
    local g = { kind = "aoe", reach = 200, radius = 30, spell = "x" }
    local s = scan({ npc(1, 100, 0), npc(2, 150, 0), npc(3, 155, 0), npc(4, 160, 10), npc(5, 400, 0) })
    local d = grab.decide(g, s, grab.new_pack(), pull(), none)
    T.yes(d.fire)
    T.eq(#d.hits, 3)
    T.yes(d.target == 2 or d.target == 3 or d.target == 4)
end

function M.targeted_area_avoids_a_named_mob(T)
    local g = { kind = "aoe", reach = 200, radius = 30, spell = "x" }
    local named = function(id) return id == 9 end
    local d = grab.decide(g, scan({ npc(1, 100, 0), npc(9, 110, 0), npc(2, -150, 0) }), grab.new_pack(), pull(), named)
    T.yes(d.fire)
    T.eq(d.target, 2, "the target whose hit misses the named mob")
    d = grab.decide(g, scan({ npc(1, 100, 0), npc(9, 110, 0) }), grab.new_pack(), pull(), named)
    T.has(d.hold, "named")
end

function M.single_target(T)
    local g = { kind = "single", reach = 150, radius = 0, spell = "x" }
    local d = grab.decide(g, scan({ npc(1, 100, 0), npc(2, 120, 0) }), grab.new_pack(), pull(), none)
    T.yes(d.fire)
    T.eq(#d.hits, 1)
    T.yes(d.target == 1 or d.target == 2)
end

-- ------------------------------------------------------------------ the pack

local ME = { x = 0, y = 0, z = 0 }

local function haters(n)
    local out = {}
    for i = 1, n do out[i] = { id = i, name = "a mob " .. i, x = 5, y = 0, z = 0, dist = 5 } end
    return out
end

function M.pack_counts_past_the_games_twenty(T)
    local K = grab.new_pack()
    grab.confirm(K, haters(20), 20, ME, 0)
    local hit = {}
    for i = 101, 180 do hit[#hit + 1] = npc(i, 10, 0) end
    grab.hit(K, hit, ME, 0)
    T.eq(K.n, 100)
    T.eq(#grab.list(K), 100)
end

function M.pack_list_is_nearest_first(T)
    local K = grab.new_pack()
    grab.hit(K, { npc(1, 80, 0), npc(2, 10, 0), npc(3, 40, 0) }, ME, 0)
    local l = grab.list(K)
    T.eq(l[1].id, 2)
    T.eq(l[3].id, 1)
end

function M.mobs_only_the_list_showed_leave_with_it(T)
    local K = grab.new_pack()
    grab.confirm(K, haters(3), 20, ME, 0)
    T.eq(K.n, 3)
    grab.confirm(K, { haters(3)[1] }, 20, ME, 100)
    T.eq(K.n, 1, "the list has room: the other two left")
    -- A full list can hide mobs still on me: they stay.
    local K2 = grab.new_pack()
    grab.confirm(K2, haters(20), 20, ME, 0)
    local nineteen = haters(20)
    table.remove(nineteen)
    nineteen[20] = { id = 21, name = "a mob 21", x = 5, y = 0, z = 0, dist = 5 }
    grab.confirm(K2, nineteen, 20, ME, 100)
    T.eq(K2.n, 21)
end

function M.dead_mobs_leave_the_pack(T)
    local K = grab.new_pack()
    grab.hit(K, { npc(1, 10, 0), npc(2, 20, 0) }, ME, 0)
    grab.refresh(K, scan({ npc(2, 20, 0) }), {}, 500)
    T.eq(K.n, 1)
    T.yes(K.ids[2])
end

function M.a_mob_that_never_moved_did_not_take_the_hit(T)
    local K = grab.new_pack()
    grab.hit(K, { npc(1, 45, 0), npc(2, 45, 10) }, ME, 0)
    -- Mob 2 comes; mob 1 stays where it was.
    grab.refresh(K, scan({ npc(1, 45, 0), npc(2, 20, 5) }), {}, 1000)
    T.eq(K.n, 2, "not yet")
    grab.refresh(K, scan({ npc(1, 45, 0), npc(2, 5, 0) }), {}, C.PACK_STILL_MS + 100)
    T.eq(K.n, 1)
    T.yes(K.ids[2])
    -- One standing next to me stays (it has nowhere to go).
    local K2 = grab.new_pack()
    grab.hit(K2, { npc(3, 10, 0) }, ME, 0)
    grab.refresh(K2, scan({ npc(3, 10, 0) }), {}, C.PACK_STILL_MS + 100)
    T.eq(K2.n, 1)
end

function M.a_mob_far_away_long_enough_lost_interest(T)
    local K = grab.new_pack()
    grab.hit(K, { npc(1, 30, 0) }, ME, 0)
    grab.refresh(K, scan({ npc(1, 400, 0) }), {}, 1000)
    T.eq(K.n, 1)
    grab.refresh(K, scan({ npc(1, 400, 0) }), {}, 1000 + C.PACK_FAR_MS - 100)
    T.eq(K.n, 1)
    grab.refresh(K, scan({ npc(1, 400, 0) }), {}, 1000 + C.PACK_FAR_MS)
    T.eq(K.n, 0)
end

-- ------------------------------------------------------------------ the walk

local function ps(dist)
    return nav_pull.new_pull({ id = 1, name = "a bat", dist = dist }, 0)
end

function M.grab_step_walks_until_in_reach(T)
    local p = pull()
    local s = ps(200)
    T.eq(nav_pull.grab_step(s, { dist = 200, alive = true }, false, true, p, 40, "ready", 100), "wait")
    T.eq(nav_pull.grab_step(s, { dist = 30, alive = true }, false, true, p, 40, "ready", 200), "wait",
        "in reach and ready: the next look fires")
    T.eq(nav_pull.grab_step(s, { dist = 30, alive = true }, false, true, p, 40, "soon", 300), "wait")
    T.eq(nav_pull.grab_step(s, { dist = 30, alive = true }, false, true, p, 40, "recharging", 400), "pass")
    T.eq(nav_pull.grab_step(s, { dist = 30, alive = true }, true, true, p, 40, "ready", 500), "pulled")
end

function M.grab_step_held_pulls_the_old_way(T)
    local p = pull({ approach = 15, aggro_wait_s = 3, tag_kind = "aa", tag_name = "Boastful Bellow" })
    local s = ps(30)
    T.eq(nav_pull.grab_step(s, { dist = 30, alive = true }, false, true, p, 40, "held", 0), "close_in")
    T.eq(nav_pull.grab_step(s, { dist = 14, alive = true }, false, false, p, 40, "ready", 100), "wait",
        "from then on as without the clicky")
    T.eq(nav_pull.grab_step(s, { dist = 14, alive = true }, false, false, p, 40, "ready", 3200), "tag")
end

function M.a_target_must_be_in_sight(T)
    local g = { kind = "single", reach = 150, radius = 0, spell = "x" }
    local seen = function(id) return id ~= 1 end
    local d = grab.decide(g, scan({ npc(1, 50, 0), npc(2, 120, 0) }), grab.new_pack(), pull(), none, seen)
    T.eq(d.target, 2, "the one I can see, though farther")
    T.eq(grab.decide(g, scan({ npc(1, 50, 0) }), grab.new_pack(), pull(), none, seen), nil, "none in sight: walk on")
    local a = { kind = "aoe", reach = 200, radius = 30, spell = "x" }
    T.eq(grab.decide(a, scan({ npc(1, 50, 0), npc(3, 60, 0) }), grab.new_pack(), pull(), none, function(id) return id == 3 end).target, 3)
    -- Around me, no target is needed.
    T.yes(grab.decide(PB, scan({ npc(1, 30, 0) }), grab.new_pack(), pull(), none, function() return false end).fire)
end

function M.grab_step_walks_closer_to_a_mob_out_of_sight(T)
    local p = pull({ approach = 15 })
    local s = ps(200)
    T.eq(nav_pull.grab_step(s, { dist = 100, alive = true }, false, true, p, 120, "ready", 100, false), "closer")
    T.eq(nav_pull.grab_step(s, { dist = 60, alive = true }, false, true, p, 120, "ready", 200, false), "wait")
    T.eq(nav_pull.grab_step(s, { dist = 50, alive = true }, false, true, p, 120, "ready", 300, true), "wait",
        "in sight: the next look fires")
    -- Never in sight and no closer: given up.
    local s2 = ps(100)
    nav_pull.grab_step(s2, { dist = 100, alive = true }, false, true, p, 120, "ready", 0, false)
    T.eq(nav_pull.grab_step(s2, { dist = 100, alive = true }, false, true, p, 120, "ready", nav_pull.STUCK_MS + 100, false),
        "give_up")
end

return M
