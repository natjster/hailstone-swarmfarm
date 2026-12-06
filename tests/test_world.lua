-- lib/world.lua against a fake game (tests/fakes.lua): the cast bar, a bard song still playing after
-- it, and gem readiness while one plays.

local world = require("lib.world")
local config = require("config")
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

-- ------------------------------------------------------------------ the zone scan

local function zone(v)
    v["Me.X"], v["Me.Y"], v["Me.Z"] = 0, 0, 0
    fakes.hs.player = function() return { spawn_id = 1, xtarget_slots = 20 } end
    fakes.hs.spawns = function()
        return {
            { id = 1, name = "Someone", npc = false, x = 0, y = 0, z = 0 },                  -- me
            { id = 2, name = "a_skeleton03", npc = true, level = 40, x = 10, y = 30, z = 0, owner = 0, hp_percent = 100 },
            { id = 3, name = "#Lord_Bob", npc = true, level = 60, x = 0, y = 50, z = 0, owner = 0, hp_percent = 100 },
            { id = 4, name = "a_skeleton04", npc = true, corpse = true, x = 1, y = 1, z = 0 }, -- a corpse
            { id = 5, name = "Pal", npc = false, x = 100, y = 0, z = 0 },                     -- in my group
            { id = 6, name = "Stranger", npc = false, x = 0, y = 400, z = 0 },                -- another player
            { id = 7, name = "Hiredhand", npc = true, mercenary = true, x = 5, y = 5, z = 0 },
            { id = 8, name = "a_wisp", npc = true, body_type = 11, x = 5, y = 5, z = 0, hp_percent = 100 },
            { id = 9, name = "Bob`s_warder", npc = true, owner = 6, x = 9, y = 9, z = 0, hp_percent = 100 },
        }
    end
    v["Group.Member(1)"] = "Pal"
    v["Group.Member(1).Name"] = "Pal"
end

function M.clean_names(T)
    T.eq(world.clean_name("a_skeleton03"), "a skeleton")
    T.eq(world.clean_name("#Lord_Bob"), "Lord Bob")
    T.eq(world.clean_name(nil), "")
end

function M.scan_lists_live_npcs_and_other_players(T)
    local v = game()
    zone(v)
    local s = read_at(0).scan()
    T.eq(#s.npcs, 3, "the skeleton, Lord Bob and a pet: no corpse, mercenary or untargetable")
    local sk = s.npcs[1]
    T.eq(sk.name, "a skeleton")
    -- The game's x and y are the other way round from Me.X and Me.Y.
    T.eq(sk.x, 30)
    T.eq(sk.y, 10)
    T.yes(s.npcs[3].owned, "someone's pet")
    T.eq(#s.players, 1, "not me, not my group")
    T.eq(s.players[1].id, 6)
end

function M.candidates_do_not_count_me_as_a_player_near(T)
    local v = game()
    zone(v)
    local q = "NearestSpawn(1,npc targetable radius 250 zradius 60)"
    v[q], v[q .. ".ID"], v[q .. ".X"], v[q .. ".Y"], v[q .. ".Z"] = "a skeleton", 2, 30, 10, 0
    v[q .. ".CleanName"], v[q .. ".Level"], v[q .. ".Distance3D"], v[q .. ".Type"] = "a skeleton", 40, 31.6, "NPC"
    local pp = config.repair({}).pull
    local c = read_at(0).candidates(pp, nil)
    T.eq(#c, 1, "a mob next to me (solo) is not near another player")
    T.eq(c[1].id, 2)
    -- Another player next to it: skipped.
    fakes.hs.spawns = function()
        return { { id = 6, name = "Stranger", npc = false, x = 10, y = 40, z = 0 } }
    end
    T.eq(#read_at(100).candidates(pp, nil), 0)
end

function M.grab_item_reads_its_click(T)
    game()
    fakes.hs.item = function(slot, sub)
        if slot == 13 and sub == nil then
            return { name = "Staff of Temperate Flux", click_spell = 4321, click_ready_in = 0, charges = 0,
                click_max_charges = -1, click_recast = 12 }
        end
        return nil
    end
    fakes.hs.spell = function(id)
        if id == 4321 then return { name = "Temperate Flux", target_type = 4, range = 0, ae_range = 45 } end
        return nil
    end
    local it = read_at(0).grab_item("Staff of Temperate Flux")
    T.eq(it.slot, 13)
    T.eq(it.recast, 12)
    T.eq(it.spell_info.target_type, 4)
    T.eq(it.spell_info.ae_range, 45)
    T.eq(read_at(100).grab_item("Nothing Like It"), nil)
end

-- What the editor's "Add from what I have" lists: gems (a bard skill makes a song), owned AAs with a
-- button, disciplines and clickies; each kind in order, nothing twice.
function M.ability_choices_reads_what_i_can_use(T)
    local v = game()
    v["Me.NumGems"] = 3
    v["Me.Gem(1)"], v["Me.Gem(1).Name"], v["Me.Gem(1).Skill"] = 1, "Lightning Bolt", 24     -- Evocation
    v["Me.Gem(2)"], v["Me.Gem(2).Name"], v["Me.Gem(2).Skill"] = 2, DDD, 54                   -- Wind Instruments
    v["Me.CombatAbility(1)"], v["Me.CombatAbility(1).Name"] = 7, "Whirlwind Discipline"
    v["Me.CombatAbility(4)"], v["Me.CombatAbility(4).Name"] = 8, "Deftdance Discipline"
    fakes.hs.alt_abilities = function()
        return {
            { name = "Puretone", rank = 1, activated = true },
            { name = "Innate Run Speed", rank = 3, activated = false },   -- passive: no button
            { name = "Divine Aura", rank = 0, activated = true },         -- not trained
            { name = "Doppelganger", rank = 2, activated = true },
        }
    end
    local got = world.ability_choices({ "Shadowsong Cloak", "Lightning Bolt" })
    local text = {}
    for _, c in ipairs(got) do text[#text + 1] = c.kind .. ":" .. c.name end
    T.eq(table.concat(text, ", "), "spell:Lightning Bolt, song:" .. DDD .. ", aa:Doppelganger, aa:Puretone, "
        .. "disc:Deftdance Discipline, disc:Whirlwind Discipline, item:Shadowsong Cloak, item:Lightning Bolt")
end

function M.ability_choices_out_of_the_game(T)
    game()
    fakes.hs.alt_abilities = nil -- an older client: no AA list
    local got = world.ability_choices({})
    T.eq(#got, 0)
end

return M
