local telemetry = require("telemetry")
local C = require("constants")
local fakes = require("fakes")

local S = C.STATES
local M = {}

function M.coin_counts_only_while_running(T)
    local t, w = telemetry.new(), fakes.world()
    w.me.coin = 1000
    telemetry.tick(t, 0, S.IDLE, false, w)
    w.me.coin = 5000 -- a sale while stopped
    telemetry.tick(t, 100, S.IDLE, false, w)
    w.me.coin = 8000 -- loot while farming
    telemetry.tick(t, 200, S.BURN, true, w)
    T.eq(t.copper, 3000)
    T.eq(telemetry.plat_gain(t), 3)
end

function M.kills_are_tracked_haters_that_died(T)
    local t, w = telemetry.new(), fakes.world()
    fakes.on_me(w, { { 1 }, { 2 } })
    telemetry.tick(t, 0, S.BURN, true, w)
    w.haters = {}
    w.mobs[1].alive = false   -- died
    -- 2 left the list alive (walked off): not a kill
    telemetry.tick(t, 100, S.BURN, true, w)
    T.eq(t.kills, 1)
end

function M.time_and_rates(T)
    local t, w = telemetry.new(), fakes.world()
    telemetry.tick(t, 0, S.PULL, true, w)
    for i = 1, 1200 do telemetry.tick(t, i * 100, S.PULL, true, w) end
    T.eq(t.running_ms, 120000)
    T.eq(t.phase_ms.pull, 120000)
    t.copper = 10000
    telemetry.build(t, 999999)
    T.eq(t.text.pph, "300 pp/hr")
    T.eq(t.text.session, "0:02:00")
    T.eq(t.text.split_pull, "Pull 100%")
end

function M.a_pause_does_not_count(T)
    local t, w = telemetry.new(), fakes.world()
    telemetry.tick(t, 0, S.PULL, true, w)
    telemetry.tick(t, 100, S.PULL, true, w)
    telemetry.tick(t, 50000, S.IDLE, false, w)
    T.eq(t.running_ms, 100)
end

function M.reset(T)
    local t = telemetry.new()
    t.kills = 5
    telemetry.reset(t)
    T.eq(t.kills, 0)
end

return M
