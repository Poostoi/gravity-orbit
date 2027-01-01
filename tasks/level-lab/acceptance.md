# Приёмка Level Lab

1. **Паритет физики:** `tests/godot/level_lab_parity_test.gd` подтверждает совпадение баллистики Python-симулятора и Godot `HeroPhysics`/`Planet` (расхождение координат `< 2 px` за перелёт) и корректный headless-запуск `game/scenes/level_lab.tscn` из `spec.json`.
2. **Юнит-тесты Python:** `python3 -m unittest discover -s tests/python -p "test_*.py" -v` проходит полностью (физика, парсер/экспортер `.tscn`, все 7 блоков, `--grid` sweep, стресс-лаба ботов/пилотов, метрики, `--compare`, контакт-лист).
3. **Аудит реальной кампании:** `python3 tools/level_lab.py audit game/scenes/levels --out /tmp/gravity-level-lab-audit` успешно формирует `report.json`, `campaign.json` и `sheet.png` для `level_01..10.tscn`.
4. **Регрессия игры:** существующие `make test` и `LevelCatalog` не затронуты (`level_lab.tscn` не попадает в список игровых уровней).
5. **Независимое ревью:** `flows-reviewer` проверяет итоговый diff без блокирующих замечаний.
