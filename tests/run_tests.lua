-- Zero-dependency test runner for hailstone-swarmfarm. Run from the repository's root:
--   lua tests/run_tests.lua          (Lua 5.5)
--   python tools/run_tests.py        (the same, through Python's lupa, with a syntax check of every file)
-- The client's modules ("mq", "hailstone") and the `ui` table are fakes (tests/fakes.lua): nothing
-- here needs the game.

package.path = "./addon/?.lua;./tests/?.lua;" .. package.path

local fakes = require("fakes")
fakes.install()

local T = {}

function T.eq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", msg or "eq", tostring(expected), tostring(actual)), 2)
    end
end

function T.yes(v, msg)
    if not v then error(msg or "expected true", 2) end
end

function T.no(v, msg)
    if v then error((msg or "expected false") .. " (got " .. tostring(v) .. ")", 2) end
end

function T.has(haystack, needle, msg)
    if type(haystack) ~= "string" or not haystack:find(needle, 1, true) then
        error(string.format("%s: %q not in %q", msg or "has", tostring(needle), tostring(haystack)), 2)
    end
end

function T.lacks(haystack, needle, msg)
    if type(haystack) == "string" and haystack:find(needle, 1, true) then
        error(string.format("%s: %q found in %q", msg or "lacks", tostring(needle), tostring(haystack)), 2)
    end
end

local suites = {
    "test_json",
    "test_redact",
    "test_config",
    "test_choices",
    "test_act",
    "test_nav_pull",
    "test_combat",
    "test_state_machine",
    "test_telemetry",
    "test_storage",
    "test_ui",
    "test_init",
    "test_world",
    "test_grab",
}

local passed, failed = 0, 0
for _, suite in ipairs(suites) do
    local ok, mod = pcall(require, suite)
    if not ok or type(mod) ~= "table" then
        failed = failed + 1
        print("FAIL loading " .. suite .. ": " .. tostring(mod))
    else
        local names = {}
        for name, fn in pairs(mod) do
            if type(fn) == "function" then names[#names + 1] = name end
        end
        table.sort(names)
        print("== " .. suite .. " (" .. #names .. ")")
        for _, name in ipairs(names) do
            fakes.reset()
            local tok, err = pcall(mod[name], T)
            if tok then
                passed = passed + 1
            else
                failed = failed + 1
                print("  FAIL " .. name .. ": " .. tostring(err))
            end
        end
    end
end

print(string.format("Summary: %d passed, %d failed", passed, failed))
if failed > 0 then error("tests failed", 0) end
