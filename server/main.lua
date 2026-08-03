local RSGCore = exports['rsg-core']:GetCoreObject()

-- Functions
-- local identifierUsed = GetConvar('es_identifierUsed', 'steam')
local hasDonePreloading = {}
local discordRolesCache = {}

AddEventHandler('RSGCore:Server:PlayerLoaded', function(Player)
    Wait(1000) -- 1 second should be enough to do the preloading in other resources
    hasDonePreloading[Player.PlayerData.source] = true
end)

AddEventHandler('playerDropped', function()
    local src = source
    discordRolesCache[src] = nil
end)

AddEventHandler('RSGCore:Server:OnPlayerUnload', function(src)
    hasDonePreloading[src] = false
    discordRolesCache[src] = nil
end)

-- generate horseid
local function GenerateHorseid()
    local UniqueFound = false
    local horseid = nil
    while not UniqueFound do
        horseid = tostring(RSGCore.Shared.RandomStr(3) .. RSGCore.Shared.RandomInt(3)):upper()
        local result = MySQL.prepare.await('SELECT COUNT(*) as count FROM player_horses WHERE horseid = ?', { horseid })
        if result == 0 then
            UniqueFound = true
        end
    end
    return horseid
end
-- Functions

-- give starter items
local function GiveStarterItems(source)
    local Player = RSGCore.Functions.GetPlayer(source)
    for k, v in pairs(RSGCore.Shared.StarterItems) do
        Player.Functions.AddItem(v.item, v.amount)
    end
    if Config.StarterHorse then
        local horseid = GenerateHorseid()
        local horsesex = {'male', 'female'}
        local randomSex = math.random(1, #horsesex)
        local randomHorseSex = horsesex[randomSex]
        MySQL.insert('INSERT INTO player_horses(stable, citizenid, horseid, name, horse, gender, active, born) VALUES(@stable, @citizenid, @horseid, @name, @horse, @gender, @active, @born)', {
            ['@stable'] = Config.StarterHorseStable,
            ['@citizenid'] = Player.PlayerData.citizenid,
            ['@horseid'] = horseid,
            ['@name'] = Config.StarterHorseName,
            ['@horse'] = Config.StarterHorseModel,
            ['@gender'] = randomHorseSex,
            ['@active'] = true,
            ['@born'] = os.time()
        })
    end
end

RegisterNetEvent('rsg-multicharacter:server:disconnect', function()
    local src = source
    DropPlayer(src, "You have disconnected from the server.")
end)

RegisterNetEvent('rsg-multicharacter:server:enterLobbyBucket', function()
    local src = source
    local base = tonumber(Config.LobbyBucketBase) or 70000
    SetPlayerRoutingBucket(src, base + src)
end)

RegisterNetEvent('rsg-multicharacter:server:loadUserData', function(cData, skindata)
    local src = source
    if RSGCore.Player.Login(src, cData.citizenid) then
        print('^2[rsg-core]^7 '..GetPlayerName(src)..' (Citizen ID: '..cData.citizenid..') has succesfully loaded!')
        repeat
            Wait(10)
        until hasDonePreloading[src]
        RSGCore.Commands.Refresh(src)
        TriggerClientEvent("rsg-multicharacter:client:closeNUI", src)
        SetPlayerRoutingBucket(src, 0)
        --In a custom flow without rsg-spawn, this event does not come automatically.
        --It initializes rsg-hud, rsg-shops, reveal map and other client resources.
        TriggerClientEvent('RSGCore:Client:OnPlayerLoaded', src)
        if not skindata then
            -- Without rsg-spawn: entering the world directly, then restoring LastPosition.
            TriggerClientEvent('rsg-multicharacter:client:enterWorld', src)
        else
            TriggerClientEvent('rsg-appearance:client:OpenCreator', src, false, true)
        end
        TriggerEvent('rsg-log:server:CreateLog', 'joinleave', 'Player Joined Server', 'green', '**' .. GetPlayerName(src) .. '** joined the server..')
    end
end)

RegisterNetEvent('rsg-multicharacter:server:createCharacter', function(data)
    local newData = {}
    local src = source

    if GetResourceState('rsg-appearance') == 'started' then
        local ok, err = exports['rsg-appearance']:ValidateCharacterName(data.firstname, data.lastname)
        if not ok then
            TriggerClientEvent('ox_lib:notify', src, {
                title = 'Error',
                description = err or 'You cannot use this name',
                type = 'error',
            })
            return
        end
    end

    newData.cid = data.cid
    newData.charinfo = data
    if RSGCore.Player.Login(src, false, newData) then
        repeat
            Wait(10)
        until hasDonePreloading[src]
        RSGCore.ShowSuccess(GetCurrentResourceName(), GetPlayerName(src)..' has succesfully loaded!')
        RSGCore.Commands.Refresh(src)
        GiveStarterItems(src)
    end
end)

RegisterNetEvent('rsg-multicharacter:server:deleteCharacter', function(citizenid)
    local src = source
    MySQL.update('DELETE FROM playerskins WHERE citizenid = ?', {citizenid})
    RSGCore.Player.DeleteCharacter(src, citizenid)
end)

-- Callbacks

RSGCore.Functions.CreateCallback("rsg-multicharacter:server:setupCharacters", function(source, cb)
    local src = source
    local license = RSGCore.Functions.GetIdentifier(src, 'license')
    local plyChars = {}
    MySQL.Async.fetchAll('SELECT * FROM players WHERE license = @license', {['@license'] = license}, function(result)
        for i = 1, (#result), 1 do
            result[i].charinfo = json.decode(result[i].charinfo)
            result[i].money = json.decode(result[i].money)
            result[i].job = json.decode(result[i].job)
            plyChars[#plyChars+1] = result[i]
        end
        cb(plyChars)
    end)
end)

RSGCore.Functions.CreateCallback("rsg-multicharacter:server:GetNumberOfCharacters", function(source, cb)
    local src = source
    local function getDiscordSnowflake()
        local raw = RSGCore.Functions.GetIdentifier(src, 'discord')
        if not raw or raw == '' then return nil end
        return raw:gsub('^discord:', '')
    end

    local function normalizeRoleId(v)
        if not v then return nil end
        local s = tostring(v)
        if s == '' then return nil end
        return s
    end

    local function computeSlotsFromRoles(roleIds)
        local slots = tonumber(Config.DefaultNumberOfCharacters) or 1
        if slots < 1 then slots = 1 end
        if type(Config.DiscordSlotRoles) ~= 'table' then
            return math.floor(slots)
        end

        local roleSet = {}
        for _, rid in ipairs(roleIds or {}) do
            roleSet[tostring(rid)] = true
        end

        for _, rule in ipairs(Config.DiscordSlotRoles) do
            local roleId = normalizeRoleId(rule.roleId)
            local ruleSlots = tonumber(rule.slots) or slots
            if roleId and roleSet[roleId] and ruleSlots > slots then
                slots = ruleSlots
            end
        end

        if slots < 1 then slots = 1 end
        if slots > 5 then slots = 5 end
        return math.floor(slots)
    end

    local discordCfg = Config.Discord or {}
    local enabled = discordCfg.enabled == true
        and tostring(discordCfg.guildId or '') ~= ''
        and tostring(discordCfg.botToken or '') ~= ''

    if not enabled then
        cb(math.floor(tonumber(Config.DefaultNumberOfCharacters) or 1))
        return
    end

    local now = os.time()
    local cacheSeconds = math.max(10, tonumber(discordCfg.cacheSeconds) or 180)
    local cached = discordRolesCache[src]
    if cached and cached.expiresAt and cached.expiresAt > now then
        cb(computeSlotsFromRoles(cached.roles or {}))
        return
    end

    local snowflake = getDiscordSnowflake()
    if not snowflake then
        cb(math.floor(tonumber(Config.DefaultNumberOfCharacters) or 1))
        return
    end

    local endpoint = ('https://discord.com/api/v10/guilds/%s/members/%s'):format(
        tostring(discordCfg.guildId),
        tostring(snowflake)
    )

    PerformHttpRequest(endpoint, function(code, body)
        local roles = {}
        if code == 200 and body and body ~= '' then
            local ok, payload = pcall(json.decode, body)
            if ok and payload and type(payload.roles) == 'table' then
                roles = payload.roles
            end
        end

        discordRolesCache[src] = {
            roles = roles,
            expiresAt = now + cacheSeconds,
        }
        cb(computeSlotsFromRoles(roles))
    end, 'GET', '', {
        ['Content-Type'] = 'application/json',
        ['Authorization'] = 'Bot ' .. tostring(discordCfg.botToken),
    })
end)

RSGCore.Functions.CreateCallback("rsg-multicharacter:server:getAppearance", function(source, cb, citizenid)
    MySQL.Async.fetchAll('SELECT * FROM playerskins WHERE citizenid = ?', { citizenid}, function(result)
        if result ~= nil and #result > 0 then
            local skinData = json.decode(result[1].skin)
            local clothesData = json.decode(result[1].clothes)
            result[1].skin = skinData
            result[1].clothes = clothesData
            cb(result[1])
        else
            cb(nil)
        end
    end)
end)

RSGCore.Commands.Add("logout", "Logout of Character (Admin Only)", {}, false, function(source)
    local src = source
    RSGCore.Player.Logout(src)
    TriggerClientEvent('rsg-multicharacter:client:chooseChar', src)
end, 'admin')

RSGCore.Commands.Add("closeNUI", "Close Multi NUI", {}, false, function(source)
    local src = source
    TriggerClientEvent('rsg-multicharacter:client:closeNUI', src)
end, 'user')
