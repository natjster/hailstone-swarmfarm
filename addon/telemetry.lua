-- SwarmFarm: the session's numbers for the dashboard. Pure: no Hailstone globals.
--
-- PP is platinum: the carried coin plus the bank's, so coin the server's auto-sell banks still
-- counts. Kills are the mobs that were on the extended target list and then died. Time counts only
-- while the loop runs, so a pause does not lower the per-hour rates. Nothing here leaves memory.

local C = require("constants")

local M = {}

local REFRESH_MS = 500 -- the display strings are rebuilt at most this often

function M.new()
    local T = {
        running_ms = 0,      -- time the loop has run this session
        phase_ms = {},       -- phase -> time spent in it
        copper = 0,          -- coin gained while the loop ran (copper)
        coin_last = nil,     -- the last coin reading
        kills = 0,
        pulls = 0,
        tracked = {},        -- spawn id -> true: mobs on me, to count when they die
        last_tick = nil,
        built_at = -1e12,
        text = {},           -- the dashboard's strings, rebuilt every REFRESH_MS
        split = {},          -- phase -> fraction 0..1, for the bars
    }
    for _, p in ipairs(C.PHASES) do
        T.phase_ms[p] = 0
        T.split[p] = 0
    end
    M.build(T, 0)
    return T
end

function M.reset(T)
    local fresh = M.new()
    for k, v in pairs(fresh) do T[k] = v end
end

function M.note_pull(T)
    T.pulls = T.pulls + 1
end

function M.plat_gain(T)
    return T.copper / 1000
end

local function per_hour(n, ms)
    if ms < 60000 then return nil end -- under a minute the rate means little
    return n / (ms / 3600000)
end

local function clock(ms)
    local s = math.floor(ms / 1000)
    return string.format("%d:%02d:%02d", s // 3600, (s // 60) % 60, s % 60)
end
M.clock = clock

-- Rebuilds the strings the window shows (cheap, but not every frame).
function M.build(T, now)
    T.built_at = now
    local plat = M.plat_gain(T)
    local pph = per_hour(plat, T.running_ms)
    local kph = per_hour(T.kills, T.running_ms)
    T.text.session = clock(T.running_ms)
    T.text.pp = string.format("%.1f pp", plat)
    T.text.pph = pph and string.format("%.0f pp/hr", pph) or "-- pp/hr (after a minute)"
    T.text.kills = string.format("%d kills", T.kills)
    T.text.kph = kph and string.format("%.0f kills/hr", kph) or "-- kills/hr"
    T.text.pulls = string.format("%d pulls", T.pulls)
    local total = 0
    for _, p in ipairs(C.PHASES) do total = total + T.phase_ms[p] end
    for _, p in ipairs(C.PHASES) do
        T.split[p] = total > 0 and T.phase_ms[p] / total or 0
        T.text["split_" .. p] = string.format("%s %d%%", C.PHASE_LABEL[p], math.floor(T.split[p] * 100 + 0.5))
    end
end

-- Called once a tick. `w`: the world snapshot (nil when not in the game); `state`: the loop's state;
-- `running`: whether it is farming.
function M.tick(T, now, state, running, w)
    local dt = T.last_tick and math.max(0, math.min(now - T.last_tick, 1000)) or 0
    T.last_tick = now
    if running then
        T.running_ms = T.running_ms + dt
        local phase = C.PHASE_OF[state]
        if phase then T.phase_ms[phase] = T.phase_ms[phase] + dt end
    end
    if w and w.in_game then
        -- Coin: only what changes while the loop runs counts (not a purchase made while paused).
        if w.me.coin then
            if running and T.coin_last then T.copper = T.copper + (w.me.coin - T.coin_last) end
            T.coin_last = w.me.coin
        end
        -- Kills: a mob on me while farming is tracked; a tracked mob that left the list is counted
        -- if it died.
        local on = {}
        for _, h in ipairs(w.haters) do
            on[h.id] = true
            if running then T.tracked[h.id] = true end
        end
        for id in pairs(T.tracked) do
            if not on[id] then
                if not w.alive(id) then T.kills = T.kills + 1 end
                T.tracked[id] = nil
            end
        end
    end
    if now - T.built_at >= REFRESH_MS then M.build(T, now) end
end

return M
