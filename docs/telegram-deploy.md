# Деплой и проверка Gravity Orbit в Telegram Mini App

## 1. Подготовка ключей (`.env`)

Скопируйте шаблон и заполните нужные поля:

```bash
cp .env.example .env
```

Основные переменные:
- `TELEGRAM_BOT_TOKEN` — токен бота от `@BotFather`.
- `WEBAPP_URL` — публичный `https://` URL игры (туннель для локальной проверки, GitHub Pages или ваш домен).
- `TELEGRAM_BOT_MENU_TEXT` — текст кнопки меню (по умолчанию `Play Gravity Orbit`).
- `ADSGRAM_BLOCK_ID` — опционально, ID блока Adsgram для rewarded-рекламы.
- `MOCK_ADS` — `1` для локальной проверки кнопки второго шанса без рекламной сети, `0` в продакшене.

Секреты (`.env`) игнорируются Git и **никогда** не попадают в `build/config.js` — туда записываются только публичные настройки клиента (`adsgramBlockId`, `mockAds` и параметры клиентской телеметрии, если они заданы).

## 2. Локальная проверка в Telegram (через HTTPS-туннель)

1. Соберите и запустите локальный сервер:
   ```bash
   make export-web
   make serve
   ```
   Сервер доступен на `http://127.0.0.1:8000` (healthcheck: `/healthz`).

2. Поднимите любой HTTPS-туннель на порт `8000` (например `cloudflared tunnel --url http://127.0.0.1:8000` или `ngrok http 8000`) и пропишите полученный `https://...` URL в `WEBAPP_URL` в `.env`.

3. Настройте команды и кнопку меню бота и запустите локальный polling (`/start`, `/play`):
   ```bash
   make tg-setup
   make tg-verify
   make tg-bot
   ```
4. Откройте бота в Telegram и нажмите кнопку меню или отправьте `/start`.

## 3. Деплой на GitHub Pages

Workflow [`.github/workflows/deploy-gh-pages.yml`](../.github/workflows/deploy-gh-pages.yml) автоматически собирает Godot Web-билд и публикует `build/` в GitHub Pages.

1. В настройках репозитория GitHub включите **Settings → Pages → Source: GitHub Actions**.
2. При необходимости добавьте Repository Variables: `ADSGRAM_BLOCK_ID`, `MOCK_ADS`.
3. Запушьте изменения в `main` или запустите workflow вручную (`workflow_dispatch`).
4. Укажите URL вида `https://<user>.github.io/<repo>/` в `WEBAPP_URL` и выполните:
   ```bash
   make tg-setup
   make tg-verify
   ```

## 4. Деплой на свой сервер (VPS / Nginx / SSH)

1. Настройте Nginx по шаблону [`deploy/nginx.conf`](../deploy/nginx.conf) (HTTPS обязателен для Telegram, включён `gzip_static on;`).
2. Заполните в `.env`: `DEPLOY_SSH_HOST`, `DEPLOY_SSH_USER`, `DEPLOY_SSH_PATH`, `DEPLOY_PUBLIC_URL`.
3. Запустите деплой:
   ```bash
   make deploy-ssh
   ```
4. При первом деплое обновите URL в боте: `make tg-setup`.
