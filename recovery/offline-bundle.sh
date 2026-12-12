#!/usr/bin/env bash
# Build a self-contained offline bundle: a pnpm store holding every dependency in
# the committed lockfile, the registry metadata the lockfile supply-chain policy
# check reads, and the pinned Node and pnpm for this platform.
#
#   ./recovery/offline-bundle.sh ~/dsh-offline
#
# The output directory is meant to sit beside the repository checkout:
#   <folder>/deepseek   <folder>/offline
set -euo pipefail

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
out=${1:-"$repo/../offline"}
node_version=${DSH_RECOVERY_NODE:-24.24.0}

case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) platform=darwin-arm64 ;;
  Darwin-x86_64) platform=darwin-x64 ;;
  Linux-x86_64) platform=linux-x64 ;;
  Linux-aarch64 | Linux-arm64) platform=linux-arm64 ;;
  *)
    printf 'unsupported platform: %s-%s\n' "$(uname -s)" "$(uname -m)" >&2
    exit 1
    ;;
esac

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -c -
  else
    shasum -a 256 -c -
  fi
}

pnpm_version=$(node -p "require('${repo}/package.json').packageManager.replace(/^pnpm@/, '')")

mkdir -p "$out/toolchain"
cd "$out/toolchain"

printf 'fetching Node %s (%s)\n' "$node_version" "$platform"
curl -sSLO "https://nodejs.org/dist/v${node_version}/node-v${node_version}-${platform}.tar.gz"
curl -sSLO "https://nodejs.org/dist/v${node_version}/SHASUMS256.txt"
grep "node-v${node_version}-${platform}.tar.gz" SHASUMS256.txt | sha256
rm -f SHASUMS256.txt

printf 'fetching pnpm %s (%s)\n' "$pnpm_version" "$platform"
curl -fsSL -o "pnpm-${platform}.tar.gz" \
  "https://github.com/pnpm/pnpm/releases/download/v${pnpm_version}/pnpm-${platform}.tar.gz"

rm -rf node pnpm
tar xzf "node-v${node_version}-${platform}.tar.gz"
mv "node-v${node_version}-${platform}" node
mkdir -p pnpm
tar xzf "pnpm-${platform}.tar.gz" -C pnpm

printf 'fetching dependency store from the lockfile\n'
cd "$repo"
PATH="$out/toolchain/node/bin:$PATH" \
  "$out/toolchain/pnpm/pnpm" fetch --store-dir "$out/store"

# A plain fetch carries tarballs only. The lockfile supply-chain policy check
# also reads publish-time metadata, so a real install warms the metadata cache
# the offline restore depends on. This step needs network access.
printf 'warming registry metadata cache\n'
PATH="$out/toolchain/node/bin:$PATH" \
  "$out/toolchain/pnpm/pnpm" install --frozen-lockfile \
  --store-dir "$out/store" --cache-dir "$out/cache"

cd "$out"
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum toolchain/*.tar.gz > SHA256SUMS
else
  shasum -a 256 toolchain/*.tar.gz > SHA256SUMS
fi

printf 'bundle ready: %s\n' "$out"
du -sh "$out/store" "$out/cache" "$out/toolchain"
