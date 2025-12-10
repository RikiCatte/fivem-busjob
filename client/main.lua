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
    acPowered = false,
    acMode = nil, -- 'cold' | 'warm' | nil
    internalTemp = 22.0,
    doorsOpen = false,
    uiOpen = false,
    uiFocused = false,
    lastDoorNotify = 0,
    lastDoorAutoClose = 0,
}

-- local control used to force doors open while player stays in vehicle
local forceopen = true

-- helper: calcola il tempo tra due fermate e aggiorna BusJob.stopTimeMax/Left
local function RecalculateTimeBetweenStops(fromIndex, toIndex, avgSpeed, bonus)
    local currStop = Config.Stops[BusJob.route] and Config.Stops[BusJob.route][fromIndex]
    local nextStop = Config.Stops[BusJob.route] and Config.Stops[BusJob.route][toIndex]

    if not currStop or not nextStop then
        BusJob.stopTimeMax = 0
        BusJob.stopTimeLeft = 0
        return
    end

    local currVec = GetStopWorldCoords(currStop)
    local nextVec = GetStopWorldCoords(nextStop)
    if not currVec or not nextVec then
        BusJob.stopTimeMax = 0
        BusJob.stopTimeLeft = 0
        return
    end

    local dist = #(currVec - nextVec)
    avgSpeed = avgSpeed or 5
    bonus = bonus or 20

    local tmax = math.max(0, math.floor(dist / avgSpeed + bonus))
    BusJob.stopTimeMax = tmax
    BusJob.stopTimeLeft = tmax
end

-- helper: calcola il tempo tra due coordinate (es. deposito -> prima fermata)
local function RecalculateTimeBetweenCoords(fromVec, toVec, avgSpeed, bonus)
    if not fromVec or not toVec then
        BusJob.stopTimeMax = 0
        BusJob.stopTimeLeft = 0
        return
    end

    local dist = #(fromVec - toVec)
    avgSpeed = avgSpeed or 5
    bonus = bonus or 20

    local tmax = math.max(0, math.floor(dist / avgSpeed + bonus))
    BusJob.stopTimeMax = tmax
    BusJob.stopTimeLeft = tmax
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

-- chiudi tutte le porte, ferma il 'force open' e sync con NUI
local function CloseDoorsAndSyncUI(reason)
    local veh = BusJob.vehicle
    if not veh or not DoesEntityExist(veh) then
        return
    end
    if not BusJob.doorsOpen then
        return
    end

    -- interrompe il thread che tiene aperte le porte
    forceopen = false

    for d = 0, 3 do
        SetVehicleDoorShut(veh, d, false)
    end

    BusJob.doorsOpen = false
    SendNUIMessage({ action = "set", doorsOpen = false })

    local now = GetGameTimer()
    if not BusJob.lastDoorAutoClose or (now - BusJob.lastDoorAutoClose) > 4000 then
        BusJob.lastDoorAutoClose = now
        PlayLangNotify("doors_auto_closed_title", "doors_auto_closed_description", "doors_auto_closed_soundEffect", "inform", 4000)
    end
end

-- helper: controlla se le porte del veicolo sono fisicamente aperte
local function AreDoorsPhysicallyOpen(veh)
    if not veh or not DoesEntityExist(veh) then
        return false
    end
    for d = 0, 3 do
        if GetVehicleDoorAngleRatio(veh, d) > 0.1 then
            return true
        end
    end
    return false
end

-- helper: converte la temperatura motore (°C) in effetto sulla cabina (°C)
local function CabinHeatFromEngineTemp(engineC)
    if not engineC or engineC ~= engineC then
        return 0.0
    end
    local base = 85.0 -- °C regime normale
    local delta = engineC - base
    local effect = delta * 0.06 -- 10°C -> ~0.6°C in cabina
    if effect > 6.0 then
        effect = 6.0
    end
    if effect < -2.0 then
        effect = -2.0
    end
    return effect
end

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
        stopTimeMax = 0,
        stopTimeLeft = 0,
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
    SendNUIMessage(msg)
end

local function StartOrResumeStopTimer()
    if BusJob.timerThreadRunning then
        return
    end

    -- normalizzazione di eventuali nil
    if BusJob.stopTimeLeft == nil then
        BusJob.stopTimeLeft = 0
    end
    if BusJob.stopTimeMax == nil then
        BusJob.stopTimeMax = BusJob.stopTimeLeft
    end

    if not BusJob.stopTimerActive or (BusJob.stopTimeLeft or 0) <= 0 then
        return
    end

    BusJob.timerThreadRunning = true
    Citizen.CreateThread(function()
        while BusJob.active and BusJob.stopTimerActive and (BusJob.stopTimeLeft or 0) > 0 do
            Citizen.Wait(1000)
            if not BusJob.active or not BusJob.stopTimerActive then
                break
            end

            -- clamp sicuro
            BusJob.stopTimeLeft = math.max(0, (BusJob.stopTimeLeft or 0) - 1)

            SendNUIMessage({
                type = "updateTime",
                timeLeft = BusJob.stopTimeLeft or 0,
                timeMax = BusJob.stopTimeMax or (BusJob.stopTimeLeft or 0),
            })

            if (BusJob.stopTimeLeft or 0) <= 0 then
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
-- garantisce che le porte siano aperte prima di scaricare i ped e sincronizza la UI
function ForceUnloadPeds(toUnload)
    if not toUnload or toUnload <= 0 then
        return
    end

    local vehicle = BusJob.vehicle
    if not vehicle or not DoesEntityExist(vehicle) then
        return
    end

    -- non scaricare in movimento
    local speed = GetEntitySpeed(vehicle) or 0.0
    if speed > 0.5 then
        return
    end

    -- apri porte se chiuse e sincronizza UI
    if not BusJob.doorsOpen then
        BusJob.doorsOpen = true
        SendNUIMessage({ action = "set", doorsOpen = true })
        for d = 0, 3 do
            SetVehicleDoorOpen(vehicle, d, false, true)
        end
        -- mantieni aperte mentre scarichi
        forceopen = true
        Citizen.CreateThread(function()
            while forceopen and BusJob.loadingPeds do
                for d = 0, 3 do
                    SetVehicleDoorOpen(vehicle, d, false, false)
                end
                Citizen.Wait(50)
            end
        end)
    end

    BusJob.lastUnloadTime = GetGameTimer()
    BusJob.loadingPeds = true
    BusJob.stopTimerActive = false
    FreezeEntityPosition(vehicle, true)

    Citizen.CreateThread(function()
        local unloadedCount, completed = 0, 0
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

                        -- non riattivare subito il timer se possiamo caricare
                        local canAutoload = BusJob.waitingPeds and #BusJob.waitingPeds > 0 and (GetEntitySpeed(vehicle) or 0.0) <= 0.5 and BusJob.doorsOpen and AreDoorsPhysicallyOpen(vehicle)

                        if canAutoload then
                            forceopen = false
                            Citizen.SetTimeout(200, function()
                                if not BusJob.loadingPeds then
                                    StartLoadingPassengers()
                                end
                            end)
                        else
                            -- riprendi normalmente il timer tratta
                            BusJob.stopTimerActive = true
                            if StartOrResumeStopTimer then
                                StartOrResumeStopTimer()
                            end
                        end
                    end
                end)

                Citizen.Wait(1000)
            end
        end

        -- rimuovi dagli attivi
        for idx = 1, #toRemove do
            local remIndex = toRemove[idx]
            if remIndex and BusJob.activePeds[remIndex] then
                table.remove(BusJob.activePeds, remIndex)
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
    BusJob.uiFocused = false
    cb("ok")
end)

-- NUI callback for actions from the custom climate UI
RegisterNUICallback("ui_action", function(data, cb)
    if not data or not data.type then
        cb("ok")
        return
    end

    if data.type == "doors" then
        BusJob.doorsOpen = data.open and true or false

        local veh = BusJob.vehicle
        if veh and DoesEntityExist(veh) then
            if GetEntitySpeed(veh) > 0.5 then
                PlayLangNotify("doors_moving_title", "doors_moving_description", "doors_moving_soundEffect", "warning", 6000)
                BusJob.doorsOpen = false
                SendNUIMessage({ action = "set", doorsOpen = false })
                cb("ok")
                return
            end

            if BusJob.doorsOpen then
                PlayLangNotify("doors_open_title", "doors_open_description", "doors_open_soundEffect", "inform", 6000)
                for d = 0, 3 do
                    SetVehicleDoorOpen(veh, d, false, true)
                end
                forceopen = true
                Citizen.CreateThread(function()
                    while forceopen and IsPedInAnyVehicle(PlayerPedId(), false) and DoesEntityExist(veh) do
                        for d = 0, 3 do
                            SetVehicleDoorOpen(veh, d, false, false)
                        end
                        Citizen.Wait(50)
                    end
                end)
            else
                forceopen = false
                for d = 0, 3 do
                    SetVehicleDoorShut(veh, d, false)
                end
                PlayLangNotify("doors_close_title", "doors_close_description", "doors_close_soundEffect", "inform", 6000)
            end
        end

        -- fermata: scarico/carico condizionato
        Citizen.CreateThread(function()
            if not BusJob or not BusJob.active then
                return
            end

            local veh = BusJob.vehicle
            if not veh or not DoesEntityExist(veh) then
                return
            end
            local playerPed = PlayerPedId()
            if GetPedInVehicleSeat(veh, -1) ~= playerPed then
                return
            end
            if (GetEntitySpeed(veh) or 0.0) > 0.5 then
                return
            end

            local nextStopIndex = (BusJob.currentStop or 0) + 1
            if not BusJob.route or not Config.Stops[BusJob.route] or nextStopIndex > (BusJob.totalStops or 0) then
                if BusJob.doorsOpen and BusJob.waitingPeds and #BusJob.waitingPeds > 0 then
                    StartLoadingPassengers()
                end
                return
            end

            local nextStop = Config.Stops[BusJob.route][nextStopIndex]
            local stopCoords = GetStopWorldCoords(nextStop)
            if not stopCoords then
                return
            end

            -- distanza calcolata dalla porta anteriore
            local doorPos = GetOffsetFromEntityInWorldCoords(veh, 0.0, 2.0, 0.0)
            local doorDist = #(doorPos - stopCoords)
            local nearStop = doorDist < 20.0

            -- penultima fermata: porte aperte -> scarico totale
            local isLastLeg = (nextStopIndex == (BusJob.totalStops or 0) - 1)
            if BusJob.doorsOpen and isLastLeg and nearStop and (BusJob.passengers or 0) > 0 then
                PlayLangNotify("last_leg_open_title", "last_leg_open_description", "last_leg_open_soundEffect", "info", 6000)
                UnloadAllPassengers()
                return
            end

            -- fermata prenotata: prima liberare posti, poi (se restano) caricare
            local pending = BusJob.pendingSpawn
            if BusJob.doorsOpen and pending and pending.stopIndex == nextStopIndex and nearStop then
                local spawnCount = pending.spawned or pending.pedCount or 0
                local availableSeats = (BusJob.maxPassengers or 0) - (BusJob.passengers or 0)
                local seatsNeeded = math.max(0, (spawnCount or 0) - (availableSeats or 0))
                if seatsNeeded > 0 then
                    PlayLangNotify("performing_booked_stop_title", "performing_booked_stop_description", "performing_booked_stop_soundEffect", "info", 6000)
                    BusJob.pendingSpawn = nil
                    BusJob.pendingForcedUnload = false
                    ForceUnloadPeds(seatsNeeded)
                    Citizen.CreateThread(function()
                        local t0 = GetGameTimer()
                        while BusJob.loadingPeds and (GetGameTimer() - t0) < 15000 do
                            Citizen.Wait(200)
                        end
                        if BusJob.waitingPeds and #BusJob.waitingPeds > 0 then
                            StartLoadingPassengers()
                        end
                    end)
                    return
                end
            end

            -- carico standard
            if BusJob.doorsOpen and nearStop and BusJob.waitingPeds and #BusJob.waitingPeds > 0 and not BusJob.loadingPeds then
                StartLoadingPassengers()
            end
        end)

        cb("ok")
        return
    end

    if data.type == "power" then
        BusJob.acPowered = data.on and true or false
    elseif data.type == "mode" then
        BusJob.acMode = data.mode
    elseif data.type == "temp" then
        BusJob.internalTemp = tonumber(data.value) or BusJob.internalTemp
    end

    cb("ok")
end)

local function CanOpenUI()
    local ped = PlayerPedId()
    if not BusJob.active then
        return false
    end
    if not BusJob.vehicle or not DoesEntityExist(BusJob.vehicle) then
        return false
    end
    if GetPedInVehicleSeat(BusJob.vehicle, -1) ~= ped then -- require driver
        return false
    end
    return true
end

local function EnsureClimateVisible()
    if not BusJob.uiOpen then
        BusJob.uiOpen = true
        SendNUIMessage({
            action = "show",
            powered = BusJob.acPowered,
            doorsOpen = BusJob.doorsOpen,
            mode = BusJob.acMode,
            temp = BusJob.internalTemp,
            openDoorsText = (Config.Climate and Config.Climate.openDoorsText) or "APRI PORTE",
            closeDoorsText = (Config.Climate and Config.Climate.closeDoorsText) or "CHIUDI PORTE",
        })
        SendNUIMessage({ action = "helper", show = true })
    end
end

RegisterCommand("busui_focus", function()
    if not CanOpenUI() then
        return
    end
    EnsureClimateVisible()
    local newFocus = not (BusJob.uiFocused or false)
    SetNuiFocus(newFocus, newFocus)
    SetNuiFocusKeepInput(true)
    BusJob.uiFocused = newFocus
end, false)

-- key mapping configurabile con default 'o'
RegisterKeyMapping("busui_focus", "Toggle focus Bus UI Clima", "keyboard", "o")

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

-- RegisterCommand("stopbustimer", function()
--     BusJob.stopTimerActive = false
--     if StartOrResumeStopTimer then
--         StartOrResumeStopTimer()
--     end
--     return
-- end, false)

-- RegisterCommand("startbustimer", function()
--     BusJob.stopTimerActive = true
--     if StartOrResumeStopTimer then
--         StartOrResumeStopTimer()
--     end
--     return
-- end, false)

-- apre e chiude automaticamente l'UI del clima quando il giocatore entra/esce dal veicolo assegnato durante una missione attiva
Citizen.CreateThread(function()
    local wasInVehicle = false
    while true do
        Citizen.Wait(500)
        if BusJob and BusJob.active and BusJob.vehicle and DoesEntityExist(BusJob.vehicle) then
            local playerPed = PlayerPedId()
            local isDriver = (GetPedInVehicleSeat(BusJob.vehicle, -1) == playerPed)
            local inVehicle = IsPedInVehicle(playerPed, BusJob.vehicle, true)

            -- se il giocatore è guidatore, è nel veicolo e l'UI non è aperta -> apri
            if isDriver and inVehicle and not BusJob.uiOpen then
                BusJob.uiOpen = true
                SendNUIMessage({
                    action = "show",
                    powered = BusJob.acPowered,
                    doorsOpen = BusJob.doorsOpen,
                    mode = BusJob.acMode,
                    temp = BusJob.internalTemp,
                    openDoorsText = (Config.Climate and Config.Climate.openDoorsText) or "APRI PORTE",
                    closeDoorsText = (Config.Climate and Config.Climate.closeDoorsText) or "CHIUDI PORTE",
                })

                -- SetNuiFocus(false, false)
                SetNuiFocus(true, true)
                SetNuiFocusKeepInput(true)
            end

            -- se il giocatore non è più guidatore o è uscito dal veicolo e l'UI è aperta -> chiudi
            if (not inVehicle or not isDriver) and BusJob.uiOpen then
                BusJob.uiOpen = false
                BusJob.uiFocused = false
                SetNuiFocus(false, false)
                SendNUIMessage({ action = "hide" })
            end
        else
            -- se la missione non è attiva l'UI deve essere chiusa
            if BusJob.uiOpen then
                BusJob.uiOpen = false
                SetNuiFocus(false, false)
                SendNUIMessage({ action = "hide" })
            end
        end
    end
end)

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
                -- table.insert(pensiline, NetworkGetNetworkIdFromEntity(obj))
                table.insert(pensiline, obj)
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

        -- richiede che le porte siano aperte tramite UI prima di caricare
        local arrivalTime = GetGameTimer()
        local waited = 0
        while not BusJob.doorsOpen and waited < 5000 do
            Citizen.Wait(250)
            waited = GetGameTimer() - arrivalTime
        end
        if not BusJob.doorsOpen then
            BusJob.loadingPeds = false
            FreezeEntityPosition(vehicle, false)
            BusJob.stopTimerActive = true
            if StartOrResumeStopTimer then
                StartOrResumeStopTimer()
            end
            return
        end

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

    -- richiede porte aperte prima di scaricare (solo scarico non prenotato)
    local arrivalTime = GetGameTimer()
    local waited = 0
    while not BusJob.doorsOpen and waited < 5000 do
        Citizen.Wait(250)
        waited = GetGameTimer() - arrivalTime
    end
    if not BusJob.doorsOpen then
        return
    end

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

    -- richiede porte aperte prima di scaricare tutti
    local arrivalTime = GetGameTimer()
    local waited = 0
    while not BusJob.doorsOpen and waited < 5000 do
        Citizen.Wait(250)
        waited = GetGameTimer() - arrivalTime
    end
    if not BusJob.doorsOpen then
        BusJob.loadingPeds = false
        return
    end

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

        -- azzera conteggio passeggeri e rimuovi i ped attivi
        BusJob.passengers = 0
        for i = #pedsToRemove, 1, -1 do
            local index = pedsToRemove[i]
            if index and BusJob.activePeds[index] then
                table.remove(BusJob.activePeds, index)
            end
        end

        FreezeEntityPosition(vehicle, false)
        BusJob.loadingPeds = false

        -- se siamo alla penultima fermata, avanza alla successiva (capolinea)
        local nextStopIndex = BusJob.currentStop + 1
        local isLastLeg = (nextStopIndex == BusJob.totalStops - 1)

        if isLastLeg then
            -- marca la penultima come completata
            BusJob.currentStop = nextStopIndex

            -- aggiorna blip/route verso capolinea e timer
            UpdateNextBlipAndCheckpoint()
            if BusJob.currentStop < BusJob.totalStops then
                RecalculateTimeBetweenStops(BusJob.currentStop, BusJob.currentStop + 1)
                BusJob.stopTimerActive = true
                StartOrResumeStopTimer()
            end
        else
            -- comportamento standard fuori dall’ultima tratta
            BusJob.stopTimerActive = true
            if StartOrResumeStopTimer then
                StartOrResumeStopTimer()
            end
        end

        -- sync UI percorso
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

-- simulazione della temperatura interna: usa temperatura motore reale + passeggeri + A/C
-- Helper: effetto del motore sulla cabina
local function CabinHeatFromEngineTemp(engineC)
    if not engineC or engineC ~= engineC then
        return 0.0
    end -- NaN guard
    local base = 85.0 -- °C regime normale
    local delta = engineC - base
    local effect = delta * 0.06 -- 10°C -> ~0.6°C in cabina
    if effect > 6.0 then
        effect = 6.0
    end -- clamp max impatto
    if effect < -2.0 then
        effect = -2.0
    end
    return effect
end

-- simulazione della temperatura interna + penalità soddisfazione
Citizen.CreateThread(function()
    BusJob._lastTempComplain = BusJob._lastTempComplain or 0

    while true do
        local tickMs = (Config.Climate and Config.Climate.tickMs) or 5000
        Citizen.Wait(tickMs)

        if BusJob and BusJob.active and BusJob.vehicle and DoesEntityExist(BusJob.vehicle) and Config.Climate.enabled then
            local hour = GetClockHours()
            local baseAmbient = (hour >= 6 and hour < 18) and 22.0 or 15.0

            -- temperatura motore nativa (fallback su health se 0)
            local engineC = GetVehicleEngineTemperature(BusJob.vehicle) or 0.0
            if engineC <= 0.0 then
                local health = GetVehicleEngineHealth(BusJob.vehicle) or 1000.0
                engineC = 60.0 + (1000.0 - health) * 0.05
            end
            local engineEffect = CabinHeatFromEngineTemp(engineC)

            -- calore "generato" dai passeggeri
            local paxEffect = 0.0
            if BusJob.passengers and BusJob.passengers > 0 then
                paxEffect = math.min(6.0, BusJob.passengers * 0.5)
            end

            -- effetto A/C
            local acEffect = 0.0
            if BusJob.acPowered then
                if BusJob.acMode == "cold" then
                    acEffect = -3.0
                elseif BusJob.acMode == "warm" then
                    acEffect = 3.0
                end
            end

            -- target e easing verso il target
            local target = baseAmbient + engineEffect + paxEffect + acEffect
            local current = BusJob.internalTemp or 22.0
            local diff = target - current
            local step = math.max(0.1, math.min(1.2, math.abs(diff) * 0.2))
            if diff > 0 then
                current = current + step
            elseif diff < 0 then
                current = current - step
            end

            BusJob.internalTemp = math.floor(current * 10 + 0.5) / 10

            -- penalità soddisfazione proporzionale ai gradi fuori range
            if BusJob.passengers and BusJob.passengers > 0 then
                local minC = (Config.Climate and Config.Climate.comfortMin) or 19.0
                local maxC = (Config.Climate and Config.Climate.comfortMax) or 25.0
                local perDeg = (Config.Climate and Config.Climate.decayPerDegree) or 1.2
                local maxTick = (Config.Climate and Config.Climate.maxDecayPerTick) or 8
                local t = BusJob.internalTemp or 22.0

                local deltaOut = 0.0
                if t < minC then
                    deltaOut = (minC - t)
                elseif t > maxC then
                    deltaOut = (t - maxC)
                end

                if deltaOut > 0.0 then
                    local decay = math.min(maxTick, math.floor(deltaOut * perDeg + 0.5))
                    BusJob.satisfaction = math.max(0, (BusJob.satisfaction or 100) - decay)

                    -- notifica opzionale, rate-limited
                    local now = GetGameTimer()
                    local wantNotify = not Config.Climate or Config.Climate.notify ~= false
                    local cd = (Config.Climate and Config.Climate.notifyCooldownMs) or 12000
                    if wantNotify and (now - (BusJob._lastTempComplain or 0)) >= cd then
                        if t > maxC then
                            PlayLangNotify("temp_hot_title", "temp_hot_description", "temp_hot_soundEffect", "warning", 4000)
                        else
                            PlayLangNotify("temp_cold_title", "temp_cold_description", "temp_cold_soundEffect", "warning", 4000)
                        end
                        BusJob._lastTempComplain = now
                    end

                    -- aggiorna route UI con nuovo passengerState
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
                end
            end

            -- Sync stato clima nella NUI
            openDoorsText = (Config.Climate and Config.Climate.openDoorsText) or "APRI PORTE",
            SendNUIMessage({
                type = "set",
                action = "set",
                powered = BusJob.acPowered,
                doorsOpen = BusJob.doorsOpen,
                mode = BusJob.acMode,
                temp = BusJob.internalTemp,
                openDoorsText = (Config.Climate and Config.Climate.openDoorsText) or "APRI PORTE",
                closeDoorsText = (Config.Climate and Config.Climate.closeDoorsText) or "CHIUDI PORTE",
            })
        else
            Citizen.Wait(2000)
        end
    end
end)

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
            SetVehicleNumberPlateText(BusJob.vehicle, BusJob.vehicleCfg.plate)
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

        -- gestione ultime due fermate (penultima/ultima)
        if nextStopIndex >= BusJob.totalStops - 1 then
            if distance < 12.0 and not BusJob.loadingPeds and BusJob.passengers > 0 then
                local speed = GetEntitySpeed(BusJob.vehicle)
                if speed > 0.5 then
                    PlayLangNotify("stop_bus_title", "stop_bus_description", "stop_bus_soundEffect", "info", 6000)
                    return
                end

                -- PENULTIMA/ULTIMA: lo scarico deve essere garantito prima di avanzare
                -- 1) assicurarsi che le porte siano aperte e sincronizza la UI
                if not BusJob.doorsOpen then
                    BusJob.doorsOpen = true
                    SendNUIMessage({ action = "set", doorsOpen = true })
                    local veh = BusJob.vehicle
                    if veh and DoesEntityExist(veh) then
                        for d = 0, 3 do
                            SetVehicleDoorOpen(veh, d, false, true)
                        end
                    end
                end

                -- 2) avvia lo scarico totale
                PlayLangNotify("passenger_unloading_title", "passenger_unloading_description", "passenger_unloading_soundEffect", "info", 6000)
                UnloadAllPassengers()

                -- 3) attendi completamento (o timeout) prima di avanzare
                local t0 = GetGameTimer()
                while (BusJob.loadingPeds or BusJob.passengers > 0) and (GetGameTimer() - t0) < 12000 do
                    Citizen.Wait(200)
                end

                -- se ancora ci sono passeggeri, non avanzare e ricordare di aprire porte
                if BusJob.passengers > 0 then
                    PlayLangNotify("open_doors_title", "open_doors_description", "open_doors_soundEffect", "warning", 6000)
                    return
                end

                if nextStopIndex == (BusJob.totalStops - 1) and BusJob.passengers > 0 and not BusJob.loadingPeds then
                    local nextName = GetStopName(BusJob.route, nextStopIndex)

                    PlayLangNotify("last_leg_open_title", "last_leg_open_description", "last_leg_open_soundEffect", "info", 8000)
                    Citizen.CreateThread(function()
                        local t0 = GetGameTimer()
                        while (GetGameTimer() - t0) < 15000 do
                            if BusJob.doorsOpen then
                                UnloadAllPassengers()
                                return
                            end
                            Citizen.Wait(200)
                        end
                    end)
                end
                return
            end

            -- capolinea: completamento missione
            if nextStopIndex == BusJob.totalStops and distance < 50.0 then
                PlayLangNotify("stop_arrived_title", "stop_arrived_description", "stop_arrived_soundEffect", "info", 6000)

                CompleteMission()
                return
            end

            return
        end

        -- pre-spawn per fermata prenotata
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
                    -- già spawnati
                end
            end
        end

        -- spawn peds standard
        if distance < Config.NPCSpawnDistance and #BusJob.waitingPeds == 0 and not BusJob.loadingPeds then
            if nextStopIndex < BusJob.totalStops - 1 then
                CreateWaitingPedsAtStop(nextStop, nextStopIndex)
            end
        end

        -- arrivo fermata (non ultime due tratte)
        if distance < 12.0 and not BusJob.loadingPeds then
            local speed = GetEntitySpeed(BusJob.vehicle)
            if speed > 0.5 then
                PlayLangNotify("stop_bus_title", "stop_bus_description", "stop_bus_soundEffect", "info", 6000)
                return
            end

            -- fermata prenotata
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
                -- reminder ad aprire le porte se non lo fai entro 5s
                Citizen.CreateThread(function()
                    local start = GetGameTimer()
                    while GetGameTimer() - start < 5000 do
                        if BusJob.doorsOpen then
                            return
                        end
                        Citizen.Wait(200)
                    end
                    if not BusJob.doorsOpen then
                        PlayLangNotify("open_doors_title", "open_doors_description", "open_doors_soundEffect", "warning", 6000)
                    end
                end)
            end

            -- nessuna prenotata -> logica standard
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

-- chiusura automatica porte se il bus parte con porte aperte
Citizen.CreateThread(function()
    local SPEED_LIMIT = 0.5
    while true do
        if BusJob.active and BusJob.vehicle and DoesEntityExist(BusJob.vehicle) and BusJob.doorsOpen then
            local speed = GetEntitySpeed(BusJob.vehicle) or 0.0
            if speed > SPEED_LIMIT then
                CloseDoorsAndSyncUI("moving")
            end
            Citizen.Wait(150)
        else
            Citizen.Wait(2000)
        end
    end
end)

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
                                local speed = GetEntitySpeed(vehicle) or 0.0
                                -- notifica al driver di aprire le porte quando si è fermato alla fermata (senza spam)
                                if speed < 0.5 and not BusJob.doorsOpen and not BusJob.loadingPeds then
                                    local now = GetGameTimer()
                                    if not BusJob.lastDoorNotify or (now - BusJob.lastDoorNotify > 7000) then
                                        BusJob.lastDoorNotify = now
                                        PlayLangNotify("open_doors_title", "open_doors_description", "open_doors_soundEffect", "warning", 6000)
                                    end
                                end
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