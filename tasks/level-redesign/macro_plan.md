# Макро-план редизайна кампании Gravity Orbit (L1–L10)

Дата: 2026-12-26  
Источники аудита: `/tmp/gravity-level-lab-audit/report.json`, `/tmp/gravity-level-lab-audit/campaign.json`

---

## 1. Итоги аудита текущих сцен L1–L10

- **Проходимость и гейты:** только 3 из 10 уровней (L3, L8, L10) проходят базовые гейты; средний балл кампании `23.38 / 100`.
- **1–2-хоп шорткаты:** 7 из 10 уровней (L1, L2, L4, L5, L6, L7, L9) проваливают жёсткий гейт (`min_hops = 2`).
- **Монотонность направления:** `direction_spread_deg = 5.8°` — все 10 уровней идут слева направо в полосе `-6.0° .. -0.2°`.
- **Копипаста связок и фонарей:** пары `L9–L10` (`0.93`), `L4–L7` (`0.90`), `L3–L4` (`0.88`), `L7–L10` (`0.86`), `L5–L8` (`0.84`) дублируют шаблон `Fragile/Ice + Repulsor + Route`; на 4 уровнях (L1, L5, L6, L8) `100%` фонарей ниже старта.
- **Видимость следующего хопа:** ни один уровень не достигает порога `next_hop_visible_ratio >= 0.85` (факт `0%–67%`).
- **Механики не «кусаются»:**
  - `Giant` на всех 5 уровнях (L2, L5, L8, L9, L10) имеет `gravity_strength = 2100.0`, `field_radius = 600–625` → `escape_full_charge_deg = 102°–150°` (при норме `<= 6°`).
  - `Pendulum` (`reversal_rate > 0`) полностью отсутствует в кампании.
  - `Catapult` на L10 не обязательна (`catapult_required = false`).

---

## 2. Вердикт по коду игры и пробелы `tools/level_lab/blocks.py`

### Код игры (`hero.gd`, `planet.gd`, `level.gd`)
**Правки кода игры не требуются.** Все требования к «кусачим» механикам полностью обеспечиваются параметрами `PlanetDef`:
- **Дозирование заряда (`full_charge_cheese_ratio <= 0.55`):** дистанции, размер полей и овершут-опасности (`repulsor` / выход за `MapBounds` / поле гиганта за целью).
- **Ловушка-гигант (`escape_full_charge_deg <= 6°`):** `gravity_strength >= 3400.0`, `field_radius >= 680.0`, `radius ≈ 220–260` (при `HERO_MAX_JUMP_SPEED = 900 px/s`).
- **Трамплин (`catapult_required == true`, `>= 1200 px`):** `launch_sector_boost = 1.40–1.55` и перелёт `1350–1750 px`.
- **Маятник (`is_meaningful_pendulum == true`):** `reversal_rate = 1.80–2.20` (механика уже поддержана в физике).
- **Видимость в камере (`next_hop_visible_ratio >= 0.85`):** при зарядке (`zoom = 0.65`) окно камеры `~2954 × 1662 px` (`half_w ≈ 1477 px`, `half_h ≈ 831 px`). Длинные перелёты `>= 1200 px` ориентировать по горизонтали/диагонали либо обеспечивать перекрытие окна краем `field_radius` следующей планеты.

### Недостающие возможности в `tools/level_lab/blocks.py` (зафиксировано для Чата 2)
1. **`geometry_variant` не работает в 4 из 8 блоков:** сейчас `lat_k` (`line`, `arc`, `stagger`, `counter_curve`) используют только `neutral_step`, `precision_dose`, `pendulum_window`, `catapult_leap`; нужно подключить его в `giant_slingshot`, `split_fork`, `repulsor_bend`, `ferry_crossing`.
2. **Расширенная сквозная развилка (`split_fork`):** добавить поддержку модификаторов на обеих ветках (`upper_mod`, `lower_mod`: `neutral`, `fragile`, `pendulum`, `repulsor_guard`, `ferry`), 2-шаговую рискованную ветку и явное схождение к общему узлу (`rejoin_node`) для честных `distinct_routes_count >= 2` без тупиков.
3. **Позиционирование фонарей (`lantern_target` / `lantern_side`):** в `giant_slingshot` и других блоках дать выбор размещения фонаря (`outer_guide`, `escape_helper`, `above`, `outer_arc`, `risky_branch`), чтобы системно держать `lantern_below_ratio <= 0.5` и `dead_end_lanterns == 0`.
4. **Комбо-блоки для L8–L10:** либо поддержка опциональных модификаторов (`crumble_time`, `reversal_rate`) на узлах существующих блоков, либо отдельные блоки `catapult_into_slingshot` и `ferry_pendulum_chain`.
5. **Терминология `Ice` vs `Fragile`:** отдельной физики скольжения нет (`ice-planet.png` = `crumble_time > 0`); в спецификациях явно использовать `fragile` (хрупкий лёд).

---

## 3. Макро-план кампании L1–L10

Общие обязательные гейты для всех уровней:
- `min_hops >= 3` (цель `4–6`, 0 шорткатов за 1–2 хопа)
- `max_flight_distance_px >= 1200`, `open_void_flight_ratio >= 0.30`
- `distinct_routes_count >= 2`, `dead_end_lanterns == 0`, `lantern_below_ratio <= 0.50`
- `full_charge_cheese_ratio <= 0.55`
- `next_hop_visible_ratio >= 0.85`
- Разброс направлений кампании: от `-68°` до `+46°` (`direction_spread_deg ≈ 114°` против `5.8°` ранее).

| L | Название | `macro_shape` | Старт (°) | Ключевая идея и механики | Блоки и роли | Фонари (кол-во и расположение) | Целевые метрики | Анти-повтор с соседями |
| :-: | :--- | :--- | :-: | :--- | :--- | :--- | :--- | :--- |
| **L1** | Первый импульс | `diagonal_ne` | `-32°` | База без спец-модификаторов: дозирование заряда, первая сквозная развилка и первый длинный открытый перелёт. | 1) `precision_dose` (`arc`) — дозирование;<br>2) `split_fork` (`neutral`/`neutral`, `risky` сверху) — развилка;<br>3) `neutral_step` (`stagger`, `gap 1260`) — длинный перелёт;<br>4) `precision_dose` (`counter_curve`) — заход на финиш. | **2**: на верхней ветке развилки (выше старта) и на дальнем якоре открытого перелёта. | `hops: 4–5`, `routes >= 2`, `cheese <= 0.45`, `void >= 0.35`, `flight >= 1250`, `vis >= 0.90`. | Старт кампании; чистая базовая физика. |
| **L2** | Гравитационная праща | `climb_up` | `-68°` | Вертикальный подъём и знакомство с **Giant** как реальной ловушкой: обход по дуге пращи (полный заряд не выпускает из гиганта). | 1) `precision_dose` (`line`) — вход на подъём;<br>2) `giant_slingshot` (`g=3500`, `outer_guide=true`, `escape_helper=fragile`) — праща вокруг гиганта;<br>3) `neutral_step` (`arc`, длинный выход по диагонали `>=1250`);<br>4) `precision_dose` (`stagger`) — финишный дозированный прыжок. | **2**: на `outer_guide` дуги пращи (сбоку-сверху) и на альтернативной верхней траектории выхода. | `hops: 4–5`, `escape_full <= 6°`, `routes >= 2`, `cheese <= 0.45`, `void >= 0.35`, `vis >= 0.85`. | Резкий поворот с `-32°` на вертикальный `-68°`; введён `Giant`, нет `split_fork`. |
| **L3** | Тонкий лёд | `arc_down` | `+46°` | Дуга вниз-вправо с введением **Fragile** (`crumble_time 2.0–2.6s`): быстрый темп на верхней хрупкой ветке vs спокойная нижняя дуга. | 1) `neutral_step` (`arc`) — разгон на спуск;<br>2) `split_fork` (`upper_mod=fragile`, `mirror=-1`) — хрупкая верхняя дуга vs безопасный низ;<br>3) `precision_dose` (`stagger`, `overshoot_hazard=none`, длинный перелёт `>=1250`);<br>4) `neutral_step` (`counter_curve`, `fragile`) — финальный ритм-прыжок. | **3**: два на верхней/внешней хрупкой ветке, один на боковом якоре спуска (`below_ratio <= 0.34`). | `hops: 4–6`, `routes >= 2`, `cheese <= 0.50`, `void >= 0.35`, `vis >= 0.85`. | Инверсия направления (`+46°` вместо `-68°`); `Fragile` вместо `Giant`, без `Repulsor`. |
| **L4** | Обратный маятник | `s_curve` | `-28°` | S-образная трасса: введение **Pendulum** (`reversal_rate 1.9–2.1`) с узким окном короткого заряда + **Repulsor** как изгиб на втором повороте. | 1) `pendulum_window` (`arc`, `reversal_rate=1.95`) — знакомство с окном разворота;<br>2) `repulsor_bend` (`mirror=1`, `turn_deg=48°`) — отталкивающий изгиб + длинный перелёт `>=1250`;<br>3) `split_fork` (`upper_mod=pendulum`) — сквозная развилка маятник vs обход;<br>4) `precision_dose` (`line`) — дозирование к финишу. | **3**: на выходе из первого маятника (сверху), на внешней дуге репульсора (сбоку) и на ветке маятника в развилке. | `hops: 5–6`, `is_meaningful_pendulum == true`, `routes >= 2`, `cheese <= 0.45`, `void >= 0.35`, `vis >= 0.85`. | S-кривая вместо `arc_down`; нет `Fragile` (разрушаем связку `Ice+Repulsor`), фокус на `Pendulum`. |
| **L5** | Две орбиты | `diamond_split` | `-10°` | Мид-босс кампании (ромб): две равноценные сквозные ветки от старта к слиянию — верхняя через **Giant** (праща), нижняя через **Pendulum + Repulsor**. | 1) `split_fork` (макро-расход на 2 маршрута);<br>2а) Верх: `giant_slingshot` (`g=3550`, `outer_guide=true`, длинный выход `>=1300`);<br>2б) Низ: `pendulum_window` (`reversal_rate=2.0`) + `repulsor_bend` (`mirror=-1`);<br>3) `precision_dose` (`counter_curve`, `overshoot_hazard=repulsor`) — общее слияние и финиш. | **3**: на `outer_guide` верхней пращи, на боковом входе развилки и на выходе нижней ветки (`below_ratio <= 0.34`). | `hops: 4–6`, `routes >= 3`, `escape_full <= 6°`, `is_meaningful_pendulum == true`, `cheese <= 0.45`, `void >= 0.38`. | Ромб вместо S-кривой; симметричный выбор стиля прохождения (праща vs тайминг), без `Fragile`. |
| **L6** | Космический паром | `diagonal_se` | `+36°` | Диагональный спуск и чистое знакомство с **Ferry / Orbit** (`along` и `ellipse`): длинные открытые перелёты (`>=1350 px`) в тайминг движущейся планеты. | 1) `precision_dose` (`line`) — выход на причал;<br>2) `ferry_crossing` (`orbit_mode=along`, пролёт `>=1350`) — линейный паром;<br>3) `split_fork` (`mirror=1`) — верхний обходной островок с фонарём vs прямой ход к эллиптическому парому;<br>4) `ferry_crossing` (`orbit_mode=ellipse`) — финишная переправа. | **3**: на верхнем островке развилки, на внешнем апексе орбиты и на боковом якоре (`below_ratio <= 0.34`). | `hops: 4–6`, `routes >= 2`, `cheese <= 0.50`, `void >= 0.40`, `flight >= 1350`, `vis >= 0.85`. | Резкая смена на `+36°` и новая механика `Ferry`; ни `Giant`, ни `Pendulum`, ни `Repulsor`. |
| **L7** | Отражение в пустоте | `arc_up` | `-54°` | Высокая дуга вверх-вправо с загибом вниз: комбо **Repulsor + Ferry + Fragile** — рикошет в тайминг парома и рискованная верхняя хрупкая дуга. | 1) `repulsor_bend` (`mirror=-1`, `turn_deg=35°`) — рикошет на верхнюю дугу;<br>2) `ferry_crossing` (`orbit_mode=ellipse`, длинный пролёт `>=1300`) — перехват в верхней точке;<br>3) `split_fork` (`upper_mod=fragile`) — быстрая верхняя хрупкая ветка с фонарём vs нижний обход;<br>4) `precision_dose` (`stagger`, `overshoot_hazard=repulsor`) — дозирование на спуске к финишу. | **3**: на вершине дуги репульсора, на верхней хрупкой ветке и на боковом выходе перед финишем (`below_ratio == 0.0`). | `hops: 5–6`, `routes >= 2`, `cheese <= 0.45`, `void >= 0.38`, `vis >= 0.85`. | Взлёт `-54°` вместо спуска `+36°`; единственное сочетание `Repulsor+Ferry+Fragile` до финала, без `Giant`. |
| **L8** | Прыжок трамплина | `diagonal_ne` | `-22°` | Введение **Catapult** (`boost=1.45x`, `catapult_required=true`, перелёт `1450–1650 px`): дозированный выход на трамплин, гигантский бросок через пустоту, затем **Pendulum**. | 1) `precision_dose` (`counter_curve`) — точный выход на сектор трамплина;<br>2) `catapult_leap` (`boost=1.45`, `gap_out=1520`, `stagger`) — обязательный длинный буст-перелёт;<br>3) `split_fork` (`upper_mod=pendulum`) — верхний маятник с фонарём vs нижний обход;<br>4) `pendulum_window` (`reversal_rate=2.05`, `arc`) — финишный тайминг. | **3**: на верхней точке после трамплина, на ветке маятника и на боковом якоре (`below_ratio <= 0.34`). | `hops: 4–6`, `catapult_required == true`, `flight >= 1450`, `is_meaningful_pendulum == true`, `routes >= 2`, `cheese <= 0.45`. | Новая механика `Catapult`; нет `Ferry`, `Repulsor`, `Fragile` и `Giant` — чистое пространство и длинный прыжок. |
| **L9** | Спираль гигантов | `spiral_out` | `-48°` | Раскручивающаяся спираль: продвинутое комбо **Catapult → Giant Slingshot → Ferry**. Трамплин запускает героя по касательной в пращу гиганта-ловушки. | 1) `catapult_leap` (`boost=1.48`, `gap_out=1500`, `arc`) — бросок в зону пращи;<br>2) `giant_slingshot` (`g=3600`, `outer_guide=true`, `escape_helper=fragile`) — гравитационный разворот по спирали;<br>3) `ferry_crossing` (`orbit_mode=along`, `mirror=-1`) — перехват на внешнем витке;<br>4) `precision_dose` (`stagger`, `overshoot_hazard=repulsor`) — точная посадка на финиш. | **4**: на `outer_guide` гиганта, на боковом кармане после трамплина, на внешнем витке спирали и на альтернативном выходе (`below_ratio <= 0.25`). | `hops: 5–7`, `catapult_required == true`, `escape_full <= 6°`, `flight >= 1500`, `routes >= 2`, `cheese <= 0.40`, `void >= 0.42`. | Уникальная форма `spiral_out`; без `Pendulum` (в отличие от L8), комбо `Catapult+Giant+Ferry`. |
| **L10** | Финальный аккорд | `s_curve` (инвертированная) | `+40°` | Финал кампании (старт вниз-вправо, затем мощный взлёт): две полноценные сквозные ветки с проверкой всех механик и финальным трамплином через пращу. | 1) `pendulum_window` (`reversal_rate=2.15`, `arc`) — входной фильтр тайминга;<br>2) `split_fork` (макро-развилка: верх `ferry_crossing` + `fragile`, низ `repulsor_bend` + `precision_dose`);<br>3) `catapult_leap` (`boost=1.50`, `gap_out=1580`, `counter_curve`) — длинный бросок вверх-вправо;<br>4) `giant_slingshot` (`g=3650`, `outer_guide=true`, `escape_helper=fragile`) — финальная праща к финишу. | **4**: по одному на каждой ветке развилки (верх и бок), один на `outer_guide` финальной пращи, один на верхнем якоре перед трамплином (`below_ratio <= 0.25`). | `hops: 6–8`, `routes >= 3`, `catapult_required == true`, `escape_full <= 6°`, `is_meaningful_pendulum == true`, `flight >= 1550`, `cheese <= 0.40`, `void >= 0.40`, `vis >= 0.85`. | Инвертированный старт `+40°` vs `-48°` на L9 и `-28°` на L4; синтез всей кампании без копипасты L9. |

---

## 4. Рекомендации по исполнению в Чате 2

1. Начинать с **L1** по стартовому конфигу из `l1_l10_macro_plan.json`: прогнать `eval`, затем `sweep --grid` по `gap`, `spread`, `geometry_variant` и убедиться в прохождении всех гейтов (включая `next_hop_visible_ratio >= 0.85` и `min_hops >= 3`).
2. Перед сборкой L2 и L5 доработать в `tools/level_lab/blocks.py` поддержку `geometry_variant` для оставшихся 4 блоков и выбор позиции фонаря в `giant_slingshot` / `split_fork`.
3. После каждого нового уровня прогонять `audit` по накопленному набору сцен, чтобы контролировать `campaign_similarity_score < 0.70` между любыми парами и `direction_spread_deg > 90°`.
