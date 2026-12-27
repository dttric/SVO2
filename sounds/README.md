# Звуковые сэмплы SVO2

Все звуки в этой папке взяты из открытых источников в интернете и подготовлены для игры. Тексты лицензий и атрибуции — в `licenses/`.

## Обработка для игры

В 15 вариантах выстрелов усилены атака и низкочастотная часть записи, добавлены короткие фильтрованные отражения и мягкое ограничение пиков. Для каждого оружия выбраны свои частоты и уровень отражений. Пять шагов по бетону сведены в моно из удара пятки, переката на носок и шороха подошвы на основе исходных записей Kenney. Повтор одного и того же варианта подряд исключён. Ниже указаны источники до обработки.

## Источники

### 1. Free Firearms SFX Library (CC0 1.0)
Авторы: Ben Jaszczak и др. (Kickstarter 2014, «The Firearm Sound Library»).
Зеркало: <https://github.com/buddingmonkey/FreeFirearmsSFXLibrary> (лицензия CC0-1.0, файл `LICENSE`).
Исходники — сырые мастер-записи 96 кГц / 24 бит (папки `Prepared SFX/` и `Master Tracks/`). Из них вырезаны отдельные звуки, сведены в моно, приведены к 44.1 кГц / 16 бит, нормализованы по пику и обрезаны по краям.

**Выстрелы (`guns/`, 44.1 кГц моно WAV):**

| Файл | Источник | Что сделано |
| --- | --- | --- |
| `shot_pistol_1..3.wav` | `Prepared SFX/Walther PPQ/X_39P.wav` (Walther PPQ, 9 мм, near distance) | один выстрел + хвост, 3 варианта с тоном ×1.000 / ×1.035 / ×0.965 |
| `shot_smg_1.wav` | `Master Tracks/Walther PPQ/X_45.wav` (9 мм, suppressed, near distance) | подавленный выстрел, 0.42 с |
| `shot_smg_2.wav` | `Master Tracks/Walther PPQ/X_47.wav` (9 мм, suppressed, wet/oiled, near distance) | подавленный выстрел, 0.42 с |
| `shot_smg_3.wav` | `Master Tracks/Walther PPQ/X_43.wav` (9 мм, suppressed, near distance) | подавленный выстрел, 0.42 с |
| `shot_shotgun_1..3.wav` | `Prepared SFX/Model 12/K_22P.wav` (Winchester Model 12, 12 калибр, pump action, near distance) | выстрел + хвост, 3 варианта тона ×1.000 / ×0.970 / ×1.030 |
| `shot_rifle_1..3.wav` | `Prepared SFX/AK-47/C_28P.wav` (AK-47, 7.62×39, near distance) | первый выстрел + хвост, 3 варианта тона ×1.000 / ×0.975 / ×1.030 |
| `shot_sniper_1..3.wav` | `Prepared SFX/Tikka/W_29P.wav` (Tikka T3, .30-06, bolt action, near distance) | выстрел + хвост, 3 варианта тона ×1.000 / ×0.960 / ×1.035 |

**Механика и перезарядка (`mech/`, 44.1 кГц моно WAV):**

| Файл | Источник (Master Tracks) | Описание исходника |
| --- | --- | --- |
| `mag_release_pistol.wav` | `Walther PPQ/X_3.wav` | Detach mag |
| `mag_out_pistol.wav` | `Walther PPQ/X_5.wav` | Detach loaded mag |
| `mag_in_pistol.wav` | `Walther PPQ/X_4.wav` | Insert loaded mag |
| `slide_rack_pistol.wav` | `Walther PPQ/X_8.wav` | Pull back slide loaded mag |
| `slide_release_pistol.wav` | `Walther PPQ/X_11.wav` | Release slide |
| `last_round_pistol.wav` | `Walther PPQ/X_13.wav` | Lock back slide empty mag |
| `dry_fire_pistol.wav` | `Walther PPQ/X_18.wav` | Dry fire from full trigger position |
| `mag_out_smg.wav` | `Carl Gustav M45_Swedish K/G_9.wav` | Detach empty mag |
| `mag_in_smg.wav` | `Carl Gustav M45_Swedish K/G_8.wav` | Insert empty mag |
| `last_round_smg.wav` | `Carl Gustav M45_Swedish K/G_10.wav` | Lock back bolt empty mag |
| `bolt_release_smg.wav` | `Carl Gustav M45_Swedish K/G_1.wav` | Close stock (используется как лязг затвора/защёлка) |
| `dry_fire_smg.wav` | `Carl Gustav M45_Swedish K/G_3.wav` | Dry fire no mag |
| `pump_shotgun.wav` | `Model 12/K_0.wav` + `Model 12/K_1.wav` | Open action + Close action (склеены с паузой 55 мс) |
| `shell_insert_shotgun.wav` | `Model 12/K_13.wav` | Insert round into chamber |
| `dry_fire_shotgun.wav` | `Model 12/K_7.wav` | Dry fire |
| `mag_out_rifle.wav` | `AK-47/C_11.wav` | Detach empty mag |
| `mag_in_rifle.wav` | `AK-47/C_10.wav` | Insert empty mag |
| `bolt_rack_rifle.wav` | `AK-47/C_14.wav` | Full cycle empty mag |
| `bolt_release_rifle.wav` | `AK-47/C_13.wav` | Release slide empty mag |
| `dry_fire_rifle.wav` | `AK-47/C_7.wav` | Dry fire |
| `mag_out_sniper.wav` | `Tikka/W_5.wav` | Detach loaded mag |
| `mag_in_sniper.wav` | `Tikka/W_4.wav` | Insert loaded mag |
| `bolt_cycle_sniper.wav` | `Tikka/W_16.wav` | Full cycle loaded mag |
| `dry_fire_sniper.wav` | `Tikka/W_13.wav` | Dry fire |

### 2. Oculus Audio Pack 01 (CC BY 4.0) — гильзы
Автор: Oculus VR, LLC. Источник: <https://developers.meta.com/vr/downloads/package/oculus-audio-pack-1/>.
Зеркало на GitHub: <https://github.com/facebookincubator/Meta-open-sound> (`corpora/oculus-audio-pack/`). Файлы распространяются по **CC BY 4.0** (текст — в `licenses/Oculus-Audio-Pack-LICENSE.txt`).

> "Oculus Audio Pack 01" by Oculus VR, LLC (https://developers.meta.com/vr/downloads/package/oculus-audio-pack-1/), licensed under CC BY 4.0. Files renamed to the UCS naming convention; OGG previews transcoded from the original WAVs.

| Файлы в игре | Исходники Oculus Audio Pack 01 | Описание |
| --- | --- | --- |
| `casings/casing_concrete_1.ogg` | `BLLTShel_ShellCasingConcrete_OS_01.ogg` | реальная запись: стреляная гильза падает и скачет по бетону (1.02 с) |
| `casings/casing_concrete_2.ogg` | `BLLTShel_ShellCasingConcrete_OS_02.ogg` | то же, другой дубль (0.92 с) |
| `casings/casing_concrete_3.ogg` | `BLLTShel_ShellCasingConcrete_OS_03.ogg` | то же, другой дубль (0.87 с) |

В игре один сэмпл проигрывается один раз при первом касании гильзы с поверхностью (это уже целая запись нескольких отскоков); для пластиковых гильз дробовика те же записи играют с пониженным тоном (×0.86).

### 3. Kenney Impact Sounds (CC0 1.0)
Автор: Kenney (<https://kenney.nl/assets/impact-sounds>), лицензия CC0. Файлы взяты из зеркала <https://github.com/Robj1925/free-sfx-library> (`sounds/lavender-cc0-sounds/kenney_impactsounds/Audio/`). Текст лицензии — `licenses/Kenney-ImpactSounds-License.txt`.

| Файлы в игре | Исходники Kenney | Назначение |
| --- | --- | --- |
| `footsteps/footstep_concrete_000..004.ogg` | `footstep_concrete_000..004.ogg` | шаги игрока по бетону/плитке, приземление |
| `ui/hitmarker.ogg` | `impactBell_heavy_004.ogg` | короткий звонкий хитмаркер (в игре тон ×1.15) |

### 4. Kenney Interface Sounds (CC0 1.0)
Автор: Kenney (<https://kenney.nl/assets/interface-sounds>), лицензия CC0. Взято из того же зеркала (`sounds/lavender-cc0-sounds/kenney_interfacesounds/Audio/`). Текст лицензии — `licenses/Kenney-InterfaceSounds-License.txt`.

| Файлы в игре | Исходник Kenney | Назначение |
| --- | --- | --- |
| `ui/hitmarker_tick.ogg` | `tick_001.ogg` | короткий щелчок-тик в составе хитмаркера |

## Как это используется
Логические ключи и пути к файлам описаны в `scripts/sound_fx.gd` (autoload `SoundFX`). Громкость выстрелов и параметры эха — в `SHOT_PROFILES` (`scripts/sound_fx.gd`) и переопределяются блоком `"sound"` в `data/weapons.json`. Общая громкость SFX — настройка `sfx_volume` в «Настройках» плюс общий запас `MASTER_TRIM_DB = −3.5 дБ`.

Звуков попаданий по материалам (бетон/металл/дерево/плоть) в игре нет: при попадании по мишени или игроку играет только хитмаркер (`SoundFX.play_hitmarker()`).
