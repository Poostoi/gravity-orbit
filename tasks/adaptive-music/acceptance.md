# Приёмка

## Автоматические проверки

- `make test-audio`: проверяет базовую громкость и неизменность pitch, в том числе исходный pitch не равный 1; громкость `base + 6 dB × q` при q=0, 0.5, 1; середину и завершение 80 ms возврата, идемпотентность возврата при посадке, немедленную отмену возврата новой зарядкой, отмену через паузу и удержание полного уровня до физического отрыва.
- `make test`: проверяет загрузку Godot, игровые сценарии, уровни и прогрессию.

Проверено на Godot 4.7.2: `XDG_DATA_HOME=/tmp/gravity-orbit-godot-data make test-audio` — PASS (`Audio tests: OK`); `XDG_DATA_HOME=/tmp/gravity-orbit-godot-data make test` — PASS, включая `Gameplay tests: OK`, `Level design tests: OK`, `Progression tests: OK (29 checks)`. Для первого `make test` без `XDG_DATA_HOME` среда запретила запись `user://` и progression завершился ошибкой; повтор с пользовательскими данными в `/tmp` прошёл полностью. Headless Godot оставляет предупреждения об удерживаемых ресурсах/объектах при выходе.

После review-правок повторены `XDG_DATA_HOME=/tmp/gravity-orbit-godot-data make test-audio` и `XDG_DATA_HOME=/tmp/gravity-orbit-godot-data make test` — оба PASS, коды завершения 0. Полный набор повторно подтвердил gameplay, level design и progression (29 checks).

После перехода на управление только общей громкостью повторён `XDG_DATA_HOME=/tmp/gravity-orbit-godot-data make test-audio` — PASS (`Audio tests: OK`), exit 0. В конце headless-прогона остаются сообщения о двух ObjectDB instances и одном ресурсе. Полный `make test` не повторялся: после последнего общего PASS менялись только логика независимости pitch, аудиотест и документы адаптивной музыки.

## Субъективная оценка

На слух не оценивалось в рамках этой реализации. Скорость и тон не должны зависеть от заряда.
