# Приёмка системы доп-уровней

1. **Обратная совместимость кампании:**
   - `make test` проходит без ошибок.
   - `LevelCatalog.discover()` возвращает только основные уровни `1..10`, боковые сцены не попадают в линейную прогрессию.
   - Старые сохранения `progress.json` без полей `bonus_scores` и `seals` загружаются и мигрируются без потери данных.

2. **Разблокировка и печати (`ProgressStore`):**
   - Автотесты в `tests/godot/progression_test.gd` (или выделенном тесте) подтверждают: подсчёт фонарей Сектора I, открытие `1А` при `>= 8` и `1Б` при `>= 12`, запись `bonus_scores` и `seals`, независимость от основной линии и корректный `merge_progress`.

3. **Обратный таймер (`Level` + `GameUI`):**
   - Headless-тест подтверждает: обратный отсчёт в HUD, остановку на паузе, продолжение при потере жизни, поражение `"ВРЕМЯ ВЫШЛО!"` при `0.0`, запрет `can_revive()` при `is_time_out`, сохранение лучшего времени и остатка при победе.

4. **Изогнутая карта и визуальное отличие (`LevelSelect` + `RoutePlanet`):**
   - Визуальный осмотр `LevelSelect` (скриншот/запуск) подтверждает: S-образный непрямолинейный маршрут, размещение `1А`/`1Б` в карманах изгибов, явное визуальное отличие `⚡`/`◈` от основных планет, отображение `X / 8` и `X / 12` на закрытых и инспекцию в нижней панели.

5. **Качество уровней `1А` и `1Б` в Level Lab:**
   - `make test-level-lab` проходит полностью.
   - `eval` для `1А` и `1Б` проходит все жёсткие гейты.
   - `stress --runs 5000` подтверждает проходимость обоих уровней, калибрует `time_limit` для `1А` и фиксирует поведение ботов на `1Б`.
   - Проведён живой плейтест через `python3 tools/level_lab.py play`.

6. **Независимое ревью:**
   - После реализации итоговый `git diff` проверен субагентом `flows-reviewer` без блокирующих замечаний.

## Статус прогона (2027-01-01)

### Подтверждено автоматически
- `make test`: **OK** (`gameplay_test.gd`, `level_design_test.gd`, `level_routes_test.gd` — 20 routes / 142 launches, `progression_test.gd` — 107 checks, `platform_pilot_test.gd` — 16 checks, `telemetry_test.gd` — 92 checks).
- `make test-level-lab`: **OK** (`22` Python unit-теста + `5 probes` паритета физики Godot).
- `level_lab.py eval` (`bonus_1a.json`): `passed_hard_gates = true`, `quality_score = 77.56`, `solvable = true`, `min_hops_to_finish = 3`, `distinct_routes_count = 2`, `full_charge_cheese_ratio = 0.4`. Замечание: `next_hop_visible_ratio = 0.667` (часть целей вне камеры).
- `level_lab.py eval` (`bonus_1b.json`): `passed_hard_gates = true`, `quality_score = 59.08`, `solvable = true`, `min_hops_to_finish = 3`, `distinct_routes_count = 3`. Замечания дизайна по отчёту: `full_charge_cheese_ratio = 0.8`, `next_hop_visible_ratio = 0.333`, `Reverser` `overhold_fail_rate = 0.0`.
- `level_lab.py stress --runs 5000 --seed 20261227 --workers 8`:
  - `bonus_1a`: `winrate = 2.76%` (`speedrunner = 6.5%`, `collector = 7.2%`, `full_charge_cheeser = 0.1%`), `median_clear_time_s = 27.58`, `p90_clear_time_s = 37.94`, `time_limit = 35.0`. Алерты: `LOW_OVERALL_WINRATE`, `EXPERT_STRUGGLING` (`2.4%`), `HIGH_FRUSTRATION` (`51.7%`), `DEATH_HOTSPOT` (`Start` `65.2%`).
  - `bonus_1b`: `winrate = 17.54%` (`speedrunner = 28.3%`, `collector = 29.1%`, `full_charge_cheeser = 29.2%`), `median_clear_time_s = 25.82`, `p90_clear_time_s = 37.19`. Алерты: `LOW_OVERALL_WINRATE`, `EXPERT_STRUGGLING` (`12.2%`), `HIGH_FRUSTRATION` (`64.7%`).

### Остаётся проверить вручную / до приёмки
- Визуальный осмотр карты `LevelSelect` (S-кривая, карманы, иконки `⚡`/`◈`, инспекция закрытых планет).
- Живой плейтест `bonus_1a` и `bonus_1b` через `python3 tools/level_lab.py play` (в том числе оценка реальной сложности `1А` человеком и достаточности тактической строгости `1Б` с учётом алертов `stress` и `full_charge_cheese_ratio = 0.8`).
- Независимое ревью итогового кодового `git diff` субагентом `flows-reviewer`.
