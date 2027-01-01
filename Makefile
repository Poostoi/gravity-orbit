GODOT ?= godot
.DEFAULT_GOAL := export-web

.PHONY: export-web test test-audio test-levels test-level-lab test-platform test-telemetry telemetry-server telemetry-report serve test-e2e agent-run agent-verify agent-capture tg-setup tg-bot tg-verify deploy-ssh

agent-run:
	python3 tools/godot_dev.py run

agent-verify:
	python3 tools/godot_dev.py verify

agent-capture:
	python3 tools/godot_dev.py capture

## Собрать web-билд (Godot headless + config.js + .nojekyll + .gz) в build/
export-web:
	python3 tools/build_web.py --godot "$(GODOT)"

## Проверка: Godot открывает проект headless без ошибок скриптов/ресурсов
test:
	cd game && GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --quit
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/gameplay_test.gd"
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/level_design_test.gd"
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --fixed-fps 60 --path game --script "$(CURDIR)/tests/godot/level_routes_test.gd"
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/progression_test.gd"
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/platform_pilot_test.gd"
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/telemetry_test.gd"

test-platform:
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/platform_pilot_test.gd"

test-telemetry:
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/telemetry_test.gd"
	cd services/telemetry && go test -v ./...
	python3 -m unittest tests/python/test_telemetry_report.py -v

telemetry-server:
	cd services/telemetry && go run ./cmd/collector

telemetry-report:
	python3 tools/telemetry_report.py --input services/telemetry/telemetry_data --md-out /tmp/gravity-telemetry-report.md --sqlite /tmp/gravity-telemetry.db

test-audio:
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/audio_test.gd"

test-levels:
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --path game --script "$(CURDIR)/tests/godot/level_design_test.gd"
	GRAVITY_ORBIT_DISABLE_FMOD=1 $(GODOT) --headless --fixed-fps 60 --path game --script "$(CURDIR)/tests/godot/level_routes_test.gd"

test-level-lab:
	python3 -m unittest discover -s tests/python -p "test_*.py" -v
	python3 tests/python/run_level_lab_parity.py

## Локальный сервер для web-билда (HTTP обязателен, file:// не работает)
serve:
	python3 tools/web_server.py --dir build --port 8000

## e2e-smoke на Go: сервит build/, проверяет index.html + canvas + Telegram/config.js
test-e2e: export-web
	cd tests && go run ./smoke

## Настроить команды и Menu Button Telegram-бота по .env
tg-setup:
	python3 tools/telegram_bot.py setup

## Запустить локального Telegram-бота (long-polling /start и /play)
tg-bot:
	python3 tools/telegram_bot.py run

## Проверить бота и публичный Mini App URL
tg-verify:
	python3 tools/telegram_bot.py verify

## Собрать и задеплоить build/ на свой сервер по SSH
deploy-ssh:
	GODOT="$(GODOT)" bash deploy/deploy_ssh.sh
