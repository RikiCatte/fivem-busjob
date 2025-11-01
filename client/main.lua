local Framework = exports["busjob"]:GetFramework()
local Core = Framework.Init()

local BusJob = {
    active = false,
    missionId = nil,
    missionName = nil,
    vehicle = nil,
    route = nil,
    currentStop = 0,
    totalStops = 0,
    passengers = 0,
    maxPassengers = 0,
    blips = {},
    checkpoints = {},
    reward = 0,
    xp = 0,
    waitingPeds = {},
    loadingPeds = false,
    activePeds = {},
    exitTime = 0,
    exitWarning = false,
    stopTimer = nil,
    stopTimeMax = nil,
    stopTimeLeft = nil,
    stopTimerActive = false,
    timerThreadRunning = false,
    lastUnloadTime = 0,
}

-- helper: calcola il tempo tra due fermate e aggiorna BusJob.stopTimeMax/Left
local function RecalculateTimeBetweenStops(fromIndex, toIndex, avgSpeed, bonus)
    local currStop = Config.Stops[BusJob.route] and Config.Stops[BusJob.route][fromIndex]
    local nextStop = Config.Stops[BusJob.route] and Config.Stops[BusJob.route][toIndex]

    if not currStop or not nextStop then
        return
    end

    local currVec = GetStopWorldCoords(currStop)
    local nextVec = GetStopWorldCoords(nextStop)
    if not currVec or not nextVec then
        return
    end

    local dist = #(currVec - nextVec)
    avgSpeed = avgSpeed or 5
    bonus = bonus or 20
    BusJob.stopTimeMax = math.floor(dist / avgSpeed + bonus)
    BusJob.stopTimeLeft = BusJob.stopTimeMax
end

-- helper: calcola il tempo tra due coordinate (es. deposito -> prima fermata)
local function RecalculateTimeBetweenCoords(fromVec, toVec, avgSpeed, bonus)
    if not fromVec or not toVec then
        return
    end
    local dist = #(fromVec - toVec)
    avgSpeed = avgSpeed or 5
    bonus = bonus or 20
    BusJob.stopTimeMax = math.floor(dist / avgSpeed + bonus)
    BusJob.stopTimeLeft = BusJob.stopTimeMax
end

-- helper: controlla che nella tabella lingua esista una stringa non vuota per la chiave
local function hasNonEmptyTranslation(key)
    local lang = Config and Config.Language
    local v = lang and lang[key]
    return type(v) == "string" and v ~= ""
end

-- mostra una notifica con titolo/descrizione opzionali, tipo, durata e suono opzionale (non legato a lib.notify)
local function NotifyWithOptionalSound(params)
    if not params then
        return
    end

    local title = params.title or ""
    local desc = params.desc or ""
    local ntype = params.ntype or "inform"
    local duration = params.duration or 6000
    local audioFile = params.fileName

    if ntype ~= "inform" and ntype ~= "error" and ntype ~= "success" and ntype ~= "warning" then
        ntype = "inform"
    end

    if lib and lib.notify then
        lib.notify({
            title = title ~= "" and title or nil,
            description = desc ~= "" and desc or nil,
            type = ntype,
            duration = duration,
        })

        if audioFile and type(audioFile) == "string" and audioFile ~= "" then
            SendNUIMessage({ type = "playSound", fileName = audioFile })
        end
        return
    end

    if title ~= "" and desc ~= "" then
        Framework.Notify(("%s: %s"):format(title, desc))
    elseif desc ~= "" then
        Framework.Notify(desc)
    elseif title ~= "" then
        Framework.Notify(title)
    end
end

-- Helper: mostra notifiche basate su chiavi di lingua (riduce ripetizione)
local function PlayLangNotify(titleKey, descKey, soundKeyConfigKey, ntype, duration)
    if not titleKey or not descKey then
        return
    end
    if hasNonEmptyTranslation(titleKey) and hasNonEmptyTranslation(descKey) then
        local title = GetLang(titleKey)
        local desc = GetLang(descKey)
        local soundKey = (Config and Config.Language) and Config.Language[soundKeyConfigKey] or ""
        local params = {
            title = title,
            desc = desc,
            ntype = ntype or "inform",
            duration = duration or 6000,
        }
        if type(soundKey) == "string" and soundKey ~= "" then
            params.fileName = soundKey
        end
        NotifyWithOptionalSound(params)
    end
end

-- Helper: resetta lo stato BusJob
local function ResetBusJob()
    return {
        active = false,
        missionId = nil,
        missionName = nil,
        vehicle = nil,
        route = nil,
        currentStop = 0,
        totalStops = 0,
        passengers = 0,
        maxPassengers = 0,
        vehicleModel = nil,
        vehicleCfg = nil,
        blips = {},
        checkpoints = {},
        reward = 0,
        xp = 0,
        waitingPeds = {},
        loadingPeds = false,
        activePeds = {},
        exitTime = 0,
        exitWarning = false,
        lastUnloadTime = 0,
        satisfaction = 100,
        lastOverspeedPanic = 0,
        stopTimerActive = false,
        timerThreadRunning = false,
        stopTimeMax = nil,
        stopTimeLeft = nil,
    }
end

local function SafeDeleteEntity(ent)
    if ent and DoesEntityExist(ent) then
        SetEntityAsMissionEntity(ent, true, true)
        DeleteEntity(ent)
    end
end

local function ClearWaitingPeds()
    for _, ped in ipairs(BusJob.waitingPeds) do
        if DoesEntityExist(ped) then
            SafeDeleteEntity(ped)
        end
    end
    BusJob.waitingPeds = {}
end

-- funzione wrapper per SendNUIMessage che logga prima/dopo il messaggio per facilitare debug
local function SafeSendNUIMessage(msg)
    if not msg then
        return
    end
    print("[busjob] -> Sending NUI message, type= " .. tostring(msg.type or "(nil)"))
    SendNUIMessage(msg)
    print("[busjob] <- Sent NUI message, type= " .. tostring(msg.type or "(nil)"))
end

local function StartOrResumeStopTimer()
    if BusJob.timerThreadRunning then
        return
    end
    if not BusJob.stopTimerActive or not BusJob.stopTimeLeft or BusJob.stopTimeLeft <= 0 then
        return
    end
    BusJob.timerThreadRunning = true
    Citizen.CreateThread(function()
        while BusJob.active and BusJob.stopTimerActive and BusJob.stopTimeLeft and BusJob.stopTimeLeft > 0 do
            Citizen.Wait(1000)
            BusJob.stopTimeLeft = BusJob.stopTimeLeft - 1
            SendNUIMessage({
                type = "updateTime",
                timeLeft = BusJob.stopTimeLeft,
                timeMax = BusJob.stopTimeMax,
            })
            if BusJob.stopTimeLeft <= 0 then
                BusJob.stopTimerActive = false
                PlayLangNotify("MF_time_expired_title", "MF_time_expired_description", "MF_time_expired_soundEffect", "warning", 6000)
                SendNUIMessage({ type = "hideRouteUI" })
                CleanupMission()
                BusJob.active = false
                break
            end
        end
        BusJob.timerThreadRunning = false
    end)
end

-- esegui lo scarico forzato fino a `toUnload` passeggeri dall'autobus (con iterazione all'indietro sicura).
function ForceUnloadPeds(toUnload)
    if not toUnload or toUnload <= 0 then
        return
    end

    local vehicle = BusJob.vehicle
    if not vehicle or not DoesEntityExist(vehicle) then
        return
    end

    BusJob.lastUnloadTime = GetGameTimer()
    BusJob.loadingPeds = true
    BusJob.stopTimerActive = false
    FreezeEntityPosition(vehicle, true)

    Citizen.CreateThread(function()
        local unloadedCount = 0
        local completed = 0
        local toRemove = {}

        -- iterazione sicura all’indietro
        for i = #BusJob.activePeds, 1, -1 do
            if unloadedCount >= toUnload then
                break
            end

            local pedData = BusJob.activePeds[i]

            if pedData and pedData.ped and DoesEntityExist(pedData.ped) then
                local ped = pedData.ped
                SetBlockingOfNonTemporaryEvents(ped, false)
                ClearPedTasks(ped)
                TaskLeaveVehicle(ped, vehicle, 0)

                table.insert(toRemove, i)
                unloadedCount = unloadedCount + 1
                BusJob.passengers = math.max(0, BusJob.passengers - 1)

                Citizen.SetTimeout(4000, function()
                    if DoesEntityExist(ped) then
                        DeleteEntity(ped)
                    end
                    completed = completed + 1

                    if completed >= unloadedCount then
                        BusJob.loadingPeds = false
                        FreezeEntityPosition(vehicle, false)
                        BusJob.stopTimerActive = true
                        if StartOrResumeStopTimer then
                            StartOrResumeStopTimer()
                        end
                    end
                end)

                Citizen.Wait(1000)
            end
        end

        -- rimuovi dagli attivi in base agli indici raccolti (in ordine già decrescente)
        for idx = 1, #toRemove do
            local remIndex = toRemove[idx]

            if remIndex and BusJob.activePeds[remIndex] then
                table.remove(BusJob.activePeds, remIndex)
            end
        end

        if unloadedCount == 0 then
            BusJob.loadingPeds = false
            FreezeEntityPosition(vehicle, false)
            BusJob.stopTimerActive = true

            if StartOrResumeStopTimer then
                StartOrResumeStopTimer()
            end
        end

        SendNUIMessage({
            type = "updateRoute",
            data = {
                currentStop = BusJob.currentStop,
                totalStops = BusJob.totalStops,
                nextStop = GetStopName(BusJob.route, BusJob.currentStop + 1),
                passengers = BusJob.passengers,
                maxPassengers = BusJob.maxPassengers,
                passengerState = BusJob.satisfaction,
            },
        })
    end)
end

-- spawna `pedCount` ped alla fermata `stop`, ritorna il numero di ped spawnati
function SpawnWaitingPeds(stop, pedCount)
    if not stop then
        return 0
    end
    local pedModels = Config.NPCModels
    if not pedModels or #pedModels == 0 then
        pedModels = { "a_m_y_hipster_01", "a_m_y_hipster_02", "a_f_y_hipster_01", "a_m_y_skater_01", "a_f_y_tourist_01", "a_m_m_tourist_01", "a_f_y_business_01", "a_m_y_business_01", "a_f_m_beach_01" }
    end

    local stopCoords = GetStopWorldCoords(stop)
    local pedSpawnCoords = GetStopPedCoords(stop)

    local spawned = 0

    for i = 1, pedCount do
        local modelName = pedModels[math.random(1, #pedModels)]
        local model = GetHashKey(modelName)

        RequestModel(model)
        local waitStart = GetGameTimer()
        while not HasModelLoaded(model) do
            Citizen.Wait(10)
            if GetGameTimer() - waitStart > 5000 then
                break
            end
        end

        local offset = vec3(math.random(-3, 3) * 0.5, math.random(-3, 3) * 0.5, 0.0)
        local spawnBase = pedSpawnCoords or stopCoords
        if spawnBase then
            local ped = CreatePed(4, model, spawnBase.x + offset.x, spawnBase.y + offset.y, spawnBase.z - 1.0, math.random(0, 359) * 1.0, true, true)
            if DoesEntityExist(ped) then
                SetPedDefaultComponentVariation(ped)
                SetBlockingOfNonTemporaryEvents(ped, true)
                local waitAnims = { "WORLD_HUMAN_STAND_MOBILE", "WORLD_HUMAN_WAITING", "WORLD_HUMAN_SMOKING" }
                TaskStartScenarioInPlace(ped, waitAnims[math.random(1, #waitAnims)], 0, true)
                table.insert(BusJob.waitingPeds, ped)
                spawned = spawned + 1
            end
        end
    end

    if spawned > 0 and stopCoords then
        Framework.Notify(GetLang("stop_waiting", spawned))
        ClearAreaOfVehicles(stopCoords.x, stopCoords.y, stopCoords.z, 20.0, false, false, false, false, false)
    end

    return spawned
end

-- ottieni le coordinate di una fermata, con logica per tettoia e npcCoords
function GetStopWorldCoords(stop)
    if not stop then
        return nil
    end

    -- se la fermata è il capolinea della route corrente, non applichiamo alcun offset
    if BusJob and BusJob.route and BusJob.totalStops and Config and Config.Stops and Config.Stops[BusJob.route] and Config.Stops[BusJob.route][BusJob.totalStops] then
        local lastStop = Config.Stops[BusJob.route][BusJob.totalStops]
        if lastStop and lastStop.coords and stop.coords and lastStop.coords.x == stop.coords.x and lastStop.coords.y == stop.coords.y and lastStop.coords.z == stop.coords.z then
            return vec3(stop.coords.x, stop.coords.y, stop.coords.z)
        end
    end

    -- se tettoia=true metti offset
    if stop.tettoia then
        local off = Config.TettoiaOffset or 5.0
        return GetOffsetFromCoordAndHeadingInWorldCoords(stop.coords.x, stop.coords.y, stop.coords.z, stop.coords.w, 0.0, off, 0.0)
    end

    -- se tettoia!=true ma ci sono npcCoords: posiziona marker/triggher con un offset di 3m
    if stop.npcCoords and stop.npcCoords.x and stop.npcCoords.y and stop.npcCoords.z then
        local off = Config.NPCMarkerOffset or 3.0
        return GetOffsetFromCoordAndHeadingInWorldCoords(stop.npcCoords.x, stop.npcCoords.y, stop.npcCoords.z, stop.coords.w, 0.0, off, 0.0)
    end

    -- default: usa coords normali
    return vec3(stop.coords.x, stop.coords.y, stop.coords.z)
end

-- ottieni le coordinate ped di una fermata, con logica per tettoia e npcCoords
function GetStopPedCoords(stop)
    if not stop then
        return nil
    end

    if stop.npcCoords and stop.npcCoords.x and stop.npcCoords.y and stop.npcCoords.z then
        return vec3(stop.npcCoords.x, stop.npcCoords.y, stop.npcCoords.z)
    end

    if stop.tettoia then
        local off = Config.TettoiaPedOffset or 0.6
        return GetOffsetFromCoordAndHeadingInWorldCoords(stop.coords.x, stop.coords.y, stop.coords.z, stop.coords.w, 0.0, off, 0.0)
    end

    return vec3(stop.coords.x, stop.coords.y, stop.coords.z)
end

RegisterNUICallback("closeUI", function(data, cb)
    SetNuiFocus(false, false)
    cb("ok")
end)

RegisterNUICallback("acceptMission", function(data, cb)
    StartBusMission(data.missionId)
    SetNuiFocus(false, false)
    cb("ok")
end)

function GetLang(key, ...)
    local text = Config.Language[key] or key
    local args = { ... }
    if #args > 0 then
        return string.format(text, table.unpack(args))
    end
    return text
end

RegisterCommand("busui", function()
    if not BusJob.active then
        -- OpenBusJobUI()
    else
        OpenBusJobRouteUI()
    end
end, false)

AddEventHandler("onClientResourceStart", function(resourceName)
    if resourceName ~= GetCurrentResourceName() then
        return
    end
    TriggerServerEvent("busjob:server:creapensiline")
end)

local pensiline = {}
local madonna = GetHashKey("prop_busstop_04")

RegisterNetEvent("busjob:client:creapensiline")
AddEventHandler("busjob:client:creapensiline", function()
    RequestModel(madonna)
    for i, v in pairs(Config.Missions) do
        for j, k in ipairs(Config.Stops[v.stops]) do
            if k.tettoia then
                local obj = CreateObject(madonna, k.coords.x, k.coords.y, k.coords.z - 1.0, false, false, false)
                SetEntityHeading(obj, k.coords.w + 180.0)
                table.insert(pensiline, NetworkGetNetworkIdFromEntity(obj))
            end
        end
    end
    TriggerServerEvent("busjob:server:registrapensiline", pensiline)
end)

local function EnumerateEntities(initFunc, moveFunc, disposeFunc)
    return coroutine.wrap(function()
        local iter, ent = initFunc()
        if not ent or ent == 0 then
            disposeFunc(iter)
            return
        end
        repeat
            coroutine.yield(ent)
            local ok
            ok, ent = moveFunc(iter)
        until not ok
        disposeFunc(iter)
    end)
end

function EnumerateObjects()
    return EnumerateEntities(FindFirstObject, FindNextObject, EndFindObject)
end
AddEventHandler("onResourceStop", function(resourceName)
    if GetCurrentResourceName() ~= resourceName then
        return
    end
    for obj in EnumerateObjects() do
        if GetEntityModel(obj) == madonna then
            SetEntityAsMissionEntity(obj, true, true)
            DeleteObject(obj)
        end
    end
end)

function StartLoadingPassengers()
    if BusJob.loadingPeds then
        return
    end
    BusJob.loadingPeds = true

    Citizen.CreateThread(function()
        BusJob.stopTimerActive = false
        local vehicle = BusJob.vehicle
        FreezeEntityPosition(vehicle, true)

        local nextStopIndex = BusJob.currentStop + 1
        local availableSeats = BusJob.maxPassengers - BusJob.passengers
        local pedsToLoad = math.min(#BusJob.waitingPeds, availableSeats)

        if pedsToLoad > 0 then
            local doorPos = GetOffsetFromEntityInWorldCoords(vehicle, 0.0, 2.0, 0.0)

            for i = 1, pedsToLoad do
                if BusJob.waitingPeds[i] and DoesEntityExist(BusJob.waitingPeds[i]) then
                    local ped = BusJob.waitingPeds[i]

                    ClearPedTasksImmediately(ped)

                    local targetSeat = -1
                    for seat = 0, 15 do
                        if IsVehicleSeatFree(vehicle, seat) then
                            targetSeat = seat
                            break
                        end
                    end

                    if targetSeat ~= -1 then
                        ClearPedTasks(ped)

                        local success = false
                        TaskEnterVehicle(ped, vehicle, -1, targetSeat, 2.0, 1, 0)

                        local startTime = GetGameTimer()
                        local timeout = false

                        while not timeout do
                            Citizen.Wait(500)

                            if IsPedInVehicle(ped, vehicle, false) then
                                success = true
                                break
                            end

                            if GetGameTimer() - startTime > 5000 then
                                timeout = true
                            end
                        end

                        if not success then
                            SetPedIntoVehicle(ped, vehicle, targetSeat)
                        end

                        Citizen.Wait(10)

                        SetBlockingOfNonTemporaryEvents(ped, true)

                        table.insert(BusJob.activePeds, {
                            ped = ped,
                            seat = targetSeat,
                        })

                        BusJob.passengers = BusJob.passengers + 1
                    else
                        DeleteEntity(ped)
                    end
                end
            end

            BusJob.waitingPeds = {}
        end

        FreezeEntityPosition(vehicle, false)

        BusJob.loadingPeds = false
        BusJob.pedsToUnloadNext = 0
        BusJob.canLoadNow = false

        BusJob.currentStop = nextStopIndex
        UpdateNextBlipAndCheckpoint()

        if BusJob.currentStop < BusJob.totalStops then
            RecalculateTimeBetweenStops(BusJob.currentStop, BusJob.currentStop + 1)
            BusJob.stopTimerActive = true
            StartOrResumeStopTimer()
        end

        SendNUIMessage({
            type = "updateRoute",
            data = {
                currentStop = BusJob.currentStop,
                totalStops = BusJob.totalStops,
                nextStop = GetStopName(BusJob.route, BusJob.currentStop + 1),
                passengers = BusJob.passengers,
                maxPassengers = BusJob.maxPassengers,
                passengerState = BusJob.satisfaction,
            },
        })

        if BusJob.currentStop < BusJob.totalStops then
        else
            CompleteMission()
        end
    end)
end

function UnloadPassengers()
    if BusJob.passengers <= 0 or BusJob.loadingPeds then
        return
    end

    BusJob.lastUnloadTime = GetGameTimer()

    local vehicle = BusJob.vehicle
    local speed = GetEntitySpeed(vehicle)
    if speed > 0.5 then
        return
    end

    BusJob.loadingPeds = true

    FreezeEntityPosition(vehicle, true)
    BusJob.stopTimerActive = false

    Citizen.CreateThread(function()
        local doorPos = GetOffsetFromEntityInWorldCoords(vehicle, 0.0, 2.0, 0.0)
        local vehHeading = GetEntityHeading(vehicle)

        local waitingPedsCount = #BusJob.waitingPeds
        local pedsToUnload = 0

        if BusJob.currentStop == BusJob.totalStops or BusJob.currentStop + 1 == BusJob.totalStops then
            pedsToUnload = BusJob.passengers
        else
            pedsToUnload = math.min(waitingPedsCount, math.ceil(BusJob.passengers / 2))

            if BusJob.passengers >= BusJob.maxPassengers and waitingPedsCount == 0 then
                pedsToUnload = math.ceil(BusJob.passengers / 4)
            end
        end

        pedsToUnload = math.max(1, pedsToUnload)

        pedsToUnload = math.min(pedsToUnload, BusJob.passengers)

        local unloadedCount = 0
        local pedsToRemove = {}

        for i, pedData in ipairs(BusJob.activePeds) do
            if unloadedCount < pedsToUnload and DoesEntityExist(pedData.ped) then
                local ped = pedData.ped

                SetBlockingOfNonTemporaryEvents(ped, false)

                ClearPedTasks(ped)
                TaskLeaveVehicle(ped, vehicle, 0)

                table.insert(pedsToRemove, i)
                unloadedCount = unloadedCount + 1

                Citizen.SetTimeout(4000, function()
                    if DoesEntityExist(ped) then
                        local randomOffset = vec3(math.random(-5, 5), math.random(-5, 5), 0.0)

                        local destination = GetEntityCoords(ped) + randomOffset
                        ClearPedTasks(ped)
                        TaskGoStraightToCoord(ped, destination.x, destination.y, destination.z, 1.0, 5000, GetEntityHeading(ped), 0.5)

                        Citizen.SetTimeout(10000, function()
                            DeleteEntity(ped)
                        end)
                    end
                end)

                BusJob.passengers = BusJob.passengers - 1

                SendNUIMessage({
                    type = "updateRoute",
                    data = {
                        currentStop = BusJob.currentStop,
                        totalStops = BusJob.totalStops,
                        nextStop = GetStopName(BusJob.route, BusJob.currentStop + 1),
                        passengers = BusJob.passengers,
                        maxPassengers = BusJob.maxPassengers,
                        passengerState = BusJob.satisfaction,
                    },
                })

                Citizen.Wait(1500)
            end
        end

        for i = #pedsToRemove, 1, -1 do
            local index = pedsToRemove[i]
            if index and BusJob.activePeds[index] then
                table.remove(BusJob.activePeds, index)
            end
        end

        FreezeEntityPosition(vehicle, false)

        BusJob.loadingPeds = false
        BusJob.stopTimerActive = true
    end)
end

function UnloadAllPassengers()
    if BusJob.passengers <= 0 or BusJob.loadingPeds then
        return
    end

    BusJob.lastUnloadTime = GetGameTimer()

    local vehicle = BusJob.vehicle
    local speed = GetEntitySpeed(vehicle)
    if speed > 0.5 then
        return
    end

    BusJob.loadingPeds = true
    FreezeEntityPosition(vehicle, true)
    BusJob.stopTimerActive = false

    Citizen.CreateThread(function()
        local pedsToRemove = {}

        for i, pedData in ipairs(BusJob.activePeds) do
            if DoesEntityExist(pedData.ped) then
                local ped = pedData.ped
                SetBlockingOfNonTemporaryEvents(ped, false)
                ClearPedTasks(ped)
                TaskLeaveVehicle(ped, vehicle, 0)
                table.insert(pedsToRemove, i)

                Citizen.SetTimeout(4000, function()
                    if DoesEntityExist(ped) then
                        local randomOffset = vec3(math.random(-5, 5), math.random(-5, 5), 0.0)
                        local destination = GetEntityCoords(ped) + randomOffset
                        ClearPedTasks(ped)
                        TaskGoStraightToCoord(ped, destination.x, destination.y, destination.z, 1.0, 5000, GetEntityHeading(ped), 0.5)
                        Citizen.SetTimeout(10000, function()
                            DeleteEntity(ped)
                        end)
                    end
                end)

                Citizen.Wait(500)
            end
        end

        BusJob.passengers = 0

        SendNUIMessage({
            type = "updateRoute",
            data = {
                currentStop = BusJob.currentStop,
                totalStops = BusJob.totalStops,
                nextStop = GetStopName(BusJob.route, BusJob.currentStop + 1),
                passengers = BusJob.passengers,
                maxPassengers = BusJob.maxPassengers,
                passengerState = BusJob.satisfaction,
            },
        })

        for i = #pedsToRemove, 1, -1 do
            local index = pedsToRemove[i]
            if index and BusJob.activePeds[index] then
                table.remove(BusJob.activePeds, index)
            end
        end

        FreezeEntityPosition(vehicle, false)
        BusJob.loadingPeds = false
        BusJob.stopTimerActive = true
        if StartOrResumeStopTimer then
            StartOrResumeStopTimer()
        end
    end)
end

function GetPlayerMugshot()
    local ped = PlayerPedId()
    local mugshot = RegisterPedheadshot(ped)

    while not IsPedheadshotReady(mugshot) do
        Citizen.Wait(0)
    end

    local mugshot_txd = GetPedheadshotTxdString(mugshot)

    return mugshot_txd, mugshot
end

function OpenBusJobUI()
    Framework.TriggerCallback("busjob:server:getPlayerData", function(data)
        local level = data.level or 1
        local xp = data.xp or 0

        local nextLevelXp = Config.LevelXP[level + 1] or Config.LevelXP[#Config.LevelXP]

        local completedMissions = data.completedMissions or {}
        local totalEarned = data.totalEarned or 0

        local playerFullName = data.name or GetPlayerName(PlayerId())

        local mugshot_txd, mugshot = GetPlayerMugshot()

        local playerData = {
            level = level,
            xp = xp,
            nextLevelXp = nextLevelXp,
            missions = GetAvailableMissions(level),
            completedMissions = completedMissions,
            totalEarned = totalEarned,
            name = playerFullName,
            mugshot = mugshot_txd,
        }

        SetNuiFocus(true, true)
        SendNUIMessage({
            type = "openUI",
            playerData = playerData,
            config = Config,
        })

        UnregisterPedheadshot(mugshot)
    end)
end

function OpenBusJobRouteUI()
    if BusJob.active then
        local mugshot_txd, mugshot = GetPlayerMugshot()

        SetNuiFocus(true, true)
        SendNUIMessage({
            type = "openRouteUI",
            missionData = {
                name = BusJob.missionName,
                currentStop = BusJob.currentStop,
                totalStops = BusJob.totalStops,
                nextStop = GetStopName(BusJob.route, BusJob.currentStop + 1),
                passengers = BusJob.passengers,
                maxPassengers = BusJob.maxPassengers,
                passengerState = BusJob.satisfaction,
                mugshot = mugshot_txd,
            },
            config = Config,
        })

        UnregisterPedheadshot(mugshot)
    end
end

function GetAvailableMissions(playerLevel)
    local missions = {}

    for _, mission in ipairs(Config.Missions) do
        local missionData = {
            id = mission.id,
            name = mission.name,
            difficulty = mission.difficulty,
            payment = mission.payment,
            xp = mission.xp,
            minLevel = mission.minLevel,
            locked = mission.minLevel > playerLevel,
        }

        table.insert(missions, missionData)
    end

    table.sort(missions, function(a, b)
        if a.locked and not b.locked then
            return false
        elseif not a.locked and b.locked then
            return true
        else
            return a.minLevel < b.minLevel
        end
    end)

    return missions
end

RegisterCommand("stopATAC", function()
    if BusJob.active then
        Framework.Notify("Missione annullata!")
        CleanupMission()
        SendNUIMessage({ type = "hideRouteUI" })
        BusJob = ResetBusJob()
    end
end)

function StartBusMission(missionId)
    if BusJob.active then
        return
    end

    local missionData = nil
    for _, mission in ipairs(Config.Missions) do
        if mission.id == missionId then
            missionData = mission
            break
        end
    end

    if not missionData then
        return
    end

    BusJob = ResetBusJob()
    BusJob.active = true
    BusJob.missionId = missionId
    BusJob.missionName = missionData.name
    BusJob.vehicle = nil
    BusJob.route = missionData.stops
    BusJob.currentStop = 0
    BusJob.totalStops = #Config.Stops[missionData.stops]
    BusJob.passengers = 0

    -- supporta sia la vecchia configurazione numerica che la nuova tabella per modello
    BusJob.vehicleModel = missionData.vehicleModel
    local vcfg = Config.VehicleMaxPassengers and Config.VehicleMaxPassengers[missionData.vehicleModel]
    if type(vcfg) == "table" then
        BusJob.vehicleCfg = vcfg
        BusJob.maxPassengers = vcfg.maxPassengers or 0
    else
        BusJob.vehicleCfg = nil
        BusJob.maxPassengers = vcfg or 0
    end
    BusJob.blips = {}
    BusJob.checkpoints = {}
    BusJob.reward = missionData.payment
    BusJob.xp = missionData.xp

    local vehicleHash = GetHashKey(missionData.vehicleModel)
    RequestModel(vehicleHash)
    while not HasModelLoaded(vehicleHash) do
        Citizen.Wait(0)
    end

    BusJob.vehicle = CreateVehicle(vehicleHash, missionData.vehicleSpawn.x, missionData.vehicleSpawn.y, missionData.vehicleSpawn.z, missionData.vehicleSpawn.w, true, false)
    SetVehicleEngineOn(BusJob.vehicle, true, true, false)
    SetVehicleOnGroundProperly(BusJob.vehicle)

    -- applica targa personalizzata se configurata (e ~= "random")
    if BusJob.vehicleCfg and type(BusJob.vehicleCfg.plate) == "string" then
        local plateLower = string.lower(BusJob.vehicleCfg.plate or "")
        if plateLower ~= "random" and BusJob.vehicleCfg.plate ~= "" then
            -- print("[busjob] Applying custom plate '" .. tostring(BusJob.vehicleCfg.plate) .. "' to vehicle")
            SetVehicleNumberPlateText(BusJob.vehicle, BusJob.vehicleCfg.plate)
            -- print("[busjob] Plate applied")
        end
    end

    -- Framework.GiveVehicleKeys(BusJob.vehicle)

    CreateNextStopBlip()
    PlayLangNotify("mission_started_title", "mission_started_description", "mission_started_soundEffect", "success", 6000)

    -- avvio timer per raggiungere prima fermata (dalla centrale) usando l'helper
    local firstStop = Config.Stops[missionData.stops][1]
    local depotVec = vec3(missionData.vehicleSpawn.x, missionData.vehicleSpawn.y, missionData.vehicleSpawn.z)
    local firstVec = GetStopWorldCoords(firstStop)
    RecalculateTimeBetweenCoords(depotVec, firstVec)
    BusJob.stopTimerActive = true
    StartOrResumeStopTimer()

    StartBusJobLoop()
end

function StartBusJobLoop()
    Citizen.CreateThread(function()
        while BusJob.active do
            Citizen.Wait(10000)

            local playerPed = PlayerPedId()
            if not IsPedInVehicle(playerPed, BusJob.vehicle, true) and DoesEntityExist(BusJob.vehicle) then
                if BusJob.exitTime == 0 then
                    BusJob.exitTime = GetGameTimer()
                    PlayLangNotify("return_to_bus_title", "return_to_bus_description", "return_to_bus_soundEffect", "warning", 8000)
                    BusJob.exitWarning = true
                else
                    local timeOut = (GetGameTimer() - BusJob.exitTime) > 30000
                    if timeOut and BusJob.exitWarning then
                        PlayLangNotify("mission_cancelled_title", "mission_cancelled_description", "mission_cancelled_soundEffect", "error", 6000)
                        CleanupMission()
                        BusJob = ResetBusJob()
                    end
                end
            else
                if BusJob.exitTime ~= 0 then
                    BusJob.exitTime = 0
                    BusJob.exitWarning = false
                end
                CheckNextStop()
            end
        end
    end)
end

function CheckNextStop()
    if BusJob.currentStop < BusJob.totalStops then
        local nextStopIndex = BusJob.currentStop + 1
        local nextStop = Config.Stops[BusJob.route][nextStopIndex]
        local playerPed = PlayerPedId()
        local playerCoords = GetEntityCoords(playerPed)
        local stopCoords = GetStopWorldCoords(nextStop)
        local distance = #(playerCoords - stopCoords)

        -- gestione delle ultime due fermate (penultima/ultima)
        if nextStopIndex >= BusJob.totalStops - 1 then
            if distance < 12.0 and not BusJob.loadingPeds and BusJob.passengers > 0 then
                local speed = GetEntitySpeed(BusJob.vehicle)
                if speed > 0.5 then
                    PlayLangNotify("stop_bus_title", "stop_bus_description", "stop_bus_soundEffect", "info", 6000)
                    return
                end
                PlayLangNotify("passenger_unloading_title", "passenger_unloading_description", "passenger_unloading_soundEffect", "info", 6000)

                UnloadAllPassengers()

                if nextStopIndex == BusJob.totalStops - 1 then
                    BusJob.currentStop = nextStopIndex
                    UpdateNextBlipAndCheckpoint()
                    SendNUIMessage({
                        type = "updateRoute",
                        data = {
                            currentStop = BusJob.currentStop,
                            totalStops = BusJob.totalStops,
                            nextStop = GetLang("parking_stop"),
                            passengers = BusJob.passengers,
                            maxPassengers = BusJob.maxPassengers,
                            passengerState = BusJob.satisfaction,
                        },
                    })

                    PlayLangNotify("heading_to_parking_title", "heading_to_parking_description", "heading_to_parking_soundEffect", "info", 6000)

                    RecalculateTimeBetweenStops(BusJob.currentStop, BusJob.currentStop + 1)
                    BusJob.stopTimerActive = true
                    StartOrResumeStopTimer()
                end
                return
            end

            if nextStopIndex == BusJob.totalStops and distance < 50.0 then
                local speed = GetEntitySpeed(BusJob.vehicle)
                if speed > 0.5 then
                    PlayLangNotify("stop_arrived_title", "stop_arrived_description", "stop_arrived_soundEffect", "info", 6000)
                    return
                end

                CompleteMission()
                return
            end

            return
        end

        -- pre-spawna i peds se c'è uno scarico prenotato in arrivo
        if BusJob.pendingForcedUnload and BusJob.pendingSpawn and #BusJob.waitingPeds == 0 and not BusJob.loadingPeds then
            if distance < (Config.NPCSpawnDistance or 15.0) then
                local pending = BusJob.pendingSpawn
                if pending and (not pending.spawned or pending.spawned <= 0) then
                    local spawnCount = pending.pedCount or math.random(2, 7)
                    local spawned = SpawnWaitingPeds(pending.stop, spawnCount)
                    if pending then
                        pending.spawned = spawned or 0
                    end
                else
                end
            end
        end

        -- spawna i peds alla fermata se ancora non ci sono
        if distance < Config.NPCSpawnDistance and #BusJob.waitingPeds == 0 and not BusJob.loadingPeds then
            if nextStopIndex < BusJob.totalStops - 1 then
                CreateWaitingPedsAtStop(nextStop, nextStopIndex)
            end
        end

        -- arrivo alla fermata
        if distance < 12.0 and not BusJob.loadingPeds then
            local speed = GetEntitySpeed(BusJob.vehicle)
            if speed > 0.5 then
                PlayLangNotify("stop_bus_title", "stop_bus_description", "stop_bus_soundEffect", "info", 6000)

                return
            end

            -- fermata prenotata: usa porta anteriore come punto di riferimento
            if BusJob.pendingForcedUnload then
                local vehCoords = DoesEntityExist(BusJob.vehicle) and GetEntityCoords(BusJob.vehicle) or GetEntityCoords(PlayerPedId())
                local stopWorld = GetStopWorldCoords(nextStop)
                local doorPos = DoesEntityExist(BusJob.vehicle) and GetOffsetFromEntityInWorldCoords(BusJob.vehicle, 0.0, 2.0, 0.0) or vehCoords
                local vehDist = stopWorld and #(doorPos - stopWorld) or 9999.0
                local arrivedThreshold = 10.0

                if vehDist <= arrivedThreshold then
                    BusJob.pendingForcedUnload = false

                    if BusJob.pendingSpawn and BusJob.pendingSpawn.stop then
                        local pending = BusJob.pendingSpawn
                        local spawnCount = pending.spawned
                        if not spawnCount or spawnCount <= 0 then
                            spawnCount = pending.pedCount or math.random(2, 7)
                            spawnCount = SpawnWaitingPeds(pending.stop, spawnCount)
                        end
                        BusJob.pendingSpawn = nil

                        local availableSeatsAfterSpawn = BusJob.maxPassengers - BusJob.passengers
                        local seatsNeeded = math.max(0, (spawnCount or 0) - (availableSeatsAfterSpawn or 0))

                        if seatsNeeded > 0 then
                            PlayLangNotify("performing_booked_stop_title", "performing_booked_stop_description", "performing_booked_stop_soundEffect", "info", 6000)

                            ForceUnloadPeds(seatsNeeded)
                        end
                    else
                        PlayLangNotify("performing_booked_stop_title", "performing_booked_stop_description", "performing_booked_stop_soundEffect", "info", 6000)

                        CreateWaitingPedsAtStop(nextStop, nextStopIndex)
                    end

                    return
                end
            end

            -- nessuna fermata prenotata -> logica standard (NO auto-unload nelle intermedie)
            if BusJob.passengers > 0 then
                local isLastLeg = (nextStopIndex >= BusJob.totalStops - 1)
                if isLastLeg then
                    PlayLangNotify("passenger_unloading_title", "passenger_unloading_description", "passenger_unloading_soundEffect", "info", 6000)

                    local now = GetGameTimer()
                    if not BusJob.lastUnloadTime or (now - BusJob.lastUnloadTime > 5000) then
                        BusJob.lastUnloadTime = now
                        UnloadPassengers()
                    end
                    Citizen.Wait(2000)
                end
            end

            -- gestione spawn/carico peds
            if #BusJob.waitingPeds == 0 and not BusJob.loadingPeds then
                local availableSeats = BusJob.maxPassengers - BusJob.passengers
                if availableSeats > 0 then
                    CreateWaitingPedsAtStop(nextStop, nextStopIndex)
                else
                    -- se qua arriva pieno senza pending, evita scarico automatico nelle intermedie
                    local isLastLeg = (nextStopIndex >= BusJob.totalStops - 1)
                    if isLastLeg then
                        local now2 = GetGameTimer()
                        if not BusJob.lastUnloadTime or (now2 - BusJob.lastUnloadTime > 5000) then
                            BusJob.lastUnloadTime = now2
                            UnloadPassengers()
                            Citizen.Wait(2000)
                        end
                    end
                    CreateWaitingPedsAtStop(nextStop, nextStopIndex)
                end
            end
        end
    end
end

function CreateWaitingPedsAtStop(stop, stopIndex)
    -- ultima fermata: fai scendere tutti i passeggeri e basta
    if stopIndex == BusJob.totalStops then
        UnloadPassengers()
        return
    end

    -- pulisci eventuali waiting peds esistenti
    for _, ped in ipairs(BusJob.waitingPeds) do
        if DoesEntityExist(ped) then
            DeleteEntity(ped)
        end
    end
    BusJob.waitingPeds = {}

    local stopCoords = GetStopWorldCoords(stop)
    local pedSpawnCoords = GetStopPedCoords(stop)
    local pedCount = math.random(2, 7)
    local availableSeats = BusJob.maxPassengers - BusJob.passengers

    -- bus pieno: gestione della fermata prenotata
    if availableSeats <= 0 then
        local speed = GetEntitySpeed(BusJob.vehicle) or 0.0
        local vehCoords = DoesEntityExist(BusJob.vehicle) and GetEntityCoords(BusJob.vehicle) or GetEntityCoords(PlayerPedId())
        local stopWorld = GetStopWorldCoords(stop)
        local doorPos = DoesEntityExist(BusJob.vehicle) and GetOffsetFromEntityInWorldCoords(BusJob.vehicle, 0.0, 2.0, 0.0) or vehCoords
        local vehDist = stopWorld and #(doorPos - stopWorld) or 9999.0
        local arrivedThreshold = 10.0

        -- se ti muovi o non sei abbastanza vicino -> programma fermata prenotata
        if speed > 0.5 or vehDist > arrivedThreshold then
            if not BusJob.pendingForcedUnload then
                BusJob.pendingForcedUnload = true
                BusJob.pendingSpawn = {
                    stop = stop,
                    stopIndex = stopIndex,
                    pedCount = pedCount,
                    spawned = 0,
                }
                PlayLangNotify("booked_stop_scheduled_title", "booked_stop_scheduled_description", "booked_stop_scheduled_soundEffect", "info", 6000)
            end
            return
        end

        -- se sei fermo e vicino -> scarico prenotato immediato
        BusJob.pendingForcedUnload = false
        local seatsNeeded = pedCount
        PlayLangNotify("performing_booked_stop_title", "performing_booked_stop_description", "performing_booked_stop_soundEffect", "info", 6000)

        if seatsNeeded > 0 then
            ForceUnloadPeds(seatsNeeded)
        end
        local spawned = SpawnWaitingPeds(stop, pedCount)
        return
    end

    -- bus NON pieno -> spawna peds in base ai posti disponibili
    local spawnCount
    if stopIndex == BusJob.totalStops - 1 then
        spawnCount = math.min(availableSeats, 7)
    else
        spawnCount = math.min(pedCount, availableSeats)
    end

    SpawnWaitingPeds(stop, spawnCount)
end

function CreateNextStopBlip()
    for _, blip in ipairs(BusJob.blips) do
        if DoesBlipExist(blip) then
            RemoveBlip(blip)
        end
    end
    BusJob.blips = {}

    if BusJob.currentStop < BusJob.totalStops then
        local nextStop = Config.Stops[BusJob.route][BusJob.currentStop + 1]

        local blipPos = nil
        if nextStop.blipCoords then
            blipPos = nextStop.blipCoords
        else
            local sc = GetStopWorldCoords(nextStop)
            if sc then
                blipPos = vec3(sc.x, sc.y, sc.z)
            else
                blipPos = vec3(nextStop.coords.x, nextStop.coords.y, nextStop.coords.z)
            end
        end

        local blip = AddBlipForCoord(blipPos.x, blipPos.y, blipPos.z)
        SetBlipSprite(blip, 480)
        SetBlipDisplay(blip, 4)
        SetBlipScale(blip, 0.75)
        SetBlipColour(blip, 3)
        SetBlipAsShortRange(blip, false)
        SetBlipRoute(blip, true)
        BeginTextCommandSetBlipName("STRING")
        AddTextComponentString("Durak: " .. nextStop.name)
        EndTextCommandSetBlipName(blip)

        table.insert(BusJob.blips, blip)

        if blipPos then
            SetNewWaypoint(blipPos.x, blipPos.y)
        else
            SetNewWaypoint(nextStop.coords.x, nextStop.coords.y)
        end
    end
end

function CompleteMission()
    -- calcolo penalità
    local health = BusJob.vehicle and DoesEntityExist(BusJob.vehicle) and GetVehicleEngineHealth(BusJob.vehicle) or 1000
    local total = BusJob.reward or 0
    local R1 = math.floor(total / 2)
    local R2 = total - R1

    -- calcolo penalita per salute veicolo (0..1000)
    if health < 900 and health >= 750 then
        R1 = math.floor(R1 * 0.9)
    elseif health < 750 and health >= 500 then
        R1 = math.floor(R1 * 0.75)
    elseif health < 500 and health >= 200 then
        R1 = math.floor(R1 * 0.50)
    elseif health < 200 then
        R1 = math.floor(R1 * 0.25)
    end

    -- calcolo penalita per soddisfazione passeggeri (0..1000)
    local sodpas = (BusJob.satisfaction or 100) * 10
    if sodpas < 900 and sodpas >= 750 then
        R2 = math.floor(R2 * 0.9)
    elseif sodpas < 750 and sodpas >= 500 then
        R2 = math.floor(R2 * 0.75)
    elseif sodpas < 500 and sodpas >= 200 then
        R2 = math.floor(R2 * 0.50)
    elseif sodpas < 200 then
        R2 = math.floor(R2 * 0.25)
    end

    local finalReward = R1 + R2

    Framework.TriggerCallback("busjob:server:rewardPlayer", function(success)
        if success then
        else
        end
    end, finalReward, BusJob.xp, BusJob.missionId)

    SendNUIMessage({
        type = "hideRouteUI",
    })

    CleanupMission()
    BusJob = ResetBusJob()
end

function CleanupMission()
    for _, blip in ipairs(BusJob.blips) do
        if DoesBlipExist(blip) then
            RemoveBlip(blip)
        end
    end

    for _, ped in ipairs(BusJob.waitingPeds) do
        if DoesEntityExist(ped) then
            DeleteEntity(ped)
        end
    end

    for _, pedData in ipairs(BusJob.activePeds) do
        if DoesEntityExist(pedData.ped) then
            DeleteEntity(pedData.ped)
        end
    end

    if DoesEntityExist(BusJob.vehicle) then
        -- TriggerServerEvent('sna-vehiclekeys:server:RemoveKey', qbx.getVehiclePlate(BusJob.vehicle), GetPlayerServerId(PlayerId()))
        DeleteVehicle(BusJob.vehicle)
    end
end

function UpdateNextBlipAndCheckpoint()
    CreateNextStopBlip()
end

function GetStopName(routeId, stopIndex)
    if not routeId or not stopIndex or not Config.Stops[routeId] or not Config.Stops[routeId][stopIndex] then
        return "Unknown Stop"
    end

    return Config.Stops[routeId][stopIndex].name
end

function GetMissionName(missionId)
    for _, mission in ipairs(Config.Missions) do
        if mission.id == missionId then
            return mission.name
        end
    end

    return "Unknown Mission"
end

function DrawText3D(x, y, z, text)
    local onScreen, _x, _y = World3dToScreen2d(x, y, z)
    if onScreen then
        SetTextScale(0.35, 0.35)
        SetTextFont(4)
        SetTextProportional(1)
        SetTextColour(255, 255, 255, 215)
        SetTextEntry("STRING")
        SetTextCentre(1)
        AddTextComponentString(text)
        DrawText(_x, _y)
        local factor = (string.len(text)) / 370
        DrawRect(_x, _y + 0.0125, 0.015 + factor, 0.03, 41, 11, 41, 90)
    end
end

function DrawBusHelper(text)
    BeginTextCommandDisplayHelp("STRING")
    AddTextComponentSubstringPlayerName(text)
    EndTextCommandDisplayHelp(0, false, true, -1)
end

Citizen.CreateThread(function()
    local lastHealth = nil
    local healthPenalty = 0
    while true do
        Wait(1000)
        if BusJob.active and BusJob.vehicle and DoesEntityExist(BusJob.vehicle) then
            local health = GetVehicleEngineHealth(BusJob.vehicle)

            SendNUIMessage({
                type = "vehicleHealth",
                value = health,
            })

            -- logica della penalità
            if health >= 900 then
                healthPenalty = 0
            elseif health >= 750 then
                healthPenalty = 1
            elseif health >= 500 then
                healthPenalty = 2
            elseif health >= 200 then
                healthPenalty = 3
            else
                healthPenalty = 4
            end

            -- fallisci missione se salute < 200
            if healthPenalty == 4 and BusJob.active then
                PlayLangNotify("MF_bus_damaged_title", "MF_bus_damaged_description", "MF_bus_damaged_soundEffect", "warning", 6000)
                CleanupMission()
                SendNUIMessage({ type = "hideRouteUI" })
                BusJob.active = false
            end

            -- notifica se veicolo viene danneggiato
            if lastHealth and health < lastHealth then
                PlayLangNotify("bus_damaged_title", "bus_damaged_description", "bus_damaged_soundEffect", "warning", 6000)
            end
            lastHealth = health

            -- logica overspeed / panico passeggeri (se configurato maxSpeedKmh per modello)
            if Config.PassengerOverspeed and Config.PassengerOverspeed.enabled and BusJob.vehicleCfg and BusJob.vehicleCfg.maxSpeedKmh and BusJob.vehicleCfg.maxSpeedKmh > 0 and BusJob.passengers and BusJob.passengers > 0 then
                local speedKmh = (GetEntitySpeed(BusJob.vehicle) or 0.0) * 3.6
                local maxKmh = BusJob.vehicleCfg.maxSpeedKmh or 0
                if speedKmh > maxKmh then
                    local now = GetGameTimer()
                    local cooldown = (BusJob.vehicleCfg.panicCooldown or Config.PassengerOverspeed.panicCooldown or 5000)
                    if not BusJob.lastOverspeedPanic or (now - BusJob.lastOverspeedPanic) > cooldown then
                        PlayLangNotify("bus_overspeed_title", "bus_overspeed_description", "bus_overspeed_soundEffect", "warning", 6000)

                        -- lista degl "spaventi" (scegli da https://docs.fivem.net/docs/game-references/speeches/)
                        local panicSpeechList = {
                            "GENERIC_FRIGHTENED_MED",
                            "GENERIC_FRIGHTENED_HIGH",
                            "GENERIC_SHOCKED_MED",
                            "GENERIC_SHOCKED_HIGH",
                            "COWER",
                            "DRIVEN_FAST",
                        }

                        -- per ogni passeggero prova a farlo 'lamentare' / spaventare
                        for _, pedData in ipairs(BusJob.activePeds) do
                            if pedData and pedData.ped and DoesEntityExist(pedData.ped) then
                                -- assicurati che il ped sia nello stesso veicolo (per evitare ped esterni)
                                local pedVeh = GetVehiclePedIsIn(pedData.ped, false)
                                if pedVeh == BusJob.vehicle then
                                    local now = GetGameTimer()
                                    local cooldown = BusJob.vehicleCfg.panicCooldown or Config.PassengerOverspeed.panicCooldown or 5000 -- ms

                                    pedData._lastPanic = pedData._lastPanic or 0
                                    if (now - pedData._lastPanic) >= cooldown then
                                        -- scegli random speech
                                        local speech = panicSpeechList[math.random(1, #panicSpeechList)]
                                        local speechParam = "SPEECH_PARAMS_STANDARD"

                                        PlayPedAmbientSpeechNative(pedData.ped, speech, speechParam)

                                        -- aggiorna cooldown per quel ped
                                        pedData._lastPanic = now

                                    end
                                end
                            end
                        end

                        -- diminuzuione proporzionale della soddisfazione: base * (1 + extra*3)
                        local base = (BusJob.vehicleCfg.satisfactionDecay or Config.PassengerOverspeed.satisfactionDecay or 3)
                        local overRatio = math.max(0, (speedKmh - maxKmh) / (maxKmh > 0 and maxKmh or 1))
                        local decay = math.ceil(base * (1 + overRatio * 3))

                        BusJob.satisfaction = math.max(0, (BusJob.satisfaction or 100) - decay)
                        BusJob.lastOverspeedPanic = now

                        SendNUIMessage({
                            type = "updateRoute",
                            data = {
                                currentStop = BusJob.currentStop,
                                totalStops = BusJob.totalStops,
                                nextStop = GetStopName(BusJob.route, BusJob.currentStop + 1),
                                passengers = BusJob.passengers,
                                maxPassengers = BusJob.maxPassengers,
                                passengerState = BusJob.satisfaction,
                            },
                        })

                        -- se troppo basso -> fallisci missione
                        if BusJob.satisfaction and BusJob.satisfaction < 20 then
                            PlayLangNotify("MF_passengers_failed_title", "MF_passengers_failed_description", "MF_passengers_failed_soundEffect", "error", 6000)
                            CleanupMission()
                            SendNUIMessage({ type = "hideRouteUI" })
                            BusJob.active = false
                        end
                    end
                end
            end
        else
            lastHealth = nil
        end
    end
end)

Citizen.CreateThread(function()
    local npcLabel = Config.NPC_OXTARGET_LABEL or "Lavora come autista"

    exports.ox_target:addBoxZone({
        coords = vec3(Config.NPCLocation.x, Config.NPCLocation.y, Config.NPCLocation.z),
        size = vec3(1.0, 1.0, 2.0), -- width, length, height
        rotation = Config.NPCLocation.w,
        options = { {
            name = "bus_start",
            label = npcLabel,
            icon = "fa-solid fa-bus",
            canInteract = function()
                return not BusJob.active
            end,
            onSelect = function()
                OpenBusJobUI()
            end,
        } },
    })

    local blip = AddBlipForCoord(Config.NPCLocation.x, Config.NPCLocation.y, Config.NPCLocation.z)
    SetBlipSprite(blip, 513)
    SetBlipDisplay(blip, 4)
    SetBlipScale(blip, 0.75)
    SetBlipColour(blip, 47)
    SetBlipAsShortRange(blip, true)
    BeginTextCommandSetBlipName("STRING")
    AddTextComponentString("ATAC")
    EndTextCommandSetBlipName(blip)
end)

Citizen.CreateThread(function()
    while true do
        Citizen.Wait(0)

        local playerPed = PlayerPedId()
        local playerCoords = GetEntityCoords(playerPed)
        local npcCoords = vec3(Config.NPCLocation.x, Config.NPCLocation.y, Config.NPCLocation.z)
        local distance = #(playerCoords - npcCoords)

        if BusJob.active and not BusJob.loadingPeds and #BusJob.waitingPeds > 0 then
            local nextStopIndex = BusJob.currentStop + 1
            if nextStopIndex <= BusJob.totalStops then
                local nextStop = Config.Stops[BusJob.route][nextStopIndex]
                local stopCoords = vec3(nextStop.coords.x, nextStop.coords.y, nextStop.coords.z)
                local dist = #(playerCoords - stopCoords)

                if dist < 15.0 then
                    if IsPedInAnyVehicle(playerPed, false) then
                        local vehicle = GetVehiclePedIsIn(playerPed, false)

                        if vehicle == BusJob.vehicle then
                            if BusJob.pendingForcedUnload or (BusJob.pendingSpawn and BusJob.pendingSpawn.stop) then
                                -- quando è in corso uno scarico forzato o programmato, impedisci il caricamento dei negri con (E/H)
                                -- questo evita di bypassare lo scarico forzato e corrompere le fermate successive
                                DrawBusHelper(GetLang("stop_forced_unload_pending") or "Stop booked: wait for unload")
                            else
                                if not (BusJob.pedsToUnloadNext and BusJob.pedsToUnloadNext > 0) then
                                    DrawBusHelper(GetLang("passenger_startloading"))
                                end

                                if IsControlJustPressed(0, 38) or IsControlJustPressed(0, 74) then
                                    if not BusJob.loadingPeds then
                                        StartLoadingPassengers()
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end)

-- loop “stato missione” ogni 3 secondi: UI, bus pieno vicino alla fermata, ecc.
Citizen.CreateThread(function()
    while true do
        Citizen.Wait(3000)

        if BusJob.active then
            local playerPed = PlayerPedId()
            local inVehicle = IsPedInVehicle(playerPed, BusJob.vehicle, true)

            if inVehicle then
                SendNUIMessage({
                    type = "updateRoute",
                    data = {
                        currentStop = BusJob.currentStop,
                        totalStops = BusJob.totalStops,
                        nextStop = GetStopName(BusJob.route, BusJob.currentStop + 1),
                        passengers = BusJob.passengers,
                        maxPassengers = BusJob.maxPassengers,
                        passengerState = BusJob.satisfaction,
                    },
                })

                -- bus pieno e fermo: scarico automatico SOLO sull'ultima tratta
                if BusJob.passengers >= BusJob.maxPassengers and not BusJob.loadingPeds then
                    local speed = GetEntitySpeed(BusJob.vehicle) or 0.0

                    if speed < 0.5 then
                        local playerCoords = GetEntityCoords(playerPed)
                        local nextStopIndex = BusJob.currentStop + 1
                        local isNearStop = false

                        if nextStopIndex <= BusJob.totalStops then
                            local nextStop = Config.Stops[BusJob.route][nextStopIndex]
                            local stopCoords = GetStopWorldCoords(nextStop)
                            local distanceToStop = #(playerCoords - stopCoords)

                            if distanceToStop < 15.0 then
                                isNearStop = true
                            end
                        end

                        if isNearStop then
                            local isLastLeg = (nextStopIndex >= BusJob.totalStops - 1)

                            if isLastLeg then
                                if not BusJob.pendingForcedUnload then
                                    UnloadPassengers()
                                end
                            end
                        end
                    end
                end
            else
                -- nascondi UI se non in veicolo
                SendNUIMessage({ type = "hideRouteUI" })
            end
        end
    end
end)

Citizen.CreateThread(function()
    local hash = GetHashKey(Config.NPCModel)

    RequestModel(hash)
    while not HasModelLoaded(hash) do
        Citizen.Wait(1)
    end

    local ped = CreatePed(4, hash, Config.NPCLocation.x, Config.NPCLocation.y, Config.NPCLocation.z - 1, Config.NPCLocation.w, false, true)
    SetEntityHeading(ped, Config.NPCLocation.w)
    FreezeEntityPosition(ped, true)
    SetEntityInvincible(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)

    TaskStartScenarioInPlace(ped, "WORLD_HUMAN_CLIPBOARD", 0, true)
end)

function DrawStopMarker(coords)
    DrawMarker(2, coords.x, coords.y, coords.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 255, 255, 0, 100, false, true, 2, false, nil, nil, false)
end

Citizen.CreateThread(function()
    while true do
        Citizen.Wait(0)

        if BusJob.active and BusJob.route and BusJob.currentStop < BusJob.totalStops then
            local playerPed = PlayerPedId()
            local playerCoords = GetEntityCoords(playerPed)

            local nextStopIndex = BusJob.currentStop + 1
            if nextStopIndex <= BusJob.totalStops then
                local nextStop = Config.Stops[BusJob.route][nextStopIndex]
                local stopCoords = GetStopWorldCoords(nextStop)

                local distance = #(playerCoords - stopCoords)

                if distance < 50.0 then
                    DrawStopMarker(stopCoords)

                    if distance < 15.0 then
                        if IsPedInAnyVehicle(playerPed, false) then
                            local vehicle = GetVehiclePedIsIn(playerPed, false)

                            if vehicle == BusJob.vehicle then
                                local speed = GetEntitySpeed(vehicle)

                                if speed < 0.5 then
                                    DrawMarker(2, stopCoords.x, stopCoords.y, stopCoords.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 0, 255, 0, 100, false, true, 2, false, nil, nil, false)
                                else
                                    DrawMarker(2, stopCoords.x, stopCoords.y, stopCoords.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 255, 0, 0, 100, false, true, 2, false, nil, nil, false)
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end)