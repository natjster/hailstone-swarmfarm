-- lib/world.lua against a fake game (tests/fakes.lua): the cast bar, a bard song still playing after
-- it, and gem readiness while one plays.

local world = require("lib.world")
local fakes = require("fakes")

local M = {}

local DDD = "Denon's Desperate Dirge"

local function game()
    local v = {
        ["EverQuest.GameState"] = "INGAME", ["Me"] = "Someone", ["Me.ID"] = 1, ["Me.PctHPs"] = 100,
        ["Me.MaxMana"] = 0, ["Me.PctEndurance"] = 100, ["Me.Cash"] = 0, ["Me.CashBank"] = 0,
        ["Zone.ShortName"] = "umbral",
    }
    fakes.mq.TLO = fakes.tlo(v)
    return v
end

local function read_at(ms)
    fakes.mq.now = ms
    return world.read()
end

function M.cast_bar_then_song_playing(T)
    local v = game()
    T.no(read_at(0).me.casting)
    v["Me.Casting"], v["Me.CastTimeLeft"] = DDD, 2500
    local w = read_at(100)
    T.yes(w.me.casting, "the bar runs")
    T.eq(w.me.singing, nil)
    v["Me.CastTimeLeft"] = 0
    w = read_at(2700)
    T.yes(w.me.casting, "just after the bar: still the cast")
    w = read_at(2700 + world.SONG_GRACE_MS)
    T.no(w.me.casting, "a song still playing is not a cast")
    T.eq(w.me.singing, DDD)
    v["Me.CastTimeLeft"] = 3000 -- sung again
    w = read_at(5000)
    T.yes(w.me.casting)
    T.eq(w.me.singing, nil)
    v["Me.Casting"], v["Me.CastTimeLeft"] = nil, 0 -- stopped
    w = read_at(6000)
    T.no(w.me.casting)
    T.eq(w.me.singing, nil)
end

function M.gems_go_by_their_timer_while_a_song_plays(T)
    local v = game()
    read_at(0)
    v["Me.Casting"], v["Me.CastTimeLeft"] = DDD, 0
    v["Me.Gem(" .. DDD .. ")"] = 3
    v["Me.SpellReady(3)"] = false -- what the game says while any song plays
    v["Me.GemTimer(3)"] = 0
    read_at(100)
    local w = read_at(100 + world.SONG_GRACE_MS)
    T.eq(w.me.singing, DDD)
    T.yes(w.ready({ kind = "song", name = DDD, gem = 0 }), "ready to sing again")
    v["Me.GemTimer(3)"] = 4000
    local ok, why = read_at(200 + world.SONG_GRACE_MS).ready({ kind = "song", name = DDD, gem = 0 })
    T.no(ok)
    T.eq(why, "ready in 4s")
end

function M.without_a_song_spell_ready_decides(T)
    local v = game()
    v["Me.Gem(Fireball)"] = 2
    v["Me.SpellReady(2)"] = false
    local ok = read_at(0).ready({ kind = "spell", name = "Fireball", gem = 0 })
    T.no(ok)
    v["Me.SpellReady(2)"] = true
    T.yes(read_at(100).ready({ kind = "spell", name = "Fireball", gem = 0 }))
end

return M
