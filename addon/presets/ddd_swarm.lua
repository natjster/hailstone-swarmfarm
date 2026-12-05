-- The "DDD-Swarm" sample profile: a bard-style open-area farm that gathers a pack, then burns it
-- down with Denon's Desperate Dirge (Umbral Plains was its first home, but nothing here is tied to
-- one zone). Every entry is looked up on the character when it would fire: an entry the character
-- does not have shows "not found" on the Kill Rotation tab and is skipped, never sent blindly.
-- Edit it in game; it is only a starting point. Data only.

return {
    name = "DDD-Swarm",
    notes = "Sample: pull 8, settle at the start point, burn with Denon's Desperate Dirge.",
    pull = {
        target_count = 8,
        hard_cap = 14,
        leash = "camp",
        radius = 300,
        zradius = 60,
        approach = 15,
        aggro_wait_s = 3,
        give_up_s = 40,
        early_burn_hp = 60,
        skip_named = true,
        skip_near_players = true,
        player_radius = 100,
        pet = "hold",
    },
    gather = { at = "camp", settle_s = 8, stack_radius = 30, stacked_pct = 80 },
    burn = { mode = "rotation", melee = false, action_gap = 0.3 },
    buffs = {
        { kind = "song", name = "Selo's Accelerating Chorus" },
    },
    rotation = {
        { kind = "aa", name = "Puretone", phase = "pre_burn", min_mobs = 3 },
        { kind = "item", name = "Shadowsong Cloak", phase = "pre_burn", min_mobs = 3 },
        { kind = "aa", name = "Doppelganger", phase = "burn", min_mobs = 4 },
        { kind = "aa", name = "Improved Twincast", phase = "burn", min_mobs = 4 },
        { kind = "song", name = "Denon's Desperate Dirge", phase = "burn", min_mobs = 1 },
        { kind = "aa", name = "Divine Aura", phase = "emergency", min_mobs = 0 },
    },
    loot = { settle_s = 3, free_slots_min = 3 },
    recover = { sit = true, med_hp = 50, med_mana = 40, med_end = 30, resume_hp = 90, resume_mana = 85,
        resume_end = 80, rescan_s = 20 },
    safety = { emergency_hp = 35, halt_on_zone_change = true },
}
