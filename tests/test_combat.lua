local combat = require("combat_engine")
local config = require("config")
local fakes = require("fakes")

local M = {}

local function entry(o)
    local e = config.entry_defaults()
    for k, v in pairs(o) do e[k] = v end
    return e
end

function M.blocker_reasons(T)
    local E, w = combat.new(), fakes.world()
    fakes.on_me(w, { { 1 }, { 2 } })
    T.eq(combat.blocker(E, entry({ enabled = false, name = "x" }), "burn", w, 0, 0), "switched off")
    T.eq(combat.blocker(E, entry({ name = "x", phase = "recover" }), "burn", w, 0, 0), "not this phase")
    T.eq(combat.blocker(E, entry({ name = "x", min_mobs = 3 }), "burn", w, 0, 0), "needs 3 mobs")
    T.eq(combat.blocker(E, entry({ name = "x", max_hp = 50 }), "burn", w, 0, 0), "health above 50%")
    w.me.mana = 10
    T.eq(combat.blocker(E, entry({ name = "x", min_mana = 20 }), "burn", w, 0, 0), "mana below 20%")
    w.not_ready.y = true
    T.eq(combat.blocker(E, entry({ name = "y", kind = "aa" }), "burn", w, 0, 0), "not ready")
    w.me.casting = true
    T.eq(combat.blocker(E, entry({ name = "x", kind = "spell" }), "burn", w, 0, 0), "casting")
    T.eq(combat.blocker(E, entry({ name = "x", kind = "aa" }), "burn", w, 0, 0), nil)
end

function M.pick_in_order_and_fire(T)
    local E, w = combat.new(), fakes.world()
    fakes.on_me(w, { { 7 } })
    w.gems["Denon's Desperate Dirge"] = 3
    local list = {
        entry({ kind = "aa", name = "Doppelganger", min_mobs = 4 }),
        entry({ kind = "song", name = "Denon's Desperate Dirge", needs_target = true }),
    }
    local e, i = combat.pick(E, list, "burn", w, 0.3, 0)
    T.eq(i, 2)
    local a, sent = fakes.act()
    combat.fire(E, e, w, a, 0, 7)
    T.eq(sent[1], "/target id 7")
    T.eq(sent[2], "/cast 3")
    T.eq(E.last, "Denon's Desperate Dirge")
    -- The action gap holds the next one back.
    T.eq(combat.pick(E, list, "burn", w, 0.3, 100), nil)
    T.yes(combat.pick(E, list, "burn", w, 0.3, 400))
end

function M.recast_holds_an_entry(T)
    local E, w = combat.new(), fakes.world()
    fakes.on_me(w, { { 7 } })
    local e = entry({ kind = "aa", name = "Puretone", recast_s = 10 })
    local a = fakes.act()
    combat.fire(E, e, w, a, 0)
    T.eq(combat.blocker(E, e, "burn", w, 0, 5000), "own recast")
    T.eq(combat.blocker(E, e, "burn", w, 0, 10001), nil)
end

function M.items_use_their_slot(T)
    local E, w = combat.new(), fakes.world()
    w.items["Shadowsong Cloak"] = { slot = 6 }
    local a, sent = fakes.act()
    combat.fire(E, entry({ kind = "item", name = "Shadowsong Cloak" }), w, a, 0)
    T.eq(sent[1], "/useitem 6")
end

function M.melody_starts_once_and_stops(T)
    local E, w = combat.new(), fakes.world()
    fakes.on_me(w, { { 1 } })
    local e = entry({ kind = "melody", gems = "1 2 3" })
    local a, sent = fakes.act()
    combat.fire(E, e, w, a, 0)
    T.eq(E.melody, "1 2 3")
    T.eq(combat.blocker(E, e, "burn", w, 0, 10000), "already singing")
    combat.stop_melody(E, a)
    T.eq(sent[2], "/stopsong")
    T.eq(E.melody, nil)
end

function M.buffs(T)
    local E, w = combat.new(), fakes.world()
    local b = config.buff({ kind = "song", name = "Selo's Accelerating Chorus", buff = "Selo's Accelerating Chorus" })
    w.gems["Selo's Accelerating Chorus"] = 5
    local got = combat.next_buff(E, { b }, w, 0.3, 0)
    T.yes(got)
    local a, sent = fakes.act()
    combat.fire_buff(E, got, w, a, 0)
    T.eq(sent[1], "/cast 5")
    -- Tried a moment ago: left for the game to land.
    T.eq(combat.next_buff(E, { b }, w, 0.3, 1000), nil)
    w.buffs["Selo's Accelerating Chorus"] = true
    T.eq(combat.next_buff(E, { b }, w, 0.3, 10000), nil)
end

return M
