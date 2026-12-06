-- SwarmFarm: the window (mq.imgui). It draws and edits; it never sends a game command itself. Buttons
-- that act (Start, Stop, ...) queue a request that init.lua's loop carries out on its next tick.
-- Text from the game or the player is always drawn with ui.Text (never as a format string).

local C = require("constants")
local config = require("config")
local guard_mod = require("lib.guard")
local introspect = require("introspect")
local combat = require("combat_engine")

local M = {}

local GREEN = { 0.45, 0.85, 0.45, 1 }
local RED = { 0.95, 0.45, 0.40, 1 }
local AMBER = { 0.95, 0.80, 0.35, 1 }
local GREY = { 0.62, 0.62, 0.62, 1 }

local function colored(c, s) ui.TextColored(c[1], c[2], c[3], c[4], s) end
local function grey(s) colored(GREY, s) end

local function help(s)
    ui.PushTextWrapPos(0)
    grey(s)
    ui.PopTextWrapPos()
end

-- A combo over `list` (labels from `labels`). Returns the value and whether it changed.
local function combo(label, value, list, labels)
    local changed = false
    if ui.BeginCombo(label, (labels and labels[value]) or (value ~= "" and value) or "(none)") then
        for _, v in ipairs(list) do
            local text = (labels and labels[v]) or (v ~= "" and v) or "(none)"
            if ui.Selectable(text, v == value) then value, changed = v, true end
        end
        ui.EndCombo()
    end
    return value, changed
end

local function width(w) ui.SetNextItemWidth(w) end

-- ------------------------------------------------------------------ the window

function M.new(app)
    local self = {
        app = app,
        guard = guard_mod.new(app.log),
        rename = "",
        import_text = "",
        export_text = "",
        message = nil,       -- {text, color}
        delete_armed = nil,  -- the profile a first Delete press picked
        tag_kinds = { "", "spell", "song", "aa", "disc", "item" },
        buff_kinds = { "spell", "song", "aa", "disc", "item" },
        tag_labels = { [""] = "(none)", spell = "Spell", song = "Song", aa = "AA", disc = "Discipline", item = "Clicky item" },
    }
    return setmetatable(self, { __index = M })
end

function M:say(text, color)
    self.message = { text = text, color = color or GREEN }
end

-- Marks the profile changed (saved a moment later).
function M:edited()
    self.app.profile_changed()
end

function M:profile_bar()
    local app = self.app
    local names = config.names(app.store)
    width(180)
    local pick, changed = combo("Profile##sf_profile", app.P.name, names)
    if changed then
        app.select_profile(pick)
        self.delete_armed = nil
    end
    ui.SameLine()
    if ui.Button("New") then app.new_profile() end
    ui.SameLine()
    if ui.Button("Copy") then app.clone_profile() end
    ui.SameLine()
    if self.delete_armed == app.P.name then
        if ui.Button("Really delete?") then
            local ok, why = app.delete_profile()
            self:say(ok and "Profile deleted." or why, ok and GREEN or RED)
            self.delete_armed = nil
        end
        ui.SameLine()
        if ui.Button("Keep it") then self.delete_armed = nil end
    else
        if ui.Button("Delete") then self.delete_armed = app.P.name end
    end
end

function M:render()
    local app = self.app
    if not app.settings.ui.open then return end
    ui.SetNextWindowSize(560, 620, ui.Cond.FirstUseEver)
    local visible, open = ui.Begin(C.TITLE .. " " .. app.version .. "##swarmfarm", true)
    guard_mod.closing(ui.End, function()
        if open == false then
            app.settings.ui.open = false
            app.settings_changed()
            return
        end
        if not visible then return end
        self:profile_bar()
        if self.message then
            colored(self.message.color, self.message.text)
        end
        if ui.BeginTabBar("##sf_tabs") then
            guard_mod.closing(ui.EndTabBar, function()
                self:tab("Dashboard", self.dashboard)
                self:tab("Pull", self.pull_tab)
                self:tab("Kill Rotation", self.rotation_tab)
                self:tab("Buffs & Recovery", self.recover_tab)
                self:tab("Safety & Privacy", self.safety_tab)
            end)
        end
    end)
end

function M:tab(label, fn)
    if ui.BeginTabItem(label) then
        local ok = self.guard:call("the " .. label .. " tab", fn, self)
        ui.EndTabItem()
        return ok
    end
end

-- ------------------------------------------------------------------ Dashboard

function M:dashboard()
    local app, F, T = self.app, self.app.F, self.app.T
    if F.running then
        if ui.Button("Stop##sf_stop", 120, 0) then app.request("stop") end
        ui.SameLine()
        colored(F.dry_run and AMBER or GREEN, F.dry_run and "DRY RUN (nothing is sent)" or "RUNNING")
    else
        if ui.Button("Start here##sf_start", 120, 0) then app.request("start") end
        ui.SameLine()
        if ui.Button("Dry run##sf_dry", 90, 0) then app.request("dryrun") end
        ui.SameLine()
        grey("Start marks where you stand as the start point.")
    end
    colored(F.state == C.STATES.EMERGENCY and RED or GREEN, app.text.state)
    ui.Text(F.status)
    ui.Text(app.text.pack)
    if app.text.grab then colored(app.text.grab_ok and GREEN or AMBER, app.text.grab) end
    ui.Text(app.text.camp)
    if F.running and ui.Button("Move the start point here") then app.request("camp") end
    if F.running and ui.Button("Burn now") then app.request("burn") end
    if F.preview then ui.Text(app.text.preview) end

    ui.SeparatorText("This session")
    if ui.BeginTable("##sf_stats", 2, ui.TableFlags.SizingStretchSame) then
        ui.TableNextColumn() ui.Text(T.text.pp)
        ui.TableNextColumn() ui.Text(T.text.pph)
        ui.TableNextColumn() ui.Text(T.text.kills)
        ui.TableNextColumn() ui.Text(T.text.kph)
        ui.TableNextColumn() ui.Text(T.text.pulls)
        ui.TableNextColumn() ui.Text("Farming " .. T.text.session)
        ui.EndTable()
    end
    for _, p in ipairs(C.PHASES) do
        ui.ProgressBar(T.split[p], -1, 0, T.text["split_" .. p])
    end
    if ui.Button("Reset the numbers") then app.request("reset") end
    ui.SameLine()
    grey("Platinum counts carried and banked coin, while running.")

    ui.SeparatorText("Last actions")
    ui.Text("Last fired: " .. (F.E.last ~= "" and F.E.last or "-"))
    local ev = F.events
    for i = #ev, math.max(1, #ev - 7), -1 do
        ui.Text(ev[i].text)
    end
end

-- ------------------------------------------------------------------ Pull

function M:slider_int(label, tbl, key, lo, hi)
    width(200)
    local v, changed = ui.SliderInt(label, math.floor(tbl[key]), lo, hi)
    if changed then
        tbl[key] = v
        self:edited()
    end
    return changed
end

function M:slider_float(label, tbl, key, lo, hi)
    width(200)
    local v, changed = ui.SliderFloat(label, tbl[key], lo, hi)
    if changed then
        tbl[key] = math.floor(v * 10 + 0.5) / 10
        self:edited()
    end
end

function M:check(label, tbl, key)
    local v, changed = ui.Checkbox(label, tbl[key])
    if changed then
        tbl[key] = v
        self:edited()
    end
end

function M:pick(label, tbl, key, list, labels)
    width(260)
    local v, changed = combo(label, tbl[key], list, labels)
    if changed then
        tbl[key] = v
        self:edited()
    end
end

-- A game name (spell, AA, item ...): only the characters game names use.
function M:game_name(label, tbl, key, w)
    width(w or 260)
    local v, changed = ui.InputText(label, tbl[key], 64)
    if changed then
        tbl[key] = config.clean_game_name(v)
        self:edited()
    end
end

function M:pull_tab()
    local p = self.app.P.pull
    ui.SeparatorText("How many")
    if self:slider_int("Mobs to gather", p, "target_count", 1, C.MAX_TARGET) and p.hard_cap < p.target_count then
        p.hard_cap = p.target_count
    end
    if self:slider_int("Burn at once above", p, "hard_cap", 1, C.MAX_HARD_CAP) and p.hard_cap < p.target_count then
        p.target_count = p.hard_cap
    end
    grey("Ctrl+click a slider to type a number.")
    self:slider_int("Burn early below health %", p, "early_burn_hp", 0, 100)

    ui.SeparatorText("Where to look")
    self:pick("Look for mobs##sf_leash", p, "leash", C.LEASH_MODES, C.LEASH_LABEL)
    self:slider_int("Range", p, "radius", 20, C.MAX_RADIUS)
    self:slider_int("Height range (up and down)", p, "zradius", 5, 1000)
    self:check("Skip mobs with another player near", p, "skip_near_players")
    if p.skip_near_players then self:slider_int("Player distance", p, "player_radius", 10, 1000) end
    self:check("Skip named mobs", p, "skip_named")
    self:slider_int("Lowest level (0: any)", p, "min_level", 0, 255)
    self:slider_int("Highest level (0: any)", p, "max_level", 0, 255)
    width(360)
    local ign = table.concat(p.ignore, ", ")
    local v, changed = ui.InputText("Never pull (names, commas)", ign, 2048)
    if changed then
        p.ignore = {}
        for part in v:gmatch("[^,]+") do
            local n = config.clean_game_name(part)
            if n ~= "" and #p.ignore < C.MAX_IGNORE then p.ignore[#p.ignore + 1] = n end
        end
        self:edited()
    end

    ui.SeparatorText("Grab clicky (optional)")
    help("A clicky that hits every mob in its range, like the Staff of Temperate Flux. While pulling, SwarmFarm "
        .. "fires it as soon as a mob not yet on you is in range, without waiting for it to notice you, and walks on "
        .. "to the next mob. While it recharges it keeps walking. Mobs already on you never count. It holds while a "
        .. "named mob, someone's pet, a mob on your ignore list or outside your level band would be hit, or while "
        .. "another player is near; a mob it cannot grab is pulled as below. Leave it empty to pull one mob at a time.")
    local before = p.grab_item
    self:game_name("Grab clicky##sf_grab", p, "grab_item")
    self:clicky_picker(p, "grab_item", "##sf_grabpick")
    if before == "" and p.grab_item ~= "" then
        -- Grabbing pulls a big pack on the way: burn it where it is, and look around me, not the start point.
        local g = self.app.P.gather
        g.at, p.leash = "here", "roam"
        self:edited()
        self:say("Set: gather the pack where you stand, look for mobs anywhere near you (change them below).")
    end
    if self.app.text.grab_info then
        colored(self.app.text.grab_ok and GREEN or AMBER, self.app.text.grab_info)
    end

    ui.SeparatorText("The pull")
    self:slider_int("Walk up to (distance)", p, "approach", 5, 200)
    self:slider_float("Wait for it to notice me (s)", p, "aggro_wait_s", 0, 30)
    self:slider_int("Give up on a mob after (s)", p, "give_up_s", 5, 300)
    self:pick("If it does not come, use##sf_tag", p, "tag_kind", self.tag_kinds, self.tag_labels)
    if p.tag_kind ~= "" then
        self:game_name("Name##sf_tagname", p, "tag_name")
        if p.tag_kind == "spell" or p.tag_kind == "song" then
            self:slider_int("Gem (0: find it)##sf_taggem", p, "tag_gem", 0, 14)
        end
    end
    width(200)
    local mel, mch = ui.InputText("Melody while pulling (gems)", p.melody, 40)
    if mch then
        p.melody = config.clean_gems(mel)
        self:edited()
    end
    self:pick("Pet##sf_pet", p, "pet", C.PET_MODES, C.PET_LABEL)

    ui.SeparatorText("Gathering")
    local g = self.app.P.gather
    self:pick("Gather the pack##sf_gather", g, "at", C.GATHER_AT, C.GATHER_LABEL)
    self:slider_float("Let them bunch up for at most (s)", g, "settle_s", 0, 60)
    self:slider_int("Close means within", g, "stack_radius", 5, 200)
    self:slider_int("Burn once this % are close", g, "stacked_pct", 0, 100)
end

-- ------------------------------------------------------------------ Kill Rotation

local function move(list, i, d)
    local j = i + d
    if j < 1 or j > #list then return false end
    list[i], list[j] = list[j], list[i]
    return true
end

function M:rotation_tab()
    local app, P = self.app, self.app.P
    local b = P.burn
    self:pick("Kill with##sf_mode", b, "mode", C.BURN_MODES, C.BURN_MODE_LABEL)
    self:check("Auto attack the nearest mob too", b, "melee")
    self:slider_float("Gap between actions (s)", b, "action_gap", 0.1, 5)
    help("Entries fire top to bottom: the first one that is ready and whose conditions hold fires. "
        .. "Pre-burn fires while the pack bunches up, Emergency below the emergency health line.")
    help("Bard songs: a song that keeps playing counts as gone off once its cast bar ends. To cast again, "
        .. "SwarmFarm stops it first (/stopsong). To let a song play on longer, give it a wait before firing again.")
    if #P.rotation < C.MAX_ENTRIES and ui.Button("Add an entry") then
        P.rotation[#P.rotation + 1] = config.entry_defaults()
        self:edited()
    end
    ui.SameLine()
    if ui.Button("Refresh gems and clickies") then app.request("pickers") end
    local why = app.why.rotation
    local remove
    for i, e in ipairs(P.rotation) do
        ui.PushID("rot" .. i)
        local head = string.format("%d. %s  (%s)", i, combat.label(e), C.ENTRY_PHASE_LABEL[e.phase] or e.phase)
        if why[i] then head = head .. "  - " .. why[i] end
        local open = ui.TreeNode(head .. "###node")
        if open then
            local r = self:entry_editor(e, i, #P.rotation)
            if r == "up" and move(P.rotation, i, -1) then self:edited() end
            if r == "down" and move(P.rotation, i, 1) then self:edited() end
            if r == "remove" then remove = i end
            ui.TreePop()
        end
        ui.PopID()
    end
    if remove then
        table.remove(P.rotation, remove)
        self:edited()
    end
end

function M:entry_editor(e, i, n)
    local result
    self:check("On", e, "enabled")
    ui.SameLine()
    if i > 1 and ui.SmallButton("Up") then result = "up" end
    ui.SameLine()
    if i < n and ui.SmallButton("Down") then result = "down" end
    ui.SameLine()
    if ui.SmallButton("Remove") then result = "remove" end
    self:pick("Kind", e, "kind", C.ENTRY_KINDS, C.ENTRY_KIND_LABEL)
    if e.kind == "melody" then
        width(200)
        local v, changed = ui.InputText("Gems (1 2 3)", e.gems, 40)
        if changed then
            e.gems = config.clean_gems(v)
            self:edited()
        end
    else
        self:game_name("Name", e, "name")
        self:name_picker(e)
        if e.kind == "spell" or e.kind == "song" then self:slider_int("Gem (0: find it)", e, "gem", 0, 14) end
    end
    self:pick("When", e, "phase", C.ENTRY_PHASES, C.ENTRY_PHASE_LABEL)
    self:slider_int("At least this many mobs on me", e, "min_mobs", 0, 40)
    self:slider_int("Only at or below health %", e, "max_hp", 1, 100)
    self:slider_int("Mana at least %", e, "min_mana", 0, 100)
    self:slider_int("Endurance at least %", e, "min_end", 0, 100)
    self:slider_int("Wait before firing it again (s)", e, "recast_s", 0, 600)
    self:check("Target the nearest mob first", e, "needs_target")
    return result
end

-- A picker of the clickies I carry, filling tbl[key].
function M:clicky_picker(tbl, key, id)
    local list = self.app.pickers.clickies
    if not list or #list == 0 then return end
    ui.SameLine()
    width(140)
    if ui.BeginCombo(id, "pick...") then
        for _, v in ipairs(list) do
            if ui.Selectable(v, false) then
                tbl[key] = config.clean_game_name(v)
                self:edited()
            end
        end
        ui.EndCombo()
    end
end

-- Fills the name from what the character has: memorized spells, or carried clickies.
function M:name_picker(e)
    local app = self.app
    local list
    if e.kind == "spell" or e.kind == "song" then
        list = app.pickers.gems
    elseif e.kind == "item" then
        list = app.pickers.clickies
    end
    if not list or #list == 0 then return end
    ui.SameLine()
    width(140)
    if ui.BeginCombo("##pick", "pick...") then
        for _, v in ipairs(list) do
            if ui.Selectable(v, false) then
                e.name = config.clean_game_name(v)
                self:edited()
            end
        end
        ui.EndCombo()
    end
end

-- ------------------------------------------------------------------ Buffs & Recovery

function M:recover_tab()
    local app, P = self.app, self.app.P
    ui.SeparatorText("Buffs kept up between pulls")
    if #P.buffs < C.MAX_ENTRIES and ui.Button("Add a buff") then
        P.buffs[#P.buffs + 1] = config.buff_defaults()
        self:edited()
    end
    local remove
    for i, b in ipairs(P.buffs) do
        ui.PushID("buff" .. i)
        local head = string.format("%s %s", C.ENTRY_KIND_LABEL[b.kind] or b.kind, b.name ~= "" and b.name or "(no name)")
        if ui.TreeNode(head .. "###node") then
            self:check("On", b, "enabled")
            ui.SameLine()
            if ui.SmallButton("Remove") then remove = i end
            self:pick("Kind", b, "kind", self.buff_kinds, C.ENTRY_KIND_LABEL)
            self:game_name("Name", b, "name")
            self:name_picker(b)
            if b.kind == "spell" or b.kind == "song" then self:slider_int("Gem (0: find it)", b, "gem", 0, 14) end
            self:game_name("Buff it gives (if named differently)", b, "buff")
            self:check("Target myself first", b, "target_self")
            ui.TreePop()
        end
        ui.PopID()
    end
    if remove then
        table.remove(P.buffs, remove)
        self:edited()
    end

    ui.SeparatorText("Resting")
    local r = P.recover
    self:check("Sit to rest", r, "sit")
    self:slider_int("Rest when health below %", r, "med_hp", 0, 100)
    self:slider_int("Rest when mana below %", r, "med_mana", 0, 100)
    self:slider_int("Rest when endurance below %", r, "med_end", 0, 100)
    self:slider_int("Go on at health %", r, "resume_hp", 0, 100)
    self:slider_int("Go on at mana %", r, "resume_mana", 0, 100)
    self:slider_int("Go on at endurance %", r, "resume_end", 0, 100)
    self:slider_int("Nothing to pull: look again every (s)", r, "rescan_s", 5, 600)

    ui.SeparatorText("After a fight")
    local l = P.loot
    help("The server loots and sells for you; SwarmFarm only waits for it.")
    self:slider_float("Wait for the loot (s)", l, "settle_s", 0, 60)
    self:slider_int("Stop when fewer free bag slots than", l, "free_slots_min", 0, 100)

    ui.SeparatorText("Bandolier sets (blank: leave alone)")
    self:game_name("While pulling", P.bandolier, "pull", 200)
    self:game_name("While burning", P.bandolier, "burn", 200)
    self:game_name("Between fights", P.bandolier, "idle", 200)

    ui.SeparatorText("Safety")
    self:slider_int("Emergency below health % (0: off)", P.safety, "emergency_hp", 0, 95)
    help("In an emergency SwarmFarm fires the Emergency entries, keeps killing, and stops for good once "
        .. "nothing is on you. A death or leaving the game stops it at once.")
    self:check("Stop when the zone changes", P.safety, "halt_on_zone_change")
    width(360)
    local notes, nch = ui.InputText("Notes", P.notes, 200)
    if nch then
        P.notes = notes
        self:edited()
    end
    if app.F.running then grey("Changes apply at once, while running too.") end
end

-- ------------------------------------------------------------------ Safety & Privacy

function M:safety_tab()
    local app = self.app
    ui.SeparatorText("What SwarmFarm does and does not do")
    ui.PushTextWrapPos(0)
    for _, f in ipairs(introspect.FACTS) do ui.BulletText(f) end
    ui.PopTextWrapPos()

    ui.SeparatorText("Permissions")
    if ui.BeginTable("##sf_perms", 2, ui.TableFlags.SizingStretchProp) then
        for _, row in ipairs(introspect.PERMISSIONS) do
            ui.TableNextColumn() ui.Text(row[1])
            ui.TableNextColumn() ui.Text(row[2])
        end
        ui.EndTable()
    end

    ui.SeparatorText("Checks")
    for _, c in ipairs(app.checks) do
        colored(c.ok and GREEN or AMBER, (c.ok and "OK   " or "NO   ") .. c.label)
        if c.note ~= "" and not c.ok then
            ui.SameLine()
            grey("(" .. c.note .. ")")
        end
    end
    if ui.SmallButton("Check again") then app.request("checks") end

    ui.SeparatorText("Debug log")
    local v, changed = ui.Checkbox("Save a debug log file (off by default)", app.settings.debug_log_file)
    if changed then
        app.settings.debug_log_file = v
        app.settings_changed()
    end
    help("When on, SwarmFarm's own last lines are written to debug_log.lua in its config folder, with names "
        .. "and folder paths removed. Nothing else is logged, and nothing is ever sent anywhere.")

    ui.SeparatorText("Share a profile")
    if ui.Button("Make share text for " .. app.P.name) then
        local text, err = app.export()
        if text then
            self.export_text = text
            self:say("Share text ready: click in the box, then Ctrl+C.")
        else
            self.export_text = ""
            self:say("Not exported: " .. tostring(err), RED)
        end
    end
    if self.export_text ~= "" then
        ui.InputTextMultiline("##sf_export", self.export_text, #self.export_text + 1, -1, 70,
            ui.InputTextFlags.ReadOnly + ui.InputTextFlags.AutoSelectAll)
    end
    help("Share text holds the profile's settings only: names, server, account and folder paths are taken out.")
    grey("Paste share text (Ctrl+V), then Import:")
    local t, tch = ui.InputTextMultiline("##sf_import", self.import_text, 65535, -1, 70)
    if tch then self.import_text = t end
    if ui.Button("Import") then
        local name, err = app.import(self.import_text)
        if name then
            self.import_text = ""
            self:say("Imported as " .. name .. ".")
        else
            self:say("Not imported: " .. tostring(err), RED)
        end
    end
    ui.SameLine()
    if ui.Button("Add the DDD-Swarm sample profile") then
        local name = app.add_preset()
        if name then self:say("Added " .. name .. ".") end
    end

    ui.SeparatorText("Rename this profile")
    width(200)
    local nv, nch = ui.InputText("##sf_rename", self.rename, 33)
    if nch then self.rename = nv end
    ui.SameLine()
    if ui.Button("Rename") then
        local ok, why = app.rename_profile(self.rename)
        if ok then
            self.rename = ""
            self:say("Renamed.")
        else
            self:say(why, RED)
        end
    end
    grey("Letters, digits, - and _ only, up to 32.")
end

return M
