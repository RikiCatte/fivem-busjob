Config = {}

Config.NPCLocation = vector4(454.7128, -598.3600, 28.5636, 232.3767)
Config.NPCModel = "s_m_m_gentransport"
Config.NPC_OXTARGET_LABEL = "Lavora per l'ATAC"

Config.MaxLevel = 10
Config.LevelXP = {
    [1] = 0,
    [2] = 1500,
    [3] = 3000,
    [4] = 5000,
    [5] = 7500,
    [6] = 10000,
    [7] = 15000,
    [8] = 20000,
    [9] = 25000,
    [10] = 30000,
}

-- configurazione per-model: per ogni modello si ouò:
-- 1) specificare il numero massimo di persone
-- 2) la targa (stringa o "random")
-- 3) soglia che se viene superata i passeggeri iniziano a lamentarsi (0 = disabilitata)
Config.VehicleMaxPassengers = {
    ["bus"] = { maxPassengers = 11, plate = "test", maxSpeedKmh = 80 },
    ["tourbus"] = { maxPassengers = 9, plate = "random", maxSpeedKmh = 80 },
    ["coach"] = { maxPassengers = 9, plate = "random", maxSpeedKmh = 90 },
    ["dailymbgilo"] = { maxPassengers = 7, plate = "random", maxSpeedKmh = 80 },
}

-- passenger/overspeed tuning
Config.PassengerOverspeed = {
    enabled = true,
    -- quanta "soddisfazione" viene tolta ad ogni trigger dell'evento di panico dei passeggeri
    satisfactionDecay = 3,
    -- intervallo minimo tra gli eventi di panico (ms)
    panicCooldown = 5000,
}

-- comfort e penalità temperatura cabina
Config.Climate = {
    enabled = true,
    comfortMin = 19.0,      -- °C: in questa fascia nessuna penalità
    comfortMax = 25.0,      -- °C
    decayPerDegree = 1.2,   -- punti soddisfazione persi per ogni °C fuori fascia ad ogni call
    maxDecayPerTick = 8,    -- clamp per evitare picchi
    tickMs = 5000,          -- deve combaciare col tick del thread clima
    notify = true,          -- mostrare notifica quando è troppo caldo/freddo (rate-limited)
    notifyCooldownMs = 12000,
    openDoorsText = "APRI PORTE",
    closeDoorsText = "CHIUDI PORTE"
}

-- soglie per lo stato del veicolo (valori inclusivi: >= value -> stato)
Config.VehicleHealthThresholds = {
    perfect = 900,
    good = 750,
    fair = 500,
    poor = 200,
}

Config.NPCSpawnDistance = 250.0
Config.NPCModels = {
    "a_f_y_hipster_01",
    "a_f_y_tourist_01",
    "a_f_y_business_01",
    "a_f_m_beach_01",
    "a_f_y_eastsa_01",
    "a_f_y_bevhills_01",
    "a_f_y_bevhills_02",
    "a_m_y_hipster_01",
    "a_m_y_hipster_02",
    "a_m_y_skater_01",
    "a_m_m_tourist_01",
    "a_m_y_business_01",
    "a_m_y_bevhills_01",
    "a_m_y_eastsa_01",
}

-- Offset da applicare quando una fermata ha `tettoia = true`.
-- Misura in metri lungo l'asse Y dell'heading della fermata
Config.TettoiaOffset = 5.0

-- Offset per lo spawn dei ped quando non è presente npcCoords ma la fermata ha tettoia.
-- Valore più piccolo per mantenere i ped sotto la pensilina.
Config.TettoiaPedOffset = 0.0

-- Offset da applicare per il marker / trigger quando la fermata NON ha tettoia
-- (usato quando esiste `npcCoords` ma `tettoia == false`). Misura in metri lungo
-- l'asse Y relativo all'heading della fermata. Default: 3.0
Config.NPCMarkerOffset = 3.0

Config.Stops = {
    ["downtown_stops"] = { -- downtown_stops
        { name = "[1] Strawberry Ave", coords = vector4(308.80, -767.40, 29.31, 270.0), npcCoords = vector4(305.25, -765.16, 29.17, 267.40), tettoia = false },
        { name = "[2] San Andreas Ave", coords = vector4(113.59, -785.58, 31.40, 180.0), npcCoords = vector4(115.37, -782.26, 31.40, 162.98), tettoia = false },
        { name = "[3] Peaceful St", coords = vector4(-243.86, -715.07, 33.45, 270.0), npcCoords = vector4(-246.97, -713.39, 33.54, 265.25), tettoia = false },
        { name = "[4] San Andreas Ave", coords = vector4(-505.57, -667.47, 33.02, 360.0), npcCoords = vector4(-505.16, -669.88, 33.10, 1.44), tettoia = false },
        { name = "[5] San Andreas Ave", coords = vector4(228.26, -853.57, 29.92, 360.0), npcCoords = vector4(223.89, -856.82, 30.15, 347.88), tettoia = false },
        { name = "[6] Stazione ATAC Roma", coords = vector4(460.96, -603.15, 28.50, 0.0), npcCoords = vector4(471.13, -610.07, 28.50, 355.71), tettoia = false },
    },
    ["town_stops"] = { -- town_stops
        { name = "[1] Elgin Ave", coords = vector4(282.46, -568.26, 43.14, 0.0), npcCoords = vector4(288.07, -571.87, 43.18, 59.55), tettoia = false },
        { name = "[2] Los Santos Freeway", coords = vector4(576.44, -371.45, 43.54, 0.0), npcCoords = vector4(578.60, -378.68, 43.54, 355.98), tettoia = false },
        { name = "[3] Panorama Dr", coords = vector4(1696.94, 3266.76, 41.03, 0.0), npcCoords = vector4(1696.94, 3266.76, 41.03, 102.21), tettoia = false },
        { name = "[4] Stazione ATAC Roma", coords = vector4(460.96, -603.15, 28.50, 0.0), npcCoords = vector4(471.13, -610.07, 28.50, 355.71), tettoia = false },
    },
    ["Ostia"] = { -- Ostia
        { name = "[1] Elgin Ave", coords = vector4(-1046.2878, -1256.4407, 6.2221, 209.0921), npcCoords = vector4(-1044.9797, -1258.7783, 6.2500, 203.4916), tettoia = true },
        { name = "[2] Elgin Ave", coords = vector4(-1092.7203, -1401.5720, 5.1328, 256.9819), npcCoords = vector4(-1091.6382, -1401.8516, 5.1282, 252.2039), tettoia = true },
        { name = "[3] Elgin Ave", coords = vector4(-1045.8671, -1542.2791, 5.1148, 305.7579), npcCoords = vector4(-1043.8120, -1541.6654, 5.1219, 306.5211), tettoia = true },
        { name = "[4] Elgin Ave", coords = vector4(-1037.5248, -1630.7068, 4.4309, 134.6058), npcCoords = vector4(-1039.7799, -1632.9792, 4.4304, 134.3524), tettoia = true },
        { name = "[5] Los Santos Freeway", coords = vector4(-1208.3307, -1391.7999, 4.0476, 125.9870), npcCoords = vector4(-1209.7142, -1392.8906, 4.0490, 127.3836), tettoia = true },
        { name = "[6] Panorama Dr", coords = vector4(-1292.6680, -1127.3707, 6.2786, 89.5662), npcCoords = vector4(-1295.1761, -1127.0670, 6.2991, 97.7511), tettoia = true },
        { name = "[7] Little Bighorn Ave", coords = vector4(-1381.3937, -946.0123, 9.8771, 125.3824), npcCoords = vector4(-1383.4170, -947.3137, 9.8792, 130.1860), tettoia = true },
        { name = "[8] Elgin Ave", coords = vector4(-1355.8345, -874.0199, 15.6809, 50.1555), npcCoords = vector4(-1358.2117, -871.7244, 15.6794, 48.1081), tettoia = true },
        { name = "[9] Elgin Ave", coords = vector4(-1216.5956, -892.9819, 12.7176, 36.2033), npcCoords = vector4(-1218.1511, -890.6096, 12.6939, 35.4636), tettoia = true },
        { name = "[10] Elgin Ave", coords = vector4(-1115.9039, -952.0914, 2.5155, 302.9799), npcCoords = vector4(-1113.5000, -950.3812, 2.5396, 302.9082), tettoia = true },
        { name = "[11] Elgin Ave", coords = vector4(-1007.8320, -1137.0150, 2.1701, 308.0923), npcCoords = vector4(-1005.1799, -1135.3351, 2.1969, 302.0254), tettoia = true },
        { name = "[12] Stazione ATAC Roma", coords = vector4(460.96, -603.15, 28.50, 0.0), npcCoords = vector4(471.13, -610.07, 28.50, 355.71), tettoia = false },
    },
    ["Zona_Centrale"] = {
        { name = "[1] Elgin Ave", coords = vector4(397.4721, -726.0078, 29.3008, 273.9338), npcCoords = vector4(399.0692, -725.8777, 29.2836, 273.6416), tettoia = true },
        { name = "[2] Los Santos Freeway", coords = vector4(347.4024, -838.3031, 29.2916, 181.9658), npcCoords = vector4(347.6525, -840.1407, 29.2916, 184.8089), tettoia = true },
        { name = "[3] Panorama Dr", coords = vector4(142.3012, -851.2651, 30.8502, 251.3767), npcCoords = vector4(144.1684, -851.9000, 30.8333, 251.0651), tettoia = true },
        { name = "[4] Little Bighorn Ave", coords = vector4(-78.7300, -914.1179, 29.3412, 161.2300), npcCoords = vector4(-79.4258, -915.7698, 29.3392, 158.5747), tettoia = true },
        { name = "[5] Elgin Ave", coords = vector4(-80.2086, -648.8998, 36.2624, 68.3984), npcCoords = vector4(-81.5852, -648.4216, 36.2624, 71.4998), tettoia = true },
        { name = "[6] Elgin Ave", coords = vector4(63.6696, -309.7003, 47.0122, 339.8897), npcCoords = vector4(64.2983, -308.1080, 47.0071, 338.8979), tettoia = true },
        { name = "[7] Elgin Ave", coords = vector4(248.7293, -568.7484, 43.2723, 248.8412), npcCoords = vector4(250.6727, -569.4807, 43.2695, 249.4485), tettoia = true },
        { name = "[8] Elgin Ave", coords = vector4(223.2952, -858.1418, 30.1477, 344.2962), npcCoords = vector4(223.9132, -856.4973, 30.1470, 338.9311), tettoia = true },
        { name = "[9] Elgin Ave", coords = vector4(334.4502, -774.7133, 29.2705, 71.4540), npcCoords = vector4(333.0867, -774.2424, 29.2724, 72.2032), tettoia = true },
        { name = "[10] Stazione ATAC Roma", coords = vector4(460.96, -603.15, 28.50, 0.0), npcCoords = vector4(471.13, -610.07, 28.50, 355.71), tettoia = false },
    },
    ["San_Basilio"] = {
        { name = "[1] Elgin Ave", coords = vector4(166.2472, -1352.5448, 29.3045, 231.5916), npcCoords = vector4(167.7491, -1353.6539, 29.3047, 233.2240), tettoia = true },
        { name = "[2] Los Santos Freeway", coords = vector4(244.9697, -1473.1807, 29.2916, 317.8577), npcCoords = vector4(245.7553, -1471.8829, 29.2730, 322.8144), tettoia = true },
        { name = "[3] Panorama Dr", coords = vector4(389.1527, -1593.7336, 29.2916, 327.6874), npcCoords = vector4(390.2795, -1592.4097, 29.2916, 320.7498), tettoia = true },
        { name = "[4] Little Bighorn Ave", coords = vector4(317.4501, -1777.7517, 28.5572, 230.9077), npcCoords = vector4(318.4695, -1778.5802, 28.5516, 230.7061), tettoia = true },
        { name = "[5] Elgin Ave", coords = vector4(209.5831, -1782.0682, 29.0493, 136.8764), npcCoords = vector4(208.3731, -1783.4867, 29.0008, 139.5699), tettoia = true },
        { name = "[6] Elgin Ave", coords = vector4(130.0914, -1807.0101, 27.6296, 230.7002), npcCoords = vector4(131.3242, -1808.1477, 27.6151, 227.2303), tettoia = true },
        { name = "[7] Elgin Ave", coords = vector4(81.1640, -1932.0919, 20.7253, 321.6542), npcCoords = vector4(82.3748, -1930.8616, 20.7330, 314.9305), tettoia = true },
        { name = "[8] Elgin Ave", coords = vector4(-174.5463, -1647.2227, 33.3597, 92.1823), npcCoords = vector4(-176.3451, -1647.3676, 33.3169, 92.6118), tettoia = true },
        { name = "[9] Elgin Ave", coords = vector4(-25.7489, -1471.4924, 30.9180, 6.7368), npcCoords = vector4(-25.8457, -1470.2833, 30.9164, 4.5836), tettoia = true },
        { name = "[10] Elgin Ave", coords = vector4(203.7450, -1360.5970, 29.2839, 58.0303), npcCoords = vector4(202.2248, -1359.6147, 29.2698, 56.9541), tettoia = true },
        { name = "[11] Elgin Ave", coords = vector4(238.6742, -1209.1235, 29.3107, 101.2474), npcCoords = vector4(236.6368, -1209.3282, 29.3279, 96.8720), tettoia = true },
        { name = "[12] Stazione ATAC Roma", coords = vector4(460.96, -603.15, 28.50, 0.0), npcCoords = vector4(471.13, -610.07, 28.50, 355.71), tettoia = false },
    },
    ["Termini"] = {
        { name = "[1] Elgin Ave", coords = vector4(-661.2917, -1238.2747, 10.6101, 119.0482), npcCoords = vector4(-663.5256, -1239.5428, 10.6114, 119.5771), tettoia = true },
        { name = "[2] Los Santos Freeway", coords = vector4(-844.3271, -896.7078, 16.0786, 84.1523), npcCoords = vector4(-846.2450, -896.8056, 16.0535, 93.4530), tettoia = true },
        { name = "[3] Panorama Dr", coords = vector4(-850.3260, -690.5358, 27.7317, 92.5342), npcCoords = vector4(-851.9771, -690.5167, 27.7322, 88.8432), tettoia = true },
        { name = "[4] Little Bighorn Ave", coords = vector4(-735.9674, -625.1795, 30.2526, 90.8623), npcCoords = vector4(-737.3864, -625.1306, 30.2523, 87.7671), tettoia = true },
        { name = "[5] Elgin Ave", coords = vector4(-337.1334, -674.0089, 32.2696, 3.2019), npcCoords = vector4(-337.0582, -671.7611, 32.2714, 357.6173), tettoia = true },
        { name = "[6] Elgin Ave", coords = vector4(-246.5436, -361.1009, 30.0074, 106.5665), npcCoords = vector4(-248.1041, -361.4457, 30.0104, 101.9858), tettoia = true },
        { name = "[7] Elgin Ave", coords = vector4(-435.1070, -170.5446, 37.4005, 119.8958), npcCoords = vector4(-436.6767, -171.3409, 37.4275, 116.7000), tettoia = true },
        { name = "[8] Elgin Ave", coords = vector4(-616.8009, -216.8174, 37.1652, 303.6964), npcCoords = vector4(-615.2148, -215.9370, 37.1582, 298.5807), tettoia = true },
        { name = "[9] Elgin Ave", coords = vector4(-743.2409, -319.2971, 36.3974, 154.9830), npcCoords = vector4(-744.2511, -321.6903, 36.3561, 158.7595), tettoia = true },
        { name = "[10] Elgin Ave", coords = vector4(-928.8035, -290.8632, 39.6364, 211.7326), npcCoords = vector4(-928.1097, -292.5494, 39.6523, 206.1799), tettoia = true },
        { name = "[11] Elgin Ave", coords = vector4(-1257.11, -341.72, 36.82, 27.2247), npcCoords = vector4(-1257.5, -341.17, 35.91, 25.19), tettoia = true },
        { name = "[12] Stazione ATAC Roma", coords = vector4(460.96, -603.15, 28.50, 0.0), npcCoords = vector4(471.13, -610.07, 28.50, 355.71), tettoia = false },
    },
    ["Diramazione_Sud"] = {
        { name = "[1] Elgin Ave", coords = vector4(-1931.8959, 679.6765, 125.8947, 230.5359), npcCoords = vector4(-1930.3651, 678.4508, 125.8328, 231.4540), tettoia = true },
        { name = "[2] Los Santos Freeway", coords = vector4(-1901.9670, 162.8679, 81.9355, 316.1604), npcCoords = vector4(-1900.7278, 164.1249, 81.9157, 315.0937), tettoia = true },
        { name = "[3] Panorama Dr", coords = vector4(-2285.0959, 378.5113, 174.6016, 51.8481), npcCoords = vector4(-2286.5637, 379.6416, 174.6016, 52.5223), tettoia = true },
        { name = "[4] Little Bighorn Ave", coords = vector4(-1708.5115, 86.3012, 65.6789, 18.4359), npcCoords = vector4(-1709.2075, 88.0222, 65.7130, 22.1277), tettoia = true },
        { name = "[5] Elgin Ave", coords = vector4(-1425.4976, 228.4354, 59.7324, 310.5526), npcCoords = vector4(-1424.1200, 229.4680, 59.7669, 306.3567), tettoia = true },
        { name = "[6] Elgin Ave", coords = vector4(-1446.0576, 21.6649, 52.5193, 280.1470), npcCoords = vector4(-1444.2378, 22.0610, 52.5302, 282.3335), tettoia = true },
        { name = "[7] Elgin Ave", coords = vector4(-1455.6478, -145.7022, 49.8874, 307.4951), npcCoords = vector4(-1454.1498, -144.5872, 49.8930, 306.7467), tettoia = true },
        { name = "[8] Elgin Ave", coords = vector4(-1400.6328, -279.3503, 43.4659, 223.3086), npcCoords = vector4(-1399.5166, -280.7171, 43.4648, 218.8248), tettoia = true },
        { name = "[9] Elgin Ave", coords = vector4(-1554.1888, -314.8554, 47.1200, 235.7060), npcCoords = vector4(-1552.6294, -315.8885, 47.1421, 236.1126), tettoia = true },
        { name = "[10] Elgin Ave", coords = vector4(-1731.4340, -340.2717, 46.8414, 168.5135), npcCoords = vector4(-1731.8391, -342.0460, 46.8294, 166.9884), tettoia = true },
        { name = "[11] Elgin Ave", coords = vector4(-2176.3359, -297.1994, 12.7386, 255.4525), npcCoords = vector4(-2174.6282, -297.6614, 12.7556, 254.6729), tettoia = true },
        { name = "[12] Stazione ATAC Roma", coords = vector4(460.96, -603.15, 28.50, 0.0), npcCoords = vector4(471.13, -610.07, 28.50, 355.71), tettoia = false },
    },
}

Config.Missions = {
    {
        id = "downtown_route",
        name = "Downtown Express",
        difficulty = "easy",
        minLevel = 1,
        payment = 1500,
        xp = 250,
        stops = "downtown_stops",
        vehicleModel = "bus",
        vehicleSpawn = vector4(462.2318, -612.0518, 28.4997, 224.4843),
    },
    {
        id = "Ostia_route",
        name = "Ostia Express",
        difficulty = "easy",
        minLevel = 1,
        payment = 1500,
        xp = 250,
        stops = "Ostia",
        vehicleModel = "bus",
        vehicleSpawn = vector4(462.2318, -612.0518, 28.4997, 224.4843),
    },
    {
        id = "Zona_Centrale",
        name = "Zona Centrale",
        difficulty = "easy",
        minLevel = 1,
        payment = 1500,
        xp = 250,
        stops = "Zona_Centrale",
        vehicleModel = "bus",
        vehicleSpawn = vector4(462.2318, -612.0518, 28.4997, 224.4843),
    },
    {
        id = "San_Basilio",
        name = "San Basilio",
        difficulty = "easy",
        minLevel = 1,
        payment = 1500,
        xp = 250,
        stops = "San_Basilio",
        vehicleModel = "bus",
        vehicleSpawn = vector4(462.2318, -612.0518, 28.4997, 224.4843),
    },
    {
        id = "Termini",
        name = "Termini",
        difficulty = "medium",
        minLevel = 1,
        payment = 1500,
        xp = 250,
        stops = "Termini",
        vehicleModel = "bus",
        vehicleSpawn = vector4(462.2318, -612.0518, 28.4997, 224.4843),
    },
    {
        id = "Diramazione_Sud",
        name = "Diramazione Sud",
        difficulty = "medium",
        minLevel = 1,
        payment = 1500,
        xp = 250,
        stops = "Diramazione_Sud",
        vehicleModel = "bus",
        vehicleSpawn = vector4(462.2318, -612.0518, 28.4997, 224.4843),
    },
    {
        id = "town_stops",
        name = "Town Express",
        difficulty = "medium",
        minLevel = 2,
        payment = 1900,
        xp = 350,
        stops = "town_stops",
        vehicleModel = "coach",
        vehicleSpawn = vector4(462.2318, -612.0518, 28.4997, 224.4843),
    },
}

Config.DifficultyColors = {
    ["easy"] = "#3BF287",
    ["medium"] = "#F2D53B",
    ["hard"] = "#F25B3B",
}

Config.Language = {
    ["bus_job"] = "Lavoro Autobus",
    ["search_mission"] = "Cerca Missione...",
    ["accept_mission"] = "Accetta Missione",
    ["close"] = "Chiudi",
    ["level"] = "Livello",
    ["xp"] = "XP",
    ["next_stop"] = "Prossima Fermata",
    ["passenger_status"] = "Stato Passeggeri",
    ["remaining_stops"] = "Fermate Rimanenti",
    ["stops"] = "Fermate",
    ["passengers"] = "Passeggeri",

    ["ui_vehicle_state"] = "STATO VEICOLO",
    ["ui_remaining_stops"] = "FERMATE",
    ["ui_time_left"] = "TEMPO",
    ["ui_next_stop"] = "PROSSIMA FERMATA",
    ["ui_passengers_count"] = "NUMERO PASSEGGERI",
    ["ui_passengers_state"] = "STATO PASSEGGERI",

    ["ui_state_perfect_icon"] = "../ui/img/state-perfect.png",
    ["ui_state_perfect_healthText"] = "Veicolo Perfetto",
    ["ui_state_perfect_penaltyText"] = "",
    ["ui_state_good_icon"] = "../ui/img/state-good.png",
    ["ui_state_good_healthText"] = "Veicolo Buono",
    ["ui_state_good_penaltyText"] = "-10% Ricompensa",
    ["ui_state_fair_icon"] = "../ui/img/state-fair.png",
    ["ui_state_fair_healthText"] = "Veicolo Danneggiato",
    ["ui_state_fair_penaltyText"] = "-20% Ricompensa",
    ["ui_state_poor_icon"] = "../ui/img/state-poor.png",
    ["ui_state_poor_healthText"] = "Veicolo Molto Danneggiato",
    ["ui_state_poor_penaltyText"] = "-50% Ricompensa",
    ["ui_state_fail_icon"] = "../ui/img/state-fail.png",
    ["ui_state_fail_healthText"] = "Veicolo Distrutto",
    ["ui_state_fail_penaltyText"] = "Missione Fallita",

    ["difficulty_easy"] = "Facile",
    ["difficulty_medium"] = "Medio",
    ["difficulty_hard"] = "Difficile",
    ["difficulty_unknown"] = "Sconosciuto",

    ["mission_locked"] = "Sbloccabile al Livello %s",
    ["mission_level_required"] = "Livello %s+",
    ["mission_reward"] = "Ricompensa",

    ["mission_started_title"] = "Missione Iniziata",
    ["mission_started_description"] = "Vai alla prima fermata.",
    ["mission_started_soundEffect"] = "",

    ["mission_cancelled_title"] = "Missione Annullata",
    ["mission_cancelled_description"] = "Sei rimasto lontano dal bus troppo a lungo.",
    ["mission_cancelled_soundEffect"] = "",

    ["level_up"] = "Congratulazioni! Sei salito di livello nel lavoro da autobus. Nuovo livello: %s",

    ["stop_approaching"] = "Fermata in avvicinamento, passeggeri in attesa...",

    ["stop_arrived_title"] = "Sei arrivato al capolinea!",
    ["stop_arrived_description"] = "Parcheggia il bus dove indicato e attendi.",
    ["stop_arrived_soundEffect"] = "",

    ["stop_forced_unload_pending"] = "Fermata prenotata: apri le porte per far scendere i passeggeri.",
    ["stop_waiting"] = "%s passeggeri in attesa alla fermata. Avvicinati e premi [E] o [H] per farli salire.",

    ["bus_full"] = "Bus pieno! I passeggeri scenderanno alla prossima fermata...",
    ["bus_full_move"] = "Bus pieno! Procedi alla prossima fermata per far scendere i passeggeri.",

    ["passenger_unloading_title"] = "Scaricamento Passeggeri",
    ["passenger_unloading_description"] = "Rimani fermo e aspetta.",
    ["passenger_unloading_soundEffect"] = "",

    ["passenger_loading"] = "Passeggeri in salita...",
    ["passenger_startloading"] = "Apri le porte del bus per far salire i passeggeri.",
    ["passenger_unloaded"] = "Passeggero sceso. Rimasti: %s",
    ["passengers_unloaded"] = "%s passeggeri scesi. Passeggeri rimanenti: %s",

    ["enter_bus"] = "Devi salire sul bus!",

    ["stop_bus_title"] = "Carica/scarica i passeggeri",
    ["stop_bus_description"] = "Fermati completamente per caricare/scaricare i passeggeri!",
    ["stop_bus_soundEffect"] = "",

    ["bus_moving"] = "Il bus è in movimento! Fermati alla fermata per scaricare i passeggeri.",

    ["return_to_bus_title"] = "Torna al bus",
    ["return_to_bus_description"] = "La missione verrà annullata se non torni entro 30 secondi.",
    ["return_to_bus_soundEffect"] = "",

    ["parking_stop"] = "FERMATA PARCHEGGIO",

    ["heading_to_parking_title"] = "Torna al deposito",
    ["heading_to_parking_description"] = "Tutti i passeggeri sono scesi! Procedi al capolinea e parcheggia il bus.",
    ["heading_to_parking_soundEffect"] = "",

    ["stop_action_text"] = "Carica/Scarica Passeggeri",
    ["stop_vehicle_text"] = "Rallenta e fermati alla fermata",
    ["last_stop_text"] = "Ultima Fermata - Parcheggia",

    ["MF_time_expired_title"] = "Missione Fallita",
    ["MF_time_expired_description"] = "Hai impiegato troppo tempo tra le fermate.",
    ["MF_time_expired_soundEffect"] = "",

    ["MF_bus_damaged_title"] = "Missione Fallita",
    ["MF_bus_damaged_description"] = "Il bus è stato danneggiato oltre il limite consentito.",
    ["MF_bus_damaged_soundEffect"] = "",

    ["bus_damaged_title"] = "Veicolo danneggiato",
    ["bus_damaged_description"] = "I passeggeri sono meno soddisfatti e il tuo compenso potrebbe essere ridotto.",
    ["bus_damaged_soundEffect"] = "",

    ["booked_stop_scheduled_title"] = "Fermata Prenotata",
    ["booked_stop_scheduled_description"] = "Uno o più passeggeri scenderanno alla prossima fermata.",
    ["booked_stop_scheduled_soundEffect"] = "campanello_bus.mp3",

    ["doors_open_title"] = "Hai aperto le porte",
    ["doors_open_description"] = "Attendi che i passeggeri salgano/scendano.",
    ["doors_close_title"] = "Hai chiuso le porte",
    ["doors_close_description"] = "Procedi alla prossima fermata.",
    ["doors_open_soundEffect"] = "porte_bus.mp3",
    ["doors_close_soundEffect"] = "porte_bus.mp3",
    ["doors_moving_title"] = "Non puoi aprire le porte in movimento!",
    ["doors_moving_description"] = "Fermati completamente per aprire le porte.",
    ["doors_moving_soundEffect"] = "",
    ["doors_auto_closed_title"] = "",
    ["doors_auto_closed_description"] = "",
    ["doors_auto_closed_soundEffect"] = "",

    ["temp_hot_title"] = "Fa caldo nel bus!",
    ["temp_hot_description"] = "I passeggeri hanno caldo! Accendi l'aria condizionata.",
    ["temp_hot_soundEffect"] = "",

    ["temp_cold_title"] = "Fa freddo nel bus!",
    ["temp_cold_description"] = "I passeggeri hanno freddo! Accendi il riscaldamento.",
    ["temp_cold_soundEffect"] = "",

    ["performing_booked_stop_title"] = "Rimani fermo",
    ["performing_booked_stop_description"] = "I passeggeri che hanno prenotato la fermata stanno scendendo",
    ["performing_booked_stop_soundEffect"] = "",
    ["MF_passengers_failed_title"] = "Missione Fallita",
    ["MF_passengers_failed_description"] = "I passeggeri sono troppo insoddisfatti.",
    ["MF_passengers_failed_soundEffect"] = "",

    ["last_leg_open_title"] = "Ultima fermata!",
    ["last_leg_open_description"] = "Apri le porte per far scendere tutti i passeggeri.",
    ["last_leg_open_soundEffect"] = "",

    ["bus_overspeed_title"] = "Guida più lentamente!",
    ["bus_overspeed_description"] = "I passeggeri si stanno spaventando a causa della tua guida spericolata.",
    ["bus_overspeed_soundEffect"] = "",
}