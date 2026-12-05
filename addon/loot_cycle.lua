-- SwarmFarm: after the fight. Looting is the server's (Project Triune's LootNScoot loots and sells for
-- you), so SwarmFarm only waits a moment for it, checks the bags, rests, and paces the next pull.
-- Pure: no Hailstone globals.

local M = {}

-- My mana and endurance read 100 for a character without any (lib/world.lua), so they never hold
-- a rest open.
function M.needs_rest(me, r)
    return me.hp < r.med_hp or me.mana < r.med_mana or me.endurance < r.med_end
end

function M.rested(me, r)
    return me.hp >= r.resume_hp and me.mana >= r.resume_mana and me.endurance >= r.resume_end
end

-- True when the bags are too full to keep farming (0 switches the check off).
function M.bags_full(me, loot)
    return loot.free_slots_min > 0 and (me.free_slots or 0) < loot.free_slots_min
end

-- Done waiting for the server's auto-loot.
function M.loot_done(entered, now, loot)
    return now - entered >= loot.settle_s * 1000
end

-- With no mob to pull, the next look is due.
function M.rescan_due(entered, now, r)
    return now - entered >= r.rescan_s * 1000
end

return M
