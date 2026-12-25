# Gravity Orbit

Однокнопочная игра-реакция: герой стоит на поверхности **вращающейся планеты** —
планета несёт его по кругу, игрок только **прыгает**. Прыжок в нужный момент
(угловое окно) = перелёт на следующую планету. Уровень = цепочка планет.
Первая игра инкубатора `web-game`.

## Стек

- Godot 4.7.2 (GDScript, Standard), web-экспорт (Compatibility, single-threaded).
- Физика на движке: герой `RigidBody2D`, поверхность `StaticBody2D`, поле притяжения
  `Area2D`; радиальная гравитация (обратный квадрат) + суперпозиция полей (ADR 0003).
- i18n RU/EN. Монетизация — middleware (Playgama Bridge / GamePush) на этапе деплоя.
- Go-бэкенд не нужен (single-player). Go — только в `tests/smoke` (e2e).

## Команды

- `make export-web` — собрать web-билд в `build/`.
- `make test` — Godot headless открывает проект (ловим ошибки).
- `make serve` — локальный сервер (http://localhost:8000).
- `make test-e2e` — Go smoke: проверка web-билда.

### Разработка с агентом

- `make agent-run` — запуск игры с сохранением вывода и проверкой ошибок при выходе.
- `make agent-verify` — существующие headless-тесты и аудиотесты с проверкой логов.
- `make agent-capture` — ввод прыжка в реальном уровне, графический PNG и MP4 через Xvfb.

CLI печатает JSON с путём к логам и результатами в `/tmp`. Для своего нового каталога:
`python3 tools/godot_dev.py capture --out /tmp/gravity-capture-unique`.
Для capture нужны Godot, Xvfb, FFmpeg и FFprobe; для запуска нужен дисплей.
Ограничения и происхождение решений: [задача](tasks/godot-devtools/implementation.md).

В desktop-режиме обычный ▶ запуск уровня использует FMOD банк из `artifacts/fmod/orbit/Build/Desktop`; Web продолжает использовать Godot audio streams.

## Документация

- `docs/tracker.md` — трекер задач + «Resume here».
- `docs/adr/` — решения (стек/структура).
- `docs/CONTEXT.md` — термины проекта.
- `docs/animation-references.md` — выбранные референсы анимации героя.
- `docs/image-generation-workflow.md` — обязательные правила работы с референсами и генерацией изображений.
- `docs/art-pipeline.md` — связь Structural Flat reference, animation harness, утверждённого release и игровых ассетов.
- `AGENTS.md` — исполняемые правила работы агента в проекте.

## Концепт

`web-game/games/gravity-orbit.md` (в базе знаний) + `web-game/docs/dev-plan-gravity-orbit.md`.
