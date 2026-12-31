# VESPER — Project Delta + Universal

Cheat single-file em Luau para **Project Delta** (Roblox, place `7336302630`) e build **universal** para qualquer jogo Roblox. GUI própria em `ScreenGui` (sem ImGui) com visual estilo **Reztools** (tema claro paper/branco default: shell `#E3E3E3`, painel `#F0F0F0`, cards `#FEFEFE`, switch 32×19 slate `#4D5261`/off `#DADADA`, slider com régua de ticks, accent azul `#386BF2`), **modo Light/Dark**, 5 presets de accent + custom, configs em JSON, loader via `loadstring`/GitHub com **seletor de build**.

```
vesper/
├── vesper.lua            # build Project Delta (GUI + runtime)  6018 linhas / 233418 bytes  (v1.1.3)
├── vesper_universal.lua  # build universal (qualquer jogo)     6156 linhas / 240603 bytes  (v1.1.4)
├── loader.lua            # seletor de build + loadstring (baixa a build escolhida)
└── README.md
```

### Novidades v1.1.3 (delta) / v1.1.4 (universal)

- **ESP de loot dos players** (`Visuals → Loot & Keys`): Loot ESP + Loot Name / Distance / Price / Dropped By, Max Distance e cor. Lê `Workspace.DroppedItems` (modelos sem Humanoid): `ObjectValue` → `ItemProperties`, CallSign + `xN` (StackSize/Amount), `DroppedBy`, preço por `ItemsList.<nome>.ItemProperties.Price` (fallback Key 10 000 / Keycard 50 000, e atributo `Price`). Preço sai como `"12m  $1,200"` na linha de distância. Modelos com Humanoid (corpos) ficam de fora — o ESP de corpses já cobre.
- **ESP de chaves**: Keys ESP + Dropped Keys (mesma varredura, filtro `ItemType` Key/Keycard ou nome com "key", cor própria), Key Doors (Models com atributo `KeyDoor` — valor é o nome do item-chave, `pd_InteractionFunctions L1975`; cache 2 Hz em `State.keyDoors`, label `KeyDoor: <chave>`), Key Name / Distance / Max Distance, cores separadas para chave e porta.
- **Resolver corrigido e customizável**: mesmo método do rathack (`L8910-8990`/`L8181-8210`) — ao ativar salva `State.resolverSavedCF`, fixa `root.CFrame = saved + eixo*amount` a cada frame (RenderStepped + 20 Hz) e restaura o CFrame salvo + `FallingDown` ao desligar. `resolver_axis` (Y/X/Z, default Y), `resolver_body` (pina o corpo; On Shot só com mouse1) e `resolver_origin` (offset da origem do projétil no eixo). Reverse Resolver sobe (+amount), normal desce (−amount). Antes o offset era relativo e não segurava o corpo; agora congela no ponto salvo de propósito, como no rathack.
- **Fog consertado**: `ApplyWorld` re-escaneia `Lighting:GetChildren()` a cada passada (`State.world.atmoOrig`) porque o PD recria/troca o `Atmosphere` ao mudar o clima — o snapshot único deixava as instâncias novas sem controle. `No Fog` zera `Density`; novo `Fog Override` escreve `Atmosphere.Density` (`fog_density` 0–1) e `Lighting.FogStart` (`fog_start`), salvando/restaurando `FogStart`/`FogEnd` originais. `nofog` tem prioridade sobre `fog_override`.
- **Time changer consertado**: o PD lê `Lighting.WeatherStatus.MinutesAfterMidnight` (FLE ClockTime L109-115), então só `ClockTime` não segurava a hora — agora escreve `ClockTime` (`v % 24`) **e** `MinutesAfterMidnight.Value = ct*60`, com restore dos dois. Botões de preset: Dawn 06:00, Noon 12:00, Dusk 18:00, Night 00:00.
- **Triggerbot (Auto Shot) reescrito**: modos `Crosshair` (mouse.Target), `Center` (raycast do centro do viewport via `Camera:ViewportPointToRay`) e `FOV` (alvo do silent). Filtros `Target Players` / `Target AI` (via `Players:GetPlayerFromCharacter` / `AiNameSet`), distância, Health > 0 e Wall Check. O tiro usa o caminho real: `hookUpdateClient` força `st.MouseHeld = true` antes do `FPS:updateClient` rodar (o jogo só chama `useTypes[...]` com `MouseHeld` true, `pd_src_fps L2668-2676`) e solta quando `autoShotHoldUntil` vence; `mouse1press/release` continuam como fallback. Delay default 0.15 s vira o tempo de segurar o gatilho (semi-auto zera `MouseHeld` sozinho após cada tiro).
- **Auto Loot**: `resolveContainerInventory` procura `Inventory` direto, dentro do `ObjectValue` (`Collectable: objectValue:FindFirstChild("Inventory")`) ou descendente Folder/Configuration antes de desistir; `QuickMove:FireServer(slot, inv)` como o rathack (L8773).
- **Menu estilo Reztools** (ver seção Interface).
- **Defaults "tudo no talo"** (HvH): quase todo toggle nasce true (aimbot, silent, resolver, weapon mods, movement, ESPs, nofog/nograss/etc., hoverloot, autoloot, auto shot); falsos: reverse_resolver, skinchanger, recoil_override, gravity/hipheight/vm_offset/overrides, fog_override, tod, potato, mine_remove, autoload. Keybinds continuam valendo: feature com chip `Hold`/`Toggle` só ativa depois da tecla (`kbActive`).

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
- **Build universal** (`vesper_universal.lua`, v1.1.3): mesma GUI/runtime, **sem a trava de CreatorId** — roda em qualquer jogo. O que depende dos módulos do Project Delta (Bullet/FPS, FLE, remotes de loot/minas) detecta a ausência e fica inerte: `installHooks` confere `ReplicatedStorage.Modules` (com `FPS` ou `FunctionLibraryExtension`) antes de qualquer `getgc(true)` — sem a pasta emite um `warn` único (`modulos Bullet/FPS nao encontrados (sem pasta Modules) ... recursos exclusivos do Project Delta ficam inertes`) e marca `State.hookTries = 12` (não insiste; no PD o retry segue o do delta, até 12 tentativas a cada 5 s). ESP de players, aimbot de câmera, FOV circles, HUD, tema, configs e World (fog/luz/terreno) funcionam em qualquer jogo. `genv.VESPER.build == "universal"`, watermark/status mostram `universal`, logo da sidebar diz `universal build`. Otimizações da v1.1.2 na seção abaixo.
- Injete **com o jogo já carregado** (o script espera `game.Loaded`; a build delta tem guard de `CreatorId` e barra lugar errado).
- O menu abre visível. **RightShift** (configurável em Settings → Menu → Menu Key) mostra/esconde.
- Reinjetar o script descarrega a instância anterior sozinho (`getgenv().VESPER:Unload()`).
- Descarregar: botão **Unload VESPER** (Settings → Misc) ou `getgenv().VESPER:Unload()` — restaura hooks, FOV, gravidade, mundo, skins etc.

### Build universal — otimizações (v1.1.2)

O universal roda em qualquer jogo; fora do Project Delta (pasta `ReplicatedStorage.Modules` ausente) evita todo trabalho que só serviria no PD. `local IS_DELTA = game.CreatorId == 3765739` (só atalhos/paridade com o PD, nunca barra a execução) e `State.isDelta` expõe isso.

- **Hooks / getgc**: `hasDeltaModules()` (`ReplicatedStorage.Modules` com `FPS` ou `FunctionLibraryExtension`) antes do `getgc(true)` em `findModules` e `installHooks`. Sem a pasta: 1 `warn`, `State.hookTries = 12`, **0 chamadas de `getgc`** (antes: 12 varreduras completas, 1 a cada 5 s). No PD o comportamento é o do delta.
- **Seleção de alvo**: `updateTargets` sai antes de `isAlive`/`screenCenter`/`collectCandidates` quando `Cfg.aimbot` (com keybind ativa) e `Cfg.silent`/autoshot FOV estão desligados; com aimbot + silent ligados, coleta os candidatos **uma vez** no maior `maxdist` (cada `selectTarget` filtra o próprio raio).
- **Aimbot**: `onRenderAimbot` confere `Cfg.aimbot` + `kbActive("aimbot")` antes de `isAlive()`.
- **Auto Shot**: `on("autoshot")` antes de `isAlive()`/`Camera`.
- **Movimento/resolver**: `updateMovement` sai cedo quando nenhuma opção de movimento/resolver está ligada e não há estado pendente de restore (`moved.maxAngleOn/jumpOn/hipOn/gravOn`, `State.resolverSaved`).
- **ESP**: `espWanted()` (6 ESPs + FOV circles) + `State.fovWasOn` + `State.espCount` + `State.highlights` vazios → `updateEsp` retorna sem tocar em nada, e o loop do ESP cai para 4 Hz quando não há nada para desenhar (volta a `esp_refresh` Hz quando há). As tabelas `items`/`wantedHL` são reaproveitadas via `table.clear` (`State.espItems`/`State.espWanted`) em vez de 2 alocações por tick.
- **FOV circles**: `updateFovCircles` guarda o último desenho em `State.fovDraw` (visível, raio, centro, cor, glow) e só escreve `Visible/Position/Size/Color` quando algo muda; esconde 1× ao desligar.
- **World**: `ApplyWorld` sai cedo (só chamando `patchFLE()` para manter o patch de `GetEstimatedCameraPosition`) quando nenhum toggle de World está ligado e nada foi aplicado; `State.worldDirty` garante 1 passada de restauração ao desligar.
- **Cache de IA/veículos**: `refreshWorldCache` (`Workspace.AiZones`/`Vehicles`) só roda quando `esp_ai`/`esp_vehicles` ou aimbot/silent de IA/veículo estão ligados (`worldCacheNeeded()`); senão os caches são limpos.
- **Minas**: fora do PD, `updateMines` faz backoff exponencial em scans vazios de `collectMines` (`Workspace:GetDescendants()`): 0.5 → 1 → 2 → 4 → 8 s (`State.mineMiss`/`State.mineNextScan`); achou mina, volta a escanear todo tick. No PD sem backoff.
- **HUD**: `Runtime.updateSkin` só roda se `Cfg.skinchanger` ou `State.skinCache` não vazio.
- **Render**: `ApplyFov` só roda no `RenderStepped` se `Cfg.zoom`, `Cfg.fov_changer` ou `State.fovApplied ~= nil` (restore).

### Fixes de runtime (universal v1.1.3 / delta v1.1.2 — 30/12)

> Superado na v1.1.3/1.1.4: o resolver voltou a **pinar** o root em `SavedCF + offset` (método rathack), agora com `resolver_axis`/`resolver_body`/`resolver_origin`; o fog usa re-scan de `Atmosphere`; o time changer também escreve `WeatherStatus.MinutesAfterMidnight`. O texto abaixo fica como histórico.

Mesmos 3 fixes nos dois builds (`vesper.lua` e `vesper_universal.lua`):

- **Resolver não trava mais o personagem**: `applyResolver` desloca o root em Y relativo ao CFrame **atual** (`root.CFrame + Vector3.new(0, delta, 0)`) e só escreve quando o deslocamento muda; `State.resolverOffset` guarda o offset aplicado e `State.resolverSaved` vira flag booleana (continua no early-out de `updateMovement`). Antes o root era reescrito todo tick para `resolverSaved + offset` (CFrame salvo), o que congelava a caminhada. Ao desligar (ou em `unloadVesper`) o offset é zerado sem teleportar.
- **No Fog pega de verdade**: além do `Lighting.FogEnd`, `ApplyWorld` agora salva/restaura `Atmosphere.Density` de todo `Atmosphere` filho de `Lighting` (o PD usa Atmosphere; o FogEnd legado sozinho não limpa a névoa). `Cfg.nofog` ou `potato` zera `Density`; desligar (ou `restoreWorld`) devolve o valor salvo em `State.world.atmo`.
- **ESP não some mais olhando para o alvo**: a projeção do ESP (caixa e dot) e a seleção de alvo do aimbot/silent não exigem mais o `onScreen` do `WorldToViewportPoint` — com o alvo perto/na borda, topo ou pés saem do viewport, `onScreen` virava false e o ESP sumia. Agora só exige `Z > 0` (na frente da câmera).

## Interface

- Janela 940×600, cantos 16, arrastável (pelo header do conteúdo ou pela área do logo), escala em Settings → Interface → UI Scale.
- Redesign guiado pelas skills `ov-imgui-theme` (estrutura/tema ImGui), `image-to-imgui` (paleta e medidas extraídas das screenshots) e `roblox-ui` (limites de render do Roblox); fonte de referência: repo `iamtherealcat/Restools` (`framework/theme.hpp`, `theme.cpp`, `layout.hpp`, `rows.cpp`, `controls.cpp`). A build universal e o seletor do loader (30/12) seguiram `roblox-luau` (Instances, `loadstring`/`pcall`, `GetService`) e `roblox-ui`.
- **Paleta estilo Reztools** (`menu.cpp`): Light (default) = shell/sidebar `#E3E3E3`, painel de conteúdo `#F0F0F0`, cards/paper `#FEFEFE`, wash (hover/rails) `#EEEEEE`, ink `#1B1B1D`, muted `#525359`, switch off `#DADADA`, switch on slate `#4D5261`, sucesso `#1BA376`, azul `#386BF2`. Dark = janela `#111215`, card `#141518`, track `#19181D`, texto `#F8F8FA`, slate `#4D5261`, swOff `#3A3844`. Troca em Settings → Interface → **Theme** (`Light` / `Dark`); `ApplyAccent()` reaplica a paleta + accent em toda a UI via lista `UI.StaticAccent` + refreshers.
- **Accent**: `Blue` (default) = azul Reztools `#324CC3 → #386BF2 → #5082FF`, ring `#386BF2`; `Violet`, `Red`, `Slate`, `Dark` seguem a mesma estrutura `{left, mid, right, ring}`; `Custom` usa o **Accent Color** (o picker muda o preset para `Custom` automaticamente).
- **Layout Reztools**: janela shell `Theme.window`; **sidebar** `Theme.sidebar` (227 no Light) com nav; **content** é um painel interno `Theme.panel` (240) com cantos 12, margem 4 px lateral e 5 px vertical sobre o shell (`Size (1, -SBW-8, 1, -10)`, `Position (0, SBW+4, 0, 5)`).
- **Sidebar (216 px)**:
  - Logo: glifo `V` em quadrado 30×30 com gradiente accent, `VESPER` 15 px semibold, `project delta` 10 px (na build universal: `universal build`).
  - Campo **Search** (`track`, cantos 8, ícone de lupa desenhado em Frames, keycap `/`) — `/` também foca o campo; filtra os widgets por nome ao vivo.
  - 9 tabs com **ícone desenhado em Frames** (16×16: crosshair Aimbot, barras Silent, pistola Weapon, seta Movement, olho Visuals, câmera Camera, globo World, caixa Loot & Misc, sliders Settings); nav ativa = card paper `Theme.card` com texto `Theme.text`; hover = bloco `Theme.over` (wash 238); inativa = transparente em `rest`.
  - Separador antes do bloco de usuário: avatar `V`, `vesper v1.1.3` (universal: `v1.1.4`), `@<executor>`, chevron desenhado.
- **Header do conteúdo (64 px)**:
  - Título da tab ativa (`TabTitle`, 20 px bold) + subtítulo (`TabSub`, 11 px) à esquerda; o header inteiro continua arrastável.
  - Direita: **selector segmentado** `All | Enabled | Keybound` (trilho `track`, placa accent deslizante, labels 10 px, como o Selector do Restools) centralizado verticalmente — seções sem nenhuma linha visível somem.
  - Nada mais no header: os antigos `Save`, keycaps `L`/`R`/`W`/`X` e o chip `MENU` saíram daqui e vivem na tab **Settings** — Configuration (Save/Load/Delete/Reset), Menu (Menu Key) e Misc (Re-apply World Settings, Unload).
- **Seções**: rótulo do grupo em CAPS 9 px `note` acima do card; card `card` com cantos 10, stroke `line`, rows com **separador de 1 px** `line` entre elas (a primeira não tem), padding vertical 4.
- **Widgets**:
  - **Switch** (toggle, Reztools): trilho 32×19 cantos 10 ancorado à direita (`Position (1, -12, 0.5, 0)`), on = slate `#4D5261`, off = `#DADADA`; thumb branco 15 px desliza x 9.5 → 22.5 em tween 0.14 s. Row inteira clicável.
  - **Slider**: título + valor `Enum.Font.Code` à direita; trilho 8 px `track` com fill em gradiente accent; grip 14 px branco com anel accent stroke 2; **régua** de 41 ticks abaixo do rail (`Theme.ring`, tick de 5 passos maior) com tick accent de 2×6 seguindo o valor.
  - **Dropdown/ListField**: campo 116×28 `track` cantos 8 a 10 px da borda direita da row, valor 11 px + chevron desenhado; popup `list` cantos 10, opções 28 px com hover `hover` e selecionada `card`.
  - **Color**: swatch 30×26 com stroke `ring`; popup 232 px com preview, barras R/G/B (trilho `track` + fill gradiente accent), hex `RRGGBB`.
  - **Keychips** `Enum.Font.Code` 10 px, `track` cantos 7; ativo/binding = placa accent com texto branco (`...` em binding).
  - **Botões**: accent em gradiente com texto branco; normais `track` + texto `option` (hover `hover`); danger `dangerBg` + texto `dangerText` + stroke `dangerLine`.
  - **Texto**: normal `text`, secundário `option`, notas `note`, valores `option`.
- **HUD**: watermark com dot accent (`VESPER v1.1.3  |  60 fps  |  30 ms` em `Font.Code`; na build universal: `VESPER v1.1.4  universal  |  60 fps  |  30 ms`), keybind list em rows `card` com barra accent quando ativa, círculos de FOV/Silent FOV.

## Tabs e features

| Tab | O que tem |
|---|---|
| **Aimbot** | Aimbot (câmera, lerp), Aim Speed, FOV px + círculo + Dynamic FOV, Target Players/AI/Vehicles, Max Distance, Wall Check, Allow Wallbangs, Smart Target, Sticky Target, Aim Part (10 opções), HSR Targeting (hitbox selection resolver), Prediction (lead + drop) |
| **Silent** | Silent Aim (redireciona o CreateBullet), Hit Chance 0–100%, Silent FOV + círculo + FOV Glow + Dynamic FOV, filtros de alvo iguais ao aimbot, Aim Part, HSR Targeting, Prediction. **Manipulation**: Target Server Pos (UAC `LastVerifiedPos`), Resolver + Resolver Axis (Y/X/Z), Resolver Body, Resolver Origin, Reverse Resolver (modo On Shot / On Toggle + amount em metros) |
| **Weapon** | No Spread, No Recoil, Recoil Override (multiplicador), No Bullet Drop, No Drag, No Sway, No Bob, Instant Equip, Instant Reload, Instant Lean, Anti Obstruction, Sprint While Shooting, Remove Aim Restrictions, Force Fire Mode, No Bolt, Insta Nade, Fire Underwater, Ignore Water, Fire Rate Override + delay, Multibullet (1–20), Instant Hit, Hit Override, Auto Fill Mags, Remove Weight, Hit Logs, Hit Tracers (cor), Hit Notifications, **Skin Changer** (cor + material no viewmodel local) |
| **Movement** | Speed (WalkSpeed/Translate/CFrame), Bhop, OmniSprint, Jump Override, No Fall Damage, No Fracture, Spiderman, Anti Drown, Gravity Override, Hip Height Override, Max Slope Override |
| **Visuals** | ESP de Players (box, nome, distância, health bar/texto, K/D, Server Pos, highlight, cores), ESP de AI (idem), Vehicle / Corpse / Container / Exit ESP, **Loot & Keys** (Loot ESP, Loot Name/Distance/Price/Dropped By/Max Distance/Color; Keys ESP, Dropped Keys, Key Doors, Key Name, Key Distance, Keys Max Distance, Key Color, Key Door Color), Highlight Color, Refresh Rate 15–144, Text Size, Watermark, Keybind List |
| **Camera** | Third Person + distância, FOV Changer + valor, Zoom (keybind) + valor, Viewmodel Offset X/Y/Z |
| **World** | No Fog + Fog End, Fog Override + Fog Density (0–1) + Fog Start, No Clouds, No Bloom, No Grass, No Foliage, No Particles, Time of Day + Clock Time + presets Dawn 06:00 / Noon 12:00 / Dusk 18:00 / Night 00:00, Potato Mode (tudo + sombras) |
| **Loot & Misc** | Hover Loot, Auto Loot (tipos: Price/Barter/Weapons/Attachments/Ammo/Food/Keys/Clothing + preço mínimo), Mine Manipulation (highlight / remove / **Explode All Mines**), Auto Shot (Crosshair/Center/FOV, Target Players, Target AI, Delay = hold por tiro, Max Distance, Wall Check) |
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

- **Descoberta de módulos**: `getgc(true)` acha `Modules.FPS` (tem `updateClient`) e `Modules.FPS.Bullet` (tem `CreateBullet`). Se não achar no inject, tenta de novo a cada 5 s (na build universal: antes do `getgc` confere `ReplicatedStorage.Modules`; sem a pasta, um único `warn` e `State.hookTries = 12` — não roda `getgc` nenhuma vez; com a pasta e sem achar os módulos, até 12 tentativas como no delta — o resto do script segue rodando com as features de PD inertes).
- **Hooks**: `__namecall`/`__newindex` no metatable de `game` (via `getrawmetatable` + `setreadonly`), `Bullet.CreateBullet`, `FPS.updateClient`, e patch de `FunctionLibraryExtension.IsCharacterUnderWater` / `GetEstimatedCameraPosition`.
- **Namecall**: `GetAttribute` (AccuracyDeviation, ProjectileDrop, Drag, MovementModifier/GearWeight, NeedsCycle, LegFracture→0), `InvokeServer` (Loot → auto loot/registro de container; FireProjectile → instant hit via `ProjectileInflict:FireServer(part, CFrame.new(0,0.2,-0.2), info, 9e9)`), `GetPivot` (ViewModel → third person/offset), `SetAttribute` (Sprinting=false vindo de `Modules.FPS` bloqueado no sprint-while-shoot), `FireServer` (Drowning → yield; ProjectileInflict → anti-ban do report do CharacterController, hit override p/ FaceHitBox, hit log, hit tracer).
- **CreateBullet**: origem = posição da câmera com offset do resolver no eixo escolhido (`Origin - resolverAxisVec(amount)` quando `resolver_origin`); silent aim redireciona o `aimPart` (`Args[4].CFrame = CFrame.new(Origin, dest)`), com hit chance, wall check, pré-diparação (lead + drop pela `MuzzleVelocity`/`ProjectileDrop` do ammo em `Args[6]`), Target Server Pos opcional; multibullet repete a chamada.
- **updateClient**: acelera tracks de animação (Equip/Reload*), zera/restaura springs (recuo, sway, lean, bob), `movementModifier`, `allowAiming`, `FireModes`, `FireRate`, `TouchWall*`, `useDebounce` (Bolt Action), `GrenadeThrowDelay`. **Triggerbot**: antes do jogo rodar, se `os.clock() < State.autoShotHoldUntil` força `st.MouseHeld = true` e, quando o hold vence, devolve `false` — é o que faz o `FPS:updateClient` chamar `useTypes[useModuleName]` (`pd_src_fps L2668-2676`), sem depender de `mouse1press`.
- **Aimbot**: seleção a 20 Hz no FOV em pixels (círculo projetado na tela), câmera lerpada em `RenderStepped` com predição.
- **ESP**: pool de Frames na `EspLayer` (sem `Drawing`), projeção topo/base do modelo, highlights via `Highlight`; atualiza a `esp_refresh` Hz. Loot/chaves/portas entram como itens `simple` (dot + nome + distância/preço); `readDroppedItem` lê `ObjectValue`/`ItemProperties` e atributos; `findLootPosition` pega PrimaryPart/HRP/Head/descendente.
- **Resolver**: cópia do método do rathack — `State.resolverSavedCF` guarda o CFrame do root ao ativar, `applyResolver` reescreve `root.CFrame = saved + resolverAxisVec(amount)` (RenderStepped + 20 Hz) e restaura o salvo ao desligar. On Shot só com mouse1; `requested FallingDown` desabilitado enquanto pina. Origem do projétil e corpo podem ser ligados/desligados separadamente (`resolver_origin` / `resolver_body`).
- **Movimento**: loop 20 Hz — WalkSpeed / `TranslateBy` / CFrame, bhop por `Humanoid.Jump`, nofall via `ChangeState(Landed)`, spiderman com raycast de 5 studs + estado `Climbing`, overrides de `JumpHeight`/`HipHeight`/`MaxSlopeAngle`/`Gravity` (originais restaurados ao desligar/unload).
- **World**: re-scan de `Atmosphere` em `Lighting` a cada `ApplyWorld` (`atmoOrig` podado), `FogEnd`/`FogStart`, `PostEffect.Enabled`, `Terrain.Clouds.Enabled`, `sethiddenproperty(Terrain,"Decoration",…)`, foliage `SpawnerZones` (MeshPart com SurfaceAppearance → Transparency 0.95), ParticleEmitters de `NoCollision.WeatherEffectArea`, `Lighting.ClockTime` + `WeatherStatus.MinutesAfterMidnight`, `GlobalShadows` — tudo com originais salvos e restaurados (`restoreWorld`/`unloadVesper`).
- **Triggerbot (Auto Shot)**: 40 Hz. `Crosshair` usa `mouse.Target`; `Center` usa `Camera:ViewportPointToRay(screenCenter)` + `raycast` (o wrapper do script, blacklist char local/câmera/NoCollision); `FOV` usa `State.silentPart`. `findCharModel` sobe até 4 pais procurando `Humanoid`; filtros por `Players:GetPlayerFromCharacter` e `AiNameSet`/pai `AiZones`.
- **Filtro/busca (sidebar + header)**: cada widget registra a própria linha com `UI:TrackRow(row, flag, name, sec)`; `UI:ApplyFilters()` esconde linhas/seções que não batem com `UI.Query` (substring, case-insensitive) e `UI.FilterMode` (`All` / `Enabled` / `Keybound`); roda em `SetSearch`, `SetFilter`, `SelectTab`, `OnConfigChanged` (modo Enabled) e `RefreshKeys` (modo Keybound). O controle é `UI.FilterSeg = { modes = {"All","Enabled","Keybound"}, labels = {[mode] = TextLabel}, paint() }`; `SetFilter` só troca `FilterMode` e chama `paint()` — não escreve em label nenhum (o antigo `FilterLabel` era sobra da pill e sobrescrevia o texto dos segmentos).
- **Tema**: `Theme` é a paleta ativa; `copyPalette(PAL_DARK|PAL_LIGHT)` troca os tokens; `ACCENTS[preset]` = `{left, middle, right, ring}`; `UI:ApplyAccent()` (alias `UI:ApplyTheme()`) resolve modo + preset, roda `RefreshAll()` (refreshers dos widgets), `UI.StaticAccent` (cores estáticas: cards, strokes, labels, ícones via `sk(obj, prop, token)`), reconstrói a keybind list e re-seleciona a tab. Flags novas em `defaultConfig`: `theme_mode = "Dark"`, `accent_preset = "Blue"`, `accent = {0.145, 0.549, 0.718}` (middle do Blue Neon).

## Verificado vs. não verificado

**Verificado:**
- **v1.1.3 delta / v1.1.4 universal (31/12)**: `vesper.lua` (6018 linhas / 233418 bytes) e `vesper_universal.lua` (6156 linhas / 240603 bytes) compilam com `luau-compile --binary` (exit 0, 0 erros). `luau-analyze`: nenhum `SyntaxError`; restam só `Unknown global`/`UnknownType` de API Roblox/executor e avisos pré-existentes (`mix` não usado, `ch` shadow). Não foi executado no Orion: nada desta versão foi testado em jogo (bridge Orion sem DataModel desde 11:01 — cliente na home). Os blocos novos (loot/keys ESP, resolver, fog/time, triggerbot, menu Reztools, defaults) seguem sem harness; o harness Luau local dos testes anteriores não foi rodado contra o arquivo novo.
- `vesper.lua` (v1.1.2, 5604 linhas / 214039 bytes), `vesper_universal.lua` (v1.1.3 universal, 5739 linhas / 221057 bytes) e `loader.lua` (252 linhas / 9131 bytes) compilam com `luau-compile --binary` (exit 0, 0 erros) — Luau standalone; `luau-analyze` sem nenhum `TypeError`/`SyntaxError`/`UnknownSymbol`/`UnknownProperty` (só `Unknown global` de API de executor/Roblox, esperado sem definições).
- **Build universal + loader (v1.1.1, 30/12)**: `vesper_universal.lua` = cópia do `vesper.lua` com 11 mudanças (header, sem trava de CreatorId, `State.build = "universal"`, `genv.VESPER.build`, warn único de módulos ausentes, retry de hooks limitado a 12 tentativas, watermark/status/notify/log/logo `universal build`). Harness (`test_universal.ps1`): com `CreatorId = 0` (jogo qualquer) e com `CreatorId = 3765739` (PD) → `RESULT: true`, `[VESPER] pronto (universal, executor: orion-harness)`, `GENV.VESPER.build == "universal"`, `version == "1.1.2"`; o `vesper.lua` delta com `CreatorId = 0` continua barrado (`lugar errado (CreatorId 0)`, `GENV set: false`). Loader (`test_loader.ps1`): A) `VESPER_VERSION = "universal"` → baixa `vesper_universal.lua?ts=...` e carrega (`build: universal`); B) seletor no PD cria `Btn_delta`/`Btn_universal`, clique em Universal carrega; C) `VESPER_VERSION = "delta"` fora do PD → `warn` e 0 downloads; D) seletor fora do PD: clique em Delta não baixa, clique em Universal carrega; E) `VESPER_VERSION = "xyz"` avisa e abre o seletor.
- **Otimizações do universal (v1.1.2, 30/12)**: harness com scheduler real (`task.spawn` roda coroutine, `task.wait` cede) em `test_universal_opt.ps1`, cenários A) `CreatorId = 0` sem `Modules` e B) `CreatorId = 3765739` com `ReplicatedStorage.Modules.FPS` — `RESULT: true`, `VESPER: 1.1.2 universal`, 7 threads. `getgc`: **0** chamadas no cenário A (init + 6 steps + todos os toggles) contra **2** no B (init + 1 retry da primeira volta do loop, depois para pelo `lastHookTry`). FOV circle (circle do `FovAim` instrumentado com contador de escritas em `Visible`/`Position`/`Size`): desenho inicial 3 writes → 3 ticks parados = 0 writes (cache hit) → `ViewportSize` 1920×1080→1600×900 = redesenha (3 writes) → aimbot off = 1 write (esconde). Toggles exercitados no harness com 0 erros em `pcall` (`PCALL_ERRS: 0`): 6 ESPs on/off, aimbot on/off, nofog on/off, mine_manip+mine_highlight on/off, `RenderStepped` handler (2×), loops de alvo/movimento/autoshot/hoverloot/HUD/mundo. Delta intacto: `build.ps1` → `RESULT: true`; `test_theme3.ps1` → `EXTRA3 OK`, `RESULT: true`.
- **Fixes de runtime (universal v1.1.3 / delta v1.1.2, 30/12)**: harness `test_fixes.ps1` nos dois builds (`CreatorId = 0` universal e `CreatorId = 3765739` delta) — `RESULT: true`. Resolver: toggle + tecla R → root desce 12 (`Y 10 → -2`), andar (root movido para `X=5`) e 3 ticks → `X=5, Y=10` (não trava, não acumula), desligar → `Y=10`; reverse resolver → `+12` estável em 2 ticks (sem drift). No Fog: `Atmosphere.Density 0.35 → 0 → 0.35` (restaurado), `FogEnd 2000 → 5000 → 2000`. ESP: alvo com `WorldToViewportPoint` devolvendo `onScreen = false` e `Z > 0` → `Esp1.Visible = true`; desligar → `false`. (Os 25 `PCALL_ERR` do harness são só do stub: `Stats.Network` ausente e `Humanoid:SetStateEnabled` não existe no prelude — no `test_universal_opt.ps1` com os stubs completos: `PCALL_ERRS: 0`.) Regressão: `test_universal.ps1` (`RESULT: true`, `GENV version 1.1.3`), `test_loader.ps1` (`LOADER TESTS DONE`), `test_universal_opt.ps1`, `build.ps1`, `test_theme3.ps1` todos passando.
- `loader.lua`: `BUILDS = { delta = { file = "vesper.lua", needsDelta = true }, universal = { file = "vesper_universal.lua", needsDelta = false } }`; `isDeltaGame()` = `game.CreatorId == 3765739`; `loadBuild(build)` baixa `BASE_URL .. "/" .. file .. "?ts=" .. os.time()`, valida `#src >= 1000`, `loadstring` + `pcall`, e loga `build` lido de `getgenv().VESPER`; `buildSelector()` monta o painel com `Instance.new` (ScreenGui → Frame 372×226 → UICorner/UIStroke → TextLabels → TextButtons com hover e `MouseButton1Click`).
- v1.1.1 (fix de layout + header limpo, a partir do print do operador no Orion): RoundSwitch agora usa `AnchorPoint = Vector2.new(1, 0.5)` + `Position = UDim2.new(1, -10, 0.5, 0)` (antes `(1, -9, 0.5, -17)` sem âncora jogava o botão 25 px pra fora da row/card e cortava na borda da janela); `btn()` tem default `BackgroundTransparency = 1`, então dropdown, swatch, keychip e botões ganharam `BackgroundTransparency = 0` (Save, campo do dropdown e chips estavam sem fundo); `SetFilter` não escreve mais em `FilterLabel` (sobra da UI antiga que sobrescrevia o texto dos segmentos — o print mostrava `Enabled | Keybound | All`); dropdown/textbox com 10 px de margem direita; header reduzido para 64 px só com título/subtítulo + selector segmentado; janela 940×600; `Re-apply World Settings` e `Unload VESPER` na seção **Misc** da tab Settings. `test_theme3.ps1` no harness: ordem `All,Enabled,Keybound`, labels íntegros após 6 `SetFilter`, `FinishBind` do menu sem `MenuChipText`, `UI.Actions.*` presentes, tema Light↔Dark + filtro — `EXTRA3 OK`, `RESULT: true` (9 tabs, 187 rows, 34 seções, 764 painters).
- v1.1.0 (redesign estilo Restools + Dark/Light): `UI:Init` → `BuildAll` → `BuildHud` → `InitInput` → `ApplyAccent` rodam até o fim no harness Luau local (`[VESPER] pronto (executor: orion-harness)`, `RESULT: true`). Testes no harness: `theme_mode Dark→Light→Dark`, `accent_preset Blue→Red→Custom` (picker), `SetFilter` All/Enabled/Keybound, `SetSearch`, `ui_scale`, `watermark`, `keybind_list`, `OnConfigChanged("aimbot")`, `SelectTab` em todas as tabs, `Notify`, `RefreshKeyList` — todos sem erro (`EXTRA OK`, `EXTRA2 OK`).
- Flags da UI ↔ runtime ↔ `defaultConfig`: 175 flags de widget batem com 175 chaves do `defaultConfig` (fora `menu_key`, cujo widget é o keybind `__menu` que vive em `Keys`); tokens `Theme.*` usados fora do bloco UI: `accent`, `danger`, `success`, `text`, `warn` (todos na paleta). Sem restos da UI antiga (`TAB_BADGE`, `Badge`, `TabPill`, `StripRow`, `FilterLabel`, `MenuChip`, `iconRow`).
- v1.0.2 (mantido): busca usa `GetPropertyChangedSignal("Text")` (TextBox não tem evento `TextChanged` — crash do `UI:Init` no Orion em 30/12 22:20).
- Semântica de hooks espelhada linha a linha do rathack (CreateBullet, updateClient, namecall GetAttribute/InvokeServer/GetPivot/FireServer/SetAttribute, __newindex, resolver, movimento, auto-loot, AddHit, tracer, mine trigger) e do código-fonte decompilado do cliente (pd_src_fps, pd_src_charcontroller, pd_InteractionFunctions, FLE).
- Correções aplicadas após leitura do fonte: `Reload` não recebe 9e9 (2º arg é enum 1/2/3/30 — o hack do rathack estava comentado); `LegFracture` retorna `0` (número), não `false`; `sprintwhileshoot` só filtra o traceback de `Modules.FPS`; `MovementModifier` etc.

**Não verificado ao vivo (falta rodar no Orion com o jogo):**
- **v1.1.3/1.1.4 (31/12), nada testado em jogo**: (a) Loot/Keys ESP — formato real dos modelos em `Workspace.DroppedItems` (onde fica o `ObjectValue`, se `DroppedBy` é atributo do modelo ou do ObjectValue, se `CallSign`/`Price`/`ItemType` existem nos atributos de `ItemProperties`) e o custo do scan de `GetDescendants()` a cada 2 Hz para KeyDoor; (b) Resolver pinando o root — se o physics/Humanoid empurra de volta, se o servidor corrige a posição, e se o offset de origem continua coerente com o eixo escolhido; (c) Triggerbot pelo `st.MouseHeld` — se o jogo realmente dispara via `FPS:updateClient` e se o semi-auto rearma a tempo (delay 0.15 s), e se `raycast` do centro bate no hitbox certo em partida real; (d) Fog re-scan / `FogStart` / `fog_density` e time changer via `MinutesAfterMidnight` — se o clima do PD continua reescrevendo `Atmosphere`/hora por cima do overlay (se reescrever, o tick de 2 Hz do `ApplyWorld` na próxima passada reaplica); (e) Menu Reztools — posição dos ticks do slider (y 46 dentro da row), tamanho real do switch 32×19, contraste do tema Light no Orion; (f) `AutoLoot` com o novo `resolveContainerInventory`; (g) defaults "tudo no talo" — aimbot/silent/autoshot/resolver nascem ligados e com keybind (E/R/C), confirmar que o estado inicial não surpreende no Orion.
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
- **Fixes de runtime ao vivo**: o resolver agora desloca o root 1× por mudança de offset (sem pinar); no jogo real o physics do Humanoid pode empurrar o personagem de volta ao chão depois do deslocamento — o efeito do resolver no corpo depende disso (não dá para verificar sem o Orion). O No Fog depende de `Lighting` ter um `Atmosphere` (se o PD usar só `FogEnd`, o comportamento antigo continua); o ESP agora desenha também fora do viewport (só `Z > 0`).

Nada acima esconde risco: se algo não funcionar ao vivo, o sintoma aparece no log `[VESPER]`/`warn` e o toggle correspondente pode ser desligado sem derrubar o resto.
