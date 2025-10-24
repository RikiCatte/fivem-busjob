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

local function RecalculateTimeBetweenStops(fromIndex, toIndex)
    local currStop = Config.Stops[BusJob.route][fromIndex]
    local nextStop = Config.Stops[BusJob.route][toIndex]
    if not currStop or not nextStop then
        return
    end
    local currVec = GetStopWorldCoords(currStop)
    local nextVec = GetStopWorldCoords(nextStop)
    local dist = #(currVec - nextVec)
    local avgSpeed = 5
    local bonus = 20
    BusJob.stopTimeMax = math.floor(dist / avgSpeed + bonus)
    BusJob.stopTimeLeft = BusJob.stopTimeMax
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
                if lib and lib.notify then
                    lib.notify({
                        title = "Missione fallita",
                        description = "Hai impiegato troppo tempo tra le fermate.",
                        type = "warning",
                        duration = 6000,
                    })
                else
                    Framework.Notify("Missione fallita! Hai impiegato troppo tempo tra le fermate.")
                end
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
        print("[ForceUnloadPeds] vehicle not valid")
        return
    end

    print("[ForceUnloadPeds] Starting forced unload: ", toUnload)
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
                        print("[ForceUnloadPeds] Completed forced unload")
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

            print("[ForceUnloadPeds] No active peds to unload")
        end

        SendNUIMessage({
            type = "updateRoute",
            data = {
                currentStop = BusJob.currentStop,
                totalStops = BusJob.totalStops,
                nextStop = GetStopName(BusJob.route, BusJob.currentStop + 1),
                passengers = BusJob.passengers,
                maxPassengers = BusJob.maxPassengers,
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
                if lib and lib.notify then
                    lib.notify({
                        title = "Missione fallita",
                        description = "Il veicolo è troppo danneggiato.",
                        type = "warning",
                        duration = 6000,
                    })
                else
                    Framework.Notify("Missione fallita! Il veicolo è troppo danneggiato.")
                end
                CleanupMission()
                SendNUIMessage({ type = "hideRouteUI" })
                BusJob.active = false
            end

            -- notifica se veicolo viene danneggiato
            if lastHealth and health < lastHealth then
                if lib and lib.notify then
                    lib.notify({
                        title = "Veicolo danneggiato",
                        description = "I passeggeri sono meno soddisfatti e il tuo compenso potrebbe essere ridotto.",
                        type = "warning",
                        duration = 6000,
                    })
                else
                    Framework.Notify("Il veicolo è stato danneggiato! I passeggeri sono meno soddisfatti e il tuo compenso potrebbe essere ridotto.")
                end
            end
            lastHealth = health
        else
            lastHealth = nil
        end
    end
end)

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

Citizen.CreateThread(function()
    exports.ox_target:addBoxZone({
        coords = vec3(Config.NPCLocation.x, Config.NPCLocation.y, Config.NPCLocation.z),
        size = vec3(1.0, 1.0, 2.0), -- width, length, height
        rotation = Config.NPCLocation.w,
        options = { {
            name = "bus_start",
            label = "Lavora per l'ATAC",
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
                                    DrawBusHelper("Premi [E] o [H] per " .. GetLang("passenger_startloading"))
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
                                else
                                    print("[Loop] Skip UnloadPassengers: pendingForcedUnload=true")
                                end
                            else
                                print("[Loop] Skip UnloadPassengers: only allowed on last stop leg")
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

function StartLoadingPassengers()
    if BusJob.loadingPeds then
        return
    end
    BusJob.loadingPeds = true

    Citizen.CreateThread(function()
        BusJob.stopTimerActive = false
        local vehicle = BusJob.vehicle
        FreezeEntityPosition(vehicle, true)
        print("[StartLoadingPassengers] Bus frizzatto, caricando passeggeri...")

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
        print("[StartLoadingPassengers] Bus defrizzato e caricamento passeggeri completato.")

        BusJob.loadingPeds = false
        BusJob.pedsToUnloadNext = 0
        BusJob.canLoadNow = false

        BusJob.currentStop = nextStopIndex
        UpdateNextBlipAndCheckpoint()

        if BusJob.currentStop < BusJob.totalStops then
            local currStop = Config.Stops[BusJob.route][BusJob.currentStop]
            local nextStop = Config.Stops[BusJob.route][BusJob.currentStop + 1]
            if currStop and nextStop then
                local currVec = vec3(currStop.coords.x, currStop.coords.y, currStop.coords.z)
                local nextVec = vec3(nextStop.coords.x, nextStop.coords.y, nextStop.coords.z)
                local dist = #(currVec - nextVec)
                local avgSpeed = 5 -- m/s
                local bonus = 20 -- secondi di bonus
                BusJob.stopTimeMax = math.floor(dist / avgSpeed + bonus)
                BusJob.stopTimeLeft = BusJob.stopTimeMax
                BusJob.stopTimerActive = true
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
        SendNUIMessage({
            type = "hideRouteUI",
        })

        BusJob = {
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
            lastUnloadTime = 0,
        }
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

    BusJob = {
        active = true,
        missionId = missionId,
        missionName = missionData.name,
        vehicle = nil,
        route = missionData.stops,
        currentStop = 0,
        totalStops = #Config.Stops[missionData.stops],
        passengers = 0,
        maxPassengers = Config.VehicleMaxPassengers[missionData.vehicleModel],
        blips = {},
        checkpoints = {},
        reward = missionData.payment,
        xp = missionData.xp,
        waitingPeds = {},
        loadingPeds = false,
        activePeds = {},
        exitTime = 0,
        exitWarning = false,
        lastUnloadTime = 0,
    }

    local vehicleHash = GetHashKey(missionData.vehicleModel)
    RequestModel(vehicleHash)
    while not HasModelLoaded(vehicleHash) do
        Citizen.Wait(0)
    end

    BusJob.vehicle = CreateVehicle(vehicleHash, missionData.vehicleSpawn.x, missionData.vehicleSpawn.y, missionData.vehicleSpawn.z, missionData.vehicleSpawn.w, true, false)
    SetVehicleEngineOn(BusJob.vehicle, true, true, false)
    SetVehicleOnGroundProperly(BusJob.vehicle)

    -- Framework.GiveVehicleKeys(BusJob.vehicle)

    CreateNextStopBlip()

    Framework.Notify(GetLang("mission_started"))

    -- avviamo timer per raggiungere prima fermata (dalla centrale)
    local firstStop = Config.Stops[missionData.stops][1]
    local depotVec = vec3(missionData.vehicleSpawn.x, missionData.vehicleSpawn.y, missionData.vehicleSpawn.z)
    local firstVec = GetStopWorldCoords(firstStop)
    local dist = #(depotVec - firstVec)
    local avgSpeed = 15 -- m/s
    local bonus = 20 -- secondi di bonus
    BusJob.stopTimeMax = math.floor(dist / avgSpeed + bonus)
    BusJob.stopTimeLeft = BusJob.stopTimeMax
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
                    Framework.Notify(GetLang("return_to_bus"))
                    BusJob.exitWarning = true
                else
                    local timeOut = (GetGameTimer() - BusJob.exitTime) > 30000
                    if timeOut and BusJob.exitWarning then
                        Framework.Notify(GetLang("mission_cancelled"))
                        CleanupMission()

                        BusJob = {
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
                            lastUnloadTime = 0,
                        }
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
                    Framework.Notify(GetLang("stop_bus"))
                    return
                end

                Framework.Notify(GetLang("passenger_unloading"))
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
                        },
                    })
                    Framework.Notify(GetLang("heading_to_parking"))
                    RecalculateTimeBetweenStops(BusJob.currentStop, BusJob.currentStop + 1)
                    BusJob.stopTimerActive = true
                    StartOrResumeStopTimer()
                end
                return
            end

            if nextStopIndex == BusJob.totalStops and distance < 50.0 then
                local speed = GetEntitySpeed(BusJob.vehicle)
                if speed > 0.5 then
                    Framework.Notify(GetLang("stop_arrived"))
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
                    print("[CheckNextStop] Pre-spawning pending waiting peds: " .. tostring(spawnCount))
                    local spawned = SpawnWaitingPeds(pending.stop, spawnCount)
                    if pending then
                        pending.spawned = spawned or 0
                    end
                else
                    print("[CheckNextStop] pendingSpawn already pre-spawned: " .. tostring(pending.spawned))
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
                Framework.Notify(GetLang("stop_bus"))
                return
            end

            -- fermata prenotata: usa porta anteriore come punto di riferimento
            if BusJob.pendingForcedUnload then
                local vehCoords = DoesEntityExist(BusJob.vehicle) and GetEntityCoords(BusJob.vehicle) or GetEntityCoords(PlayerPedId())
                local stopWorld = GetStopWorldCoords(nextStop)
                local doorPos = DoesEntityExist(BusJob.vehicle) and GetOffsetFromEntityInWorldCoords(BusJob.vehicle, 0.0, 2.0, 0.0) or vehCoords
                local vehDist = stopWorld and #(doorPos - stopWorld) or 9999.0
                local arrivedThreshold = 10.0

                print(("[CheckNextStop] pendingForcedUnload: vehDist=%.2f (thr=%.1f) speed=%.2f passengers=%d waiting=%d"):format(vehDist, arrivedThreshold, GetEntitySpeed(BusJob.vehicle) or -1.0, BusJob.passengers, #BusJob.waitingPeds))

                if vehDist <= arrivedThreshold then
                    BusJob.pendingForcedUnload = false

                    if BusJob.pendingSpawn and BusJob.pendingSpawn.stop then
                        local pending = BusJob.pendingSpawn
                        local spawnCount = pending.spawned
                        if not spawnCount or spawnCount <= 0 then
                            spawnCount = pending.pedCount or math.random(2, 7)
                            print("[CheckNextStop] Spawning pending waiting peds on arrival: " .. tostring(spawnCount))
                            spawnCount = SpawnWaitingPeds(pending.stop, spawnCount)
                        else
                            print("[CheckNextStop] Using pre-spawned waiting peds: " .. tostring(spawnCount))
                        end
                        BusJob.pendingSpawn = nil

                        local availableSeatsAfterSpawn = BusJob.maxPassengers - BusJob.passengers
                        local seatsNeeded = math.max(0, (spawnCount or 0) - (availableSeatsAfterSpawn or 0))
                        print(("[CheckNextStop] seatsNeeded=%d (after spawn), passengers=%d/%d"):format(seatsNeeded, BusJob.passengers, BusJob.maxPassengers))

                        if seatsNeeded > 0 then
                            if lib and lib.notify then
                                lib.notify({ title = "Esecuzione scarico", description = "Eseguo lo scarico prenotato alla fermata.", type = "info", duration = 5000 })
                            else
                                Framework.Notify("Eseguo lo scarico prenotato alla fermata.")
                            end
                            ForceUnloadPeds(seatsNeeded)
                        else
                            print("[CheckNextStop] No seats needed after spawn; proceeding without forced unload")
                        end
                    else
                        if lib and lib.notify then
                            lib.notify({ title = "Esecuzione scarico", description = "Eseguo lo scarico prenotato alla fermata.", type = "info", duration = 5000 })
                        else
                            Framework.Notify("Eseguo lo scarico prenotato alla fermata.")
                        end
                        CreateWaitingPedsAtStop(nextStop, nextStopIndex)
                    end

                    return
                else
                    print(("[CheckNextStop] pendingForcedUnload but veh not within %.1fm; waiting (vehDist=%.2f)"):format(arrivedThreshold, vehDist))
                end
            end

            -- nessuna fermata prenotata -> logica standard (NO auto-unload nelle intermedie)
            if BusJob.passengers > 0 then
                local isLastLeg = (nextStopIndex >= BusJob.totalStops - 1)
                if isLastLeg then
                    Framework.Notify(GetLang("passenger_unloading"))
                    local now = GetGameTimer()
                    if not BusJob.lastUnloadTime or (now - BusJob.lastUnloadTime > 5000) then
                        BusJob.lastUnloadTime = now
                        UnloadPassengers()
                    else
                        print("[CheckNextStop] Skipping UnloadPassengers due to lastUnloadTime cooldown")
                    end
                    Citizen.Wait(2000)
                else
                    print("[CheckNextStop] Skip auto unload on intermediate stop")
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
                        else
                            print("[CheckNextStop] Skipping UnloadPassengers (second branch) due to lastUnloadTime cooldown")
                        end
                    else
                        print("[CheckNextStop] Full bus but intermediate stop: no auto unload here")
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

        print(("[CreateWaitingPedsAtStop] FULL BUS: speed=%.2f vehDist=%.2f thr=%.1f passengers=%d/%d pedCount=%d"):format(speed, vehDist, arrivedThreshold, BusJob.passengers, BusJob.maxPassengers, pedCount))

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
                if lib and lib.notify then
                    lib.notify({
                        title = "Fermata prenotata",
                        description = "UNO o più passeggeri scenderanno alla fermata prenotata appena ti fermerai.",
                        type = "info",
                        duration = 6000,
                    })
                else
                    Framework.Notify("Fermata prenotata: attendi che i passeggeri scendano prima di procedere.")
                end
                print(("[CreateWaitingPedsAtStop] scheduled pendingForcedUnload=true; pendingSpawn.pedCount=%d"):format(pedCount))
            else
                print("[CreateWaitingPedsAtStop] pendingForcedUnload already true; skipping reschedule")
            end
            return
        end

        -- se sei fermo e vicino -> scarico prenotato immediato
        BusJob.pendingForcedUnload = false
        local seatsNeeded = pedCount
        print(("[CreateWaitingPedsAtStop] Immediate forced unload seatsNeeded=%d at stopIndex=%d"):format(seatsNeeded, stopIndex))

        if lib and lib.notify then
            lib.notify({
                title = "Esecuzione scarico",
                description = "Eseguo lo scarico prenotato alla fermata.",
                type = "info",
                duration = 5000,
            })
        else
            Framework.Notify("Eseguo lo scarico prenotato alla fermata.")
        end

        if seatsNeeded > 0 then
            ForceUnloadPeds(seatsNeeded)
        end

        local spawned = SpawnWaitingPeds(stop, pedCount)
        print(("[CreateWaitingPedsAtStop] Spawned waiting peds after immediate unload: %d"):format(spawned))
        return
    end

    -- bus NON pieno -> spawna peds in base ai posti disponibili
    local spawnCount
    if stopIndex == BusJob.totalStops - 1 then
        spawnCount = math.min(availableSeats, 7)
    else
        spawnCount = math.min(pedCount, availableSeats)
    end

    local spawned = SpawnWaitingPeds(stop, spawnCount)
    if spawned > 0 then
        print(("[CreateWaitingPedsAtStop] Spawned waiting peds: %d (available=%d)"):format(spawned, availableSeats))
    else
        print("[CreateWaitingPedsAtStop] No peds spawned (possibly zero available seats)")
    end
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
    local finalReward = BusJob.reward
    if health < 900 and health >= 750 then
        finalReward = math.floor(finalReward * 0.9)
    elseif health < 750 and health >= 500 then
        finalReward = math.floor(finalReward * 0.8)
    elseif health < 500 and health >= 200 then
        finalReward = math.floor(finalReward * 0.5)
    elseif health < 200 then
        finalReward = 0
    end

    Framework.TriggerCallback("busjob:server:rewardPlayer", function(success)
        if success then
        else
        end
    end, finalReward, BusJob.xp, BusJob.missionId)

    SendNUIMessage({
        type = "hideRouteUI",
    })

    CleanupMission()

    BusJob = {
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
    }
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
        return "Bilinmeyen Durak"
    end

    return Config.Stops[routeId][stopIndex].name
end

function GetMissionName(missionId)
    for _, mission in ipairs(Config.Missions) do
        if mission.id == missionId then
            return mission.name
        end
    end

    return "Bilinmeyen GÃƒÂ¶rev"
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

    -- DrawMarker(42, coords.x, coords.y, coords.z + 0.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
    --    1.0, 1.0, 1.0, 255, 255, 0, 100, false, true, 2, nil, nil, nil, false)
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
                        -- DrawText3D(stopCoords.x, stopCoords.y, stopCoords.z + 1.5, nextStop.name)

                        if IsPedInAnyVehicle(playerPed, false) then
                            local vehicle = GetVehiclePedIsIn(playerPed, false)

                            if vehicle == BusJob.vehicle then
                                local speed = GetEntitySpeed(vehicle)

                                if speed < 0.5 then
                                    DrawMarker(2, stopCoords.x, stopCoords.y, stopCoords.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 0, 255, 0, 100, false, true, 2, false, nil, nil, false)

                                    -- if nextStopIndex < BusJob.totalStops then
                                    --    DrawText3D(stopCoords.x, stopCoords.y, stopCoords.z + 2.0, "[E] " .. GetLang("stop_action_text"))
                                    -- else
                                    --    DrawText3D(stopCoords.x, stopCoords.y, stopCoords.z + 2.0, GetLang("last_stop_text"))
                                    -- end
                                else
                                    DrawMarker(2, stopCoords.x, stopCoords.y, stopCoords.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 255, 0, 0, 100, false, true, 2, false, nil, nil, false)

                                    -- DrawText3D(stopCoords.x, stopCoords.y, stopCoords.z + 2.0, GetLang("stop_vehicle_text"))
                                end
                            end
                        end
                    end
                end
            end

            -- for i, stop in ipairs(Config.Stops[BusJob.route]) do
            --    local stopCoords = stop.coords
            --    local distance = #(playerCoords - stopCoords)
            --
            --    if distance < 200.0 and i ~= nextStopIndex then
            --        DrawMarker(1, stopCoords.x, stopCoords.y, stopCoords.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
            --            3.0, 3.0, 0.5, 125, 125, 125, 50, false, true, 2, false, nil, nil, false)
            --
            --        if distance < 20.0 then
            --            DrawText3D(stopCoords.x, stopCoords.y, stopCoords.z + 1.0, stop.name)
            --        end
            --    end
            -- end
        end
    end
end)