# План реализации

> Код и сцены редактируются только после согласования [contract.md](contract.md).

## 1. Данные уровня и обратный таймер (`game/scripts/level.gd`)

- Добавить `@export` свойства метаданных:
  - `level_id: String = ""` (для основных пусто, для боковых `"1a"`, `"1b"`)
  - `challenge_type: String = ""` (`"" | "speed" | "tactic"`)
  - `challenge_sector: int = 0`
  - `unlock_lanterns: int = 0`
  - `display_code: String = ""` (например `"1А"`, `"1Б"`)
  - `display_title: String = ""`
  - `time_limit: float = 0.0` (`> 0` включает обратный отсчёт)
  - `seal_id: String = ""` (например `"sector1_speed"`, `"sector1_tactic"`)
- Добавить состояние `var is_time_out := false` и хелперы `is_bonus_level() -> bool`, `has_time_limit() -> bool`, `get_remaining_time() -> float`.
- В `_process(delta)`: после инкремента `elapsed_time` проверять `has_time_limit() and elapsed_time >= time_limit`; при срабатывании выставлять `elapsed_time = time_limit`, `is_time_out = true`, `is_game_over = true`, останавливать музыку и испускать `game_over`.
- В `can_revive()`: добавить условие `and not is_time_out`.
- В `_apply_background_bounds()`: для боковых уровней передавать `background_sector_override` (для Сектора I = `0`) и детерминированный ненулевой индекс для сида фона, чтобы `1А` и `1Б` не получали одинаковый фон с `level_number = 0`.

## 2. Каталог боковых уровней (`game/scripts/level_catalog.gd`)

- Метод `discover()` оставить без изменений (`level_number > 0`), чтобы не ломать основную кампанию и существующие тесты.
- Добавить `discover_bonus(root_path: String = SCENES_ROOT) -> Dictionary`: рекурсивно находит сцены с непустым `level.level_id` и возвращает `level_id -> Dictionary` (`id`, `scene`, `sector`, `type`, `unlock_lanterns`, `code`, `title`, `time_limit`, `seal_id`).
- Складывать сцены в `game/scenes/levels/bonus/` (`bonus_1a.tscn`, `bonus_1b.tscn`).

## 3. Прогресс, разблокировка и печати (`game/scripts/progress_store.gd`)

- Расширить схему сохранения полями `"bonus_scores": {}` и `"seals": {}` в `create_progress`, `normalize_progress`, `merge_progress` (старые сохранения без этих ключей нормализуются без ошибок).
- Добавить методы:
  - `get_sector_lanterns(progress: Dictionary, sector: int) -> int` — сумма `score` для уровней `(sector - 1) * 5 + 1 .. sector * 5`.
  - `is_bonus_unlocked(progress: Dictionary, meta: Dictionary) -> bool` — проверка `get_sector_lanterns(progress, meta.sector) >= meta.unlock_lanterns`.
  - `record_bonus_result(progress, level_id, seal_id, challenge_type, sector, elapsed_time, time_limit = 0.0) -> Dictionary` — обновляет `best_time`, `best_remaining` и добавляет запись в `seals[seal_id]`.

## 4. Оркестрация игры (`game/scripts/game.gd`)

- Загружать `bonus_levels = LevelCatalogScript.discover_bonus()` в `_ready()`.
- Добавить `_start_bonus_level(level_id: String)` с проверкой `is_bonus_unlocked`, `has_next_level = false` и привязкой сигналов на `_on_bonus_level_completed`, перезапуск `level_id` и возврат на карту с фокусом на `level_id`.
- Передавать `bonus_levels` и `focus_bonus_id` в `level_select.show_progress(...)`.

## 5. HUD и экраны результатов (`game/scripts/game_ui.gd`)

- В `_update_hud_timer()`: при `level.has_time_limit()` выводить `LevelSelect.format_time(level.get_remaining_time())`; при остатке `<= 5.0` окрашивать таймер в `#ff6b6b` с мягкой пульсацией.
- В `_show_game_over()`: при `level.is_time_out` передавать заголовок `"ВРЕМЯ ВЫШЛО!"`.
- В `_show_completion()`: для `time_limit > 0` отображать остаток времени; для `level.is_bonus_level()` показывать бейдж полученной печати.

## 6. Изогнутая карта маршрута (`game/scripts/level_select.gd`, `game/scripts/route_planet.gd`)

- Добавить сигнал `bonus_level_selected(level_id: String)`.
- Заменить линейно-сеточную раскладку в `_layout()` на S-образную кривую по секторам; соединять основные планеты сглаженной пунктирной кривой Безье со стрелками по касательной.
- Размещать боковые планеты в карманах изгибов каждого сектора (`1А` между `L02–L03`, `1Б` между `L04–L05`), соединяя их с трассой тонкой ответвлённой дугой.
- В `route_planet.gd` добавить режим отображения челленджа (`challenge_type`, `badge_text`, `lock_hint`, `has_seal`): уменьшенный размер, шевроны/ромб-рамка, иконка `⚡`/`◈`, счётчик фонарей на закрытой планете и медальон печати на пройденной.
- Разрешить инспекцию закрытых доп-планет в нижней панели без показа кнопки «ИГРАТЬ».

## 7. Level Lab и сборка `1А` / `1Б` (`tools/level_lab/models.py`, `tools/level_lab/io.py`)

- Добавить опциональные поля метаданных челленджа в `LevelSpec` (`level_id`, `challenge_type`, `challenge_sector`, `unlock_lanterns`, `display_code`, `display_title`, `time_limit`, `seal_id`) и их сериализацию в `export_tscn()`.
- Подготовить спецификации `tasks/bonus-levels/specs/bonus_1a.json` и `bonus_1b.json`, прогнать `eval` → `sweep` → `stress --runs 5000` (калибровка `time_limit` для `1А`, проверка `full_charge_cheese_ratio` для `1Б`) → `play` → `export` в `game/scenes/levels/bonus/bonus_1a.tscn` и `bonus_1b.tscn`.
