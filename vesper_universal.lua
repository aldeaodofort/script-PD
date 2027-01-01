--[[
================================================================================
  VESPER  --  Universal build  (Roblox / Luau -- any game)
  Version 1.1.6  |  single-file build: GUI + runtime
  -----------------------------------------------------------------------------
  Load    : loadstring(game:HttpGet("https://raw.githubusercontent.com/aldeaodofort/script-PD/refs/heads/main/loader.lua"))()
            no seletor do loader, escolha "Universal (any game)"
  Unload  : Settings -> Unload   |   getgenv().VESPER:Unload()
  Folder  : vesper/  (configs em vesper/configs/<nome>.json)
  -----------------------------------------------------------------------------
  Build universal: roda em qualquer jogo Roblox (sem trava de CreatorId).
  Recursos que dependem dos modulos do Project Delta (Bullet/FPS, FLE,
  remotes, loot, minas) detectam a ausencia e ficam inertes; ESP de players,
  aimbot de camera, FOV circles, HUD, tema e configs funcionam em qualquer jogo.
  Otimizada para qualquer jogo: sem a pasta Modules do PD o getgc nao roda;
  loops com early-out quando o recurso esta desligado; scan de minas com
  backoff fora do PD; cache de IA/veiculo e world so quando ligados; FOV
  circles so escrevem propriedade quando o valor muda.
================================================================================
]]

if not game:IsLoaded() then game.Loaded:Wait() end

-- universal: sem checagem de CreatorId/PlaceId -- roda em qualquer jogo
-- IS_DELTA so liga atalhos/otimizacoes especificas do Project Delta (nunca barra a execucao)
local IS_DELTA = false
pcall(function() IS_DELTA = game.CreatorId == 3765739 end)

local genv = (getgenv and getgenv()) or _G
if type(genv.VESPER) == "table" and type(genv.VESPER.Unload) == "function" then
    pcall(genv.VESPER.Unload)
end

--==============================================================================
-- 1. SERVICES
--==============================================================================
local Players            = game:GetService("Players")
local RunService         = game:GetService("RunService")
local UserInputService   = game:GetService("UserInputService")
local Workspace          = game:GetService("Workspace")
local Lighting           = game:GetService("Lighting")
local ReplicatedStorage  = game:GetService("ReplicatedStorage")
local TweenService       = game:GetService("TweenService")
local HttpService        = game:GetService("HttpService")
local Terrain            = Workspace:FindFirstChild("Terrain")

local LocalPlayer = Players.LocalPlayer
local Camera      = Workspace.CurrentCamera

local function log(...)
    print("[VESPER]", ...)
end

--==============================================================================
-- 2. EXECUTOR SHIMS
--==============================================================================
local getgcFn           = getgc
local getrawmetatableFn = getrawmetatable
local setreadonlyFn     = setreadonly
local checkcallerFn     = checkcaller
local getnamecallFn     = getnamecallmethod
local identifyFn        = identifyexecutor
local mouse1pressFn     = mouse1press
local mouse1releaseFn   = mouse1release
local firetouchFn       = firetouchinterest
local sethiddenFn       = sethiddenproperty
local isfileFn          = isfile
local readfileFn        = readfile
local writefileFn       = writefile
local makefolderFn      = makefolder
local isfolderFn        = isfolder

local function hasExecutorApi()
    return type(getgcFn) == "function"
        and type(getrawmetatableFn) == "function"
        and type(setreadonlyFn) == "function"
        and type(checkcallerFn) == "function"
        and type(getnamecallFn) == "function"
end

if not hasExecutorApi() then
    warn("[VESPER] executor sem APIs necessarias (getgc/getrawmetatable/setreadonly/checkcaller/getnamecallmethod)")
    return
end

local function executorName()
    if type(identifyFn) == "function" then
        local ok, name = pcall(identifyFn)
        if ok and name then return tostring(name) end
    end
    return "unknown"
end

local FOLDER = "vesper"
local CONFIG_DIR = FOLDER .. "/configs"

local function ensureFolder(path)
    if type(makefolderFn) ~= "function" or type(isfolderFn) ~= "function" then return false end
    if not isfolderFn(path) then pcall(makefolderFn, path) end
    return isfolderFn(path)
end

local function configFilesAvailable()
    return type(isfileFn) == "function" and type(readfileFn) == "function"
        and type(writefileFn) == "function" and type(makefolderFn) == "function"
end

--==============================================================================
-- 3. STATE
--==============================================================================
local State = {
    alive = true,
    started = os.clock(),
    version = "1.1.6",
    build = "universal",
    isDelta = IS_DELTA,
    char = nil,
    root = nil,
    hum = nil,
    modules = { Bullet = nil, FPS = nil },
    orig = {},
    conns = {},
    hooksInstalled = false,
    target = nil,          -- melhor alvo (aimbot)
    targetPart = nil,
    silentTarget = nil,
    silentPart = nil,
    lastScan = 0,
    resolving = false,
    reverseResolving = false,
    hitLog = {},
    savedFov = nil,
    world = {},            -- originais salvos (fog, bloom, etc.)
    esp = {},              -- cache de instancias ESP
    highlights = {},       -- cache de highlights
    lastNotifyHit = 0,
    renderThread = nil,
    heartThread = nil,
    scanThread = nil,
    espThread = nil,
    worldThread = nil,
    unloaded = false,
}

local function bindCharacter(char)
    State.char = char
    State.root = char and char:FindFirstChild("HumanoidRootPart") or nil
    State.hum  = char and char:FindFirstChild("Humanoid") or nil
end

bindCharacter(LocalPlayer.Character)

local charConn = LocalPlayer.CharacterAdded:Connect(function(char)
    bindCharacter(char)
    task.defer(function()
        task.wait(0.25)
        if State.char ~= char then return end
        State.root = char:FindFirstChild("HumanoidRootPart")
        State.hum = char:FindFirstChild("Humanoid")
    end)
end)
table.insert(State.conns, charConn)

local function refreshChar()
    local char = LocalPlayer.Character
    if char ~= State.char then bindCharacter(char) end
    if not State.root or not State.root.Parent then
        State.root = char and char:FindFirstChild("HumanoidRootPart") or nil
    end
    if not State.hum or not State.hum.Parent then
        State.hum = char and char:FindFirstChild("Humanoid") or nil
    end
    return State.char, State.root, State.hum
end

local function isAlive()
    local char, root, hum = refreshChar()
    if not char or not root or not hum then return false end
    return hum.Health > 0
end

--==============================================================================
-- 4. CONSTANTS
--==============================================================================
local AiNames = {
    "OccupantSoldier", "OccupantSniper", "OccupantSurveyTeam",
    "HighwayBandit", "WastelandBandit", "Anton", "Death", "Dozer",
    "AntonGuard", "Whisper", "SniperBandit", "ScavKing", "Scav", "UNOSoldier",
}

local AiNameSet = {}
for _, n in ipairs(AiNames) do AiNameSet[n] = true end

local MineNames = {
    "OutpostLandmines", "OutpostClaymores", "HeliCrashClaymores",
    "BridgeClaymores", "PMN2", "MON50",
}

local MineNameSet = {}
for _, n in ipairs(MineNames) do MineNameSet[n] = true end

local BodyParts = { "Head", "UpperTorso", "LeftUpperArm", "RightUpperArm", "LeftUpperLeg", "RightUpperLeg" }

local function refreshBodyParts()
    local char = State.char
    if not char then return end
    local list = {}
    for _, v in ipairs(char:GetChildren()) do
        if v:IsA("MeshPart") then
            local n = v.Name
            if not (n:find("Hand") or n:find("Foot") or n:find("Lower")) then
                table.insert(list, n)
            end
        end
    end
    if #list > 0 then BodyParts = list end
end
refreshBodyParts()

local PART_OPTIONS = {
    "Head", "HumanoidRootPart", "UpperTorso",
    "LeftUpperArm", "RightUpperArm", "LeftUpperLeg", "RightUpperLeg",
    "Random", "Random (Weighted)", "Highest",
}

local SPEED_MODES = { "WalkSpeed", "Translate", "CFrame" }
local RESOLVER_MODES = { "On Shot", "On Toggle" }
local RESOLVER_AXES = { "Y", "X", "Z" }
local AUTOSHOT_MODES = { "Crosshair", "Center", "FOV" }
local SKIN_MATERIALS = { "SmoothPlastic", "Neon", "ForceField", "Glass", "Metal", "Plastic", "Granite", "Marble" }

-- precos hardcoded (itens sem atributo Price confiavel)
local ItemPrices = {
    Rags = 25, Rubles = 1000000, FlareGun = 500000, TitanShield = 500000,
    TimerWolfSuppressor = 100000, GPU = 100000, SPSh44 = 100000, ["338AP"] = 100000,
    IOTV4 = 100000, M4 = 100000, SOCOM556 = 100000, Lvl4Plate = 100000, QuadNVG = 100000,
    FastMT = 50000, JPC = 50000, AsVal = 50000, RepairKit = 50000,
    Radio = 100000, DAGR = 100000,
}

--==============================================================================
-- 5. CONFIG DEFAULTS
--==============================================================================
local function defaultConfig()
    return {
        -- ================= AIMBOT =================
        aimbot = true,
        aimbot_speed = 10,
        aimbot_fov = 120,
        aimbot_maxdist = 500,
        aimbot_vischeck = true,
        aimbot_wallbang = false,
        aimbot_players = true,
        aimbot_ai = true,
        aimbot_vehicles = false,
        aimbot_part = "Head",
        aimbot_prediction = true,
        aimbot_dynamic_fov = false,
        aimbot_fov_circle = true,
        aimbot_smart = true,
        aimbot_sticky = true,
        aimbot_hsr = false,

        -- ================= SILENT =================
        silent = true,
        silent_hitchance = 100,
        silent_fov = 140,
        silent_fov_circle = true,
        silent_fov_glow = true,
        silent_vischeck = true,
        silent_wallbang = false,
        silent_maxdist = 500,
        silent_players = true,
        silent_ai = true,
        silent_vehicles = false,
        silent_part = "Head",
        silent_prediction = true,
        silent_dynamic_fov = false,
        silent_hsr = false,
        silent_smart = true,
        silent_sticky = true,
        -- metodo 2 do silent: redireciona o hit reportado (ProjectileInflict) para a
        -- parte eleita, mesmo se o CreateBullet ignorar o CFrame do aimPart
        silent_redirect = true,

        -- ============== MANIPULATION ==============
        resolver = true,
        resolver_mode = "On Shot",
        resolver_amount = 12,
        resolver_axis = "Y",
        resolver_body = true,
        resolver_origin = true,
        reverse_resolver = false,
        reverse_resolver_mode = "On Shot",
        reverse_resolver_amount = 12,
        target_server_pos = true,

        -- ================= WEAPON =================
        nospread = true,
        norecoil = true,
        recoil_override = false,
        recoil_amount = 1,
        nobulletdrop = true,
        nodrag = true,
        nosway = true,
        nobob = true,
        instantlean = true,
        antiobstruction = true,
        autofillmags = true,
        instantequip = true,
        sprintwhileshoot = true,
        ignorewater = true,
        fireunderwater = true,
        noweight = true,
        firerate = true,
        firerate_delay = 0.05,
        multibullet = 1,
        nobolt = true,
        instanade = true,
        forcefiremode = true,
        removeaimrestrictions = true,
        instantreload = true,
        instanthit = true,
        hitoverride = true,
        hitlogs = true,
        hittracers = true,
        skinchanger = false,
        skin_color = { r = 0.55, g = 0.36, b = 0.96 },
        skin_material = "SmoothPlastic",

        -- ================ AUTO SHOT (TRIGGERBOT) ==
        autoshot = true,
        autoshot_mode = "Center",
        autoshot_delay = 0.15,
        autoshot_maxdist = 500,
        autoshot_vischeck = true,
        autoshot_players = true,
        autoshot_ai = true,

        -- ================ MOVEMENT ================
        speed = true,
        speed_val = 60,
        speed_mode = "WalkSpeed",
        jump_override = true,
        jump_val = 50,
        bhop = true,
        omnisprint = true,
        nofall = true,
        nofracture = true,
        spiderman = true,
        antidrown = true,
        gravity_override = false,
        gravity_val = 196.2,
        hipheight_override = false,
        hipheight_val = 2,
        maxangle_override = true,
        maxangle_val = 89,

        -- ================ VISUALS =================
        esp_players = true,
        esp_p_box = true,
        esp_p_name = true,
        esp_p_dist = true,
        esp_p_health = true,
        esp_p_healthbar = true,
        esp_p_kda = true,
        esp_p_uac = true,
        esp_p_highlight = true,
        esp_p_maxdist = 800,

        esp_ai = true,
        esp_ai_box = true,
        esp_ai_name = true,
        esp_ai_dist = true,
        esp_ai_health = true,
        esp_ai_healthbar = true,
        esp_ai_highlight = true,
        esp_ai_maxdist = 500,

        esp_vehicles = true,
        esp_v_name = true,
        esp_v_dist = true,
        esp_v_maxdist = 600,

        esp_corpses = true,
        esp_corpses_maxdist = 150,
        esp_containers = true,
        esp_containers_maxdist = 150,
        esp_exits = true,

        esp_loot = true,
        esp_loot_name = true,
        esp_loot_dist = true,
        esp_loot_price = true,
        esp_loot_dropped = true,
        esp_loot_maxdist = 400,

        esp_keys = true,
        esp_keys_dropped = true,
        esp_keys_doors = true,
        esp_keys_name = true,
        esp_keys_dist = true,
        esp_keys_maxdist = 400,

        esp_refresh = 60,
        esp_textsize = 13,

        col_p_box = { r = 0.93, g = 0.29, b = 0.35 },
        col_p_name = { r = 0.95, g = 0.95, b = 1.0 },
        col_p_dist = { r = 0.72, g = 0.72, b = 0.82 },
        col_p_health = { r = 0.20, g = 0.83, b = 0.60 },
        col_ai_box = { r = 0.98, g = 0.75, b = 0.14 },
        col_ai_name = { r = 0.98, g = 0.90, b = 0.65 },
        col_ai_dist = { r = 0.80, g = 0.72, b = 0.45 },
        col_ai_health = { r = 0.20, g = 0.83, b = 0.60 },
        col_veh = { r = 0.38, g = 0.65, b = 0.98 },
        col_fov = { r = 0.93, g = 0.93, b = 0.96 },
        col_silent_fov = { r = 0.38, g = 0.65, b = 0.98 },
        col_highlight = { r = 0.93, g = 0.93, b = 0.96 },
        col_tracer = { r = 0.93, g = 0.93, b = 0.96 },
        col_corpse = { r = 0.65, g = 0.65, b = 0.72 },
        col_container = { r = 0.98, g = 0.75, b = 0.14 },
        col_exit = { r = 0.20, g = 0.83, b = 0.60 },
        col_loot = { r = 0.98, g = 0.75, b = 0.14 },
        col_key = { r = 0.38, g = 0.65, b = 0.98 },
        col_keydoor = { r = 0.72, g = 0.55, b = 0.98 },

        -- ================= CAMERA =================
        thirdperson = true,
        thirdperson_dist = 8,
        fov_changer = true,
        fov_val = 100,
        zoom = true,
        zoom_val = 30,
        vm_offset = false,
        vm_x = 0,
        vm_y = 0,
        vm_z = 0,

        -- ================= WORLD ==================
        nofog = true,
        fog_override = false,
        fog_density = 0.3,
        fog_start = 0,
        fog_end = 5000,
        nograss = true,
        noclouds = true,
        nobloom = true,
        nofoliage = true,
        noparticles = true,
        tod = false,
        tod_val = 14,
        potato = false,

        -- ============== LOOT / MISC ===============
        hoverloot = true,
        autoloot = true,
        autoloot_price = 1000,
        autoloot_types = {
            Price = true, Barter = true, Keys = true, Weapons = true,
            Attachments = false, Ammo = true, Food = false, Clothing = false,
        },

        mine_manip = true,
        mine_highlight = true,
        mine_remove = false,

        -- =========== PLAYER INVENTORY VIEWER ======
        inv_viewer = true,

        -- ============ LOCATION / MINIMAP ==========
        loc_map = true,
        loc_range = 200,
        loc_players = true,
        loc_vendors = true,
        loc_exits = true,

        -- ================= QUESTS =================
        quest_autoactivate = true,
        quest_autohandover = true,
        quest_autocomplete = true,
        quest_pullvault = true,

        -- ================== UI ====================
        watermark = true,
        keybind_list = true,
        accent = { r = 0.22, g = 0.42, b = 0.95 },
        accent_preset = "Blue",
        theme_mode = "Light",
        ui_scale = 1,
        notify_hits = true,

        -- ================ CONFIG FILES =============
        config_name = "default",
        menu_key = "RightShift",
        autoload = false,
    }
end

local KEY_DEFAULTS = {
    aimbot            = { key = "E",    mode = "Hold" },
    resolver          = { key = "R",    mode = "Toggle" },
    reverse_resolver  = { key = "None", mode = "Toggle" },
    target_server_pos = { key = "G",    mode = "Toggle" },
    speed             = { key = "Q",    mode = "Toggle" },
    spiderman         = { key = "B",    mode = "Toggle" },
    thirdperson       = { key = "V",    mode = "Toggle" },
    zoom              = { key = "Z",    mode = "Toggle" },
    autoshot          = { key = "C",    mode = "Toggle" },
    hoverloot         = { key = "H",    mode = "Toggle" },
    bhop              = { key = "None", mode = "Toggle" },
    inv_viewer        = { key = "MouseButton3", mode = "Toggle" },
    loc_map           = { key = "None", mode = "Toggle" },
}

local function defaultKeys()
    local t = {}
    for flag, d in pairs(KEY_DEFAULTS) do
        t[flag] = { key = d.key, mode = d.mode, down = false, toggled = false }
    end
    t.__menu = { key = "RightShift", mode = "Toggle", down = false, toggled = false }
    return t
end

local Cfg  = defaultConfig()
local Keys = defaultKeys()

-- keybind ativo? (None = sempre ativo; Hold = segurando; Toggle = alternado)
local function kbActive(flag)
    local kb = Keys[flag]
    if not kb or kb.key == "None" or kb.key == "" then return true end
    if kb.mode == "Hold" then return kb.down == true end
    return kb.toggled == true
end

-- feature ligada (toggle + keybind)
local function on(flag)
    if Cfg[flag] ~= true then return false end
    return kbActive(flag)
end

-- binds de mouse: qualquer MouseButtonN exposto pelo Enum (MB1..MB3+)
local MouseBindTypes = {}
for _, item in ipairs(Enum.UserInputType:GetEnumItems()) do
    if item.Name:match("^MouseButton%d+$") then
        MouseBindTypes[item.Name] = item
    end
end

local function isMouseBind(name)
    return name ~= nil and MouseBindTypes[name] ~= nil
end

-- nome do bind a partir do InputObject (teclado = KeyCode.Name; mouse = UserInputType.Name)
local function bindNameFromInput(input)
    if not input then return nil end
    if input.UserInputType == Enum.UserInputType.Keyboard then
        local kc = input.KeyCode
        if kc and kc ~= Enum.KeyCode.Unknown then return kc.Name end
        return nil
    end
    local n = input.UserInputType and input.UserInputType.Name or ""
    if MouseBindTypes[n] then return n end
    return nil
end

local function bindDisplay(name)
    local n = tostring(name or "None")
    local b = n:match("^MouseButton(%d+)$")
    if b then return "MB" .. b end
    return n
end

-- estado fisico do bind (solta Hold que ficou preso quando o jogo perde o foco)
local function bindHeld(name)
    local mt = MouseBindTypes[name]
    if mt then
        local ok, down = pcall(function() return UserInputService:IsMouseButtonPressed(mt) end)
        return ok and down == true
    end
    local ok, kc = pcall(function() return Enum.KeyCode[name] end)
    if ok and kc then
        local ok2, down = pcall(function() return UserInputService:IsKeyDown(kc) end)
        return ok2 and down == true
    end
    return false
end

local function toColor3(t)
    return Color3.new(t.r or 1, t.g or 1, t.b or 1)
end

local function clamp(v, a, b)
    if v < a then return a end
    if v > b then return b end
    return v
end

local function round(v, decimals)
    local m = 10 ^ (decimals or 0)
    return math.floor(v * m + 0.5) / m
end

--==============================================================================
-- 6. MATH / WORLD HELPERS
--==============================================================================
local function screenCenter()
    local vs = Camera and Camera.ViewportSize or Vector2.new(1920, 1080)
    return vs * 0.5
end

-- tempo de voo do projetil (modelo do jogo: desaceleracao 0.013 * v^2 * t^2)
local function TimeToHit(origin, dest, speed, targetVel)
    if not speed or speed <= 0 then return 0 end
    local distance = (origin - dest).Magnitude
    local initialTime = distance / speed
    local finalSpeed = speed - 0.013 * speed ^ 2 * initialTime ^ 2
    if finalSpeed <= 1 then finalSpeed = speed end
    if targetVel and targetVel.Magnitude > 0 then
        local delta = targetVel.Magnitude * initialTime
        return initialTime + (delta / finalSpeed)
    end
    return initialTime + (distance / finalSpeed)
end

local function VelocityPrediction(origin, dest, speed, objVel)
    if not objVel then return dest end
    return dest + (objVel * TimeToHit(origin, dest, speed, objVel))
end

local function DropPrediction(origin, dest, speed, drop)
    return (drop or 0) * TimeToHit(origin, dest, speed) ^ 2
end

-- raycast simples (blacklist: char local, camera, NoCollision)
local function raycast(origin, dir, extraIgnore)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Blacklist
    local filter = { State.char, Camera, Workspace:FindFirstChild("NoCollision") }
    if extraIgnore then
        for _, v in ipairs(extraIgnore) do table.insert(filter, v) end
    end
    params.FilterDescendantsInstances = filter
    params.IgnoreWater = Cfg.ignorewater == true
    local ok, result = pcall(function()
        return Workspace:Raycast(origin, dir, params)
    end)
    if ok then return result end
    return nil
end

-- visibilidade: atravessa PassThrough, Glass, WoodPlanks (como o jogo)
local function isVisible(part, origin)
    if not part or typeof(part) ~= "Instance" then return false end
    if not origin then
        if not Camera then return false end
        origin = Camera.CFrame.Position
    end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Blacklist
    local filter = { State.char, Camera, Workspace:FindFirstChild("NoCollision") }
    params.FilterDescendantsInstances = filter
    params.IgnoreWater = Cfg.ignorewater == true

    local cycles = 0
    while cycles <= 10 do
        local direction = part.Position - origin
        local mag = direction.Magnitude
        if mag < 0.01 then return true end
        local ok, result = pcall(function()
            return Workspace:Raycast(origin, direction.Unit * mag, params)
        end)
        if not ok then return false end
        if not result or not result.Instance then return true end
        local hit = result.Instance
        if not hit:IsA("BasePart") then return false end
        if part.Parent and hit:IsDescendantOf(part.Parent) then return true end
        if hit:GetAttribute("PassThrough")
            or hit.Material == Enum.Material.Glass
            or hit.Material == Enum.Material.WoodPlanks
        then
            table.insert(filter, hit)
            params.FilterDescendantsInstances = filter
            origin = result.Position + direction.Unit * 0.05
        else
            return false
        end
        cycles += 1
    end
    return false
end

--==============================================================================
-- 7. AMMO / WEAPON HELPERS
--==============================================================================
local function getLocalRep()
    local rp = ReplicatedStorage:FindFirstChild("Players")
    return rp and rp:FindFirstChild(LocalPlayer.Name) or nil
end

local function getAmmoTypeInstance(ammoTypeId)
    local list = ReplicatedStorage:FindFirstChild("AmmoTypes")
    if not list then return nil end
    return list:FindFirstChild(tostring(ammoTypeId))
end

-- ammo type da arma equipada (LoadedAmmo -> AmmoType), fallback: magazine
local function getHeldAmmoInfo()
    local rep = getLocalRep()
    if not rep then return nil end
    local inv = rep:FindFirstChild("Inventory")
    local gv = rep:FindFirstChild("Status")
    local eq = gv and gv:FindFirstChild("GameplayVariables")
    local tool = eq and eq:FindFirstChild("EquippedTool")
    local held = tool and tool.Value
    if not held then return nil end
    local invItem = inv and inv:FindFirstChild(held.Name)
    if not invItem then return nil end
    local loaded = invItem:FindFirstChild("LoadedAmmo")
    if loaded and #loaded:GetChildren() > 0 then
        local ammoId = loaded:GetChildren()[1]:GetAttribute("AmmoType")
        local ammo = getAmmoTypeInstance(ammoId)
        if ammo then
            return ammo, ammo:GetAttribute("MuzzleVelocity") or 1000, ammo:GetAttribute("ProjectileDrop") or 0
        end
    end
    local att = invItem:FindFirstChild("Attachments")
    if att then
        for _, c in ipairs(att:GetChildren()) do
            if c:FindFirstChild("LoadedAmmo") then
                local l = c.LoadedAmmo:GetChildren()[1]
                if l then
                    local ammo = getAmmoTypeInstance(l:GetAttribute("AmmoType"))
                    if ammo then
                        return ammo, ammo:GetAttribute("MuzzleVelocity") or 1000, ammo:GetAttribute("ProjectileDrop") or 0
                    end
                end
            end
        end
    end
    return nil, 1000, 0
end

local function getMuzzleSpeed()
    local _, speed = getHeldAmmoInfo()
    return speed or 1000
end

local function getItemPrice(name)
    if ItemPrices[name] then return ItemPrices[name] end
    local list = ReplicatedStorage:FindFirstChild("ItemsList")
    local item = list and list:FindFirstChild(name)
    if item then
        local props = item:FindFirstChild("ItemProperties")
        if props then
            local price = props:GetAttribute("Price")
            if price then return price end
            local itemType = props:GetAttribute("ItemType")
            if itemType == "Key" then return 10000 end
            if itemType == "Keycard" then return 50000 end
        end
    end
    return 0
end

--==============================================================================
-- 8. TARGET PART PICKER
--==============================================================================
local function pickRandomWeighted(char)
    local weights = { Head = 50, HumanoidRootPart = 25, LeftUpperArm = 5, RightUpperArm = 5, LeftUpperLeg = 7.5, RightUpperLeg = 7.5 }
    local total = 0
    for _, w in pairs(weights) do total += w end
    local roll = math.random() * total
    local acc = 0
    for part, w in pairs(weights) do
        acc += w
        if roll <= acc then
            return char:FindFirstChild(part)
        end
    end
    return char:FindFirstChild("Head")
end

local function pickPart(char, mode, hsr)
    if not char then return nil end
    local camPos = Camera and Camera.CFrame.Position or Vector3.zero

    -- HSR (hitbox selection resolver): parte visivel mais proxima do centro da mira, cabeca com prioridade
    if hsr then
        local best, bestScore = nil, 9e9
        for _, name in ipairs(BodyParts) do
            local p = char:FindFirstChild(name)
            if p and p:IsA("BasePart") and isVisible(p, camPos) then
                local score = (p.Position - camPos).Magnitude
                if name == "Head" then score *= 0.8 end
                if score < bestScore then
                    best, bestScore = p, score
                end
            end
        end
        if best then return best end
    end

    if mode == "Random" then
        local list = {}
        for _, name in ipairs(BodyParts) do
            local p = char:FindFirstChild(name)
            if p and p:IsA("BasePart") and isVisible(p, camPos) then table.insert(list, p) end
        end
        if #list > 0 then return list[math.random(1, #list)] end
    elseif mode == "Random (Weighted)" then
        return pickRandomWeighted(char)
    elseif mode == "Highest" then
        local best, bestY = nil, -9e9
        for _, name in ipairs(BodyParts) do
            local p = char:FindFirstChild(name)
            if p and p:IsA("BasePart") and isVisible(p, camPos) and p.Position.Y > bestY then
                best, bestY = p, p.Position.Y
            end
        end
        if best then return best end
    end

    return char:FindFirstChild(mode)
        or char:FindFirstChild("Head")
        or char:FindFirstChild("HumanoidRootPart")
end

--==============================================================================
-- 9. UI LIBRARY -- THEME + CORE
--==============================================================================
-- Visual estilo Restools (Dear ImGui custom): janela com card flutuante, rows
-- separadas por rule de 1px, RoundSwitch, slider com trilho arredondado e
-- accent em gradiente. Paleta escura/clara convertidas de framework/theme.hpp.
local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end

local PAL_DARK = {
    window = rgb(17, 18, 21),      -- #111215
    sidebar = rgb(17, 18, 21),
    panel = rgb(20, 21, 24),
    card = rgb(20, 21, 24),        -- #141518
    over = rgb(22, 22, 25),        -- hover de nav / item ativo
    track = rgb(25, 24, 29),       -- rails, fields, switch off
    line = rgb(27, 28, 31),        -- #1B1C1F separador
    outline = rgb(30, 31, 35),     -- #1E1F23 stroke de card/popup
    well = rgb(16, 15, 18),        -- #100F12
    list = rgb(24, 24, 27),        -- #19181B popup
    tiles = rgb(33, 32, 37),       -- #212025
    text = rgb(248, 248, 250),
    note = rgb(112, 114, 122),
    hint = rgb(122, 124, 132),
    rest = rgb(124, 126, 134),     -- nav inativo
    option = rgb(201, 201, 204),   -- #C9C9CC
    entry = rgb(142, 142, 148),    -- #7C7B7E
    icon = rgb(118, 120, 128),     -- #525356
    info = rgb(100, 102, 110),     -- #47484B
    ring = rgb(51, 52, 55),        -- #333437
    dot = rgb(58, 56, 68),         -- #33313C
    hover = rgb(30, 30, 35),
    danger = rgb(239, 100, 110),
    dangerBg = rgb(38, 19, 23),
    dangerLine = rgb(74, 30, 36),
    dangerText = rgb(248, 113, 113),
    success = rgb(52, 211, 153),
    warn = rgb(251, 191, 36),
    grip = rgb(255, 255, 255),     -- centro do grip do slider
    onText = rgb(255, 255, 255),   -- texto sobre placa accent
    shadow = rgb(0, 0, 0),
    slate = rgb(77, 82, 97),
    blue = rgb(56, 107, 242),
    swOff = rgb(58, 56, 68),
    swThumb = rgb(255, 255, 255),
}

-- paleta clara do Reztools: janela/sidebar shell, painel de conteudo panel,
-- cards/paper brancos, wash de hover, slate no switch ligado e azul #386BF2.
local PAL_LIGHT = {
    window = rgb(227, 227, 227),   -- shell (moldura da janela)
    sidebar = rgb(227, 227, 227),  -- shell (sidebar)
    panel = rgb(240, 240, 240),    -- panel (area de conteudo)
    card = rgb(254, 254, 254),     -- paper (cards)
    over = rgb(238, 238, 238),     -- wash (hover de nav)
    track = rgb(238, 238, 238),    -- wash (rails/campos)
    line = rgb(232, 232, 232),
    outline = rgb(214, 214, 214),
    well = rgb(238, 238, 238),
    list = rgb(254, 254, 254),     -- popup paper
    tiles = rgb(240, 240, 240),
    text = rgb(27, 27, 29),        -- ink
    note = rgb(82, 83, 89),        -- muted
    hint = rgb(122, 124, 130),
    rest = rgb(82, 83, 89),
    option = rgb(40, 41, 45),
    entry = rgb(82, 83, 89),
    icon = rgb(122, 124, 130),
    info = rgb(142, 144, 152),
    ring = rgb(227, 227, 227),
    dot = rgb(180, 182, 188),
    hover = rgb(238, 238, 238),
    danger = rgb(220, 38, 38),
    dangerBg = rgb(254, 242, 242),
    dangerLine = rgb(250, 200, 200),
    dangerText = rgb(185, 28, 28),
    success = rgb(27, 163, 118),
    warn = rgb(180, 83, 9),
    grip = rgb(255, 255, 255),
    onText = rgb(255, 255, 255),
    shadow = rgb(20, 22, 27),
    slate = rgb(77, 82, 97),
    blue = rgb(56, 107, 242),
    swOff = rgb(218, 218, 218),
    swThumb = rgb(254, 254, 254),
}

-- presets de accent: Blue = azul do Reztools (#386BF2); os demais seguem a
-- mesma estrutura {left, mid, right, ring}
local ACCENTS = {
    Blue   = { rgb(50, 76, 195),  rgb(56, 107, 242),  rgb(80, 130, 255),  rgb(56, 107, 242) },
    Violet = { rgb(70, 21, 137),  rgb(130, 50, 196),  rgb(180, 66, 249),  rgb(176, 71, 239) },
    Red    = { rgb(105, 34, 44),  rgb(166, 58, 74),   rgb(221, 64, 90),   rgb(223, 64, 96) },
    Slate  = { rgb(74, 81, 96),   rgb(115, 125, 142), rgb(152, 164, 184), rgb(196, 206, 221) },
    Dark   = { rgb(84, 23, 162),  rgb(120, 54, 203),  rgb(144, 68, 236),  rgb(148, 70, 233) },
}
local ACCENT_PRESET_OPTIONS = { "Blue", "Violet", "Red", "Slate", "Dark", "Custom" }
local THEME_MODE_OPTIONS = { "Light", "Dark" }

-- Theme e a paleta ativa. Fora da UI: Theme.text, Theme.accent, Theme.success,
-- Theme.danger, Theme.warn (notificacoes, hit marker, ESP fallback).
local Theme = {
    MODE = "Light",
    aL = ACCENTS.Blue[1], aM = ACCENTS.Blue[2], aR = ACCENTS.Blue[3],
    accent = ACCENTS.Blue[4],
    accentDark = ACCENTS.Blue[4],
    accentLeft = ACCENTS.Blue[1], accentRight = ACCENTS.Blue[3],
}

local function copyPalette(pal)
    for k, v in pairs(pal) do Theme[k] = v end
    -- aliases legados mantidos para o resto do arquivo
    Theme.bg = Theme.window
    Theme.sidebar = pal.sidebar or Theme.window
    Theme.panel = pal.panel or Theme.card
    Theme.panel2 = Theme.track
    Theme.panel3 = Theme.tiles
    Theme.border = Theme.outline
    Theme.borderSoft = Theme.line
    Theme.sub = Theme.hint
    Theme.muted = Theme.info
    Theme.key = Theme.text
end
copyPalette(PAL_LIGHT)


local UI = {
    Tabs = {},
    TabOrder = {},
    Current = nil,
    Refreshers = {},
    OnChange = {},
    StaticAccent = {},
    Notifs = {},
    NotifOrder = 0,
    Popup = nil,
    Binding = nil,
    DragState = nil,
    Widgets = 0,
    Rows = {},
    Sections = {},
    Query = "",
    FilterMode = "All",
}

local ApplyWorld, ApplyFov, formatMoney

local function new(class, props, parent)
    local inst = Instance.new(class)
    if props then
        for k, v in pairs(props) do inst[k] = v end
    end
    if parent then inst.Parent = parent end
    return inst
end

local function corner(parent, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = typeof(r) == "UDim" and r or UDim.new(0, r or 8)
    c.Parent = parent
    return c
end

local function stroke(parent, color, thickness, transparency)
    local s = Instance.new("UIStroke")
    s.Color = color or Theme.outline
    s.Thickness = thickness or 1
    s.Transparency = transparency or 0
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = parent
    return s
end

local function label(parent, props)
    local p = {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Font = Enum.Font.Gotham,
        TextColor3 = Theme.text,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
    }
    for k, v in pairs(props) do p[k] = v end
    return new("TextLabel", p, parent)
end

local function btn(parent, props)
    local p = {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "",
        Font = Enum.Font.Gotham,
        TextColor3 = Theme.text,
        TextSize = 12,
    }
    for k, v in pairs(props) do p[k] = v end
    return new("TextButton", p, parent)
end

local function guiParent()
    local ok, hui = pcall(function()
        if gethui then return gethui() end
        return nil
    end)
    if ok and hui then return hui end
    return LocalPlayer:WaitForChild("PlayerGui")
end

local function conn(c)
    table.insert(State.conns, c)
    return c
end

UI.conn = conn

function UI:RegisterRefresh(flag, fn)
    self.Refreshers[flag] = self.Refreshers[flag] or {}
    table.insert(self.Refreshers[flag], fn)
end

local function shade(c, f)
    return Color3.new(clamp(c.R * f, 0, 1), clamp(c.G * f, 0, 1), clamp(c.B * f, 0, 1))
end

local function mix(a, b, t)
    return Color3.new(
        clamp(a.R + (b.R - a.R) * t, 0, 1),
        clamp(a.G + (b.G - a.G) * t, 0, 1),
        clamp(a.B + (b.B - a.B) * t, 0, 1)
    )
end

-- liga uma propriedade a um token do tema e registra repaint em ApplyAccent/Troca de tema
local function sk(obj, prop, token)
    obj[prop] = Theme[token]
    table.insert(UI.StaticAccent, function() obj[prop] = Theme[token] end)
    return obj
end
local function skStroke(st, token)
    st.Color = Theme[token]
    table.insert(UI.StaticAccent, function() st.Color = Theme[token] end)
    return st
end

function UI:Static(fn)
    table.insert(self.StaticAccent, fn)
    return fn
end

-- gradiente left -> mid -> right do accent (UIGradient; repintado na troca de tema)
function UI:AccentGradient(parent)
    local g = Instance.new("UIGradient")
    g.Name = "AccentGradient"
    g.Parent = parent
    local function paint()
        g.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Theme.aL),
            ColorSequenceKeypoint.new(0.5, Theme.aM),
            ColorSequenceKeypoint.new(1, Theme.aR),
        })
    end
    paint()
    table.insert(self.StaticAccent, paint)
    return g
end


-- registra uma linha de widget para o filtro/busca
function UI:TrackRow(row, flag, name, sec)
    table.insert(self.Rows, {
        row = row,
        flag = flag,
        label = string.lower(name or ""),
        sec = sec and sec.Frame or nil,
    })
end

-- aplica busca + filtro (All / Enabled / Keybound) em todas as tabs
function UI:ApplyFilters()
    local q = self.Query or ""
    local mode = self.FilterMode or "All"
    local visibleSec = {}
    for _, r in ipairs(self.Rows) do
        local vis = true
        if q ~= "" and not string.find(r.label, q, 1, true) then vis = false end
        if vis and r.flag ~= nil then
            if mode == "Enabled" then
                vis = (Cfg[r.flag] == true)
            elseif mode == "Keybound" then
                local kb = Keys[r.flag]
                vis = (kb ~= nil and kb.key ~= "None")
            end
        end
        if r.row.Visible ~= vis then r.row.Visible = vis end
        if vis and r.sec then visibleSec[r.sec] = true end
    end
    for _, sf in ipairs(self.Sections) do
        local vis = visibleSec[sf] == true
        if sf.Visible ~= vis then sf.Visible = vis end
    end
end

function UI:SetSearch(text)
    local q = string.lower((string.gsub(tostring(text or ""), "^%s*(.-)%s*$", "%1")))
    if q == (self.Query or "") then return end
    self.Query = q
    self:ApplyFilters()
end

function UI:SetFilter(mode)
    self.FilterMode = mode
    if self.FilterSeg and self.FilterSeg.paint then self.FilterSeg.paint() end
    self:ApplyFilters()
end

function UI:RefreshFlag(flag)
    local list = self.Refreshers[flag]
    if list then
        for _, fn in ipairs(list) do pcall(fn) end
    end
end

function UI:RefreshAll()
    for flag, list in pairs(self.Refreshers) do
        if type(flag) == "string" and flag:sub(1, 6) ~= "__key_" then
            for _, fn in ipairs(list) do pcall(fn) end
        end
    end
    if self.RefreshKeys then pcall(self.RefreshKeys, self) end
end

function UI:OnConfigChanged(flag)
    if flag and flag:sub(1, 6) == "__key_" then
        self:RefreshFlag(flag)
        if self.RefreshKeyList then self:RefreshKeyList() end
        return
    end
    self:RefreshFlag(flag)
    local cb = self.OnChange[flag]
    if cb then pcall(cb, Cfg[flag]) end
    if flag == "accent" then
        -- mexer no picker tira do preset e assume o valor custom
        if Cfg.accent_preset ~= "Custom" then
            Cfg.accent_preset = "Custom"
            self:RefreshFlag("accent_preset")
        end
        self:ApplyAccent()
    elseif flag == "accent_preset" then
        local preset = ACCENTS[Cfg.accent_preset]
        if preset then
            Cfg.accent = { r = preset[2].R, g = preset[2].G, b = preset[2].B }
            self:RefreshFlag("accent")
        end
        self:ApplyAccent()
    elseif flag == "theme_mode" then
        self:ApplyAccent()
    elseif flag == "ui_scale" and self.UIScale then
        self.UIScale.Scale = clamp(tonumber(Cfg.ui_scale) or 1, 0.6, 1.6)
    elseif flag == "watermark" and self.Watermark then
        self.Watermark.Visible = Cfg.watermark == true
    elseif flag == "keybind_list" and self.KeyList then
        self.KeyList.Visible = Cfg.keybind_list == true
    end
    if self.FilterMode == "Enabled" and self.ApplyFilters then pcall(self.ApplyFilters, self) end
    if ApplyWorld then pcall(ApplyWorld) end
end

-- aplica paleta (Dark/Light) + accent (preset ou custom) e repinta a UI inteira
function UI:ApplyAccent()
    local mode = (Cfg.theme_mode == "Light") and "Light" or "Dark"
    Theme.MODE = mode
    copyPalette(mode == "Light" and PAL_LIGHT or PAL_DARK)
    local preset = ACCENTS[Cfg.accent_preset]
    if preset and Cfg.accent_preset ~= "Custom" then
        Theme.aL, Theme.aM, Theme.aR, Theme.accent = preset[1], preset[2], preset[3], preset[4]
    else
        local c = toColor3(Cfg.accent)
        Theme.aM = c
        Theme.aL = shade(c, 0.62)
        Theme.aR = Color3.new(
            clamp(c.R * 1.16 + 0.05, 0, 1),
            clamp(c.G * 1.16 + 0.05, 0, 1),
            clamp(c.B * 1.16 + 0.05, 0, 1)
        )
        Theme.accent = c
    end
    Theme.accentLeft, Theme.accentRight = Theme.aL, Theme.aR
    Theme.accentDark = shade(Theme.accent, 0.62)
    self:RefreshAll()
    for _, fn in ipairs(self.StaticAccent) do pcall(fn) end
    if self.KeyListSig ~= nil then self.KeyListSig = "" end
    if self.RefreshKeyList then pcall(self.RefreshKeyList, self) end
    if self.Current then self:SelectTab(self.Current) end
end

function UI:ApplyTheme()
    return self:ApplyAccent()
end


--==============================================================================
-- 10. UI LIBRARY -- WINDOW / TABS / SECTIONS
--==============================================================================
local SBW = 216
local HEADER_H = 64

-- chevron desenhado (2 barras rotacionadas) para dropdowns, user card, etc.
local function makeChevron(parent, pos, token, dir)
    local wrap = new("Frame", {
        Size = UDim2.fromOffset(10, 10),
        Position = pos,
        BackgroundTransparency = 1,
        ZIndex = 4,
    }, parent)
    local function bar(px, py, rot)
        local b = new("Frame", {
            Size = UDim2.fromOffset(1.7, 5),
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromOffset(px, py),
            BackgroundColor3 = Theme[token],
            BorderSizePixel = 0,
            Rotation = rot,
            ZIndex = 5,
        }, wrap)
        corner(b, 0.85)
        table.insert(UI.StaticAccent, function() b.BackgroundColor3 = Theme[token] end)
        return b
    end
    if dir == "right" then
        bar(3.4, 3.5, -45)
        bar(3.4, 6.5, 45)
    else
        bar(3.4, 4.7, -45)
        bar(6.6, 4.7, 45)
    end
    return wrap
end

function UI:Init()
    self.ScreenGui = new("ScreenGui", {
        Name = "VESPER_UI",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        DisplayOrder = 2147483647,
    }, guiParent())

    -- layers (ordem de criacao = ordem de desenho)
    self.EspLayer = new("Frame", { Name = "ESP", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, self.ScreenGui)
    self.FovLayer = new("Frame", { Name = "FOV", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, self.ScreenGui)
    self.Window = new("Frame", {
        Name = "Window",
        Size = UDim2.fromOffset(940, 600),
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = Theme.window,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Active = true,
    }, self.ScreenGui)
    corner(self.Window, 16)
    sk(self.Window, "BackgroundColor3", "window")
    self.WindowStroke = stroke(self.Window, Theme.outline, 1)
    skStroke(self.WindowStroke, "outline")
    self.UIScale = new("UIScale", { Scale = clamp(tonumber(Cfg.ui_scale) or 1, 0.6, 1.6) }, self.Window)

    self.HudLayer = new("Frame", { Name = "HUD", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, self.ScreenGui)
    self.NotifLayer = new("Frame", {
        Name = "Notifs",
        Size = UDim2.new(0, 280, 1, -28),
        Position = UDim2.new(1, -14, 0, 14),
        BackgroundTransparency = 1,
    }, self.ScreenGui)
    new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Right }, self.NotifLayer)
    self.PopupLayer = new("Frame", { Name = "Popups", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, self.ScreenGui)
    self.TooltipLayer = new("Frame", { Name = "Tooltips", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, self.ScreenGui)

    self.TooltipFrame = new("Frame", {
        Size = UDim2.fromOffset(220, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.list,
        BorderSizePixel = 0,
        Visible = false,
        ZIndex = 200,
    }, self.TooltipLayer)
    corner(self.TooltipFrame, 8)
    sk(self.TooltipFrame, "BackgroundColor3", "list")
    skStroke(stroke(self.TooltipFrame, Theme.outline, 1), "outline")
    new("UIPadding", {
        PaddingTop = UDim.new(0, 7), PaddingBottom = UDim.new(0, 7),
        PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10),
    }, self.TooltipFrame)
    self.TooltipText = sk(label(self.TooltipFrame, {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        TextWrapped = true,
        TextSize = 11,
        TextColor3 = Theme.option,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        ZIndex = 201,
    }), "TextColor3", "option")


    -- sidebar: logo, search, separador, nav em pills, bloco do usuario no rodape
    local sidebar = new("Frame", {
        Name = "Sidebar",
        Size = UDim2.new(0, SBW, 1, 0),
        BackgroundColor3 = Theme.sidebar,
        BorderSizePixel = 0,
    }, self.Window)
    sk(sidebar, "BackgroundColor3", "sidebar")

    local logoArea = new("Frame", { Name = "LogoArea", Size = UDim2.new(1, 0, 0, 68), BackgroundTransparency = 1, Active = true }, sidebar)
    local glyph = new("Frame", {
        Name = "Glyph",
        Size = UDim2.fromOffset(30, 30),
        Position = UDim2.fromOffset(16, 18),
        BackgroundColor3 = Theme.aM,
        BorderSizePixel = 0,
        ZIndex = 2,
    }, logoArea)
    corner(glyph, 9)
    self:AccentGradient(glyph)
    sk(glyph, "BackgroundColor3", "aM")
    sk(label(glyph, {
        Text = "V",
        Font = Enum.Font.GothamBold,
        TextSize = 15,
        TextColor3 = Theme.onText,
        Size = UDim2.fromScale(1, 1),
        TextXAlignment = Enum.TextXAlignment.Center,
        ZIndex = 3,
    }), "TextColor3", "onText")
    sk(label(logoArea, {
        Text = "VESPER",
        Font = Enum.Font.GothamBold,
        TextSize = 15,
        TextColor3 = Theme.text,
        Position = UDim2.new(0, 56, 0, 17),
        Size = UDim2.new(1, -62, 0, 18),
        ZIndex = 2,
    }), "TextColor3", "text")
    sk(label(logoArea, {
        Text = "universal build",
        TextSize = 10,
        TextColor3 = Theme.hint,
        Position = UDim2.new(0, 56, 0, 34),
        Size = UDim2.new(1, -62, 0, 13),
        ZIndex = 2,
    }), "TextColor3", "hint")

    -- campo de busca (estilo ListField do Restools: track, lupa, keycap)
    local searchBox = new("Frame", {
        Name = "Search",
        Size = UDim2.new(1, -24, 0, 32),
        Position = UDim2.fromOffset(12, 76),
        BackgroundColor3 = Theme.track,
        BorderSizePixel = 0,
        Active = true,
    }, sidebar)
    corner(searchBox, 8)
    sk(searchBox, "BackgroundColor3", "track")
    local lens = new("Frame", {
        Size = UDim2.fromOffset(9, 9),
        Position = UDim2.fromOffset(11, 10),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 2,
    }, searchBox)
    corner(lens, UDim.new(1, 0))
    skStroke(stroke(lens, Theme.icon, 1.5), "icon")
    local lensHandle = new("Frame", {
        Size = UDim2.fromOffset(1.8, 4.6),
        Position = UDim2.fromOffset(21.2, 18.7),
        BackgroundColor3 = Theme.icon,
        BorderSizePixel = 0,
        Rotation = -45,
        ZIndex = 2,
    }, searchBox)
    corner(lensHandle, 0.9)
    sk(lensHandle, "BackgroundColor3", "icon")
    self.SearchInput = new("TextBox", {
        Name = "SearchInput",
        Size = UDim2.new(1, -64, 1, 0),
        Position = UDim2.new(0, 30, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Font = Enum.Font.Gotham,
        TextSize = 12,
        TextColor3 = Theme.text,
        PlaceholderText = "Search",
        PlaceholderColor3 = Theme.hint,
        ClearTextOnFocus = false,
        Text = "",
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 2,
    }, searchBox)
    sk(self.SearchInput, "TextColor3", "text")
    -- TextBox nao tem evento TextChanged; o sinal certo e o de mudanca da propriedade Text
    self.SearchInput:GetPropertyChangedSignal("Text"):Connect(function()
        self:SetSearch(self.SearchInput.Text)
    end)
    local keyHint = new("Frame", {
        Size = UDim2.fromOffset(20, 18),
        Position = UDim2.new(1, -26, 0.5, -9),
        BackgroundColor3 = Theme.card,
        BorderSizePixel = 0,
        ZIndex = 2,
    }, searchBox)
    corner(keyHint, 5)
    sk(keyHint, "BackgroundColor3", "card")
    skStroke(stroke(keyHint, Theme.line, 1), "line")
    sk(label(keyHint, {
        Text = "/",
        Font = Enum.Font.Code,
        TextSize = 9,
        TextColor3 = Theme.hint,
        Size = UDim2.fromScale(1, 1),
        TextXAlignment = Enum.TextXAlignment.Center,
        ZIndex = 3,
    }), "TextColor3", "hint")

    local ssep = new("Frame", {
        Size = UDim2.new(1, -24, 0, 1),
        Position = UDim2.fromOffset(12, 120),
        BackgroundColor3 = Theme.line,
        BorderSizePixel = 0,
    }, sidebar)
    sk(ssep, "BackgroundColor3", "line")

    self.TabList = new("ScrollingFrame", {
        Name = "TabList",
        Size = UDim2.new(1, 0, 1, -198),
        Position = UDim2.fromOffset(0, 126),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = Theme.line,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
    }, sidebar)
    sk(self.TabList, "ScrollBarImageColor3", "line")
    new("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12), PaddingTop = UDim.new(0, 4) }, self.TabList)
    new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, self.TabList)

    local usep = new("Frame", {
        Size = UDim2.new(1, -24, 0, 1),
        Position = UDim2.new(0, 12, 1, -70),
        BackgroundColor3 = Theme.line,
        BorderSizePixel = 0,
    }, sidebar)
    sk(usep, "BackgroundColor3", "line")
    local userCard = new("Frame", {
        Name = "UserCard",
        Size = UDim2.new(1, 0, 0, 70),
        Position = UDim2.new(0, 0, 1, -70),
        BackgroundTransparency = 1,
    }, sidebar)
    local avatar = new("Frame", {
        Size = UDim2.fromOffset(34, 34),
        Position = UDim2.new(0, 16, 0.5, -17),
        BackgroundColor3 = Theme.track,
        BorderSizePixel = 0,
    }, userCard)
    corner(avatar, 9)
    sk(avatar, "BackgroundColor3", "track")
    sk(label(avatar, {
        Text = "V",
        Font = Enum.Font.Code,
        TextSize = 13,
        TextColor3 = Theme.text,
        Size = UDim2.fromScale(1, 1),
        TextXAlignment = Enum.TextXAlignment.Center,
    }), "TextColor3", "text")
    sk(label(userCard, {
        Text = "vesper  v" .. State.version,
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextColor3 = Theme.text,
        Position = UDim2.new(0, 60, 0, 16),
        Size = UDim2.new(1, -94, 0, 16),
        TextTruncate = Enum.TextTruncate.AtEnd,
    }), "TextColor3", "text")
    sk(label(userCard, {
        Text = "@" .. string.lower(executorName()),
        TextSize = 10,
        TextColor3 = Theme.hint,
        Position = UDim2.new(0, 60, 0, 33),
        Size = UDim2.new(1, -94, 0, 14),
        TextTruncate = Enum.TextTruncate.AtEnd,
    }), "TextColor3", "hint")
    makeChevron(userCard, UDim2.new(1, -26, 0.5, -5), "hint", "right")


    -- content (painel interno estilo Reztools: moldura shell, painel panel)
    local content = new("Frame", {
        Name = "Content",
        Size = UDim2.new(1, -SBW - 8, 1, -10),
        Position = UDim2.new(0, SBW + 4, 0, 5),
        BackgroundColor3 = Theme.panel,
        BorderSizePixel = 0,
    }, self.Window)
    corner(content, 12)
    sk(content, "BackgroundColor3", "panel")

    local header = new("Frame", { Name = "TopBar", Size = UDim2.new(1, 0, 0, HEADER_H), BackgroundTransparency = 1, Active = true }, content)
    self.TabTitle = sk(label(header, {
        Text = "",
        Font = Enum.Font.GothamBold,
        TextSize = 20,
        TextColor3 = Theme.text,
        Position = UDim2.new(0, 18, 0, 10),
        Size = UDim2.new(1, -244, 0, 26),
        ZIndex = 2,
    }), "TextColor3", "text")
    self.TabSub = sk(label(header, {
        Text = "",
        TextSize = 11,
        TextColor3 = Theme.hint,
        Position = UDim2.new(0, 18, 0, 37),
        Size = UDim2.new(1, -244, 0, 15),
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 2,
    }), "TextColor3", "hint")

    -- filtro segmentado All / Enabled / Keybound (Selector do Restools); header so tem titulo + filtro
    local segW = 204
    local seg = new("Frame", {
        Name = "Filter",
        Size = UDim2.fromOffset(segW, 26),
        Position = UDim2.new(1, -14 - segW, 0.5, -13),
        BackgroundColor3 = Theme.track,
        BorderSizePixel = 0,
        ZIndex = 2,
    }, header)
    corner(seg, 8)
    sk(seg, "BackgroundColor3", "track")
    local plate = new("Frame", {
        Size = UDim2.new(1 / 3, -4, 1, -4),
        Position = UDim2.fromOffset(2, 2),
        BackgroundColor3 = Theme.aM,
        BorderSizePixel = 0,
        ZIndex = 3,
    }, seg)
    corner(plate, 6)
    self:AccentGradient(plate)
    sk(plate, "BackgroundColor3", "aM")
    local filterModes = { "All", "Enabled", "Keybound" }
    local filterSeg = { modes = filterModes, labels = {} }
    local filterLabels = filterSeg.labels
    function filterSeg.paint()
        local idx = 1
        for i, m in ipairs(filterModes) do
            if self.FilterMode == m then idx = i end
        end
        plate.Position = UDim2.new((idx - 1) / 3, 2, 0, 2)
        for m, l in pairs(filterLabels) do
            l.TextColor3 = (self.FilterMode == m) and Theme.onText or Theme.hint
        end
    end
    self.FilterSeg = filterSeg
    for i, m in ipairs(filterModes) do
        local cell = btn(seg, {
            Size = UDim2.new(1 / 3, 0, 1, 0),
            Position = UDim2.new((i - 1) / 3, 0, 0, 0),
            Text = "",
            ZIndex = 4,
        })
        filterLabels[m] = label(cell, {
            Text = m,
            Font = Enum.Font.GothamMedium,
            TextSize = 10,
            TextColor3 = Theme.hint,
            Size = UDim2.fromScale(1, 1),
            TextXAlignment = Enum.TextXAlignment.Center,
            ZIndex = 5,
        })
        cell.MouseButton1Click:Connect(function() self:SetFilter(m) end)
    end

    self.PageHost = new("Frame", {
        Name = "Pages",
        Size = UDim2.new(1, 0, 1, -HEADER_H),
        Position = UDim2.new(0, 0, 0, HEADER_H),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
    }, content)

    -- drag
    local function makeDraggable(handle)
        handle.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                local startPos = self.Window.Position
                local startInput = input.Position
                local dragging = true
                local ch = input.Changed:Connect(function()
                    if input.UserInputState == Enum.UserInputState.End then
                        dragging = false
                        ch:Disconnect()
                    end
                end)
                local mv
                mv = UserInputService.InputChanged:Connect(function(inp)
                    if not dragging then mv:Disconnect() return end
                    if inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch then
                        local delta = inp.Position - startInput
                        self.Window.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
                    end
                end)
                conn(mv)
            end
        end)
    end
    makeDraggable(header)
    makeDraggable(logoArea)

    -- drag global para sliders
    conn(UserInputService.InputChanged:Connect(function(input)
        if self.DragState and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            self.DragState(input.Position.X)
        end
    end))

    -- tooltip segue o mouse
    conn(UserInputService.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement and self.TooltipFrame.Visible then
            local m = UserInputService:GetMouseLocation()
            self.TooltipFrame.Position = UDim2.fromOffset(m.X + 18, m.Y + 16)
        end
    end))
end


function UI:AttachTooltip(obj, text)
    if not text or text == "" then return end
    obj.MouseEnter:Connect(function()
        self.TooltipText.Text = text
        self.TooltipFrame.Visible = true
    end)
    obj.MouseLeave:Connect(function()
        self.TooltipFrame.Visible = false
    end)
end

-- icones de nav desenhados em Frames (16x16): {x,y,w,h, r=corner px, pill=true circulo,
-- st=espessura do stroke (parte vazada), rot=graus}
local TAB_ICONS = {
    Aimbot = {
        { x = 2, y = 2, w = 12, h = 12, pill = true, st = 1.4 },
        { x = 6.6, y = 6.6, w = 2.8, h = 2.8, pill = true },
        { x = 7.2, y = 0, w = 1.6, h = 3.2, r = 0.8 },
        { x = 7.2, y = 12.8, w = 1.6, h = 3.2, r = 0.8 },
        { x = 0, y = 7.2, w = 3.2, h = 1.6, r = 0.8 },
        { x = 12.8, y = 7.2, w = 3.2, h = 1.6, r = 0.8 },
    },
    Silent = {
        { x = 2.5, y = 6, w = 2.2, h = 7, r = 1.1 },
        { x = 6.9, y = 3, w = 2.2, h = 10, r = 1.1 },
        { x = 11.3, y = 8, w = 2.2, h = 5, r = 1.1 },
    },
    Weapon = {
        { x = 1.5, y = 3.6, w = 10.5, h = 3.6, r = 1 },
        { x = 11.5, y = 4.2, w = 3.2, h = 2.2, r = 0.8 },
        { x = 3.6, y = 6.6, w = 3, h = 5.6, r = 1, rot = 12 },
    },
    Movement = {
        { x = 1.5, y = 7.1, w = 8.5, h = 1.8, r = 0.9 },
        { x = 8.5, y = 3, w = 1.9, h = 5.6, r = 0.95, rot = -45 },
        { x = 8.5, y = 7.4, w = 1.9, h = 5.6, r = 0.95, rot = 45 },
    },
    Visuals = {
        { x = 1, y = 3.2, w = 14, h = 9.6, pill = true, st = 1.4 },
        { x = 6, y = 6, w = 4, h = 4, pill = true },
    },
    Camera = {
        { x = 1, y = 4, w = 14, h = 9.4, r = 2, st = 1.4 },
        { x = 5.8, y = 6.8, w = 4.4, h = 4.4, pill = true, st = 1.2 },
        { x = 5, y = 2.2, w = 6, h = 2.4, r = 1 },
    },
    World = {
        { x = 2, y = 2, w = 12, h = 12, pill = true, st = 1.4 },
        { x = 2.4, y = 7.1, w = 11.2, h = 1.4, r = 0.7 },
        { x = 5.2, y = 2.3, w = 5.6, h = 11.4, pill = true, st = 1.2 },
    },
    ["Loot & Misc"] = {
        { x = 1, y = 3, w = 14, h = 2.4, r = 1 },
        { x = 2, y = 5, w = 12, h = 9, r = 1.6, st = 1.4 },
        { x = 7, y = 7.6, w = 2, h = 3, r = 0.8 },
    },
    Quests = {
        { x = 2, y = 1.5, w = 12, h = 13, r = 1.6, st = 1.4 },
        { x = 4.2, y = 5, w = 5.4, h = 1.3, r = 0.65 },
        { x = 4.2, y = 8.2, w = 7.6, h = 1.3, r = 0.65 },
        { x = 4.2, y = 11.4, w = 4, h = 1.3, r = 0.65 },
    },
    Settings = {
        { x = 2, y = 4, w = 12, h = 1.6, r = 0.8 },
        { x = 2, y = 7.2, w = 12, h = 1.6, r = 0.8 },
        { x = 2, y = 10.4, w = 12, h = 1.6, r = 0.8 },
        { x = 4.4, y = 3.2, w = 3.2, h = 3.2, pill = true },
        { x = 8.8, y = 6.4, w = 3.2, h = 3.2, pill = true },
        { x = 6.4, y = 9.6, w = 3.2, h = 3.2, pill = true },
    },
}

local function buildTabIcon(parent, name)
    local parts = TAB_ICONS[name] or TAB_ICONS.Settings
    local fills, strokes = {}, {}
    for _, p in ipairs(parts) do
        local f = new("Frame", {
            Size = UDim2.fromOffset(p.w, p.h),
            Position = UDim2.fromOffset(p.x, p.y),
            BackgroundColor3 = Theme.icon,
            BackgroundTransparency = p.st and 1 or 0,
            BorderSizePixel = 0,
            Rotation = p.rot or 0,
            ZIndex = 4,
        }, parent)
        if p.pill then
            corner(f, UDim.new(1, 0))
        elseif p.r then
            corner(f, p.r)
        end
        if p.st then
            table.insert(strokes, stroke(f, Theme.icon, p.st))
        else
            table.insert(fills, f)
        end
    end
    return function(color)
        for _, f in ipairs(fills) do f.BackgroundColor3 = color end
        for _, s in ipairs(strokes) do s.Color = color end
    end
end

function UI:Tab(name, subtitle)
    local order = #self.TabOrder + 1
    local tbtn = btn(self.TabList, {
        Name = "Tab_" .. name,
        Size = UDim2.new(1, 0, 0, 38),
        LayoutOrder = order,
        BackgroundColor3 = Theme.over,
        BackgroundTransparency = 1,
        Text = "",
        ZIndex = 2,
    })
    corner(tbtn, 9)

    local iconWrap = new("Frame", {
        Name = "Icon",
        Size = UDim2.fromOffset(16, 16),
        Position = UDim2.new(0, 12, 0.5, -8),
        BackgroundTransparency = 1,
        ZIndex = 3,
    }, tbtn)
    local iconPaint = buildTabIcon(iconWrap, name)

    local txt = label(tbtn, {
        Text = name,
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextColor3 = Theme.rest,
        Position = UDim2.new(0, 38, 0, 0),
        Size = UDim2.new(1, -48, 1, 0),
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 3,
    })

    local page = new("ScrollingFrame", {
        Name = "Page_" .. name,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = Theme.line,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
        Visible = false,
        ClipsDescendants = true,
    }, self.PageHost)
    sk(page, "ScrollBarImageColor3", "line")
    new("UIPadding", {
        PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 12),
        PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 24),
    }, page)

    local left = new("Frame", {
        Name = "Left",
        Size = UDim2.new(0.5, -7, 0, 0),
        BackgroundTransparency = 1,
        AutomaticSize = Enum.AutomaticSize.Y,
    }, page)
    local right = new("Frame", {
        Name = "Right",
        Size = UDim2.new(0.5, -7, 0, 0),
        Position = UDim2.new(0.5, 7, 0, 0),
        BackgroundTransparency = 1,
        AutomaticSize = Enum.AutomaticSize.Y,
    }, page)
    new("UIListLayout", { Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder }, left)
    new("UIListLayout", { Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder }, right)

    local tab = {
        Name = name,
        Subtitle = subtitle or "",
        Button = tbtn,
        Page = page,
        Left = left,
        Right = right,
        Bar = nil,
        Text = txt,
        Icon = iconWrap,
        IconPaint = iconPaint,
    }
    self.Tabs[name] = tab
    table.insert(self.TabOrder, tab)

    tbtn.MouseButton1Click:Connect(function()
        self:SelectTab(tab)
    end)
    tbtn.MouseEnter:Connect(function()
        if self.Current ~= tab then
            -- hover do Reztools: bloco wash atras do item (item ativo = paper)
            tbtn.BackgroundColor3 = Theme.over
            tbtn.BackgroundTransparency = 0
        end
    end)
    tbtn.MouseLeave:Connect(function()
        if self.Current ~= tab then tbtn.BackgroundTransparency = 1 end
    end)

    if not self.Current then self:SelectTab(tab) end
    return tab
end

function UI:SelectTab(tab)
    for _, t in ipairs(self.TabOrder) do
        local active = (t == tab)
        t.Page.Visible = active
        t.Button.BackgroundColor3 = active and Theme.card or Theme.over
        t.Button.BackgroundTransparency = active and 0 or 1
        t.Text.TextColor3 = active and Theme.text or Theme.rest
        if t.IconPaint then t.IconPaint(active and Theme.text or Theme.rest) end
    end
    self.Current = tab
    self.TabTitle.Text = tab.Name
    self.TabSub.Text = tab.Subtitle
    if self.FilterSeg and self.FilterSeg.paint then self.FilterSeg.paint() end
    if self.ApplyFilters then pcall(self.ApplyFilters, self) end
end

-- separador de 1px antes de cada row (rule do Restools); primeira row nao tem
local function rowSlot(sec)
    if (sec.Rows or 0) > 0 then
        local sep = new("Frame", {
            Name = "Sep",
            Size = UDim2.new(1, 0, 0, 1),
            BackgroundColor3 = Theme.line,
            BorderSizePixel = 0,
            LayoutOrder = sec:nextOrder(),
        }, sec.Body)
        table.insert(sec.Seps, sep)
        table.insert(UI.StaticAccent, function() sep.BackgroundColor3 = Theme.line end)
    end
    sec.Rows = (sec.Rows or 0) + 1
    return sec:nextOrder()
end

function UI:Section(tab, name, side)
    local col = side == "Right" and tab.Right or tab.Left
    local group = new("Frame", {
        Name = "Section_" .. name,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = #col:GetChildren() + 1,
    }, col)
    sk(label(group, {
        Text = string.upper(name),
        Font = Enum.Font.GothamBold,
        TextSize = 9,
        TextColor3 = Theme.note,
        Position = UDim2.new(0, 6, 0, 0),
        Size = UDim2.new(1, -12, 0, 20),
    }), "TextColor3", "note")

    local card = new("Frame", {
        Name = "Card",
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Position = UDim2.new(0, 0, 0, 22),
        BackgroundColor3 = Theme.card,
        BorderSizePixel = 0,
    }, group)
    corner(card, 10)
    sk(card, "BackgroundColor3", "card")
    skStroke(stroke(card, Theme.line, 1), "line")

    local body = new("Frame", {
        Name = "Body",
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
    }, card)
    new("UIListLayout", {
        Padding = UDim.new(0, 0),
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
    }, body)
    new("UIPadding", {
        PaddingTop = UDim.new(0, 4),
        PaddingBottom = UDim.new(0, 4),
    }, body)

    table.insert(self.Sections, group)
    local sec = { Frame = group, Card = card, Body = body, Count = 0, Rows = 0, Seps = {}, Name = name }
    function sec:nextOrder()
        self.Count += 1
        return self.Count
    end
    return sec
end


--==============================================================================
-- 11. UI LIBRARY -- WIDGETS (toggle / slider)
--==============================================================================
function UI:AddToggle(sec, name, flag, opts)
    opts = opts or {}
    local row = new("Frame", {
        Name = "Toggle_" .. flag,
        Size = UDim2.new(1, 0, 0, 46),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = rowSlot(sec),
    }, sec.Body)
    sk(label(row, {
        Text = name,
        TextSize = 12,
        TextColor3 = Theme.text,
        Position = UDim2.new(0, 12, 0, 0),
        Size = UDim2.new(1, opts.keybind and -112 or -58, 1, 0),
        ZIndex = 2,
    }), "TextColor3", "text")
    self:AttachTooltip(row, opts.tooltip)

    -- switch do Reztools: track 32x19, thumb 15px desliza 9.5 -> 22.5, on = slate
    local hit = btn(row, { Size = UDim2.new(1, 0, 1, 0), Text = "", ZIndex = 1 })
    -- btn() cria TextButton com BackgroundTransparency = 1 por padrao; sem
    -- isso o trilho do switch nao aparecia e so o thumb (ball) mexia
    local sw = btn(row, {
        Name = "Switch",
        Size = UDim2.fromOffset(32, 19),
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -12, 0.5, 0),
        BackgroundColor3 = Theme.swOff,
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        Text = "",
        ZIndex = 3,
    })
    corner(sw, 10)
    local thumb = new("Frame", {
        Size = UDim2.fromOffset(15, 15),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 9.5, 0.5, 0),
        BackgroundColor3 = Theme.swThumb,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, sw)
    corner(thumb, UDim.new(1, 0))

    local function paint(animate)
        local isOn = Cfg[flag] == true
        local bg = isOn and Theme.slate or Theme.swOff
        local pos = isOn and UDim2.new(0, 22.5, 0.5, 0) or UDim2.new(0, 9.5, 0.5, 0)
        if animate then
            TweenService:Create(sw, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundColor3 = bg }):Play()
            TweenService:Create(thumb, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = pos }):Play()
        else
            sw.BackgroundColor3 = bg
            thumb.Position = pos
        end
    end
    paint(false)
    self:RegisterRefresh(flag, function() paint(false) end)

    local function flip()
        Cfg[flag] = not Cfg[flag]
        paint(true)
        self:OnConfigChanged(flag)
    end
    hit.MouseButton1Click:Connect(flip)
    sw.MouseButton1Click:Connect(flip)

    if opts.keybind then
        self:MakeKeyChip(row, flag, -106)
    end
    self:TrackRow(row, flag, name, sec)
end


function UI:AddSlider(sec, name, flag, opts)
    opts = opts or {}
    local min = opts.min or 0
    local max = opts.max or 100
    local step = opts.step or 1
    local decimals = opts.decimals or 0
    local suffix = opts.suffix or ""

    local row = new("Frame", {
        Name = "Slider_" .. flag,
        Size = UDim2.new(1, 0, 0, 58),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = rowSlot(sec),
    }, sec.Body)
    sk(label(row, {
        Text = name,
        TextSize = 12,
        TextColor3 = Theme.text,
        Position = UDim2.new(0, 12, 0, 9),
        Size = UDim2.new(1, -100, 0, 18),
        ZIndex = 2,
    }), "TextColor3", "text")
    local val = sk(label(row, {
        Text = "",
        Font = Enum.Font.Code,
        TextSize = 11,
        TextColor3 = Theme.option,
        Position = UDim2.new(1, -90, 0, 9),
        Size = UDim2.new(0, 78, 0, 18),
        TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 2,
    }), "TextColor3", "option")
    self:AttachTooltip(row, opts.tooltip)

    local rail = new("Frame", {
        Size = UDim2.new(1, -24, 0, 8),
        Position = UDim2.new(0, 12, 0, 34),
        BackgroundColor3 = Theme.track,
        BorderSizePixel = 0,
        ZIndex = 2,
    }, row)
    corner(rail, 4)
    sk(rail, "BackgroundColor3", "track")
    local fill = new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = Theme.aM,
        BorderSizePixel = 0,
        ZIndex = 3,
    }, rail)
    corner(fill, 4)
    self:AccentGradient(fill)
    sk(fill, "BackgroundColor3", "aM")
    local grip = new("Frame", {
        Size = UDim2.fromOffset(14, 14),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        BackgroundColor3 = Theme.grip,
        BorderSizePixel = 0,
        ZIndex = 4,
    }, rail)
    corner(grip, UDim.new(1, 0))
    sk(grip, "BackgroundColor3", "grip")
    skStroke(stroke(grip, Theme.accent, 2), "accent")

    -- ruler do Reztools: 41 ticks abaixo do rail, tick maior acompanhando o valor
    local ticks = new("Frame", {
        Size = UDim2.new(1, -24, 0, 6),
        Position = UDim2.new(0, 12, 0, 46),
        BackgroundTransparency = 1,
        ZIndex = 2,
    }, row)
    for i = 0, 40 do
        local tk = new("Frame", {
            Size = UDim2.new(0, 1, 0, (i % 5 == 0) and 5 or 3),
            Position = UDim2.new(i / 40, 0, 1, 0),
            AnchorPoint = Vector2.new(0.5, 1),
            BackgroundColor3 = Theme.ring,
            BorderSizePixel = 0,
            ZIndex = 2,
        }, ticks)
        table.insert(self.StaticAccent, function() tk.BackgroundColor3 = Theme.ring end)
    end
    local tickVal = new("Frame", {
        Size = UDim2.fromOffset(2, 6),
        AnchorPoint = Vector2.new(0.5, 1),
        Position = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = Theme.accent,
        BorderSizePixel = 0,
        ZIndex = 3,
    }, ticks)
    table.insert(self.StaticAccent, function() tickVal.BackgroundColor3 = Theme.accent end)

    local function paint()
        local v = Cfg[flag]
        if type(v) ~= "number" then v = min end
        v = clamp(v, min, max)
        local frac = (max > min) and clamp((v - min) / (max - min), 0, 1) or 0
        fill.Size = UDim2.new(frac, 0, 1, 0)
        grip.Position = UDim2.new(frac, 0, 0.5, 0)
        tickVal.Position = UDim2.new(frac, 0, 1, 0)
        local shown = round(v, decimals)
        if decimals == 0 then shown = math.floor(shown + 0.5) end
        val.Text = tostring(shown) .. suffix
    end
    paint()
    self:RegisterRefresh(flag, paint)

    local function setFromX(x)
        local abs = rail.AbsolutePosition.X
        local w = rail.AbsoluteSize.X
        if w <= 0 then return end
        local frac = clamp((x - abs) / w, 0, 1)
        local raw = min + frac * (max - min)
        local snapped = math.floor(raw / step + 0.5) * step
        snapped = clamp(round(snapped, decimals), min, max)
        if Cfg[flag] ~= snapped then
            Cfg[flag] = snapped
            paint()
            self:OnConfigChanged(flag)
        end
    end

    local hit = btn(row, {
        Size = UDim2.new(1, 0, 0, 30),
        Position = UDim2.new(0, 0, 0, 26),
        Text = "",
        ZIndex = 5,
    })
    hit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            self.DragState = setFromX
            setFromX(input.Position.X)
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    if self.DragState == setFromX then self.DragState = nil end
                end
            end)
        end
    end)
    self:TrackRow(row, flag, name, sec)
end


--==============================================================================
-- 12. UI LIBRARY -- POPUPS / DROPDOWN / COLOR / KEYBIND / TEXTBOX / BUTTON
--==============================================================================
function UI:ClosePopup()
    if self.Popup then
        pcall(function() self.Popup.backdrop:Destroy() end)
        pcall(function() self.Popup.panel:Destroy() end)
        self.Popup = nil
    end
end

function UI:OpenPopup(anchor, width, build)
    self:ClosePopup()
    local backdrop = btn(self.PopupLayer, {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = "",
        ZIndex = 100,
        AutoButtonColor = false,
    })
    local panel = new("Frame", {
        Size = UDim2.fromOffset(width, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.list,
        BorderSizePixel = 0,
        ZIndex = 101,
    }, self.PopupLayer)
    corner(panel, 10)
    stroke(panel, Theme.outline, 1)
    backdrop.MouseButton1Click:Connect(function() self:ClosePopup() end)
    self.Popup = { backdrop = backdrop, panel = panel }
    build(panel)
    task.defer(function()
        if not panel.Parent then return end
        local ax, ay = anchor.AbsolutePosition.X, anchor.AbsolutePosition.Y
        local aw, ah = anchor.AbsoluteSize.X, anchor.AbsoluteSize.Y
        local ph = panel.AbsoluteSize.Y
        local vs = Camera and Camera.ViewportSize or Vector2.new(1920, 1080)
        local px = ax + aw - width
        local py = ay + ah + 4
        if px < 6 then px = 6 end
        if px + width > vs.X - 6 then px = vs.X - width - 6 end
        if py + ph > vs.Y - 6 then py = math.max(6, ay - ph - 4) end
        panel.Position = UDim2.fromOffset(px, py)
    end)
    return panel
end

function UI:AddDropdown(sec, name, flag, opts)
    opts = opts or {}
    local multi = opts.multi == true
    local options = opts.options or {}

    local row = new("Frame", {
        Name = "Dropdown_" .. flag,
        Size = UDim2.new(1, 0, 0, 46),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = rowSlot(sec),
    }, sec.Body)
    sk(label(row, {
        Text = name,
        TextSize = 12,
        TextColor3 = Theme.text,
        Position = UDim2.new(0, 12, 0, 0),
        Size = UDim2.new(1, -142, 1, 0),
        ZIndex = 2,
    }), "TextColor3", "text")
    self:AttachTooltip(row, opts.tooltip)

    -- ListField do Restools: campo track arredondado com valor + chevron
    local box = btn(row, {
        Size = UDim2.fromOffset(116, 28),
        Position = UDim2.new(1, -126, 0.5, -14),
        BackgroundColor3 = Theme.track,
        BackgroundTransparency = 0,
        Text = "",
        ZIndex = 2,
    })
    corner(box, 8)
    sk(box, "BackgroundColor3", "track")
    local boxText = sk(label(box, {
        Text = "",
        TextSize = 11,
        TextColor3 = Theme.option,
        Position = UDim2.new(0, 10, 0, 0),
        Size = UDim2.new(1, -28, 1, 0),
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 3,
    }), "TextColor3", "option")
    makeChevron(box, UDim2.new(1, -19, 0.5, -5), "entry", "down")
    box.MouseEnter:Connect(function() box.BackgroundColor3 = Theme.over end)
    box.MouseLeave:Connect(function() box.BackgroundColor3 = Theme.track end)

    local function display()
        if multi then
            local sel = {}
            local t = Cfg[flag]
            if type(t) == "table" then
                for _, o in ipairs(options) do
                    if t[o] then table.insert(sel, o) end
                end
            end
            if #sel == 0 then
                boxText.Text = "None"
            elseif #sel <= 2 then
                boxText.Text = table.concat(sel, ", ")
            else
                boxText.Text = sel[1] .. " +" .. tostring(#sel - 1)
            end
        else
            boxText.Text = tostring(Cfg[flag] or options[1] or "")
        end
    end
    display()
    self:RegisterRefresh(flag, display)

    box.MouseButton1Click:Connect(function()
        self:OpenPopup(box, 176, function(panel)
            local list = new("Frame", {
                Size = UDim2.new(1, 0, 0, 0),
                AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                ZIndex = 102,
            }, panel)
            new("UIPadding", {
                PaddingTop = UDim.new(0, 5), PaddingBottom = UDim.new(0, 5),
                PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 5),
            }, list)
            new("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder }, list)

            for i, o in ipairs(options) do
                local function isSel()
                    if multi then
                        return type(Cfg[flag]) == "table" and Cfg[flag][o] == true
                    end
                    return Cfg[flag] == o
                end
                local sel = isSel()
                local optBtn = btn(list, {
                    Size = UDim2.new(1, 0, 0, 28),
                    LayoutOrder = i,
                    BackgroundColor3 = Theme.card,
                    BackgroundTransparency = sel and 0 or 1,
                    Text = o,
                    TextSize = 11,
                    TextColor3 = sel and Theme.text or Theme.hint,
                    TextXAlignment = Enum.TextXAlignment.Left,
                    ZIndex = 103,
                })
                corner(optBtn, 7)
                new("UIPadding", { PaddingLeft = UDim.new(0, 10) }, optBtn)

                local function paintOpt()
                    local s = isSel()
                    optBtn.BackgroundColor3 = Theme.card
                    optBtn.BackgroundTransparency = s and 0 or 1
                    optBtn.TextColor3 = s and Theme.text or Theme.hint
                end
                optBtn.MouseEnter:Connect(function()
                    if not isSel() then
                        optBtn.BackgroundColor3 = Theme.hover
                        optBtn.BackgroundTransparency = 0
                        optBtn.TextColor3 = Theme.option
                    end
                end)
                optBtn.MouseLeave:Connect(function()
                    if not isSel() then
                        optBtn.BackgroundTransparency = 1
                        optBtn.TextColor3 = Theme.hint
                    end
                end)
                optBtn.MouseButton1Click:Connect(function()
                    if multi then
                        if type(Cfg[flag]) ~= "table" then Cfg[flag] = {} end
                        Cfg[flag][o] = not Cfg[flag][o]
                        paintOpt()
                        display()
                        self:OnConfigChanged(flag)
                    else
                        Cfg[flag] = o
                        display()
                        self:OnConfigChanged(flag)
                        self:ClosePopup()
                    end
                end)
            end
        end)
    end)
    self:TrackRow(row, flag, name, sec)
end


-- gradiente accent de vida curta (popups efemeros: nao acumula cleanup no StaticAccent)
local function gradStatic(parent)
    local g = Instance.new("UIGradient")
    g.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Theme.aL),
        ColorSequenceKeypoint.new(0.5, Theme.aM),
        ColorSequenceKeypoint.new(1, Theme.aR),
    })
    g.Parent = parent
    return g
end

function UI:AddColor(sec, name, flag, opts)
    opts = opts or {}
    local row = new("Frame", {
        Name = "Color_" .. flag,
        Size = UDim2.new(1, 0, 0, 46),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = rowSlot(sec),
    }, sec.Body)
    sk(label(row, {
        Text = name,
        TextSize = 12,
        TextColor3 = Theme.text,
        Position = UDim2.new(0, 12, 0, 0),
        Size = UDim2.new(1, -70, 1, 0),
        ZIndex = 2,
    }), "TextColor3", "text")
    self:AttachTooltip(row, opts.tooltip)

    -- Swatch do Restools: quadrado arredondado com a cor atual
    local sw = btn(row, {
        Size = UDim2.fromOffset(30, 26),
        Position = UDim2.new(1, -40, 0.5, -13),
        BackgroundColor3 = Theme.card,
        BackgroundTransparency = 0,
        Text = "",
        ZIndex = 2,
    })
    corner(sw, 8)
    skStroke(stroke(sw, Theme.ring, 1), "ring")

    local function paint()
        local c = Cfg[flag]
        if type(c) ~= "table" then return end
        sw.BackgroundColor3 = toColor3(c)
    end
    paint()
    self:RegisterRefresh(flag, paint)

    sw.MouseButton1Click:Connect(function()
        self:OpenPopup(sw, 232, function(panel)
            new("UIPadding", {
                PaddingTop = UDim.new(0, 12), PaddingBottom = UDim.new(0, 12),
                PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12),
            }, panel)
            local inner = new("Frame", {
                Size = UDim2.new(1, 0, 0, 0),
                AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                ZIndex = 102,
            }, panel)
            new("UIListLayout", { Padding = UDim.new(0, 9), SortOrder = Enum.SortOrder.LayoutOrder }, inner)

            local preview = new("Frame", {
                Size = UDim2.new(1, 0, 0, 34),
                LayoutOrder = 1,
                BackgroundColor3 = toColor3(Cfg[flag]),
                BorderSizePixel = 0,
                ZIndex = 103,
            }, inner)
            corner(preview, 8)
            stroke(preview, Theme.outline, 1)

            local bars = {}
            local function refreshAll()
                local c = Cfg[flag]
                if type(c) ~= "table" then return end
                preview.BackgroundColor3 = toColor3(c)
                for _, b in ipairs(bars) do b.sync() end
                if self.HexSync then self.HexSync() end
            end

            local function mkBar(title, ch, order)
                local wrap = new("Frame", {
                    Size = UDim2.new(1, 0, 0, 32),
                    LayoutOrder = order,
                    BackgroundTransparency = 1,
                    ZIndex = 103,
                }, inner)
                label(wrap, { Text = title, TextSize = 11, TextColor3 = Theme.hint, Size = UDim2.fromOffset(14, 14), ZIndex = 104 })
                local v = label(wrap, {
                    Text = "",
                    TextSize = 11,
                    TextColor3 = Theme.option,
                    Position = UDim2.new(1, -32, 0, 0),
                    Size = UDim2.fromOffset(32, 14),
                    TextXAlignment = Enum.TextXAlignment.Right,
                    ZIndex = 104,
                })
                local track = new("Frame", {
                    Size = UDim2.new(1, 0, 0, 6),
                    Position = UDim2.new(0, 0, 0, 22),
                    BackgroundColor3 = Theme.track,
                    BorderSizePixel = 0,
                    ZIndex = 104,
                }, wrap)
                corner(track, 3)
                local fill = new("Frame", {
                    Size = UDim2.new(0, 0, 1, 0),
                    BackgroundColor3 = Theme.aM,
                    BorderSizePixel = 0,
                    ZIndex = 105,
                }, track)
                corner(fill, 3)
                gradStatic(fill)

                local function sync()
                    local c = Cfg[flag]
                    if type(c) ~= "table" then return end
                    local n = math.floor((c[ch] or 0) * 255 + 0.5)
                    fill.Size = UDim2.new(n / 255, 0, 1, 0)
                    v.Text = tostring(n)
                end
                table.insert(bars, { sync = sync })
                sync()

                local function setFromX(x)
                    local abs = track.AbsolutePosition.X
                    local w = track.AbsoluteSize.X
                    if w <= 0 then return end
                    local frac = clamp((x - abs) / w, 0, 1)
                    local n = math.floor(frac * 255 + 0.5)
                    local c = Cfg[flag]
                    if type(c) ~= "table" then c = { r = 1, g = 1, b = 1 }; Cfg[flag] = c end
                    c[ch] = n / 255
                    refreshAll()
                    self:OnConfigChanged(flag)
                end

                local hit = btn(wrap, {
                    Size = UDim2.new(1, 0, 0, 22),
                    Position = UDim2.new(0, 0, 0, 10),
                    Text = "",
                    ZIndex = 106,
                })
                hit.InputBegan:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                        self.DragState = setFromX
                        setFromX(input.Position.X)
                        input.Changed:Connect(function()
                            if input.UserInputState == Enum.UserInputState.End then
                                if self.DragState == setFromX then self.DragState = nil end
                            end
                        end)
                    end
                end)
            end

            mkBar("R", "r", 2)
            mkBar("G", "g", 3)
            mkBar("B", "b", 4)

            local function hexStr(c)
                return string.format("%02X%02X%02X",
                    math.floor((c.r or 0) * 255 + 0.5),
                    math.floor((c.g or 0) * 255 + 0.5),
                    math.floor((c.b or 0) * 255 + 0.5))
            end

            local hexBox = new("TextBox", {
                Size = UDim2.new(1, 0, 0, 28),
                LayoutOrder = 5,
                BackgroundColor3 = Theme.track,
                BorderSizePixel = 0,
                Font = Enum.Font.Code,
                TextSize = 11,
                TextColor3 = Theme.option,
                PlaceholderText = "RRGGBB",
                PlaceholderColor3 = Theme.hint,
                ClearTextOnFocus = false,
                Text = "",
                ZIndex = 104,
            }, inner)
            corner(hexBox, 8)
            self.HexSync = function()
                local c = Cfg[flag]
                if type(c) == "table" then hexBox.Text = hexStr(c) end
            end
            self.HexSync()

            hexBox.FocusLost:Connect(function()
                local s = string.gsub(hexBox.Text, "#", "")
                if #s == 6 then
                    local r = tonumber(string.sub(s, 1, 2), 16)
                    local g = tonumber(string.sub(s, 3, 4), 16)
                    local b = tonumber(string.sub(s, 5, 6), 16)
                    if r and g and b then
                        Cfg[flag] = { r = r / 255, g = g / 255, b = b / 255 }
                        refreshAll()
                        self:OnConfigChanged(flag)
                    end
                end
                self.HexSync()
            end)
        end)
    end)
    self:TrackRow(row, flag, name, sec)
end


function UI:MakeKeyChip(row, flag, xOffset, wide)
    local chipW = wide and 92 or 58
    local chipH = 30
    local chip = btn(row, {
        Size = UDim2.fromOffset(chipW, chipH),
        Position = UDim2.new(1, xOffset, 0.5, -chipH / 2),
        BackgroundColor3 = Theme.track,
        BackgroundTransparency = 0,
        Text = "",
        ZIndex = 3,
    })
    corner(chip, 8)
    -- chip em duas linhas: tecla/botao em cima, modo de ativacao (TOGGLE / HOLD) embaixo
    local keyL = label(chip, {
        Text = "",
        Font = Enum.Font.Code,
        TextSize = 10,
        TextColor3 = Theme.option,
        Position = UDim2.new(0, 2, 0, 1),
        Size = UDim2.new(1, -4, 0, 14),
        TextXAlignment = Enum.TextXAlignment.Center,
        ZIndex = 4,
    })
    local modeL = label(chip, {
        Text = "",
        Font = Enum.Font.GothamBold,
        TextSize = 7,
        TextColor3 = Theme.hint,
        Position = UDim2.new(0, 2, 0, 15),
        Size = UDim2.new(1, -4, 0, 11),
        TextXAlignment = Enum.TextXAlignment.Center,
        ZIndex = 4,
    })

    local function paint()
        local kb = Keys[flag]
        if not kb then return end
        if self.Binding == flag then
            keyL.Text = "..."
            modeL.Text = string.upper(kb.mode or "Toggle")
            chip.BackgroundColor3 = Theme.accent
            keyL.TextColor3 = Theme.onText
            modeL.TextColor3 = Theme.onText
            return
        end
        local hasKey = kb.key ~= "None" and kb.key ~= ""
        local act = hasKey and (kb.down or kb.toggled)
        keyL.Text = hasKey and bindDisplay(kb.key) or "NONE"
        modeL.Text = string.upper(kb.mode or "Toggle")
        chip.BackgroundColor3 = act and Theme.accent or Theme.track
        keyL.TextColor3 = act and Theme.onText or (hasKey and Theme.option or Theme.hint)
        modeL.TextColor3 = act and Theme.onText or (hasKey and Theme.accent or Theme.hint)
    end
    paint()
    self.KeyPainters = self.KeyPainters or {}
    self.KeyPainters[flag] = self.KeyPainters[flag] or {}
    table.insert(self.KeyPainters[flag], paint)

    chip.MouseButton1Click:Connect(function()
        if self.Binding == flag then
            self.Binding = nil
        else
            self.Binding = flag
        end
        self:RefreshKeys()
    end)
    chip.MouseButton2Click:Connect(function()
        if self.Binding then return end
        local kb = Keys[flag]
        if not kb then return end
        kb.mode = kb.mode == "Hold" and "Toggle" or "Hold"
        kb.down = false
        kb.toggled = false
        self:RefreshKeys()
        self:OnConfigChanged("__key_" .. flag)
    end)
    self:AttachTooltip(chip, "Clique: bind tecla ou botao do mouse | Botao direito: Toggle / Hold | Backspace: limpar | Esc: cancelar")
end

function UI:AddKeybind(sec, name, flag, opts)
    opts = opts or {}
    local row = new("Frame", {
        Name = "Keybind_" .. flag,
        Size = UDim2.new(1, 0, 0, 46),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = rowSlot(sec),
    }, sec.Body)
    sk(label(row, {
        Text = name,
        TextSize = 12,
        TextColor3 = Theme.text,
        Position = UDim2.new(0, 12, 0, 0),
        Size = UDim2.new(1, -120, 1, 0),
        ZIndex = 2,
    }), "TextColor3", "text")
    self:AttachTooltip(row, opts.tooltip)
    self:MakeKeyChip(row, flag, -104, true)
    self:TrackRow(row, flag, name, sec)
end

function UI:AddTextbox(sec, name, flag, opts)
    opts = opts or {}
    local row = new("Frame", {
        Name = "Textbox_" .. flag,
        Size = UDim2.new(1, 0, 0, 46),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        LayoutOrder = rowSlot(sec),
    }, sec.Body)
    sk(label(row, {
        Text = name,
        TextSize = 12,
        TextColor3 = Theme.text,
        Position = UDim2.new(0, 12, 0, 0),
        Size = UDim2.new(1, -142, 1, 0),
        ZIndex = 2,
    }), "TextColor3", "text")
    self:AttachTooltip(row, opts.tooltip)
    local box = new("TextBox", {
        Size = UDim2.fromOffset(116, 28),
        Position = UDim2.new(1, -126, 0.5, -14),
        BackgroundColor3 = Theme.track,
        BorderSizePixel = 0,
        Font = Enum.Font.Code,
        TextSize = 11,
        TextColor3 = Theme.option,
        PlaceholderText = opts.placeholder or "",
        PlaceholderColor3 = Theme.hint,
        ClearTextOnFocus = false,
        Text = tostring(Cfg[flag] or ""),
        ZIndex = 2,
    }, row)
    corner(box, 8)
    sk(box, "BackgroundColor3", "track")
    sk(box, "TextColor3", "option")
    self:RegisterRefresh(flag, function()
        box.Text = tostring(Cfg[flag] or "")
    end)
    box.FocusLost:Connect(function()
        Cfg[flag] = box.Text
        self:OnConfigChanged(flag)
    end)
    self:TrackRow(row, flag, name, sec)
end

function UI:AddButton(sec, name, callback, opts)
    opts = opts or {}
    local isAccent = opts.accent == true
    local isDanger = opts.danger == true
    local b = btn(sec.Body, {
        Size = UDim2.new(1, -24, 0, 34),
        LayoutOrder = rowSlot(sec),
        BackgroundColor3 = Theme.track,
        BackgroundTransparency = 0,
        Text = name,
        Font = Enum.Font.GothamMedium,
        TextSize = 11,
        TextColor3 = Theme.option,
        ZIndex = 2,
    })
    corner(b, 8)
    if isAccent then
        self:AccentGradient(b)
    else
        skStroke(stroke(b, isDanger and Theme.dangerLine or Theme.line, 1), isDanger and "dangerLine" or "line")
    end
    local function paint()
        if isAccent then
            b.BackgroundColor3 = Theme.aM
            b.TextColor3 = Theme.onText
        elseif isDanger then
            b.BackgroundColor3 = Theme.dangerBg
            b.TextColor3 = Theme.dangerText
        else
            b.BackgroundColor3 = Theme.track
            b.TextColor3 = Theme.option
        end
    end
    paint()
    table.insert(self.StaticAccent, paint)
    b.MouseEnter:Connect(function()
        if isAccent then
            b.BackgroundTransparency = 0.12
        else
            b.BackgroundColor3 = Theme.hover
            b.TextColor3 = Theme.text
        end
    end)
    b.MouseLeave:Connect(function()
        if isAccent then
            b.BackgroundTransparency = 0
        else
            paint()
        end
    end)
    b.MouseButton1Click:Connect(function()
        local ok, err = pcall(callback)
        if not ok then log("button error: " .. tostring(err)) end
    end)
    self:TrackRow(b, nil, name, sec)
    return b
end

function UI:AddLabel(sec, text, opts)
    opts = opts or {}
    local l = label(sec.Body, {
        Text = text,
        TextSize = opts.size or 11,
        TextColor3 = opts.color or Theme.note,
        Size = UDim2.new(1, -24, 0, opts.height or 18),
        LayoutOrder = rowSlot(sec),
        TextWrapped = opts.wrap == true,
        AutomaticSize = opts.wrap and Enum.AutomaticSize.Y or Enum.AutomaticSize.None,
        TextYAlignment = Enum.TextYAlignment.Top,
        ZIndex = 2,
    })
    if not opts.color then
        table.insert(self.StaticAccent, function() l.TextColor3 = Theme.note end)
    end
    self:TrackRow(l, nil, text, sec)
    return l
end


--==============================================================================
-- 13. UI LIBRARY -- NOTIFICATIONS / HUD / FOV CIRCLES
--==============================================================================
function UI:Notify(title, text, duration, color)
    duration = duration or 4
    if not self.NotifLayer then return end
    local frames = {}
    for _, k in ipairs(self.NotifLayer:GetChildren()) do
        if k:IsA("Frame") then table.insert(frames, k) end
    end
    if #frames >= 6 then
        table.sort(frames, function(a, b) return a.LayoutOrder < b.LayoutOrder end)
        frames[1]:Destroy()
    end
    self.NotifOrder += 1
    local accent = color or Theme.accent
    local holder = new("Frame", {
        Name = "Notif",
        Size = UDim2.new(1, 0, 0, 56),
        LayoutOrder = self.NotifOrder,
        BackgroundColor3 = Theme.card,
        BorderSizePixel = 0,
        ClipsDescendants = true,
    }, self.NotifLayer)
    corner(holder, 10)
    stroke(holder, Theme.line, 1)
    local bar = new("Frame", {
        Size = UDim2.new(0, 3, 1, -18),
        Position = UDim2.new(0, 6, 0, 9),
        BackgroundColor3 = accent,
        BorderSizePixel = 0,
    }, holder)
    corner(bar, 2)
    label(holder, {
        Text = title or "VESPER",
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        TextColor3 = Theme.text,
        Position = UDim2.new(0, 16, 0, 8),
        Size = UDim2.new(1, -24, 0, 16),
        TextTruncate = Enum.TextTruncate.AtEnd,
    })
    label(holder, {
        Text = text or "",
        TextSize = 11,
        TextColor3 = Theme.hint,
        Position = UDim2.new(0, 16, 0, 27),
        Size = UDim2.new(1, -24, 0, 16),
        TextTruncate = Enum.TextTruncate.AtEnd,
    })
    local timer = new("Frame", {
        Size = UDim2.new(1, -24, 0, 2),
        Position = UDim2.new(0, 12, 1, -6),
        BackgroundColor3 = accent,
        BorderSizePixel = 0,
    }, holder)
    TweenService:Create(timer, TweenInfo.new(duration), { Size = UDim2.new(0, 0, 0, 2) }):Play()
    task.delay(duration, function()
        if holder and holder.Parent then holder:Destroy() end
    end)
    return holder
end

local KEY_LABELS = {
    aimbot = "Aimbot",
    resolver = "Resolver",
    reverse_resolver = "Reverse Resolver",
    target_server_pos = "Server Pos",
    speed = "Speed",
    spiderman = "Spiderman",
    thirdperson = "Third Person",
    zoom = "Zoom",
    autoshot = "Auto Shot",
    hoverloot = "Hover Loot",
    bhop = "Bhop",
    inv_viewer = "Inventory Viewer",
    loc_map = "Location Map",
}

function UI:RefreshKeys()
    if not self.KeyPainters then return end
    for _, list in pairs(self.KeyPainters) do
        for _, fn in ipairs(list) do pcall(fn) end
    end
    if self.FilterMode == "Keybound" and self.ApplyFilters then pcall(self.ApplyFilters, self) end
end

function UI:FinishBind(keyName)
    local flag = self.Binding
    self.Binding = nil
    if flag and Keys[flag] then
        Keys[flag].key = keyName
        Keys[flag].down = false
        Keys[flag].toggled = false
        if flag == "__menu" then
            Cfg.menu_key = keyName
        end
        self:RefreshKeys()
        self:RefreshKeyList()
    end
end

function UI:ToggleMenu()
    if not self.Window then return end
    self.Window.Visible = not self.Window.Visible
    if not self.Window.Visible then self:ClosePopup() end
end


local function makeFovCircle(parent)
    local glow = {}
    for i = 1, 3 do
        local g = new("Frame", {
            Size = UDim2.fromOffset(100, 100),
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Visible = false,
        }, parent)
        corner(g, UDim.new(1, 0))
        local gs = stroke(g, Theme.accent, 4 + i * 4, 0.75 + i * 0.06)
        table.insert(glow, { frame = g, stroke = gs })
    end
    local circle = new("Frame", {
        Size = UDim2.fromOffset(100, 100),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Visible = false,
    }, parent)
    corner(circle, UDim.new(1, 0))
    local st = stroke(circle, Theme.accent, 1.5, 0.1)
    return { circle = circle, stroke = st, glow = glow }
end

function UI:BuildHud()
    -- watermark: pill com dot accent + texto monospace
    self.Watermark = new("Frame", {
        Name = "Watermark",
        Size = UDim2.new(0, 0, 0, 28),
        AutomaticSize = Enum.AutomaticSize.X,
        Position = UDim2.new(0, 12, 0, 12),
        BackgroundColor3 = Theme.card,
        BackgroundTransparency = 0.08,
        BorderSizePixel = 0,
        Visible = Cfg.watermark == true,
    }, self.HudLayer)
    corner(self.Watermark, 8)
    sk(self.Watermark, "BackgroundColor3", "card")
    skStroke(stroke(self.Watermark, Theme.line, 1), "line")
    new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, self.Watermark)
    new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        Padding = UDim.new(0, 7),
        VerticalAlignment = Enum.VerticalAlignment.Center,
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, self.Watermark)
    local wmDot = new("Frame", {
        Size = UDim2.fromOffset(6, 6),
        LayoutOrder = 1,
        BackgroundColor3 = Theme.accent,
        BorderSizePixel = 0,
    }, self.Watermark)
    corner(wmDot, 3)
    sk(wmDot, "BackgroundColor3", "accent")
    self.WatermarkText = sk(label(self.Watermark, {
        Text = "VESPER v" .. State.version,
        Font = Enum.Font.Code,
        TextSize = 11,
        TextColor3 = Theme.option,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        LayoutOrder = 2,
    }), "TextColor3", "option")

    self.KeyList = new("Frame", {
        Name = "KeyList",
        Size = UDim2.new(0, 226, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Position = UDim2.new(0, 12, 0, 48),
        BackgroundTransparency = 1,
        Visible = Cfg.keybind_list == true,
    }, self.HudLayer)
    new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, self.KeyList)
    self.KeyListSig = ""

    self.FovAim = makeFovCircle(self.FovLayer)
    self.FovSilent = makeFovCircle(self.FovLayer)

    self:BuildInventoryViewer()
    self:BuildLocationHud()
end

function UI:RefreshKeyList()
    if not self.KeyList then return end
    local flags = {}
    for flag in pairs(Keys) do table.insert(flags, flag) end
    table.sort(flags)
    local parts = {}
    for _, flag in ipairs(flags) do
        local kb = Keys[flag]
        if kb.key ~= "None" and Cfg[flag] == true then
            table.insert(parts, flag .. "=" .. kb.key .. ":" .. kb.mode .. ":" .. tostring(kb.down) .. ":" .. tostring(kb.toggled))
        end
    end
    -- o modo do tema entra na assinatura para reconstruir as rows com a paleta atual
    table.insert(parts, "theme:" .. tostring(Theme.MODE))
    local sig = table.concat(parts, "|")
    if sig == self.KeyListSig then return end
    self.KeyListSig = sig
    for _, ch in ipairs(self.KeyList:GetChildren()) do
        if ch:IsA("Frame") then ch:Destroy() end
    end
    local order = 0
    for _, flag in ipairs(flags) do
        local kb = Keys[flag]
        if kb.key ~= "None" and Cfg[flag] == true then
            order += 1
            local active = kb.down or kb.toggled
            local row = new("Frame", {
                Size = UDim2.new(1, 0, 0, 24),
                LayoutOrder = order,
                BackgroundColor3 = Theme.card,
                BackgroundTransparency = 0.08,
                BorderSizePixel = 0,
            }, self.KeyList)
            corner(row, 7)
            local bar = new("Frame", {
                Size = UDim2.fromOffset(2, 12),
                Position = UDim2.new(0, 7, 0.5, -6),
                BackgroundColor3 = active and Theme.accent or Theme.muted,
                BorderSizePixel = 0,
            }, row)
            corner(bar, 1)
            label(row, {
                Text = KEY_LABELS[flag] or flag,
                TextSize = 11,
                TextColor3 = active and Theme.text or Theme.hint,
                Position = UDim2.new(0, 15, 0, 0),
                Size = UDim2.new(1, -112, 1, 0),
                TextTruncate = Enum.TextTruncate.AtEnd,
            })
            label(row, {
                Text = bindDisplay(kb.key) .. " " .. string.upper(kb.mode or "Toggle"),
                Font = Enum.Font.Code,
                TextSize = 9,
                TextColor3 = active and Theme.text or Theme.muted,
                Position = UDim2.new(1, -102, 0, 0),
                Size = UDim2.fromOffset(96, 24),
                TextXAlignment = Enum.TextXAlignment.Right,
            })
        end
    end
end
--==============================================================================
-- 14. INPUT (menu key + keybinds)
--==============================================================================
function UI:InitInput()
    conn(UserInputService.InputBegan:Connect(function(input, gpe)
        if self.Binding then
            if input.UserInputType == Enum.UserInputType.Keyboard then
                local kc = input.KeyCode
                if kc == Enum.KeyCode.Backspace or kc == Enum.KeyCode.Delete then
                    self:FinishBind("None")
                elseif kc == Enum.KeyCode.Escape then
                    self.Binding = nil
                    self:RefreshKeys()
                elseif kc ~= Enum.KeyCode.Unknown then
                    self:FinishBind(kc.Name)
                end
                return
            end
            -- mouse durante a captura: clique na GUI (o proprio chip) cancela;
            -- clique no mundo vira bind (MouseButton1/2/3...)
            local mname = bindNameFromInput(input)
            if mname then
                if not gpe then self:FinishBind(mname) end
                return
            end
            return
        end

        if UserInputService:GetFocusedTextBox() then return end

        local name = bindNameFromInput(input)
        if not name then return end
        -- clique em cima da UI do jogo/VESPER nao dispara bind de mouse
        if isMouseBind(name) and gpe then return end

        if input.UserInputType == Enum.UserInputType.Keyboard then
            -- "/" foca o campo de busca da sidebar (mesmo atalho do keycap)
            if input.KeyCode == Enum.KeyCode.Slash and self.Window and self.Window.Visible and self.SearchInput then
                pcall(function() self.SearchInput:CaptureFocus() end)
                return
            end
        end
        local menuKey = Keys.__menu and Keys.__menu.key or Cfg.menu_key
        if menuKey ~= "None" and name == menuKey then
            self:ToggleMenu()
            return
        end
        for flag, kb in pairs(Keys) do
            if flag ~= "__menu" and kb.key ~= "None" and kb.key == name then
                if kb.mode == "Hold" then
                    kb.down = true
                else
                    kb.toggled = not kb.toggled
                end
                self:RefreshKeys()
                self:RefreshKeyList()
            end
        end
    end))

    conn(UserInputService.InputEnded:Connect(function(input)
        local name = bindNameFromInput(input)
        if not name then return end
        local changed = false
        for flag, kb in pairs(Keys) do
            if flag ~= "__menu" and kb.mode == "Hold" and kb.key == name and kb.down then
                kb.down = false
                changed = true
            end
        end
        if changed then
            self:RefreshKeys()
            self:RefreshKeyList()
        end
    end))
end

-- solta binds Hold que ficaram presos (perdeu foco / aba trocou com tecla apertada)
function UI:PollHeldBinds()
    local changed = false
    for flag, kb in pairs(Keys) do
        if flag ~= "__menu" and kb.mode == "Hold" and kb.down and not bindHeld(kb.key) then
            kb.down = false
            changed = true
        end
    end
    if changed then
        self:RefreshKeys()
        self:RefreshKeyList()
    end
end

-- drag de paineis flutuantes (mesmo padrao do header da janela principal)
local function makePanelDraggable(panel, handle)
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            local startPos = panel.Position
            local startInput = input.Position
            local dragging = true
            local ch = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                    ch:Disconnect()
                end
            end)
            local mv
            mv = UserInputService.InputChanged:Connect(function(inp)
                if not dragging then mv:Disconnect() return end
                if inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch then
                    local delta = inp.Position - startInput
                    panel.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
                end
            end)
            conn(mv)
        end
    end)
end

local function invTypeToken(itype, slot)
    local t = string.lower(tostring(itype or ""))
    local sl = string.lower(tostring(slot or ""))
    if t:find("key") then return "success" end
    if t:find("weapon") or t:find("melee") or sl:find("item") or sl == "melee" then return "accent" end
    if t:find("ammo") then return "warn" end
    if t:find("food") or t:find("medical") or t:find("med") then return "success" end
    return "note"
end

--==============================================================================
-- 14b. UI -- INVENTORY VIEWER (painel flutuante dos players)
--==============================================================================
function UI:BuildInventoryViewer()
    local panel = new("Frame", {
        Name = "InventoryViewer",
        Size = UDim2.fromOffset(640, 448),
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = Theme.panel,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Visible = false,
        Active = true,
        ZIndex = 20,
    }, self.HudLayer)
    corner(panel, 14)
    sk(panel, "BackgroundColor3", "panel")
    skStroke(stroke(panel, Theme.outline, 1), "outline")
    self.InvViewer = panel

    local header = new("Frame", {
        Name = "Header",
        Size = UDim2.new(1, 0, 0, 58),
        BackgroundColor3 = Theme.card,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 21,
    }, panel)
    sk(header, "BackgroundColor3", "card")
    local hline = new("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        Position = UDim2.new(0, 0, 1, -1),
        BackgroundColor3 = Theme.line,
        BorderSizePixel = 0,
        ZIndex = 22,
    }, header)
    sk(hline, "BackgroundColor3", "line")
    local bar = new("Frame", {
        Size = UDim2.fromOffset(3, 26),
        Position = UDim2.fromOffset(16, 16),
        BackgroundColor3 = Theme.accent,
        BorderSizePixel = 0,
        ZIndex = 22,
    }, header)
    corner(bar, 1.5)
    sk(bar, "BackgroundColor3", "accent")
    sk(label(header, {
        Text = "INVENTORY VIEWER",
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = Theme.text,
        Position = UDim2.fromOffset(28, 12),
        Size = UDim2.new(0, 260, 0, 17),
        ZIndex = 22,
    }), "TextColor3", "text")
    sk(label(header, {
        Text = "Live inventory of every player in the server",
        TextSize = 10,
        TextColor3 = Theme.hint,
        Position = UDim2.fromOffset(28, 31),
        Size = UDim2.new(0, 320, 0, 14),
        ZIndex = 22,
    }), "TextColor3", "hint")
    self.InvHeaderInfo = sk(label(header, {
        Text = "",
        Font = Enum.Font.Code,
        TextSize = 10,
        TextColor3 = Theme.note,
        Position = UDim2.new(1, -170, 0, 21),
        Size = UDim2.fromOffset(156, 16),
        TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 22,
    }), "TextColor3", "note")
    makePanelDraggable(panel, header)

    -- coluna esquerda: lista de players
    local players = new("ScrollingFrame", {
        Name = "Players",
        Position = UDim2.fromOffset(12, 70),
        Size = UDim2.new(0, 178, 1, -82),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = Theme.line,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ZIndex = 21,
    }, panel)
    sk(players, "ScrollBarImageColor3", "line")
    new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, players)
    self.InvPlayerList = players

    -- coluna direita: detalhe do player selecionado
    local detail = new("Frame", {
        Name = "Detail",
        Position = UDim2.fromOffset(202, 70),
        Size = UDim2.new(1, -214, 0, 56),
        BackgroundColor3 = Theme.card,
        BorderSizePixel = 0,
        ZIndex = 21,
    }, panel)
    corner(detail, 10)
    sk(detail, "BackgroundColor3", "card")
    skStroke(stroke(detail, Theme.line, 1), "line")
    self.InvDetailName = sk(label(detail, {
        Text = "",
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = Theme.text,
        Position = UDim2.fromOffset(12, 7),
        Size = UDim2.new(1, -164, 0, 18),
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 22,
    }), "TextColor3", "text")
    self.InvDetailStats = sk(label(detail, {
        Text = "",
        Font = Enum.Font.Code,
        TextSize = 9,
        TextColor3 = Theme.hint,
        Position = UDim2.fromOffset(12, 28),
        Size = UDim2.new(1, -164, 0, 15),
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 22,
    }), "TextColor3", "hint")
    self.InvDetailTotal = sk(label(detail, {
        Text = "",
        Font = Enum.Font.Code,
        TextSize = 14,
        TextColor3 = Theme.accent,
        Position = UDim2.new(1, -152, 0, 16),
        Size = UDim2.fromOffset(140, 22),
        TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 22,
    }), "TextColor3", "accent")

    local items = new("ScrollingFrame", {
        Name = "Items",
        Position = UDim2.fromOffset(202, 134),
        Size = UDim2.new(1, -214, 1, -146),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = Theme.line,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ZIndex = 21,
    }, panel)
    sk(items, "ScrollBarImageColor3", "line")
    new("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, items)
    self.InvItems = items
end

function UI:UpdateInventoryViewer()
    local panel = self.InvViewer
    if not panel then return end
    local show = on("inv_viewer")
    if panel.Visible ~= show then
        panel.Visible = show
        if show then
            self.InvListSig = nil
            self.InvDetailSig = nil
        end
    end
    if not show then return end

    local data = State.invData
    if not data or not data.order or #data.order == 0 then
        self.InvHeaderInfo.Text = "scanning players..."
        return
    end
    self.InvHeaderInfo.Text = "bind " .. bindDisplay(Keys.inv_viewer and Keys.inv_viewer.key or "None")
    if not self.InvSelected or not data.data[self.InvSelected] then
        self.InvSelected = LocalPlayer.Name
        if not data.data[self.InvSelected] then self.InvSelected = data.order[1] end
    end

    local themeSig = tostring(Cfg.theme_mode) .. "|" .. tostring(Cfg.accent_preset) .. "|" .. tostring(Theme.accent)
    local listSig = themeSig .. "|" .. tostring(self.InvSelected)
    for _, name in ipairs(data.order) do
        local d = data.data[name]
        listSig = listSig .. "|" .. name .. ":" .. tostring(d.count) .. ":" .. tostring(d.total) .. ":" .. tostring(d.online)
    end
    if self.InvListSig ~= listSig then
        self.InvListSig = listSig
        for _, ch in ipairs(self.InvPlayerList:GetChildren()) do
            if ch:IsA("GuiObject") then ch:Destroy() end
        end
        for i, name in ipairs(data.order) do
            local d = data.data[name]
            local selected = name == self.InvSelected
            local row = btn(self.InvPlayerList, {
                Name = "Player_" .. name,
                Size = UDim2.new(1, 0, 0, 46),
                LayoutOrder = i,
                BackgroundColor3 = selected and mix(Theme.card, Theme.accent, 0.14) or Theme.card,
                BackgroundTransparency = 0,
                Text = "",
                Active = true,
                ZIndex = 22,
            })
            corner(row, 9)
            stroke(row, selected and Theme.accent or Theme.line, selected and 1.4 or 1)
            if selected then
                local selBar = new("Frame", {
                    Size = UDim2.fromOffset(3, 20),
                    Position = UDim2.fromOffset(4, 13),
                    BackgroundColor3 = Theme.accent,
                    BorderSizePixel = 0,
                    ZIndex = 23,
                }, row)
                corner(selBar, 1.5)
            end
            local av = new("Frame", {
                Size = UDim2.fromOffset(24, 24),
                Position = UDim2.fromOffset(12, 11),
                BackgroundColor3 = selected and Theme.accent or Theme.slate,
                BorderSizePixel = 0,
                ZIndex = 23,
            }, row)
            corner(av, UDim.new(1, 0))
            label(av, {
                Text = string.upper(string.sub(name, 1, 1)),
                Font = Enum.Font.GothamBold,
                TextSize = 11,
                TextColor3 = Theme.onText,
                Size = UDim2.fromScale(1, 1),
                TextXAlignment = Enum.TextXAlignment.Center,
                ZIndex = 24,
            })
            label(row, {
                Text = name .. (d.online and "" or "  (off)"),
                Font = Enum.Font.GothamMedium,
                TextSize = 11,
                TextColor3 = Theme.text,
                Position = UDim2.fromOffset(43, 7),
                Size = UDim2.new(1, -49, 0, 14),
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 23,
            })
            label(row, {
                Text = tostring(d.count) .. " itens  $" .. formatMoney(d.total),
                Font = Enum.Font.Code,
                TextSize = 9,
                TextColor3 = selected and Theme.note or Theme.hint,
                Position = UDim2.fromOffset(43, 23),
                Size = UDim2.new(1, -49, 0, 12),
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 23,
            })
            local who = name
            row.MouseButton1Click:Connect(function()
                if self.InvSelected == who then return end
                self.InvSelected = who
                self.InvListSig = nil
                self.InvDetailSig = nil
                task.defer(function() pcall(self.UpdateInventoryViewer, self) end)
            end)
        end
    end

    local d = data.data[self.InvSelected]
    if not d then return end
    self.InvDetailName.Text = self.InvSelected .. (self.InvSelected == LocalPlayer.Name and "  (you)" or "")
    local stats = string.format("%d itens  ·  %s  ·  %s",
        d.count, d.online and "online" or "offline", d.kda and ("K/D " .. tostring(d.kda)) or "K/D -")
    if d.equipped and d.equipped ~= "" then stats = stats .. "  ·  gun " .. tostring(d.equipped) end
    self.InvDetailStats.Text = stats
    self.InvDetailTotal.Text = "$" .. formatMoney(d.total)

    local detailSig = themeSig .. "|" .. self.InvSelected .. "|" .. tostring(d.count) .. "|" .. tostring(d.total)
    for _, it in ipairs(d.items) do
        detailSig = detailSig .. "|" .. it.name .. ":" .. tostring(it.amount) .. ":" .. tostring(it.price) .. ":" .. tostring(it.container)
    end
    if self.InvDetailSig ~= detailSig then
        self.InvDetailSig = detailSig
        for _, ch in ipairs(self.InvItems:GetChildren()) do
            if ch:IsA("GuiObject") then ch:Destroy() end
        end
        if #d.items == 0 then
            label(self.InvItems, {
                Text = "No replicated items for this player.",
                TextSize = 11,
                TextColor3 = Theme.hint,
                Size = UDim2.new(1, 0, 0, 42),
                LayoutOrder = 1,
                ZIndex = 22,
            })
        end
        for i, it in ipairs(d.items) do
            if i > 90 then break end
            local row = new("Frame", {
                Size = UDim2.new(1, -6, 0, 42),
                LayoutOrder = i,
                BackgroundColor3 = Theme.card,
                BorderSizePixel = 0,
                ZIndex = 22,
            }, self.InvItems)
            corner(row, 8)
            stroke(row, Theme.line, 1)
            local tag = new("Frame", {
                Size = UDim2.fromOffset(3, 22),
                Position = UDim2.fromOffset(7, 10),
                BackgroundColor3 = Theme[invTypeToken(it.itype, it.slot or it.container)],
                BorderSizePixel = 0,
                ZIndex = 23,
            }, row)
            corner(tag, 1.5)
            label(row, {
                Text = it.name .. ((it.amount and it.amount > 1) and ("  x" .. tostring(it.amount)) or ""),
                Font = Enum.Font.GothamMedium,
                TextSize = 12,
                TextColor3 = Theme.text,
                Position = UDim2.fromOffset(18, 5),
                Size = UDim2.new(1, -112, 0, 16),
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 23,
            })
            label(row, {
                Text = tostring(it.container or "Inventory") .. (it.itype and ("  ·  " .. tostring(it.itype)) or ""),
                Font = Enum.Font.Code,
                TextSize = 9,
                TextColor3 = Theme.hint,
                Position = UDim2.fromOffset(18, 22),
                Size = UDim2.new(1, -112, 0, 13),
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 23,
            })
            label(row, {
                Text = "$" .. formatMoney(it.price),
                Font = Enum.Font.Code,
                TextSize = 11,
                TextColor3 = it.price > 0 and Theme.accent or Theme.hint,
                Position = UDim2.new(1, -96, 0, 0),
                Size = UDim2.fromOffset(86, 42),
                TextXAlignment = Enum.TextXAlignment.Right,
                ZIndex = 23,
            })
        end
    end
end

--==============================================================================
-- 14c. UI -- LOCATION RADAR (mapa sem GPS) + QUEST LOG
--==============================================================================
function UI:BuildLocationHud()
    local root = new("Frame", {
        Name = "LocationHud",
        Size = UDim2.fromOffset(212, 312),
        AnchorPoint = Vector2.new(1, 1),
        Position = UDim2.new(1, -14, 1, -14),
        BackgroundColor3 = Theme.panel,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Visible = Cfg.loc_map == true,
        Active = true,
        ZIndex = 10,
    }, self.HudLayer)
    corner(root, 14)
    sk(root, "BackgroundColor3", "panel")
    skStroke(stroke(root, Theme.outline, 1), "outline")

    local header = new("Frame", {
        Name = "Header",
        Size = UDim2.new(1, 0, 0, 48),
        BackgroundColor3 = Theme.card,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 11,
    }, root)
    sk(header, "BackgroundColor3", "card")
    local bar = new("Frame", {
        Size = UDim2.fromOffset(3, 24),
        Position = UDim2.fromOffset(13, 12),
        BackgroundColor3 = Theme.accent,
        BorderSizePixel = 0,
        ZIndex = 12,
    }, header)
    corner(bar, 1.5)
    sk(bar, "BackgroundColor3", "accent")
    sk(label(header, {
        Text = "LOCATION",
        Font = Enum.Font.GothamBold,
        TextSize = 8,
        TextColor3 = Theme.hint,
        Position = UDim2.fromOffset(24, 7),
        Size = UDim2.new(0, 120, 0, 10),
        ZIndex = 12,
    }), "TextColor3", "hint")
    local mapLabel = sk(label(header, {
        Text = "MAP",
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = Theme.text,
        Position = UDim2.fromOffset(24, 19),
        Size = UDim2.new(1, -104, 0, 18),
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 12,
    }), "TextColor3", "text")
    local headChip = new("Frame", {
        Size = UDim2.fromOffset(64, 24),
        Position = UDim2.new(1, -74, 0, 12),
        BackgroundColor3 = Theme.track,
        BorderSizePixel = 0,
        ZIndex = 12,
    }, header)
    corner(headChip, 7)
    sk(headChip, "BackgroundColor3", "track")
    local heading = sk(label(headChip, {
        Text = "N 0°",
        Font = Enum.Font.Code,
        TextSize = 9,
        TextColor3 = Theme.accent,
        Size = UDim2.fromScale(1, 1),
        TextXAlignment = Enum.TextXAlignment.Center,
        ZIndex = 13,
    }), "TextColor3", "accent")
    makePanelDraggable(root, header)

    local RSIZE = 184
    local radar = new("Frame", {
        Name = "Radar",
        Size = UDim2.fromOffset(RSIZE, RSIZE),
        Position = UDim2.fromOffset(14, 56),
        BackgroundColor3 = Theme.track,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 11,
    }, root)
    corner(radar, 12)
    sk(radar, "BackgroundColor3", "track")
    skStroke(stroke(radar, Theme.line, 1), "line")

    -- aneis + cruz
    for _, rs in ipairs({ 66, 132 }) do
        local ring = new("Frame", {
            Size = UDim2.fromOffset(rs, rs),
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ZIndex = 12,
        }, radar)
        corner(ring, UDim.new(1, 0))
        skStroke(stroke(ring, Theme.line, 1), "line")
    end
    local hLine = new("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        Position = UDim2.new(0, 0, 0.5, -0.5),
        BackgroundColor3 = Theme.line,
        BackgroundTransparency = 0.4,
        BorderSizePixel = 0,
        ZIndex = 12,
    }, radar)
    sk(hLine, "BackgroundColor3", "line")
    local vLine = new("Frame", {
        Size = UDim2.new(0, 1, 1, 0),
        Position = UDim2.new(0.5, -0.5, 0, 0),
        BackgroundColor3 = Theme.line,
        BackgroundTransparency = 0.4,
        BorderSizePixel = 0,
        ZIndex = 12,
    }, radar)
    sk(vLine, "BackgroundColor3", "line")

    -- pontos cardeais
    local function cardinal(text, pos, size)
        sk(label(radar, {
            Text = text,
            Font = Enum.Font.Code,
            TextSize = 8,
            TextColor3 = Theme.hint,
            Position = pos,
            Size = size,
            TextXAlignment = Enum.TextXAlignment.Center,
            ZIndex = 13,
        }), "TextColor3", "hint")
    end
    cardinal("N", UDim2.new(0.5, -8, 0, 3), UDim2.fromOffset(16, 10))
    cardinal("S", UDim2.new(0.5, -8, 1, -13), UDim2.fromOffset(16, 10))
    cardinal("E", UDim2.new(1, -14, 0.5, -5), UDim2.fromOffset(12, 10))
    cardinal("W", UDim2.new(0, 3, 0.5, -5), UDim2.fromOffset(12, 10))

    -- pool de dots (players / vendors / exits)
    local dots = {}
    for i = 1, 28 do
        local dot = new("Frame", {
            Size = UDim2.fromOffset(6, 6),
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            BackgroundColor3 = Theme.accent,
            BorderSizePixel = 0,
            Visible = false,
            ZIndex = 14,
        }, radar)
        corner(dot, UDim.new(1, 0))
        dots[i] = dot
    end

    -- marcador do proprio player (seta = direcao da camera)
    local marker = new("Frame", {
        Name = "PlayerMarker",
        Size = UDim2.fromOffset(18, 18),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        BackgroundTransparency = 1,
        ZIndex = 15,
    }, radar)
    local mCircle = new("Frame", {
        Size = UDim2.fromOffset(8, 8),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        BackgroundColor3 = Theme.accent,
        BorderSizePixel = 0,
        ZIndex = 16,
    }, marker)
    corner(mCircle, UDim.new(1, 0))
    sk(mCircle, "BackgroundColor3", "accent")
    local mPointer = new("Frame", {
        Size = UDim2.fromOffset(2.4, 8),
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 0, 1),
        BackgroundColor3 = Theme.accent,
        BorderSizePixel = 0,
        ZIndex = 16,
    }, marker)
    corner(mPointer, 1.2)
    sk(mPointer, "BackgroundColor3", "accent")

    local coords = sk(label(root, {
        Text = "X 0  Y 0  Z 0",
        Font = Enum.Font.Code,
        TextSize = 10,
        TextColor3 = Theme.text,
        Position = UDim2.fromOffset(14, 247),
        Size = UDim2.fromOffset(RSIZE, 16),
        TextXAlignment = Enum.TextXAlignment.Center,
        ZIndex = 12,
    }), "TextColor3", "text")

    -- legenda
    local legend = new("Frame", {
        Size = UDim2.new(1, -28, 0, 14),
        Position = UDim2.fromOffset(14, 268),
        BackgroundTransparency = 1,
        ZIndex = 12,
    }, root)
    local function legendItem(x, token, text)
        local ld = new("Frame", {
            Size = UDim2.fromOffset(6, 6),
            Position = UDim2.fromOffset(x, 4),
            BackgroundColor3 = Theme[token],
            BorderSizePixel = 0,
            ZIndex = 13,
        }, legend)
        corner(ld, UDim.new(1, 0))
        sk(ld, "BackgroundColor3", token)
        sk(label(legend, {
            Text = text,
            TextSize = 9,
            TextColor3 = Theme.hint,
            Position = UDim2.fromOffset(x + 10, 0),
            Size = UDim2.fromOffset(48, 14),
            ZIndex = 13,
        }), "TextColor3", "hint")
    end
    legendItem(2, "accent", "players")
    legendItem(64, "success", "vendors")
    legendItem(128, "warn", "exits")

    sk(label(root, {
        Text = "client radar · no GPS item needed",
        TextSize = 8,
        TextColor3 = Theme.hint,
        Position = UDim2.fromOffset(14, 287),
        Size = UDim2.fromOffset(RSIZE, 12),
        TextXAlignment = Enum.TextXAlignment.Center,
        ZIndex = 12,
    }), "TextColor3", "hint")

    self.LocHud = {
        Root = root,
        Radar = radar,
        Dots = dots,
        PlayerMarker = marker,
        MapLabel = mapLabel,
        Heading = heading,
        Coords = coords,
    }
end

function UI:UpdateQuestLog()
    local lbl = self.QuestLog
    if not lbl then return end
    local snap = State.questSnap
    if not snap then
        if lbl.Text ~= "waiting for quest data..." then lbl.Text = "waiting for quest data..." end
        return
    end
    local lines = {}
    if snap.last and snap.last.text and snap.last.text ~= "" then
        table.insert(lines, "> " .. tostring(snap.last.text))
    end
    local myPos = State.root and State.root.Position or nil
    local function distTo(vendor)
        if not vendor or not myPos then return nil end
        local inst = Workspace:FindFirstChild(vendor)
        local part = inst and (inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true))
        if not part then return nil end
        return math.floor((part.Position - myPos).Magnitude * 0.28 + 0.5)
    end
    if #snap.active == 0 then
        table.insert(lines, "No active quests.")
    end
    for _, q in ipairs(snap.active) do
        local vendor = q.vendor or "?"
        local d = distTo(q.vendor)
        table.insert(lines, string.format("[%s] %s -> %s%s",
            q.readyComplete and "READY" or "ACTIVE", q.name, vendor,
            d and ("  " .. d .. "m") or ""))
        for _, o in ipairs(q.objectives) do
            local mark = o.done and "[x]" or "[ ]"
            local detail = ""
            if o.otype == "HandOver" then
                detail = string.format("  %s have %d/%d", tostring(o.item or "?"), o.have or 0, o.amount)
            elseif o.amount and o.amount > 1 then
                detail = string.format("  %d/%d", o.progress or 0, o.amount)
            end
            table.insert(lines, string.format("  %s %s%s%s", mark, o.otype, o.optional and " (opt)" or "", detail))
        end
    end
    if #snap.available > 0 then
        local av = {}
        for _, a in ipairs(snap.available) do table.insert(av, a.vendor .. " -> " .. a.quest) end
        table.insert(lines, "Available: " .. table.concat(av, ", "))
    else
        table.insert(lines, "Available: none")
    end
    local text = table.concat(lines, "\n")
    if lbl.Text ~= text then lbl.Text = text end
end

function UI:BuildCombatTabs()
    -- ============================== AIMBOT ==============================
    local aimTab = self:Tab("Aimbot", "Camera aim, target filters and hitbox selection")
    local s = self:Section(aimTab, "Aimbot", "Left")
    self:AddToggle(s, "Aimbot", "aimbot", { keybind = true, tooltip = "Camera aimbot. Hold the keybind (default E) or set the key to None." })
    self:AddSlider(s, "Aim Speed", "aimbot_speed", { min = 1, max = 20, step = 0.5, decimals = 1, tooltip = "Higher = snappier camera lock." })
    self:AddSlider(s, "FOV Radius", "aimbot_fov", { min = 10, max = 600, step = 5, suffix = "px" })
    self:AddToggle(s, "Dynamic FOV", "aimbot_dynamic_fov", { tooltip = "Scales the FOV radius with the camera zoom." })
    self:AddToggle(s, "Draw FOV", "aimbot_fov_circle")
    self:AddColor(s, "FOV Color", "col_fov")

    s = self:Section(aimTab, "Target", "Left")
    self:AddToggle(s, "Target Players", "aimbot_players")
    self:AddToggle(s, "Target AI", "aimbot_ai")
    self:AddToggle(s, "Target Vehicles", "aimbot_vehicles")
    self:AddSlider(s, "Max Distance", "aimbot_maxdist", { min = 50, max = 2000, step = 10, suffix = "m" })
    self:AddToggle(s, "Wall Check", "aimbot_vischeck", { tooltip = "Only aim at parts with clear line of sight." })
    self:AddToggle(s, "Allow Wallbangs", "aimbot_wallbang", { tooltip = "Aim even without line of sight (penetration)." })
    self:AddToggle(s, "Smart Target", "aimbot_smart", { tooltip = "Prefers the target closest to the crosshair." })
    self:AddToggle(s, "Sticky Target", "aimbot_sticky", { tooltip = "Keeps the current target while it stays valid." })

    s = self:Section(aimTab, "Hitbox", "Right")
    self:AddDropdown(s, "Aim Part", "aimbot_part", { options = PART_OPTIONS, tooltip = "Body part used as the aim point." })
    self:AddToggle(s, "HSR Targeting", "aimbot_hsr", { tooltip = "Hitbox selection resolver: picks the best exposed part (head priority)." })
    self:AddToggle(s, "Prediction", "aimbot_prediction", { tooltip = "Leads moving targets using the held ammo projectile speed." })

    s = self:Section(aimTab, "Notes", "Right")
    self:AddLabel(s, "Aimbot moves the camera smoothly toward the target. Silent Aim (next tab) redirects bullets without touching the camera. Target Server Pos and Resolver live in Silent -> Manipulation.", { wrap = true })

    -- ============================== SILENT ==============================
    local silTab = self:Tab("Silent", "Silent aim, hit chance, FOV and manipulation")
    s = self:Section(silTab, "Silent Aim", "Left")
    self:AddToggle(s, "Silent Aim", "silent", { tooltip = "Redirects your bullets to the selected target without moving the camera." })
    self:AddToggle(s, "Hit Redirect", "silent_redirect", { tooltip = "Method 2: redirects the ProjectileInflict hit report to the target part (fallback when the aim-part CFrame is ignored)." })
    self:AddSlider(s, "Hit Chance", "silent_hitchance", { min = 0, max = 100, step = 1, suffix = "%" })
    self:AddSlider(s, "Silent FOV", "silent_fov", { min = 10, max = 600, step = 5, suffix = "px" })
    self:AddToggle(s, "Dynamic FOV", "silent_dynamic_fov", { tooltip = "Scales the FOV radius with the camera zoom." })
    self:AddToggle(s, "Draw Silent FOV", "silent_fov_circle")
    self:AddToggle(s, "FOV Glow", "silent_fov_glow", { tooltip = "Soft glow rings around the silent FOV circle." })
    self:AddColor(s, "Silent FOV Color", "col_silent_fov")

    s = self:Section(silTab, "Target", "Left")
    self:AddToggle(s, "Target Players", "silent_players")
    self:AddToggle(s, "Target AI", "silent_ai")
    self:AddToggle(s, "Target Vehicles", "silent_vehicles")
    self:AddSlider(s, "Max Distance", "silent_maxdist", { min = 50, max = 2000, step = 10, suffix = "m" })
    self:AddToggle(s, "Wall Check", "silent_vischeck", { tooltip = "Only shoot targets with clear line of sight." })
    self:AddToggle(s, "Allow Wallbangs", "silent_wallbang", { tooltip = "Shoot even without line of sight (penetration)." })
    self:AddToggle(s, "Smart Target", "silent_smart", { tooltip = "Prefers the target closest to the crosshair." })
    self:AddToggle(s, "Sticky Target", "silent_sticky", { tooltip = "Keeps the current target while it stays valid." })

    s = self:Section(silTab, "Hitbox", "Right")
    self:AddDropdown(s, "Aim Part", "silent_part", { options = PART_OPTIONS, tooltip = "Body part used as the silent aim point." })
    self:AddToggle(s, "HSR Targeting", "silent_hsr", { tooltip = "Hitbox selection resolver: picks the best exposed part (head priority)." })
    self:AddToggle(s, "Prediction", "silent_prediction", { tooltip = "Leads moving targets using the held ammo projectile speed." })

    s = self:Section(silTab, "Manipulation", "Right")
    self:AddToggle(s, "Target Server Pos", "target_server_pos", { keybind = true, tooltip = "Uses the server-verified position (UAC LastVerifiedPos) as target point." })
    self:AddToggle(s, "Resolver", "resolver", { keybind = true, tooltip = "Offsets your origin while shooting to beat desync/position checks." })
    self:AddDropdown(s, "Resolver Mode", "resolver_mode", { options = RESOLVER_MODES, tooltip = "On Shot: only while holding mouse1. On Toggle: while the keybind is active." })
    self:AddSlider(s, "Resolver Amount", "resolver_amount", { min = 0, max = 15, step = 0.1, decimals = 1, suffix = "m" })
    self:AddDropdown(s, "Resolver Axis", "resolver_axis", { options = RESOLVER_AXES, tooltip = "Axis used by the resolver offset (Y = vertical, like the rathack)." })
    self:AddToggle(s, "Resolver Body", "resolver_body", { tooltip = "Pins your character at the saved position + offset while resolving." })
    self:AddToggle(s, "Resolver Origin", "resolver_origin", { tooltip = "Offsets the bullet origin on the resolver axis." })
    self:AddToggle(s, "Reverse Resolver", "reverse_resolver", { keybind = true, tooltip = "Same as Resolver but offsets upward." })
    self:AddDropdown(s, "Reverse Mode", "reverse_resolver_mode", { options = RESOLVER_MODES })
    self:AddSlider(s, "Reverse Amount", "reverse_resolver_amount", { min = 0, max = 15, step = 0.1, decimals = 1, suffix = "m" })

    -- ============================== WEAPON ==============================
    local wepTab = self:Tab("Weapon", "Spread, recoil, fire rate, reload and animations")
    s = self:Section(wepTab, "Accuracy", "Left")
    self:AddToggle(s, "No Spread", "nospread")
    self:AddToggle(s, "No Recoil", "norecoil")
    self:AddToggle(s, "Recoil Override", "recoil_override", { tooltip = "Custom recoil multiplier. 0 = no recoil, 1 = vanilla." })
    self:AddSlider(s, "Recoil Multiplier", "recoil_amount", { min = 0, max = 2, step = 0.05, decimals = 2 })
    self:AddToggle(s, "No Bullet Drop", "nobulletdrop")
    self:AddToggle(s, "No Drag", "nodrag")
    self:AddToggle(s, "No Sway", "nosway")
    self:AddToggle(s, "No Bob", "nobob")

    s = self:Section(wepTab, "Handling", "Left")
    self:AddToggle(s, "Instant Equip", "instantequip")
    self:AddToggle(s, "Instant Reload", "instantreload")
    self:AddToggle(s, "Instant Lean", "instantlean")
    self:AddToggle(s, "Anti Obstruction", "antiobstruction", { tooltip = "Zeroes wall-touch weapon offset (TouchWall*)." })
    self:AddToggle(s, "Sprint While Shooting", "sprintwhileshoot", { tooltip = "Keeps the sprint state while firing." })
    self:AddToggle(s, "Remove Aim Restrictions", "removeaimrestrictions", { tooltip = "Forces allowAiming on every weapon state update." })
    self:AddToggle(s, "Force Fire Mode", "forcefiremode", { tooltip = "Unlocks Auto and Semi on every weapon." })
    self:AddToggle(s, "No Bolt", "nobolt", { tooltip = "Skips bolt-action cycling (NeedsCycle / useDebounce)." })
    self:AddToggle(s, "Insta Nade", "instanade", { tooltip = "Zeroes the grenade throw delay." })
    self:AddToggle(s, "Fire Underwater", "fireunderwater", { tooltip = "Allows shooting while submerged." })
    self:AddToggle(s, "Ignore Water", "ignorewater", { tooltip = "Visibility raycasts ignore water." })

    s = self:Section(wepTab, "Firepower", "Right")
    self:AddToggle(s, "Fire Rate Override", "firerate")
    self:AddSlider(s, "Fire Rate Delay", "firerate_delay", { min = 0, max = 1, step = 0.01, decimals = 2, suffix = "s", tooltip = "Lower = faster. 0 is near-instant." })
    self:AddSlider(s, "Multibullet", "multibullet", { min = 1, max = 20, step = 1, tooltip = "Calls CreateBullet N times per shot." })
    self:AddToggle(s, "Instant Hit", "instanthit", { tooltip = "Sends a hitscan ProjectileInflict to the silent target on every shot." })
    self:AddToggle(s, "Hit Override", "hitoverride", { tooltip = "Forces FaceHitBox on ProjectileInflict." })
    self:AddToggle(s, "Auto Fill Mags", "autofillmags", { tooltip = "Reloads when the mag is not full and a compatible mag is in the inventory." })
    self:AddToggle(s, "Remove Weight", "noweight")

    s = self:Section(wepTab, "Feedback", "Right")
    self:AddToggle(s, "Hit Logs", "hitlogs")
    self:AddToggle(s, "Hit Tracers", "hittracers")
    self:AddColor(s, "Tracer Color", "col_tracer")
    self:AddToggle(s, "Hit Notifications", "notify_hits")

    s = self:Section(wepTab, "Skin Changer", "Right")
    self:AddToggle(s, "Skin Changer", "skinchanger", { tooltip = "Recolors the local weapon viewmodel." })
    self:AddColor(s, "Skin Color", "skin_color")
    self:AddDropdown(s, "Material", "skin_material", { options = SKIN_MATERIALS })
end

--==============================================================================
-- 16. FEATURE TREE (UI) -- MOVEMENT / VISUALS / CAMERA / WORLD / LOOT / SETTINGS
--==============================================================================
local LOOT_TYPE_OPTIONS = { "Price", "Barter", "Weapons", "Attachments", "Ammo", "Food", "Keys", "Clothing" }

function UI:BuildWorldTabs()
    -- ============================== MOVEMENT ==============================
    local movTab = self:Tab("Movement", "Speed, jump, bhop and damage bypass")
    local s = self:Section(movTab, "Speed", "Left")
    self:AddToggle(s, "Speed", "speed", { keybind = true, tooltip = "Movement speed hack. Toggle the keybind or set it to None." })
    self:AddSlider(s, "Speed Value", "speed_val", { min = 1, max = 300, step = 1 })
    self:AddDropdown(s, "Speed Mode", "speed_mode", { options = SPEED_MODES, tooltip = "WalkSpeed = native humanoid speed. Translate / CFrame = velocity based." })
    self:AddToggle(s, "Bhop", "bhop", { keybind = true, tooltip = "Auto jump while moving (holds Space)." })
    self:AddToggle(s, "OmniSprint", "omnisprint", { tooltip = "Forces the sprint state every frame." })
    self:AddToggle(s, "Jump Override", "jump_override")
    self:AddSlider(s, "Jump Height", "jump_val", { min = 0, max = 300, step = 1, tooltip = "Absolute Humanoid.JumpHeight." })

    s = self:Section(movTab, "Survival", "Left")
    self:AddToggle(s, "No Fall Damage", "nofall")
    self:AddToggle(s, "No Fracture", "nofracture", { tooltip = "Zeroes the LegFracture gameplay variable." })
    self:AddToggle(s, "Spiderman", "spiderman", { keybind = true, tooltip = "Climbs walls in front of you (raycast 5 studs, Climbing state)." })
    self:AddToggle(s, "Anti Drown", "antidrown", { tooltip = "Blocks the Drowning remote." })

    s = self:Section(movTab, "Physics", "Right")
    self:AddToggle(s, "Gravity Override", "gravity_override")
    self:AddSlider(s, "Gravity", "gravity_val", { min = 0, max = 500, step = 1 })
    self:AddToggle(s, "Hip Height Override", "hipheight_override")
    self:AddSlider(s, "Hip Height", "hipheight_val", { min = -5, max = 10, step = 0.1, decimals = 1 })
    self:AddToggle(s, "Max Slope Override", "maxangle_override")
    self:AddSlider(s, "Max Slope Angle", "maxangle_val", { min = 0, max = 89, step = 1, suffix = " deg" })

    -- ============================== VISUALS ==============================
    local visTab = self:Tab("Visuals", "ESP, highlights, tracers and FOV visuals")
    s = self:Section(visTab, "Players", "Left")
    self:AddToggle(s, "Player ESP", "esp_players")
    self:AddToggle(s, "Box", "esp_p_box")
    self:AddToggle(s, "Name", "esp_p_name")
    self:AddToggle(s, "Distance", "esp_p_dist")
    self:AddToggle(s, "Health Bar", "esp_p_healthbar")
    self:AddToggle(s, "Health Text", "esp_p_health")
    self:AddToggle(s, "KDA", "esp_p_kda")
    self:AddToggle(s, "Server Pos", "esp_p_uac", { tooltip = "Shows the server-verified position marker (UAC LastVerifiedPos)." })
    self:AddToggle(s, "Highlight", "esp_p_highlight")
    self:AddSlider(s, "Max Distance", "esp_p_maxdist", { min = 50, max = 3000, step = 50, suffix = "m" })
    self:AddColor(s, "Box Color", "col_p_box")
    self:AddColor(s, "Name Color", "col_p_name")
    self:AddColor(s, "Distance Color", "col_p_dist")
    self:AddColor(s, "Health Color", "col_p_health")

    s = self:Section(visTab, "AI", "Left")
    self:AddToggle(s, "AI ESP", "esp_ai")
    self:AddToggle(s, "Box", "esp_ai_box")
    self:AddToggle(s, "Name", "esp_ai_name")
    self:AddToggle(s, "Distance", "esp_ai_dist")
    self:AddToggle(s, "Health Bar", "esp_ai_healthbar")
    self:AddToggle(s, "Health Text", "esp_ai_health")
    self:AddToggle(s, "Highlight", "esp_ai_highlight")
    self:AddSlider(s, "Max Distance", "esp_ai_maxdist", { min = 50, max = 3000, step = 50, suffix = "m" })
    self:AddColor(s, "Box Color", "col_ai_box")
    self:AddColor(s, "Name Color", "col_ai_name")
    self:AddColor(s, "Distance Color", "col_ai_dist")
    self:AddColor(s, "Health Color", "col_ai_health")

    s = self:Section(visTab, "World Objects", "Right")
    self:AddToggle(s, "Vehicle ESP", "esp_vehicles")
    self:AddToggle(s, "Vehicle Name", "esp_v_name")
    self:AddToggle(s, "Vehicle Distance", "esp_v_dist")
    self:AddSlider(s, "Vehicle Max Distance", "esp_v_maxdist", { min = 50, max = 3000, step = 50, suffix = "m" })
    self:AddToggle(s, "Corpse ESP", "esp_corpses")
    self:AddSlider(s, "Corpse Max Distance", "esp_corpses_maxdist", { min = 10, max = 1000, step = 10, suffix = "m" })
    self:AddToggle(s, "Container ESP", "esp_containers")
    self:AddSlider(s, "Container Max Distance", "esp_containers_maxdist", { min = 10, max = 1000, step = 10, suffix = "m" })
    self:AddToggle(s, "Exit ESP", "esp_exits")
    self:AddColor(s, "Vehicle Color", "col_veh")
    self:AddColor(s, "Corpse Color", "col_corpse")
    self:AddColor(s, "Container Color", "col_container")
    self:AddColor(s, "Exit Color", "col_exit")

    s = self:Section(visTab, "Loot & Keys", "Right")
    self:AddToggle(s, "Loot ESP", "esp_loot", { tooltip = "Shows items dropped on the ground (Workspace.DroppedItems)." })
    self:AddToggle(s, "Loot Name", "esp_loot_name")
    self:AddToggle(s, "Loot Distance", "esp_loot_dist")
    self:AddToggle(s, "Loot Price", "esp_loot_price", { tooltip = "Appends the item price to the distance line." })
    self:AddToggle(s, "Loot Dropped By", "esp_loot_dropped", { tooltip = "Appends the DroppedBy attribute (player who dropped it)." })
    self:AddSlider(s, "Loot Max Distance", "esp_loot_maxdist", { min = 10, max = 3000, step = 10, suffix = "m" })
    self:AddColor(s, "Loot Color", "col_loot")
    self:AddToggle(s, "Keys ESP", "esp_keys", { tooltip = "Shows dropped keys and keycard items." })
    self:AddToggle(s, "Dropped Keys", "esp_keys_dropped")
    self:AddToggle(s, "Key Doors", "esp_keys_doors", { tooltip = "Shows doors that require a key (Model attribute KeyDoor)." })
    self:AddToggle(s, "Key Name", "esp_keys_name")
    self:AddToggle(s, "Key Distance", "esp_keys_dist")
    self:AddSlider(s, "Keys Max Distance", "esp_keys_maxdist", { min = 10, max = 3000, step = 10, suffix = "m" })
    self:AddColor(s, "Key Color", "col_key")
    self:AddColor(s, "Key Door Color", "col_keydoor")

    s = self:Section(visTab, "General", "Right")
    self:AddColor(s, "Highlight Color", "col_highlight")
    self:AddSlider(s, "Refresh Rate", "esp_refresh", { min = 15, max = 144, step = 1, suffix = " fps" })
    self:AddSlider(s, "Text Size", "esp_textsize", { min = 9, max = 22, step = 1 })
    self:AddToggle(s, "Watermark", "watermark")
    self:AddToggle(s, "Keybind List", "keybind_list")

    s = self:Section(visTab, "Intel", "Right")
    self:AddToggle(s, "Inventory Viewer", "inv_viewer", { keybind = true, tooltip = "Floating panel with every player's replicated inventory, value and K/D. Click the chip, then press any mouse button to bind." })
    self:AddToggle(s, "Location Map", "loc_map", { keybind = true, tooltip = "Radar card with your position, heading and nearby players, vendors and exits (no GPS item needed)." })
    self:AddSlider(s, "Map Range", "loc_range", { min = 20, max = 2000, step = 10, suffix = "m" })
    self:AddToggle(s, "Map: Players", "loc_players")
    self:AddToggle(s, "Map: Vendors", "loc_vendors")
    self:AddToggle(s, "Map: Exits", "loc_exits")

    -- ============================== CAMERA ==============================
    local camTab = self:Tab("Camera", "Third person, FOV, zoom and viewmodel")
    s = self:Section(camTab, "Camera", "Left")
    self:AddToggle(s, "Third Person", "thirdperson", { keybind = true, tooltip = "Moves the camera behind the character." })
    self:AddSlider(s, "Third Person Distance", "thirdperson_dist", { min = 1, max = 30, step = 0.5, decimals = 1 })

    s = self:Section(camTab, "FOV", "Left")
    self:AddToggle(s, "FOV Changer", "fov_changer")
    self:AddSlider(s, "FOV Value", "fov_val", { min = 30, max = 120, step = 1 })
    self:AddToggle(s, "Zoom", "zoom", { keybind = true, tooltip = "Temporarily applies the zoom FOV." })
    self:AddSlider(s, "Zoom Value", "zoom_val", { min = 5, max = 120, step = 1 })

    s = self:Section(camTab, "Viewmodel", "Right")
    self:AddToggle(s, "Viewmodel Offset", "vm_offset")
    self:AddSlider(s, "Offset X", "vm_x", { min = -10, max = 10, step = 0.1, decimals = 1 })
    self:AddSlider(s, "Offset Y", "vm_y", { min = -10, max = 10, step = 0.1, decimals = 1 })
    self:AddSlider(s, "Offset Z", "vm_z", { min = -10, max = 10, step = 0.1, decimals = 1 })

    -- ============================== WORLD ===============================
    local worldTab = self:Tab("World", "Fog, vegetation, lighting and potato mode")
    s = self:Section(worldTab, "Atmosphere", "Left")
    self:AddToggle(s, "No Fog", "nofog")
    self:AddSlider(s, "Fog End", "fog_end", { min = 100, max = 20000, step = 100, suffix = " studs" })
    self:AddToggle(s, "Fog Override", "fog_override", { tooltip = "Overrides Atmosphere.Density with a custom value (No Fog takes priority)." })
    self:AddSlider(s, "Fog Density", "fog_density", { min = 0, max = 1, step = 0.01, decimals = 2 })
    self:AddSlider(s, "Fog Start", "fog_start", { min = 0, max = 500, step = 5, suffix = " studs" })
    self:AddToggle(s, "No Clouds", "noclouds")
    self:AddToggle(s, "No Bloom", "nobloom")
    self:AddToggle(s, "Time of Day", "tod")
    self:AddSlider(s, "Clock Time", "tod_val", { min = 0, max = 24, step = 0.5, decimals = 1, suffix = "h" })
    self:AddButton(s, "Time: Dawn 06:00", function()
        Cfg.tod = true
        Cfg.tod_val = 6
        if ApplyWorld then ApplyWorld() end
        self:RefreshAll()
    end)
    self:AddButton(s, "Time: Noon 12:00", function()
        Cfg.tod = true
        Cfg.tod_val = 12
        if ApplyWorld then ApplyWorld() end
        self:RefreshAll()
    end)
    self:AddButton(s, "Time: Dusk 18:00", function()
        Cfg.tod = true
        Cfg.tod_val = 18
        if ApplyWorld then ApplyWorld() end
        self:RefreshAll()
    end)
    self:AddButton(s, "Time: Night 00:00", function()
        Cfg.tod = true
        Cfg.tod_val = 0
        if ApplyWorld then ApplyWorld() end
        self:RefreshAll()
    end)

    s = self:Section(worldTab, "Performance", "Left")
    self:AddToggle(s, "No Grass", "nograss")
    self:AddToggle(s, "No Foliage", "nofoliage")
    self:AddToggle(s, "No Particles", "noparticles")
    self:AddToggle(s, "Potato Mode", "potato", { tooltip = "Turns off post-processing, particles, foliage, shadows and drops render quality." })

    s = self:Section(worldTab, "Notes", "Right")
    self:AddLabel(s, "World changes are client-side only and are re-applied every second. Turning a toggle off restores the original value saved when it was first applied.", { wrap = true })

    -- ============================== LOOT & MISC =========================
    local lootTab = self:Tab("Loot & Misc", "Hover loot, auto loot, mines and auto shot")
    s = self:Section(lootTab, "Hover Loot", "Left")
    self:AddToggle(s, "Hover Loot", "hoverloot", { keybind = true, tooltip = "Loots whatever is under the mouse (container inventory or ground item)." })

    s = self:Section(lootTab, "Auto Loot", "Left")
    self:AddToggle(s, "Auto Loot", "autoloot", { tooltip = "Loots selected item types from any container you open." })
    self:AddDropdown(s, "Loot Types", "autoloot_types", { multi = true, options = LOOT_TYPE_OPTIONS, tooltip = "Item types to take automatically." })
    self:AddSlider(s, "Min Price", "autoloot_price", { min = 0, max = 50000, step = 100, suffix = " R$", tooltip = "Price type threshold." })

    s = self:Section(lootTab, "Mines", "Left")
    self:AddToggle(s, "Mine Manipulation", "mine_manip", { tooltip = "Enables the mine actions below." })
    self:AddToggle(s, "Highlight Mines", "mine_highlight")
    self:AddToggle(s, "Remove Mines", "mine_remove", { tooltip = "Destroys mine instances locally." })
    self:AddButton(s, "Explode All Mines", function()
        if self.Actions and self.Actions.ExplodeMines then self.Actions.ExplodeMines() end
    end, { danger = true })

    s = self:Section(lootTab, "Auto Shot", "Right")
    self:AddToggle(s, "Auto Shot", "autoshot", { keybind = true, tooltip = "Triggerbot: fires when a valid target is under the crosshair, at the screen center or the silent target." })
    self:AddDropdown(s, "Mode", "autoshot_mode", { options = AUTOSHOT_MODES, tooltip = "Crosshair = mouse pointer. Center = screen center raycast. FOV = silent aim target." })
    self:AddToggle(s, "Target Players", "autoshot_players")
    self:AddToggle(s, "Target AI", "autoshot_ai")
    self:AddSlider(s, "Delay", "autoshot_delay", { min = 0, max = 0.5, step = 0.01, decimals = 2, suffix = "s", tooltip = "How long the trigger stays held per shot (and the minimum time between shots)." })
    self:AddSlider(s, "Max Distance", "autoshot_maxdist", { min = 10, max = 1000, step = 10, suffix = "m" })
    self:AddToggle(s, "Wall Check", "autoshot_vischeck")


    -- ============================== SETTINGS ============================
    local setTab = self:Tab("Settings", "Configs, menu, interface and misc")
    s = self:Section(setTab, "Configuration", "Left")
    self:AddTextbox(s, "Config Name", "config_name", { placeholder = "default" })
    self:AddButton(s, "Save Config", function()
        if self.Actions and self.Actions.SaveConfig then self.Actions.SaveConfig() end
    end, { accent = true })
    self:AddButton(s, "Load Config", function()
        if self.Actions and self.Actions.LoadConfig then self.Actions.LoadConfig() end
    end)
    self:AddButton(s, "Delete Config", function()
        if self.Actions and self.Actions.DeleteConfig then self.Actions.DeleteConfig() end
    end, { danger = true })
    self:AddToggle(s, "Autoload on Inject", "autoload", { tooltip = "Loads the saved config with this name on the next inject." })
    self:AddButton(s, "Reset to Defaults", function()
        if self.Actions and self.Actions.ResetConfig then self.Actions.ResetConfig() end
    end)

    s = self:Section(setTab, "Menu", "Left")
    self:AddKeybind(s, "Menu Key", "__menu", { tooltip = "Key that shows / hides the VESPER window." })

    s = self:Section(setTab, "Interface", "Right")
    self:AddDropdown(s, "Theme", "theme_mode", { options = THEME_MODE_OPTIONS, tooltip = "Dark or Light palette." })
    self:AddDropdown(s, "Accent Preset", "accent_preset", { options = ACCENT_PRESET_OPTIONS, tooltip = "Gradient preset for accents. Custom follows the color picker below." })
    self:AddColor(s, "Accent Color", "accent", { tooltip = "Custom accent color (switches the preset to Custom)." })
    self:AddSlider(s, "UI Scale", "ui_scale", { min = 0.6, max = 1.6, step = 0.05, decimals = 2, suffix = "x" })
    self:AddToggle(s, "Watermark", "watermark")
    self:AddToggle(s, "Keybind List", "keybind_list")

    s = self:Section(setTab, "Misc", "Right")
    self.StatusLabel = self:AddLabel(s, "VESPER v" .. State.version .. "  universal  |  executor: " .. executorName(), { wrap = true, height = 32 })
    self:AddButton(s, "Re-apply World Settings", function()
        if ApplyWorld then ApplyWorld() end
        self:Notify("World", "Settings re-applied", 2, Theme.accent)
    end)
    self:AddButton(s, "Unload VESPER", function()
        if self.Actions and self.Actions.Unload then self.Actions.Unload() end
    end, { danger = true })
end

function UI:BuildQuestTab()
    local qtab = self:Tab("Quests", "Auto activate, hand over and complete quests")
    local s = self:Section(qtab, "Automation", "Left")
    self:AddToggle(s, "Auto Activate Quests", "quest_autoactivate", { tooltip = "Asks every available quest at each vendor spawned in the map." })
    self:AddToggle(s, "Auto Hand Over", "quest_autohandover", { tooltip = "Turns in HandOver objectives at the vendor when the required items are in your inventory." })
    self:AddToggle(s, "Auto Complete", "quest_autocomplete", { tooltip = "Claims the reward when every required objective is done." })
    self:AddToggle(s, "Pull From Vault", "quest_pullvault", { tooltip = "Moves the missing HandOver items from your vault to the inventory before handing over." })

    s = self:Section(qtab, "Actions", "Left")
    self:AddButton(s, "Refresh Quests", function()
        if self.Actions and self.Actions.QuestRefresh then self.Actions.QuestRefresh() end
    end)
    self:AddButton(s, "Activate All", function()
        if self.Actions and self.Actions.QuestActivate then self.Actions.QuestActivate() end
    end, { accent = true })
    self:AddButton(s, "Hand Over Ready", function()
        if self.Actions and self.Actions.QuestHandover then self.Actions.QuestHandover() end
    end)
    self:AddButton(s, "Complete Ready", function()
        if self.Actions and self.Actions.QuestComplete then self.Actions.QuestComplete() end
    end)

    s = self:Section(qtab, "Quest Log", "Right")
    self.QuestLog = self:AddLabel(s, "waiting for quest data...", { wrap = true, height = 220, size = 11 })
end

function UI:BuildAll()
    self:BuildCombatTabs()
    self:BuildWorldTabs()
    self:BuildQuestTab()
end


--==============================================================================
-- 17. RUNTIME -- MODULE DISCOVERY + HOOKS
--==============================================================================
local OldNamecall, OldNewIndex, OldBullet, OldClient
local resolverState, autoLootContainer, addHitLog, spawnHitTracer

-- universal: modulos do Project Delta vivem em ReplicatedStorage.Modules (FPS/FLE).
-- Sem eles o getgc(true) nao tem o que achar -- pula o scan inteiro (caro em jogo grande).
local function hasDeltaModules()
    local mf = ReplicatedStorage:FindFirstChild("Modules")
    if not mf then return false end
    return mf:FindFirstChild("FPS") ~= nil or mf:FindFirstChild("FunctionLibraryExtension") ~= nil
end

local function findModules()
    if not hasDeltaModules() then return false end
    pcall(function()
        for _, v in ipairs(getgcFn(true)) do
            if type(v) == "table" then
                if not State.modules.Bullet and type(rawget(v, "CreateBullet")) == "function" then
                    State.modules.Bullet = v
                end
                if not State.modules.FPS and type(rawget(v, "updateClient")) == "function" then
                    State.modules.FPS = v
                end
                if State.modules.Bullet and State.modules.FPS then break end
            end
        end
    end)
    return State.modules.Bullet ~= nil and State.modules.FPS ~= nil
end

-- atalho: flag de config sem keybind (equivale a on() quando nao ha tecla)
local function onC(flag)
    return Cfg[flag] == true
end

--==============================================================================
-- 17.1 RESOLVER (deslocamento de origem / posicao local)
--==============================================================================
-- vetor do eixo escolhido para o resolver (Y = vertical, como o rathack)
local function resolverAxisVec(amount)
    local axis = Cfg.resolver_axis or "Y"
    if axis == "X" then return Vector3.new(amount, 0, 0) end
    if axis == "Z" then return Vector3.new(0, 0, amount) end
    return Vector3.new(0, amount, 0)
end

-- (ativo, amount para a ORIGEM do disparo) -- espelha o rathack: resolver
-- positivo joga a origem para baixo; reverse joga para cima
resolverState = function()
    if on("reverse_resolver") then
        local amount = tonumber(Cfg.reverse_resolver_amount) or 0
        if amount <= 0 then return false, 0 end
        return true, -amount
    elseif on("resolver") then
        local amount = tonumber(Cfg.resolver_amount) or 0
        if amount <= 0 then return false, 0 end
        return true, amount
    end
    return false, 0
end

-- (ativo, amount para o CORPO) -- "On Toggle" mantem o root fixo no ponto
-- salvo + offset; "On Shot" so enquanto o botao de tiro esta pressionado
local function resolverBodyState()
    if Cfg.resolver_body ~= true then return false, 0 end
    local isRev = on("reverse_resolver")
    if isRev or on("resolver") then
        local amount = tonumber(isRev and Cfg.reverse_resolver_amount or Cfg.resolver_amount) or 0
        if amount <= 0 then return false, 0 end
        local mode = isRev and Cfg.reverse_resolver_mode or Cfg.resolver_mode
        if mode == "On Shot" and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
            return false, 0
        end
        return true, isRev and amount or -amount
    end
    return false, 0
end

-- espelha o rathack (L8910-8990/L8181-8210): salva o CFrame do root ao ativar,
-- re-fixa em SavedPos + offset no eixo escolhido a cada tick e restaura o
-- SavedPos quando desliga. On Shot solta no release do mouse1.
local function applyResolver()
    local active, amount = resolverBodyState()
    local root = State.root
    if not root then return end
    if active then
        if not State.resolverSaved then
            State.resolverSaved = true
            State.resolverSavedCF = root.CFrame
            State.resolverOffset = 0
            local hum = State.hum
            if hum then pcall(function() hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false) end) end
        end
        local saved = State.resolverSavedCF
        if saved then
            root.CFrame = saved + resolverAxisVec(amount)
            State.resolverOffset = amount
        end
    elseif State.resolverSaved then
        local saved = State.resolverSavedCF
        State.resolverSaved = nil
        State.resolverSavedCF = nil
        State.resolverOffset = 0
        if saved and root.Parent then pcall(function() root.CFrame = saved end) end
        local hum = State.hum
        if hum then pcall(function() hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true) end) end
    end
end

--==============================================================================
-- 17.2 FEEDBACK (hit logs / tracers)
--==============================================================================
local LastHitTime = {}

addHitLog = function(hitPart)
    if not hitPart or not hitPart.Parent then return end
    local owner = hitPart.Parent.Name
    local now = os.clock()
    if LastHitTime[owner] and now - LastHitTime[owner] < 0.15 then return end
    LastHitTime[owner] = now
    table.insert(State.hitLog, { hit = owner, part = hitPart.Name })
    if #State.hitLog > 40 then table.remove(State.hitLog, 1) end
end

spawnHitTracer = function(hitPart)
    local nc = Workspace:FindFirstChild("NoCollision")
    if not nc or not hitPart or not hitPart.Parent or not Camera then return end
    local origin = new("Part", {
        Name = "VesperTracerA",
        Size = Vector3.new(0.001, 0.001, 0.001),
        Transparency = 1,
        CanCollide = false,
        CanQuery = false,
        Anchored = true,
        Position = Camera.CFrame.Position,
        Parent = nc,
    })
    local dest = new("Part", {
        Name = "VesperTracerB",
        Size = Vector3.new(0.001, 0.001, 0.001),
        Transparency = 1,
        CanCollide = false,
        CanQuery = false,
        Anchored = true,
        Position = hitPart.Position,
        Parent = nc,
    })
    local a0 = new("Attachment", nil, origin)
    local a1 = new("Attachment", nil, dest)
    local beam = new("Beam", {
        Color = toColor3(Cfg.col_tracer),
        FaceCamera = true,
        Texture = "rbxassetid://446111271",
        TextureLength = 12,
        TextureMode = Enum.TextureMode.Wrap,
        TextureSpeed = 1,
        LightEmission = 0,
        LightInfluence = 0,
        Brightness = 150,
        Width0 = 0.75,
        Width1 = 0.75,
        Attachment0 = a0,
        Attachment1 = a1,
    }, nc)
    task.delay(0.15, function()
        if not beam or not beam.Parent then return end
        local tw = TweenService:Create(beam, TweenInfo.new(0.9), { Width0 = 0, Width1 = 0 })
        tw:Play()
        tw.Completed:Wait()
        pcall(function()
            beam:Destroy()
            origin:Destroy()
            dest:Destroy()
        end)
    end)
end

--==============================================================================
-- 17.3 AUTO LOOT
--==============================================================================
local LOOT_TYPE_SETS = {
    Barter = { Barter = true },
    Weapons = { RangedWeapon = true, MeleeWeapon = true },
    Attachments = { Muzzle = true, Sight = true, Magazine = true },
    Ammo = { Ammo = true },
    Food = { Food = true },
    Keys = { Key = true, Keycard = true },
    Clothing = { Clothing = true, Visor = true, HelmetMask = true },
}

-- o GenerateItem pendura o Inventory dentro do ObjectValue do container
-- (Collectable: objectValue:FindFirstChild("Inventory")), entao procura tanto
-- direto no modelo quanto no ObjectValue/descendentes antes de desistir
local function resolveContainerInventory(container)
    if not container then return nil end
    local inv = container:FindFirstChild("Inventory")
    if inv then return inv end
    local ov = container:FindFirstChildOfClass("ObjectValue")
    if ov then
        inv = ov:FindFirstChild("Inventory")
        if inv then return inv end
    end
    for _, d in ipairs(container:GetDescendants()) do
        if d.Name == "Inventory" and (d:IsA("Folder") or d:IsA("Configuration")) then
            return d
        end
    end
    return nil
end

autoLootContainer = function(container)
    if not container or not container.Parent then return end
    local inv = resolveContainerInventory(container)
    if not inv then return end
    local itemsList = ReplicatedStorage:FindFirstChild("ItemsList")
    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
    local quickMove = remotes and remotes:FindFirstChild("QuickMove")
    if not itemsList or not quickMove then return end
    local types = Cfg.autoloot_types or {}
    local minPrice = tonumber(Cfg.autoloot_price) or 0
    task.wait(0.08)
    for _, v in ipairs(inv:GetChildren()) do
        if not container.Parent or not State.alive then break end
        local info = itemsList:FindFirstChild(v.Name)
        local props = info and info:FindFirstChild("ItemProperties")
        if props then
            local itemType = props:GetAttribute("ItemType")
            local slotType = props:GetAttribute("SlotType")
            local valid = false
            if types.Barter and (itemType == "Barter" or slotType == "GPS" or slotType == "Radio" or slotType == "FlareGun") then
                valid = true
            end
            if not valid and itemType then
                for key, set in pairs(LOOT_TYPE_SETS) do
                    if key ~= "Barter" and types[key] and set[itemType] then
                        valid = true
                        break
                    end
                end
            end
            if not valid and types.Price and getItemPrice(v.Name) >= minPrice then
                valid = true
            end
            if valid then
                -- QuickMove(slot, inventory) como o rathack (L8773)
                local slot = v:GetAttribute("Slot")
                if slot then
                    pcall(function() quickMove:FireServer(slot, inv) end)
                    task.wait(0.04)
                end
            end
        end
    end
end

--==============================================================================
-- 17.4 HOOKS
--==============================================================================
local function hookNamecall(self, ...)
    if checkcallerFn() or not State.alive then
        return OldNamecall(self, ...)
    end
    local method = getnamecallFn()

    if method == "GetAttribute" then
        local attr = select(1, ...)
        if attr == "AccuracyDeviation" then
            if onC("nospread") then return 0.1 end
        elseif attr == "ProjectileDrop" then
            if onC("nobulletdrop") then return 0.1 end
        elseif attr == "Drag" then
            if onC("nodrag") then return 0.1 end
        elseif attr == "MovementModifier" or attr == "GearWeight" then
            if onC("noweight") then return 0.1 end
        elseif attr == "NeedsCycle" then
            if onC("nobolt") then return false end
        elseif attr == "Value" and onC("nofracture") and self.Name == "LegFracture" then
            -- precisa ser numero: o jogo compara == 0 e > 0 (boolean quebraria o updateClient)
            return 0
        end
        return OldNamecall(self, ...)
    end

    if method == "InvokeServer" then
        local name = self.Name
        if name == "Loot" then
            local container = select(1, ...)
            if typeof(container) == "Instance" then
                State.containers[container] = true
                if onC("autoloot") then
                    -- defer: nada roda na thread do hook antes do OldNamecall
                    task.defer(function() autoLootContainer(container) end)
                end
            end
        elseif name == "FireProjectile" and onC("instanthit") then
            local args = { ... }
            local part = State.silentPart
            if part and part.Parent and args[2] then
                task.defer(function()
                    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
                    local inflict = remotes and remotes:FindFirstChild("ProjectileInflict")
                    if inflict and State.silentPart and State.silentPart.Parent then
                        pcall(function()
                            inflict:FireServer(State.silentPart, CFrame.new(0, 0.2, -0.2), args[2], 9e9)
                        end)
                    end
                end)
            end
        -- Reload: o 2o arg e um enum (1/2/3, 30=cancelar), nao duracao.
        -- O instant reload vem do AdjustSpeed nas tracks (updateClient) + reload server-side normal.
        end
        return OldNamecall(self, ...)
    end

    if method == "GetPivot" then
        if self.Name == "ViewModel" then
            if on("thirdperson") then
                return CFrame.new(0, 0, 0)
            end
            if onC("vm_offset") then
                return OldNamecall(self, ...) * CFrame.new(-(tonumber(Cfg.vm_x) or 0), -(tonumber(Cfg.vm_y) or 0), tonumber(Cfg.vm_z) or 0)
            end
        end
        return OldNamecall(self, ...)
    end

    if method == "SetAttribute" then
        if onC("sprintwhileshoot") then
            local a1, a2 = ...
            if self.Name == "Sprinting" and a1 == "Value" and a2 == false then
                -- so bloqueia o false vindo do disparo (Modules.FPS); o fim de sprint
                -- pelo CharacterController continua funcionando
                local tb = debug.traceback()
                if tb and string.find(tb, "Modules.FPS") then
                    return
                end
            end
        end
        return OldNamecall(self, ...)
    end

    if method == "FireServer" then
        local name = self.Name
        if name == "Drowning" and onC("antidrown") then
            return coroutine.yield()
        end
        if name == "ProjectileInflict" then
            -- anti-ban: report do CharacterController nunca sai do cliente
            local tb = debug.traceback()
            if tb and string.find(tb, "CharacterController") then
                return coroutine.yield()
            end
            local argc = select("#", ...)
            local args = { ... }
            local hitPart = args[1]
            if typeof(hitPart) == "Instance" then
                -- silent redirect (metodo 2): o hit que o Bullet.onStep reporta vai para
                -- a parte eleita pelo silent aim. State.silentPart ja passou por FOV e
                -- vischeck no updateTargets (outra thread), entao aqui nao roda raycast.
                if onC("silent_redirect") and on("silent") then
                    local sp = State.silentPart
                    if typeof(sp) == "Instance" and sp.Parent and sp ~= hitPart then
                        args[1] = sp
                        hitPart = sp
                    end
                end
                -- hit override: indexacao direta (hitPart.Parent.FaceHitBox), NUNCA
                -- :FindFirstChild aqui. No Orion um namecall aninhado dentro do
                -- __namecall suja o metodo pendente e o OldNamecall do fim do bloco
                -- vira self:FindFirstChild(hitPart, CFrame) -> "Unable to cast
                -- CoordinateFrame to bool". Isso aborta o onStep do Bullet e derruba
                -- o dano de todo tiro (o silent aim "para de funcionar").
                if onC("hitoverride") and hitPart.Parent then
                    local face = hitPart.Parent.FaceHitBox
                    if typeof(face) == "Instance" then
                        args[1] = face
                        hitPart = face
                    end
                end
                if onC("hitlogs") then
                    task.defer(function() addHitLog(hitPart) end)
                end
                if onC("hittracers") and typeof(args[4]) == "number" then
                    task.defer(function() spawnHitTracer(hitPart) end)
                end
                -- chama o FireServer direto pela funcao (call normal, nao namecall):
                -- imune ao metodo pendente que o Orion deixa sujo quando ha namecall
                -- aninhado dentro do __namecall
                local fire = self.FireServer
                if type(fire) == "function" then
                    return fire(self, table.unpack(args, 1, argc))
                end
                return OldNamecall(self, table.unpack(args, 1, argc))
            end
        end
        return OldNamecall(self, ...)
    end

    return OldNamecall(self, ...)
end

local function hookNewIndex(self, prop, val)
    if not checkcallerFn() and State.alive and prop == "CFrame" and self == Camera and typeof(val) == "CFrame" then
        if on("thirdperson") then
            return OldNewIndex(self, prop, val + Camera.CFrame.LookVector * -(tonumber(Cfg.thirdperson_dist) or 8))
        end
    end
    return OldNewIndex(self, prop, val)
end

local function hookCreateBullet(self, ...)
    local argc = select("#", ...)
    local args = { ... }
    local Origin = Camera.CFrame.Position

    local resActive, resAmount = resolverState()
    if resActive and Cfg.resolver_origin == true then
        Origin = Origin - resolverAxisVec(resAmount)
    end

    if on("silent") then
        local part = State.silentPart
        if part and part.Parent and math.random(100) <= (tonumber(Cfg.silent_hitchance) or 100) then
            local ok = true
            if Cfg.silent_vischeck == true then ok = isVisible(part) end
            if ok then
                local ammo = getAmmoTypeInstance(args[6])
                local speed = ammo and ammo:GetAttribute("MuzzleVelocity") or 1000
                local drop = ammo and ammo:GetAttribute("ProjectileDrop") or 0
                local dest = part.Position
                if on("target_server_pos") then
                    local tgt = State.silentTarget
                    if tgt and tgt:IsA("Player") then
                        local rp = ReplicatedStorage:FindFirstChild("Players")
                        local rep = rp and rp:FindFirstChild(tgt.Name)
                        local st = rep and rep:FindFirstChild("Status")
                        local uac = st and st:FindFirstChild("UAC")
                        local lvp = uac and uac:GetAttribute("LastVerifiedPos")
                        if typeof(lvp) == "Vector3" then dest = lvp end
                    end
                end
                if Cfg.silent_prediction == true then
                    dest = VelocityPrediction(Origin, dest, speed, part.Velocity)
                    dest = dest + Vector3.new(0, DropPrediction(Origin, dest, speed, drop), 0)
                end
                local aimPart = args[4]
                if typeof(aimPart) == "Instance" and aimPart:IsA("BasePart")
                    and string.find(string.lower(tostring(aimPart)), "aimpart") then
                    aimPart.CFrame = CFrame.new(Origin, dest)
                end
            end
        end
    end

    local mult = math.floor(tonumber(Cfg.multibullet) or 1)
    if mult > 1 then
        for _ = 2, mult do
            OldBullet(self, table.unpack(args, 1, argc))
        end
    end

    return OldBullet(self, table.unpack(args, 1, argc))
end

local DEFAULT_SPRINGS = {
    cameraRecoil = { 100, 6 },
    recoilRot = { 35, 3 },
    recoilPos = { 75, 5 },
}

local function hookUpdateClient(...)
    local args = { ... }
    local st = args[1]
    if type(st) == "table" and State.alive then
        State.fpsState = st
        -- triggerbot: o FPS:updateClient (L2668-2676) so chama useTypes quando
        -- self.MouseHeld esta true; segurar aqui reproduz o clique real sem
        -- depender de mouse1press (ausente no executor)
        local holdUntil = State.autoShotHoldUntil or 0
        if os.clock() < holdUntil then
            if st.MouseHeld ~= true then st.MouseHeld = true end
            State.autoShotHeld = true
        elseif State.autoShotHeld then
            State.autoShotHeld = false
            -- nao solta se o jogador esta segurando o mouse de verdade
            if st.MouseHeld == true and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
                st.MouseHeld = false
            end
        end
        local tracks = st.clientAnimationTracks
        if type(tracks) == "table" then
            if onC("instantequip") and tracks.Equip then
                pcall(function() tracks.Equip:AdjustSpeed(9e9) end)
            end
            if onC("instantreload") then
                if tracks.Reload then pcall(function() tracks.Reload:AdjustSpeed(9e9) end) end
                if tracks.ReloadChamber then pcall(function() tracks.ReloadChamber:AdjustSpeed(9e9) end) end
                if tracks.ReloadNoMag then pcall(function() tracks.ReloadNoMag:AdjustSpeed(9e9) end) end
            end
        end
        local mm = State.orig.movementMod
        if not mm then mm = {}; State.orig.movementMod = mm end
        if onC("noweight") then
            if mm[st] == nil then mm[st] = st.movementModifier end
            st.movementModifier = 0.1
        elseif mm[st] ~= nil then
            st.movementModifier = mm[st]
            mm[st] = nil
        end
        if onC("removeaimrestrictions") then st.allowAiming = true end
        if onC("forcefiremode") then st.FireModes = { "Auto", "Semi" } end
        if onC("firerate") then st.FireRate = tonumber(Cfg.firerate_delay) or 0.05 end
        if onC("antiobstruction") then
            st.TouchWallPosY = 0
            st.TouchWallPosZ = 0
            st.TouchWallRotX = 0
            st.TouchWallRotY = 0
        end
        if onC("nobolt") and type(st.FireModes) == "table" and st.FireModes[st.FireModeIndex or 1] == "Bolt Action" then
            st.useDebounce = false
        end
        local springs = st.springs
        if type(springs) == "table" then
            if onC("nosway") then
                if springs.sway then springs.sway.Position = Vector3.zero end
                if springs.gunSway then springs.gunSway.Position = Vector3.zero end
            end
            if springs.leanAlpha then
                springs.leanAlpha.Speed = onC("instantlean") and 50 or 4
            end
            if onC("nobob") then
                if springs.walkCycle then springs.walkCycle.Position = Vector3.zero end
                if springs.sprintCycle then springs.sprintCycle.Position = Vector3.zero end
                if springs.strafeTilt then springs.strafeTilt.Position = Vector3.zero end
                if springs.jumpTilt then springs.jumpTilt.Position = Vector3.zero end
                if springs.jumpCameraTilt then springs.jumpCameraTilt.Position = Vector3.zero end
            end
            if onC("norecoil") then
                for _, k in ipairs({ "cameraRecoil", "recoilRot", "recoilPos" }) do
                    local sp = springs[k]
                    if sp then
                        sp.Force = 0
                        sp.Speed = 0
                    end
                end
            elseif onC("recoil_override") then
                local mult = tonumber(Cfg.recoil_amount) or 1
                for k, def in pairs(DEFAULT_SPRINGS) do
                    local sp = springs[k]
                    if sp then
                        sp.Force = def[1] * mult
                        sp.Speed = def[2]
                    end
                end
            else
                for k, def in pairs(DEFAULT_SPRINGS) do
                    local sp = springs[k]
                    if sp then
                        sp.Force = def[1]
                        sp.Speed = def[2]
                    end
                end
            end
        end
        local settings = type(st.settings) == "table" and st.settings or nil
        if settings and settings.GrenadeThrowDelay ~= nil then
            if onC("instanade") then
                if State.orig.grenadeDelay[settings] == nil then
                    State.orig.grenadeDelay[settings] = settings.GrenadeThrowDelay
                end
                settings.GrenadeThrowDelay = 0
            elseif State.orig.grenadeDelay[settings] ~= nil then
                settings.GrenadeThrowDelay = State.orig.grenadeDelay[settings]
            end
        end
    end
    return OldClient(table.unpack(args))
end

local function installHooks()
    if State.hooksInstalled then return true end
    if not hasDeltaModules() then
        -- universal: jogo sem a pasta Modules do PD -- nao ha modulo para hookar, nao insiste
        if not State.hookWarned then
            State.hookWarned = true
            warn("[VESPER] modulos Bullet/FPS nao encontrados (sem pasta Modules) -- recursos exclusivos do Project Delta ficam inertes")
        end
        State.hookTries = 12
        return false
    end
    if not findModules() then
        if not State.hookWarned then
            State.hookWarned = true
            warn("[VESPER] modulos Bullet/FPS nao encontrados (getgc) -- recursos exclusivos do Project Delta ficam inertes")
        end
        return false
    end
    local bulletMod, fpsMod = State.modules.Bullet, State.modules.FPS
    OldBullet = bulletMod.CreateBullet
    OldClient = fpsMod.updateClient
    bulletMod.CreateBullet = hookCreateBullet
    fpsMod.updateClient = hookUpdateClient

    local okMt, mt = pcall(getrawmetatableFn, game)
    if not okMt or type(mt) ~= "table" then
        warn("[VESPER] getrawmetatable falhou")
        bulletMod.CreateBullet = OldBullet
        fpsMod.updateClient = OldClient
        return false
    end
    OldNamecall = rawget(mt, "__namecall")
    OldNewIndex = rawget(mt, "__newindex")
    if type(OldNamecall) ~= "function" or type(OldNewIndex) ~= "function" then
        warn("[VESPER] metatable do game sem __namecall/__newindex")
        bulletMod.CreateBullet = OldBullet
        fpsMod.updateClient = OldClient
        return false
    end
    State.mt = mt
    pcall(setreadonlyFn, mt, false)
    mt.__namecall = hookNamecall
    mt.__newindex = hookNewIndex
    State.hooksInstalled = true
    log("hooks instalados")
    return true
end

local function restoreHooks()
    if State.mt then
        if type(OldNamecall) == "function" then State.mt.__namecall = OldNamecall end
        if type(OldNewIndex) == "function" then State.mt.__newindex = OldNewIndex end
        pcall(setreadonlyFn, State.mt, true)
        State.mt = nil
    end
    if State.modules.Bullet and OldBullet then
        State.modules.Bullet.CreateBullet = OldBullet
    end
    if State.modules.FPS and OldClient then
        State.modules.FPS.updateClient = OldClient
    end
    State.hooksInstalled = false
end

--==============================================================================
-- 17.5 MODULE PATCHES (FunctionLibraryExtension)
--==============================================================================
local FLE = nil
local FLEOrig = {}
local function noUnderwater() return false end

local function patchFLE()
    if FLE == nil then
        local ok, mod = pcall(function()
            local modules = ReplicatedStorage:FindFirstChild("Modules")
            local fle = modules and modules:FindFirstChild("FunctionLibraryExtension")
            if not fle then return nil end
            return require(fle)
        end)
        if ok and type(mod) == "table" then
            FLE = mod
            FLEOrig.GetEstimatedCameraPosition = rawget(mod, "GetEstimatedCameraPosition")
            FLEOrig.IsCharacterUnderWater = rawget(mod, "IsCharacterUnderWater")
            if type(FLEOrig.GetEstimatedCameraPosition) == "function" then
                mod.GetEstimatedCameraPosition = function()
                    if Camera then return Camera.CFrame.Position end
                    return Vector3.zero
                end
            end
        else
            FLE = false
        end
    end
    if type(FLE) ~= "table" then return end
    if type(FLEOrig.IsCharacterUnderWater) == "function" then
        if onC("fireunderwater") then
            if rawget(FLE, "IsCharacterUnderWater") ~= noUnderwater then
                FLE.IsCharacterUnderWater = noUnderwater
            end
        elseif rawget(FLE, "IsCharacterUnderWater") == noUnderwater then
            FLE.IsCharacterUnderWater = FLEOrig.IsCharacterUnderWater
        end
    end
end

local function restoreFLE()
    if type(FLE) ~= "table" then return end
    if type(FLEOrig.GetEstimatedCameraPosition) == "function" then
        FLE.GetEstimatedCameraPosition = FLEOrig.GetEstimatedCameraPosition
    end
    if type(FLEOrig.IsCharacterUnderWater) == "function" then
        FLE.IsCharacterUnderWater = FLEOrig.IsCharacterUnderWater
    end
end

--==============================================================================
-- 18. RUNTIME -- TARGETING (AIMBOT / SILENT)
--==============================================================================
local Runtime = {}

State.aimTarget = nil
State.silentData = nil
State.aiCache = {}
State.vehCache = {}

local function fovScale()
    if Camera and Camera.FieldOfView and Camera.FieldOfView > 0 and State.fovApplied and State.fovApplied > 0 then
        return clamp(State.fovApplied / Camera.FieldOfView, 0.25, 4)
    end
    return 1
end

local function effFov(base, dynamic)
    if dynamic then return (tonumber(base) or 100) * fovScale() end
    return tonumber(base) or 100
end

local function refreshWorldCache()
    local ai, veh = {}, {}
    local zones = Workspace:FindFirstChild("AiZones")
    if zones then
        for _, m in ipairs(zones:GetDescendants()) do
            if m.ClassName ~= "Folder" and AiNameSet[m.Name] then
                table.insert(ai, m)
            end
        end
        local btr = zones:FindFirstChild("BTR")
        if btr then
            for _, b in ipairs(btr:GetChildren()) do
                local seat = b:FindFirstChild("DriverSeat")
                if seat then
                    table.insert(veh, { inst = b, part = seat, name = "BTR" })
                end
            end
        end
        local heli = zones:FindFirstChild("HeliAirfield")
        if heli then
            for _, h in ipairs(heli:GetChildren()) do
                local chassis = h:FindFirstChild("Chassis")
                if chassis then
                    table.insert(veh, { inst = h, part = chassis, name = "MI24V" })
                end
            end
        end
    end
    local vfolder = Workspace:FindFirstChild("Vehicles")
    if vfolder then
        for _, v in ipairs(vfolder:GetChildren()) do
            local chassis = v:FindFirstChild("Chassis")
            local seat = chassis and chassis:FindFirstChild("VehicleSeat")
            if seat then
                table.insert(veh, { inst = v, part = seat, name = "UAZ" })
            end
        end
    end
    State.aiCache = ai
    State.vehCache = veh

    -- portas de chave: Models com atributo KeyDoor (pd_InteractionFunctions L1975;
    -- o valor do atributo e o nome do item-chave que abre a porta)
    if Cfg.esp_keys_doors == true then
        local doors = {}
        for _, d in ipairs(Workspace:GetDescendants()) do
            if d:IsA("Model") and d:GetAttribute("KeyDoor") then
                table.insert(doors, d)
            end
        end
        State.keyDoors = doors
    elseif State.keyDoors and #State.keyDoors > 0 then
        State.keyDoors = {}
    end
end

-- universal: so varre AiZones/Vehicles/KeyDoors quando algum recurso ligado
local function worldCacheNeeded()
    if Cfg.esp_keys_doors == true then return true end
    if Cfg.esp_ai == true or Cfg.esp_vehicles == true then return true end
    if Cfg.aimbot == true and (Cfg.aimbot_ai == true or Cfg.aimbot_vehicles == true) then return true end
    if (Cfg.silent == true or (Cfg.autoshot == true and Cfg.autoshot_mode == "FOV"))
        and (Cfg.silent_ai == true or Cfg.silent_vehicles == true) then
        return true
    end
    return false
end

-- candidatos vivos dentro do alcance maximo (metros)
local function collectCandidates(maxDist)
    local camPos = Camera.CFrame.Position
    local out = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local char = plr.Character
            local hum = char and char:FindFirstChild("Humanoid")
            local root = char and char:FindFirstChild("HumanoidRootPart")
            if hum and root and hum.Health > 0 then
                local d = (camPos - root.Position).Magnitude * 0.28
                if d <= maxDist then
                    table.insert(out, { kind = "player", inst = plr, char = char, root = root, dist = d, name = plr.Name })
                end
            end
        end
    end
    for _, m in ipairs(State.aiCache) do
        if m.Parent then
            local hum = m:FindFirstChild("Humanoid")
            local root = m:FindFirstChild("HumanoidRootPart")
            if hum and root and hum.Health > 0 then
                local d = (camPos - root.Position).Magnitude * 0.28
                if d <= maxDist then
                    table.insert(out, { kind = "ai", inst = m, char = m, root = root, dist = d, name = m.Name })
                end
            end
        end
    end
    for _, v in ipairs(State.vehCache) do
        local part = v.part
        if part and part.Parent then
            local d = (camPos - part.Position).Magnitude * 0.28
            if d <= maxDist then
                table.insert(out, { kind = "vehicle", inst = v.inst, char = v.inst, root = part, part = part, dist = d, name = v.name })
            end
        end
    end
    return out
end

local function selectTarget(prefix, cands, center, camPos, prevInst)
    if prefix == "aimbot" then
        if Cfg.aimbot ~= true or not kbActive("aimbot") then return nil end
    else
        local autoshotFov = Cfg.autoshot == true and Cfg.autoshot_mode == "FOV" and kbActive("autoshot")
        if Cfg.silent ~= true and not autoshotFov then return nil end
    end
    local fovPx = effFov(Cfg[prefix .. "_fov"], Cfg[prefix .. "_dynamic_fov"] == true)
    local maxD = tonumber(Cfg[prefix .. "_maxdist"]) or 500
    local smart = Cfg[prefix .. "_smart"] == true
    local sticky = Cfg[prefix .. "_sticky"] == true
    local usePlayers = Cfg[prefix .. "_players"] == true
    local useAi = Cfg[prefix .. "_ai"] == true
    local useVeh = Cfg[prefix .. "_vehicles"] == true
    local vischeck = Cfg[prefix .. "_vischeck"] == true
    local wallbang = Cfg[prefix .. "_wallbang"] == true
    local partMode = Cfg[prefix .. "_part"] or "Head"
    local hsr = Cfg[prefix .. "_hsr"] == true
    local best, bestScore = nil, 9e9
    for _, c in ipairs(cands) do
        local allowed = (c.kind == "player" and usePlayers)
            or (c.kind == "ai" and useAi)
            or (c.kind == "vehicle" and useVeh)
        if allowed and c.dist <= maxD then
            local part = c.part or pickPart(c.char, partMode, hsr)
            if part and part.Parent then
                local sp = Camera:WorldToViewportPoint(part.Position)
                if sp.Z > 0 then
                    local dc = (Vector2.new(sp.X, sp.Y) - center).Magnitude
                    if dc <= fovPx then
                        local vis = true
                        if vischeck and not wallbang then
                            vis = isVisible(part, camPos)
                        end
                        if vis then
                            local score = smart and dc or c.dist
                            if sticky and prevInst == c.inst then score -= 1e6 end
                            if score < bestScore then
                                bestScore = score
                                best = {
                                    inst = c.inst, char = c.char, part = part,
                                    kind = c.kind, dist = c.dist, name = c.name,
                                }
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end

Runtime.updateTargets = function()
    if not State.alive then return end
    local autoshotFov = Cfg.autoshot == true and Cfg.autoshot_mode == "FOV" and kbActive("autoshot")
    local needAim = Cfg.aimbot == true and kbActive("aimbot")
    local needSilent = Cfg.silent == true or autoshotFov
    -- universal: nada ligado -> nem toca em Camera/isAlive/collectCandidates
    if not needAim and not needSilent then
        State.aimTarget = nil
        State.silentTarget = nil
        State.silentPart = nil
        State.silentData = nil
        return
    end
    if not isAlive() or not Camera then
        State.aimTarget = nil
        State.silentTarget = nil
        State.silentPart = nil
        State.silentData = nil
        return
    end
    local center = screenCenter()
    local camPos = Camera.CFrame.Position
    -- universal: uma coleta so para os dois alvos (selectTarget filtra pelo maxdist de cada um)
    local maxD = math.max(tonumber(Cfg.aimbot_maxdist) or 500, tonumber(Cfg.silent_maxdist) or 500)
    local cands = collectCandidates(maxD)

    if needAim then
        local prevInst = State.aimTarget and State.aimTarget.inst or nil
        State.aimTarget = selectTarget("aimbot", cands, center, camPos, prevInst)
    else
        State.aimTarget = nil
    end

    if needSilent then
        local prevInst = State.silentTarget
        local best = selectTarget("silent", cands, center, camPos, prevInst)
        State.silentData = best
        State.silentTarget = best and best.inst or nil
        State.silentPart = best and best.part or nil
    else
        State.silentData = nil
        State.silentTarget = nil
        State.silentPart = nil
    end
end

--==============================================================================
-- 18.1 AIMBOT CAMERA (RenderStepped)
--==============================================================================
local function getServerPosFor(inst)
    if typeof(inst) ~= "Instance" or not inst:IsA("Player") then return nil end
    local rp = ReplicatedStorage:FindFirstChild("Players")
    local rep = rp and rp:FindFirstChild(inst.Name)
    local st = rep and rep:FindFirstChild("Status")
    local uac = st and st:FindFirstChild("UAC")
    local lvp = uac and uac:GetAttribute("LastVerifiedPos")
    if typeof(lvp) == "Vector3" then return lvp end
    return nil
end

Runtime.onRenderAimbot = function(dt)
    if not State.alive then return end
    if Workspace.CurrentCamera ~= Camera and Workspace.CurrentCamera then
        Camera = Workspace.CurrentCamera
    end
    -- universal: confere config antes de isAlive/target (custo zero com aimbot desligado)
    if Cfg.aimbot ~= true or not kbActive("aimbot") then return end
    if not isAlive() then return end
    local t = State.aimTarget
    if not t then return end
    local part = t.part
    if not part or not part.Parent then return end
    local camPos = Camera.CFrame.Position
    local dest = part.Position
    if on("target_server_pos") then
        local sp = getServerPosFor(t.inst)
        if sp then dest = sp end
    end
    if Cfg.aimbot_prediction == true then
        dest = VelocityPrediction(camPos, dest, getMuzzleSpeed(), part.Velocity)
    end
    local speed = tonumber(Cfg.aimbot_speed) or 10
    local alpha = clamp(dt * speed, 0, 1)
    Camera.CFrame = Camera.CFrame:Lerp(CFrame.new(camPos, dest), alpha)
end

Runtime.refreshWorldCache = refreshWorldCache

--==============================================================================
-- 19. RUNTIME -- ESP / FOV CIRCLES / HUD / SKIN
--==============================================================================
local Stats = game:GetService("Stats")

State.containers = State.containers or {}
State.mineHL = {}
State.skinCache = {}
State.espCount = 0
State.keyDoors = State.keyDoors or {}

local function findLootPosition(inst)
    if not inst then return nil end
    if inst:IsA("BasePart") then return inst end
    local part = inst.PrimaryPart or inst:FindFirstChild("HumanoidRootPart") or inst:FindFirstChild("Head")
    if part and part:IsA("BasePart") then return part end
    return inst:FindFirstChildWhichIsA("BasePart", true)
end

formatMoney = function(n)
    n = math.floor(tonumber(n) or 0)
    if n <= 0 then return "0" end
    local s = tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (s:gsub("^,", ""))
end

-- le um item de Workspace.DroppedItems: ObjectValue (ItemProperties) + atributos
-- Amount / DroppedBy (mesma leitura do UiTypes.Collectable, pd_InteractionFunctions L983-1010)
local function readDroppedItem(c)
    local ok, res = pcall(function()
        local ov = c:FindFirstChildOfClass("ObjectValue")
        if not ov then ov = c:FindFirstChildWhichIsA("ObjectValue", true) end
        local props
        if ov then
            props = ov:FindFirstChild("ItemProperties")
            if not props then
                local v = ov.Value
                if v then props = v:FindFirstChild("ItemProperties") end
            end
        end
        if not props then props = c:FindFirstChild("ItemProperties") end
        if not props then return nil end
        local callSign = props:GetAttribute("CallSign") or c.Name
        local itemType = props:GetAttribute("ItemType")
        local slotType = props:GetAttribute("SlotType")
        local stack = props:GetAttribute("StackSize")
        local amount = ov and ov:GetAttribute("Amount") or nil
        local amountN = tonumber(amount)
        if stack and amountN and amountN > 1 then
            callSign = callSign .. " x" .. tostring(math.floor(amountN))
        end
        local itemName = (ov and ov.Name) or (props.Parent and props.Parent.Name) or c.Name
        local price = getItemPrice(itemName)
        if price == 0 then
            local p = props:GetAttribute("Price")
            if type(p) == "number" then price = p end
        end
        price = tonumber(price) or 0
        if stack and amountN and amountN > 1 then price = price * math.floor(amountN) end
        local droppedBy = c:GetAttribute("DroppedBy") or (ov and ov:GetAttribute("DroppedBy")) or nil
        local low = string.lower(tostring(callSign)) .. " " .. string.lower(c.Name)
        return {
            callSign = tostring(callSign),
            itemType = itemType,
            slotType = slotType,
            price = price,
            droppedBy = droppedBy,
            isKey = itemType == "Key" or itemType == "Keycard"
                or string.find(low, "key", 1, true) ~= nil,
        }
    end)
    if ok then return res end
    return nil
end

local function espSlot(i)
    local s = State.esp[i]
    if s and s.holder and s.holder.Parent then return s end
    local holder = new("Frame", {
        Name = "Esp" .. i,
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Visible = false,
    }, UI.EspLayer)
    local box = new("Frame", {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Visible = false,
    }, holder)
    local boxStroke = stroke(box, Theme.text, 1.5, 0.05)
    local nameL = label(holder, {
        Text = "",
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextStrokeColor3 = Color3.new(0, 0, 0),
        TextStrokeTransparency = 0.35,
        TextXAlignment = Enum.TextXAlignment.Center,
        AnchorPoint = Vector2.new(0.5, 1),
        Size = UDim2.new(0, 280, 0, 16),
        Visible = false,
    })
    local distL = label(holder, {
        Text = "",
        TextSize = 11,
        TextStrokeColor3 = Color3.new(0, 0, 0),
        TextStrokeTransparency = 0.45,
        TextXAlignment = Enum.TextXAlignment.Center,
        AnchorPoint = Vector2.new(0.5, 0),
        Size = UDim2.new(0, 140, 0, 14),
        Visible = false,
    })
    local healthL = label(holder, {
        Text = "",
        TextSize = 11,
        Font = Enum.Font.GothamBold,
        TextStrokeColor3 = Color3.new(0, 0, 0),
        TextStrokeTransparency = 0.45,
        TextXAlignment = Enum.TextXAlignment.Center,
        AnchorPoint = Vector2.new(0.5, 0),
        Size = UDim2.new(0, 140, 0, 14),
        Visible = false,
    })
    local kdaL = label(holder, {
        Text = "",
        TextSize = 11,
        TextStrokeColor3 = Color3.new(0, 0, 0),
        TextStrokeTransparency = 0.45,
        TextXAlignment = Enum.TextXAlignment.Center,
        AnchorPoint = Vector2.new(0.5, 0),
        Size = UDim2.new(0, 140, 0, 14),
        Visible = false,
    })
    local hbBg = new("Frame", {
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 0.45,
        BorderSizePixel = 0,
        Visible = false,
    }, holder)
    local hbFill = new("Frame", {
        BackgroundColor3 = Theme.success,
        BorderSizePixel = 0,
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 0, 1, 0),
        Size = UDim2.new(1, 0, 1, 0),
        Visible = false,
    }, hbBg)
    s = {
        holder = holder, box = box, boxStroke = boxStroke,
        nameL = nameL, distL = distL, healthL = healthL, kdaL = kdaL, hbBg = hbBg, hbFill = hbFill,
    }
    State.esp[i] = s
    return s
end

local function hideSlot(s)
    if s.holder.Visible then s.holder.Visible = false end
    if s.box.Visible then s.box.Visible = false end
    if s.nameL.Visible then s.nameL.Visible = false end
    if s.distL.Visible then s.distL.Visible = false end
    if s.healthL.Visible then s.healthL.Visible = false end
    if s.kdaL and s.kdaL.Visible then s.kdaL.Visible = false end
    if s.hbBg.Visible then s.hbBg.Visible = false end
    if s.hbFill.Visible then s.hbFill.Visible = false end
end

-- K/D do jogador (WipeStatistics no replicado)
local function getKda(playerName)
    local rp = ReplicatedStorage:FindFirstChild("Players")
    local rep = rp and rp:FindFirstChild(playerName)
    local st = rep and rep:FindFirstChild("Status")
    local journey = st and st:FindFirstChild("Journey")
    local ws = journey and journey:FindFirstChild("WipeStatistics")
    if not ws then return nil end
    local k = tonumber(ws:GetAttribute("Kills"))
    local d = tonumber(ws:GetAttribute("Deaths"))
    if not k or not d then return nil end
    if d == 0 then d = 1 end
    return round(k / d, 1)
end

local function updateHighlights(wanted)
    local hl = State.highlights
    for inst in pairs(hl) do
        if not wanted[inst] then
            pcall(function() hl[inst]:Destroy() end)
            hl[inst] = nil
        end
    end
    local col = toColor3(Cfg.col_highlight)
    for inst, adornee in pairs(wanted) do
        local h = hl[inst]
        if not h or not h.Parent then
            h = new("Highlight", {
                Adornee = adornee,
                FillColor = col,
                FillTransparency = 0.6,
                OutlineColor = col,
                OutlineTransparency = 0.1,
                DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
                Parent = Workspace,
            })
            hl[inst] = h
        else
            if h.FillColor ~= col then h.FillColor = col end
            if h.OutlineColor ~= col then h.OutlineColor = col end
        end
    end
end

Runtime.updateSkin = function()
    if not Camera then return end
    local vm = Camera:FindFirstChild("ViewModel")
    local item = vm and vm:FindFirstChild("Item")
    if Cfg.skinchanger == true then
        -- poda entradas de viewmodels antigos (arma trocada = item destruido)
        for inst, c in pairs(State.skinCache) do
            if inst:IsA("SurfaceAppearance") then
                if not c.parent or not c.parent.Parent then State.skinCache[inst] = nil end
            elseif not inst.Parent then
                State.skinCache[inst] = nil
            end
        end
        if not item then return end
        local color = toColor3(Cfg.skin_color)
        local mat = Enum.Material.SmoothPlastic
        pcall(function()
            local m = Enum.Material[Cfg.skin_material or "SmoothPlastic"]
            if m then mat = m end
        end)
        for _, v in ipairs(item:GetDescendants()) do
            if v:IsA("SurfaceAppearance") then
                local c = State.skinCache[v]
                if not c then
                    State.skinCache[v] = { parent = v.Parent }
                    v.Parent = nil
                end
            elseif v:IsA("BasePart") then
                if v.Transparency < 1 then
                    local c = State.skinCache[v]
                    if not c then
                        State.skinCache[v] = { color = v.Color, material = v.Material }
                    end
                    if v.Color ~= color then v.Color = color end
                    if v.Material ~= mat then v.Material = mat end
                end
            end
        end
    elseif next(State.skinCache) ~= nil then
        for inst, c in pairs(State.skinCache) do
            pcall(function()
                if inst:IsA("SurfaceAppearance") then
                    if c.parent and c.parent.Parent then inst.Parent = c.parent end
                elseif c.color then
                    inst.Color = c.color
                    inst.Material = c.material
                end
            end)
        end
        table.clear(State.skinCache)
    end
end

-- universal: algum recurso de ESP/FOV circle ligado? (early-out do loop)
local function espWanted()
    return Cfg.esp_players == true or Cfg.esp_ai == true or Cfg.esp_vehicles == true
        or Cfg.esp_corpses == true or Cfg.esp_containers == true or Cfg.esp_exits == true
        or Cfg.esp_loot == true or Cfg.esp_keys == true or Cfg.esp_keys_doors == true
        or (Cfg.aimbot == true and Cfg.aimbot_fov_circle == true)
        or (Cfg.silent == true and Cfg.silent_fov_circle == true)
end

Runtime.updateEsp = function()
    if not State.alive or not UI.EspLayer or not Camera then return end
    local fovOn = (Cfg.aimbot == true and Cfg.aimbot_fov_circle == true)
        or (Cfg.silent == true and Cfg.silent_fov_circle == true)
    -- universal: sem ESP, sem FOV circle (nem desenhado no tick anterior) e sem slots -> nada a fazer
    if not espWanted() and not State.fovWasOn and State.espCount == 0 and next(State.highlights) == nil then
        return
    end
    State.fovWasOn = fovOn
    local items = State.espItems
    if not items then items = {}; State.espItems = items end
    table.clear(items)
    local wantedHL = State.espWanted
    if not wantedHL then wantedHL = {}; State.espWanted = wantedHL end
    table.clear(wantedHL)
    local camPos = Camera.CFrame.Position

    if Cfg.esp_players == true then
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer then
                local char = plr.Character
                local hum = char and char:FindFirstChild("Humanoid")
                local root = char and char:FindFirstChild("HumanoidRootPart")
                if hum and root and hum.Health > 0 then
                    local d = (camPos - root.Position).Magnitude * 0.28
                    if d <= (tonumber(Cfg.esp_p_maxdist) or 800) then
                        table.insert(items, {
                            rootPos = root.Position,
                            head = char:FindFirstChild("Head"),
                            hip = hum.HipHeight or 2,
                            name = plr.Name, dist = d,
                            hp = hum.Health, maxHp = hum.MaxHealth > 0 and hum.MaxHealth or 100,
                            box = Cfg.esp_p_box == true,
                            showName = Cfg.esp_p_name == true,
                            showDist = Cfg.esp_p_dist == true,
                            showHealth = Cfg.esp_p_health == true,
                            showBar = Cfg.esp_p_healthbar == true,
                            showKda = Cfg.esp_p_kda == true,
                            kda = getKda(plr.Name),
                            colBox = Cfg.col_p_box, colName = Cfg.col_p_name,
                            colDist = Cfg.col_p_dist, colHealth = Cfg.col_p_health,
                        })
                        if Cfg.esp_p_highlight == true and char then
                            wantedHL[plr] = char
                        end
                        if Cfg.esp_p_uac == true then
                            local sp = getServerPosFor(plr)
                            if sp then
                                table.insert(items, {
                                    rootPos = sp, dot = true, name = "SERVER",
                                    dist = d, colBox = Cfg.col_p_name, colName = Cfg.col_p_name,
                                })
                            end
                        end
                    end
                end
            end
        end
    end

    if Cfg.esp_ai == true then
        for _, m in ipairs(State.aiCache) do
            local hum = m.Parent and m:FindFirstChild("Humanoid")
            local root = m.Parent and m:FindFirstChild("HumanoidRootPart")
            if hum and root and hum.Health > 0 then
                local d = (camPos - root.Position).Magnitude * 0.28
                if d <= (tonumber(Cfg.esp_ai_maxdist) or 500) then
                    table.insert(items, {
                        rootPos = root.Position,
                        head = m:FindFirstChild("Head"),
                        hip = hum.HipHeight or 2,
                        name = m.Name, dist = d,
                        hp = hum.Health, maxHp = hum.MaxHealth > 0 and hum.MaxHealth or 100,
                        box = Cfg.esp_ai_box == true,
                        showName = Cfg.esp_ai_name == true,
                        showDist = Cfg.esp_ai_dist == true,
                        showHealth = Cfg.esp_ai_health == true,
                        showBar = Cfg.esp_ai_healthbar == true,
                        colBox = Cfg.col_ai_box, colName = Cfg.col_ai_name,
                        colDist = Cfg.col_ai_dist, colHealth = Cfg.col_ai_health,
                    })
                    if Cfg.esp_ai_highlight == true then
                        wantedHL[m] = m
                    end
                end
            end
        end
    end

    if Cfg.esp_vehicles == true then
        for _, v in ipairs(State.vehCache) do
            local part = v.part
            if part and part.Parent then
                local d = (camPos - part.Position).Magnitude * 0.28
                if d <= (tonumber(Cfg.esp_v_maxdist) or 600) then
                    table.insert(items, {
                        rootPos = part.Position, head = nil, hip = 1,
                        name = v.name, dist = d, veh = true,
                        showName = Cfg.esp_v_name == true,
                        showDist = Cfg.esp_v_dist == true,
                        colName = Cfg.col_veh, colDist = Cfg.col_veh, colBox = Cfg.col_veh,
                    })
                end
            end
        end
    end

    if Cfg.esp_corpses == true then
        local folder = Workspace:FindFirstChild("DroppedItems")
        if folder then
            for _, c in ipairs(folder:GetChildren()) do
                local root = c:FindFirstChild("HumanoidRootPart") or c:FindFirstChild("Head")
                if root and c:FindFirstChild("Humanoid") then
                    local d = (camPos - root.Position).Magnitude * 0.28
                    if d <= (tonumber(Cfg.esp_corpses_maxdist) or 150) then
                        table.insert(items, {
                            rootPos = root.Position, head = nil, hip = 2,
                            name = c.Name, dist = d, simple = true,
                            showName = true, showDist = true,
                            colName = Cfg.col_corpse, colDist = Cfg.col_corpse, colBox = Cfg.col_corpse,
                        })
                    end
                end
            end
        end
    end

    if Cfg.esp_containers == true then
        for c in pairs(State.containers) do
            if typeof(c) == "Instance" and c.Parent then
                local part = c:IsA("BasePart") and c or (c.PrimaryPart or c:FindFirstChildWhichIsA("BasePart"))
                if part then
                    local d = (camPos - part.Position).Magnitude * 0.28
                    if d <= (tonumber(Cfg.esp_containers_maxdist) or 150) then
                        table.insert(items, {
                            rootPos = part.Position, head = nil, hip = 1,
                            name = c.Name, dist = d, simple = true,
                            showName = true, showDist = true,
                            colName = Cfg.col_container, colDist = Cfg.col_container, colBox = Cfg.col_container,
                        })
                    end
                end
            end
        end
    end

    if Cfg.esp_exits == true then
        local nc = Workspace:FindFirstChild("NoCollision")
        local exits = nc and nc:FindFirstChild("ExitLocations")
        if exits then
            for _, e in ipairs(exits:GetChildren()) do
                if e.Name == "Exit" and e:IsA("BasePart") then
                    local d = (camPos - e.Position).Magnitude * 0.28
                    table.insert(items, {
                        rootPos = e.Position, head = nil, hip = 1,
                        name = "Exit", dist = d, simple = true,
                        showName = true, showDist = true,
                        colName = Cfg.col_exit, colDist = Cfg.col_exit, colBox = Cfg.col_exit,
                    })
                end
            end
        end
    end

    -- loot dropado (Workspace.DroppedItems sem Humanoid) + chaves dropadas
    local dropped = Workspace:FindFirstChild("DroppedItems")
    if dropped then
        local wantLoot = Cfg.esp_loot == true
        local wantKeys = Cfg.esp_keys == true and Cfg.esp_keys_dropped == true
        if wantLoot or wantKeys then
            local lootMax = tonumber(Cfg.esp_loot_maxdist) or 400
            local keyMax = tonumber(Cfg.esp_keys_maxdist) or 400
            for _, c in ipairs(dropped:GetChildren()) do
                if not c:FindFirstChild("Humanoid") then
                    local pos = findLootPosition(c)
                    if pos then
                        local d = (camPos - pos.Position).Magnitude * 0.28
                        local within = (wantLoot and d <= lootMax) or (wantKeys and d <= keyMax)
                        local info = within and readDroppedItem(c) or nil
                        local isKey = info ~= nil and info.isKey == true
                        if isKey and wantKeys and d <= keyMax then
                            local nm = info.callSign or c.Name
                            if Cfg.esp_loot_dropped == true and info.droppedBy then
                                nm = nm .. " (" .. tostring(info.droppedBy) .. ")"
                            end
                            table.insert(items, {
                                rootPos = pos.Position, head = nil, hip = 1,
                                name = nm, dist = d, simple = true,
                                showName = Cfg.esp_keys_name ~= false,
                                showDist = Cfg.esp_keys_dist ~= false,
                                showPrice = Cfg.esp_loot_price == true,
                                price = info.price or 0,
                                colName = Cfg.col_key, colDist = Cfg.col_key, colBox = Cfg.col_key,
                            })
                        elseif wantLoot and (not isKey or not wantKeys) and d <= lootMax then
                            local nm = info and info.callSign or c.Name
                            if Cfg.esp_loot_dropped == true and info and info.droppedBy then
                                nm = nm .. " (" .. tostring(info.droppedBy) .. ")"
                            end
                            table.insert(items, {
                                rootPos = pos.Position, head = nil, hip = 1,
                                name = nm, dist = d, simple = true,
                                showName = Cfg.esp_loot_name ~= false,
                                showDist = Cfg.esp_loot_dist ~= false,
                                showPrice = Cfg.esp_loot_price == true,
                                price = info and info.price or 0,
                                colName = Cfg.col_loot, colDist = Cfg.col_loot, colBox = Cfg.col_loot,
                            })
                        end
                    end
                end
            end
        end
    end

    -- portas que pedem chave (cache 2 Hz em refreshWorldCache)
    if Cfg.esp_keys_doors == true then
        local doorMax = tonumber(Cfg.esp_keys_maxdist) or 400
        for _, m in ipairs(State.keyDoors or {}) do
            if m.Parent then
                local part = m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)
                if part then
                    local d = (camPos - part.Position).Magnitude * 0.28
                    if d <= doorMax then
                        local keyName = m:GetAttribute("KeyDoor")
                        local nm = "KeyDoor"
                        if type(keyName) == "string" and keyName ~= "" then
                            nm = "KeyDoor: " .. keyName
                        end
                        table.insert(items, {
                            rootPos = part.Position, head = nil, hip = 1,
                            name = nm, dist = d, simple = true,
                            showName = Cfg.esp_keys_name ~= false,
                            showDist = Cfg.esp_keys_dist ~= false,
                            colName = Cfg.col_keydoor, colDist = Cfg.col_keydoor, colBox = Cfg.col_keydoor,
                        })
                    end
                end
            end
        end
    end

    updateHighlights(wantedHL)

    local textSize = tonumber(Cfg.esp_textsize) or 13
    local used = 0
    for _, it in ipairs(items) do
        if it.dot then
            local sp = Camera:WorldToViewportPoint(it.rootPos)
            if sp.Z > 0 then
                used += 1
                local s = espSlot(used)
                s.holder.Visible = true
                s.box.Visible = true
                s.box.BackgroundTransparency = 1
                s.box.Position = UDim2.fromOffset(sp.X - 4, sp.Y - 4)
                s.box.Size = UDim2.fromOffset(8, 8)
                s.boxStroke.Color = toColor3(it.colBox or Cfg.col_p_name)
                s.boxStroke.Thickness = 1.5
                s.nameL.Visible = true
                s.nameL.Text = it.name or "SERVER"
                s.nameL.TextSize = math.max(textSize - 2, 9)
                s.nameL.TextColor3 = toColor3(it.colName or Cfg.col_p_name)
                s.nameL.Position = UDim2.fromOffset(sp.X, sp.Y - 8)
                s.distL.Visible = false
                s.healthL.Visible = false
                if s.kdaL then s.kdaL.Visible = false end
                s.hbBg.Visible = false
                if s.hbFill.Visible then s.hbFill.Visible = false end
            end
        else
            local topW = it.head and (it.head.Position + Vector3.new(0, 1, 0)) or (it.rootPos + Vector3.new(0, it.veh and 2.5 or 2.2, 0))
            local botW = it.rootPos - Vector3.new(0, (it.hip or 2) * 1.5, 0)
            local topSp = Camera:WorldToViewportPoint(topW)
            local botSp = Camera:WorldToViewportPoint(botW)
            -- universal: nao exige onScreen -- com o alvo perto/na borda um dos pontos sai
            -- da tela, onScreen vira false e o ESP sumia; so importa estar na frente (Z>0)
            if topSp.Z > 0 and botSp.Z > 0 then
                local h = math.abs(botSp.Y - topSp.Y)
                if h >= 4 and h <= 4000 then
                    local w = h * 0.8
                    local x = (topSp.X + botSp.X) * 0.5 - w * 0.5
                    local y = math.min(topSp.Y, botSp.Y)
                    local cx = x + w * 0.5
                    used += 1
                    local s = espSlot(used)
                    s.holder.Visible = true

                    if it.box and not it.simple then
                        s.box.Visible = true
                        s.box.BackgroundTransparency = 1
                        s.box.Position = UDim2.fromOffset(x, y)
                        s.box.Size = UDim2.fromOffset(w, h)
                        s.boxStroke.Color = toColor3(it.colBox or Cfg.col_p_box)
                        s.boxStroke.Thickness = 1.5
                    elseif s.box.Visible then
                        s.box.Visible = false
                    end

                    local belowY = y + h + 2
                    if it.showName then
                        s.nameL.Visible = true
                        s.nameL.Text = it.name or ""
                        s.nameL.TextSize = textSize
                        s.nameL.TextColor3 = toColor3(it.colName or Cfg.col_p_name)
                        s.nameL.Position = UDim2.fromOffset(cx, y - 2)
                    elseif s.nameL.Visible then
                        s.nameL.Visible = false
                    end
                    if it.showDist or (it.showPrice and (it.price or 0) > 0) then
                        s.distL.Visible = true
                        local dtxt = ""
                        if it.showDist then dtxt = tostring(round(it.dist or 0, 0)) .. "m" end
                        if it.showPrice and (it.price or 0) > 0 then
                            if dtxt ~= "" then dtxt = dtxt .. "  " end
                            dtxt = dtxt .. "$" .. formatMoney(it.price)
                        end
                        s.distL.Text = dtxt
                        s.distL.TextSize = math.max(textSize - 2, 9)
                        s.distL.TextColor3 = toColor3(it.colDist or Cfg.col_p_dist)
                        s.distL.Position = UDim2.fromOffset(cx, belowY)
                        belowY += 15
                    elseif s.distL.Visible then
                        s.distL.Visible = false
                    end
                    if it.showHealth and it.hp then
                        s.healthL.Visible = true
                        s.healthL.Text = tostring(math.ceil(it.hp))
                        s.healthL.TextSize = math.max(textSize - 2, 9)
                        s.healthL.TextColor3 = toColor3(it.colHealth or Cfg.col_p_health)
                        s.healthL.Position = UDim2.fromOffset(cx, belowY)
                        belowY += 15
                    elseif s.healthL.Visible then
                        s.healthL.Visible = false
                    end
                    if it.showKda and it.kda then
                        s.kdaL.Visible = true
                        s.kdaL.Text = "K/D " .. tostring(it.kda)
                        s.kdaL.TextSize = math.max(textSize - 2, 9)
                        s.kdaL.TextColor3 = toColor3(it.colName or Cfg.col_p_name)
                        s.kdaL.Position = UDim2.fromOffset(cx, belowY)
                    elseif s.kdaL.Visible then
                        s.kdaL.Visible = false
                    end
                    if it.showBar and it.hp then
                        local frac = clamp(it.hp / (it.maxHp or 100), 0, 1)
                        s.hbBg.Visible = true
                        s.hbBg.Position = UDim2.fromOffset(x - 7, y)
                        s.hbBg.Size = UDim2.fromOffset(3, h)
                        s.hbFill.Visible = true
                        s.hbFill.BackgroundColor3 = toColor3(it.colHealth or Cfg.col_p_health)
                        s.hbFill.Size = UDim2.new(1, 0, frac, 0)
                    else
                        if s.hbBg.Visible then s.hbBg.Visible = false end
                        if s.hbFill.Visible then s.hbFill.Visible = false end
                    end
                end
            end
        end
    end

    if used < State.espCount then
        for i = used + 1, State.espCount do
            local s = State.esp[i]
            if s then hideSlot(s) end
        end
    end
    State.espCount = used
    if Runtime.updateFovCircles then Runtime.updateFovCircles() end
end

Runtime.updateFovCircles = function()
    if not Camera then return end
    local center = screenCenter()
    local draw = State.fovDraw
    if not draw then draw = {}; State.fovDraw = draw end
    -- universal: so escreve Position/Size/Color quando algo mudou (evita 60 Hz de property writes)
    local function apply(key, c, cfgFov, dynamic, visible, color, glowOn)
        if not c or not c.circle then return end
        local last = draw[key]
        if not visible then
            if last and last.vis then
                c.circle.Visible = false
                for _, g in ipairs(c.glow) do g.frame.Visible = false end
                last.vis = false
            end
            return
        end
        local radius = effFov(cfgFov, dynamic) * 2
        local cx, cy = center.X, center.Y
        local cr, cg, cb = color.r or 1, color.g or 1, color.b or 1
        if last and last.vis and last.radius == radius and last.cx == cx and last.cy == cy
            and last.r == cr and last.g == cg and last.b == cb and last.glow == glowOn then
            return
        end
        local pos = UDim2.fromOffset(cx, cy)
        c.circle.Visible = true
        c.circle.Position = pos
        c.circle.Size = UDim2.fromOffset(radius, radius)
        c.stroke.Color = toColor3(color)
        for _, g in ipairs(c.glow) do
            g.frame.Visible = glowOn
            if glowOn then
                g.frame.Position = pos
                g.frame.Size = UDim2.fromOffset(radius, radius)
                g.stroke.Color = toColor3(color)
            end
        end
        draw[key] = { vis = true, radius = radius, cx = cx, cy = cy, r = cr, g = cg, b = cb, glow = glowOn }
    end
    apply("aim", UI.FovAim, Cfg.aimbot_fov, Cfg.aimbot_dynamic_fov == true,
        Cfg.aimbot == true and Cfg.aimbot_fov_circle == true, Cfg.col_fov, false)
    apply("silent", UI.FovSilent, Cfg.silent_fov, Cfg.silent_dynamic_fov == true,
        Cfg.silent == true and Cfg.silent_fov_circle == true, Cfg.col_silent_fov, Cfg.silent_fov_glow == true)
end

Runtime.updateHud = function()
    if not State.alive then return end
    -- watermark
    if UI.WatermarkText and Cfg.watermark == true then
        local fps = 0
        local now = os.clock()
        if State.fpsTimer and now > State.fpsTimer then
            fps = math.floor((State.fpsCount or 0) / (now - State.fpsTimer))
            State.fpsCount = 0
            State.fpsTimer = now
        end
        local ping = 0
        pcall(function()
            local item = Stats.Network:FindFirstChild("ServerStatsItem")
            if item and item:FindFirstChild("Data Ping") then
                ping = math.floor(item["Data Ping"]:GetValue())
            end
        end)
        UI.WatermarkText.Text = string.format("VESPER v%s  universal  |  %d fps  |  %d ms", State.version, fps, ping)
    end
    -- hit notifications
    if Cfg.notify_hits == true and #State.hitLog > 0 then
        local hit = table.remove(State.hitLog, 1)
        UI:Notify("Hit", tostring(hit.hit) .. "  /  " .. tostring(hit.part), 1.5, Theme.accent)
    end
    if (Cfg.skinchanger == true or next(State.skinCache) ~= nil) and Runtime.updateSkin then
        pcall(Runtime.updateSkin)
    end
    if UI.PollHeldBinds then pcall(UI.PollHeldBinds, UI) end
    if UI.UpdateInventoryViewer then pcall(UI.UpdateInventoryViewer, UI) end
    if UI.UpdateQuestLog then pcall(UI.UpdateQuestLog, UI) end
    if UI.RefreshKeyList then UI:RefreshKeyList() end
end

--==============================================================================
-- 19b. RUNTIME -- INVENTORY VIEWER / QUESTS / LOCATION RADAR
--==============================================================================
-- ---- inventory viewer: le o inventario replicado de cada player ----
local function itemPropsOf(obj)
    if obj:IsA("ObjectValue") then
        local v = obj.Value
        local p = v and v:FindFirstChild("ItemProperties")
        if p then return p end
    end
    return obj:FindFirstChild("ItemProperties")
end

local function itemPriceOf(obj, props, depth)
    local price = tonumber(props:GetAttribute("Price"))
    if not price then
        local pn = props.Parent and props.Parent.Name or obj.Name
        price = getItemPrice(pn)
    end
    local mult = 1
    local dur = tonumber(obj:GetAttribute("Durability"))
    if dur then
        local maxd = tonumber(props:GetAttribute("OriginalMaxDurability")) or tonumber(obj:GetAttribute("MaxDurability"))
        if maxd and maxd > 0 then mult = dur / maxd end
    end
    local amount = tonumber(obj:GetAttribute("Amount")) or 1
    local total = (tonumber(price) or 0) * mult * amount
    local la = obj:FindFirstChild("LoadedAmmo")
    if la then
        local itemsList = ReplicatedStorage:FindFirstChild("ItemsList")
        for _, a in ipairs(la:GetChildren()) do
            local at = a:GetAttribute("AmmoType")
            local ai = itemsList and at and itemsList:FindFirstChild(tostring(at))
            local ap = ai and ai:FindFirstChild("ItemProperties")
            if ap then
                total += (tonumber(ap:GetAttribute("Price")) or 0) * (tonumber(a:GetAttribute("Amount")) or 0)
            end
        end
    end
    local att = obj:FindFirstChild("Attachments")
    if att and (depth or 0) < 3 then
        for _, a in ipairs(att:GetChildren()) do
            local ap = itemPropsOf(a)
            if ap then total += itemPriceOf(a, ap, (depth or 0) + 1) end
        end
    end
    return total
end

local function makeInvItem(obj, props, container)
    local base = string.match(tostring(obj.Name), "^([^@]+)") or tostring(obj.Name)
    local amount = math.floor(tonumber(obj:GetAttribute("Amount")) or 1)
    local itype = props:GetAttribute("ItemType")
    local slot = obj:GetAttribute("Slot")
    return {
        name = base,
        amount = amount > 0 and amount or 1,
        price = math.floor(itemPriceOf(obj, props, 0) + 0.5),
        container = container,
        itype = itype and tostring(itype) or nil,
        slot = slot and tostring(slot) or nil,
    }
end

local function readPlayerInventory(plr, rep)
    local items = {}
    local inv = rep:FindFirstChild("Inventory")
    if inv then
        for _, slot in ipairs(inv:GetChildren()) do
            if #items >= 400 then break end
            local slotTag = tostring(slot:GetAttribute("Slot") or slot.Name)
            local props = itemPropsOf(slot)
            if props then
                table.insert(items, makeInvItem(slot, props, slotTag))
            end
            local inner = slot:FindFirstChild("Inventory")
            if inner then
                for _, ov in ipairs(inner:GetChildren()) do
                    if #items >= 400 then break end
                    local ip = itemPropsOf(ov)
                    if ip then table.insert(items, makeInvItem(ov, ip, slotTag)) end
                end
            end
        end
    end
    local st = rep:FindFirstChild("Status")
    local gv = st and st:FindFirstChild("GameplayVariables")
    local equipped
    local eq = gv and gv:FindFirstChild("EquippedTool")
    if eq and eq.Value ~= nil and tostring(eq.Value) ~= "" then
        equipped = tostring(eq.Value)
    end
    -- sem slots replicados (ex.: player ainda carregando): usa o hotbar
    if #items == 0 and gv then
        local hotbar = gv:FindFirstChild("Hotbar")
        if hotbar then
            for _, v in ipairs(hotbar:GetChildren()) do
                if v:IsA("ObjectValue") and v.Value ~= nil and tostring(v.Value) ~= "" then
                    local nm = tostring(v.Value)
                    local base = string.match(nm, "^([^@]+)") or nm
                    table.insert(items, {
                        name = base, amount = 1,
                        price = math.floor(getItemPrice(base) + 0.5),
                        container = "Hotbar", itype = nil, slot = nil,
                    })
                end
            end
        end
    end
    table.sort(items, function(a, b)
        if a.price ~= b.price then return a.price > b.price end
        if a.name ~= b.name then return a.name < b.name end
        return tostring(a.container) < tostring(b.container)
    end)
    local total = 0
    for _, it in ipairs(items) do total += it.price end
    return {
        online = plr.Character ~= nil and plr.Character:FindFirstChild("Humanoid") ~= nil,
        count = #items,
        total = total,
        items = items,
        equipped = equipped,
        kda = getKda(plr.Name),
    }
end

Runtime.scanPlayerInventories = function()
    if not State.alive or Cfg.inv_viewer ~= true then return end
    local rsp = ReplicatedStorage:FindFirstChild("Players")
    if not rsp then return end
    local data, order = {}, {}
    for _, plr in ipairs(Players:GetPlayers()) do
        local rep = rsp:FindFirstChild(plr.Name)
        if rep then
            local ok, entry = pcall(readPlayerInventory, plr, rep)
            if ok and entry then
                data[plr.Name] = entry
                table.insert(order, plr.Name)
            end
        end
    end
    table.sort(order, function(a, b)
        if a == LocalPlayer.Name then return true end
        if b == LocalPlayer.Name then return false end
        return a < b
    end)
    State.invData = { data = data, order = order, updated = os.clock() }
end

-- ---- quests: modulo Quests + leitura das quests ativas replicadas ----
local function getQuestModule()
    if type(State.questMod) == "table" then return State.questMod end
    local now = os.clock()
    if State.questModTried and now - State.questModTried < 10 then return nil end
    State.questModTried = now
    local ok, mod = pcall(function()
        local mods = ReplicatedStorage:FindFirstChild("Modules")
        local qm = mods and mods:FindFirstChild("Quests")
        if not qm then return nil end
        return require(qm)
    end)
    if ok and type(mod) == "table" then
        State.questMod = mod
        pcall(function()
            if mod.GenerateTempQuests then mod:GenerateTempQuests(LocalPlayer) end
            mod.QuestsSorted = mod.QuestsSorted or {}
            mod.QuestsSorted.Start = mod.QuestsSorted.Start or {}
            if mod.SortQuests then mod:SortQuests() end
        end)
        return mod
    end
    return nil
end

local function getQuestsFolder(me)
    local st = me and me:FindFirstChild("Status")
    local journey = st and st:FindFirstChild("Journey")
    return journey and journey:FindFirstChild("Quests")
end

local function vendorOfQuest(qname)
    local Q = getQuestModule()
    if Q and type(Q.Quests) == "table" and type(Q.Quests[qname]) == "table" then
        local by = Q.Quests[qname].QuestGivenBy
        if by then return by end
    end
    if qname == "Daily" or qname == "Weekly" then return "VaultManager" end
    return nil
end

local function countInvItem(me, itemName)
    local n = 0
    local inv = me and me:FindFirstChild("Inventory")
    if not inv or not itemName then return 0 end
    for _, d in ipairs(inv:GetDescendants()) do
        if d:IsA("ObjectValue") and d.Name == itemName then
            n += tonumber(d:GetAttribute("Amount")) or 1
        end
    end
    return n
end

local function freeInventorySlot(me)
    local inv = me and me:FindFirstChild("Inventory")
    if not inv then return nil end
    for _, f in ipairs(inv:GetDescendants()) do
        if f:IsA("Folder") and f.Name == "Inventory" and f.Parent and f.Parent:IsA("ObjectValue") then
            local capKey, cap
            for k, v in pairs(f:GetAttributes()) do
                if type(v) == "number" then capKey, cap = k, v break end
            end
            if cap and cap > 0 then
                local used = {}
                for _, c in ipairs(f:GetChildren()) do
                    local sl = c:GetAttribute("Slot")
                    if sl then used[tostring(sl)] = true end
                end
                for i = 1, cap do
                    local slot = tostring(capKey) .. tostring(i)
                    if not used[slot] then return f, slot end
                end
            end
        end
    end
    return nil
end

local function buildQuestSnap(me, qf, Q)
    local snap = { active = {}, available = {}, updated = os.clock() }
    for _, quest in ipairs(qf:GetChildren()) do
        if quest:GetAttribute("State") == "Active" then
            local entry = {
                name = quest.Name,
                vendor = vendorOfQuest(quest.Name),
                objectives = {},
                readyComplete = false,
            }
            local allDone, hasReq = true, false
            for _, node in ipairs(quest:GetChildren()) do
                local otype = node:GetAttribute("Type")
                if otype then
                    local complete = node:GetAttribute("Complete") == true
                    local done = complete or node:GetAttribute("Carrying") == true or node:GetAttribute("Placed") == true
                    local amount = tonumber(node:GetAttribute("Amount")) or 1
                    local progress = tonumber(node:GetAttribute("Progress")) or 0
                    local itemName = node:GetAttribute("ItemName")
                    local obj = {
                        otype = tostring(otype),
                        optional = node:GetAttribute("Optional") == true,
                        done = done,
                        amount = amount,
                        progress = progress,
                        item = itemName,
                    }
                    if otype == "HandOver" and itemName then
                        obj.have = countInvItem(me, itemName)
                    end
                    table.insert(entry.objectives, obj)
                    if not obj.optional then
                        hasReq = true
                        if not done then allDone = false end
                    end
                end
            end
            entry.readyComplete = hasReq and allDone
            table.insert(snap.active, entry)
        end
    end
    if Q and type(Q.QuestsSorted) == "table" then
        for vendorName in pairs(Q.QuestsSorted) do
            if vendorName ~= "Start" and Workspace:FindFirstChild(vendorName) then
                local ok, avail = pcall(function() return Q:GetAvailableQuest(me, vendorName) end)
                if ok and avail then
                    table.insert(snap.available, { vendor = vendorName, quest = tostring(avail) })
                end
            end
        end
    end
    table.sort(snap.available, function(a, b) return a.vendor < b.vendor end)
    return snap
end

-- puxa do vault os itens de HandOver que faltam no inventario (mesmo caminho do pd_moneyfarm)
local function pullVaultItems(me, remotes, cd)
    local vs = me:FindFirstChild("VaultStorage")
    local vault = vs and vs:FindFirstChild("Inventory")
    local move = remotes:FindFirstChild("InventoryMove")
    if not vault or not move then return 0 end
    local qf = getQuestsFolder(me)
    if not qf then return 0 end
    local needs = {}
    for _, quest in ipairs(qf:GetChildren()) do
        if quest:GetAttribute("State") == "Active" then
            for _, node in ipairs(quest:GetChildren()) do
                if node:GetAttribute("Type") == "HandOver" and not node:GetAttribute("Complete") then
                    local itemName = node:GetAttribute("ItemName")
                    local need = (tonumber(node:GetAttribute("Amount")) or 1) - (tonumber(node:GetAttribute("Progress")) or 0)
                    if itemName and need > 0 then
                        needs[itemName] = (needs[itemName] or 0) + need
                    end
                end
            end
        end
    end
    local pulled = 0
    for itemName, need in pairs(needs) do
        if State.alive and countInvItem(me, itemName) < need then
            for _, d in ipairs(vault:GetChildren()) do
                if not State.alive or countInvItem(me, itemName) >= need then break end
                if d:IsA("ObjectValue") and d.Name == itemName then
                    local folder, slot = freeInventorySlot(me)
                    if not folder then break end
                    local srcSlot = d:GetAttribute("Slot")
                    if srcSlot then
                        pcall(function() move:FireServer(srcSlot, slot, d.Parent, folder) end)
                        local t0 = os.clock()
                        while d.Parent ~= folder and os.clock() - t0 < 1.5 do task.wait(0.05) end
                        if d.Parent == folder then
                            pulled += 1
                        else
                            cd.pull = os.clock() + 8
                            break
                        end
                    end
                end
            end
        end
    end
    return pulled
end

-- uma passada: pull vault -> handover -> complete -> activate (force = so o passo pedido)
Runtime.runQuestPass = function(force)
    if not State.alive then return nil end
    local me = getLocalRep()
    if not me then return nil end
    local qf = getQuestsFolder(me)
    if not qf then return nil end
    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
    local questRemote = remotes and remotes:FindFirstChild("QuestUpdate")
    if not questRemote then return nil end
    local cd = State.questCooldowns or { activate = {}, handover = {}, complete = {}, pull = 0 }
    State.questCooldowns = cd
    local result = { activated = 0, handed = 0, completed = 0, pulled = 0 }
    local function note(msg)
        State.questLast = { text = msg, at = os.clock() }
    end

    if not force and on("quest_pullvault") and on("quest_autohandover") and os.clock() >= (cd.pull or 0) then
        local pulled = 0
        pcall(function() pulled = pullVaultItems(me, remotes, cd) end)
        if pulled > 0 then
            result.pulled = pulled
            cd.pull = os.clock() + 1
            note("puxei do vault: " .. tostring(pulled) .. " item(ns)")
        else
            cd.pull = math.max(cd.pull or 0, os.clock() + 2)
        end
    end

    if (force and force.handover) or (not force and on("quest_autohandover")) then
        local ready = {}
        for _, quest in ipairs(qf:GetChildren()) do
            if quest:GetAttribute("State") == "Active" then
                local vendor = vendorOfQuest(quest.Name)
                if vendor then
                    for _, node in ipairs(quest:GetChildren()) do
                        if node:GetAttribute("Type") == "HandOver" and not node:GetAttribute("Complete") then
                            local itemName = node:GetAttribute("ItemName")
                            local need = (tonumber(node:GetAttribute("Amount")) or 1) - (tonumber(node:GetAttribute("Progress")) or 0)
                            if itemName and need > 0 and countInvItem(me, itemName) >= need then
                                ready[vendor] = quest.Name
                            end
                        end
                    end
                end
            end
        end
        local function handoverProgress(qname)
            local q2 = getQuestsFolder(me)
            local sum = 0
            if q2 then
                for _, quest in ipairs(q2:GetChildren()) do
                    if quest.Name == qname then
                        for _, node in ipairs(quest:GetChildren()) do
                            if node:GetAttribute("Type") == "HandOver" then
                                sum += tonumber(node:GetAttribute("Progress")) or 0
                            end
                        end
                    end
                end
            end
            return sum
        end
        for vendor, qname in pairs(ready) do
            if (force and force.handover) or not cd.handover[vendor] or os.clock() >= cd.handover[vendor] then
                local before = handoverProgress(qname)
                local ok = pcall(function() return questRemote:InvokeServer("HandOver", vendor) end)
                task.wait(0.45)
                local after = handoverProgress(qname)
                if ok and after > before then
                    cd.handover[vendor] = os.clock() + 1.5
                    result.handed += 1
                    note("HandOver " .. vendor .. " (" .. qname .. ") ok")
                else
                    cd.handover[vendor] = os.clock() + 30
                    note("HandOver " .. vendor .. " (" .. qname .. ") falhou")
                end
            end
        end
    end

    if (force and force.complete) or (not force and on("quest_autocomplete")) then
        local qf2 = getQuestsFolder(me)
        if qf2 then
            for _, quest in ipairs(qf2:GetChildren()) do
                if quest:GetAttribute("State") == "Active" then
                    local allDone, hasReq = true, false
                    for _, node in ipairs(quest:GetChildren()) do
                        if not node:GetAttribute("Optional") then
                            local t = node:GetAttribute("Type")
                            if t then
                                hasReq = true
                                if not (node:GetAttribute("Complete") or node:GetAttribute("Carrying") or node:GetAttribute("Placed")) then
                                    allDone = false
                                end
                            end
                        end
                    end
                    if hasReq and allDone then
                        if (force and force.complete) or not cd.complete[quest.Name] or os.clock() >= cd.complete[quest.Name] then
                            local ok, resp = pcall(function() return questRemote:InvokeServer("Complete", quest.Name) end)
                            task.wait(0.45)
                            if ok and resp then
                                cd.complete[quest.Name] = os.clock() + 60
                                result.completed += 1
                                note("Complete " .. quest.Name .. " ok")
                            else
                                cd.complete[quest.Name] = os.clock() + 10
                                note("Complete " .. quest.Name .. " recusado")
                            end
                        end
                    end
                end
            end
        end
    end

    if (force and force.activate) or (not force and on("quest_autoactivate")) then
        local Q = getQuestModule()
        if Q and type(Q.QuestsSorted) == "table" then
            local me2 = getLocalRep() or me
            for vendorName in pairs(Q.QuestsSorted) do
                if vendorName ~= "Start" and Workspace:FindFirstChild(vendorName) then
                    if (force and force.activate) or not cd.activate[vendorName] or os.clock() >= cd.activate[vendorName] then
                        local ok, avail = pcall(function() return Q:GetAvailableQuest(me2, vendorName) end)
                        if ok and avail then
                            local ok2, res = pcall(function() return Q.new(avail) end)
                            if ok2 and res then
                                cd.activate[vendorName] = os.clock() + 5
                                result.activated += 1
                                note("quest ativada: " .. tostring(avail) .. " (" .. vendorName .. ")")
                            else
                                cd.activate[vendorName] = os.clock() + 30
                                note("falhou ativar " .. tostring(avail) .. " (" .. vendorName .. ")")
                            end
                        end
                    end
                end
            end
        end
    end
    return result
end

Runtime.refreshQuestSnap = function()
    local me = getLocalRep()
    if not me then return nil end
    local qf = getQuestsFolder(me)
    if not qf then return nil end
    local Q = getQuestModule()
    local ok, snap = pcall(buildQuestSnap, me, qf, Q)
    if ok and snap then
        snap.last = State.questLast
        State.questSnap = snap
        return snap
    end
    return nil
end

Runtime.updateQuests = function()
    if not State.alive then return end
    pcall(Runtime.runQuestPass, nil)
    pcall(Runtime.refreshQuestSnap)
end

-- ---- location radar: posicao/direcao do player + entidades num mapa sem GPS ----
local function collectVendorEntries()
    local names, seen = {}, {}
    local function add(n)
        if n and n ~= "Start" and not seen[n] then
            seen[n] = true
            table.insert(names, n)
        end
    end
    local Q = getQuestModule()
    if Q and type(Q.QuestsSorted) == "table" then
        for vendorName in pairs(Q.QuestsSorted) do add(vendorName) end
    end
    add("VaultManager")
    if #names <= 1 then
        pcall(function()
            local mods = ReplicatedStorage:FindFirstChild("Modules")
            local ut = mods and mods:FindFirstChild("UniversalTables")
            if not ut then return end
            local mod = require(ut)
            local tbl = type(mod) == "table" and mod.UniversalTable or nil
            if tbl and type(tbl.Vendor) == "table" then
                for name in pairs(tbl.Vendor) do add(name) end
            end
        end)
    end
    local out = {}
    for _, name in ipairs(names) do
        local inst = Workspace:FindFirstChild(name)
        if inst then
            local part = inst:IsA("BasePart") and inst or (inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true))
            if part then table.insert(out, { name = name, pos = part.Position }) end
        end
    end
    return out
end

local function compassDir(deg)
    local dirs = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
    return dirs[math.floor((deg + 22.5) / 45) % 8 + 1]
end

Runtime.updateLocationHud = function()
    local hud = UI.LocHud
    if not hud then return end
    local show = on("loc_map")
    if hud.Root.Visible ~= show then hud.Root.Visible = show end
    if not show then return end
    local root = State.root or (State.char and State.char:FindFirstChild("HumanoidRootPart"))
    if not root or not Camera then return end
    local pos = root.Position
    local now = os.clock()

    local mapName = Workspace:GetAttribute("MapName")
    local mapText = mapName and tostring(mapName) or "UNKNOWN"
    if hud.MapLabel.Text ~= mapText then hud.MapLabel.Text = mapText end

    local look = Camera.CFrame.LookVector
    local heading = (math.deg(math.atan2(look.X, -look.Z)) + 360) % 360
    local hText = string.format("%s %d", compassDir(heading), math.floor(heading + 0.5) % 360)
    if hud.Heading.Text ~= hText then hud.Heading.Text = hText end
    hud.PlayerMarker.Rotation = heading

    local cText = string.format("X %d  Y %d  Z %d", math.floor(pos.X + 0.5), math.floor(pos.Y + 0.5), math.floor(pos.Z + 0.5))
    if hud.Coords.Text ~= cText then hud.Coords.Text = cText end

    -- cache de vendors/exits (5 s)
    if not State.locCacheAt or now - State.locCacheAt > 5 then
        State.locCacheAt = now
        State.vendorPos = collectVendorEntries()
        local exits = {}
        local nc = Workspace:FindFirstChild("NoCollision")
        local ex = nc and nc:FindFirstChild("ExitLocations")
        if ex then
            for _, e in ipairs(ex:GetChildren()) do
                if e.Name == "Exit" and e:IsA("BasePart") then table.insert(exits, e.Position) end
            end
        end
        State.exitPos = exits
    end

    local rangeM = clamp(tonumber(Cfg.loc_range) or 200, 20, 2000)
    local rangeStuds = rangeM / 0.28
    local half = 92
    local scale = half / rangeStuds

    local ents = {}
    if Cfg.loc_players == true then
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer then
                local r = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
                if r then table.insert(ents, { pos = r.Position, col = Theme.accent }) end
            end
        end
    end
    if Cfg.loc_vendors == true then
        for _, v in ipairs(State.vendorPos or {}) do
            table.insert(ents, { pos = v.pos, col = Theme.success })
        end
    end
    if Cfg.loc_exits == true then
        for _, ep in ipairs(State.exitPos or {}) do
            table.insert(ents, { pos = ep, col = Theme.warn })
        end
    end

    local dots = hud.Dots
    for i = 1, #dots do
        local dot = dots[i]
        local e = ents[i]
        if e then
            local dx = (e.pos.X - pos.X) * scale
            local dz = (e.pos.Z - pos.Z) * scale
            local dd = math.sqrt(dx * dx + dz * dz)
            if dd > half - 5 then
                local k = (half - 5) / dd
                dx, dz = dx * k, dz * k
            end
            dot.Position = UDim2.new(0.5, dx, 0.5, dz)
            if dot.BackgroundColor3 ~= e.col then dot.BackgroundColor3 = e.col end
            if not dot.Visible then dot.Visible = true end
        elseif dot.Visible then
            dot.Visible = false
        end
    end
end

--==============================================================================
-- 20. RUNTIME -- AUTO SHOT / HOVER LOOT / MINES
--==============================================================================
local function findCharModel(part)
    local inst = part
    for _ = 1, 4 do
        if not inst then return nil end
        if inst:FindFirstChild("Humanoid") then return inst end
        inst = inst.Parent
    end
    return nil
end

Runtime.updateAutoShot = function()
    if not State.alive then return end
    if not on("autoshot") then return end
    if not isAlive() or not Camera then return end
    local now = os.clock()
    local delay = math.max(tonumber(Cfg.autoshot_delay) or 0.15, 0.02)
    if State.lastAutoShot and now - State.lastAutoShot < delay then return end
    local camPos = Camera.CFrame.Position
    local maxD = tonumber(Cfg.autoshot_maxdist) or 500
    local wantPlayers = Cfg.autoshot_players ~= false
    local wantAI = Cfg.autoshot_ai ~= false

    local function allowed(model)
        if not model then return false end
        local plr = Players:GetPlayerFromCharacter(model)
        if plr then
            return plr ~= LocalPlayer and wantPlayers
        end
        if wantAI and (AiNameSet[model.Name] or (model.Parent and model.Parent.Name == "AiZones")) then
            return true
        end
        return false
    end

    local function tryFire(part)
        if not part or typeof(part) ~= "Instance" or not part.Parent then return end
        local model = findCharModel(part)
        if not allowed(model) then return end
        local d = (camPos - part.Position).Magnitude * 0.28
        if d > maxD then return end
        local hum = model:FindFirstChild("Humanoid")
        if hum and hum.Health <= 0 then return end
        if Cfg.autoshot_vischeck == true and not isVisible(part, camPos) then return end
        State.lastAutoShot = now
        -- segura o gatilho pelo tempo do delay: o hookUpdateClient liga
        -- st.MouseHeld antes do FPS:updateClient rodar (caminho do clique real)
        State.autoShotHoldUntil = now + delay
        State.autoShotHeld = true
        if type(mouse1pressFn) == "function" then pcall(mouse1pressFn) end
        task.delay(0.05, function()
            if type(mouse1releaseFn) == "function" then pcall(mouse1releaseFn) end
        end)
    end

    if Cfg.autoshot_mode == "FOV" then
        if State.silentPart and State.silentPart.Parent then
            tryFire(State.silentPart)
        end
    elseif Cfg.autoshot_mode == "Center" then
        local center = screenCenter()
        local ray = Camera:ViewportPointToRay(center.X, center.Y)
        local hit = raycast(ray.Origin, ray.Direction * (maxD / 0.28 + 8))
        if hit and hit.Instance then
            tryFire(hit.Instance)
        end
    else
        local mouse = LocalPlayer:GetMouse()
        local target = mouse and mouse.Target
        if target then
            tryFire(target)
        end
    end
end

Runtime.updateHoverLoot = function()
    if not State.alive or not on("hoverloot") then return end
    local mouse = LocalPlayer:GetMouse()
    if not mouse then return end
    local target = mouse.Target
    if not target then return end
    local container = target
    local found = nil
    for _ = 1, 8 do
        if not container then break end
        if container:FindFirstChild("Inventory") then
            found = container
            break
        end
        container = container.Parent
    end
    if not found then return end
    State.containers[found] = true
    local now = os.clock()
    if State.hoverLast == found and State.hoverLastT and now - State.hoverLastT < 1 then return end
    State.hoverLast = found
    State.hoverLastT = now
    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
    local loot = remotes and remotes:FindFirstChild("Loot")
    if not loot then return end
    local pos = found:IsA("BasePart") and found.Position
        or (found.PrimaryPart and found.PrimaryPart.Position)
        or target.Position
    if Cfg.autoloot == true then
        task.spawn(function() autoLootContainer(found) end)
    end
    local ok = pcall(function() loot:InvokeServer(found, pos) end)
    if not ok then
        pcall(function() loot:InvokeServer(found, target.Position) end)
    end
end

local function collectMines()
    local list = {}
    for _, d in ipairs(Workspace:GetDescendants()) do
        if MineNameSet[d.Name] then
            table.insert(list, d)
        end
    end
    return list
end

Runtime.updateMines = function()
    if not State.alive then return end
    local hlTable = State.mineHL
    if not (Cfg.mine_manip == true and (Cfg.mine_highlight == true or Cfg.mine_remove == true)) then
        State.mineNextScan = nil
        State.mineMiss = nil
        if next(hlTable) ~= nil then
            for k, h in pairs(hlTable) do
                pcall(function() h:Destroy() end)
                hlTable[k] = nil
            end
        end
        return
    end
    -- universal: fora do PD, sem mina no mapa o scan de Workspace:GetDescendants() vai espacando
    -- (0.5s -> 1s -> 2s -> 4s -> 8s); achou mina, volta a escanear todo tick
    local now = os.clock()
    if State.mineNextScan and now < State.mineNextScan then return end
    local mines = collectMines()
    if #mines == 0 and not IS_DELTA then
        State.mineMiss = (State.mineMiss or 0) + 1
        local step = 0.5 * (2 ^ math.min(State.mineMiss - 1, 4))
        State.mineNextScan = now + math.min(step, 8)
    else
        State.mineMiss = nil
        State.mineNextScan = nil
    end
    local wanted = {}
    for _, m in ipairs(mines) do
        if Cfg.mine_remove == true then
            pcall(function() m:Destroy() end)
        elseif Cfg.mine_highlight == true then
            local part = m:IsA("BasePart") and m or m:FindFirstChildWhichIsA("BasePart", true)
            if part then
                wanted[m] = part
            end
        end
    end
    for k, h in pairs(hlTable) do
        if not wanted[k] or not k.Parent then
            pcall(function() h:Destroy() end)
            hlTable[k] = nil
        end
    end
    for m, part in pairs(wanted) do
        local h = hlTable[m]
        if not h or not h.Parent then
            hlTable[m] = new("Highlight", {
                Adornee = part,
                FillColor = Color3.fromRGB(255, 60, 60),
                FillTransparency = 0.45,
                OutlineColor = Color3.fromRGB(255, 90, 90),
                OutlineTransparency = 0,
                DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
                Parent = Workspace,
            })
        end
    end
end

--==============================================================================
-- 21. RUNTIME -- MOVEMENT / WORLD / CAMERA / AUTO FILL
--==============================================================================
State.moved = {}
if State.orig.gravity == nil then State.orig.gravity = Workspace.Gravity end

local function getGameplayVars()
    local rep = getLocalRep()
    local st = rep and rep:FindFirstChild("Status")
    return st and st:FindFirstChild("GameplayVariables")
end

local function isSprinting()
    local gv = getGameplayVars()
    local sp = gv and gv:FindFirstChild("Sprinting")
    return sp ~= nil and sp:GetAttribute("Value") == true
end

Runtime.updateMovement = function()
    if not State.alive then return end
    local moved = State.moved
    -- universal: nada de movimento/resolver ligado (nem estado pendente de restore) -> sai cedo
    local any = Cfg.maxangle_override == true or Cfg.jump_override == true
        or Cfg.hipheight_override == true or Cfg.gravity_override == true
        or Cfg.nofall == true or Cfg.omnisprint == true
        or on("spiderman") or on("speed") or on("bhop")
        or on("resolver") or on("reverse_resolver")
        or moved.maxAngleOn or moved.jumpOn or moved.hipOn or moved.gravOn or State.resolverSaved
    if not any then return end
    if not isAlive() then return end
    local char, root, hum = State.char, State.root, State.hum
    if not char or not root or not hum then return end
    local orig = State.orig

    -- limite de inclinacao
    if Cfg.maxangle_override == true then
        if moved.maxAngleOrig == nil then moved.maxAngleOrig = hum.MaxSlopeAngle end
        local v = tonumber(Cfg.maxangle_val) or 89
        if math.abs(hum.MaxSlopeAngle - v) > 0.01 then hum.MaxSlopeAngle = v end
        moved.maxAngleOn = true
    elseif moved.maxAngleOn then
        hum.MaxSlopeAngle = moved.maxAngleOrig or 58
        moved.maxAngleOn = nil
        moved.maxAngleOrig = nil
    end

    -- altura do pulo
    if Cfg.jump_override == true then
        if moved.jumpOrig == nil then moved.jumpOrig = hum.JumpHeight end
        local v = tonumber(Cfg.jump_val) or 50
        if math.abs(hum.JumpHeight - v) > 0.01 then hum.JumpHeight = v end
        moved.jumpOn = true
    elseif moved.jumpOn then
        hum.JumpHeight = moved.jumpOrig or 7.2
        moved.jumpOn = nil
        moved.jumpOrig = nil
    end

    -- altura do quadril (nao mexe agachado)
    if Cfg.hipheight_override == true then
        if not hum:GetAttribute("Crouch") then
            if moved.hipOrig == nil then moved.hipOrig = hum.HipHeight end
            local v = tonumber(Cfg.hipheight_val) or 2
            if math.abs(hum.HipHeight - v) > 0.01 then hum.HipHeight = v end
            moved.hipOn = true
        end
    elseif moved.hipOn then
        hum.HipHeight = moved.hipOrig or 2
        moved.hipOn = nil
        moved.hipOrig = nil
    end

    -- gravidade
    if Cfg.gravity_override == true then
        local v = tonumber(Cfg.gravity_val) or 196.2
        if Workspace.Gravity ~= v then Workspace.Gravity = v end
        moved.gravOn = true
    elseif moved.gravOn then
        Workspace.Gravity = orig.gravity or 196.2
        moved.gravOn = nil
    end

    -- sem dano de queda
    if Cfg.nofall == true then
        local st = hum:GetState()
        if (st == Enum.HumanoidStateType.FallingDown or st == Enum.HumanoidStateType.Freefall)
            and root.AssemblyLinearVelocity.Y < -15 then
            hum:ChangeState(Enum.HumanoidStateType.Landed)
        end
    end

    -- spiderman: sobe parede a frente (raycast 5 studs)
    if on("spiderman") then
        local foot = char:FindFirstChild("LeftFoot") or char:FindFirstChild("RightFoot")
        if foot then
            local res = raycast(foot.Position, root.CFrame.LookVector * 5)
            if res and (res.Position - foot.Position).Magnitude < 6 then
                local vel = root.AssemblyLinearVelocity
                root.AssemblyLinearVelocity = Vector3.new(vel.X, 13, vel.Z)
                hum:ChangeState(Enum.HumanoidStateType.Climbing)
            end
        end
    end

    -- velocidade
    if on("speed") then
        local sprint = isSprinting()
        local val = tonumber(Cfg.speed_val) or 60
        local mode = Cfg.speed_mode or "WalkSpeed"
        if hum.MoveDirection.Magnitude > 0 then
            local amount = hum.MoveDirection * (val / 2)
            if sprint then amount = amount * 0.55 end
            if mode == "Translate" then
                char:TranslateBy(amount)
            elseif mode == "CFrame" then
                root.CFrame = root.CFrame + amount
            else
                hum.WalkSpeed = sprint and val * 16 or val * 15
            end
        end
    end

    -- bhop
    if on("bhop") and hum.MoveDirection.Magnitude > 0 then
        if hum.FloorMaterial ~= Enum.Material.Air then
            hum.Jump = true
        end
    end

    -- omnisprint
    if Cfg.omnisprint == true then
        local gv = getGameplayVars()
        local sp = gv and gv:FindFirstChild("Sprinting")
        if sp and sp:GetAttribute("Value") ~= true then
            pcall(function() sp:SetAttribute("Value", true) end)
        end
    end

    -- resolver por ultimo para sobrescrever o root
    applyResolver()
end

--======================= FOV (DefaultFOV attribute) ===========================
local function getGameplaySettings()
    local rep = getLocalRep()
    local st = rep and rep:FindFirstChild("Settings")
    return st and st:FindFirstChild("GameplaySettings")
end

local function getGameFov()
    local gs = getGameplaySettings()
    if not gs then return nil end
    return gs:GetAttribute("DefaultFOV")
end

local function setGameFov(v)
    local gs = getGameplaySettings()
    if not gs then return false end
    if gs:GetAttribute("DefaultFOV") ~= v then
        pcall(function() gs:SetAttribute("DefaultFOV", v) end)
    end
    return true
end

ApplyFov = function()
    if not State.alive then return end
    local want = nil
    if on("zoom") then
        want = tonumber(Cfg.zoom_val) or 30
    elseif Cfg.fov_changer == true then
        want = tonumber(Cfg.fov_val) or 100
    end
    if want ~= nil then
        if State.savedFov == nil then
            State.savedFov = getGameFov() or 70
        end
        if State.fovApplied ~= want then
            if setGameFov(want) then State.fovApplied = want end
        end
    elseif State.fovApplied ~= nil then
        setGameFov(State.savedFov or 70)
        State.fovApplied = nil
        State.savedFov = nil
    end
end

--======================= WORLD (fog, luz, vegetacao) ==========================
ApplyWorld = function()
    if not State.alive then return end
    local W = State.world
    local potato = Cfg.potato == true
    -- universal: sem opcao de mundo ligada (e nada aplicado antes) so mantem o patch FLE
    local anyOn = potato or Cfg.nobloom == true or Cfg.nofog == true or Cfg.noclouds == true
        or Cfg.nograss == true or Cfg.nofoliage == true or Cfg.noparticles == true
        or Cfg.tod == true or Cfg.fireunderwater == true
        or Cfg.fog_override == true
    if not anyOn and not State.worldDirty then
        patchFLE()
        return
    end
    State.worldDirty = anyOn or nil

    -- post effects (bloom, color correction, sun rays, dof, blur)
    if W.effects == nil then W.effects = {} end
    for _, eff in ipairs(Lighting:GetChildren()) do
        if eff:IsA("PostEffect") then
            local want = not (potato or (eff:IsA("BloomEffect") and Cfg.nobloom == true))
            if not want then
                if eff.Enabled then
                    if W.effects[eff] == nil then W.effects[eff] = eff.Enabled end
                    eff.Enabled = false
                end
            elseif W.effects[eff] ~= nil then
                eff.Enabled = W.effects[eff]
                W.effects[eff] = nil
            end
        end
    end

    -- nevoa: o PD usa Atmosphere (Density) -- re-escaneia cada passada porque o
    -- jogo recria/reparenta Atmosphere ao trocar clima; snapshot unico deixava
    -- as instancias novas sem controle (era o bug do fog)
    if W.atmoOrig == nil then W.atmoOrig = {} end
    local atmoNow = {}
    for _, a in ipairs(Lighting:GetChildren()) do
        if a:IsA("Atmosphere") then
            atmoNow[a] = true
            if W.atmoOrig[a] == nil then W.atmoOrig[a] = a.Density end
        end
    end
    for a in pairs(W.atmoOrig) do
        if not atmoNow[a] then W.atmoOrig[a] = nil end
    end
    local fogOn = Cfg.nofog == true or potato
    local fogOverride = (Cfg.fog_override == true) and not fogOn
    for a, d in pairs(W.atmoOrig) do
        if a.Parent then
            local target = d
            if fogOn then
                target = 0
            elseif fogOverride then
                target = clamp(tonumber(Cfg.fog_density) or 0.3, 0, 1)
            end
            if math.abs(a.Density - target) > 0.001 then a.Density = target end
        end
    end
    if W.fogStart == nil then W.fogStart = Lighting.FogStart end
    if W.fogEnd == nil then W.fogEnd = Lighting.FogEnd end
    if fogOn then
        local v = tonumber(Cfg.fog_end) or 5000
        if Lighting.FogEnd ~= v then Lighting.FogEnd = v end
        if Lighting.FogStart ~= 0 then Lighting.FogStart = 0 end
        W.fogOn = true
        W.fogOverrideOn = nil
    elseif fogOverride then
        if Lighting.FogEnd ~= W.fogEnd then Lighting.FogEnd = W.fogEnd end
        local fs = clamp(tonumber(Cfg.fog_start) or 0, 0, 100000)
        if math.abs(Lighting.FogStart - fs) > 0.01 then Lighting.FogStart = fs end
        W.fogOverrideOn = true
        W.fogOn = nil
    elseif W.fogOn or W.fogOverrideOn then
        Lighting.FogEnd = W.fogEnd
        Lighting.FogStart = W.fogStart
        W.fogOn = nil
        W.fogOverrideOn = nil
    end

    -- nuvens
    local clouds = Terrain and Terrain:FindFirstChild("Clouds")
    if clouds then
        if W.cloudsOrig == nil then W.cloudsOrig = clouds.Enabled end
        local want = not (Cfg.noclouds == true or potato)
        if clouds.Enabled ~= want then clouds.Enabled = want end
    end

    -- grama (decoracao do terreno)
    if Terrain then
        local wantDeco = not (Cfg.nograss == true or potato)
        if W.deco == nil then W.deco = true end
        if W.deco ~= wantDeco then
            pcall(function()
                if type(sethiddenFn) == "function" then
                    sethiddenFn(Terrain, "Decoration", wantDeco)
                end
            end)
            W.deco = wantDeco
        end
    end

    -- folhagem (MeshParts com SurfaceAppearance em SpawnerZones)
    local fOn = Cfg.nofoliage == true or potato
    if fOn then
        local now = os.clock()
        if W.foliageList == nil or now - (W.foliageScan or 0) > 5 then
            W.foliageList = {}
            local zones = Workspace:FindFirstChild("SpawnerZones")
            if zones then
                for _, d in ipairs(zones:GetDescendants()) do
                    if d:IsA("MeshPart") and d:FindFirstChildOfClass("SurfaceAppearance") then
                        table.insert(W.foliageList, d)
                    end
                end
            end
            W.foliageScan = now
        end
        if W.foliageOrig == nil then W.foliageOrig = {} end
        for _, p in ipairs(W.foliageList) do
            if p.Parent then
                if W.foliageOrig[p] == nil then W.foliageOrig[p] = p.Transparency end
                if p.Transparency ~= 0.95 then p.Transparency = 0.95 end
            end
        end
        W.foliageOn = true
    elseif W.foliageOn then
        for p, t in pairs(W.foliageOrig or {}) do
            pcall(function() p.Transparency = t end)
        end
        W.foliageOrig = {}
        W.foliageOn = nil
    end

    -- particulas de clima (NoCollision.WeatherEffectArea)
    if W.emitOrig == nil then W.emitOrig = {} end
    local pOn = Cfg.noparticles == true or potato
    local nc = Workspace:FindFirstChild("NoCollision")
    local weather = nc and nc:FindFirstChild("WeatherEffectArea")
    if weather then
        if pOn then
            for _, e in ipairs(weather:GetDescendants()) do
                if e:IsA("ParticleEmitter") or e:IsA("Trail") or e:IsA("Beam") then
                    if W.emitOrig[e] == nil then W.emitOrig[e] = e.Enabled end
                    if e.Enabled then e.Enabled = false end
                end
            end
            W.particlesOn = true
        elseif W.particlesOn then
            for e, en in pairs(W.emitOrig) do
                pcall(function() e.Enabled = en end)
            end
            W.emitOrig = {}
            W.particlesOn = nil
        end
    end

    -- hora do dia: o PD le Lighting.WeatherStatus.MinutesAfterMidnight (FLE
    -- ClockTime L109-115); so mexer em ClockTime deixava o relogio do jogo
    -- puxando o valor antigo de volta -- escrever nos dois mantem a hora
    if W.clockTime == nil then W.clockTime = Lighting.ClockTime end
    local ws = Lighting:FindFirstChild("WeatherStatus")
    local mam = ws and ws:FindFirstChild("MinutesAfterMidnight")
    if mam and W.minutesOrig == nil then W.minutesOrig = mam.Value end
    if Cfg.tod == true then
        local v = clamp(tonumber(Cfg.tod_val) or 14, 0, 24)
        local ct = v % 24
        if math.abs(Lighting.ClockTime - ct) > 0.01 then Lighting.ClockTime = ct end
        if mam then
            local mins = ct * 60
            if math.abs(mam.Value - mins) > 0.5 then mam.Value = mins end
            W.minutesSet = true
        end
        W.todOn = true
    elseif W.todOn then
        Lighting.ClockTime = W.clockTime
        if mam and W.minutesOrig ~= nil then mam.Value = W.minutesOrig end
        W.todOn = nil
        W.minutesSet = nil
    end

    -- sombras (potato)
    if W.globalShadows == nil then W.globalShadows = Lighting.GlobalShadows end
    if potato then
        if Lighting.GlobalShadows then Lighting.GlobalShadows = false end
        W.potatoOn = true
    elseif W.potatoOn then
        Lighting.GlobalShadows = W.globalShadows
        W.potatoOn = nil
    end

    -- patch FLE (fire underwater)
    patchFLE()
end

local function restoreWorld()
    local W = State.world
    if not W then return end
    if (W.fogOn or W.fogOverrideOn) then
        pcall(function()
            Lighting.FogEnd = W.fogEnd
            Lighting.FogStart = W.fogStart
        end)
    end
    for a, d in pairs(W.atmoOrig or W.atmo or {}) do
        pcall(function() a.Density = d end)
    end
    if W.clockTime ~= nil and W.todOn then pcall(function() Lighting.ClockTime = W.clockTime end) end
    if W.minutesSet then
        pcall(function()
            local ws = Lighting:FindFirstChild("WeatherStatus")
            local mam = ws and ws:FindFirstChild("MinutesAfterMidnight")
            if mam and W.minutesOrig ~= nil then mam.Value = W.minutesOrig end
        end)
    end
    if W.globalShadows ~= nil and W.potatoOn then pcall(function() Lighting.GlobalShadows = W.globalShadows end) end
    if W.deco ~= nil and W.deco ~= true and Terrain then
        pcall(function()
            if type(sethiddenFn) == "function" then sethiddenFn(Terrain, "Decoration", true) end
        end)
    end
    local clouds = Terrain and Terrain:FindFirstChild("Clouds")
    if clouds and W.cloudsOrig ~= nil then pcall(function() clouds.Enabled = W.cloudsOrig end) end
    if W.effects then
        for eff, en in pairs(W.effects) do
            pcall(function() eff.Enabled = en end)
        end
    end
    if W.foliageOrig then
        for p, t in pairs(W.foliageOrig) do
            pcall(function() p.Transparency = t end)
        end
    end
    if W.emitOrig then
        for e, en in pairs(W.emitOrig) do
            pcall(function() e.Enabled = en end)
        end
    end
end

Runtime.restoreWorld = restoreWorld

--======================= AUTO FILL MAGS =======================================
Runtime.hasCompatibleMag = function(st)
    local props = st.itemProperties
    local compat = props and props:FindFirstChild("CompatibleMagazines")
    if not compat or not st.rs_Player then return false end
    local inv = st.rs_Player:FindFirstChild("Inventory")
    if not inv then return false end
    for _, c in ipairs(inv:GetChildren()) do
        local sub = c:FindFirstChild("Inventory")
        if sub then
            for _, m in ipairs(sub:GetChildren()) do
                if compat:GetAttribute(m.Name) and (tonumber(m:GetAttribute("LoadedAmmo")) or 0) > 0 then
                    return true
                end
            end
        end
    end
    return false
end

Runtime.updateAutoFill = function()
    if not State.alive or Cfg.autofillmags ~= true then return end
    local st = State.fpsState
    if type(st) ~= "table" or type(st.reload) ~= "function" then return end
    if st.reloading == true or st.useDebounce == true or st.isEquipped == false then return end
    local bullets, maxAmmo = tonumber(st.Bullets), tonumber(st.MaxAmmo)
    if not bullets or not maxAmmo or maxAmmo <= 0 then return end
    if bullets >= maxAmmo then return end
    if not Runtime.hasCompatibleMag(st) then return end
    pcall(function() st:reload() end)
end

--==============================================================================
-- 22. CONFIG PERSISTENCE
--==============================================================================
local delfileFn = delfile

local function configPath(name)
    return CONFIG_DIR .. "/" .. name .. ".json"
end

local function cleanConfigName(name)
    name = tostring(name or "default")
    name = name:gsub("[^%w_%-%. ]", "")
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then name = "default" end
    return name
end

local function applyLoadedConfig(data)
    local def = defaultConfig()
    if type(data) ~= "table" then
        for k in pairs(Cfg) do Cfg[k] = nil end
        for k, v in pairs(def) do Cfg[k] = v end
        return false
    end
    for k, dv in pairs(def) do
        local lv = data[k]
        if lv ~= nil then
            local td, tl = type(dv), type(lv)
            if td == "table" and tl == "table" then
                if type(dv.r) == "number" then
                    def[k] = {
                        r = clamp(tonumber(lv.r) or dv.r, 0, 1),
                        g = clamp(tonumber(lv.g) or dv.g, 0, 1),
                        b = clamp(tonumber(lv.b) or dv.b, 0, 1),
                    }
                else
                    local out = {}
                    for key, ov in pairs(dv) do
                        if lv[key] ~= nil then out[key] = lv[key] == true else out[key] = ov end
                    end
                    def[k] = out
                end
            elseif td == tl then
                if td == "number" then
                    if lv == lv and lv ~= math.huge and lv ~= -math.huge then def[k] = lv end
                elseif td == "boolean" or td == "string" then
                    def[k] = lv
                end
            elseif td == "number" and tl == "string" then
                local n = tonumber(lv)
                if n and n == n then def[k] = n end
            end
        end
    end
    for k in pairs(Cfg) do Cfg[k] = nil end
    for k, v in pairs(def) do Cfg[k] = v end
    return true
end

local function applyLoadedKeys(data)
    local def = defaultKeys()
    if type(data) == "table" then
        for flag, d in pairs(def) do
            local lk = data[flag]
            if type(lk) == "table" then
                if type(lk.key) == "string" and lk.key ~= "" then d.key = lk.key end
                if lk.mode == "Hold" or lk.mode == "Toggle" then d.mode = lk.mode end
            end
        end
    end
    for k in pairs(Keys) do Keys[k] = nil end
    for k, v in pairs(def) do Keys[k] = v end
end

local function saveConfig(name)
    if not configFilesAvailable() then return false, "executor sem writefile/readfile" end
    name = cleanConfigName(name)
    ensureFolder(FOLDER)
    ensureFolder(CONFIG_DIR)
    local payload = { version = State.version, cfg = {}, keys = {} }
    for k, v in pairs(Cfg) do
        if type(v) == "table" then
            local copy = {}
            for kk, vv in pairs(v) do copy[kk] = vv end
            payload.cfg[k] = copy
        else
            payload.cfg[k] = v
        end
    end
    payload.cfg.config_name = name
    for flag, kb in pairs(Keys) do
        payload.keys[flag] = { key = kb.key, mode = kb.mode }
    end
    local ok, encoded = pcall(function() return HttpService:JSONEncode(payload) end)
    if not ok or type(encoded) ~= "string" then return false, "falha ao serializar config" end
    local path = configPath(name)
    local wok = pcall(writefileFn, path, encoded)
    if not wok then return false, "falha ao escrever " .. path end
    Cfg.config_name = name
    return true, name
end

local function loadConfig(name)
    if not configFilesAvailable() then return false, "executor sem readfile" end
    name = cleanConfigName(name)
    local path = configPath(name)
    local exists = false
    pcall(function() exists = isfileFn(path) end)
    if not exists then return false, "config '" .. name .. "' nao existe" end
    local ok, raw = pcall(readfileFn, path)
    if not ok or type(raw) ~= "string" then return false, "falha ao ler " .. path end
    local dok, data = pcall(function() return HttpService:JSONDecode(raw) end)
    if not dok or type(data) ~= "table" then return false, "json invalido em " .. name end
    applyLoadedConfig(data.cfg or data)
    applyLoadedKeys(data.keys)
    Cfg.config_name = name
    if Keys.__menu and type(Keys.__menu.key) == "string" then
        Cfg.menu_key = Keys.__menu.key
    end
    UI:ApplyAccent()
    UI:RefreshFlag("menu_key")
    if ApplyWorld then pcall(ApplyWorld) end
    if ApplyFov then pcall(ApplyFov) end
    return true
end

local function deleteConfig(name)
    if type(delfileFn) ~= "function" then return false, "executor sem delfile" end
    name = cleanConfigName(name)
    local path = configPath(name)
    local exists = false
    pcall(function() exists = isfileFn(path) end)
    if not exists then return false, "config '" .. name .. "' nao existe" end
    local ok = pcall(delfileFn, path)
    if not ok then return false, "falha ao apagar " .. path end
    return true
end

local function setAutoloadMarker(name)
    if not configFilesAvailable() then return end
    ensureFolder(FOLDER)
    pcall(writefileFn, FOLDER .. "/autoload.txt", tostring(name or ""))
end

local function readAutoloadMarker()
    if not configFilesAvailable() then return nil end
    local path = FOLDER .. "/autoload.txt"
    local exists = false
    pcall(function() exists = isfileFn(path) end)
    if not exists then return nil end
    local ok, raw = pcall(readfileFn, path)
    if ok and type(raw) == "string" and raw ~= "" then return raw end
    return nil
end

--==============================================================================
-- 23. UI ACTIONS (Settings tab buttons)
--==============================================================================
UI.Actions = UI.Actions or {}

UI.Actions.SaveConfig = function()
    local ok, res = saveConfig(Cfg.config_name)
    if ok then
        UI:Notify("Config", "Saved: " .. tostring(res), 3, Theme.success)
    else
        UI:Notify("Config", tostring(res), 4, Theme.danger)
    end
end

UI.Actions.LoadConfig = function()
    local ok, res = loadConfig(Cfg.config_name)
    if ok then
        UI:Notify("Config", "Loaded: " .. tostring(Cfg.config_name), 3, Theme.success)
    else
        UI:Notify("Config", tostring(res), 4, Theme.danger)
    end
end

UI.Actions.DeleteConfig = function()
    local ok, res = deleteConfig(Cfg.config_name)
    if ok then
        UI:Notify("Config", "Deleted: " .. tostring(cleanConfigName(Cfg.config_name)), 3, Theme.warn)
    else
        UI:Notify("Config", tostring(res), 4, Theme.danger)
    end
end

UI.Actions.ResetConfig = function()
    applyLoadedConfig(nil)
    applyLoadedKeys(nil)
    Cfg.config_name = "default"
    Cfg.menu_key = Keys.__menu and Keys.__menu.key or "RightShift"
    UI:ApplyAccent()
    UI:RefreshFlag("menu_key")
    if ApplyWorld then pcall(ApplyWorld) end
    if ApplyFov then pcall(ApplyFov) end
    UI:Notify("Config", "Reset to defaults", 3, Theme.accent)
end

UI.Actions.ExplodeMines = function()
    if type(firetouchFn) ~= "function" then
        UI:Notify("Mines", "firetouchinterest indisponivel neste executor", 4, Theme.danger)
        return
    end
    task.spawn(function()
        local root = State.root
        if not root or not isAlive() then
            UI:Notify("Mines", "sem personagem vivo", 3, Theme.warn)
            return
        end
        local count = 0
        for _, v in ipairs(Workspace:GetDescendants()) do
            if v.Name == "Trigger" and (v:FindFirstChild("TouchTransmitter") or v:FindFirstChild("TouchInterest")) then
                local P = v.Parent and v.Parent.Name or ""
                local GP = v.Parent and v.Parent.Parent and v.Parent.Parent.Name or ""
                if P == "PMN2" or P == "MON50" or string.find(GP, "Landmines") or string.find(GP, "Claymores") then
                    pcall(firetouchFn, root, v, 0)
                    pcall(firetouchFn, root, v, 1)
                    count += 1
                    task.wait(0.001)
                end
            end
        end
        UI:Notify("Mines", "Triggered " .. tostring(count) .. " mine(s)", 3, Theme.accent)
    end)
end

local function questButtonPass(forceKey, resKey, label)
    task.spawn(function()
        if not Runtime.runQuestPass then return end
        local r = Runtime.runQuestPass({ [forceKey] = true })
        if Runtime.refreshQuestSnap then pcall(Runtime.refreshQuestSnap) end
        local n = (r and r[resKey]) or 0
        UI:Notify("Quests", tostring(label) .. ": " .. tostring(n), 3, n > 0 and Theme.success or Theme.warn)
    end)
end

UI.Actions.QuestRefresh = function()
    if Runtime.refreshQuestSnap then pcall(Runtime.refreshQuestSnap) end
    if UI.UpdateQuestLog then pcall(UI.UpdateQuestLog, UI) end
    UI:Notify("Quests", "Quest state refreshed", 2, Theme.accent)
end

UI.Actions.QuestActivate = function() questButtonPass("activate", "activated", "Activated") end
UI.Actions.QuestHandover = function() questButtonPass("handover", "handed", "Handed over") end
UI.Actions.QuestComplete = function() questButtonPass("complete", "completed", "Completed") end

UI.Actions.Unload = function()
    local v = genv.VESPER
    if type(v) == "table" and type(v.Unload) == "function" then
        pcall(v.Unload)
    end
end

--==============================================================================
-- 24. UNLOAD + INIT
--==============================================================================
local function unloadVesper()
    if State.unloaded then return end
    State.unloaded = true
    State.alive = false
    pcall(restoreHooks)
    pcall(restoreFLE)
    pcall(restoreWorld)

    for settings, val in pairs(State.orig.grenadeDelay or {}) do
        pcall(function() settings.GrenadeThrowDelay = val end)
    end
    if State.fovApplied ~= nil and State.savedFov ~= nil then
        pcall(setGameFov, State.savedFov)
        State.fovApplied = nil
    end
    if State.resolverSaved and State.resolverSavedCF then
        pcall(function()
            local r = State.root or (State.char and State.char:FindFirstChild("HumanoidRootPart"))
            if r then r.CFrame = State.resolverSavedCF end
        end)
    end
    State.resolverSaved = nil
    State.resolverSavedCF = nil
    State.resolverOffset = 0
    State.autoShotHoldUntil = 0
    State.autoShotHeld = nil
    State.invData = nil
    State.questSnap = nil
    State.questLast = nil
    State.questCooldowns = nil
    State.questMod = nil
    State.locCacheAt = nil
    State.vendorPos = nil
    State.exitPos = nil

    -- springs de recuo/lean do estado da arma equipada (fora do hook o jogo nao reescreve)
    local fst = State.fpsState
    if type(fst) == "table" and type(fst.springs) == "table" then
        local sp = fst.springs
        pcall(function()
            if sp.cameraRecoil then sp.cameraRecoil.Force = 100; sp.cameraRecoil.Speed = 6 end
            if sp.recoilRot then sp.recoilRot.Force = 35; sp.recoilRot.Speed = 3 end
            if sp.recoilPos then sp.recoilPos.Force = 75; sp.recoilPos.Speed = 5 end
            if sp.leanAlpha then sp.leanAlpha.Speed = 4 end
        end)
    end

    local hum = State.hum
    local moved = State.moved or {}
    if hum then
        if moved.jumpOn then pcall(function() hum.JumpHeight = moved.jumpOrig or 7.2 end) end
        if moved.hipOn then pcall(function() hum.HipHeight = moved.hipOrig or 2 end) end
        if moved.maxAngleOn then pcall(function() hum.MaxSlopeAngle = moved.maxAngleOrig or 58 end) end
    end
    if moved.gravOn then
        pcall(function() Workspace.Gravity = State.orig.gravity or 196.2 end)
    end

    for inst, c in pairs(State.skinCache or {}) do
        pcall(function()
            if inst:IsA("SurfaceAppearance") then
                if c.parent then inst.Parent = c.parent end
            else
                inst.Color = c.color
                inst.Material = c.material
            end
        end)
    end
    State.skinCache = {}

    for _, h in pairs(State.highlights or {}) do pcall(function() h:Destroy() end) end
    State.highlights = {}
    for _, h in pairs(State.mineHL or {}) do pcall(function() h:Destroy() end) end
    State.mineHL = {}
    for _, s in pairs(State.esp or {}) do
        pcall(function()
            if s.holder then s.holder:Destroy() end
        end)
    end
    State.esp = {}

    for _, c in ipairs(State.conns or {}) do pcall(function() c:Disconnect() end) end
    State.conns = {}

    if UI and UI.ScreenGui then pcall(function() UI.ScreenGui:Destroy() end) end
    if type(genv.VESPER) == "table" then genv.VESPER = nil end
    print("[VESPER] unloaded")
end

genv.VESPER = {
    version = State.version,
    build = State.build,
    Unload = unloadVesper,
}

local function startLoops()
    -- selecao de alvo (aimbot + silent) 20 Hz
    task.spawn(function()
        while State.alive and not State.unloaded do
            pcall(Runtime.updateTargets)
            task.wait(0.05)
        end
    end)
    -- movimento + resolver 20 Hz
    task.spawn(function()
        while State.alive and not State.unloaded do
            pcall(Runtime.updateMovement)
            task.wait(0.05)
        end
    end)
    -- auto shot ~40 Hz
    task.spawn(function()
        while State.alive and not State.unloaded do
            pcall(Runtime.updateAutoShot)
            task.wait(0.025)
        end
    end)
    -- hover loot 10 Hz
    task.spawn(function()
        while State.alive and not State.unloaded do
            pcall(Runtime.updateHoverLoot)
            task.wait(0.1)
        end
    end)
    -- mundo / minas / auto fill / cache 2 Hz
    task.spawn(function()
        while State.alive and not State.unloaded do
            if not State.hooksInstalled and (State.hookTries or 0) < 12 and (not State.lastHookTry or os.clock() - State.lastHookTry > 5) then
                State.lastHookTry = os.clock()
                State.hookTries = (State.hookTries or 0) + 1
                pcall(installHooks)
            end
            if worldCacheNeeded() then
                pcall(Runtime.refreshWorldCache)
            elseif #State.aiCache > 0 or #State.vehCache > 0 then
                State.aiCache = {}
                State.vehCache = {}
            end
            pcall(ApplyWorld)
            pcall(Runtime.updateMines)
            pcall(Runtime.updateAutoFill)
            task.wait(0.5)
        end
    end)
    -- HUD (watermark, hit log, keylist, inventory viewer) 4 Hz
    task.spawn(function()
        while State.alive and not State.unloaded do
            pcall(Runtime.updateHud)
            task.wait(0.25)
        end
    end)
    -- inventario replicado dos players 1 Hz
    task.spawn(function()
        while State.alive and not State.unloaded do
            pcall(Runtime.scanPlayerInventories)
            task.wait(1)
        end
    end)
    -- quests: ativar / entregar / completar + snapshot do log
    task.spawn(function()
        while State.alive and not State.unloaded do
            pcall(Runtime.updateQuests)
            task.wait(1)
        end
    end)
    -- radar de localizacao 15 Hz
    task.spawn(function()
        while State.alive and not State.unloaded do
            pcall(Runtime.updateLocationHud)
            task.wait(0.066)
        end
    end)
    -- ESP + FOV circles (taxa configuravel; parado em 4 Hz quando nao ha nada para desenhar)
    task.spawn(function()
        while State.alive and not State.unloaded do
            pcall(Runtime.updateEsp)
            local interval = 0.25
            if espWanted() or State.fovWasOn or State.espCount > 0 or next(State.highlights) ~= nil then
                interval = 1 / clamp(tonumber(Cfg.esp_refresh) or 60, 15, 144)
            end
            task.wait(interval)
        end
    end)
    -- render: FOV (zoom/fov changer) + aimbot de camera + contador de fps
    conn(RunService.RenderStepped:Connect(function(dt)
        if not State.alive or State.unloaded then return end
        State.fpsCount = (State.fpsCount or 0) + 1
        if not State.fpsTimer then State.fpsTimer = os.clock() end
        if Cfg.zoom == true or Cfg.fov_changer == true or State.fovApplied ~= nil then
            pcall(ApplyFov)
        end
        pcall(applyResolver)
        pcall(Runtime.onRenderAimbot, dt)
    end))
end

local function initVesper()
    State.orig.grenadeDelay = State.orig.grenadeDelay or {}

    UI:Init()
    UI:BuildAll()
    UI:BuildHud()
    UI:InitInput()
    UI:ApplyAccent()

    UI.OnChange.fov_changer = function() if ApplyFov then ApplyFov() end end
    UI.OnChange.fov_val = function() if ApplyFov then ApplyFov() end end
    UI.OnChange.zoom = function() if ApplyFov then ApplyFov() end end
    UI.OnChange.zoom_val = function() if ApplyFov then ApplyFov() end end
    UI.OnChange.fireunderwater = function() patchFLE() end
    UI.OnChange.autoload = function(v)
        setAutoloadMarker(v and Cfg.config_name or "")
    end
    UI.OnChange.config_name = function()
        if Cfg.autoload == true then setAutoloadMarker(Cfg.config_name) end
    end

    installHooks()
    startLoops()

    local auto = readAutoloadMarker()
    if auto and auto ~= "" then
        local ok = loadConfig(auto)
        if ok then
            Cfg.autoload = true
            UI:RefreshAll()
        end
    end

    local total = 0
    local rep = getLocalRep()
    local status = rep and rep:FindFirstChild("Status")
    local uac = status and status:FindFirstChild("UAC")
    local reports = uac and uac:FindFirstChild("Reports")
    if reports then
        for i = 1, 4 do
            total += tonumber(reports:GetAttribute(tostring(i))) or 0
        end
    end

    UI:Notify("VESPER v" .. State.version .. " (universal)", "Loaded  |  menu: " .. tostring(Cfg.menu_key), 5, Theme.accent)
    if total > 0 then
        UI:Notify("UAC Reports", "This account has " .. tostring(total) .. " report(s)", 7, Theme.danger)
    end
    log("pronto (universal, executor: " .. executorName() .. ")")
end

initVesper()

