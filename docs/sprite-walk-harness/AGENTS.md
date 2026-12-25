# AI animation harness (sprite-walk-harness)

Этот harness — источник истины для дизайна героя Gravity Orbit. Он живёт внутри репозитория
gravity-orbit (`docs/sprite-walk-harness/`), чтобы проект был самодостаточным.

В новом чате начни с `START_HERE.md` и команды `scripts/harness.py status`.
Текущий выпуск и входы задаёт `profile.json`.

Перед работой также прочитай `ASSET_STRUCTURE.md`. Он фиксирует главный Structural Flat reference,
различие между character reference, run, release и игровой копией. Нельзя определять главный
дизайн по имени или дате файла в игровом проекте.

## Обязательное правило walk-cycle

Для любой генерации, правки, оценки или сборки спрайтов ходьбы:

1. Сначала прочитай `.agents/skills/sprite-walk-harness/SKILL.md` и используй описанный там процесс.
2. До генерации выполни `python3 scripts/harness.py preflight <phase>` из корня harness.
3. Не генерируй финальный кадр без character reference, pose guide и manifest запуска.
4. Проверяй результат строго в порядке P0 → P1 → P2 → P3.
5. Сохраняй точный промпт, результат и заключение в `runs/`.
6. Не подменяй непрерывность ролей ног вторичными замечаниями о высоте пятки или мелких деталях.
7. Не собирай лист из неутверждённых кадров.

## Другие анимации героя

Для `charge`, `launch`, `fly_up`, `fall`, `land` и других анимаций создавай отдельную спецификацию
и отдельные runs в harness. Walk-cycle phases и архивный `PROMPT_TEMPLATE.md` не используются как
готовый промпт новой анимации. Character reference при этом берётся из активного `profile.json` —
сейчас это Structural Flat v6.
