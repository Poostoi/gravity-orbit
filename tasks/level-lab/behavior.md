# Поведение Level Lab

## Основные команды CLI

| Команда | Назначение | Артефакты |
|---|---|---|
| `audit <dir_or_tscn>` | Анализ существующих `.tscn` (включая сравнение разнообразия кампании) | `report.json`, `campaign.json`, `sheet.png` |
| `eval --spec <file>` | Оценка одного `level_spec.json` или `.tscn` | `report.json`, `map.png` |
| `sweep --spec <json> --grid ...` | Пакетный перебор параметров/вариаций с отбором топ-K разных вариантов (и опциональным `--stress-runs N`) | `manifest.json`, `report.json`, `sheet.png`, `variants/<id>/spec.json` |
| `stress --spec <file>` | Детерминированная стресс-симуляция (5 ботов × 3 пилота, опционально `--compare <spec_b>`) | `stress_report.json`, `stress_report.md`, `comparison.json`, `comparison.md` |
| `export --spec <json> --out <tscn>` | Компиляция и экспорт уровня в чистый Godot `.tscn` | `.tscn` + отчёт preflight |
| `play --spec <json_or_tscn>` | Запуск интерактивной сцены `LevelLab` в Godot | Живой плейтест, правка и сохранение в JSON (`Ctrl+S`) |

## Метрики оценки

- **Жёсткие гейты:** проходимость, отсутствие 1–2-хоп шорткатов, анти-софтлок, зазор поверхностей `> 150 px`, вхождение всех полей в `MapBounds`.
- **Качество механик:** `full_charge_cheese_ratio`, `precision_jumps_count`, `trap_escape_full_charge_deg` (проверка, держит ли гигант на полном заряде), `catapult_required`, `pendulum_window_quality`, `slingshot_max_bend_deg`.
- **Карта и разнообразие:** `distinct_routes_count`, `dead_end_lanterns`, `lantern_below_ratio`, `direction_deg`, `path_curvature_deg`, `max_flight_distance_px`, `open_void_flight_ratio`, `next_hop_visible_ratio`, `campaign_similarity_score`.

## Интерактивный полигон (`play`)

- `1–9` / `[` `]` — мгновенный телепорт героя на выбранную планету.
- `T` — переключение оверлея физических траекторий и окон вылета.
- `O` — общий вид всей карты vs игровая камера.
- `E` — режим перетаскивания планет мышкой; клик выбирает планету для панели параметров.
- `R` — рестарт/возврат на текущую планету; `Ctrl+S` — сохранение обратно в `spec.json`.
