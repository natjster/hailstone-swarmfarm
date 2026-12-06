-- SwarmFarm: the few choices the Farm tab offers, each standing for several settings of a profile.
--
--   Farm style   where it looks for mobs (pull.leash) and where it fights them (gather.at)
--   Safety       the health lines: burn early, emergency, rest, and go on after resting
--   Rest         the mana and endurance lines: rest below, and go on at
--   Burn cap     "burn at once above" follows Mobs to gather
--
-- Nothing new is saved: a choice only writes the settings behind it, and reads back from them. When
-- those were changed one by one (in the folded sections), the choice reads "custom".
-- Pure: no Hailstone globals.

local C = require("constants")

local M = {}

-- ------------------------------------------------------------------ farm style

M.STYLES = { "camp", "here" }
M.STYLE_LABEL = {
    camp = "Bring them back to my start point",
    here = "Fight where I stand",
    custom = "Custom (set under the sections below)",
}
local STYLE = {
    camp = { leash = "camp", at = "camp" },
    here = { leash = "roam", at = "here" },
}

function M.style(P)
    for _, k in ipairs(M.STYLES) do
        local s = STYLE[k]
        if P.pull.leash == s.leash and P.gather.at == s.at then return k end
    end
    return "custom"
end

function M.set_style(P, k)
    local s = STYLE[k]
    if not s then return false end
    P.pull.leash, P.gather.at = s.leash, s.at
    return true
end

-- ------------------------------------------------------------------ safety

M.SAFETY = { "careful", "normal", "bold" }
M.SAFETY_LABEL = { careful = "Careful", normal = "Normal", bold = "Bold", custom = "Custom (set under Safety below)" }
-- Normal is the defaults of config.lua.
local SAFETY = {
    careful = { early_burn_hp = 75, emergency_hp = 45, med_hp = 60, resume_hp = 95 },
    normal = { early_burn_hp = 60, emergency_hp = 35, med_hp = 50, resume_hp = 90 },
    bold = { early_burn_hp = 40, emergency_hp = 25, med_hp = 35, resume_hp = 80 },
}

local function health_lines(P)
    return { early_burn_hp = P.pull.early_burn_hp, emergency_hp = P.safety.emergency_hp,
        med_hp = P.recover.med_hp, resume_hp = P.recover.resume_hp }
end

function M.safety(P)
    local now = health_lines(P)
    for _, k in ipairs(M.SAFETY) do
        local same = true
        for key, v in pairs(SAFETY[k]) do
            if now[key] ~= v then same = false end
        end
        if same then return k end
    end
    return "custom"
end

function M.set_safety(P, k)
    local s = SAFETY[k]
    if not s then return false end
    P.pull.early_burn_hp, P.safety.emergency_hp = s.early_burn_hp, s.emergency_hp
    P.recover.med_hp, P.recover.resume_hp = s.med_hp, s.resume_hp
    return true
end

-- What the profile's health lines do, in one sentence.
function M.describe_safety(P)
    local h = health_lines(P)
    local emergency = h.emergency_hp > 0 and string.format("emergency below %d%%", h.emergency_hp) or "no emergency line"
    return string.format("Stops pulling and burns below %d%% health, %s, rests below %d%% until %d%%.",
        h.early_burn_hp, emergency, h.med_hp, h.resume_hp)
end

-- ------------------------------------------------------------------ rest (mana and endurance)

M.REST_GAP = 45 -- rests until this much above the line

function M.resume_for(v)
    return math.min(100, v + M.REST_GAP)
end

-- The line, and whether mana and endurance follow it together (false: they were set apart).
function M.rest(P)
    local r = P.recover
    local v = r.med_mana
    local together = r.med_end == v and r.resume_mana == M.resume_for(v) and r.resume_end == M.resume_for(v)
    return v, together
end

function M.set_rest(P, v)
    v = math.max(0, math.min(100, math.floor(v)))
    local r = P.recover
    r.med_mana, r.med_end = v, v
    r.resume_mana, r.resume_end = M.resume_for(v), M.resume_for(v)
end

-- ------------------------------------------------------------------ burn cap

-- "Burn at once above" for a pack of `target`: a few more than the pack, half again for big ones.
function M.cap_for(target)
    return math.min(C.MAX_HARD_CAP, math.max(target, target + math.max(6, math.ceil(target / 2))))
end

-- Mobs to gather, with the burn cap set to go with it.
function M.set_target(P, n)
    P.pull.target_count = n
    P.pull.hard_cap = M.cap_for(n)
end

return M
