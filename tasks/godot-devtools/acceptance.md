# Приёмка

[Суть](contract.md) · [Поведение](behavior.md) · [Реализация](implementation.md)

Критерии: успешные существующие тесты, графический запуск уровня с проверенным
вводом, непустые PNG и MP4, проверка skill и отсутствие изменений игровой логики.

## Проверено 15.12.2026

| Проверка | Результат |
|---|---|
| python3 tools/godot_dev.py verify | PASS, exit 0: gameplay, level design, progression, audio; progression 29 проверок. Исходные логи: /tmp/gravity-devtools-verify-2 |
| python3 tools/godot_dev.py capture | PASS, exit 0: 4 проверки, 70 графических кадров, один отрыв после ввода. PNG: /tmp/gravity-devtools-capture-1/frames/gameplay.png; MP4: /tmp/gravity-devtools-capture-1/gameplay.mp4 |
| Запуск с ограничением 60 кадров | PASS, exit 0: /tmp/gravity-devtools-run-1/run.log |
| FFprobe | 1280 × 720, 70 кадров, 2,33 с; видео без звука |
| Проверка skill и синтаксиса | quick_validate.py, компиляция Python и разбор task.json — exit 0 |

Первый verify завершился exit 1: gate обнаружил ошибки FMOD/ALSA в sandbox
и ошибки освобождения ресурсов при выходе. Повторный прогон с виртуальным
ALSA вне sandbox прошёл; первоначальный лог сохранён в /tmp/gravity-devtools-verify-1.
Xvfb и локальный сокет FMOD требуют доступной среды. Просмотрен PNG; оценка
ощущения и полный человеческий проход остаются открытыми.

После review исправлены цель make по умолчанию, очистка группы процессов при
таймауте и пути сценариев Workbench. Проверка таймаута с дочерним процессом,
make -n и ссылки сценариев прошли. Повторные verify и capture прошли с exit 0.
Логи находятся в /tmp/gravity-devtools-verify-review и
/tmp/gravity-devtools-capture-review. PNG и MP4 лежат в последнем каталоге.
