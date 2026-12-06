-- SwarmFarm: the grab clicky and the pack. Pure: no Hailstone globals.
--
-- The pack is the mobs on me. The game's extended target list holds at most 20, so the pack keeps
-- every mob on that list and every mob the grab clicky hit, until it dies or leaves, stays far away
-- long enough to have lost interest, or (hit by the clicky) never moved and is not next to me: it did
-- not take the hit. Mobs that only the list showed leave the pack once the list, with room to spare,
-- no longer shows them.
--
-- The grab clicky is an item whose click hits mobs: every mob around me, every mob around a target, or
-- one target. While pulling it fires as soon as a mob not yet on me is in its reach. It holds while a
-- mob it may not pull (named, someone's pet, on the ignore list, outside the level band) would be hit
-- too, or another player is near. Mobs already on me never count either way.
--
-- Positions are the scan's (lib/world.lua w.scan): {x, y, z}, all in the same coordinates.

local C = require("constants")
local nav_pull = require("nav_pull")

local M = {}

M.FIRE_PART = 0.9   -- a mob is "in reach" within this share of the clicky's reach (a margin for movement)
M.HOLD_PART = 1.1   -- and a mob it may not pull holds it within this share

local function d2(a, b)
    local dx, dy, dz = a.x - b.x, a.y - b.y, (a.z or 0) - (b.z or 0)
    return dx * dx + dy * dy + dz * dz
end

-- ------------------------------------------------------------------ the clicky

-- The game's spell target types a grab can use.
local KINDS = { [4] = "pb", [8] = "aoe", [20] = "aoe", [5] = "single", [13] = "single" }
M.KIND_LABEL = {
    pb = "hits every mob within %d of you",
    aoe = "hits every mob within %d of a target up to %d away",
    single = "hits one mob up to %d away",
}

-- How the clicky `it` (w.grab_item) grabs: {kind, reach, radius, spell}, or nil and why it cannot.
-- reach: how near a mob must be to me to be hit (pb) or targeted (aoe, single); radius: the area hit
-- around the target (aoe; 0 otherwise).
function M.info(it)
    if not it then return nil, "not carried" end
    local s = it.spell_info
    if not s then return nil, "its click is not a spell SwarmFarm can read" end
    local kind = KINDS[s.target_type]
    if not kind then return nil, "its click (" .. s.name .. ") does not hit mobs around you or a target" end
    if kind == "pb" then
        if s.ae_range <= 0 then return nil, "its click (" .. s.name .. ") has no area" end
        return { kind = kind, reach = s.ae_range, radius = 0, spell = s.name }
    end
    if s.range <= 0 then return nil, "its click (" .. s.name .. ") has no range" end
    if kind == "aoe" and s.ae_range <= 0 then return nil, "its click (" .. s.name .. ") has no area" end
    return { kind = kind, reach = s.range, radius = kind == "aoe" and s.ae_range or 0, spell = s.name }
end

function M.describe(g)
    if g.kind == "pb" then return string.format(M.KIND_LABEL.pb, g.reach) end
    if g.kind == "aoe" then return string.format(M.KIND_LABEL.aoe, g.radius, g.reach) end
    return string.format(M.KIND_LABEL.single, g.reach)
end

-- Ready now ("ready"), in a second ("soon"), or not ("recharging").
function M.readiness(it)
    if it.max_charges > 0 and it.charges == 0 then return "recharging" end
    if it.ready_in <= 0 then return "ready" end
    if it.ready_in <= 1 then return "soon" end
    return "recharging"
end

-- ------------------------------------------------------------------ the pack

function M.new_pack()
    return { ids = {}, n = 0 }
end

local function put(K, id, name, pos, me, now, hit)
    if K.n >= C.PACK_MAX then return nil end
    local m = { id = id, name = name or "?", x = pos.x, y = pos.y, z = pos.z or 0,
        dist = math.sqrt(d2(pos, me)), since = now, moved = not hit, hit = hit and { x = pos.x, y = pos.y, z = pos.z or 0 },
        listed = not hit, far_since = nil }
    K.ids[id] = m
    K.n = K.n + 1
    return m
end

local function drop(K, id)
    if K.ids[id] then
        K.ids[id] = nil
        K.n = K.n - 1
    end
end

-- Adds the mobs the clicky just hit (scan entries).
function M.hit(K, npcs, me, now)
    for _, n in ipairs(npcs) do
        if not K.ids[n.id] then put(K, n.id, n.name, n, me, now, true) end
    end
end

-- Every tick: the mobs on the game's list (`haters`, {id, name, x, y, z, dist}) are in the pack, as they
-- are now. One the list showed before that it no longer shows (while it has room to spare: `slots`) has
-- left, unless the clicky hit it.
function M.confirm(K, haters, slots, me, now)
    local on = {}
    for _, h in ipairs(haters) do
        on[h.id] = true
        local m = K.ids[h.id] or put(K, h.id, h.name, h, me, now, false)
        if m then
            m.x, m.y, m.z, m.dist, m.name = h.x, h.y, h.z, h.dist, h.name or m.name
            m.moved, m.listed, m.far_since = true, true, nil
        end
    end
    if #haters < slots then
        for id, m in pairs(K.ids) do
            if m.listed and not m.hit and not on[id] then drop(K, id) end
        end
    end
end

-- Every scan (`scan`: w.scan()): mobs that died or left go; the rest take their place and distance now,
-- and go when they have lost interest or never took the clicky's hit. Mobs on the game's list stay.
function M.refresh(K, scan, on_list, now)
    local by_id = {}
    for _, n in ipairs(scan.npcs) do by_id[n.id] = n end
    local me = scan.me
    for id, m in pairs(K.ids) do
        local n = by_id[id]
        if not n then
            drop(K, id)
        elseif not on_list[id] then
            m.x, m.y, m.z = n.x, n.y, n.z
            m.dist = math.sqrt(d2(n, me))
            if not m.moved and m.hit and d2(n, m.hit) > C.PACK_STILL_MOVE * C.PACK_STILL_MOVE then m.moved = true end
            if m.dist > C.PACK_FAR then
                m.far_since = m.far_since or now
            else
                m.far_since = nil
            end
            if m.far_since and now - m.far_since >= C.PACK_FAR_MS then
                drop(K, id)
            elseif not m.moved and m.dist > C.PACK_NEAR and now - m.since >= C.PACK_STILL_MS then
                drop(K, id)
            end
        end
    end
end

-- The pack as a list, nearest first (what the loop calls the mobs on me).
function M.list(K)
    local out = {}
    for _, m in pairs(K.ids) do out[#out + 1] = m end
    table.sort(out, function(a, b)
        if a.dist ~= b.dist then return a.dist < b.dist end
        return a.id < b.id
    end)
    return out
end

-- ------------------------------------------------------------------ the walk

-- The nearest mobs not yet on me, for the walk (nav_pull.choose applies the pull rules to them): within
-- `pull.radius` (flat) and `pull.zradius` (up or down) of `around` (the start point) or of me, and with no
-- other player near when that is switched on. Nearest to me first, at most `max`. From the scan, not the
-- game's nearest-spawn search: a big pack around me would hide every other mob from that.
function M.candidates(scan, K, pull, around, named, max)
    local me = scan.me
    local at = around or me
    local r2 = pull.radius * pull.radius
    local p2 = pull.player_radius * pull.player_radius
    local list = {}
    for _, n in ipairs(scan.npcs) do
        if not K.ids[n.id] then
            local dx, dy = n.x - at.x, n.y - at.y
            if dx * dx + dy * dy <= r2 and math.abs((n.z or 0) - (at.z or 0)) <= pull.zradius then
                local near = false
                if pull.skip_near_players then
                    for _, p in ipairs(scan.players) do
                        if d2(p, n) < p2 then near = true break end
                    end
                end
                if not near then list[#list + 1] = { n = n, d = d2(n, me) } end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.d ~= b.d then return a.d < b.d end
        return a.n.id < b.n.id
    end)
    local out = {}
    for i = 1, math.min(max, #list) do
        local n = list[i].n
        out[i] = { id = n.id, name = n.name, level = n.level, owned = n.owned, named = named(n.id),
            dist = math.sqrt(list[i].d) }
    end
    return out
end

-- ------------------------------------------------------------------ fire or hold

-- Why the clicky may not hit `n` (a scan NPC), or nil when it may.
local function forbidden(n, pull, named)
    if n.owned then return "someone's pet in range (" .. n.name .. ")" end
    if pull.skip_named and named(n.id) then return "named mob in range (" .. n.name .. ")" end
    if nav_pull.ignored(n.name, pull.ignore) then return n.name .. " in range (ignore list)" end
    if pull.min_level > 0 and n.level < pull.min_level then return n.name .. " in range (level too low)" end
    if pull.max_level > 0 and n.level > pull.max_level then return n.name .. " in range (level too high)" end
    return nil
end

local function player_near(scan, at, pull)
    if not pull.skip_near_players then return false end
    local r2 = pull.player_radius * pull.player_radius
    for _, p in ipairs(scan.players) do
        if d2(p, at) < r2 then return true end
    end
    return false
end

local PLAYER = "a player is near"

-- The new mobs (not on me) within `r` of `at`, and the first reason one of them within `hold_r`
-- may not be hit.
local function around(scan, K, at, r, hold_r, pull, named)
    local hits, bad = {}, nil
    local r2, h2 = r * r, hold_r * hold_r
    for _, n in ipairs(scan.npcs) do
        if not K.ids[n.id] then
            local dd = d2(n, at)
            if dd <= h2 then
                if not bad then bad = forbidden(n, pull, named) end
                if dd <= r2 then hits[#hits + 1] = n end
            end
        end
    end
    return hits, bad
end

-- What the clicky `g` (M.info) would do now. Returns nil when no mob not yet on me is in reach (or,
-- for a clicky that needs a target, none I can see: `seen(id)`); {fire = true, hits = {...}, target = id
-- or nil} to fire (target it first when given); or {hold = why} when it may not fire.
function M.decide(g, scan, K, pull, named, seen)
    local me = scan.me
    if g.kind == "pb" then
        local hits, bad = around(scan, K, me, g.reach * M.FIRE_PART, g.reach * M.HOLD_PART, pull, named)
        -- A mob it may not hit only matters when an allowed one is in reach (otherwise: walk on).
        local good = {}
        for _, n in ipairs(hits) do
            if not forbidden(n, pull, named) then good[#good + 1] = n end
        end
        if #good == 0 then return nil end
        if bad then return { hold = bad } end
        if player_near(scan, me, pull) then return { hold = PLAYER } end
        return { fire = true, hits = hits }
    end

    -- aoe and single: a target in reach. Among those it may hit, the one whose hit takes the most new mobs.
    local reach2 = (g.reach * M.FIRE_PART) ^ 2
    local first_why, best, best_hits = nil, nil, nil
    local looked = 0
    for _, t in ipairs(scan.npcs) do
        if not K.ids[t.id] and d2(t, me) <= reach2 and not forbidden(t, pull, named)
            and (not seen or seen(t.id)) then
            looked = looked + 1
            local hits, bad = { t }, nil
            if g.kind == "aoe" then
                hits, bad = around(scan, K, t, g.radius * M.FIRE_PART, g.radius * M.HOLD_PART, pull, named)
            end
            if not bad and player_near(scan, t, pull) then bad = PLAYER end
            if bad then
                first_why = first_why or bad
            elseif not best or #hits > #best_hits then
                best, best_hits = t, hits
            end
            if looked >= 20 then break end
        end
    end
    if best then return { fire = true, hits = best_hits, target = best.id } end
    if first_why then return { hold = first_why } end
    return nil
end

return M
