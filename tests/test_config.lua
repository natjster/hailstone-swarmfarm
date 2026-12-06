local config = require("config")
local preset = require("presets.ddd_swarm")

local M = {}

function M.defaults_repair_to_themselves(T)
    local p = config.repair(config.defaults())
    T.eq(p.pull.target_count, 6)
    T.eq(p.burn.mode, "rotation")
    T.eq(p.name, "Default")
end

function M.garbage_repairs_to_defaults(T)
    local p = config.repair({ pull = { target_count = "lots", radius = -5, leash = "everywhere" }, rotation = "x" })
    T.eq(p.pull.target_count, 6)
    T.eq(p.pull.radius, 20)
    T.eq(p.pull.leash, "camp")
    T.eq(#p.rotation, 0)
end

function M.hard_cap_never_below_target(T)
    local p = config.repair({ pull = { target_count = 10, hard_cap = 4 } })
    T.eq(p.pull.hard_cap, 10)
end

function M.preset_is_valid(T)
    local p = config.repair(preset)
    T.eq(p.name, "DDD-Swarm")
    T.eq(#p.rotation, #preset.rotation)
    T.eq(#p.buffs, #preset.buffs)
end

function M.game_names_cannot_carry_commands(T)
    T.eq(config.clean_game_name("Fireball; /say hi ${Me.Name}"), "Fireball say hi Me.Name")
    T.eq(config.clean_game_name("Denon's Desperate Dirge"), "Denon's Desperate Dirge")
end

function M.entries_without_a_name_are_dropped(T)
    T.eq(config.entry({ kind = "spell", name = "" }), nil)
    T.eq(config.entry({ kind = "melody", gems = "" }), nil)
    T.eq(config.entry({ kind = "rm -rf", name = "x" }), nil)
    T.yes(config.entry({ kind = "spell", gem = 3 }))
    T.eq(config.entry({ kind = "melody", gems = "1 2 x 99 3" }).gems, "1 2 3")
end

function M.profile_names(T)
    T.yes(config.valid_name("BRD-WIZ_1"))
    T.no(config.valid_name("../x"))
    T.no(config.valid_name("a b"))
    T.no(config.valid_name(""))
    T.eq(config.safe_name("BRD/WIZ\\ENC ..x"), "BRD-WIZ-ENC-x")
    T.eq(config.safe_name("../.."), "Profile")
    T.eq(config.unique_name({ A = true, ["A-2"] = true }, "A"), "A-3")
end

function M.export_strips_names_and_paths(T)
    local p = config.repair({ name = "Bobbo-farm", notes = "Bobbo on Triune, see C:\\Users\\Bob\\notes.txt",
        pull = { ignore = { "Bobbo", "a rat" } } })
    local text = assert(config.export(p, { "Bobbo", "Triune" }))
    T.has(text, config.EXPORT_PREFIX)
    T.lacks(text, "Bobbo")
    T.lacks(text, "Triune")
    T.lacks(text, "Users")
    T.has(text, "a rat")
end

function M.export_refuses_what_it_cannot_clean(T)
    local p = config.repair({ notes = "backup on D:\\Games\\x" })
    local text, err = config.export(p, {})
    T.eq(text, nil)
    T.has(err, "nothing was exported")
    p = config.repair({ notes = "see \\\\server\\share" })
    T.eq(config.export(p, {}), nil)
end

function M.import_round_trip(T)
    local p = config.repair(preset)
    local text = assert(config.export(p, {}))
    local back = assert(config.import(text, {}))
    T.eq(back.name, "DDD-Swarm")
    T.eq(#back.rotation, #p.rotation)
    T.eq(back.rotation[1].name, p.rotation[1].name)
    T.eq(back.pull.target_count, p.pull.target_count)
end

function M.import_gets_a_free_name(T)
    local text = assert(config.export(config.repair(preset), {}))
    local back = assert(config.import(text, { ["DDD-Swarm"] = {} }))
    T.eq(back.name, "DDD-Swarm-2")
end

function M.import_refuses_other_text(T)
    T.eq(config.import("return { name = 'x' }", {}), nil)
    T.eq(config.import(config.EXPORT_PREFIX .. "{broken", {}), nil)
    T.eq(config.import(nil, {}), nil)
end

function M.import_cleans_every_field(T)
    local text = config.EXPORT_PREFIX .. '{"name":"../../evil","rotation":[{"kind":"spell","name":"x\\n/say hi"}],'
        .. '"pull":{"target_count":9999,"tag_name":"${Me.Name}","grab_item":"Staff\\n/say ${Me.Name}"}}'
    local p = assert(config.import(text, {}))
    T.yes(config.valid_name(p.name))
    T.eq(p.pull.target_count, 400)
    T.eq(p.pull.hard_cap, 400, "raised to the target count")
    T.lacks(p.pull.tag_name, "$")
    T.lacks(p.pull.grab_item, "$")
    T.lacks(p.pull.grab_item, "/")
    T.lacks(p.rotation[1].name, "/")
end

function M.settings_repair(T)
    local s = config.repair_settings({ active = { c1 = "Good", c2 = "../bad" }, ui = { open = false }, debug_log_file = "yes" })
    T.eq(s.active.c1, "Good")
    T.eq(s.active.c2, nil)
    T.eq(s.ui.open, false)
    T.eq(s.debug_log_file, false)
end

function M.store_repair_drops_bad_names(T)
    local st = config.repair_store({ list = { ["ok"] = {}, ["../x"] = {}, [5] = {} } })
    T.yes(st.list.ok)
    T.eq(st.list["../x"], nil)
    T.eq(st.list.ok.name, "ok")
end

return M
