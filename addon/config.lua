-- SwarmFarm: the profile schema, its repair, profile names, and safe export / import.
--
-- A profile is plain data. Whatever is loaded (from SwarmFarm's own file, or pasted by the player)
-- goes through repair(): a missing or wrong-typed value takes its default, numbers are clamped,
-- unknown choices and broken rows are dropped. So nothing a file or a paste holds can reach the loop
-- in a shape it does not expect.
--
-- Export writes a profile as "swarmfarm-profile:1:" + JSON, with names and paths scrubbed (lib/redact).
-- Import reads that text with lib/json, which never runs any of it, then repairs it.
-- Pure: no Hailstone globals (disk access is lib/storage.lua's).

local C = require("constants")
local json = require("lib.json")
local redact = require("lib.redact")

local M = {}

M.SCHEMA = 1
M.EXPORT_PREFIX = "swarmfarm-profile:1:"
M.NAME_PATTERN = "^[%w_%-]+$"

-- ------------------------------------------------------------------ defaults

function M.entry_defaults()
    return {
        enabled = true,
        kind = "spell",       -- spell | song | aa | disc | item | melody
        name = "",            -- the spell, song, AA, discipline or item ("" for a melody)
        gem = 0,              -- spells and songs: the gem to cast from (0: whichever gem holds it)
        gems = "",            -- melody: the gems to sing, "1 2 3"
        phase = "burn",       -- pre_burn | burn | emergency | recover
        min_mobs = 1,         -- at least this many mobs on me
        max_hp = 100,         -- only when my health is at or below this (100: any)
        min_mana = 0,         -- only when my mana is at or above this
        min_end = 0,          -- only when my endurance is at or above this
        recast_s = 0,         -- seconds before this entry fires again (0: whenever it is ready)
        needs_target = false, -- target the nearest mob on me first (single-target and targeted AE spells)
    }
end

function M.buff_defaults()
    return {
        enabled = true,
        kind = "song",        -- spell | song | aa | disc | item
        name = "",
        gem = 0,
        buff = "",            -- the buff or song it gives, when its name differs ("" = the same name)
        target_self = false,  -- target myself first (single-target buffs)
    }
end

function M.defaults()
    return {
        schema = M.SCHEMA,
        name = "Default",
        notes = "",
        pull = {
            target_count = 6,          -- pull until this many mobs are on me
            hard_cap = 12,             -- more than this on me: burn at once, wherever I am (choices.cap_for)
            leash = "camp",            -- camp: look around where I pressed Start; roam: around me
            radius = 250,              -- how far it looks for mobs
            zradius = 60,              -- and how far up or down
            approach = 15,             -- walk this close to a mob to wake it
            aggro_wait_s = 3,          -- then wait this long for it to come
            give_up_s = 40,            -- a mob not pulled by then is skipped for five minutes
            early_burn_hp = 60,        -- stop pulling and burn when my health falls below this
            skip_named = true,         -- never pull named mobs
            skip_near_players = true,  -- never pull a mob another player is near (no stealing, no training)
            player_radius = 100,
            min_level = 0,             -- 0: any
            max_level = 0,
            ignore = {},               -- NPC names, or parts of names, never pulled
            grab_item = "",            -- optional: a clicky that grabs every mob in its range ("" = pull one by one)
            tag_kind = "",             -- optional: used on a mob that does not come by itself ("" = none)
            tag_name = "",
            tag_gem = 0,
            melody = "",               -- optional gems sung while pulling, "1 2 3"
            pet = "hold",              -- hold | ignore
        },
        gather = {
            at = "camp",               -- camp | here
            settle_s = 8,              -- wait at most this long for the pack to bunch up
            stack_radius = 30,         -- "bunched up": within this of me
            stacked_pct = 80,          -- burn once this share of the pack is bunched up
        },
        burn = {
            mode = "rotation",         -- rotation | passive
            melee = false,             -- also auto attack the nearest mob
            action_gap = 0.3,          -- seconds between two actions
        },
        rotation = {},                 -- the Kill Rotation Queue: entries, tried in order
        buffs = {},                    -- kept up before each pull
        bandolier = { pull = "", burn = "", idle = "" },
        loot = {
            settle_s = 3,              -- wait after a fight for the server's auto-loot
            free_slots_min = 3,        -- stop when fewer bag slots than this are free
        },
        recover = {
            sit = true,
            med_hp = 50, med_mana = 40, med_end = 40,        -- rest when one is below
            resume_hp = 90, resume_mana = 85, resume_end = 85, -- go on once all are back above
            -- (health: the Normal safety level; mana and endurance: one rest line, choices.lua)
            rescan_s = 20,             -- with no mob to pull, look again this often
        },
        safety = {
            emergency_hp = 35,         -- below this: emergency entries, then stop once the fight ends
            halt_on_zone_change = true,
        },
    }
end

function M.settings_defaults()
    return {
        schema = M.SCHEMA,
        active = {},             -- character code (lib/storage.lua character_key: no names) -> profile name
        ui = { open = true },
        debug_log_file = false,  -- off: the debug log stays in memory only
    }
end

-- ------------------------------------------------------------------ repair helpers

local function one_of(v, list, default)
    for _, x in ipairs(list) do
        if v == x then return v end
    end
    return default
end

local function number(v, default, lo, hi, whole)
    v = tonumber(v)
    if not v or v ~= v or v == math.huge or v == -math.huge then return default end
    if lo and v < lo then v = lo end
    if hi and v > hi then v = hi end
    if whole then v = math.floor(v + 0.5) end
    return v
end

local function bool(v, default)
    if type(v) == "boolean" then return v end
    return default
end

-- Text: one line, printable, at most `max` bytes.
local function text(v, default, max)
    if type(v) ~= "string" then return default end
    v = v:gsub("[%c]", " ")
    if #v > (max or 64) then v = v:sub(1, max or 64) end
    return v
end

-- Gem lists ("1 2 3"): numbers 1..14, at most 12 of them.
function M.clean_gems(v)
    if type(v) ~= "string" then return "" end
    local out = {}
    for g in v:gmatch("%d+") do
        local n = tonumber(g)
        if n and n >= 1 and n <= 14 and #out < 12 then out[#out + 1] = tostring(n) end
    end
    return table.concat(out, " ")
end

-- A name SwarmFarm will put on a command line (an item or bandolier set): letters, digits, spaces
-- and the punctuation EQ names use. Anything else is dropped, so a name can never carry a second
-- command or a ${...} for the client to expand.
function M.clean_game_name(v, max)
    if type(v) ~= "string" then return "" end
    v = v:gsub("[^%w %-'`:,%.%(%)]", "")
    v = v:gsub("^%s+", ""):gsub("%s+$", "")
    if #v > (max or 64) then v = v:sub(1, max or 64) end
    return v
end

function M.entry(e)
    if type(e) ~= "table" then return nil end
    local d = M.entry_defaults()
    local out = {
        enabled = bool(e.enabled, d.enabled),
        kind = one_of(e.kind, C.ENTRY_KINDS, nil),
        name = M.clean_game_name(e.name),
        gem = number(e.gem, 0, 0, 14, true),
        gems = M.clean_gems(e.gems),
        phase = one_of(e.phase, C.ENTRY_PHASES, d.phase),
        min_mobs = number(e.min_mobs, d.min_mobs, 0, 50, true),
        max_hp = number(e.max_hp, d.max_hp, 1, 100, true),
        min_mana = number(e.min_mana, d.min_mana, 0, 100, true),
        min_end = number(e.min_end, d.min_end, 0, 100, true),
        recast_s = number(e.recast_s, d.recast_s, 0, 3600),
        needs_target = bool(e.needs_target, d.needs_target),
    }
    if not out.kind then return nil end
    if out.kind == "melody" then
        if out.gems == "" then return nil end
    elseif out.name == "" and out.gem == 0 then
        return nil
    end
    return out
end

function M.buff(b)
    if type(b) ~= "table" then return nil end
    local d = M.buff_defaults()
    local out = {
        enabled = bool(b.enabled, d.enabled),
        kind = one_of(b.kind, { "spell", "song", "aa", "disc", "item" }, nil),
        name = M.clean_game_name(b.name),
        gem = number(b.gem, 0, 0, 14, true),
        buff = M.clean_game_name(b.buff),
        target_self = bool(b.target_self, d.target_self),
    }
    if not out.kind or out.name == "" then return nil end
    return out
end

-- Fills `out` from `given` following the shape of `defaults` (plain values only).
local function fill(defaults, given)
    local out = {}
    given = type(given) == "table" and given or {}
    for k, d in pairs(defaults) do
        local g = given[k]
        if type(d) == "table" then out[k] = fill(d, g)
        elseif type(d) == "number" then out[k] = number(g, d)
        elseif type(d) == "boolean" then out[k] = bool(g, d)
        elseif type(d) == "string" then out[k] = text(g, d, 64)
        end
    end
    return out
end

-- ------------------------------------------------------------------ names

function M.valid_name(name)
    return type(name) == "string" and #name >= 1 and #name <= 32 and name:match(M.NAME_PATTERN) ~= nil
end

-- A safe profile name made from any text: "BRD/WIZ/ENC" -> "BRD-WIZ-ENC".
function M.safe_name(name)
    local s = tostring(name or ""):gsub("[%s/\\|]+", "-"):gsub("[^%w_%-]", "")
    s = s:gsub("^%-+", ""):gsub("%-+$", "")
    if #s > 32 then s = s:sub(1, 32) end
    if s == "" then s = "Profile" end
    return s
end

-- `base`, or `base-2`, `base-3` ... whichever no profile in `list` has yet.
function M.unique_name(list, base)
    base = M.safe_name(base)
    if not list[base] then return base end
    for i = 2, 999 do
        local suffix = "-" .. i
        local n = base:sub(1, 32 - #suffix) .. suffix
        if not list[n] then return n end
    end
    return nil
end

-- ------------------------------------------------------------------ repair

function M.repair(given)
    local d = M.defaults()
    local out = fill(d, given)
    given = type(given) == "table" and given or {}
    out.schema = M.SCHEMA
    out.name = M.valid_name(given.name) and given.name or M.safe_name(given.name)
    out.notes = text(given.notes, "", 200)

    local p, gp = out.pull, type(given.pull) == "table" and given.pull or {}
    p.target_count = number(p.target_count, d.pull.target_count, 1, C.MAX_TARGET, true)
    p.hard_cap = number(p.hard_cap, d.pull.hard_cap, 1, C.MAX_HARD_CAP, true)
    if p.hard_cap < p.target_count then p.hard_cap = p.target_count end
    p.leash = one_of(p.leash, C.LEASH_MODES, d.pull.leash)
    p.radius = number(p.radius, d.pull.radius, 20, C.MAX_RADIUS)
    p.zradius = number(p.zradius, d.pull.zradius, 5, 1000)
    p.approach = number(p.approach, d.pull.approach, 5, 200)
    p.aggro_wait_s = number(p.aggro_wait_s, d.pull.aggro_wait_s, 0, 30)
    p.give_up_s = number(p.give_up_s, d.pull.give_up_s, 5, 300)
    p.early_burn_hp = number(p.early_burn_hp, d.pull.early_burn_hp, 0, 100, true)
    p.player_radius = number(p.player_radius, d.pull.player_radius, 10, 1000)
    p.min_level = number(p.min_level, 0, 0, 255, true)
    p.max_level = number(p.max_level, 0, 0, 255, true)
    p.grab_item = M.clean_game_name(p.grab_item)
    p.tag_kind = one_of(p.tag_kind, { "", "spell", "song", "aa", "disc", "item" }, "")
    p.tag_name = M.clean_game_name(p.tag_name)
    p.tag_gem = number(p.tag_gem, 0, 0, 14, true)
    p.melody = M.clean_gems(p.melody)
    p.pet = one_of(p.pet, C.PET_MODES, d.pull.pet)
    p.ignore = {}
    for _, n in ipairs(type(gp.ignore) == "table" and gp.ignore or {}) do
        local clean = M.clean_game_name(n)
        if clean ~= "" and #p.ignore < C.MAX_IGNORE then p.ignore[#p.ignore + 1] = clean end
    end

    local g = out.gather
    g.at = one_of(g.at, C.GATHER_AT, d.gather.at)
    g.settle_s = number(g.settle_s, d.gather.settle_s, 0, 60)
    g.stack_radius = number(g.stack_radius, d.gather.stack_radius, 5, 200)
    g.stacked_pct = number(g.stacked_pct, d.gather.stacked_pct, 0, 100, true)

    out.burn.mode = one_of(out.burn.mode, C.BURN_MODES, d.burn.mode)
    out.burn.action_gap = number(out.burn.action_gap, d.burn.action_gap, 0.1, 5)

    for _, k in ipairs({ "pull", "burn", "idle" }) do
        out.bandolier[k] = M.clean_game_name(out.bandolier[k], 32)
    end

    out.loot.settle_s = number(out.loot.settle_s, d.loot.settle_s, 0, 60)
    out.loot.free_slots_min = number(out.loot.free_slots_min, d.loot.free_slots_min, 0, 100, true)

    local r = out.recover
    for _, k in ipairs({ "med_hp", "med_mana", "med_end", "resume_hp", "resume_mana", "resume_end" }) do
        r[k] = number(r[k], d.recover[k], 0, 100, true)
    end
    r.rescan_s = number(r.rescan_s, d.recover.rescan_s, 5, 600)

    out.safety.emergency_hp = number(out.safety.emergency_hp, d.safety.emergency_hp, 0, 95, true)

    out.rotation = {}
    for _, e in ipairs(type(given.rotation) == "table" and given.rotation or {}) do
        local ok = M.entry(e)
        if ok and #out.rotation < C.MAX_ENTRIES then out.rotation[#out.rotation + 1] = ok end
    end
    out.buffs = {}
    for _, b in ipairs(type(given.buffs) == "table" and given.buffs or {}) do
        local ok = M.buff(b)
        if ok and #out.buffs < C.MAX_ENTRIES then out.buffs[#out.buffs + 1] = ok end
    end
    return out
end

function M.repair_settings(given)
    local d = M.settings_defaults()
    given = type(given) == "table" and given or {}
    local out = { schema = M.SCHEMA, active = {}, ui = { open = true }, debug_log_file = bool(given.debug_log_file, false) }
    if type(given.ui) == "table" then out.ui.open = bool(given.ui.open, d.ui.open) end
    if type(given.active) == "table" then
        for k, v in pairs(given.active) do
            if type(k) == "string" and #k <= 96 and M.valid_name(v) then out.active[k] = v end
        end
    end
    return out
end

-- The profiles file: { schema, list = { [name] = profile } }.
function M.repair_store(given)
    local out = { schema = M.SCHEMA, list = {} }
    local list = type(given) == "table" and type(given.list) == "table" and given.list or {}
    local n = 0
    for k, v in pairs(list) do
        if M.valid_name(k) and type(v) == "table" and n < C.MAX_PROFILES then
            local p = M.repair(v)
            p.name = k
            out.list[k] = p
            n = n + 1
        end
    end
    return out
end

-- Profile names in a stable order, for the picker.
function M.names(store)
    local out = {}
    for k in pairs(store.list) do out[#out + 1] = k end
    table.sort(out, function(a, b) return a:lower() < b:lower() end)
    return out
end

-- A deep copy (profiles hold only plain data).
function M.copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = M.copy(x) end
    return out
end

-- ------------------------------------------------------------------ export / import

-- Every string in a profile, scrubbed; returns a new table.
-- Backslashes become "/" first, so a Windows path in the notes is cut down like any other path.
local function scrub(v, names)
    if type(v) == "string" then return redact.all((v:gsub("\\", "/")), names) end
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = scrub(x, names) end
    return out
end

-- The share text for `profile`: what to strip is `names` (the character's and the server's name, and
-- the other players in the zone). Returns the text, or nil and why.
function M.export(profile, names)
    local p = M.repair(profile)
    p = scrub(p, names)
    if p.name:find("<name>", 1, true) then p.name = "Shared" end
    p.name = M.safe_name(p.name)
    local body, err = json.encode(p)
    if not body then return nil, err end
    local out = M.EXPORT_PREFIX .. body
    if redact.leaks(out, names) then return nil, "the profile still holds a name or a path; nothing was exported" end
    if #out > json.MAX_BYTES then return nil, "the profile is too large to share" end
    return out
end

-- A profile from share text, repaired and given a name no profile in `list` has. Returns it, or nil
-- and why. The text is only ever parsed as JSON data.
function M.import(textin, list)
    if type(textin) ~= "string" then return nil, "nothing to import" end
    local s = textin:gsub("^%s+", ""):gsub("%s+$", "")
    if s:sub(1, #M.EXPORT_PREFIX) ~= M.EXPORT_PREFIX then
        return nil, "this is not SwarmFarm profile text (it starts with " .. M.EXPORT_PREFIX .. ")"
    end
    local value, err = json.decode(s:sub(#M.EXPORT_PREFIX + 1))
    if type(value) ~= "table" then return nil, "the profile text is damaged: " .. tostring(err or "not an object") end
    local p = M.repair(value)
    p.name = M.unique_name(list or {}, p.name)
    if not p.name then return nil, "too many profiles of that name" end
    return p
end

return M
