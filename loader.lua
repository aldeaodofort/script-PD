--[[
================================================================================
  VESPER loader  --  Project Delta / Universal  (Roblox / Luau)
--------------------------------------------------------------------------------
  No executor (Orion):

      loadstring(game:HttpGet("https://raw.githubusercontent.com/aldeaodofort/script-PD/refs/heads/main/loader.lua"))()

  O loader abre um seletor com duas builds:
      Project Delta  -> vesper.lua            (so roda no Project Delta)
      Universal      -> vesper_universal.lua  (qualquer jogo Roblox)

  Para pular o seletor e ir direto numa build:

      getgenv().VESPER_VERSION = "delta"      -- ou "universal"
      loadstring(game:HttpGet("https://raw.githubusercontent.com/aldeaodofort/script-PD/refs/heads/main/loader.lua"))()

  O GitHub precisa servir os arquivos como texto puro (raw.githubusercontent.com).
================================================================================
]]

local BASE_URL = "https://raw.githubusercontent.com/aldeaodofort/script-PD/main"
local EXPECTED_CREATOR = 3765739 -- Project Delta
local ACCENT = Color3.fromRGB(37, 140, 183)

local BUILDS = {
    delta = {
        id = "delta",
        title = "Project Delta",
        desc = "vesper.lua  |  so roda no Project Delta",
        file = "vesper.lua",
        needsDelta = true,
    },
    universal = {
        id = "universal",
        title = "Universal (any game)",
        desc = "vesper_universal.lua  |  roda em qualquer jogo",
        file = "vesper_universal.lua",
        needsDelta = false,
    },
}
local BUILD_ORDER = { "delta", "universal" }

local function isDeltaGame()
    return game.CreatorId == EXPECTED_CREATOR
end

local function loadBuild(build)
    local url = BASE_URL .. "/" .. build.file .. "?ts=" .. tostring(os.time())
    local ok, src = pcall(function()
        return game:HttpGet(url)
    end)
    if not ok then
        warn("[VESPER] loader: falha no HttpGet (" .. tostring(src) .. ")")
        return false
    end
    if type(src) ~= "string" or #src < 1000 then
        -- 404 do GitHub vem como string curta ("404: Not Found") ou vazio
        warn("[VESPER] loader: resposta invalida do GitHub para " .. build.file .. " (" .. tostring(src and #src) .. " bytes). Confira o repo e se o arquivo e publico.")
        return false
    end
    local chunk, compileErr = loadstring(src, build.file)
    if not chunk then
        warn("[VESPER] loader: erro de compilacao em " .. build.file .. ": " .. tostring(compileErr))
        return false
    end
    local runOk, runErr = pcall(chunk)
    if not runOk then
        warn("[VESPER] loader: erro em runtime (" .. build.id .. "): " .. tostring(runErr))
        return false
    end
    local gv = (getgenv and getgenv()) or {}
    local v = type(gv.VESPER) == "table" and gv.VESPER or {}
    local suffix = ""
    if v.build then suffix = ", build: " .. tostring(v.build) end
    print("[VESPER] loader: " .. build.id .. " rodando (v" .. tostring(v.version or "?") .. suffix .. ")")
    return true
end

local function buildSelector()
    local Players = game:GetService("Players")
    local player = Players and Players.LocalPlayer
    if not player then return nil end
    local playerGui = player:FindFirstChild("PlayerGui") or player:WaitForChild("PlayerGui", 5)
    if not playerGui then return nil end

    local deltaHere = isDeltaGame()
    local recommendedId = deltaHere and "delta" or "universal"

    local gui = Instance.new("ScreenGui")
    gui.Name = "VesperLoader"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 999999

    local frame = Instance.new("Frame")
    frame.Name = "Panel"
    frame.AnchorPoint = Vector2.new(0.5, 0.5)
    frame.Position = UDim2.new(0.5, 0, 0.5, 0)
    frame.Size = UDim2.fromOffset(372, 226)
    frame.BackgroundColor3 = Color3.fromRGB(17, 18, 21)
    frame.BorderSizePixel = 0
    frame.Parent = gui
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 14)
    corner.Parent = frame
    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(42, 44, 51)
    stroke.Thickness = 1
    stroke.Parent = frame

    local title = Instance.new("TextLabel")
    title.Name = "Title"
    title.Text = "VESPER"
    title.Font = Enum.Font.GothamBold
    title.TextSize = 22
    title.TextColor3 = Color3.fromRGB(248, 248, 250)
    title.BackgroundTransparency = 1
    title.Position = UDim2.fromOffset(20, 16)
    title.Size = UDim2.new(1, -40, 0, 26)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = frame

    local sub = Instance.new("TextLabel")
    sub.Name = "Sub"
    sub.Text = "Select build  |  " .. (deltaHere and "Project Delta detected" or "current game is not Project Delta")
    sub.Font = Enum.Font.Gotham
    sub.TextSize = 11
    sub.TextColor3 = Color3.fromRGB(122, 124, 132)
    sub.BackgroundTransparency = 1
    sub.Position = UDim2.fromOffset(20, 42)
    sub.Size = UDim2.new(1, -40, 0, 16)
    sub.TextXAlignment = Enum.TextXAlignment.Left
    sub.Parent = frame

    local function choose(build)
        if build.needsDelta and not isDeltaGame() then
            warn("[VESPER] loader: a build Project Delta so roda no Project Delta. Use a universal.")
            return
        end
        gui:Destroy()
        loadBuild(build)
    end

    local function makeButton(build, index, recommended)
        local b = Instance.new("TextButton")
        b.Name = "Btn_" .. build.id
        b.Text = ""
        b.AutoButtonColor = false
        b.BackgroundColor3 = Color3.fromRGB(25, 24, 29)
        b.BorderSizePixel = 0
        b.Position = UDim2.fromOffset(20, 68 + (index - 1) * 74)
        b.Size = UDim2.new(1, -40, 0, 64)
        b.Parent = frame
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, 10)
        c.Parent = b
        local s = Instance.new("UIStroke")
        s.Color = recommended and ACCENT or Color3.fromRGB(42, 44, 51)
        s.Thickness = 1
        s.Parent = b

        local bt = Instance.new("TextLabel")
        bt.Name = "Label"
        bt.Text = build.title
        bt.Font = Enum.Font.GothamMedium
        bt.TextSize = 14
        bt.TextColor3 = Color3.fromRGB(248, 248, 250)
        bt.BackgroundTransparency = 1
        bt.Position = UDim2.fromOffset(14, 10)
        bt.Size = UDim2.new(1, -28, 0, 20)
        bt.TextXAlignment = Enum.TextXAlignment.Left
        bt.Parent = b

        local bd = Instance.new("TextLabel")
        bd.Name = "Desc"
        bd.Text = build.desc
        bd.Font = Enum.Font.Gotham
        bd.TextSize = 11
        bd.TextColor3 = Color3.fromRGB(122, 124, 132)
        bd.BackgroundTransparency = 1
        bd.Position = UDim2.fromOffset(14, 32)
        bd.Size = UDim2.new(1, -28, 0, 16)
        bd.TextXAlignment = Enum.TextXAlignment.Left
        bd.Parent = b

        if recommended then
            local badge = Instance.new("TextLabel")
            badge.Name = "Badge"
            badge.Text = "RECOMMENDED"
            badge.Font = Enum.Font.GothamBold
            badge.TextSize = 9
            badge.TextColor3 = ACCENT
            badge.BackgroundTransparency = 1
            badge.AnchorPoint = Vector2.new(1, 0)
            badge.Position = UDim2.new(1, -14, 0, 10)
            badge.Size = UDim2.fromOffset(96, 16)
            badge.TextXAlignment = Enum.TextXAlignment.Right
            badge.Parent = b
        end

        b.MouseEnter:Connect(function()
            b.BackgroundColor3 = Color3.fromRGB(33, 32, 37)
        end)
        b.MouseLeave:Connect(function()
            b.BackgroundColor3 = Color3.fromRGB(25, 24, 29)
        end)
        b.MouseButton1Click:Connect(function()
            choose(build)
        end)
        return b
    end

    for i, id in ipairs(BUILD_ORDER) do
        makeButton(BUILDS[id], i, id == recommendedId)
    end

    gui.Parent = playerGui
    return gui
end

local function main()
    local genv = (getgenv and getgenv()) or _G
    local forced = genv.VESPER_VERSION
    if type(forced) == "string" then
        local key = string.lower(forced)
        local build = BUILDS[key]
        if build then
            genv.VESPER_VERSION = nil -- one-shot: a proxima execucao volta ao seletor
            if build.needsDelta and not isDeltaGame() then
                warn("[VESPER] loader: a build Project Delta so roda no Project Delta (CreatorId " .. tostring(game.CreatorId) .. "). Use a universal.")
                return
            end
            loadBuild(build)
            return
        end
        warn("[VESPER] loader: VESPER_VERSION invalido (" .. tostring(forced) .. "), use \"delta\" ou \"universal\"")
    end

    local gui = nil
    local ok, err = pcall(function()
        gui = buildSelector()
    end)
    if not ok or not gui then
        -- sem PlayerGui/seletor: cai na build da cena atual
        local fallback = isDeltaGame() and BUILDS.delta or BUILDS.universal
        warn("[VESPER] loader: seletor indisponivel (" .. tostring(err or "sem PlayerGui") .. "); carregando " .. fallback.id)
        loadBuild(fallback)
    end
end

main()
