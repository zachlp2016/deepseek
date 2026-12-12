#!/usr/bin/env bash
# Install, build, and start DeepSeek Harness from an offline bundle with no
# network access. Extra arguments pass through to `dsh web`.
#
#   ./recovery/restore-offline.sh --patch ./recovery/providers.example.yml
#
# Set DSH_RECOVERY_BUNDLE to use a bundle outside ../offline. Harness state
# (profiles, storages, sessions) defaults to ../state beside the bundle.
set -euo pipefail

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
bundle=${DSH_RECOVERY_BUNDLE:-"$repo/../offline"}

if [ ! -d "$bundle/store" ]; then
  printf 'no dependency store at %s\n' "$bundle/store" >&2
  printf 'build one with recovery/offline-bundle.sh on a networked machine\n' >&2
  exit 1
fi

if [ ! -x "$bundle/toolchain/node/bin/node" ]; then
  printf 'no Node runtime at %s\n' "$bundle/toolchain/node/bin/node" >&2
  exit 1
fi

export PATH="$bundle/toolchain/node/bin:$PATH"
pnpm="$bundle/toolchain/pnpm/pnpm"

# Keep profiles and sessions beside the checkout instead of ~/.dsh, so the
# folder stays self-contained and a restricted sandbox need not reach $HOME.
export DSH_HOME="${DSH_HOME:-$repo/../state}"
export DSH_TELEMETRY_DISABLED="${DSH_TELEMETRY_DISABLED:-1}"
mkdir -p "$DSH_HOME"

printf 'node %s, pnpm %s\n' "$(node --version)" "$("$pnpm" --version)"
printf 'state in %s\n' "$DSH_HOME"

cd "$repo"
"$pnpm" install --offline --frozen-lockfile \
  --store-dir "$bundle/store" --cache-dir "$bundle/cache"
"$pnpm" run build
exec "$pnpm" dsh web "$@"
