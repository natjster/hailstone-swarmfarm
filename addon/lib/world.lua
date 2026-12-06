-- SwarmFarm: the world as one tick sees it, read from the client (mq.TLO and the hailstone module) into
-- plain tables for the pure parts (state_machine.lua, combat_engine.lua, telemetry.lua). Lookups that are
-- not always needed (a spawn by id, readiness, an item, the next mobs to pull) are functions, read when
-- asked and kept for the tick.
--
-- Read only: nothing here sends a command or writes anything. Only the game is read: no file, no folder,
-- no other program.

local mq = require("mq")
local hs = require("hailstone")
local C = require("constants")

local M = {}

local function num(v, default)
    return tonumber(v) or default
end

-- Someone's pet, a swarm pet among them: Type "Pet", the surname "<owner>'s Pet", or a name such as
-- "<owner>`s Animated Corpse" when a player of that name is in the zone.
local function owned(sp)
    local TLO = mq.TLO
    if sp.Type() == "Pet" then return true end
    local surname = (sp.Surname() or ""):lower()
    if surname:find("['`]s pet$") then return true end
    local owner = (sp.CleanName() or sp.Name() or ""):match("^(%a+)[`']s[ _]")
    return owner ~= nil and TLO.Spawn("pc =" .. owner)() ~= nil
end
M.owned = owned

local function dead(sp)
    return sp.Dead() == true or sp.Type() == "Corpse"
end

-- A live mob, or false: it is gone, dead, or a player.
function M.alive(id)
    local TLO = mq.TLO
    if not id or id == 0 then return false end
    local sp = TLO.Spawn("id " .. id)
    if not sp() then return false end
    local kind = sp.Type()
    return not dead(sp) and kind ~= "PC"
end

-- The mobs on me: the extended target list's auto-hater slots (type 1) holding a live spawn,
-- nearest first, and how many slots the list has (the game allows 20 at most).
local function read_haters()
    local TLO = mq.TLO
    local out = {}
    local p = hs.player()
    local slots = num(p and p.xtarget_slots, 0)
    for i = 1, slots do
        local x = hs.xtarget(i)
        local id = x and x.type == 1 and num(x.spawn_id, 0) or 0
        if id ~= 0 then
            local sp = TLO.Spawn("id " .. id)
            if sp() and not dead(sp) and sp.Type() ~= "PC" then
                out[#out + 1] = {
                    id = id,
                    name = sp.CleanName() or "?",
                    x = num(sp.X(), 0), y = num(sp.Y(), 0), z = num(sp.Z(), 0),
                    dist = num(sp.Distance3D(), 9999),
                }
            end
        end
    end
    table.sort(out, function(a, b) return a.dist < b.dist end)
    return out, slots
end

-- ------------------------------------------------------------------ clickies
-- /useitem's slots: 0..22 worn, 23..32 the general slots (a bag's items by their place in it, from 0).
local GENERAL_FIRST, GENERAL_LAST = 23, 32

local function carried(fn)
    for slot = 0, GENERAL_LAST do
        local it = hs.item(slot)
        if it then
            if fn(it, slot, nil) then return end
            if slot >= GENERAL_FIRST and num(it.bag_slots, 0) > 0 then
                for sub = 0, it.bag_slots - 1 do
                    local b = hs.item(slot, sub)
                    if b and fn(b, slot, sub) then return end
                end
            end
        end
    end
end

-- Where each clicky was found last (by lower-case name), and when one was last looked for and missed:
-- a search reads every slot, so a missing item is looked for at most every 2 seconds.
local item_at, item_missed = {}, {}

local function click_info(it, slot, sub)
    return { name = it.name, slot = slot, sub = sub, ready_in = num(it.click_ready_in, 0),
        charges = num(it.charges, 0), max_charges = num(it.click_max_charges, -1),
        spell = num(it.click_spell, 0), recast = num(it.click_recast, 0) }
end

local function find_item(name, now)
    local key = name:lower()
    local at = item_at[key]
    if at then
        local it = hs.item(at[1], at[2])
        if it and (it.name or ""):lower() == key and num(it.click_spell, 0) > 0 then
            return click_info(it, at[1], at[2])
        end
        item_at[key] = nil
    end
    if item_missed[key] and now - item_missed[key] < 2000 then return nil end
    local found
    carried(function(it, slot, sub)
        if num(it.click_spell, 0) > 0 and (it.name or ""):lower() == key then
            found = click_info(it, slot, sub)
            return true
        end
    end)
    if found then
        item_at[key], item_missed[key] = { found.slot, found.sub }, nil
    else
        item_missed[key] = now
    end
    return found
end

-- The names of the clickies I carry, for the editor's pickers and the grab clicky.
function M.clicky_names()
    local seen, out = {}, {}
    carried(function(it)
        local n = it.name or ""
        if num(it.click_spell, 0) > 0 and n ~= "" and not seen[n] then
            seen[n] = true
            out[#out + 1] = n
        end
    end)
    table.sort(out)
    return out
end

-- A click's spell, as the grab clicky needs it (grab.lua reads it): {name, target_type, range, ae_range}.
local spells = {}
local function spell_of(id)
    if not id or id <= 0 then return nil end
    if spells[id] == nil then
        local s = hs.spell(id)
        spells[id] = s and { name = s.name or "?", target_type = num(s.target_type, 0), range = num(s.range, 0),
            ae_range = num(s.ae_range, 0) } or false
    end
    return spells[id] or nil
end

-- A spawn's name as the game keeps it ("a_skeleton03", "#Lord_Bob") as players see it ("a skeleton", "Lord Bob").
function M.clean_name(raw)
    local n = (raw or ""):gsub("^#", ""):gsub("_", " "):gsub("%d+$", "")
    return n
end

-- My group's names (lower case): they are not "another player near".
local function group_names()
    local TLO = mq.TLO
    local out = {}
    for i = 1, 5 do
        local m = TLO.Group.Member(i)
        local n = m and m() and m.Name() or nil
        if type(n) == "string" and n ~= "" then out[n:lower()] = true end
    end
    return out
end

-- ------------------------------------------------------------------ what I can use, for the editor

-- The skills bard songs are cast with (Singing and the four instruments): a gem with one is a song.
M.SONG_SKILLS = { [12] = true, [41] = true, [49] = true, [54] = true, [70] = true }
local MAX_DISCS = 300 -- Me.CombatAbility(n) reaches this far

-- What I could add to the abilities list or the buffs, as {kind, name}: my memorized spells and songs
-- (in gem order), the AAs I own that can be activated, my disciplines, and the clickies I carry
-- (`clickies`, from clicky_names, when already read). Each kind in that order, then by name.
function M.ability_choices(clickies)
    local TLO = mq.TLO
    local out, seen = {}, {}
    local function add(kind, name)
        if type(name) ~= "string" or name == "" then return end
        local key = kind .. "|" .. name:lower()
        if seen[key] then return end
        seen[key] = true
        out[#out + 1] = { kind = kind, name = name }
    end
    local function by_name(list)
        table.sort(list, function(a, b) return a:lower() < b:lower() end)
        return list
    end

    for g = 1, math.min(num(TLO.Me.NumGems(), 8), 14) do
        local s = TLO.Me.Gem(g)
        if s and s() then add(M.SONG_SKILLS[num(s.Skill(), -1)] and "song" or "spell", s.Name()) end
    end

    local aas = {}
    local ok, list = pcall(hs.alt_abilities)
    if ok and type(list) == "table" then
        for _, a in ipairs(list) do
            -- rank: the rank I have (0: none); activated: it has a button to press.
            if type(a) == "table" and a.activated == true and num(a.rank, 0) > 0 and type(a.name) == "string" then
                aas[#aas + 1] = a.name
            end
        end
    end
    for _, n in ipairs(by_name(aas)) do add("aa", n) end

    local discs = {}
    for i = 1, MAX_DISCS do
        local s = TLO.Me.CombatAbility(i)
        local name = s and s() and s.Name() or nil
        if type(name) == "string" and name ~= "" then discs[#discs + 1] = name end
    end
    for _, n in ipairs(by_name(discs)) do add("disc", n) end

    for _, n in ipairs(clickies or M.clicky_names()) do add("item", n) end
    return out
end

-- ------------------------------------------------------------------ casting and singing
-- A bard song that keeps playing after its cast bar stays the client's current cast until /stopsong
-- (or another song): Me.Casting keeps naming it and every gem reads not ready. So "casting" here means
-- the cast bar is running; once the bar has been over for SONG_GRACE_MS and the same spell is still the
-- cast, it is a song still playing ("singing"): it already went off, and a new cast needs /stopsong
-- first (a lone /cast while a song plays only stops the song).

M.SONG_GRACE_MS = 1500
local bar = { name = nil, ended_at = nil }

-- casting, singing: whether a cast bar runs; the song still playing after its bar, or nil.
function M.cast_state(name, left_ms, now)
    if not name then
        bar.name, bar.ended_at = nil, nil
        return false, nil
    end
    if name ~= bar.name or left_ms > 0 then bar.name, bar.ended_at = name, nil end
    if left_ms <= 0 then bar.ended_at = bar.ended_at or now end
    if bar.ended_at and now - bar.ended_at >= M.SONG_GRACE_MS then return false, name end
    return true, nil
end

-- ------------------------------------------------------------------ the snapshot

function M.read()
    local TLO = mq.TLO
    local now = mq.gettime()
    local w = { now = now }
    w.in_game = TLO.EverQuest.GameState() == "INGAME" and TLO.Me() ~= nil
    if not w.in_game then
        w.me = { hp = 100, mana = 100, endurance = 100, x = 0, y = 0, z = 0 }
        w.haters, w.xt_slots = {}, 0
        w.zone = ""
        M.cast_state(nil)
        function w.alive() return false end
        return w
    end
    local me = TLO.Me
    w.zone = TLO.Zone.ShortName() or ""
    w.haters, w.xt_slots = read_haters()
    local max_mana = num(me.MaxMana(), 0)
    w.me = {
        id = num(me.ID(), 0),
        x = num(me.X(), 0), y = num(me.Y(), 0), z = num(me.Z(), 0),
        hp = num(me.PctHPs(), 100),
        mana = max_mana > 0 and num(me.PctMana(), 100) or 100, -- no mana: never a reason to rest
        endurance = num(me.PctEndurance(), 100),
        dead = me.Dead() == true,
        sitting = me.Sitting() == true,
        moving = me.Moving() == true,
        free_slots = num(me.FreeInventory(), 99),
        coin = num(me.Cash(), 0) + num(me.CashBank(), 0),
    }
    local cast_name = me.Casting()
    w.me.casting, w.me.singing = M.cast_state(type(cast_name) == "string" and cast_name or nil,
        num(me.CastTimeLeft(), 0), now)
    w.target_id = num(TLO.Target.ID(), 0)
    local pet = me.Pet
    w.pet_id = pet and pet() and num(pet.ID(), 0) or 0
    w.nav_active = TLO.Navigation.Active() == true

    w.alive = M.alive

    -- The mob being pulled, as the pull sees it: {dist, alive}, or nil when it is gone.
    local mobs = {}
    function w.mob(id)
        if mobs[id] == nil then
            local sp = TLO.Spawn("id " .. id)
            if sp() then
                mobs[id] = { dist = num(sp.Distance3D(), 9999), alive = not dead(sp) and sp.Type() ~= "PC" }
            else
                mobs[id] = false
            end
        end
        return mobs[id] or nil
    end

    -- Every spawn in the zone, read in one go (hailstone.spawns) when asked, at most once a tick (the loop
    -- asks at most every C.SCAN_MS): me = {x, y, z}; npcs = live NPCs {id, name, level, x, y, z, owned};
    -- players = other players {id, x, y, z}: not me, not my group, not mercenaries. Coordinates as Me.X,
    -- Me.Y and Me.Z give them (hailstone's are the other way round: x and y swapped).
    local scanned
    function w.scan()
        if scanned then return scanned end
        local p = hs.player()
        local my_id = num(p and p.spawn_id, w.me.id)
        local group = group_names()
        local out = { me = { x = w.me.x, y = w.me.y, z = w.me.z }, npcs = {}, players = {} }
        for _, s in ipairs(hs.spawns() or {}) do
            if s.id ~= my_id and not s.corpse and not s.mercenary then
                local x, y, z = num(s.y, 0), num(s.x, 0), num(s.z, 0)
                if s.npc then
                    -- Body type 11 is EQEmu's "no target" (portal and trigger NPCs).
                    if num(s.body_type, 0) ~= 11 and num(s.hp_percent, 1) > 0 then
                        out.npcs[#out.npcs + 1] = { id = s.id, name = M.clean_name(s.name), level = num(s.level, 0),
                            x = x, y = y, z = z, owned = num(s.owner, 0) ~= 0 }
                    end
                elseif not group[(s.name or ""):lower()] then
                    out.players[#out.players + 1] = { id = s.id, x = x, y = y, z = z }
                end
            end
        end
        scanned = out
        return out
    end

    -- Whether I can see a spawn (nothing in between): a spell that needs a target fails without it
    -- ("You cannot see your target"). True when the game cannot tell.
    local seen = {}
    function w.seen(id)
        if seen[id] == nil then seen[id] = TLO.Spawn("id " .. id).LineOfSight() ~= false end
        return seen[id]
    end

    -- Whether a spawn is named (the game's rule, as Spawn.Named has it).
    local named = {}
    function w.named(id)
        if named[id] == nil then named[id] = TLO.Spawn("id " .. id).Named() == true end
        return named[id]
    end

    -- The nearest live NPCs that may be pulled, nearest (to me) first: within the radius of `around`
    -- (the start point) or of me, within the height band, targetable, and with no other player near
    -- when that is switched on. nav_pull.lua applies the rest of the rules.
    --
    -- "No other player near" is checked here, not with the search's nopcnear: out of a group, that
    -- counts me as a player near every mob around me.
    function w.candidates(pp, around)
        local parts = { "npc targetable" }
        if around then
            parts[#parts + 1] = string.format("loc %.1f %.1f %.1f", around.x, around.y, around.z ~= 0 and around.z or 0.1)
        end
        parts[#parts + 1] = string.format("radius %d zradius %d", pp.radius, pp.zradius)
        local search = table.concat(parts, " ")
        local players = pp.skip_near_players and w.scan().players or {}
        local r2 = pp.player_radius * pp.player_radius
        local out = {}
        local i = 0
        while #out < C.MAX_CANDIDATES and i < C.MAX_CANDIDATES * 3 do
            i = i + 1
            local sp = TLO.NearestSpawn(i .. "," .. search)
            if not sp or not sp() then break end
            local c = {
                id = num(sp.ID(), 0),
                x = num(sp.X(), 0), y = num(sp.Y(), 0), z = num(sp.Z(), 0),
            }
            local near = false
            for _, pl in ipairs(players) do
                local dx, dy, dz = pl.x - c.x, pl.y - c.y, pl.z - c.z
                if dx * dx + dy * dy + dz * dz < r2 then near = true break end
            end
            if not near and not dead(sp) and num(sp.BodyType(), 0) ~= 11 then
                c.name = sp.CleanName() or "?"
                c.level = num(sp.Level(), 0)
                c.named = sp.Named() == true
                c.owned = owned(sp)
                c.dist = num(sp.Distance3D(), 9999)
                out[#out + 1] = c
            end
        end
        return out
    end

    local gems = {}
    function w.gem_of(name)
        if not name or name == "" then return nil end
        if gems[name] == nil then gems[name] = num(me.Gem(name)(), false) end
        return gems[name] or nil
    end

    local items = {}
    function w.item(name)
        if not name or name == "" then return nil end
        if items[name] == nil then items[name] = find_item(name, now) or false end
        return items[name] or nil
    end

    -- The grab clicky: the item (w.item) with its click's spell, or nil when it is not carried.
    function w.grab_item(name)
        local it = w.item(name)
        if not it then return nil end
        it.spell_info = spell_of(it.spell)
        return it
    end

    -- Whether `e` (a rotation entry or buff) is ready, and why not.
    function w.ready(e)
        local kind = e.kind
        if kind == "spell" or kind == "song" then
            local gem = (e.gem or 0) > 0 and e.gem or w.gem_of(e.name)
            if not gem then return false, "not memorized" end
            if w.me.singing then
                -- Every gem reads not ready while a song plays on: the gem's own timer tells.
                local left = num(me.GemTimer(gem)(), 0)
                if left > 0 then return false, string.format("ready in %ds", math.ceil(left / 1000)) end
                return true
            end
            if me.SpellReady(gem)() ~= true then return false, "not ready" end
            return true
        elseif kind == "aa" then
            if me.AltAbilityReady(e.name)() ~= true then return false, "not ready" end
            return true
        elseif kind == "disc" then
            if me.CombatAbilityReady(e.name)() ~= true then return false, "not ready" end
            return true
        elseif kind == "item" then
            local it = w.item(e.name)
            if not it then return false, "not carried" end
            if it.ready_in > 0 then return false, "ready in " .. it.ready_in .. "s" end
            if it.max_charges > 0 and it.charges == 0 then return false, "no charges" end
            return true
        elseif kind == "melody" then
            return true
        end
        return false, "unknown kind"
    end

    function w.has_buff(name)
        if not name or name == "" then return true end
        return me.Buff(name)() ~= nil or me.Song(name)() ~= nil
    end

    return w
end

return M
