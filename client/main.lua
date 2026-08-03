local RSGCore = exports['rsg-core']:GetCoreObject()

local cached_player_skins = {}
local randommodels = { "mp_male", "mp_female"}

local charPed = nil
local loadScreenCheckState = false

local DataSkin = nil
local cam = nil
local fixedCam = nil
local spawnThread = nil
local selectingChar = true
local hasDispatchedOnPlayerLoaded = false
local hasDispatchedServerOnPlayerLoaded = false
local shopsInitInProgress = false

local function RestoreWeatherSyncAfterLobby()
    if GetResourceState('weathersync') ~= 'started' then return end

    -- In the lobby we force 12:00 via setMyTime(), which disables syncEnabled in weathersync.
    -- When entering the world, you need to explicitly turn the sync back on and re-request the state from the server.
    pcall(function()
        exports.weathersync:setSyncEnabled(true)
    end)
    TriggerServerEvent('weathersync:init')
end

local function ForceInitShops()
    if GetResourceState('rsg-shops') ~= 'started' then
        return false
    end

    local ok = pcall(function()
        TriggerEvent('rsg-shops:client:forceInit')
    end)

    if not ok then
        ok = pcall(function()
            exports['rsg-shops']:ForceInitialize()
        end)
    end

    return ok
end

local function QueueShopsInitRetries()
    if shopsInitInProgress then return end
    shopsInitInProgress = true

    CreateThread(function()
        local delays = { 250, 1200, 2800, 5000 }
        for i = 1, #delays do
            Wait(delays[i])
            if LocalPlayer.state and LocalPlayer.state.isLoggedIn then
                ForceInitShops()
            end
        end
        shopsInitInProgress = false
    end)
end

RegisterNetEvent('RSGCore:Client:OnPlayerLoaded', function()
    hasDispatchedOnPlayerLoaded = true
    QueueShopsInitRetries()
end)

RegisterNetEvent('RSGCore:Client:OnPlayerUnload', function()
    hasDispatchedOnPlayerLoaded = false
    hasDispatchedServerOnPlayerLoaded = false
    shopsInitInProgress = false
end)

CreateThread(function()
    while true do
        Wait(0)
        if NetworkIsSessionStarted() then
            Wait(500)
            TriggerEvent('rsg-multicharacter:client:chooseChar')
            return
        end
    end
end)

local scenePed = (Config.Scene and Config.Scene.ped) or vec4(-1595.78, -1415.27, 81.96, 235.59)
local sceneCam = (Config.Scene and Config.Scene.camera) or vec4(-1590.20, -1417.80, 81.44, 63.58)
local sceneWaitScenario = (Config.Scene and Config.Scene.waitScenario) or 'WORLD_HUMAN_STAND_WAITING'

local function setMulticharLobbyHudSuppress(active)
    LocalPlayer.state:set('inMulticharLobby', active and true or false, false)
end

local function SnapPreviewPedToScene(ped)
    if not ped or not DoesEntityExist(ped) then return end

    RequestCollisionAtCoord(scenePed.x, scenePed.y, scenePed.z)
    local deadline = GetGameTimer() + 2000
    while not HasCollisionLoadedAroundEntity(ped) and GetGameTimer() < deadline do
        Wait(0)
    end

    local snapGround = not (Config.Scene and Config.Scene.snapPedToGround == false)
    if snapGround then
        --Small margin in Z + forced "put on the ground":
        --removes the primary case when the legs fail during the first creation of the preview ped.
        SetEntityCoordsNoOffset(ped, scenePed.x, scenePed.y, scenePed.z - 0.12, false, false, false)
        PlaceEntityOnGroundProperly(ped, false)
    else
        SetEntityCoordsNoOffset(ped, scenePed.x, scenePed.y, scenePed.z, false, false, false)
    end
    SetEntityHeading(ped, scenePed.w)
    FreezeEntityPosition(ped, true)
end

local function ApplyPreviewPedWaitingAnimation(ped)
    if not ped or not DoesEntityExist(ped) then return end
    if not sceneWaitScenario or sceneWaitScenario == '' then return end
    ClearPedTasksImmediately(ped)
    TaskStartScenarioInPlace(ped, joaat(sceneWaitScenario), -1, true)
    SetPedKeepTask(ped, true)
end

local function loadModel(model)
    RequestModel(model)
    while not HasModelLoaded(model) do
        Wait(0)
    end
end

local function cleanPed(ped)
    if DoesEntityExist(ped) then
        local model = IsPedMale(ped) and 'mp_male' or 'mp_female'
        SetEntityAsMissionEntity(ped, true, true)
        DeleteEntity(ped)
        SetModelAsNoLongerNeeded(model)
        charPed = nil
    end
end

local function baseModel(sex)
    local partsBody = (sex == 'mp_male') and {
        {0x158cb7f2, true}, --head
        {361562633, true},  --hair
        {62321923, true},   --hand
        {3550965899, true}, --legs
        {612262189, true},  --Eye
        {319152566, true},
        {0x2CD2CB71, true}, -- shirt
        {0x151EAB71, true}, -- bots
        {0x1A6D27DD, true}  -- pants
    } or {
        {0x1E6FDDFB, true}, -- head
        {272798698, true},  -- hair
        {869083847, true},  -- Eye
        {736263364, true},  -- hand
        {0x193FCEC4, true}, -- shirt
        {0x285F3566, true}, -- pants
        {0x134D7E03, true}  -- bots
    }
    for _, part in ipairs(partsBody) do
        if charPed and DoesEntityExist(charPed) then
            ApplyShopItemToPed(charPed, part[1], part[2], true, true)
        end
    end
end

local function initializePedModel(appearanceData, coords, heading)
    if spawnThread then TerminateThread(spawnThread) end
    spawnThread = CreateThread(function()
        local modelName
        local modelHash
        local skinTable, clothesTable
        if appearanceData and appearanceData.skin then
            DataSkin = appearanceData.skin
            modelName = (tonumber(appearanceData.skin.sex) == 1) and "mp_male" or "mp_female"
            skinTable = appearanceData.skin
            clothesTable = appearanceData.clothes or {}
        else
            modelName = randommodels[math.random(#randommodels)]
        end
        modelHash = joaat(modelName)

        loadModel(modelHash)
        charPed = CreatePed(modelHash, coords.x, coords.y, coords.z, heading, false, false)

        SetEntityCoordsNoOffset(charPed, coords.x, coords.y, coords.z, false, false, false)
        FreezeEntityPosition(charPed, true)
        SetEntityInvincible(charPed, true)
        SetEntityCanBeDamaged(charPed, false)
        SetPedCanRagdoll(charPed, false)
        SetEntityCollision(charPed, false, false)
        SetBlockingOfNonTemporaryEvents(charPed, true)
        SetEntityAlpha(charPed, 0, false)

        while not IsPedReadyToRender(charPed) do Wait(1) end

        if skinTable then
            exports['rsg-appearance']:ApplySkinMultiChar(skinTable, charPed, clothesTable)
        else
            baseModel(modelName)
        end
        SnapPreviewPedToScene(charPed)
        ApplyPreviewPedWaitingAnimation(charPed)
        for alpha = 0, 255, 32 do
            if not DoesEntityExist(charPed) then break end
            SetEntityAlpha(charPed, alpha, false)
            Wait(14)
        end
        if DoesEntityExist(charPed) then
            SetEntityAlpha(charPed, 255, false)
            SnapPreviewPedToScene(charPed)
            ApplyPreviewPedWaitingAnimation(charPed)
        end
        Wait(50)
    end)
end

local function GetDesiredModelHashFromAppearance(appearance)
    if not appearance or not appearance.skin then return nil end
    local sex = tonumber(appearance.skin.sex)
    local modelName = (sex == 1) and "mp_male" or "mp_female"
    return joaat(modelName)
end

local function skyCam(bool)
    exports.weathersync:setMyTime(12, 0, 0, 0, true) -- Всегда день в лобби
    if bool then
        DoScreenFadeIn(1000)
        SetTimecycleModifier('hud_def_blur')
        SetTimecycleModifierStrength(1.0)
        cam = CreateCam("DEFAULT_SCRIPTED_CAMERA")
        SetCamCoord(cam, sceneCam.x, sceneCam.y, sceneCam.z + 0.35)
        SetCamRot(cam, -15.0, 0.0, sceneCam.w - 35.0)
        SetCamFov(cam, 24.0)
        SetCamActive(cam, true)
        fixedCam = CreateCam("DEFAULT_SCRIPTED_CAMERA")
        SetCamCoord(fixedCam, sceneCam.x, sceneCam.y, sceneCam.z - 0.25)
        SetCamRot(fixedCam, -12.0, 0, sceneCam.w)
        SetCamFov(fixedCam, 22.0)
        SetCamActive(fixedCam, true)
        SetCamActiveWithInterp(fixedCam, cam, 1200, true, true)
        RenderScriptCams(true, false, 1, true, true)
        Wait(1300)
        if cam and DoesCamExist(cam) then DestroyCam(cam) end
        if fixedCam and DoesCamExist(fixedCam) and charPed and DoesEntityExist(charPed) then
            PointCamAtEntity(fixedCam, charPed, 0.0, 0.0, 0.32, true)
        elseif fixedCam and DoesCamExist(fixedCam) then
            PointCamAtCoord(fixedCam, scenePed.x, scenePed.y, scenePed.z + 0.32)
        end
    else
        SetTimecycleModifier('default')
        if cam and DoesCamExist(cam) then
            SetCamActive(cam, false)
            DestroyCam(cam, true)
        end
        cam = nil
        RenderScriptCams(false, false, 1, true, true)
        FreezeEntityPosition(PlayerPedId(), false)
        RestoreWeatherSyncAfterLobby()
    end
end

-- Handlers

AddEventHandler('onResourceStop', function(resource)
    if (GetCurrentResourceName() ~= resource) then return end
    setMulticharLobbyHudSuppress(false)
    selectingChar = false
    SetTimecycleModifier('default')
    DestroyAllCams(true)
    RenderScriptCams(false, false, 0, true, false)
    cam = nil
    fixedCam = nil
    FreezeEntityPosition(PlayerPedId(), false)
    cleanPed(charPed)
    DataSkin = nil
    SetNuiFocus(false, false)
    SendNUIMessage({ action = "ui", toggle = false })
end)

local function openCharMenu(bool)
    RSGCore.Functions.TriggerCallback("rsg-multicharacter:server:GetNumberOfCharacters", function(result)
        LocalPlayer.state:set('bln_notify_blocked', bool and true or false, false)
        SetNuiFocus(bool, bool)
        SendNUIMessage({
            action = "ui",
            toggle = bool,
            nChar = result,
        })
        skyCam(bool)
        Wait(100)
        if not loadScreenCheckState then
            ShutdownLoadingScreenNui()
            loadScreenCheckState = true
        end
    end)
end

RegisterNetEvent('rsg-multicharacter:client:closeNUI', function()
    LocalPlayer.state:set('bln_notify_blocked', false, false)
    cleanPed(charPed)
    SetNuiFocus(false, false)
end)

RegisterNetEvent('rsg-multicharacter:client:chooseChar', function()
    selectingChar = true
    setMulticharLobbyHudSuppress(true)
    TriggerServerEvent('rsg-multicharacter:server:enterLobbyBucket')
    SetEntityVisible(PlayerPedId(), false, false)
    SetNuiFocus(false, false)
    DoScreenFadeOut(10)
    Wait(1000)
    GetInteriorAtCoords(scenePed.x, scenePed.y, scenePed.z, scenePed.w)
    FreezeEntityPosition(PlayerPedId(), true)
    SetEntityCoords(PlayerPedId(), scenePed.x, scenePed.y, scenePed.z - 0.33)
    SetEntityHeading(PlayerPedId(), scenePed.w)
    Wait(900)
    ShutdownLoadingScreen()
    ShutdownLoadingScreenNui()
    Wait(10)
    -- We show the “blank” right away so that the camera is aligned before clicking on the slot.
    DataSkin = nil
    initializePedModel(nil, vector3(scenePed.x, scenePed.y, scenePed.z - 0.33), scenePed.w)
    openCharMenu(true)
    while selectingChar do
        Wait(1)
        local coords = GetEntityCoords(PlayerPedId())
        DrawLightWithRange(coords.x, coords.y , coords.z + 1.0 , 255, 255, 255, 5.5, 50.0)
        NetworkClockTimeOverride(12, 0, 0, 0, true)
        SetClockTime(12, 0, 0)
        if fixedCam and DoesCamExist(fixedCam) and charPed and DoesEntityExist(charPed) then
            PointCamAtEntity(fixedCam, charPed, 0.0, 0.0, 0.32, true)
        elseif fixedCam and DoesCamExist(fixedCam) then
            PointCamAtCoord(fixedCam, scenePed.x, scenePed.y, scenePed.z + 0.32)
        end
    end
end)

-- NUI
RegisterNUICallback('cDataPed', function(data, cb) -- Visually seeing the char
    local cData = data.cData
    local targetCoords = vector3(scenePed.x, scenePed.y, scenePed.z - 0.33)

    if cData ~= nil then
        local function applyAppearanceOnCurrentPed(appearance)
            local desiredModel = GetDesiredModelHashFromAppearance(appearance)
            local currentModel = (charPed and DoesEntityExist(charPed)) and GetEntityModel(charPed) or nil
            local mustRecreatePed = (not charPed) or (not DoesEntityExist(charPed)) or (desiredModel and currentModel ~= desiredModel)

            if mustRecreatePed then
                cleanPed(charPed)
                initializePedModel(appearance, targetCoords, scenePed.w)
                cb('ok')
                return
            end

            local skin = appearance and appearance.skin or nil
            local clothes = appearance and appearance.clothes or {}
            if skin then
                DataSkin = skin
                exports['rsg-appearance']:ApplySkinMultiChar(skin, charPed, clothes)
            else
                DataSkin = nil
            end
            SnapPreviewPedToScene(charPed)
            cb('ok')
        end

        if cached_player_skins[cData.citizenid] then
            applyAppearanceOnCurrentPed(cached_player_skins[cData.citizenid])
        else
            RSGCore.Functions.TriggerCallback('rsg-multicharacter:server:getAppearance', function(appearance)
                cached_player_skins[cData.citizenid] = appearance
                applyAppearanceOnCurrentPed(appearance)
            end, cData.citizenid)
        end
    else
        DataSkin = nil
        if not charPed or not DoesEntityExist(charPed) then
            initializePedModel(nil, targetCoords, scenePed.w)
        else
            SnapPreviewPedToScene(charPed)
        end
        cb('ok')
    end
end)

RegisterNUICallback('closeUI', function(data, cb)
    DoScreenFadeOut(10)
    openCharMenu(false)
    TriggerServerEvent('rsg-multicharacter:server:loadUserData', data)
    cleanPed(charPed)
    cb('ok')
end)

RegisterNUICallback('disconnectButton', function(data, cb)
    cleanPed(charPed)
    TriggerServerEvent('rsg-multicharacter:server:disconnect')
    cb('ok')
end)

RegisterNUICallback('selectCharacter', function(data, cb)
    selectingChar = false
    local cData = data.cData
    DoScreenFadeOut(10)
    -- skindata=true only when the slot has no skin (new/empty template) -> open creator.
    local needCreator = (DataSkin == nil)
    TriggerServerEvent('rsg-multicharacter:server:loadUserData', cData, needCreator)
    openCharMenu(false)
    cleanPed(charPed)
    cb('ok')
end)

RegisterNetEvent('rsg-multicharacter:client:enterWorld', function()
    setMulticharLobbyHudSuppress(false)
    -- Safety: if somewhere an event did not go through from the server, we dispatch it locally once.
    if not hasDispatchedOnPlayerLoaded then
        hasDispatchedOnPlayerLoaded = true
        TriggerEvent('RSGCore:Client:OnPlayerLoaded')
    end
    if not hasDispatchedServerOnPlayerLoaded then
        hasDispatchedServerOnPlayerLoaded = true
        TriggerServerEvent('RSGCore:Server:OnPlayerLoaded')
    end

    LocalPlayer.state:set('bln_notify_blocked', false, false)

    local ped = PlayerPedId()

    SetEntityVisible(ped, true, false)
    FreezeEntityPosition(ped, false)
    SetEntityInvincible(ped, false)
    NetworkSetEntityInvisibleToNetwork(ped, false)

    -- Loading the appearance without depending on rsg-spawn.
    TriggerServerEvent('rsg-appearance:server:LoadSkin')
    Wait(400)
    TriggerServerEvent('rsg-appearance:server:LoadClothes', 1)

    -- We strictly apply LastPosition from PlayerData.
    local pd = RSGCore.Functions.GetPlayerData()
    local pos = pd and pd.position or nil
    if pos and pos.x and pos.y and pos.z then
        local x, y, z = tonumber(pos.x), tonumber(pos.y), tonumber(pos.z)
        local w = tonumber(pos.w) or tonumber(pos.h) or GetEntityHeading(ped)
        if x and y and z then
            SetEntityCoordsNoOffset(ped, x + 0.0, y + 0.0, z + 0.0, false, false, false)
            SetEntityHeading(ped, w + 0.0)
            TriggerServerEvent('rsg-core:server:reportClientPosition', { x = x, y = y, z = z, w = w })
        end
    end

    RestoreWeatherSyncAfterLobby()
    DoScreenFadeIn(450)
    -- We leave this signal for resources that are waiting for “the character has appeared.”
    TriggerEvent('rsg-spawn:client:spawned')
    -- We request init again after spawned so as not to lose the race in the order of events.
    CreateThread(function()
        Wait(350)
        RestoreWeatherSyncAfterLobby()
    end)
    QueueShopsInitRetries()
end)

RegisterNUICallback('setupCharacters', function(data, cb) -- Present char info
    RSGCore.Functions.TriggerCallback("rsg-multicharacter:server:setupCharacters", function(result)
        cached_player_skins = {}
        SendNUIMessage({
            action = "setupCharacters",
            characters = result
        })
    end)
    cb('ok')
end)

RegisterNUICallback('removeBlur', function(data, cb)
    SetTimecycleModifier('default')
    cb('ok')
end)

RegisterNUICallback('createNewCharacter', function(data, cb) -- Creating a char
    local cData = data
    selectingChar = false
    DoScreenFadeOut(150)
    local sex = cData.gender == 1 and `mp_male` or `mp_female`
    Wait(200)
    openCharMenu(false)
    setMulticharLobbyHudSuppress(false)
    DestroyAllCams(true)
    cleanPed(charPed)
    DoScreenFadeIn(1000)
    FreezeEntityPosition(PlayerPedId(), false)
    TriggerEvent('rsg-appearance:client:OpenCreator', data)
    Wait(500)
    cb('ok')
end)

RegisterNUICallback('removeCharacter', function(data, cb) -- Removing a char
    TriggerServerEvent('rsg-multicharacter:server:deleteCharacter', data.citizenid)
    Wait(200)
    RSGCore.Functions.TriggerCallback("rsg-multicharacter:server:setupCharacters", function(result)
        SendNUIMessage({ action = "setupCharacters", characters = result })
    end)
    TriggerEvent('rsg-multicharacter:client:chooseChar')
    cb('ok')
end)

-- unstick player from start location
CreateThread(function()
    if LocalPlayer.state['isLoggedIn'] then
        exports['rsg-core']:createPrompt('unstick', vector3(scenePed.x + 0.6, scenePed.y + 0.2, scenePed.z), RSGCore.Shared.Keybinds['J'], 'Освободить персонажа', {
            type = 'client',
            event = 'rsg-multicharacter:client:unstick',
        })
    end
end)

RegisterNetEvent('rsg-multicharacter:client:unstick', function()
    SetEntityCoordsNoOffset(cache.ped, vector3(scenePed.x, scenePed.y, scenePed.z), true, true, true)
    FreezeEntityPosition(cache.ped, false)
end)

-- Editor/spawn without enterWorld: remove HUD suppression after actually appearing in the world.
AddEventHandler('rsg-spawn:client:spawned', function()
    if LocalPlayer.state.inMulticharLobby then
        setMulticharLobbyHudSuppress(false)
    end
end)
