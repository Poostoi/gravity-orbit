# Приёмка задачи `telemetry`

- [x] Godot headless тесты телеметрии: `make test-telemetry` → `tests/godot/telemetry_test.gd` (**92 checks OK**)
- [x] Go unit/HTTP тесты коллектора: `cd services/telemetry && go test -v ./...` (**PASS**: `internal/httpapi`, `internal/store`)
- [x] Python unit-тесты анализатора и web-конфига: `tests/python/test_telemetry_report.py` (**3 tests OK**)
- [x] Регрессионные тесты проекта:
  - `make test` (**PASS**: `gameplay_test.gd` OK, `level_design_test.gd` OK, `level_routes_test.gd` 20 routes / 142 launches OK, `progression_test.gd` 107 checks OK, `platform_pilot_test.gd` 16 checks OK, `telemetry_test.gd` 92 checks OK)
  - `make test-platform` (**16 checks OK**)
  - `python3 -m unittest discover -s tests/python -p "test_*.py" -v` (**21 tests OK**, прогнано до финальной 2-строчной правки `tools/telemetry_report.py`; после правки повторно прогнан `test_telemetry_report.py`)
- [x] Независимое ревью (`flows-reviewer`): **APPROVED** (после исправления блокирующих замечаний по двойному учёту `fails`/`exits`, `active_play_sec` и `from_planet` в `track_life_lost`).
