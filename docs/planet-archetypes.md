# Архетипы планет (L1–L5)

## Трёхслойный принцип считывания

1. **Спрайт / пул скинов** — задаёт функциональный архетип планеты (роль на уровне, тип вращения, порядок тяжести/лёгкости).
2. **Геометрия** (`radius`, `field_radius`, `gravity_strength`) — читается по размеру круга планеты и визуальному градиенту гравитационного поля.
3. **Динамические сигналы (`planet.gd`)** — на реверсивных планетах (`reversal_rate > 0`) рисуются дуга и стрелка текущего направления вращения (`#78dce8`), а перед сменой направления — жёлтая дуга предупреждения (`#ffc857`).

## Таблица архетипов (L1–L5)

| Архетип | Критерий | Текстура (`res://assets/sprites/planet/`) | Примечание |
|---|---|---|---|
| Старт (`Start`) | Стартовая планета уровня | `earth-stylized-centered.png` | Фиксирована на `Start` |
| Финиш (`Finish`) | Финишная планета уровня | `golden-honeycomb-planet.png` | Фиксирована на `Finish` |
| Реверсивная | `reversal_rate > 0` | `machine-planet.png` | Не использовать на планетах без реверса |
| Тяжёлый гигант | `radius >= 230`, `gravity_strength >= 1900`, `\|angular_speed\| <= 0.75` | `monochrome-storm-planet.png` | Медленный массивный ориентир |
| Лёгкая планета | `gravity_strength <= 1050`, `reversal_rate = 0` | `pastel-gas-planet.png` | Слабое притяжение |
| Обычная твёрдая | `reversal_rate = 0`, стандартная гравитация | Нейтральный пул: `mars-planet.png`, `rose-desert-planet.png`, `mineral-planet.png`, `marble-planet.png`, `copper-patina-planet.png`, `ocean-planet.png` | Визуальное разнообразие без ложных сигналов |

## Резерв под будущие механики

Следующие текстуры зарезервированы под особые механики и **не используются** на нейтральных планетах:

- `acid-planet.png`
- `lava-planet.png`
- `ice-planet.png`
- `obsidian-planet.png`
- `amethyst-planet.png`
- `violet-gas-planet.png`
