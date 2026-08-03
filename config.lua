Config = {}

Config.StarterHorse = true
Config.StarterHorseModel = 'a_c_horse_mp_mangy_backup'
Config.StarterHorseStable = 'valentine'
Config.StarterHorseName = 'Starter Horse'

-- =========================
-- Character slots
-- =========================
-- Regular player: 1 slot.
Config.DefaultNumberOfCharacters = 5

-- Discord roles that expand the number of slots.
-- Priority over the largest number of slots.
Config.DiscordSlotRoles = {
--    { roleId = '12423523623723623523', slots = 5 },
}

-- Discord API (the bot must have read access to server members).
Config.Discord = {
    enabled = false,
    guildId = 'Discord ID',
    botToken = 'BOT TOKEN',
    cacheSeconds = 180,
}

-- =========================
-- Character selection scene
-- =========================
Config.Scene = {
    -- Character (we don’t touch the camera -the angle is as configured in the camera).
    ped = vec4(2579.51, -1200.45, 53.97, 193.89),
    camera = vec4(2586.76, -1204.61, 53.38, 63.58), -- x,y,z,heading
    -- Lean with your back (wall); without being tied to the ground -so as not to knock Z into position.
    waitScenario = 'WORLD_HUMAN_LEAN_BACK_WALL_NO_PROPS',
    snapPedToGround = false,
}

-- Private dimension before entering the world
Config.LobbyBucketBase = 70000