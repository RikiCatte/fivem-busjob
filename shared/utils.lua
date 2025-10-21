local Framework = {}
local Core = nil
local frameworkName = nil

local function DetectFramework()
    if GetResourceState('es_extended') ~= 'missing' then
        frameworkName = 'ESX'
        return 'ESX'
    --elseif GetResourceState('qb-core') ~= 'missing' then 
    --    frameworkName = 'QBCore'
    --    return 'QBCore'
    elseif GetResourceState('qbx_core') ~= 'missing' then 
        frameworkName = 'QBox'
        return 'QBox'
    else
        return nil
    end
end

function Framework.Init()
    local framework = DetectFramework()
    
    if framework == 'ESX' then
        Core = exports['es_extended']:getSharedObject()
    elseif framework == 'QBCore' then
        Core = exports['qb-core']:GetCoreObject()
    elseif framework == 'QBox' then
        Core = exports['qb-core']:GetCoreObject()
       -- Core = exports['qbx_core']:GetCoreObject()
    end
    
    return Core
end

function Framework.GetName()
    if not frameworkName then
        DetectFramework()
    end
    return frameworkName
end

function Framework.GetPlayerData(src)
    local player = Framework.GetPlayer(src)
    if not player then return nil end
    
    if frameworkName == 'ESX' then
        return {
            source = src,
            identifier = player.identifier,
            job = {
                name = player.job.name,
                grade = player.job.grade,
                grade_name = player.job.grade_name,
                grade_label = player.job.grade_label,
                grade_salary = player.job.grade_salary,
                onduty = true,
            },
            money = {
                cash = player.getMoney(),
                bank = player.getAccount('bank').money
            },
            citizenid = player.identifier,
        }
    elseif frameworkName == 'QBCore' or frameworkName == 'QBox' then
        return player.PlayerData
    end
    
    return nil
end

function Framework.GetPlayer(src)
    if frameworkName == 'ESX' then
        return Core.GetPlayerFromId(src)
    elseif frameworkName == 'QBCore' or frameworkName == 'QBox' then
        return Core.Functions.GetPlayer(src)
    end
    
    return nil
end

function Framework.AddMoney(src, account, amount)
    local player = Framework.GetPlayer(src)
    if not player then return false end
    
    if frameworkName == 'ESX' then
        if account == 'cash' then
            player.addMoney(amount)
        else
            player.addAccountMoney(account, amount)
        end
        return true
    elseif frameworkName == 'QBCore' or frameworkName == 'QBox' then
        player.Functions.AddMoney(account, amount)
        return true
    end
    
    return false
end

function HasItem(src, itemName, amount)
    amount = amount or 1
    
    if not itemName then
        return false
    end
    
    local player = Framework.GetPlayer(src)
    if not player then
        return false
    end
    
    local itemCount = 0
    
    if Framework.GetName() == "ESX" then
        local items = player.getInventory()
        for _, item in pairs(items) do
            if item.name == itemName then
                itemCount = item.count
                break
            end
        end
    elseif Framework.GetName() == "QBCore" or Framework.GetName() == "QBox" then
        local Items = player.PlayerData.items
        if Items then
            for _, item in pairs(Items) do
                if item and item.name == itemName then
                    itemCount = itemCount + (item.amount or item.count or 1)
                end
            end
        end
    end
    
    return itemCount >= amount
end

function Framework.RemoveMoney(src, account, amount)
    local player = Framework.GetPlayer(src)
    if not player then return false end
    
    if frameworkName == 'ESX' then
        if account == 'cash' then
            if player.getMoney() >= amount then
                player.removeMoney(amount)
                return true
            end
        else
            if player.getAccount(account).money >= amount then
                player.removeAccountMoney(account, amount)
                return true
            end
        end
        return false
    elseif frameworkName == 'QBCore' or frameworkName == 'QBox' then
        return player.Functions.RemoveMoney(account, amount)
    end
    
    return false
end

function Framework.HasMoney(src, account, amount)
    local player = Framework.GetPlayer(src)
    if not player then return false end
    
    if frameworkName == 'ESX' then
        if account == 'cash' then
            return player.getMoney() >= amount
        else
            return player.getAccount(account).money >= amount
        end
    elseif frameworkName == 'QBCore' or frameworkName == 'QBox' then
        if account == 'cash' then
            return player.PlayerData.money.cash >= amount
        elseif account == 'bank' then
            return player.PlayerData.money.bank >= amount
        end
    end
    
    return false
end

function Framework.AddItem(src, item, amount, metadata)
    local player = Framework.GetPlayer(src)
    if not player then return false end
    
    if frameworkName == 'ESX' then
        return player.addInventoryItem(item, amount)
    elseif frameworkName == 'QBCore' or frameworkName == 'QBox' then
        return player.Functions.AddItem(item, amount, nil, metadata)
    end
    
    return false
end

function Framework.RemoveItem(src, item, amount)
    local player = Framework.GetPlayer(src)
    if not player then return false end
    
    if frameworkName == 'ESX' then
        return player.removeInventoryItem(item, amount)
    elseif frameworkName == 'QBCore' or frameworkName == 'QBox' then
        return player.Functions.RemoveItem(item, amount)
    end
    
    return false
end

function Framework.Notify(src, message, type, title)
    if not message then return end
    
    if frameworkName == 'ESX' then
        TriggerClientEvent('esx:showNotification', src, message)
    elseif frameworkName == 'QBCore' then
        if type == 'info' then type = 'primary' end
        TriggerClientEvent('QBCore:Notify', src, message, type, 5000)
    elseif frameworkName == 'QBox' then
        --if type == 'info' then type = 'primary' end
        if GetResourceState('qbx_core') ~= 'missing' then
            exports.qbx_core:Notify(src, message, type, 7500)
        else
            TriggerClientEvent('ox_lib:notify', src, {
                title = title or 'Bildirim',
                description = message,
                type = type,
                duration = 5000
            })
        end
    end
end


function Framework.Dispatch()
end

function Framework.CreateCallback(name, cb)
    if frameworkName == 'ESX' then
        Core.RegisterServerCallback(name, cb)
    elseif frameworkName == 'QBCore' or frameworkName == 'QBox' then
        Core.Functions.CreateCallback(name, cb)
    end
end

function Framework.TriggerCallback(name, cb, ...)
    if frameworkName == 'ESX' then
        Core.TriggerServerCallback(name, cb, ...)
    elseif frameworkName == 'QBCore' or frameworkName == 'QBox' then
        Core.Functions.TriggerCallback(name, cb, ...)
    end
end

if not IsDuplicityVersion() then
    Framework.Init = function()
        if GetResourceState('es_extended') ~= 'missing' then
            frameworkName = 'ESX'
            Core = exports['es_extended']:getSharedObject()
        elseif GetResourceState('qb-core') ~= 'missing' then
            frameworkName = 'QBCore'
            Core = exports['qb-core']:GetCoreObject()
        elseif GetResourceState('qbx_core') ~= 'missing' then
            frameworkName = 'QBox'
            Core = exports['qbx_core']:GetCoreObject()
        end
        
        return Core
    end
    
    Framework.Notify = function(message, type, time)
        if not message then return end
        
        if frameworkName == 'ESX' then
            Core.ShowNotification(message)
        elseif frameworkName == 'QBCore' then
            if type == 'info' then type = 'primary' end
            Core.Functions.Notify(message, type, time or 5000)
        elseif frameworkName == 'QBox' then
            if type == 'info' then type = 'primary' end
            Core.Functions.Notify(message, type, time or 5000)
        end
    end
    
    Framework.ProgressBar = function(name, label, duration, useWhileDead, canCancel, disableControls, animation, prop, propTwo, onFinish, onCancel)
        if frameworkName == 'ESX' then
            if exports['esx_progressbar'] then
                exports['esx_progressbar']:Progress({
                    name = name,
                    duration = duration,
                    label = label,
                    useWhileDead = useWhileDead,
                    canCancel = canCancel,
                    controlDisables = disableControls,
                    animation = animation,
                    prop = prop,
                    propTwo = propTwo,
                }, function(cancelled)
                    if cancelled then
                        if onCancel then
                            onCancel()
                        end
                    else
                        if onFinish then
                            onFinish()
                        end
                    end
                end)
            else
                if onFinish then
                    Citizen.SetTimeout(duration, onFinish)
                end
            end
        elseif frameworkName == 'QBCore' or frameworkName == 'QBox' then
            Core.Functions.Progressbar(name, label, duration, useWhileDead, canCancel, {
                disableMovement = disableControls and disableControls.disableMovement or false,
                disableCarMovement = disableControls and disableControls.disableCarMovement or false,
                disableMouse = disableControls and disableControls.disableMouse or false,
                disableCombat = disableControls and disableControls.disableCombat or false,
            }, animation, prop, propTwo, function()
                if onFinish then
                    onFinish()
                end
            end, function()
                if onCancel then
                    onCancel()
                end
            end)
        end
    end
    
    Framework.HasItem = function(itemName, amount)
        amount = amount or 1
        local count = 0
        
        if itemName == nil then
            return 0
        end
        
        if frameworkName == 'ESX' then
            if Core and Core.GetPlayerData then
                local playerData = Core.GetPlayerData()
                if playerData and playerData.inventory then
                    local inventory = playerData.inventory
                    
                    for i = 1, #inventory do
                        local item = inventory[i]
                        if item and item.name == itemName then
                            count = item.count or 0
                            break
                        end
                    end
                end
            end
        elseif frameworkName == 'QBCore' or frameworkName == 'QBox' then
            if Core and Core.Functions and Core.Functions.GetPlayerData then
                local playerData = Core.Functions.GetPlayerData()
                
                if playerData and playerData.items then
                    for slot, item in pairs(playerData.items) do
                        if item and type(item) == "table" then
                            local itemNameField = item.name or item.item
                            if itemNameField and itemNameField == itemName then
                                count = item.amount or item.count or 0
                                break
                            end
                        end
                    end
                end
            end
        end
        
        return count
    end
    
    Framework.TriggerCallback = function(name, cb, ...)
        if frameworkName == 'ESX' then
            Core.TriggerServerCallback(name, cb, ...)
        elseif frameworkName == 'QBCore' or frameworkName == 'QBox' then
            Core.Functions.TriggerCallback(name, cb, ...)
        end
    end
end

function GetFramework()
    return Framework
end

exports('GetFramework', GetFramework)

function Framework.GiveVehicleKeys(vehicle, plate)
    local ped = PlayerPedId()
    local veh = vehicle
    
    GiveVehicleFuel(veh)

    if type(vehicle) == 'number' then
        veh = vehicle
    else
        if type(vehicle) == 'string' then
            veh = tonumber(vehicle) or NetworkGetEntityFromNetworkId(tonumber(vehicle))
        end
    end
    
    if not veh or veh == 0 then
        veh = GetVehiclePedIsIn(ped, false)
    end
    
    if not veh or veh == 0 then 
        print("GiveVehicleKeys: Vehicle not found")
        return false 
    end
    
    if not plate then
        plate = GetVehicleNumberPlateText(veh)
    end
    
    plate = string.gsub(plate, "%s+", "")
    
    local frameworkName = Framework.GetName()
    
    if frameworkName == "ESX" then
        if GetResourceState('esx_vehiclelock') ~= 'missing' then
            TriggerServerEvent('esx_vehiclelock:givekey', 'no', plate)
            return true
        elseif GetResourceState('esx_lock') ~= 'missing' then
            TriggerServerEvent('esx_lock:giveKey', plate)
            return true
        elseif GetResourceState('dd_vehiclekeys') ~= 'missing' then
            TriggerServerEvent('dd_vehiclekeys:giveKey', plate)
            return true
        elseif GetResourceState('fivecode_carkeys') ~= 'missing' then
            exports['fivecode_carkeys']:GiveVehicleKeys(plate)
            return true
        else
            TriggerServerEvent('esx_vehiclelock:givekey', 'no', plate)
            return true
        end
    elseif frameworkName == "QBCore" then
        if GetResourceState('qb-vehiclekeys') ~= 'missing' then
            TriggerEvent('qb-vehiclekeys:client:AddKeys', plate)
            return true
        elseif GetResourceState('ak47_vehiclekeys') ~= 'missing' then
            TriggerServerEvent('ak47_vehiclekeys:server:AddVehicleKey', plate)
            return true
        elseif GetResourceState('fivecode_carkeys') ~= 'missing' then
            exports['fivecode_carkeys']:GiveVehicleKeys(plate)
            return true
        --elseif exports['qb-core'] and exports['qb-core'].HasVehicleKey then
        --    exports['qb-core']:AddVehicleKey(plate)
        --    return true
        else
            --TriggerEvent('vehiclekeys:client:SetOwner', plate)
            TriggerServerEvent('sna-vehiclekeys:server:GiveTempKey', plate, GetPlayerServerId(PlayerId()))
            return true
        end
    elseif frameworkName == "QBox" then
        if GetResourceState('qbx-vehiclekeys') ~= 'missing' then
            local success = exports['qbx-vehiclekeys']:GiveKeys(plate)
            if success then return true end
            
            TriggerEvent('qbx-vehiclekeys:client:AddKeys', plate)
            TriggerEvent('qbx-vehiclekeys:client:SetOwner', plate)
            return true
        elseif GetResourceState('ox_lib') ~= 'missing' then
            if exports.ox_lib.addVehicleKeys then
                exports.ox_lib:addVehicleKeys(plate)
                return true
            end
        elseif GetResourceState('fivecode_carkeys') ~= 'missing' then
            exports['fivecode_carkeys']:GiveVehicleKeys(plate)
            return true
        else
            --TriggerEvent('qb-vehiclekeys:client:AddKeys', plate)
            --TriggerEvent('vehiclekeys:client:SetOwner', plate)
            TriggerServerEvent('sna-vehiclekeys:server:GiveTempKey', plate, GetPlayerServerId(PlayerId()))

            return true
        end
    end
    
    print("GiveVehicleKeys: No compatible key system found for framework: " .. tostring(frameworkName))
    return false
end

function GiveVehicleFuel(vehicle)
    --SetVehicleFuelLevel(vehicle, 100.0)
    exports["lc_fuel"]:SetFuel(vehicle, 100)
end

return Framework 