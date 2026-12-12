# Offline recovery

This branch makes DeepSeek Harness rebuildable without any DeepSeek-operated service, from one folder on disk. It exists because the source mirror alone is not installable offline: a fresh `pnpm install` pulls 1,865 packages from `registry.npmjs.org` (plus `cdn.sheetjs.com` and one GitHub tarball), and needs a Node runtime and a pnpm binary that git does not carry.

Nothing here changes upstream code. The additions are this file and `recovery/`, so `git diff master..recovery/offline` stays reviewable and the branch merges or fast-forwards without conflict.

## Layout

```
<folder>/
├── deepseek/                  # this repository, branch recovery/offline
├── offline/                   # generated bundle, not tracked (2.8 GB here)
│   ├── store/                 # pnpm store holding every locked dependency
│   ├── cache/                 # pnpm registry metadata, read by the lockfile policy check
│   ├── toolchain/
│   │   ├── node/              # Node 24.24.0, satisfies ^24.22.3
│   │   └── pnpm/              # pnpm 11.28.5 standalone, matches packageManager
│   └── SHA256SUMS
└── state/                     # DSH_HOME: profiles, storages, sessions
```

## Restore

```sh
./recovery/restore-offline.sh
```

The script resolves the bundle to `../offline` by default, installs strictly from the store with `--offline --frozen-lockfile`, builds, then starts the Web UI on http://127.0.0.1:3080. It sets `DSH_HOME` to `../state` so profiles and sessions stay beside the checkout instead of in `~/.dsh`, and sets `DSH_TELEMETRY_DISABLED=1`. An inherited `DSH_HOME` is ignored on purpose, because a session that already points at `~/.dsh` would reintroduce the dependency this bundle removes; use `DSH_RECOVERY_STATE` to choose another state directory. Arguments pass through to `dsh web`, for example `--patch ./recovery/providers.example.yml`. Set `DSH_RECOVERY_BUNDLE` to point at a bundle elsewhere.

`store` alone is not sufficient. pnpm 11 verifies the lockfile against supply-chain policies, which reads publish-time metadata from its cache directory; with only tarballs present that check fails with `ERR_PNPM_NO_OFFLINE_META` before any linking happens. `cache/` holds the metadata `pnpm install` needs offline, and both scripts pass `--cache-dir` for that reason.

Manual equivalent:

```sh
export PATH="$PWD/../offline/toolchain/node/bin:$PATH"
../offline/toolchain/pnpm/pnpm install --offline --frozen-lockfile \
  --store-dir "$PWD/../offline/store" --cache-dir "$PWD/../offline/cache"
pnpm run build
pnpm dsh web
```

## Measured on this machine

darwin-arm64, bundle beside the checkout, network not consulted during install:

| Step | Result |
| --- | --- |
| `pnpm install --offline --frozen-lockfile` after deleting `node_modules` | exit 0 in 9.2 s, 2.3 GB tree |
| `pnpm run build` | 10 of 11 gates passed in 140 s, every artifact produced |
| `pnpm dsh web` | HTTP 200, page title `DSH Local Build` |
| bundle size | 2.8 GB: 2.1 store, 244 MB cache, 452 MB toolchain |

The gate that fails is `packages/experimental/cua-animations` (`build:native`): its SwiftPM step cannot write `~/Library/Caches/org.swift.swiftpm` under a restricted file sandbox. It builds the computer-use animation addon, which neither the CLI nor the Web UI loads. On an unconstrained machine it compiles normally.

## Model access must be reprovisioned

The harness boots and serves its UI offline, but every turn needs a model. When `api.deepseek.com` is unreachable, route elsewhere: `@deepseek-ai/dsh-llm-pi-ai` speaks `openai-completions`, `openai-responses`, `anthropic-messages`, `google-generative-ai`, and self-hosted servers.

1. **Models page in the Web UI.** Add a provider, enter a base URL and key. No file edit, survives restarts.
2. **Configuration patch.** For headless or reproducible setups: `pnpm dsh web --patch ./recovery/providers.example.yml`.

`apiKeyEnv` names an environment variable and is resolved per request, so no secret enters the YAML. Export the variable before starting dsh.

## External endpoints and their offline behaviour

| Endpoint | Used by | Behaviour without network |
| --- | --- | --- |
| `harness.deepseek.com/api/v0/config` (remote config) | Desktop host bundle; not the npm CLI | Background fetch with persistent cache; a cold start uses conservative defaults. Does not block startup. |
| Mandatory-update policy (`dshMandatoryUpdatePolicy`) | Packaged desktop app | Blocks only after a successful response reports the build too old; a recorded block survives later transport failures, so avoid letting it record one while the origin still answers. An absent configuration disables policy queries. |
| `api.deepseek.com` | `llm-deepseek*` adapters | Each request fails. Use a pi-ai route instead. |
| Account login | `deepseek-account`, `llm-deepseek-account` | Unavailable. API-key routes do not depend on it. |

The CLI and Web path (`pnpm dsh web`) mounts neither remote config nor the desktop policy today, so it starts with no network access.

## Limits

- **Desktop packaging** (`pnpm package:desktop:*`) needs Electron binaries, installer tooling, and signing identities from the network. This branch does not cover it.
- **Other platforms.** The bundle built here targets `darwin-arm64`. `recovery/offline-bundle.sh` detects the host platform and downloads the matching Node and pnpm; the pnpm store is platform-neutral except where a package ships native code. `native/system` compiles a host addon and needs a C toolchain (Xcode CLT on macOS, build-essential on Linux).
- **Model weights.** No model is contained in this repository.
- **macOS build aid.** The computer-use animator compiles Swift; if SwiftPM cannot write its caches the gate fails the whole `pnpm run build`. The Web and CLI artifacts are already complete at that point, so a failed exit there is not a blocker for `pnpm dsh web`.

## Regenerate the bundle

On a machine with network access:

```sh
./recovery/offline-bundle.sh ~/dsh-offline
```

The script fetches the store from the committed lockfile, runs one online install to warm the metadata cache, downloads the pinned Node and pnpm for the detected platform, verifies the Node tarball against nodejs.org `SHASUMS256.txt`, then writes `SHA256SUMS`.
