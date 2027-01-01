# Контракт телеметрии Gravity Orbit

## Приватность и идентификация
- `player_id`: случайный UUID v4, хранится локально (`user://telemetry_id.json` на Desktop, `localStorage['gravity_orbit_player_id_v1']` в Web).
- `platform_user_hash`: детерминированный необратимый хеш `h1_<16hex>` от `<platform>:<raw_uid>` (без сохранения имён, логинов и прочих ПДн). Если ID платформы недоступен — пустая строка.
- `session_id`: новый UUID v4 на каждый запуск игры.

## Envelope события
```json
{
  "schema_version": 1,
  "event": "level_start",
  "ts_ms": 1735419000123,
  "seq": 12,
  "player_id": "uuid",
  "session_id": "uuid",
  "platform_id": "telegram|yandex|web|desktop",
  "platform_user_hash": "h1_...",
  "lang": "ru",
  "is_mobile": false,
  "build_version": "0.1.0",
  "payload": {}
}
```

## События
| Категория | Событие | Ключевые поля `payload` |
|---|---|---|
| Сессия | `session_start` | `max_unlocked_level`, `unlocked_count` |
| Сессия | `visibility_changed` | `hidden` |
| Сессия | `session_end` | `reason`, `duration_sec` |
| Уровень | `level_start` | `run_id`, `level_key`, `level_number`, `is_bonus`, `challenge_type`, `attempt_number`, `start_reason` |
| Уровень | `level_complete` | `run_id`, `level_key`, `elapsed_sec`, `active_play_sec`, `pause_sec`, `score`, `max_score`, `lives_left`, `jumps`, `weak_cancels`, `deaths`, `revive_used`, `is_new_best_time`, `is_new_best_score` |
| Уровень | `level_fail` | `run_id`, `level_key`, `reason` (`lives_depleted`/`timeout`), `elapsed_sec`, `score`, `max_score`, `last_planet_id`, `last_checkpoint_id` |
| Уровень | `level_exit` | `run_id`, `level_key`, `reason` (`restart`/`switch`/`level_select`/`session_end`), `elapsed_sec`, `score`, `max_score`, `last_planet_id`, `last_checkpoint_id`, `lives_left` |
| Геймплей | `charge_cancel` | `run_id`, `level_key`, `planet_id`, `charge_ratio` |
| Геймплей | `jump_takeoff` | `run_id`, `level_key`, `planet_id`, `charge_ratio`, `jump_speed`, `wait_on_planet_sec` |
| Геймплей | `planet_landed` | `run_id`, `level_key`, `from_planet`, `to_planet`, `flight_sec`, `is_new_planet`, `is_checkpoint`, `lantern_lit`, `score`, `max_score` |
| Геймплей | `stuck_signal` | `run_id`, `level_key`, `planet_id`, `kind` (`wait_idle`/`same_planet_loop`/`checkpoint_deaths`/`weak_charge_loop`), `value` |
| Смерти / Revive | `life_lost` | `run_id`, `level_key`, `reason` (`map_bounds`/`void_flight`/`unknown`), `from_planet`, `checkpoint_id`, `flight_sec`, `charge_ratio`, `lives_left` |
| Смерти / Revive | `revive_used` | `run_id`, `level_key`, `checkpoint_id` |
| UI / Пауза | `pause_opened`, `pause_resumed` | `run_id`, `level_key`, `pause_sec` (для `resumed`) |
| UI / Пауза | `level_select_opened` | `from_level_key`, `was_completed` |
| Реклама | `ad_offer_shown` | `ad_type`, `placement`, `level_key` |
| Реклама | `ad_result` | `ad_type`, `placement`, `outcome` (`completed`/`failed`/`skipped`), `duration_ms` |
| Экономика (на вырост) | `currency_earned` | `currency`, `amount`, `source`, `balance_after` |
| Экономика (на вырост) | `currency_spent` | `currency`, `amount`, `sink`, `item_id`, `balance_after` |
| Экономика (на вырост) | `purchase` | `stage` (`started`/`completed`/`failed`/`cancelled`), `product_id`, `price`, `currency` |

## Транспорты
1. **HTTP-коллектор (`POST /v1/events`)**: JSON-батч `{"events": [...]}` через `fetch` / `navigator.sendBeacon`.
2. **Яндекс.Метрика**: `ym(counterId, 'reachGoal', ...)` для ключевых вех (`level_complete`, `level_fail`, `ad_rewarded`), если задан `ymCounterId`.
3. **Локальный JSONL**: запись построчно в `user://telemetry/events.jsonl` или путь из `GRAVITY_ORBIT_TELEMETRY_LOG` (на Desktop/в тестах).
