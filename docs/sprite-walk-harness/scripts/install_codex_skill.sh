#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
mkdir -p "$root/.agents/skills"
ln -sfn ../../.opencode/skills/sprite-walk-harness "$root/.agents/skills/sprite-walk-harness"
printf '%s\n' "$root/.agents/skills/sprite-walk-harness"
