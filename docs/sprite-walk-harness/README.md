# Sprite Walk Harness

Актуальный вход: [START_HERE.md](START_HERE.md), карта ассетов: [ASSET_STRUCTURE.md](ASSET_STRUCTURE.md), профиль: [profile.json](profile.json).
Сначала запускай `python3 sprite-walk-harness/scripts/harness.py status`.
`assemble` воспроизводит принятый выпуск в spritesheet_rebuilt.png с проверкой RGBA.
`assemble --draft --columns 4` собирает исходные accepted/ в отдельный черновик.
Новые запуски копируют точные промпты из профиля; `--repeat-run RUN_ID` повторяет
конкретные входы/текст. Пользовательское принятие: `evaluate RUN_ID accept --user-approved --notes "..."`.
Старые команды make_pose_guides и шаблоны ниже относятся к ранним экспериментам;
для текущего профиля используются фотографии, не генерируй схемы автоматически.

Harness хранит утверждённую модель движения, создаёт воспроизводимые промпты и не позволяет забыть результаты предыдущих попыток.

OpenCode читает skill из `.opencode/skills`. Для появления того же skill в селекторе Codex CLI один раз выполни:

```bash
sh sprite-walk-harness/scripts/install_codex_skill.sh
```

Без этой ссылки Codex всё равно получает обязательный процесс через `AGENTS.md`, но skill может не отображаться в `/skills`.

## Быстрый запуск

```bash
python3 sprite-walk-harness/scripts/harness.py register-character /path/to/reference.png
python3 sprite-walk-harness/scripts/make_pose_guides.py
python3 sprite-walk-harness/scripts/harness.py preflight 2
python3 sprite-walk-harness/scripts/harness.py new-run 2
```

`register-character` копирует исходник внутрь области как `character/hero_reference.png`. Существующий референс или принятый кадр не перезаписываются без флага `--replace`.

После генерации сохрани изображение в директорию запуска как `result.png`, затем:

```bash
python3 sprite-walk-harness/scripts/harness.py evaluate RUN_ID reject \
  --failed P0 --notes "Правая маховая нога оказалась в контактной позе"
```

Принятый кадр:

```bash
python3 sprite-walk-harness/scripts/harness.py evaluate RUN_ID accept \
  --notes "Роли ног и противофаза рук соблюдены"
```

Сборка:

```bash
python3 sprite-walk-harness/scripts/harness.py assemble
```

## Файлы

- `LOCKED_RULES.md` — утверждённые инварианты.
- `phases.yaml` — машинно-читаемая последовательность и суставы манекена.
- `PROMPT_TEMPLATE.md` — структура задания генератору.
- `EVALUATION.md` — критерии P0–P3.
- `RESEARCH.md` — проверенные выводы, неудачные методы и открытые гипотезы.
- `runs/` — точный журнал попыток.
- `accepted/` — только утверждённые кадры.
- `rejected/` — отклонённые результаты после оценки.
