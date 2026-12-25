---
status: accepted
date: 2026-08-28
area: gravity-orbit
tags: ["gravity-orbit", "godot"]
---

# 0001 — Стек и структура репо

## Контекст

Первая игра инкубатора: однокнопочная реакция, web-таргет (Яндекс/VK/CrazyGames).
Нужно зафиксировать стек, структуру и верификацию.

## Решение

1. **Godot 4.7.2** (Standard, GDScript) — актуальная стабильная линия, зрелая.
2. **Web-экспорт**: HTML5/WASM, **Compatibility** renderer, **single-threaded**
   (дефолт с 4.3 — без COOP/COEP; ок для чужих порталов).
3. **GDScript** (не C# — в web недоступен). Портрет 720×1280, stretch `canvas_items`.
4. **Go-бэкенд не нужен** (single-player). Go — только e2e-smoke в `tests/smoke`
   (stdlib, без внешних зависимостей).
5. **Структура**: инфраструктура в корне репо (Makefile, tests/, docs/), Godot-проект
   в `game/`. Web-билд → `build/` (в .gitignore).
6. **Docker не нужен** — игра статика, нет сервисов.
7. **Верификация**: `make export-web` → `make test` (headless открытие) →
   `make test-e2e` (Go smoke: сервит билд, проверяет index.html + canvas).

## Следствия

- Единый Godot-web-билд масштабируется на все площадки (одна сборка).
- i18n RU/EN — с первого дня, монетизация — middleware на этапе деплоя.
- Провал/жизни и превью траектории — открытые вопросы MVP (Фаза 1).