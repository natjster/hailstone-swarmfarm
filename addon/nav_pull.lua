-- SwarmFarm: which mob to pull next, and how a pull is going. Pure: no Hailstone globals.
--
-- The world (lib/world.lua) hands over the nearest live NPCs that Hailstone's own spawn search
-- already filtered (an NPC, targetable, within the radius of the start point or of me, within the
-- height band, and with no other player near it when that is switched on). This module applies the
-- rest: mobs already on me, mobs given up on, named mobs, the ignore list, the level band and other
-- players' pets.

local C = require("constants")

local M = {}

M.STUCK_MS = 10000

-- True when `name` holds any entry of the ignore list (any case).
function M.ignored(name, ignore)
    local low = (name or ""):lower()
    for _, part in ipairs(ignore or {}) do
        local p = part:lower()
        if p ~= "" and low:find(p, 1, true) then return true end
    end
    return false
end

-- Why `c` (a candidate: {id, name, level, named, owned}) is not pulled, or nil when it may be.
function M.reject(c, pull, hater_ids, skip, now)
    if hater_ids[c.id] then return "already on me" end
    local until_ms = skip[c.id]
    if until_ms and until_ms > now then return "given up on" end
    if c.owned then return "someone's pet" end
    if pull.skip_named and c.named then return "named" end
    if pull.min_level > 0 and (c.level or 0) < pull.min_level then return "level too low" end
    if pull.max_level > 0 and (c.level or 0) > pull.max_level then return "level too high" end
    if M.ignored(c.name, pull.ignore) then return "on the ignore list" end
    return nil
end

-- The first candidate (they come nearest first) that may be pulled, or nil.
function M.choose(candidates, pull, hater_ids, skip, now)
    for _, c in ipairs(candidates or {}) do
        if not M.reject(c, pull, hater_ids, skip, now) then return c end
    end
    return nil
end

-- Forget skips that ran out, so the table stays small.
function M.expire(skip, now)
    for id, until_ms in pairs(skip) do
        if until_ms <= now then skip[id] = nil end
    end
end

-- A pull of one mob: { id, name, started, arrived_at, tagged, last_nav, best_dist, best_at }.
function M.new_pull(c, now)
    return { id = c.id, name = c.name, started = now, arrived_at = nil, tagged = false, last_nav = now,
        best_dist = c.dist or math.huge, best_at = now }
end

-- What to do with the pull this tick, given the mob as it is now (`mob`: {dist, alive}, or nil when it
-- is gone) and whether it is on me. Returns one of:
--   "pulled"    it is on me: look for the next one
--   "gone"      it died or left
--   "give_up"   too long, or it never came: skip it for a while
--   "tag"       it is near and has not come: use the tag action on it
--   "renav"     the walk stopped short: send it again
--   "wait"      keep going
function M.step(pull_state, mob, is_hater, nav_active, pull, now)
    if is_hater then return "pulled" end
    if not mob or not mob.alive then return "gone" end
    if now - pull_state.started > pull.give_up_s * 1000 then return "give_up" end
    if mob.dist < pull_state.best_dist - 3 then
        pull_state.best_dist, pull_state.best_at = mob.dist, now
    end
    if mob.dist <= pull.approach + 5 then
        pull_state.arrived_at = pull_state.arrived_at or now
        local waited = now - pull_state.arrived_at
        if waited >= pull.aggro_wait_s * 1000 then
            if pull.tag_kind ~= "" and not pull_state.tagged then return "tag" end
            -- Tagged (or nothing to tag with) and still not coming: give it twice the wait, then go on.
            if waited >= pull.aggro_wait_s * 2000 + 1000 then return "give_up" end
        end
        return "wait"
    end
    -- No closer for STUCK_MS: the walk is stuck or the mob cannot be reached.
    if now - pull_state.best_at > M.STUCK_MS then return "give_up" end
    if not nav_active and now - pull_state.last_nav >= C.RENAV_MS then return "renav" end
    return "wait"
end

-- A pull with the grab clicky (grab.lua): walk until the mob is within `reach`; the clicky fires by
-- itself once it is. `clicky`: "ready", "soon", "recharging", or "held" (it may not fire here: a mob it
-- may not pull, or a player, is near). `seen`: false when the clicky needs a target and I cannot see
-- this one. Returns what M.step does, and also:
--   "pass"      in reach while the clicky recharges: go on to the next mob
--   "closer"    in reach but out of sight: walk up close (still stuck after STUCK_MS: "give_up")
--   "close_in"  held: walk up to it and pull it as without the clicky (M.step from then on)
function M.grab_step(pull_state, mob, on_me, nav_active, pull, reach, clicky, now, seen)
    if on_me then return "pulled" end
    if not mob or not mob.alive then return "gone" end
    if clicky == "held" or pull_state.close then
        if not pull_state.close then
            pull_state.close = true
            pull_state.best_at, pull_state.arrived_at = now, nil
            return "close_in"
        end
        return M.step(pull_state, mob, false, nav_active, pull, now)
    end
    if now - pull_state.started > pull.give_up_s * 1000 then return "give_up" end
    if mob.dist < pull_state.best_dist - 3 then
        pull_state.best_dist, pull_state.best_at = mob.dist, now
    end
    if mob.dist <= reach and seen == false then
        if not pull_state.closer then
            pull_state.closer = true
            pull_state.best_at = now
            return "closer"
        end
    elseif mob.dist <= reach then
        pull_state.best_at = now -- arrived: not stuck
        if clicky == "recharging" then return "pass" end
        return "wait"
    end
    if now - pull_state.best_at > M.STUCK_MS then return "give_up" end
    if not nav_active and now - pull_state.last_nav >= C.RENAV_MS then return "renav" end
    return "wait"
end

return M
