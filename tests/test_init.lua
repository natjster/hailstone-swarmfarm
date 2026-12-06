-- The real init.lua against a fake game: it loads, starts, draws its window, stops and unloads; every
-- command it sends passes the gate, its chat lines hold no name, and it saves only its own files.

local fakes = require("fakes")
local act_mod = require("lib.act")

local M = {}

local function in_game()
    return fakes.tlo({
        ["EverQuest.GameState"] = "INGAME", ["EverQuest.Server"] = "Triune",
        ["Me"] = "Bobbo", ["Me.CleanName"] = "Bobbo", ["Me.ID"] = 1,
        ["Me.X"] = 10, ["Me.Y"] = 20, ["Me.Z"] = 3,
        ["Me.PctHPs"] = 100, ["Me.MaxMana"] = 0, ["Me.PctEndurance"] = 100,
        ["Me.FreeInventory"] = 20, ["Me.Cash"] = 1000, ["Me.CashBank"] = 0, ["Me.NumGems"] = 8,
        ["Zone.ShortName"] = "umbral", ["Navigation.Active"] = false, ["Navigation.MeshLoaded"] = true,
    })
end

-- Runs init.lua; `script[n]` is called on the n-th mq.delay (the loop's n-th pass).
local function run(script)
    local h = { n = 0 }
    fakes.mq.bind = function(_, fn) h.command = fn end
    fakes.mq.imgui.init = function(_, fn) h.draw = fn end
    fakes.mq.delay = function()
        h.n = h.n + 1
        fakes.mq.now = fakes.mq.now + 100
        if script[h.n] then script[h.n](h) end
        if h.n > 200 then h.command("unload") end -- a safety net: the script below should unload sooner
    end
    package.loaded.init = nil
    require("init") -- addon/init.lua, run afresh
    return h
end

function M.loads_starts_draws_stops_and_unloads(T)
    fakes.mq.TLO = in_game()
    local h = run({
        [2] = function(h) h.command("start") end,
        [4] = function(h) h.draw() end,
        [6] = function(h) h.command("status") end,
        [8] = function(h) h.command("stop") end,
        [30] = function(h) h.command("unload") end,
    })
    T.eq(h.n, 30, "unloaded when asked")
    T.yes(fakes.mq.pickled["swarmfarm/profiles.lua"], "profiles saved")
    T.yes(fakes.mq.pickled["swarmfarm/settings.lua"], "settings saved")
    for path in pairs(fakes.mq.pickled) do
        T.yes(path:match("^swarmfarm/[%w_]+%.lua$"), "only its own files: " .. path)
    end
    T.yes(#fakes.mq.sent > 0, "sent its stop")
    for _, line in ipairs(fakes.mq.sent) do T.eq(act_mod.check(line), nil, line) end
    T.yes(#fakes.hs.chat_lines >= 2)
    for _, line in ipairs(fakes.hs.chat_lines) do
        T.lacks(line, "Bobbo")
        T.lacks(line, "Triune")
        T.no(line:find("^%[SwarmFarm%] Error"), line)
    end
    T.eq(fakes.depth, 0, "window balanced")
    local settings = fakes.mq.pickled["swarmfarm/settings.lua"]
    for k in pairs(settings.active) do T.lacks(k, "Bobbo") end
end

function M.not_in_game_stays_idle(T)
    local h = run({
        [2] = function(h) h.command("start") end,
        [3] = function(h) h.draw() end,
        [5] = function(h) h.command("unload") end,
    })
    T.eq(h.n, 5)
    T.eq(#fakes.mq.sent, 0, "nothing sent outside the game")
    for _, line in ipairs(fakes.hs.chat_lines) do T.no(line:find("^%[SwarmFarm%] Error"), line) end
end

function M.dry_run_sends_nothing(T)
    fakes.mq.TLO = in_game()
    run({
        [2] = function(h) h.command("dryrun") end,
        [20] = function(h) h.command("unload") end,
    })
    T.eq(#fakes.mq.sent, 0)
    T.eq(#fakes.hs.used, 0)
end

function M.grab_clicky_end_to_end(T)
    fakes.mq.TLO = in_game()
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
    -- Me at Me.X 10, Me.Y 20 (the game's own x and y are the other way round); a mob 15 away.
    fakes.hs.spawns = function()
        return {
            { id = 1, name = "Bobbo", npc = false, x = 20, y = 10, z = 3 },
            { id = 40, name = "a_skeleton01", npc = true, level = 40, x = 35, y = 10, z = 3, owner = 0, hp_percent = 100 },
        }
    end
    local h = run({
        [2] = function(h)
            fakes.press["Staff of Temperate Flux"] = true -- picked in the Pull tab
            h.draw()
            fakes.press = {}
        end,
        [3] = function(h) h.command("start") end,
        [10] = function(h) h.draw() end,
        [12] = function(h) h.command("stop") end,
        [14] = function(h) h.command("unload") end,
    })
    T.eq(h.n, 14)
    local used = false
    for _, line in ipairs(fakes.mq.sent) do
        T.eq(act_mod.check(line), nil, line)
        if line == "/useitem 13" then used = true end
    end
    T.yes(used, "the staff fired on the mob in reach")
    for _, line in ipairs(fakes.hs.chat_lines) do T.no(line:find("^%[SwarmFarm%] Error"), line) end
    local saved = fakes.mq.pickled["swarmfarm/profiles.lua"]
    local any = false
    for _, p in pairs(saved.list) do
        if type(p) == "table" and p.pull and p.pull.grab_item == "Staff of Temperate Flux" then any = true end
    end
    T.yes(any, "the pick was saved")
end

return M
