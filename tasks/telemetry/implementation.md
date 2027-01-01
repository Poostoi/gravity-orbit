# Реализация телеметрии

## Клиент (Godot + Web JS)
- [game/scripts/telemetry.gd](../../game/scripts/telemetry.gd) — Autoload `Telemetry`: генерация/хранение `player_id` (UUID v4), `session_id`, монотонный `seq`, трекинг активного забега, детекторы `stuck_signal` (`wait_idle`, `weak_charge_loop`, `same_planet_loop`, `checkpoint_deaths`), очередь и батчинг (`flush_interval_sec=5.0`, `max_batch_size=20`), API экономики (`track_currency_earned`, `track_currency_spent`, `track_purchase`), локальная запись JSONL (Desktop/тесты).
- [game/project.godot](../../game/project.godot) — регистрация Autoload `Telemetry`.
- [game/scripts/hero.gd](../../game/scripts/hero.gd) — сигнал `charge_cancelled(charge_ratio)` и `last_takeoff_charge_ratio`.
- [game/scripts/level.gd](../../game/scripts/level.gd) — трекинг времени простоя на поверхности (`wait_idle`), взлётов, посадок, потерь жизней с причиной (`map_bounds`, `void_flight`), `revive` и `timeout`.
- [game/scripts/game.gd](../../game/scripts/game.gd) — `session_start`, `begin_level_run` (обычные и бонусные уровни), `level_complete`, `level_exit`, `level_select_opened`.
- [game/scripts/game_ui.gd](../../game/scripts/game_ui.gd) — `pause_opened`/`pause_resumed`, `ad_offer_shown`.
- [game/scripts/platform_bridge.gd](../../game/scripts/platform_bridge.gd) — методы `get_player_id`, `get_platform_user_hash`, `send_telemetry_batch`, `track_platform_goal`, замер длительности и результата рекламы (`ad_result`), сброс очереди при `visibility_changed(true)`.
- [game/export_presets.cfg](../../game/export_presets.cfg) — JS-мост `window.GravityPlatform`: `localStorage` UUID, необратимый хеш `h1_<16hex>` для Telegram/Yandex, `fetch`/`navigator.sendBeacon`, динамическая инициализация и `reachGoal` Яндекс.Метрики.
- [tools/build_web.py](../../tools/build_web.py), [.env.example](../../.env.example) — поля `telemetryEnabled`, `telemetryEndpoint`, `telemetryApiKey`, `ymCounterId` в публичном `config.js`.

## Бэкенд-коллектор (Go stdlib)
- [services/telemetry/cmd/collector/main.go](../../services/telemetry/cmd/collector/main.go) — HTTP-сервер с таймаутами и graceful shutdown (`:8090`).
- [services/telemetry/internal/httpapi/handler.go](../../services/telemetry/internal/httpapi/handler.go) — `POST /v1/events`, `GET /v1/summary`, `GET /healthz`, CORS, `X-API-Key`, лимиты тела и батча.
- [services/telemetry/internal/store/jsonl.go](../../services/telemetry/internal/store/jsonl.go) — потокобезопасное хранилище с дневной UTC-ротацией `events-YYYY-MM-DD.jsonl` и агрегацией сводки.
- [services/telemetry/internal/model/event.go](../../services/telemetry/internal/model/event.go) — строгие структуры без `map[string]any`.

## Анализатор (Python stdlib + SQLite)
- [tools/telemetry_report.py](../../tools/telemetry_report.py) — чтение `*.jsonl`, отчёты Markdown/JSON (воронка уровней, медиана/P90 времени, попытки до победы, проблемные планеты, drop-off, реклама, экономика, игроки) и экспорт в SQLite (`events`, `players`, `sessions`, `level_runs`).
