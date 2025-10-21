local resourceName = GetCurrentResourceName()
local Framework = exports[resourceName]:GetFramework()
local Core = Framework.Init()

local function GetPlayerIdentifier(source)
    local player = Framework.GetPlayer(source)
    if not player then return nil end
    
    if Framework.GetName() == "ESX" then
        return player.identifier
    elseif Framework.GetName() == "QBCore" or Framework.GetName() == "QBox" then
        return player.PlayerData.citizenid
    end
    
    return nil
end

local function GetPlayerBusData(source, cb)
    local identifier = GetPlayerIdentifier(source)
    if not identifier then 
        cb(nil)
        return 
    end
    
    MySQL.query('SELECT * FROM debux_busjob_players WHERE identifier = ?', {identifier}, function(result)
        if result and #result > 0 then
            MySQL.query('SELECT mission_id, COUNT(*) as count FROM debux_busjob_completed_missions WHERE identifier = ? GROUP BY mission_id', {identifier}, function(completedMissions)
                local playerData = result[1]
                local missions = {}
                
                if completedMissions and #completedMissions > 0 then
                    for _, mission in ipairs(completedMissions) do
                        missions[mission.mission_id] = mission.count
                    end
                end
                
                cb({
                    level = playerData.level,
                    xp = playerData.xp,
                    totalEarned = playerData.total_earned,
                    completedMissions = missions
                })
            end)
        else
            MySQL.insert('INSERT INTO debux_busjob_players (identifier, level, xp, total_earned) VALUES (?, ?, ?, ?)', 
                {identifier, 1, 0, 0}, 
                function(id)
                    cb({
                        level = 1,
                        xp = 0,
                        totalEarned = 0,
                        completedMissions = {}
                    })
                end
            )
        end
    end)
end

function GetLang(key, ...)
    local text = Config.Language[key] or key
    local args = {...}
    if #args > 0 then
        return string.format(text, table.unpack(args))
    end
    return text
end

local function UpdatePlayerBusData(source, data, cb)
    local identifier = GetPlayerIdentifier(source)
    if not identifier then 
        if cb then cb(false) end
        return 
    end
    
    MySQL.query('SELECT * FROM debux_busjob_players WHERE identifier = ?', {identifier}, function(result)
        if not result or #result == 0 then
            MySQL.insert('INSERT INTO debux_busjob_players (identifier, level, xp, total_earned) VALUES (?, ?, ?, ?)', 
                {identifier, 1, data.xp or 0, data.money or 0}, 
                function(id)
                    if data.missionId then
                        MySQL.insert('INSERT INTO debux_busjob_completed_missions (identifier, mission_id) VALUES (?, ?)',
                            {identifier, data.missionId}
                        )
                    end
                    if cb then cb(true) end
                end
            )
        else
            local currentData = result[1]
            local newXP = currentData.xp + (data.xp or 0)
            local newEarned = currentData.total_earned + (data.money or 0)
            local currentLevel = currentData.level
            
            while Config.LevelXP[currentLevel + 1] and newXP >= Config.LevelXP[currentLevel + 1] do
                currentLevel = currentLevel + 1
                Framework.Notify(source, GetLang("level_up", currentLevel), "success")
            end
            
            MySQL.update('UPDATE debux_busjob_players SET xp = ?, level = ?, total_earned = ? WHERE identifier = ?',
                {newXP, currentLevel, newEarned, identifier},
                function(affectedRows)
                    if data.missionId then
                        MySQL.insert('INSERT INTO debux_busjob_completed_missions (identifier, mission_id) VALUES (?, ?)',
                            {identifier, data.missionId}
                        )
                    end
                    if cb then cb(true) end
                end
            )
        end
    end)
end

Framework.CreateCallback("busjob:server:getPlayerData", function(source, cb)
    local player = Framework.GetPlayer(source)
    local playerName = ""
    
    if player then
        if Framework.GetName() == "ESX" then
            playerName = player.getName and player.getName() or (player.get and player.get('firstName') .. " " .. player.get('lastName')) or GetPlayerName(source)
        elseif Framework.GetName() == "QBCore" or Framework.GetName() == "QBox" then
            playerName = player.PlayerData and player.PlayerData.charinfo and 
                (player.PlayerData.charinfo.firstname .. " " .. player.PlayerData.charinfo.lastname) or GetPlayerName(source)
        else
            playerName = GetPlayerName(source)
        end
    else
        playerName = GetPlayerName(source)
    end
    
    GetPlayerBusData(source, function(playerData)
        if playerData then
            playerData.name = playerName
            cb(playerData)
        else
            cb({ level = 1, xp = 0, completedMissions = {}, totalEarned = 0, name = playerName })
        end
    end)
end)

Framework.CreateCallback("busjob:server:rewardPlayer", function(source, cb, money, xp, missionId)
    local player = Framework.GetPlayer(source)
    if not player then
        cb(false)
        return
    end
    
    local success = Framework.AddMoney(source, "bank", money)
    if not success then
        cb(false)
        return
    end
    
    UpdatePlayerBusData(source, {
        xp = xp,
        money = money,
        missionId = missionId
    }, function(success)
        if success then
            cb(true)
        else
            cb(false)
        end
    end)
end)

RegisterNetEvent("busjob:server:creapensiline")
AddEventHandler("busjob:server:creapensiline", function()
    TriggerClientEvent("busjob:client:creapensiline", source)
end)
