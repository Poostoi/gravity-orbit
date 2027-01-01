#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${ENV_FILE:-$ROOT_DIR/.env}"
GODOT_BIN="${GODOT:-godot}"

eval "$(
  python3 - "$ENV_FILE" <<'PY'
import shlex, sys
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[1]).resolve().parent / "tools"))
from build_web import resolve_env

env = resolve_env(Path(sys.argv[1]))
for key in ("DEPLOY_SSH_HOST", "DEPLOY_SSH_USER", "DEPLOY_SSH_PATH", "DEPLOY_PUBLIC_URL", "WEBAPP_URL"):
    val = env.get(key, "")
    print(f"{key}={shlex.quote(val)}")
PY
)"

: "${DEPLOY_SSH_HOST:?Не задан DEPLOY_SSH_HOST в .env или окружении}"
: "${DEPLOY_SSH_USER:?Не задан DEPLOY_SSH_USER в .env или окружении}"
DEPLOY_SSH_PATH="${DEPLOY_SSH_PATH:-/var/www/gravity-orbit}"

python3 "$ROOT_DIR/tools/build_web.py" --godot "$GODOT_BIN" --gzip

ssh "${DEPLOY_SSH_USER}@${DEPLOY_SSH_HOST}" "mkdir -p '${DEPLOY_SSH_PATH}'"
rsync -avz --delete "$ROOT_DIR/build/" "${DEPLOY_SSH_USER}@${DEPLOY_SSH_HOST}:${DEPLOY_SSH_PATH}/"

VERIFY_URL="${DEPLOY_PUBLIC_URL:-${WEBAPP_URL:-}}"
if [[ -n "$VERIFY_URL" ]]; then
  python3 "$ROOT_DIR/tools/telegram_bot.py" verify --env-file "$ENV_FILE" --url "$VERIFY_URL" --skip-bot
fi
