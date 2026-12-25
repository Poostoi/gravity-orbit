GODOT ?= godot
.DEFAULT_GOAL := export-web

.PHONY: export-web test test-audio test-levels serve test-e2e agent-run agent-verify agent-capture

agent-run:
	python3 tools/godot_dev.py run

agent-verify:
	python3 tools/godot_dev.py verify

agent-capture:
	python3 tools/godot_dev.py capture

## Собрать web-билд (Godot headless) в build/
export-web:
	mkdir -p build
	cd game && $(GODOT) --headless --export-release "Web" ../build/index.html

## Проверка: Godot открывает проект headless без ошибок скриптов/ресурсов
test:
	cd game && GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --quit
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/gameplay_test.gd"
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/level_design_test.gd"
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --fixed-fps 60 --path game --script "$(CURDIR)/tests/godot/level_routes_test.gd"
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/progression_test.gd"

test-audio:
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/audio_test.gd"

test-levels:
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/level_design_test.gd"
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --fixed-fps 60 --path game --script "$(CURDIR)/tests/godot/level_routes_test.gd"

## Локальный сервер для web-билда (HTTP обязателен, file:// не работает)
serve:
	python3 -m http.server 8000 -d build

## e2e-smoke на Go: сервит build/, проверяет index.html + canvas
test-e2e: export-web
	cd tests && go run ./smoke
