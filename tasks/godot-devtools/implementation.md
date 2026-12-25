# Реализация и источники

[Суть](contract.md) · [Поведение](behavior.md) · [Приёмка](acceptance.md)

## Выбранный набор

| Часть | Решение |
|---|---|
| Запуск и диагностика | tools/godot_dev.py сохраняет вывод, проверяет код и ошибки |
| Механика | Используются существующие tests/godot и Makefile; отдельный сценарий передаёт InputEventAction в уровень |
| Изображение и видео | tests/godot/agent_capture.gd получает кадры viewport под Xvfb; FFmpeg кодирует их, FFprobe проверяет файл |
| Маршрутизация | .agents/skills/gravity-orbit-godot/SKILL.md направляет к нужному источнику только при соответствующей задаче |
| Сцены и ассеты | Исходные сцены Godot и действующий art-pipeline; живой API редактора не установлен |

Код написан для проекта. Из кандидатов адаптированы идеи маршрутизации,
проверки логов и графического захвата; чужие файлы и зависимости не скопированы.
Генерация изображений и звука остаётся в действующих процессах проекта;
платные API не настроены.

## Проверка кандидатов

Снимки изучены 15.12.2026. SHA — точная ревизия checkout, дата — дата коммита.
Названия файлов ниже относятся к соответствующему репозиторию по ссылке.
Лицензии указаны по файлам checkout; отсутствие лицензии запрещает копирование.

| Репозиторий / ревизия / лицензия | Изученные источники и решение |
|---|---|
| [godogen](https://github.com/htdt/godogen) 07eaa1d11e82dc15bfdee1fcda994ec09cb6d965, 21.11, MIT | skills/engine-guide/godot-gdscript.md, SKILL.md, skills/asset-gen/scripts/asset_gen.py: адаптирован принцип проверки вывода и графического захвата; генераторы и API не подключены |
| [awesome-gamedev-agent-skills](https://github.com/gamedev-skills/awesome-gamedev-agent-skills) b673603e9cbb12c02bf8efe8f21881bbfeeae2e5, 15.12, Apache-2.0 | router/SKILL.md, skills/godot/godot-gdscript-headless-testing/SKILL.md: адаптирован выбор источника по задаче и проверка завершения; коллекция не установлена |
| [godot-game-harness](https://github.com/jonathancaruso/godot-game-harness) 8f4fdf4262b6697f6aacf051c0f927744d81e263, 08.07, MIT | tools/screenshotter.gd, tests/run_tests.gd, Makefile: проверен подход Xvfb; make test дал 1 suite / 6 assertions, make shot создал PNG; автозагрузка в игру не перенесена |
| [godot-game-dev-skill](https://github.com/MarcoPaoletta/godot-game-dev-skill) SHA и лицензия недоступны | В индексе доступны README и game-dev/SKILL.md; GitHub API и raw отвечают 404, clone требует credentials. Полный исходник и ревизия не подтверждены; ничего не заимствовано |
| [godot-game-pipeline](https://github.com/ForTe13X/godot-game-pipeline) 9c206782d1da44dc32dff471d1c56ae53e9233f6, 05.07, MIT | scripts/make_video.sh, references/recording-pipeline.md: адаптирована идея графического видео; Docker, озвучка, дополнительные игровые hooks не нужны |
| [game-ai-sdlc](https://github.com/amramos/game-ai-sdlc) 3ef3fae63dcac5ebef7b59aca754d0894c441000, 02.12, MIT | scripts/install_codex.py, plugins/game-sdlc-godot/skills/godot-debug/SKILL.md, setup-godot/scripts/instantiate.py: шаблон и роли дублируют Workbench и правила проекта |
| [godot-mcp (SrDarkoll)](https://github.com/SrDarkoll/godot-mcp) 3284745212f1c70342e379b64be95453457e3aad, 07.11, MIT | packages/server/src/headless/headless-process-manager.ts, packages/server/src/project/project-lease.ts: есть live API, но заявленная поддержка Windows, Godot 4.6.3; project lease отклоняет Linux. Существующие CLI покрывают запуск и тесты |
| [godot-skill](https://github.com/haxqer/godot-skill) 037c03e9858ae748bf66c010aeb9942dbe9b93d6, 23.09, MIT | skill/godot/scripts/debug/run_project.py, run_scenario.py, scripts/test/run_tests.py, references/testing.md: адаптирована идея результата с логами; универсальный dispatcher и второй runner дублируют проект |
| [gdUnit4](https://github.com/godot-gdunit-labs/gdUnit4) 6f12264eb3247fba0f0f24a653728392f285ef23, 14.12, MIT | addons/gdUnit4/src/GdUnitAssert.gd, src/reporters/xml/JUnitXmlReportWriter.gd: полноценный framework и отчёты требуют установки addon; действующие GDScript-проверки покрывают текущие сценарии |
| [gdUnit4Net](https://github.com/godot-gdunit-labs/gdUnit4Net) c37f8eab8b8032aa896c89a6be01c287306dfc25, 09.12, MIT | TestAdapter/src/GdUnit4TestDiscoverer.cs, Api/GdUnit4Api.csproj: .NET test adapter для C#; проект использует GDScript |
| [godot-mcp (OREBRON)](https://github.com/OREBRON/godot-mcp) ff65bf18f128dbf471336b9710b9ddfe468ca7ce, 10.12, лицензия отсутствует | internal/server/tools_game.go, internal/godot/tests.go, addons/godot_mcp/bridge_server.gd, go.mod: live editor и runtime bridge полезны, но требуют сервера и addon; go.mod требует Go 1.27.3 (локально 1.26.6). Код не копировался |

MCP даёт интерактивное редактирование узлов и управление живой игрой; локальный
сценарий покрывает только заданный ввод и снимки. При необходимости live editor
API потребуется отдельный выбор и проверка совместимости. У gdUnit4 есть
дополнительные assertions, отчёты и discovery; их подключение имеет смысл при
расширении существующего набора.
