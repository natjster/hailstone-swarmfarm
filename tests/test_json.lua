local json = require("lib.json")

local M = {}

function M.round_trip(T)
    local v = { a = 1, b = { 1, 2, 3 }, c = "x\"y\\z\n", d = true, e = { f = 2.5 } }
    local text = assert(json.encode(v))
    local back = assert(json.decode(text))
    T.eq(back.a, 1)
    T.eq(#back.b, 3)
    T.eq(back.c, "x\"y\\z\n")
    T.eq(back.d, true)
    T.eq(back.e.f, 2.5)
end

function M.keys_are_sorted(T)
    T.eq(json.encode({ b = 1, a = 2 }), '{"a":2,"b":1}')
end

function M.unicode_escape(T)
    T.eq(json.decode('"caf\\u00e9"'), "caf\195\169")
end

function M.refuses_trailing_text(T)
    local v, err = json.decode('{"a":1} x')
    T.eq(v, nil)
    T.yes(err)
end

function M.refuses_control_characters_in_strings(T)
    T.eq(json.decode('"a\001b"'), nil)
end

function M.refuses_deep_nesting(T)
    local s = string.rep("[", 40) .. string.rep("]", 40)
    T.eq(json.decode(s), nil)
end

function M.refuses_non_finite_numbers(T)
    T.eq(json.encode({ x = math.huge }), nil)
    T.eq(json.encode({ x = 0 / 0 }), nil)
end

function M.refuses_too_large(T)
    T.eq(json.decode('"' .. string.rep("a", 70000) .. '"'), nil)
end

function M.lua_code_is_only_text(T)
    -- Text that looks like code is a string value, never run.
    local v = json.decode('{"name":"require(\\"x\\")"}')
    T.eq(v.name, 'require("x")')
    T.eq(json.decode("return {}"), nil)
end

return M
