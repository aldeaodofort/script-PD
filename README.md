# VESPER — Project Delta + Universal

Cheat single-file em Luau para **Project Delta** (Roblox, place `7336302630`) e build **universal** para qualquer jogo Roblox. GUI própria em `ScreenGui` (sem ImGui) com visual estilo Restools/Dear ImGui custom (janela `#111215` cantos 16, sidebar com busca e ícones desenhados, cards com rows separadas por rule de 1 px, RoundSwitch, slider com trilho arredondado e grip, selector segmentado, accent em gradiente), **modo Dark/Light**, 5 presets de accent + custom, configs em JSON, loader via `loadstring`/GitHub com **seletor de build**.

```
vesper/
├── vesper.lua            # build Project Delta (GUI + runtime)  5578 linhas / 213028 bytes
├── vesper_universal.lua  # build universal (qualquer jogo)     5587 linhas / 213720 bytes
├── loader.lua            # seletor de build + loadstring (baixa a build escolhida)
└── README.md
```

## Publicar no GitHub

O repo já é `aldeaodofort/script-PD` (branch `main`). O `loader.lua` aponta para:

```
https://raw.githubusercontent.com/aldeaodofort/script-PD/main
```

Suba `vesper.lua`, `vesper_universal.lua`, `loader.lua` e `README.md` na branch `main` do repo público. O `raw.githubusercontent.com` só serve repo **público**.

## Uso no Orion

```lua
-- com loader: abre o seletor (Project Delta / Universal)
loadstring(game:HttpGet("https://raw.githubusercontent.com/aldeaodofort/script-PD/refs/heads/main/loader.lua"))()

-- pular o seletor e ir direto numa build
getgenv().VESPER_VERSION = "universal"   -- ou "delta"
loadstring(game:HttpGet("https://raw.githubusercontent.com/aldeaodofort/script-PD/refs/heads/main/loader.lua"))()

-- direto no script (sem loader)
loadstring(game:HttpGet("https://raw.githubusercontent.com/aldeaodofort/script-PD/refs/heads/main/vesper.lua"))()
loadstring(game:HttpGet("https://raw.githubusercontent.com/aldeaodofort/script-PD/refs/heads/main/vesper_universal.lua"))()
```

- **Seletor do loader**: painel `VesperLoader` (ScreenGui, `DisplayOrder 999999`, 372×226, tema escuro `#111215`) com dois botões — **Project Delta** (`vesper.lua`) e **Universal (any game)** (`vesper_universal.lua`). O recomendado ganha stroke accent + badge `RECOMMENDED`: Project Delta quando `game.CreatorId == 3765739`, Universal em qualquer outro jogo. Clicar em Project Delta fora do PD só emite `warn` e mantém o seletor aberto (não baixa nada). `getgenv().VESPER_VERSION = "delta" | "universal"` pula o seletor (one-shot: o loader limpa o valor depois de usar); valor inválido avisa e abre o seletor. Sem `PlayerGui`/seletor, cai na build da cena atual (delta no PD, universal fora).
- **Build universal** (`vesper_universal.lua`): mesma GUI/runtime, **sem a trava de CreatorId** — roda em qualquer jogo. O que depende dos módulos do Project Delta (Bullet/FPS, FLE, remotes de loot/minas) detecta a ausência e fica inerte: `installHooks` emite um `warn` único (`modulos Bullet/FPS nao encontrados ... recursos exclusivos do Project Delta ficam inertes`) e para de tentar depois de 12 tentativas (~1 min, em vez de `getgc(true)` a cada 5 s para sempre). ESP de players, aimbot de câmera, FOV circles, HUD, tema, configs e World (fog/luz/terreno) funcionam em qualquer jogo. `genv.VESPER.build == "universal"`, watermark/status mostram `universal`, logo da sidebar diz `universal build`.
- Injete **com o jogo já carregado** (o script espera `game.Loaded`; a build delta tem guard de `CreatorId` e barra lugar errado).
- O menu abre visível. **RightShift** (configurável em Settings → Menu → Menu Key) mostra/esconde.
- Reinjetar o script descarrega a instância anterior sozinho (`getgenv().VESPER:Unload()`).
- Descarregar: botão **Unload VESPER** (Settings → Misc) ou `getgenv().VESPER:Unload()` — restaura hooks, FOV, gravidade, mundo, skins etc.

## Interface

- Janela 940×600, cantos 16, arrastável (pelo header do conteúdo ou pela área do logo), escala em Settings → Interface → UI Scale.
- Redesign guiado pelas skills `ov-imgui-theme` (estrutura/tema ImGui), `image-to-imgui` (paleta e medidas extraídas das screenshots) e `roblox-ui` (limites de render do Roblox); fonte de referência: repo `iamtherealcat/Restools` (`framework/theme.hpp`, `theme.cpp`, `layout.hpp`, `rows.cpp`, `controls.cpp`). A build universal e o seletor do loader (30/12) seguiram `roblox-luau` (Instances, `loadstring`/`pcall`, `GetService`) e `roblox-ui`.
- **Paleta** (convertida de `framework/theme.hpp` do Restools): Dark = janela `#111215`, card `#141518`, track `#19181D` (rails/fields/switch off), separador `#1B1C1F`, outline `#1E1F23`, popup `#18181B`, tiles `#212025`, texto `#F8F8FA`, option `#C9C9CC`, rest `#7C7E86`, hint `#7A7C84`, entry `#8E8E94`. Light = janela `#ECEFF3`, card `#FFFFFF`, track `#EEF1F6`, separador `#E6E9EF`, outline `#D6DBE3`, texto `#14161B`, option `#343942`. Troca em Settings → Interface → **Theme** (`Dark` / `Light`); `ApplyAccent()` reaplica a paleta + accent em toda a UI via lista `UI.StaticAccent` + refreshers.
- **Accent**: 5 presets do Restools (`framework/theme.cpp AccentOf`) — `Blue` (default, Blue Neon `#195886 → #258CB7 → #1FBBE0`, ring `#29BBDC`), `Violet` (Purple Matrix), `Red` (Red Carbon), `Slate` (Light), `Dark` (purple escuro) — cada um com gradiente `left → middle → right` via `UIGradient` (botões accent, fill do slider, placa do selector, logo, barras do color picker). `Custom` usa o **Accent Color** (o picker muda o preset para `Custom` automaticamente). O preset também atualiza `Cfg.accent` (cor do middle) para o picker refletir.
- **Sidebar (216 px, mesmo fundo da janela)**:
  - Logo: glifo `V` em quadrado 30×30 com gradiente accent, `VESPER` 15 px semibold, `project delta` 10 px (na build universal: `universal build`).
  - Campo **Search** (`track`, cantos 8, ícone de lupa desenhado em Frames, keycap `/`) — `/` também foca o campo; filtra os widgets por nome ao vivo.
  - 9 tabs com **ícone desenhado em Frames** (16×16: crosshair Aimbot, barras Silent, pistola Weapon, seta Movement, olho Visuals, câmera Camera, globo World, caixa Loot & Misc, sliders Settings); tab ativa em pill `#161619` com ícone/texto brancos, inativa em `rest`.
  - Separador antes do bloco de usuário: avatar `V`, `vesper v1.1.1`, `@<executor>`, chevron desenhado.
- **Header do conteúdo (64 px)**:
  - Título da tab ativa (`TabTitle`, 20 px bold) + subtítulo (`TabSub`, 11 px) à esquerda; o header inteiro continua arrastável.
  - Direita: **selector segmentado** `All | Enabled | Keybound` (trilho `track`, placa accent deslizante, labels 10 px, como o Selector do Restools) centralizado verticalmente — seções sem nenhuma linha visível somem.
  - Nada mais no header: os antigos `Save`, keycaps `L`/`R`/`W`/`X` e o chip `MENU` saíram daqui e vivem na tab **Settings** — Configuration (Save/Load/Delete/Reset), Menu (Menu Key) e Misc (Re-apply World Settings, Unload).
- **Seções**: rótulo do grupo em CAPS 9 px `note` acima do card; card `card` com cantos 10, stroke `line`, rows com **separador de 1 px** `line` entre elas (a primeira não tem), padding vertical 4.
- **Widgets**:
  - **RoundSwitch** (toggle): disco 24 px (`track`; `mix(track, accent, 0.16)` quando on), anel accent stroke 3.4 (24 px on, 15 px off, tween 0.16 s), dot central 6 px `#33313C`/`#A8AFBB` quando off. Hit 34×34 ancorado à direita da row (`AnchorPoint (1, 0.5)`, `Position (1, -10, 0.5, 0)`) + row inteira clicável.
  - **Slider**: título + valor `Enum.Font.Code` à direita; trilho 8 px `track` com fill em gradiente accent; grip 14 px branco com anel accent stroke 2.
  - **Dropdown/ListField**: campo 116×28 `track` cantos 8 a 10 px da borda direita da row, valor 11 px + chevron desenhado; popup `list` cantos 10, opções 28 px com hover `hover` e selecionada `card`.
  - **Color**: swatch 30×26 com stroke `ring`; popup 232 px com preview, barras R/G/B (trilho `track` + fill gradiente accent), hex `RRGGBB`.
  - **Keychips** `Enum.Font.Code` 10 px, `track` cantos 7; ativo/binding = placa accent com texto branco (`...` em binding).
  - **Botões**: accent em gradiente com texto branco; normais `track` + texto `option` (hover `hover`); danger `dangerBg` + texto `dangerText` + stroke `dangerLine`.
  - **Texto**: normal `text`, secundário `option`, notas `note`, valores `option`.
- **HUD**: watermark com dot accent (`VESPER v1.1.1  |  60 fps  |  30 ms` em `Font.Code`; na build universal: `VESPER v1.1.1  universal  |  60 fps  |  30 ms`), keybind list em rows `card` com barra accent quando ativa, círculos de FOV/Silent FOV.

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
| **Settings** | Config Name + Save/Load/Delete/Reset, Autoload on Inject, Menu Key, Theme (Dark/Light), Accent Preset (Blue/Violet/Red/Slate/Dark/Custom), Accent Color, UI Scale, Watermark, Keybind List, **Misc** (status, Re-apply World Settings, Unload) |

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
- **Save Config** (Settings → Configuration) grava `vesper/configs/<Cfg.config_name>.json` (mesma pasta para as duas builds).

## Como funciona (mecânica)

- **Descoberta de módulos**: `getgc(true)` acha `Modules.FPS` (tem `updateClient`) e `Modules.FPS.Bullet` (tem `CreateBullet`). Se não achar no inject, tenta de novo a cada 5 s (na build universal: no máximo 12 tentativas, ~1 min, com um único `warn` — o resto do script segue rodando com as features de PD inertes).
- **Hooks**: `__namecall`/`__newindex` no metatable de `game` (via `getrawmetatable` + `setreadonly`), `Bullet.CreateBullet`, `FPS.updateClient`, e patch de `FunctionLibraryExtension.IsCharacterUnderWater` / `GetEstimatedCameraPosition`.
- **Namecall**: `GetAttribute` (AccuracyDeviation, ProjectileDrop, Drag, MovementModifier/GearWeight, NeedsCycle, LegFracture→0), `InvokeServer` (Loot → auto loot/registro de container; FireProjectile → instant hit via `ProjectileInflict:FireServer(part, CFrame.new(0,0.2,-0.2), info, 9e9)`), `GetPivot` (ViewModel → third person/offset), `SetAttribute` (Sprinting=false vindo de `Modules.FPS` bloqueado no sprint-while-shoot), `FireServer` (Drowning → yield; ProjectileInflict → anti-ban do report do CharacterController, hit override p/ FaceHitBox, hit log, hit tracer).
- **CreateBullet**: origem = posição da câmera (± offset do resolver); silent aim redireciona o `aimPart` (`Args[4].CFrame = CFrame.new(Origin, dest)`), com hit chance, wall check, pré-diparação (lead + drop pela `MuzzleVelocity`/`ProjectileDrop` do ammo em `Args[6]`), Target Server Pos opcional; multibullet repete a chamada.
- **updateClient**: acelera tracks de animação (Equip/Reload*), zera/restaura springs (recuo, sway, lean, bob), `movementModifier`, `allowAiming`, `FireModes`, `FireRate`, `TouchWall*`, `useDebounce` (Bolt Action), `GrenadeThrowDelay`.
- **Aimbot**: seleção a 20 Hz no FOV em pixels (círculo projetado na tela), câmera lerpada em `RenderStepped` com predição.
- **ESP**: pool de Frames na `EspLayer` (sem `Drawing`), projeção topo/base do modelo, highlights via `Highlight`; atualiza a `esp_refresh` Hz.
- **Resolver**: desloca a origem do projétil (e o root do personagem) em Y — espelha o método do rathack (resolver → para baixo, reverse → para cima).
- **Movimento**: loop 20 Hz — WalkSpeed / `TranslateBy` / CFrame, bhop por `Humanoid.Jump`, nofall via `ChangeState(Landed)`, spiderman com raycast de 5 studs + estado `Climbing`, overrides de `JumpHeight`/`HipHeight`/`MaxSlopeAngle`/`Gravity` (originais restaurados ao desligar/unload).
- **World**: `Lighting.FogEnd`, `PostEffect.Enabled`, `Terrain.Clouds.Enabled`, `sethiddenproperty(Terrain,"Decoration",…)`, foliage `SpawnerZones` (MeshPart com SurfaceAppearance → Transparency 0.95), ParticleEmitters de `NoCollision.WeatherEffectArea`, `Lighting.ClockTime`, `GlobalShadows` — tudo com originais salvos e restaurados.
- **Filtro/busca (sidebar + header)**: cada widget registra a própria linha com `UI:TrackRow(row, flag, name, sec)`; `UI:ApplyFilters()` esconde linhas/seções que não batem com `UI.Query` (substring, case-insensitive) e `UI.FilterMode` (`All` / `Enabled` / `Keybound`); roda em `SetSearch`, `SetFilter`, `SelectTab`, `OnConfigChanged` (modo Enabled) e `RefreshKeys` (modo Keybound). O controle é `UI.FilterSeg = { modes = {"All","Enabled","Keybound"}, labels = {[mode] = TextLabel}, paint() }`; `SetFilter` só troca `FilterMode` e chama `paint()` — não escreve em label nenhum (o antigo `FilterLabel` era sobra da pill e sobrescrevia o texto dos segmentos).
- **Tema**: `Theme` é a paleta ativa; `copyPalette(PAL_DARK|PAL_LIGHT)` troca os tokens; `ACCENTS[preset]` = `{left, middle, right, ring}`; `UI:ApplyAccent()` (alias `UI:ApplyTheme()`) resolve modo + preset, roda `RefreshAll()` (refreshers dos widgets), `UI.StaticAccent` (cores estáticas: cards, strokes, labels, ícones via `sk(obj, prop, token)`), reconstrói a keybind list e re-seleciona a tab. Flags novas em `defaultConfig`: `theme_mode = "Dark"`, `accent_preset = "Blue"`, `accent = {0.145, 0.549, 0.718}` (middle do Blue Neon).

## Verificado vs. não verificado

**Verificado:**
- `vesper.lua` (v1.1.1, 5578 linhas / 213028 bytes), `vesper_universal.lua` (v1.1.1 universal, 5587 linhas / 213720 bytes) e `loader.lua` (252 linhas / 9131 bytes) compilam com `luau-compile --binary` (exit 0, 0 erros) — Luau standalone; `luau-analyze` sem nenhum `TypeError`/`SyntaxError`/`UnknownSymbol`/`UnknownProperty` (só `Unknown global` de API de executor/Roblox, esperado sem definições).
- **Build universal + loader (v1.1.1, 30/12)**: `vesper_universal.lua` = cópia do `vesper.lua` com 11 mudanças (header, sem trava de CreatorId, `State.build = "universal"`, `genv.VESPER.build`, warn único de módulos ausentes, retry de hooks limitado a 12 tentativas, watermark/status/notify/log/logo `universal build`). Harness (`test_universal.ps1`): com `CreatorId = 0` (jogo qualquer) e com `CreatorId = 3765739` (PD) → `RESULT: true`, `[VESPER] pronto (universal, executor: orion-harness)`, `GENV.VESPER.build == "universal"`, `version == "1.1.1"`; o `vesper.lua` delta com `CreatorId = 0` continua barrado (`lugar errado (CreatorId 0)`, `GENV set: false`). Loader (`test_loader.ps1`): A) `VESPER_VERSION = "universal"` → baixa `vesper_universal.lua?ts=...` e carrega (`build: universal`); B) seletor no PD cria `Btn_delta`/`Btn_universal`, clique em Universal carrega; C) `VESPER_VERSION = "delta"` fora do PD → `warn` e 0 downloads; D) seletor fora do PD: clique em Delta não baixa, clique em Universal carrega; E) `VESPER_VERSION = "xyz"` avisa e abre o seletor.
- `loader.lua`: `BUILDS = { delta = { file = "vesper.lua", needsDelta = true }, universal = { file = "vesper_universal.lua", needsDelta = false } }`; `isDeltaGame()` = `game.CreatorId == 3765739`; `loadBuild(build)` baixa `BASE_URL .. "/" .. file .. "?ts=" .. os.time()`, valida `#src >= 1000`, `loadstring` + `pcall`, e loga `build` lido de `getgenv().VESPER`; `buildSelector()` monta o painel com `Instance.new` (ScreenGui → Frame 372×226 → UICorner/UIStroke → TextLabels → TextButtons com hover e `MouseButton1Click`).
- v1.1.1 (fix de layout + header limpo, a partir do print do operador no Orion): RoundSwitch agora usa `AnchorPoint = Vector2.new(1, 0.5)` + `Position = UDim2.new(1, -10, 0.5, 0)` (antes `(1, -9, 0.5, -17)` sem âncora jogava o botão 25 px pra fora da row/card e cortava na borda da janela); `btn()` tem default `BackgroundTransparency = 1`, então dropdown, swatch, keychip e botões ganharam `BackgroundTransparency = 0` (Save, campo do dropdown e chips estavam sem fundo); `SetFilter` não escreve mais em `FilterLabel` (sobra da UI antiga que sobrescrevia o texto dos segmentos — o print mostrava `Enabled | Keybound | All`); dropdown/textbox com 10 px de margem direita; header reduzido para 64 px só com título/subtítulo + selector segmentado; janela 940×600; `Re-apply World Settings` e `Unload VESPER` na seção **Misc** da tab Settings. `test_theme3.ps1` no harness: ordem `All,Enabled,Keybound`, labels íntegros após 6 `SetFilter`, `FinishBind` do menu sem `MenuChipText`, `UI.Actions.*` presentes, tema Light↔Dark + filtro — `EXTRA3 OK`, `RESULT: true` (9 tabs, 187 rows, 34 seções, 764 painters).
- v1.1.0 (redesign estilo Restools + Dark/Light): `UI:Init` → `BuildAll` → `BuildHud` → `InitInput` → `ApplyAccent` rodam até o fim no harness Luau local (`[VESPER] pronto (executor: orion-harness)`, `RESULT: true`). Testes no harness: `theme_mode Dark→Light→Dark`, `accent_preset Blue→Red→Custom` (picker), `SetFilter` All/Enabled/Keybound, `SetSearch`, `ui_scale`, `watermark`, `keybind_list`, `OnConfigChanged("aimbot")`, `SelectTab` em todas as tabs, `Notify`, `RefreshKeyList` — todos sem erro (`EXTRA OK`, `EXTRA2 OK`).
- Flags da UI ↔ runtime ↔ `defaultConfig`: 175 flags de widget batem com 175 chaves do `defaultConfig` (fora `menu_key`, cujo widget é o keybind `__menu` que vive em `Keys`); tokens `Theme.*` usados fora do bloco UI: `accent`, `danger`, `success`, `text`, `warn` (todos na paleta). Sem restos da UI antiga (`TAB_BADGE`, `Badge`, `TabPill`, `StripRow`, `FilterLabel`, `MenuChip`, `iconRow`).
- v1.0.2 (mantido): busca usa `GetPropertyChangedSignal("Text")` (TextBox não tem evento `TextChanged` — crash do `UI:Init` no Orion em 30/12 22:20).
- Semântica de hooks espelhada linha a linha do rathack (CreateBullet, updateClient, namecall GetAttribute/InvokeServer/GetPivot/FireServer/SetAttribute, __newindex, resolver, movimento, auto-loot, AddHit, tracer, mine trigger) e do código-fonte decompilado do cliente (pd_src_fps, pd_src_charcontroller, pd_InteractionFunctions, FLE).
- Correções aplicadas após leitura do fonte: `Reload` não recebe 9e9 (2º arg é enum 1/2/3/30 — o hack do rathack estava comentado); `LegFracture` retorna `0` (número), não `false`; `sprintwhileshoot` só filtra o traceback de `Modules.FPS`; `MovementModifier` etc.

**Não verificado ao vivo (falta rodar no Orion com o jogo):**
- **Seletor do loader no Orion**: o painel `VesperLoader` (posição central, 372×226, botões 64 px, hover, badge `RECOMMENDED`) e o clique — o harness só validou os handlers (criou os 2 botões e disparou `MouseButton1Click` em cada cenário); render/clique real só no Orion. O loader precisa ser pushado junto com `vesper_universal.lua` — o repo ainda não tem o arquivo universal (o loader vai dar `resposta invalida do GitHub ... 0 bytes`/404 até o push).
- **Build universal num jogo não-Project Delta real**: no harness (CreatorId = 0) o init completo rodou (`RESULT: true`), mas nenhum jogo real foi testado. Esperado: UI abre, ESP de players/aimbot de câmera/FOV/HUD/tema/configs/World funcionam; silent aim, resolver, loot, minas, FLE, skin e demais features de PD ficam inertes com um único `warn`. Features de World que dependem de `NoCollision`/`SpawnerZones` (nomes do PD) simplesmente não acham nada fora do PD.
- Aparência final do redesign (ícones desenhados em Frames das 9 tabs, anel do RoundSwitch, gradiente do fill do slider/botões accent, chevrons rotacionados, contraste do modo Light) — só confirmável vendo no Orion; precisa reinjetar o script para carregar a v1.1.1.
- Posicionamento de `UIGradient`/`Rotation` nos ícones e chevrons: geometria validada só por cálculo (harness não renderiza); ajustar offset/ângulo se algum traço ficar deslocado no Orion.
- Busca/filtro: `UI:ApplyFilters` funciona sobre `Visible` de `Frame` e `ScrollingFrame`; conferir se o layout com `UIListLayout` reflui como esperado e se o teclado `/` foca o campo (`CaptureFocus`).
- Achar `Modules.FPS`/`Bullet` via `getgc` no Orion 0.751 (nome do módulo e tabela — se o `getgc` não achar, o retry roda a cada 5 s e o log avisa).
- `Instant Reload` depender só do `AdjustSpeed(9e9)` nas tracks (server-side segue normal; o efeito exato depende do servidor do PD).
- Comportamento exato de: Fire Underwater (patch FLE), Sprint While Shooting (regex do traceback), Third Person (offset de camera), Viewmodel Offset, Skin Changer, Explode Mines (firetouchinterest), World toggles (nomes de propriedade como `Decoration`), Instant Hit e Hit Override (anti-cheat do PD pode ou não validar esses remotes — o filtro de report do CharacterController está aplicado).
- KDA (lê `Status.Journey.WipeStatistics` attrs Kills/Deaths — pode não existir em todo modo).
- Auto Fill Mags (usa `st:reload()` com p=nil, que procura magazine compatível sozinho).
- Performance com tudo ligado (ESP com pool de ~120 slots, 60 Hz default).

Nada acima esconde risco: se algo não funcionar ao vivo, o sintoma aparece no log `[VESPER]`/`warn` e o toggle correspondente pode ser desligado sem derrubar o resto.
