# Реализация Level Lab

## Структура файлов

- `tools/level_lab.py` — точка входа CLI.
- `tools/level_lab/models.py` — строгие структуры данных (`PlanetSpec`, `LevelSpec`, отчёты, архетипы, текстуры).
- `tools/level_lab/io.py` — загрузка/сохранение JSON, парсер и экспортер `.tscn`.
- `tools/level_lab/physics.py` — векторизованный на NumPy 2D-симулятор, повторяющий `HeroPhysics` и `Planet`.
- `tools/level_lab/analyzer.py` — граф достижимости, геймдизайнерские метрики и оценка разнообразия кампании.
- `tools/level_lab/blocks.py` — макро-формы карт и 7 параметрических генераторов блоков.
- `tools/level_lab/render.py` — рендер карт и контакт-листов `sheet.png` на Pillow.
- `tools/level_lab/runner.py` — сетки `--set` / `--grid`, изоляция запусков, отбор разнообразных элит и обвязка команд.
- `tools/level_lab/stress.py` — стресс-лаба с 5 архетипами ботов, 3 профилями пилота, полной игровой петлёй (3 жизни, фонари, чекпоинты, ловушки), отчётами и A/B `--compare`.
- `game/scenes/level_lab.tscn`, `game/scripts/level_lab.gd`, `game/scripts/level_lab_overlay.gd` — интерактивный полигон в Godot на базе `level_base.tscn` без правок игровых сцен.
- `tests/python/test_level_lab.py` и `tests/godot/level_lab_parity_test.gd` — автоматическая проверка.
