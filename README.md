# SVO2

Шутер от первого лица на Godot 4.8 (Forward Plus, Jolt Physics) в духе **Bodycam**.
Тёмный стрелковый тир с графикой уровня PS1: низкополигональная геометрия, грязный бетон, тусклый свет, туман и ретро-фильтр (пикселизация + дизеринг Байера + квантование цвета), наложенный поверх **современного разрешения 1280×720**.

Есть одиночный режим и **сетевая игра до 4 игроков через Epic Online Services (EOS)** — лобби, P2P-соединение, синхронизация игроков, мишеней, выстрелов и счёта.

## Запуск

Открыть `project.godot` в Godot 4.8 и нажать `F5` — откроется главное меню (`scenes/main_menu.tscn`). Кнопка «Играть» запускает одиночный тир (`scenes/main.tscn`), «Сетевая игра (EOS)» — лобби и мультиплеер.

## Управление

| Действие | Клавиша |
| --- | --- |
| Движение | `W` `A` `S` `D` |
| Прыжок | `Space` |
| Бег (вперёд) | `Shift` |
| Стрельба | ЛКМ (удерживать) |
| Прицеливание (ADS) | ПКМ (удерживать) |
| Переключить режим прицела | `V` |
| Пауза / продолжить | `Esc` |

Режимы прицела (ПКМ):
- **Коллиматор** — оружие плавно выравнивается по линии камеры, красная точка уходит в центр кадра, мёртвая зона сжимается до 0.8° × 0.5°, FOV сужается до 82°.
- **Тактический наклон + ЛЦУ** — оружие заваливается на 32°, включаются красный лазер и фонарик, мёртвая зона 2.6° × 1.8°, FOV 92°.

## Сетевая игра (EOS)

### Как играть

1. Главное меню → **«СЕТЕВАЯ ИГРА (EOS)»**.
2. Один игрок нажимает **«СОЗДАТЬ ЛОББИ (ХОСТ)»**. Появляется **ID лобби** (на EOS) — его нужно передать остальным.
3. Остальные вводят ID лобби и нажимают **«ПОДКЛЮЧИТЬСЯ»** либо жмут **«БЫСТРАЯ ИГРА (АВТОПОИСК)»** — она ищет открытое лобби в бакете `SVO2RANGE` и подключается к нему, а если игр нет — создаёт своё.
4. Хост видит список игроков и нажимает **«НАЧАТЬ МАТЧ»** — все участники переходят в тир. Игрок, подключившийся во время матча, сразу попадает в игру.
5. В игре виден HUD-счётчик игроков и очков (справа внизу), удалённые игроки — низкополигональные фигуры с ником над головой, вспышкой и трассером выстрела. `Esc` — пауза; «В главное меню» / «Выход из игры» корректно закрывают лобби (`HMultiplayer.leave_async`).

### Настройка EOS

Плагин **EOSG 3.1.0** (Epic Online Services for Godot, MIT, `addons/epic-online-services-godot`) уже включён в проект: GDExtension, все автозагрузки `H*` и `EOSGMultiplayerPeer` (Windows-библиотеки; для других платформ замените `bin/` из релиза EOSG).

1. Создайте продукт в [Epic Developer Portal](https://dev.epicgames.com/portal) и возьмите значения из **Product Settings** и **Clients**: `product_id`, `sandbox_id`, `deployment_id`, `client_id`, `client_secret` (и при желании `encryption_key`).
2. Скопируйте `eos.cfg.example` в `eos.cfg` рядом с `project.godot` и заполните. `eos.cfg` в `.gitignore` — ключи не попадают в репозиторий.

```ini
[eos]
product_name="SVO2"
product_version="0.1"
product_id="..."
sandbox_id="..."
deployment_id="..."
client_id="..."
client_secret="..."
encryption_key=""
```

Источники ключей (по возрастанию приоритета): **Project Settings → Eosg → Credentials** → `res://eos.cfg` → `user://eos.cfg` → переменные окружения `EOS_PRODUCT_ID`, `EOS_SANDBOX_ID`, `EOS_DEPLOYMENT_ID`, `EOS_CLIENT_ID`, `EOS_CLIENT_SECRET`, `EOS_PRODUCT_NAME`, `EOS_PRODUCT_VERSION`, `EOS_ENCRYPTION_KEY`.

При первом открытии сетевой панели (или первом host/join) `Online` вызывает `HPlatform.setup_eos_async()` и `HAuth.login_anonymous_async(display_name)`. Epic-аккаунт не нужен: анонимного входа с device ID достаточно для лобби и P2P. Если ключей нет, панель показывает понятную ошибку и подсказку, игра не падает.

**Две копии на одном ПК:** анонимный вход даёт один и тот же Product User ID на устройстве. Запустите Epic Dev Auth Tool (порт `localhost:4545`) и вторую копию так:

```text
godot --path . -- --eos-devtool=Player2
```

(или задайте `EOS_DEVTOOL_CREDENTIAL=Player2`, при другом адресе — `EOS_DEVTOOL_HOST=host:port`). Для теста можно ограничиться и `Product Settings → Transport = EOS`.

**Режим разработки без EOS-ключей (ENet):** EOSG поддерживает ENet-транспорт с тем же API `HMultiplayer`:

```text
godot --path . --eosg-transport=enet
```

В этом режиме лобби живёт на `127.0.0.1:7777`, хост показывает адрес подключения, клиент вводит `127.0.0.1:7777` в поле ID. Именно на этом транспорте гоняются автотесты неткода (сам код игры, RPC и логика одинаковые; на EOS меняются только лобби/P2P-транспорт и авторизация).

### Архитектура неткода

**`scripts/online_manager.gd`** — autoload `Online`, единая точка сетевой логики (переживает смену сцен):

- **Транспорт:** `HMultiplayer` из EOSG. На EOS `host_async` создаёт публичное EOS-лобби и поднимает `EOSGMultiplayerPeer`-сервер (EOS P2P с NAT-обходом и relay), `join_async(lobby_id)` подключает клиента к владельцу лобби, `quick_join_async` ищет лобби в бакете `SVO2RANGE`. `EOSGMultiplayerPeer` — это `MultiplayerPeerExtension`, поэтому обычные `@rpc`, `multiplayer.get_remote_sender_id()` и т.д. работают поверх EOS P2P.
- **Топология — звезда с хостом-авторитетом.** Клиент-клиентских RPC нет: клиент отправляет ввод/запросы хосту (`rpc_id(1, ...)`), хост валидирует и рассылает состояние всем (`rpc(...)`).

| RPC (на `/root/Online`) | Кто → кому | Режим | Назначение |
| --- | --- | --- | --- |
| `_rpc_start_match` | хост → всем (+локально) | reliable | старт матча, переход в `main.tscn` |
| `_rpc_join_game_scene` | хост → новому клиенту | reliable | позднее подключение во время матча |
| `_rpc_roster` | хост → клиентам | reliable | состав лобби: `{peer_id, name, index}` |
| `_rpc_scores` | хост → клиентам | reliable | таблица очков `peer_id → score` |
| `_rpc_player_up` | клиент → хосту | unreliable, 20 Гц | позиция, yaw/pitch камеры и прицела, флаги |
| `_rpc_player_down` | хост → клиентам | unreliable, 20 Гц | ретрансляция состояния игроков (включая хоста) |
| `_rpc_request_shot` | клиент → хосту | reliable | запрос выстрела: `origin`, `direction`, `end_point` |
| `_rpc_shot_fx` | хост → клиентам | unreliable | трассер и вспышка чужого выстрела |
| `_rpc_target_snapshot` | хост → клиентам | unreliable, 20 Гц | позиции, HP и флаг смерти мишеней |
| `_award_points` | хост → всем (+локально) | reliable | подтверждённое попадание и очки |

- **Движение игроков:** каждый пир авторитетен для своей позиции/прицела (`Player`), хост ретранслирует состояние; удалённые аватары (`scripts/remote_player.gd`) плавно интерполируются (экспоненциальное сглаживание, телепорт при разрыве > 8 м). Спавн-слоты: `(0, 15.5)`, `(-2.4, 15.5)`, `(2.4, 15.5)`, `(-4.8, 15.5)`.
- **Мишени:** хост симулирует движение, HP, смерть и респавн как в одиночной игре. Клиентские мишени переводятся в `network_replica = true` (`scripts/target.gd`): не двигаются и не получают урон локально, а применяют снимки хоста (20 Гц, `apply_network_state`), вспыхивают при уменьшении HP и «складываются»/возрождаются по флагу.
- **Выстрелы и урон:** `weapon_controller.fire()` в сети не наносит урон локально — он передаёт `Online.submit_shot(origin, direction, tracer_end)` (origin и direction — физический ствол `Muzzle`). Хост сам пускает луч из этих точки/направления по своей сцене, проверяет, что попал в мишень (не реплику), вызывает `take_damage`, начисляет очки автору выстрела и рассылает `_award_points`. Клиент показывает хит-маркер и обновляет HUD только после подтверждения хоста.
- **Счёт и HUD:** `Online.scores` — авторитетная таблица; HUD (`scripts/hud.gd`) по сигналам `roster_changed`/`scores_changed` рисует в `NetLabel` список игроков с очками, а свой счёт получает через привычный сигнал `FPSPlayer.target_hit`.
- **Завершение сессии:** при выходе хоста/потере связи `HMultiplayer.ended` очищает состояние, `game_scene.gd` возвращает игрока в главное меню с уведомлением; при выходе через паузу сначала вызывается `Online.leave_session()` (`HMultiplayer.leave_async()`), чтобы корректно закрыть лобби.

Ограничения текущей версии: синхронизация мишеней и валидация выстрелов только на хосте, без выделенного сервера и без предсказания движения (движение клиента авторитетно у него самого); клиентский `client_secret` в EOS — только для разработки, для продакшена храните его на сервере/в EOS-конфигурации.

## Меню и настройки

- **Главное меню** (`scenes/main_menu.tscn`, `scripts/main_menu.gd`): «ИГРАТЬ», «СЕТЕВАЯ ИГРА (EOS)», «НАСТРОЙКИ», «ВЫХОД». Тёмный PS1-фон рисуется шейдером `shaders/menu_background.gdshader`.
- **Сетевая панель** (`scripts/network_panel.gd`): статус EOS/транспорта, имя игрока, создание лобби, быстрый поиск, подключение по ID/адресу, ID лобби с кнопкой копирования, список игроков, старт матча, выход из лобби.
- **Меню паузы** (`scripts/pause_menu.gd`): «ПРОДОЛЖИТЬ», «НАСТРОЙКИ», «В ГЛАВНОЕ МЕНЮ», «ВЫХОД ИЗ ИГРЫ»; открывается по `Esc`, корректно закрывает сетевую сессию.
- **Панель настроек** (`scripts/settings_panel.gd`) в главном меню и паузе, сохраняется в `user://settings.cfg` (autoload `Settings`, `scripts/settings_manager.gd`):

| Настройка | Диапазон | По умолчанию |
| --- | --- | --- |
| Чувствительность мыши | 0.0008…0.0050 | 0.0022 |
| Угол обзора (FOV) | 85…115° | 105° |
| Ретро-фильтр PS1 | вкл/выкл | вкл |
| Автоэкспозиция | вкл/выкл | вкл |
| Дисторсия объектива | 0…0.6 | 0.28 |
| Хроматическая аберрация | 0…0.012 | 0.0015 |
| Виньетка | 0…1 | 0.70 |
| Зерно плёнки | 0…0.2 | 0.025 |
| Полный экран | вкл/выкл | выкл |

- `scripts/game_scene.gd` применяет настройки к камере, оружию и линзе; `scripts/ui_style.gd` — общий тёмный PS1-стиль интерфейса.

## Стиль: тёмный реализм + PS1

- Стены — грязный бетон с потёками (`shaders/wall_grime.gdshader`), пол — тёмные бетонные плиты (`shaders/floor_grid.gdshader`), тусклые тёплые/холодные лампы, туман, без неона и bloom.
- **Ретро-фильтр PS1** (`shaders/bodycam_lens.gdshader`): пикселизация до виртуального `virtual_height = 360` (выходной кадр и UI остаются современными), дизеринг Байера 4×4, квантование до `48` уровней на канал, дисторсия `0.28`, хроматическая аберрация `0.0015`, виньетка `0.70` (0.30…0.95), зерно `0.025`. Отключается в настройках.
- **Eye Adaptation:** `CameraAttributesPractical` на камере (`auto_exposure_enabled = true`, scale `0.4`, speed `0.9`, чувствительность 40…800).
- HUD (`CanvasLayer 2`) не искажается линзой (`CanvasLayer 1`), пауза — `CanvasLayer 10`.

## Механики Bodycam

- **Free-Aim / Deadzone** (`scripts/player.gd`): мышь двигает прицел оружия, камера стоит, пока оружие в мёртвой зоне (hip `8°×5°`, classic ADS `0.8°×0.5°`, canted ADS `2.6°×1.8°`), и плавно догоняет его на границе.
- **Bodycam-камера** (`scripts/bodycam_camera.gd`): объектив на груди/правом плече `(0.16, 1.38, -0.02)`, покачивание шагов, наклон стрейфа, процедурная тряска (шаги, спринт, приземление, выстрел), пружинный кик отдачи, FOV 105°/109°/82°/92°.
- **Оружие** (`scripts/weapon_controller.gd`): пружинный sway с overshoot (stiffness 140, damping ratio 0.42), дыхание, покачивание, отдача, позы hip/ADS, ЛЦУ и фонарик в наклонном прицеле. Выстрел — строго из `Muzzle` по его физическому `-Z`.
- **Увод от стен:** sphere trace радиусом 0.07 м от плеча к дулу; оттягивание до 0.24 м, подъём до 0.10 м, наклон ствола до 68°.
- **Прицел HUD** (`scripts/crosshair.gd`) проецирует точку в 30 м вперёд по стволу; в ADS гаснет, остаётся коллиматор или ЛЦУ.

## Схема нод игрока (`scenes/player.tscn`)

```text
Player (CharacterBody3D, scripts/player.gd)
├── CollisionShape3D (капсула 0.35 × 1.8)
└── Bodycam (Camera3D, scripts/bodycam_camera.gd)
    │   fov 105, near 0.03, CameraAttributesPractical (автоэкспозиция)
    └── WeaponRig (Node3D, scripts/weapon_controller.gd)
        ├── Receiver, Handguard, Barrel, Stock, Grip, Magazine, прицел, RedDot, руки
        ├── Muzzle (Marker3D) → MuzzleFlash → FlashMesh, FlashLight
        ├── LaserOrigin, Flashlight (SpotLight3D)
        └── LaserBeam, LaserDot
```

В сетевом режиме в `Main` добавляется `RemotePlayers` с процедурными аватарами (`scripts/remote_player.gd`).

## Что есть на сцене «Тир»

- Тёмная бетонная арена 30×50 м с потёками на стенах, плитами на полу, тусклыми лампами и туманом.
- Слева — подиум с пандусом; укрытия: бетонные барьеры, ящики и бочки.
- 7 статических мишеней (включая уменьшенную дальнюю и висящую на стене) и 3 движущиеся по рельсам.
- Обычная мишень — 100 HP, дальняя/висящая/движущаяся — 50 HP; урон выстрела — 25.
- Статические мишени после уничтожения исчезают, движущиеся возвращаются через 3 секунды.
- HUD: счёт, режим прицела, хит-маркер, подсказка по управлению, сетевой счётчик игроков.

## Структура

- `project.godot` — главная сцена `scenes/main_menu.tscn`, autoload `Settings` и `Online`, автозагрузки EOSG (`EOSGRuntime`, `HPlatform`, `HAuth`, …, `HMultiplayer`), окно 1280×720, настройки `[eosg]`.
- `addons/epic-online-services-godot/` — EOSG 3.1.0 (GDExtension + GDScript-обёртки, MIT).
- `eos.cfg.example` — шаблон ключей EOS (реальный `eos.cfg` в `.gitignore`).
- `scenes/main_menu.tscn`, `scripts/main_menu.gd`, `scripts/network_panel.gd`, `scripts/settings_panel.gd`, `scripts/ui_style.gd` — меню, сеть, настройки.
- `scripts/online_manager.gd` — весь неткод и EOS-интеграция (autoload `Online`).
- `scripts/remote_player.gd` — аватар удалённого игрока.
- `scenes/main.tscn`, `scripts/game_scene.gd`, `scripts/pause_menu.gd` — игровая сцена, применение настроек, пауза.
- `scenes/player.tscn`, `scenes/target.tscn`, `scripts/player.gd`, `scripts/bodycam_camera.gd`, `scripts/weapon_controller.gd`, `scripts/target.gd`, `scripts/crosshair.gd`, `scripts/hud.gd` — игрок, оружие, мишени, HUD.
- `shaders/bodycam_lens.gdshader`, `wall_grime.gdshader`, `floor_grid.gdshader`, `target_rings.gdshader`, `menu_background.gdshader` — линза PS1/Bodycam и процедурные материалы.

## Свои цели для стрельбы

Чтобы добавить цель, повесьте на неё скрипт с методами:

```gdscript
func take_damage(amount: float, hit_position: Vector3, hit_normal: Vector3) -> bool
func get_score_value() -> int
```

`take_damage` должна вернуть `true`, если урон был засчитан. Для сетевой игры цель должна находиться под `Main/Targets` с уникальным именем (реплики на клиентах ищутся по имени) и иметь свойство `network_replica` (как `ShootingTarget`).
