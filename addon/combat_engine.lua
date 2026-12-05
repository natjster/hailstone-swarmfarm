-- SwarmFarm: the Kill Rotation Queue and the buffs. Picks what to fire and fires it through `act`
-- (lib/act.lua). Pure: no Hailstone globals; the world snapshot (lib/world.lua) answers readiness.
--
-- An entry fires when all of these hold:
--   it is switched on, and its phase is the loop's phase now (pre_burn while the pack settles, burn,
--   emergency, recover);
--   at least `min_mobs` mobs are on me; my health is at or below `max_hp`; my mana and endurance are
--   at or above `min_mana` and `min_end`;
--   its own recast (`recast_s`) has run out, and the game says it is ready (memorized and off its
--   timer, an AA or discipline ready, a clicky carried and ready);
--   nothing is being cast, for spells, songs and items (AAs and disciplines may fire meanwhile);
--   the action gap since the last thing SwarmFarm did has passed.
-- Entries are tried in their order: the first that may fire, fires. One action a tick.

local M = {}

function M.new()
    return {
        last_fired = {},   -- entry key -> when it last fired (ms)
        last_action = -1e12,
        buff_tried = {},   -- buff key -> when it was last tried (ms)
        melody = nil,      -- the gems /melody was last given, while it sings
        last = "",         -- what was fired last, for the dashboard
    }
end

function M.key(e)
    return (e.phase or "") .. "|" .. e.kind .. "|" .. (e.name or "") .. "|" .. (e.gems or "") .. "|" .. (e.gem or 0)
end

local function label(e)
    if e.kind == "melody" then return "melody " .. e.gems end
    if e.name ~= "" then return e.name end
    return "gem " .. e.gem
end
M.label = label

-- Why `e` would not fire now in `phase` (nil: it would). `w` is the world snapshot.
function M.blocker(E, e, phase, w, gap_s, now)
    if not e.enabled then return "switched off" end
    if e.phase ~= phase then return "not this phase" end
    local mobs = #w.haters
    if mobs < e.min_mobs then return "needs " .. e.min_mobs .. " mobs" end
    if w.me.hp > e.max_hp then return "health above " .. e.max_hp .. "%" end
    if w.me.mana < e.min_mana then return "mana below " .. e.min_mana .. "%" end
    if w.me.endurance < e.min_end then return "endurance below " .. e.min_end .. "%" end
    local last = E.last_fired[M.key(e)]
    if last and e.recast_s > 0 and now - last < e.recast_s * 1000 then return "own recast" end
    if now - E.last_action < gap_s * 1000 then return "action gap" end
    if e.kind == "melody" then
        if E.melody == e.gems then return "already singing" end
        return nil
    end
    if w.me.casting and (e.kind == "spell" or e.kind == "song" or e.kind == "item") then return "casting" end
    local ok, why = w.ready(e)
    if not ok then return why or "not ready" end
    return nil
end

-- The first entry of `entries` that may fire in `phase`, and its index; nil when none may.
function M.pick(E, entries, phase, w, gap_s, now)
    for i, e in ipairs(entries) do
        if not M.blocker(E, e, phase, w, gap_s, now) then return e, i end
    end
    return nil
end

-- Fires `e`. `target_id`: whom to target first when the entry asks for it (nil: no target change).
function M.fire(E, e, w, act, now, target_id)
    if e.needs_target and target_id and target_id ~= 0 then act:target(target_id) end
    local sent = false
    if e.kind == "spell" or e.kind == "song" then
        local gem = e.gem > 0 and e.gem or w.gem_of(e.name)
        if gem then sent = act:cast_gem(gem) end
    elseif e.kind == "aa" or e.kind == "disc" then
        sent = act:use(e.kind, e.name)
    elseif e.kind == "item" then
        local it = w.item(e.name)
        if it then sent = act:use_item(it.slot, it.sub) end
    elseif e.kind == "melody" then
        sent = act:melody(e.gems)
        if sent then E.melody = e.gems end
    end
    E.last_fired[M.key(e)] = now
    E.last_action = now
    E.last = label(e)
    return sent
end

-- Stops a melody SwarmFarm started (before a burn, or when it stops).
function M.stop_melody(E, act)
    if E.melody then
        act:stop_song()
        E.melody = nil
    end
end

-- ------------------------------------------------------------------ buffs

function M.buff_key(b)
    return b.kind .. "|" .. b.name
end

-- The first buff that has dropped and may be cast now, or nil. A buff tried in the last 6 seconds is
-- left for the game to land, so a buff that never shows (another name, a stacking conflict) is not
-- cast over and over.
function M.next_buff(E, buffs, w, gap_s, now)
    if now - E.last_action < gap_s * 1000 then return nil end
    for _, b in ipairs(buffs) do
        if b.enabled then
            local shows = b.buff ~= "" and b.buff or b.name
            local tried = E.buff_tried[M.buff_key(b)]
            if not w.has_buff(shows) and not (tried and now - tried < 6000) then
                local busy = w.me.casting and (b.kind == "spell" or b.kind == "song" or b.kind == "item")
                if not busy and w.ready(b) then return b end
            end
        end
    end
    return nil
end

function M.fire_buff(E, b, w, act, now)
    if b.target_self and w.me.id then act:target(w.me.id) end
    local e = { kind = b.kind, name = b.name, gem = b.gem, gems = "", phase = "buff", needs_target = false }
    M.fire(E, e, w, act, now, nil)
    E.buff_tried[M.buff_key(b)] = now
end

return M
