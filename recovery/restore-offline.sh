#!/usr/bin/env bash
# Install, build, and start DeepSeek Harness from an offline bundle with no
# network access. Extra arguments pass through to `dsh web`.
#
#   ./recovery/restore-offline.sh --patch ./recovery/providers.example.yml
#
# Set DSH_RECOVERY_BUNDLE to use a bundle outside ../offline.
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
export DSH_RECOVERY_STORE="$bundle/store"

printf 'node %s, pnpm %s\n' "$(node --version)" "$("$pnpm" --version)"

cd "$repo"
"$pnpm" install --offline --frozen-lockfile --store-dir "$DSH_RECOVERY_STORE"
"$pnpm" run build
exec "$pnpm" dsh web "$@"
