#!/usr/bin/env bash
# Restore and start DeepSeek Harness from the bundle committed beside this
# script, with no network access. Extra arguments pass through to `dsh web`.
#
#   ./recovery/restore-offline.sh
#   ./recovery/restore-offline.sh --patch ./recovery/providers.example.yml
#
# Set DSH_RECOVERY_BUNDLE for a bundle elsewhere, DSH_RECOVERY_STATE for
# another state directory.
set -euo pipefail

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
bundle=${DSH_RECOVERY_BUNDLE:-"$repo/recovery/bundle"}
state=${DSH_RECOVERY_STATE:-"$repo/../state"}
toolchain="$repo/recovery/.toolchain"

if [ ! -d "$bundle" ]; then
  printf 'no bundle at %s\n' "$bundle" >&2
  exit 1
fi

# Parts are committed as 90 MiB chunks because no single Git blob may exceed
# 100 MiB. Verify every one before spending time extracting.
if [ -f "$bundle/SHA256SUMS" ]; then
  printf 'verifying bundle checksums\n'
  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$bundle" && sha256sum -c --quiet SHA256SUMS)
  else
    (cd "$bundle" && shasum -a 256 -c SHA256SUMS)
  fi
fi

if [ ! -x "$toolchain/node/bin/node" ]; then
  printf 'unpacking toolchain\n'
  mkdir -p "$toolchain"
  tar xzf "$bundle/node-v24.24.0-darwin-arm64.tar.gz" -C "$toolchain"
  rm -rf "$toolchain/node"
  mv "$toolchain/node-v24.24.0-darwin-arm64" "$toolchain/node"
  mkdir -p "$toolchain/pnpm"
  tar xzf "$bundle/pnpm-darwin-arm64.tar.gz" -C "$toolchain/pnpm"
fi

export PATH="$toolchain/node/bin:$PATH"
pnpm="$toolchain/pnpm/pnpm"

if [ ! -d "$repo/node_modules" ]; then
  printf 'extracting the dependency tree\n'
  cat "$bundle"/tree.tar.gz.part-* | tar -xzf - -C "$repo"
fi

# Keep profiles and sessions beside the checkout instead of ~/.dsh. An
# inherited DSH_HOME is ignored: pointing at ~/.dsh reintroduces a dependency
# on the home directory that a restricted sandbox blocks.
export DSH_HOME="$state"
export DSH_TELEMETRY_DISABLED=${DSH_TELEMETRY_DISABLED:-1}
mkdir -p "$DSH_HOME"

printf 'node %s, pnpm %s\n' "$(node --version)" "$("$pnpm" --version)"
printf 'state in %s\n' "$DSH_HOME"

cd "$repo"
# The build stages a native Swift step (computer-use animator) that needs
# SwiftPM caches outside this folder. Under a restricted file sandbox that
# fails after the CLI and Web artifacts are written, so continue only when
# those artifacts exist; otherwise the failure is real.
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
