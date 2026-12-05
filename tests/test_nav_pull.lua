local nav_pull = require("nav_pull")
local config = require("config")

local M = {}

local function pull(o)
    local p = config.repair({ pull = o or {} }).pull
    return p
end

function M.reject_reasons(T)
    local p = pull({ min_level = 10, max_level = 20, ignore = { "Guard" } })
    local skip = { [5] = 1000 }
    T.eq(nav_pull.reject({ id = 1, name = "x", level = 15 }, p, { [1] = true }, {}, 0), "already on me")
    T.eq(nav_pull.reject({ id = 5, name = "x", level = 15 }, p, {}, skip, 0), "given up on")
    T.eq(nav_pull.reject({ id = 5, name = "x", level = 15 }, p, {}, skip, 2000), nil)
    T.eq(nav_pull.reject({ id = 2, name = "x", level = 15, owned = true }, p, {}, {}, 0), "someone's pet")
    T.eq(nav_pull.reject({ id = 2, name = "x", level = 15, named = true }, p, {}, {}, 0), "named")
    T.eq(nav_pull.reject({ id = 2, name = "x", level = 5 }, p, {}, {}, 0), "level too low")
    T.eq(nav_pull.reject({ id = 2, name = "x", level = 25 }, p, {}, {}, 0), "level too high")
    T.eq(nav_pull.reject({ id = 2, name = "a guard of the city", level = 15 }, p, {}, {}, 0), "on the ignore list")
end

function M.choose_takes_the_nearest_allowed(T)
    local p = pull()
    local c = nav_pull.choose({ { id = 1, name = "a", named = true }, { id = 2, name = "b" }, { id = 3, name = "c" } },
        p, {}, {}, 0)
    T.eq(c.id, 2)
    T.eq(nav_pull.choose({}, p, {}, {}, 0), nil)
end

function M.step_pulled_and_gone(T)
    local p = pull()
    local s = nav_pull.new_pull({ id = 1, name = "a", dist = 100 }, 0)
    T.eq(nav_pull.step(s, { dist = 80, alive = true }, true, true, p, 100), "pulled")
    T.eq(nav_pull.step(s, nil, false, true, p, 100), "gone")
    T.eq(nav_pull.step(s, { dist = 80, alive = false }, false, true, p, 100), "gone")
end

function M.step_gives_up_after_the_time(T)
    local p = pull({ give_up_s = 10 })
    local s = nav_pull.new_pull({ id = 1, name = "a", dist = 100 }, 0)
    T.eq(nav_pull.step(s, { dist = 50, alive = true }, false, true, p, 5000), "wait")
    T.eq(nav_pull.step(s, { dist = 40, alive = true }, false, true, p, 10001), "give_up")
end

function M.step_tags_then_gives_up(T)
    local p = pull({ approach = 15, aggro_wait_s = 2, tag_kind = "aa", tag_name = "Boastful Bellow" })
    local s = nav_pull.new_pull({ id = 1, name = "a", dist = 100 }, 0)
    T.eq(nav_pull.step(s, { dist = 18, alive = true }, false, false, p, 1000), "wait")
    T.eq(nav_pull.step(s, { dist = 18, alive = true }, false, false, p, 3000), "tag")
    s.tagged = true
    T.eq(nav_pull.step(s, { dist = 18, alive = true }, false, false, p, 4000), "wait")
    T.eq(nav_pull.step(s, { dist = 18, alive = true }, false, false, p, 6001), "give_up")
end

function M.step_stuck(T)
    local p = pull({ give_up_s = 300 })
    local s = nav_pull.new_pull({ id = 1, name = "a", dist = 100 }, 0)
    T.eq(nav_pull.step(s, { dist = 100, alive = true }, false, true, p, 5000), "wait")
    T.eq(nav_pull.step(s, { dist = 100, alive = true }, false, true, p, nav_pull.STUCK_MS + 1), "give_up")
end

function M.step_renav_when_the_walk_stopped(T)
    local p = pull()
    local s = nav_pull.new_pull({ id = 1, name = "a", dist = 100 }, 0)
    T.eq(nav_pull.step(s, { dist = 90, alive = true }, false, false, p, 1000), "wait")
    T.eq(nav_pull.step(s, { dist = 80, alive = true }, false, false, p, 2500), "renav")
end

function M.expire(T)
    local skip = { [1] = 10, [2] = 100 }
    nav_pull.expire(skip, 50)
    T.eq(skip[1], nil)
    T.eq(skip[2], 100)
end

return M
