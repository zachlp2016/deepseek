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
# An inherited DSH_HOME is deliberately ignored: a session that already points
# at ~/.dsh would otherwise reintroduce the dependency this bundle removes.
export DSH_HOME="${DSH_RECOVERY_STATE:-$repo/../state}"
export DSH_TELEMETRY_DISABLED="${DSH_TELEMETRY_DISABLED:-1}"
mkdir -p "$DSH_HOME"

printf 'node %s, pnpm %s\n' "$(node --version)" "$("$pnpm" --version)"
printf 'state in %s\n' "$DSH_HOME"

cd "$repo"
"$pnpm" install --offline --frozen-lockfile \
  --store-dir "$bundle/store" --cache-dir "$bundle/cache"
# The build stages a native Swift step (computer-use animator) that needs
# SwiftPM caches outside this folder. Under a restricted file sandbox that
# fails after the CLI and Web artifacts are already written, so continue only
# when those artifacts exist; otherwise the failure is real.
if ! "$pnpm" run build; then
  if [ -f "$repo/apps/cli/lib/bin.js" ] && [ -d "$repo/apps/web/dist" ]; then
    printf 'build exited non-zero, but apps/cli/lib and apps/web/dist are present; continuing\n' >&2
    printf 'review the build output above before trusting this install\n' >&2
  else
    printf 'build failed before producing runnable artifacts\n' >&2
    exit 1
  fi
fi
exec "$pnpm" dsh web "$@"