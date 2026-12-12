#!/usr/bin/env bash
# Rebuild the committed offline bundle: install the dependency tree with the
# Codex and Claude Code subagent projects excluded, split it into 90 MiB parts,
# download the pinned Node and pnpm, and rewrite the checksums.
#
#   ./recovery/offline-bundle.sh
#
# Requires network access. The repository checkout must have no node_modules
# from a different platform.
set -euo pipefail

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
bundle=${1:-"$repo/recovery/bundle"}
toolchain="$repo/recovery/.toolchain"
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

mkdir -p "$bundle" "$toolchain"

printf 'fetching Node %s (%s)\n' "$node_version" "$platform"
curl -sSLO --output-dir "$bundle" \
  "https://nodejs.org/dist/v${node_version}/node-v${node_version}-${platform}.tar.gz"
curl -sSLO --output-dir "$bundle" \
  "https://nodejs.org/dist/v${node_version}/SHASUMS256.txt"
(cd "$bundle" && grep "node-v${node_version}-${platform}.tar.gz" SHASUMS256.txt | sha256)
rm -f "$bundle/SHASUMS256.txt"

printf 'fetching pnpm %s (%s)\n' "$pnpm_version" "$platform"
curl -fsSL -o "$bundle/pnpm-${platform}.tar.gz" \
  "https://github.com/pnpm/pnpm/releases/download/v${pnpm_version}/pnpm-${platform}.tar.gz"

rm -rf "$toolchain/node" "$toolchain/pnpm"
tar xzf "$bundle/node-v${node_version}-${platform}.tar.gz" -C "$toolchain"
mv "$toolchain/node-v${node_version}-${platform}" "$toolchain/node"
mkdir -p "$toolchain/pnpm"
tar xzf "$bundle/pnpm-${platform}.tar.gz" -C "$toolchain/pnpm"

export PATH="$toolchain/node/bin:$PATH"
export CI=true

printf 'installing the dependency tree without the two subagent bridges\n'
cd "$repo"
rm -rf node_modules
"$toolchain/pnpm/pnpm" install --frozen-lockfile \
  --filter "!@deepseek-ai/dsh-subagent-codex" \
  --filter "!@deepseek-ai/dsh-subagent-claude-code"

printf 'splitting the tree into 90 MiB parts\n'
rm -f "$bundle"/tree.tar.gz.part-*
tar -czf - node_modules | split -b 90m - "$bundle/tree.tar.gz.part-"

cd "$bundle"
rm -f SHA256SUMS
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum tree.tar.gz.part-* *.tar.gz > SHA256SUMS
else
  shasum -a 256 tree.tar.gz.part-* *.tar.gz > SHA256SUMS
fi

printf 'bundle ready\n'
du -sh "$bundle"
