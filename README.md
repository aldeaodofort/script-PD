# VESPER — Project Delta

Cheat single-file em Luau para **Project Delta** (Roblox, place `7336302630`). GUI própria em `ScreenGui` (sem ImGui) com visual escuro monocromático estilo executor (janela OLED quase preta, sidebar com badges, top bar com busca/filtro/Save, cards com header em CAPS), accent configurável (default branco), configs em JSON, loader via `loadstring`/GitHub.

```
vesper/
├── vesper.lua   # cheat completo (GUI + runtime)  5254 linhas / ~197 KB
├── loader.lua   # loader loadstring (baixa o vesper.lua do repo)
└── README.md
```

## Publicar no GitHub

O repo já é `aldeaodofort/script-PD` (branch `main`). O `loader.lua` aponta para:

```
https://raw.githubusercontent.com/aldeaodofort/script-PD/main
```

Suba `vesper.lua`, `loader.lua` e `README.md` na branch `main` do repo público. O `raw.githubusercontent.com` só serve repo **público**.

## Uso no Orion

```lua
-- com loader (recomendado: atualiza sozinho quando você der push no repo)
loadstring(game:HttpGet("https://raw.githubusercontent.com/aldeaodofort/script-PD/refs/heads/main/loader.lua"))()

-- ou direto no script
loadstring(game:HttpGet("https://raw.githubusercontent.com/aldeaodofort/script-PD/refs/heads/main/vesper.lua"))()
```

- Injete **com o jogo já carregado** (o script espera `game.Loaded`; o guard de `CreatorId` barra lugar errado).
- O menu abre visível. **RightShift** (configurável em Settings → Menu → Menu Key) mostra/esconde.
- Reinjetar o script descarrega a instância anterior sozinho (`getgenv().VESPER:Unload()`).
- Descarregar: botão **Unload VESPER** (Settings), o ícone **X** da top bar, ou `getgenv().VESPER:Unload()` — restaura hooks, FOV, gravidade, mundo, skins etc.

## Interface

- Janela 860×540 arrastável (pela top bar ou pela área do logo), escala em Settings → Interface → UI Scale.
- **Sidebar (176 px)**: logo `V` + `VESPER / PROJECT DELTA`, 9 tabs com badge monograma (Aimbot `A`, Silent `S`, Weapon `W`, Movement `M`, Visuals `V`, Camera `C`, World `O`, Loot & Misc `L`, Settings `G`) — tab ativa em pill `#202028` com badge branco e texto branco; card de usuário no rodapé (avatar `V`, `vesper v1.0.2`, `@<executor>`).
- **Top bar (52 px)**:
  - Campo de busca (`Search settings...`, prefixo `/`) — filtra os widgets por nome em todas as tabs, ao vivo.
  - Pill de filtro `All ▾` — `All` / `Enabled` (só toggles ligados) / `Keybound` (só flags com tecla atribuída). Seções sem nenhuma linha visível somem.
  - Botão branco **Save** — salva o config atual (`vesper/configs/<nome>.json`), igual a Settings → Save Config.
  - 4 botões-ícone com tooltip: `L` Load config, `R` Reset to defaults, `W` re-aplicar World, `X` Unload VESPER.
  - Keycap branco `MENU  <tecla>` — mostra a tecla atual do menu (atualiza ao trocar em Settings ou via FinishBind).
- **Strip de tab**: pill com dot + título da tab ativa (`TabTitle`) e o subtítulo ao lado (`TabSub`).
- **Seções**: cards `#101014` com borda `#16161c`, cantos 10, header em CAPS 10 px cinza (`OUTPUT`-style), corpo com linhas de 30/40 px.
- **Widgets**: switches 32×18 (trilho branco/accent + knob escuro quando on, trilho `#202028` + knob cinza quando off); sliders com valor em `Enum.Font.Code`; dropdowns e popups `#15151a` com borda `#1e1e25`; keychips em `Enum.Font.Code` que ficam brancos com texto preto quando ativos ou em binding (`...`); botões accent brancos com texto preto, danger escuro com texto vermelho claro; texto normal `#f0f0f4`, secundário `#9a9aa5`, muted `#60606c`.
- **Accent**: default branco `{0.93, 0.93, 0.96}` (Settings → Interface → Accent Color); `ApplyAccent()` propaga para switches, sliders, badges, keychips, dot da tab, watermark e círculos de FOV. Cores default de FOV/highlight/tracer acompanham o branco; `col_silent_fov` fica azul `{0.38, 0.65, 0.98}` de propósito.
- HUD: watermark em `Enum.Font.Code` (`VESPER v1.0.2  |  60 fps  |  30 ms`), keybind list e círculos de FOV/Silent FOV.

## Tabs e features

| Tab | O que tem |
|---|---|
| **Aimbot** | Aimbot (câmera, lerp), Aim Speed, FOV px + círculo + Dynamic FOV, Target Players/AI/Vehicles, Max Distance, Wall Check, Allow Wallbangs, Smart Target, Sticky Target, Aim Part (10 opções), HSR Targeting (hitbox selection resolver), Prediction (lead + drop) |
| **Silent** | Silent Aim (redireciona o CreateBullet), Hit Chance 0–100%, Silent FOV + círculo + FOV Glow + Dynamic FOV, filtros de alvo iguais ao aimbot, Aim Part, HSR Targeting, Prediction. **Manipulation**: Target Server Pos (UAC `LastVerifiedPos`), Resolver, Reverse Resolver (modo On Shot / On Toggle + amount em metros) |
| **Weapon** | No Spread, No Recoil, Recoil Override (multiplicador), No Bullet Drop, No Drag, No Sway, No Bob, Instant Equip, Instant Reload, Instant Lean, Anti Obstruction, Sprint While Shooting, Remove Aim Restrictions, Force Fire Mode, No Bolt, Insta Nade, Fire Underwater, Ignore Water, Fire Rate Override + delay, Multibullet (1–20), Instant Hit, Hit Override, Auto Fill Mags, Remove Weight, Hit Logs, Hit Tracers (cor), Hit Notifications, **Skin Changer** (cor + material no viewmodel local) |
| **Movement** | Speed (WalkSpeed/Translate/CFrame), Bhop, OmniSprint, Jump Override, No Fall Damage, No Fracture, Spiderman, Anti Drown, Gravity Override, Hip Height Override, Max Slope Override |
| **Visuals** | ESP de Players (box, nome, distância, health bar/texto, K/D, Server Pos, highlight, cores), ESP de AI (idem), Vehicle / Corpse / Container / Exit ESP, Highlight Color, Refresh Rate 15–144, Text Size, Watermark, Keybind List |
| **Camera** | Third Person + distância, FOV Changer + valor, Zoom (keybind) + valor, Viewmodel Offset X/Y/Z |
| **World** | No Fog + Fog End, No Clouds, No Bloom, Time of Day, No Grass, No Foliage, No Particles, Potato Mode (tudo + sombras) |
| **Loot & Misc** | Hover Loot, Auto Loot (tipos: Price/Barter/Weapons/Attachments/Ammo/Food/Keys/Clothing + preço mínimo), Mine Manipulation (highlight / remove / **Explode All Mines**), Auto Shot (Crosshair/FOV, delay, distância, wall check) |
| **Settings** | Config Name + Save/Load/Delete/Reset, Autoload on Inject, Menu Key, Accent Color, UI Scale, Watermark, Keybind List, Unload |

Cada toggle com keybind aceita: clique no chip → tecle a tecla → `Hold` / `Toggle` / `None` (None = sempre ativo). Keybinds padrão:

| Feature | Tecla | Modo |
|---|---|---|
| Aimbot | E | Hold |
| Resolver | R | Toggle |
| Target Server Pos | G | Toggle |
| Speed | Q | Toggle |
| Spiderman | B | Toggle |
| Third Person | V | Toggle |
| Zoom | Z | Toggle |
| Auto Shot | C | Toggle |
| Hover Loot | H | Toggle |
| Menu | RightShift | Toggle |

## Configs

`writefile/readfile` relativo à workspace do executor (Orion: `...\Orion\Workspace\`):

- `vesper/configs/<nome>.json` — todos os toggles/sliders/cores + keybinds.
- `vesper/autoload.txt` — nome do config carregado no próximo inject (ligado pelo toggle **Autoload on Inject**).
- Valores são validados no load (cores clamp 0–1, números inválidos/NaN descartados, chaves desconhecidas ignoradas).
- Sem `writefile` no executor: botões de config avisam "executor sem writefile/readfile" e o resto funciona normal.
- O botão **Save** da top bar grava o mesmo arquivo que Settings → Save Config (usa `Cfg.config_name`).

## Como funciona (mecânica)

- **Descoberta de módulos**: `getgc(true)` acha `Modules.FPS` (tem `updateClient`) e `Modules.FPS.Bullet` (tem `CreateBullet`). Se não achar no inject, tenta de novo a cada 5 s.
- **Hooks**: `__namecall`/`__newindex` no metatable de `game` (via `getrawmetatable` + `setreadonly`), `Bullet.CreateBullet`, `FPS.updateClient`, e patch de `FunctionLibraryExtension.IsCharacterUnderWater` / `GetEstimatedCameraPosition`.
- **Namecall**: `GetAttribute` (AccuracyDeviation, ProjectileDrop, Drag, MovementModifier/GearWeight, NeedsCycle, LegFracture→0), `InvokeServer` (Loot → auto loot/registro de container; FireProjectile → instant hit via `ProjectileInflict:FireServer(part, CFrame.new(0,0.2,-0.2), info, 9e9)`), `GetPivot` (ViewModel → third person/offset), `SetAttribute` (Sprinting=false vindo de `Modules.FPS` bloqueado no sprint-while-shoot), `FireServer` (Drowning → yield; ProjectileInflict → anti-ban do report do CharacterController, hit override p/ FaceHitBox, hit log, hit tracer).
- **CreateBullet**: origem = posição da câmera (± offset do resolver); silent aim redireciona o `aimPart` (`Args[4].CFrame = CFrame.new(Origin, dest)`), com hit chance, wall check, pré-diparação (lead + drop pela `MuzzleVelocity`/`ProjectileDrop` do ammo em `Args[6]`), Target Server Pos opcional; multibullet repete a chamada.
- **updateClient**: acelera tracks de animação (Equip/Reload*), zera/restaura springs (recuo, sway, lean, bob), `movementModifier`, `allowAiming`, `FireModes`, `FireRate`, `TouchWall*`, `useDebounce` (Bolt Action), `GrenadeThrowDelay`.
- **Aimbot**: seleção a 20 Hz no FOV em pixels (círculo projetado na tela), câmera lerpada em `RenderStepped` com predição.
- **ESP**: pool de Frames na `EspLayer` (sem `Drawing`), projeção topo/base do modelo, highlights via `Highlight`; atualiza a `esp_refresh` Hz.
- **Resolver**: desloca a origem do projétil (e o root do personagem) em Y — espelha o método do rathack (resolver → para baixo, reverse → para cima).
- **Movimento**: loop 20 Hz — WalkSpeed / `TranslateBy` / CFrame, bhop por `Humanoid.Jump`, nofall via `ChangeState(Landed)`, spiderman com raycast de 5 studs + estado `Climbing`, overrides de `JumpHeight`/`HipHeight`/`MaxSlopeAngle`/`Gravity` (originais restaurados ao desligar/unload).
- **World**: `Lighting.FogEnd`, `PostEffect.Enabled`, `Terrain.Clouds.Enabled`, `sethiddenproperty(Terrain,"Decoration",…)`, foliage `SpawnerZones` (MeshPart com SurfaceAppearance → Transparency 0.95), ParticleEmitters de `NoCollision.WeatherEffectArea`, `Lighting.ClockTime`, `GlobalShadows` — tudo com originais salvos e restaurados.
- **Filtro/busca da top bar**: cada widget registra a própria linha com `UI:TrackRow(row, flag, name, sec)`; `UI:ApplyFilters()` esconde linhas/seções que não batem com `UI.Query` (substring, case-insensitive) e `UI.FilterMode` (`All` / `Enabled` / `Keybound`); roda em `SetSearch`, `SetFilter`, `SelectTab`, `OnConfigChanged` (modo Enabled) e `RefreshKeys` (modo Keybound).

## Verificado vs. não verificado

**Verificado:**
- `vesper.lua` (v1.0.2, 5254 linhas) e `loader.lua` compilam com `luau-compile --binary` (exit 0, 0 erros) — Luau standalone.
- v1.0.2: corrige o crash do `UI:Init` no Orion — `TextBox` não tem evento `TextChanged` (log do Roblox 30/12 22:20: `TextChanged is not a valid member of TextBox "...TopBar.Search.SearchInput"`); a busca agora usa `GetPropertyChangedSignal("Text")`. Causa confirmada no log do jogo e reproduzida/corrigida num harness Luau local que roda `initVesper()` até o fim (`[VESPER] pronto (executor: ...)`, `RESULT: true`).
- Flags da UI ↔ runtime ↔ `defaultConfig`: 173 flags de UI batem com 173 chaves do `defaultConfig` (fora `__menu`, que vive em `Keys`); todos os `Cfg.*` lidos no runtime existem no defaultConfig; `luau-analyze` sem nenhum `TypeError`/`UnknownSymbol` (só `Unknown global` de API de executor/Roblox, esperado sem definições).
- Restyle: todos os widgets de UI registram linha para o filtro (`AddToggle`, `AddSlider`, `AddDropdown`, `AddColor`, `AddKeybind`, `AddTextbox`, `AddButton`, `AddLabel`); `Theme` sem referência antiga pendente; `TopLine`/gradiente violeta removidos; `Col fov/highlight/tracer` e `accent` default brancos.
- Semântica de hooks espelhada linha a linha do rathack (CreateBullet, updateClient, namecall GetAttribute/InvokeServer/GetPivot/FireServer/SetAttribute, __newindex, resolver, movimento, auto-loot, AddHit, tracer, mine trigger) e do código-fonte decompilado do cliente (pd_src_fps, pd_src_charcontroller, pd_InteractionFunctions, FLE).
- Correções aplicadas após leitura do fonte: `Reload` não recebe 9e9 (2º arg é enum 1/2/3/30 — o hack do rathack estava comentado); `LegFracture` retorna `0` (número), não `false`; `sprintwhileshoot` só filtra o traceback de `Modules.FPS`; `MovementModifier` etc.

**Não verificado ao vivo (falta rodar no Orion com o jogo):**
- Aparência final do restyle (espaçamento dos botões da top bar, pill da tab, chips, popup do filtro) — só confirmável vendo no Orion; precisa reinjetar o script para carregar a v1.0.2.
- Busca/filtro: `UI:ApplyFilters` funciona sobre `Visible` de `Frame` e `ScrollingFrame`; conferir se o layout com `UIListLayout` reflui como esperado e se `AutomaticSize` da strip não corta títulos longos.
- Achar `Modules.FPS`/`Bullet` via `getgc` no Orion 0.751 (nome do módulo e tabela — se o `getgc` não achar, o retry roda a cada 5 s e o log avisa).
- `Instant Reload` depender só do `AdjustSpeed(9e9)` nas tracks (server-side segue normal; o efeito exato depende do servidor do PD).
- Comportamento exato de: Fire Underwater (patch FLE), Sprint While Shooting (regex do traceback), Third Person (offset de camera), Viewmodel Offset, Skin Changer, Explode Mines (firetouchinterest), World toggles (nomes de propriedade como `Decoration`), Instant Hit e Hit Override (anti-cheat do PD pode ou não validar esses remotes — o filtro de report do CharacterController está aplicado).
- KDA (lê `Status.Journey.WipeStatistics` attrs Kills/Deaths — pode não existir em todo modo).
- Auto Fill Mags (usa `st:reload()` com p=nil, que procura magazine compatível sozinho).
- Performance com tudo ligado (ESP com pool de ~120 slots, 60 Hz default).

Nada acima esconde risco: se algo não funcionar ao vivo, o sintoma aparece no log `[VESPER]`/`warn` e o toggle correspondente pode ser desligado sem derrubar o resto.
