-- SwarmFarm: the window (mq.imgui). It draws and edits; it never sends a game command itself. Buttons
-- that act (Start, Stop, ...) queue a request that init.lua's loop carries out on its next tick.
-- Text from the game or the player is always drawn with ui.Text (never as a format string).
--
-- Three tabs: Farm (start, what matters most, the rest folded away), Abilities (what kills the pack and
-- the buffs) and Privacy. Profile tools sit in the "Profile options" menu next to the profile picker.

local C = require("constants")
local config = require("config")
local choices = require("choices")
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

local function wrapped(c, s)
    ui.PushTextWrapPos(0)
    colored(c, s)
    ui.PopTextWrapPos()
end

local function help(s) wrapped(GREY, s) end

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
        panel = nil,         -- the profile tool open under the profile bar: rename | share | import | delete
        rename = "",
        import_text = "",
        export_text = "",
        message = nil,       -- {text, color}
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

function M:render()
    local app = self.app
    if not app.settings.ui.open then return end
    ui.SetNextWindowSize(540, 600, ui.Cond.FirstUseEver)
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
            wrapped(self.message.color, self.message.text)
        end
        if ui.BeginTabBar("##sf_tabs") then
            guard_mod.closing(ui.EndTabBar, function()
                self:tab("Farm", self.farm_tab)
                self:tab("Abilities", self.abilities_tab)
                self:tab("Privacy", self.privacy_tab)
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

-- ------------------------------------------------------------------ profiles

function M:profile_bar()
    local app = self.app
    width(200)
    local pick, changed = combo("Profile##sf_profile", app.P.name, config.names(app.store))
    if changed then
        app.select_profile(pick)
        self.panel = nil
    end
    ui.SameLine()
    if ui.Button("Profile options##sf_popts") then ui.OpenPopup("##sf_profile_menu") end
    if ui.BeginPopup("##sf_profile_menu") then
        guard_mod.closing(ui.EndPopup, function() self:profile_menu() end)
    end
    if self.panel then self:profile_panel() end
end

function M:profile_menu()
    local app = self.app
    if ui.MenuItem("New empty profile") then
        local name, why = app.new_profile()
        self.panel = nil
        self:say(name and ("Made " .. name .. ".") or tostring(why), name and GREEN or RED)
    end
    if ui.MenuItem("Copy this profile") then
        local name, why = app.clone_profile()
        self.panel = nil
        self:say(name and ("Copied to " .. name .. ".") or tostring(why), name and GREEN or RED)
    end
    if ui.MenuItem("Rename this profile") then
        self.panel, self.rename = "rename", app.P.name
    end
    if ui.MenuItem("Share this profile") then
        self.panel = "share"
        self:make_share_text()
    end
    if ui.MenuItem("Import a shared profile") then
        self.panel = "import"
    end
    if ui.MenuItem("Add the DDD-Swarm sample") then
        local name = app.add_preset()
        self.panel = nil
        if name then self:say("Added " .. name .. ".") end
    end
    ui.Separator()
    if ui.MenuItem("Delete this profile") then
        self.panel = "delete"
    end
end

function M:make_share_text()
    local text, err = self.app.export()
    if text then
        self.export_text = text
        self.message = nil
    else
        self.export_text = ""
        self:say("Not shared: " .. tostring(err), RED)
    end
end

-- The profile tool picked in the menu, drawn under the profile bar until it is done or closed.
function M:profile_panel()
    local app = self.app
    if self.panel == "rename" then
        ui.SeparatorText("Rename " .. app.P.name)
        width(200)
        local nv, nch = ui.InputText("##sf_rename", self.rename, 33)
        if nch then self.rename = nv end
        ui.SameLine()
        if ui.Button("Rename##sf_do_rename") then
            local ok, why = app.rename_profile(self.rename)
            if ok then
                self.panel = nil
                self:say("Renamed.")
            else
                self:say(why, RED)
            end
        end
        ui.SameLine()
        if ui.Button("Cancel##sf_panel_x") then self.panel = nil end
        grey("Letters, digits, - and _ only, up to 32.")
    elseif self.panel == "share" then
        ui.SeparatorText("Share " .. app.P.name)
        if self.export_text ~= "" then
            ui.InputTextMultiline("##sf_export", self.export_text, #self.export_text + 1, -1, 70,
                ui.InputTextFlags.ReadOnly + ui.InputTextFlags.AutoSelectAll)
            help("Click in the box, then Ctrl+C, and paste it wherever you like. It holds the profile's settings "
                .. "only: names, server, account and folder paths are taken out.")
        end
        if ui.Button("Done##sf_panel_x") then self.panel, self.export_text = nil, "" end
    elseif self.panel == "import" then
        ui.SeparatorText("Import a shared profile")
        grey("Paste share text in the box (Ctrl+V), then press Import.")
        local t, tch = ui.InputTextMultiline("##sf_import", self.import_text, 65535, -1, 70)
        if tch then self.import_text = t end
        if ui.Button("Import##sf_do_import") then
            local name, err = app.import(self.import_text)
            if name then
                self.import_text, self.panel = "", nil
                self:say("Imported as " .. name .. ".")
            else
                self:say("Not imported: " .. tostring(err), RED)
            end
        end
        ui.SameLine()
        if ui.Button("Cancel##sf_panel_x") then self.panel = nil end
    elseif self.panel == "delete" then
        ui.SeparatorText("Delete " .. app.P.name .. "?")
        grey("This cannot be undone.")
        if ui.Button("Delete it##sf_do_delete") then
            local ok, why = app.delete_profile()
            self:say(ok and "Profile deleted." or why, ok and GREEN or RED)
            self.panel = nil
        end
        ui.SameLine()
        if ui.Button("Keep it##sf_panel_x") then self.panel = nil end
    end
end

-- ------------------------------------------------------------------ widgets bound to a setting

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

-- A choice that stands for several settings (choices.lua): `current` may be "custom", which the
-- list does not offer; picking an entry calls set(P, it).
function M:choice(label, current, list, labels, set)
    width(260)
    local v, changed = combo(label, current, list, labels)
    if changed and set(self.app.P, v) then self:edited() end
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

-- ------------------------------------------------------------------ Farm

function M:farm_tab()
    local app, F, P = self.app, self.app.F, self.app.P
    local p = P.pull
    local grab_before = p.grab_item

    self:controls()
    self:problems()
    self:status()
    if not F.running and #P.rotation == 0 and P.burn.mode == "rotation" then self:getting_started() end

    ui.SeparatorText("Settings")
    width(200)
    local n, nch = ui.SliderInt("Mobs to gather", math.floor(p.target_count), 1, C.MAX_TARGET)
    if nch then
        choices.set_target(P, n)
        self:edited()
    end
    self:slider_int("How far to look", p, "radius", 20, C.MAX_RADIUS)
    self:choice("Farm style##sf_style", choices.style(P), choices.STYLES, choices.STYLE_LABEL, choices.set_style)
    self:grab_pick(p)
    self:choice("Safety##sf_safety", choices.safety(P), choices.SAFETY, choices.SAFETY_LABEL, choices.set_safety)
    help(choices.describe_safety(P))
    local rest, together = choices.rest(P)
    width(200)
    local rv, rch = ui.SliderInt("Rest when mana or endurance below %", math.floor(rest), 0, 100)
    if rch then
        choices.set_rest(P, rv)
        self:edited()
    elseif not together then
        help("Mana and endurance are set apart under Resting and looting; moving this sets both.")
    end
    grey("Ctrl+click a slider to type a number.")

    if ui.CollapsingHeader("More pulling settings") then self:more_pulling(p) end
    if ui.CollapsingHeader("Gathering the pack") then self:gathering(P.gather) end
    if ui.CollapsingHeader("Resting and looting") then self:resting(P) end
    if ui.CollapsingHeader("Safety") then self:safety(P) end
    if ui.CollapsingHeader("Bandolier sets") then self:bandolier(P) end
    if ui.CollapsingHeader("Profile notes") then
        width(360)
        local notes, nch = ui.InputText("##sf_notes", P.notes, 200)
        if nch then
            P.notes = notes
            self:edited()
        end
    end
    if ui.CollapsingHeader("This session") then self:session() end
    if F.running then grey("Changes apply at once, while running too.") end

    -- A grab clicky pulls a big pack on the way: fight it where it is, and look around me.
    if grab_before == "" and p.grab_item ~= "" and choices.style(P) ~= "here" then
        choices.set_style(P, "here")
        self:edited()
        self:say("Farm style set to Fight where I stand, which suits a grab clicky. Change it under Settings if you like.")
    end
end

-- Start / Stop and what goes with them.
function M:controls()
    local app, F = self.app, self.app.F
    if F.running then
        if ui.Button("Stop##sf_stop", 120, 0) then app.request("stop") end
        if not F.dry_run then
            ui.SameLine()
            if ui.Button("Burn now##sf_burn") then app.request("burn") end
        end
        ui.SameLine()
        if ui.Button("Move the start point here##sf_camp") then app.request("camp") end
        colored(F.dry_run and AMBER or GREEN, F.dry_run and "DRY RUN: nothing is sent" or "RUNNING")
    else
        if ui.Button("Start here##sf_start", 120, 0) then app.request("start") end
        ui.SameLine()
        if ui.Button("Dry run##sf_dry", 90, 0) then app.request("dryrun") end
        ui.SameLine()
        grey("Dry run shows what it would do, and sends nothing.")
        grey("Stand where you want to farm, then press Start here.")
    end
end

-- Why Start did not start, and any check that fails, next to the Start button.
function M:problems()
    local app = self.app
    if app.text.problem and not app.F.running then wrapped(RED, app.text.problem) end
    for _, c in ipairs(app.checks) do
        if not c.ok and c.problem then wrapped(AMBER, c.problem) end
    end
end

function M:status()
    local app, F, T = self.app, self.app.F, self.app.T
    ui.Separator()
    colored(F.state == C.STATES.EMERGENCY and RED or GREEN, F.status)
    if app.text.song then grey(app.text.song) end
    if F.running then
        ui.Text(app.text.pack)
        if app.text.grab then colored(app.text.grab_ok and GREEN or AMBER, app.text.grab) end
        if F.preview then ui.Text(app.text.preview) end
        grey(app.text.camp)
        grey(T.text.pph .. "   " .. T.text.kph)
    end
end

function M:getting_started()
    ui.SeparatorText("Getting started")
    help("This profile has nothing to kill the pack with yet.")
    ui.Text("1. Add your spells, songs, AAs or clickies on the Abilities tab,")
    ui.Text("   or use the sample profile:")
    ui.SameLine()
    if ui.SmallButton("Use the DDD-Swarm sample##sf_sample") then
        local name = self.app.use_sample()
        if name then self:say("Switched to " .. name .. ". Look it over on the Abilities tab.") end
    end
    ui.Text("2. Set how many mobs to gather, below.")
    ui.Text("3. Press Dry run to see what it would pull.")
    ui.Text("4. Stand where you want to farm and press Start here.")
end

-- The grab clicky, picked from the clickies I carry.
function M:grab_pick(p)
    local list = { "" }
    for _, v in ipairs(self.app.pickers.clickies or {}) do list[#list + 1] = v end
    width(260)
    local v, changed = combo("Grab clicky##sf_grabpick", p.grab_item, list)
    if changed then
        p.grab_item = config.clean_game_name(v)
        self:edited()
    end
    ui.SameLine()
    if ui.SmallButton("Refresh##sf_grab_refresh") then self.app.request("pickers") end
    if self.app.text.grab_info then
        colored(self.app.text.grab_ok and GREEN or AMBER, self.app.text.grab_info)
    end
    help("Optional: an item that hits every mob in its range, like the Staff of Temperate Flux, pulls far "
        .. "faster. Leave it at (none) to pull one mob at a time.")
end

function M:more_pulling(p)
    if self:slider_int("Burn at once if more than this are on me", p, "hard_cap", 1, C.MAX_HARD_CAP)
        and p.hard_cap < p.target_count then
        p.target_count = p.hard_cap
    end
    grey("Set for you when you change Mobs to gather.")
    self:pick("Look for mobs##sf_leash", p, "leash", C.LEASH_MODES, C.LEASH_LABEL)
    self:slider_int("Height range (up and down)", p, "zradius", 5, 1000)
    self:check("Skip named mobs", p, "skip_named")
    self:check("Skip mobs with another player near", p, "skip_near_players")
    if p.skip_near_players then self:slider_int("Player distance", p, "player_radius", 10, 1000) end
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

    ui.SeparatorText("Pulling one mob at a time")
    self:slider_int("Walk up to (distance)", p, "approach", 5, 200)
    self:slider_float("Wait for it to notice me (s)", p, "aggro_wait_s", 0, 30)
    self:slider_int("Give up on a mob after (s)", p, "give_up_s", 5, 300)
    self:pick("If it does not come, use##sf_tag", p, "tag_kind", self.tag_kinds, self.tag_labels)
    if p.tag_kind ~= "" then
        self:game_name("Name##sf_tagname", p, "tag_name")
        if p.tag_kind == "spell" or p.tag_kind == "song" then
            self:slider_int("Gem (0: whichever holds it)##sf_taggem", p, "tag_gem", 0, 14)
        end
    end

    ui.SeparatorText("While pulling")
    width(200)
    local mel, mch = ui.InputText("Bard melody (gem numbers)", p.melody, 40)
    if mch then
        p.melody = config.clean_gems(mel)
        self:edited()
    end
    self:pick("Pet##sf_pet", p, "pet", C.PET_MODES, C.PET_LABEL)
    self:game_name("Grab clicky, by name##sf_grab", p, "grab_item")
    help("For a clicky the list above does not show. While pulling, SwarmFarm fires it as soon as a mob not yet on "
        .. "you is in range and walks on to the next mob. It holds while a named mob, someone's pet, a mob on your "
        .. "Never pull list or outside your level band would be hit, or while another player is near.")
end

function M:gathering(g)
    self:pick("Fight the pack##sf_gather", g, "at", C.GATHER_AT, C.GATHER_LABEL)
    self:slider_float("Let them bunch up for at most (s)", g, "settle_s", 0, 60)
    self:slider_int("Close means within", g, "stack_radius", 5, 200)
    self:slider_int("Burn once this % are close", g, "stacked_pct", 0, 100)
end

function M:resting(P)
    local r, l = P.recover, P.loot
    self:check("Sit to rest", r, "sit")
    self:slider_int("Rest when mana below %", r, "med_mana", 0, 100)
    self:slider_int("Rest when endurance below %", r, "med_end", 0, 100)
    self:slider_int("Go on at mana %", r, "resume_mana", 0, 100)
    self:slider_int("Go on at endurance %", r, "resume_end", 0, 100)
    self:slider_int("Nothing to pull: look again every (s)", r, "rescan_s", 5, 600)
    help("The server loots and sells for you; SwarmFarm only waits for it.")
    self:slider_float("Wait for the loot (s)", l, "settle_s", 0, 60)
    self:slider_int("Stop when fewer free bag slots than", l, "free_slots_min", 0, 100)
end

function M:safety(P)
    self:slider_int("Stop pulling and burn below health %", P.pull, "early_burn_hp", 0, 100)
    self:slider_int("Emergency below health % (0: off)", P.safety, "emergency_hp", 0, 95)
    self:slider_int("Rest when health below %", P.recover, "med_hp", 0, 100)
    self:slider_int("Go on at health %", P.recover, "resume_hp", 0, 100)
    help("In an emergency SwarmFarm fires your Emergency abilities, keeps killing, and stops for good once "
        .. "nothing is on you. A death or leaving the game stops it at once.")
    self:check("Stop when the zone changes", P.safety, "halt_on_zone_change")
end

function M:bandolier(P)
    help("Leave a set blank to leave your weapons alone.")
    self:game_name("While pulling", P.bandolier, "pull", 200)
    self:game_name("While burning", P.bandolier, "burn", 200)
    self:game_name("Between fights", P.bandolier, "idle", 200)
end

function M:session()
    local app, F, T = self.app, self.app.F, self.app.T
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

-- ------------------------------------------------------------------ Abilities

local function move(list, i, d)
    local j = i + d
    if j < 1 or j > #list then return false end
    list[i], list[j] = list[j], list[i]
    return true
end

function M:abilities_tab()
    local app, P = self.app, self.app.P
    local b = P.burn
    self:pick("Kill the pack##sf_mode", b, "mode", C.BURN_MODES, C.BURN_MODE_LABEL)
    self:check("Also auto attack the nearest mob", b, "melee")

    ui.SeparatorText("Abilities")
    help("Pick what kills the pack from what you have. They are tried top to bottom: the first one that is ready "
        .. "and whose conditions hold fires. Click one to change when it fires. Abilities your character does not "
        .. "have are skipped.")
    local picked = self:have_picker("##sf_add_rot", "rot", P.rotation)
    if picked then
        if #P.rotation >= C.MAX_ENTRIES then
            self:say("The list is full (" .. C.MAX_ENTRIES .. ").", RED)
        else
            local e = config.entry_defaults()
            e.kind, e.name = picked.kind, config.clean_game_name(picked.name)
            P.rotation[#P.rotation + 1] = e
            self:edited()
            self:say("Added " .. e.name .. ". It fires during the fight; click it in the list to change that.")
        end
    end
    ui.SameLine()
    if #P.rotation < C.MAX_ENTRIES and ui.Button("Add by name") then
        P.rotation[#P.rotation + 1] = config.entry_defaults()
        self:edited()
    end
    ui.SameLine()
    if ui.SmallButton("Refresh##sf_refresh_rot") then app.request("pickers") end
    local why = app.why.rotation
    local remove, songs = nil, false
    for i, e in ipairs(P.rotation) do
        if e.kind == "song" or e.kind == "melody" then songs = true end
        ui.PushID("rot" .. i)
        local head = string.format("%d. %s  -  %s", i, combat.label(e), C.ENTRY_PHASE_SHORT[e.phase] or e.phase)
        if e.min_mobs > 1 then head = head .. string.format(", %d+ mobs", e.min_mobs) end
        if not e.enabled then
            head = head .. "  (off)"
        elseif why[i] then
            head = head .. "  - " .. why[i]
        end
        if ui.TreeNode(head .. "###node") then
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
    if songs then
        help("Bard songs: a song that keeps playing counts as gone off once its cast bar ends. To cast again, "
            .. "SwarmFarm stops it first (/stopsong). To let a song play on longer, give it a wait before firing again.")
    end

    ui.SeparatorText("Buffs kept up between fights")
    self:buffs(P)

    if ui.CollapsingHeader("Timing") then
        self:slider_float("Pause between two actions (s)", b, "action_gap", 0.1, 5)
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
    end
    self:pick("When", e, "phase", C.ENTRY_PHASES, C.ENTRY_PHASE_LABEL)
    self:slider_int("At least this many mobs on me", e, "min_mobs", 0, 40)
    if ui.TreeNode("More conditions###more") then
        self:slider_int("Only at or below health %", e, "max_hp", 1, 100)
        self:slider_int("Mana at least %", e, "min_mana", 0, 100)
        self:slider_int("Endurance at least %", e, "min_end", 0, 100)
        self:slider_int("Wait before firing it again (s)", e, "recast_s", 0, 600)
        self:check("Target the nearest mob first", e, "needs_target")
        if e.kind == "spell" or e.kind == "song" then self:slider_int("Gem (0: whichever holds it)", e, "gem", 0, 14) end
        ui.TreePop()
    end
    return result
end

function M:buffs(P)
    local picked = self:have_picker("##sf_add_buff", "buff", P.buffs)
    if picked then
        if #P.buffs >= C.MAX_ENTRIES then
            self:say("The buff list is full (" .. C.MAX_ENTRIES .. ").", RED)
        else
            local b = config.buff_defaults()
            b.kind, b.name = picked.kind, config.clean_game_name(picked.name)
            P.buffs[#P.buffs + 1] = b
            self:edited()
            self:say("Added " .. b.name .. " to the buffs.")
        end
    end
    ui.SameLine()
    if #P.buffs < C.MAX_ENTRIES and ui.Button("Add a buff by name") then
        P.buffs[#P.buffs + 1] = config.buff_defaults()
        self:edited()
    end
    local remove
    for i, b in ipairs(P.buffs) do
        ui.PushID("buff" .. i)
        local head = string.format("%s (%s)", b.name ~= "" and b.name or "(no name)", C.ENTRY_KIND_LABEL[b.kind] or b.kind)
        if not b.enabled then head = head .. "  (off)" end
        if ui.TreeNode(head .. "###node") then
            self:check("On", b, "enabled")
            ui.SameLine()
            if ui.SmallButton("Remove") then remove = i end
            self:pick("Kind", b, "kind", self.buff_kinds, C.ENTRY_KIND_LABEL)
            self:game_name("Name", b, "name")
            self:name_picker(b)
            if ui.TreeNode("More###more") then
                if b.kind == "spell" or b.kind == "song" then self:slider_int("Gem (0: whichever holds it)", b, "gem", 0, 14) end
                self:game_name("Buff it gives (if named differently)", b, "buff")
                self:check("Target myself first", b, "target_self")
                ui.TreePop()
            end
            ui.TreePop()
        end
        ui.PopID()
    end
    if remove then
        table.remove(P.buffs, remove)
        self:edited()
    end
end

-- The kinds a name picker offers for an entry of `kind`: a spell or song picks from both (the gem
-- tells which it is), the others only their own kind.
local PICK_KINDS = {
    spell = { spell = true, song = true }, song = { spell = true, song = true },
    aa = { aa = true }, disc = { disc = true }, item = { item = true },
}
local KIND_SHORT = { spell = "Spell", song = "Song", aa = "AA", disc = "Disc", item = "Clicky" }

-- "Add from what I have": a list of what the character can use (app.pickers.abilities). `id` keeps
-- two such lists apart; what `listed` already holds is marked. Returns the picked {kind, name}, or nil.
function M:have_picker(label, id, listed)
    local list = self.app.pickers.abilities or {}
    local have = {}
    for _, e in ipairs(listed) do have[e.kind .. "|" .. (e.name or ""):lower()] = true end
    width(260)
    local picked
    if ui.BeginCombo(label, "Add from what I have...") then
        if #list == 0 then grey("Nothing found yet: press Refresh while in the game.") end
        for _, c in ipairs(list) do
            local text = KIND_SHORT[c.kind] .. ": " .. c.name
            if have[c.kind .. "|" .. c.name:lower()] then text = text .. "  (in the list)" end
            if ui.Selectable(text .. "##" .. id .. "_" .. c.kind, false) then picked = c end
        end
        ui.EndCombo()
    end
    return picked
end

-- Fills the name from what the character has; picking a memorized spell or song sets which it is too.
function M:name_picker(e)
    local kinds = PICK_KINDS[e.kind]
    if not kinds then return end
    local list = {}
    for _, c in ipairs(self.app.pickers.abilities or {}) do
        if kinds[c.kind] then list[#list + 1] = c end
    end
    if #list == 0 then return end
    ui.SameLine()
    width(140)
    if ui.BeginCombo("##pick", "pick...") then
        for _, c in ipairs(list) do
            if ui.Selectable(c.name, false) then
                e.kind, e.name = c.kind, config.clean_game_name(c.name)
                self:edited()
            end
        end
        ui.EndCombo()
    end
end

-- ------------------------------------------------------------------ Privacy

function M:privacy_tab()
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
end

return M
