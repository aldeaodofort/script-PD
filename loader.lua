--[[
================================================================================
  VESPER loader  --  Project Delta  (Roblox / Luau)
--------------------------------------------------------------------------------
  No executor (Orion), depois de publicar os arquivos no GitHub:

      loadstring(game:HttpGet("https://raw.githubusercontent.com/<USER>/<REPO>/main/loader.lua"))()

  O loader baixa o vesper.lua do mesmo repo (com cache-buster) e executa.
  Para ir direto no script (sem loader):

      loadstring(game:HttpGet("https://raw.githubusercontent.com/<USER>/<REPO>/main/vesper.lua"))()

  Troque <USER> e <REPO> nos dois lugares (aqui e no vesper.lua -> cabecalho).
  O GitHub precisa servir os arquivos como texto puro (raw.githubusercontent.com).
================================================================================
]]

local BASE_URL = "https://raw.githubusercontent.com/aldeaodofort/script-PD/main"
local EXPECTED_CREATOR = 3765739 -- Project Delta

if game.CreatorId and game.CreatorId ~= EXPECTED_CREATOR then
    warn("[VESPER] loader: lugar errado (CreatorId " .. tostring(game.CreatorId) .. ")")
    return
end

local url = BASE_URL .. "/vesper.lua?ts=" .. tostring(os.time())

local ok, src = pcall(function()
    return game:HttpGet(url)
end)

if not ok then
    warn("[VESPER] loader: falha no HttpGet (" .. tostring(src) .. ")")
    return
end
if type(src) ~= "string" or #src < 1000 then
    -- 404 do GitHub vem como string curta ("404: Not Found") ou vazio
    warn("[VESPER] loader: resposta invalida do GitHub (" .. tostring(src and #src) .. " bytes). Confira <USER>/<REPO> e se o arquivo e publico.")
    return
end

local chunk, compileErr = loadstring(src, "vesper")
if not chunk then
    warn("[VESPER] loader: erro de compilacao: " .. tostring(compileErr))
    return
end

local runOk, runErr = pcall(chunk)
if not runOk then
    warn("[VESPER] loader: erro em runtime: " .. tostring(runErr))
    return
end

print("[VESPER] loader: rodando (v" .. tostring((getgenv and getgenv().VESPER and getgenv().VESPER.version) or "?") .. ")")
