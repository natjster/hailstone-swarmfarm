-- The Farm tab's choices (addon/choices.lua): each reads back from the settings it stands for, writes
-- only those, and reads "custom" once they were changed one by one.

local config = require("config")
local choices = require("choices")
local preset = require("presets.ddd_swarm")
local C = require("constants")

local M = {}

function M.defaults_read_as_plain_choices(T)
    for _, p in ipairs({ config.repair({}), config.repair(preset) }) do
        T.eq(choices.style(p), "camp", p.name)
        T.eq(choices.safety(p), "normal", p.name)
        local v, together = choices.rest(p)
        T.eq(v, 40, p.name)
        T.yes(together, p.name)
        T.eq(p.pull.hard_cap, choices.cap_for(p.pull.target_count), p.name .. ": the burn cap follows the pack")
    end
end

function M.farm_style_sets_both_settings(T)
    local p = config.repair({})
    T.yes(choices.set_style(p, "here"))
    T.eq(p.pull.leash, "roam")
    T.eq(p.gather.at, "here")
    T.eq(choices.style(p), "here")
    T.yes(choices.set_style(p, "camp"))
    T.eq(p.pull.leash, "camp")
    T.eq(p.gather.at, "camp")
    p.gather.at = "here" -- set apart
    T.eq(choices.style(p), "custom")
    T.no(choices.set_style(p, "custom"), "custom is read only")
    T.eq(p.gather.at, "here")
end

function M.safety_levels_set_the_health_lines(T)
    local p = config.repair({})
    T.yes(choices.set_safety(p, "careful"))
    T.eq(choices.safety(p), "careful")
    T.yes(p.pull.early_burn_hp > 60 and p.safety.emergency_hp > 35 and p.recover.med_hp > 50)
    T.yes(choices.set_safety(p, "bold"))
    T.eq(choices.safety(p), "bold")
    T.yes(p.pull.early_burn_hp < 60 and p.safety.emergency_hp < 35 and p.recover.med_hp < 50)
    T.yes(choices.set_safety(p, "normal"))
    T.eq(choices.safety(p), "normal")
    p.safety.emergency_hp = 20
    T.eq(choices.safety(p), "custom")
    T.no(choices.set_safety(p, "custom"))
    T.eq(p.safety.emergency_hp, 20)
end

function M.every_safety_level_survives_repair(T)
    for _, k in ipairs(choices.SAFETY) do
        local p = config.repair({})
        choices.set_safety(p, k)
        T.eq(choices.safety(config.repair(p)), k, k)
    end
end

function M.safety_described_in_one_line(T)
    local p = config.repair({})
    T.has(choices.describe_safety(p), "below 60% health")
    T.has(choices.describe_safety(p), "emergency below 35%")
    p.safety.emergency_hp = 0
    T.has(choices.describe_safety(p), "no emergency line")
end

function M.rest_sets_mana_and_endurance(T)
    local p = config.repair({})
    choices.set_rest(p, 30)
    local r = p.recover
    T.eq(r.med_mana, 30)
    T.eq(r.med_end, 30)
    T.eq(r.resume_mana, 75)
    T.eq(r.resume_end, 75)
    T.eq(r.med_hp, 50, "health is left to Safety")
    choices.set_rest(p, 90)
    T.eq(p.recover.resume_mana, 100, "never past 100")
    p.recover.med_end = 10
    local v, together = choices.rest(p)
    T.eq(v, 90)
    T.no(together)
end

function M.burn_cap_follows_the_pack(T)
    T.eq(choices.cap_for(1), 7)
    T.eq(choices.cap_for(6), 12)
    T.eq(choices.cap_for(8), 14)
    T.eq(choices.cap_for(40), 60)
    T.eq(choices.cap_for(C.MAX_TARGET), C.MAX_HARD_CAP)
    for n = 1, C.MAX_TARGET do
        local cap = choices.cap_for(n)
        if cap < n or cap > C.MAX_HARD_CAP then T.yes(false, "cap for " .. n .. ": " .. cap) end
    end
    local p = config.repair({})
    choices.set_target(p, 20)
    T.eq(p.pull.target_count, 20)
    T.eq(p.pull.hard_cap, 30)
end

return M
