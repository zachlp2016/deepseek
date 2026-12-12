# Offline recovery

This branch makes DeepSeek Harness rebuildable without any DeepSeek-operated service, from one folder on disk. It exists because the source mirror alone is not installable offline: a fresh `pnpm install` pulls 1,865 packages from `registry.npmjs.org` (plus `cdn.sheetjs.com` and one GitHub tarball), and needs a Node runtime and a pnpm binary that git does not carry.

Nothing here changes upstream code. The additions are this file and `recovery/`, so `git diff master..recovery/offline` stays reviewable and the branch merges or fast-forwards without conflict.

## Layout

```
<folder>/
├── deepseek/                  # this repository, branch recovery/offline
└── offline/                   # generated bundle, not tracked (multi-GB)
    ├── store/                 # pnpm store holding every locked dependency
    ├── toolchain/
    │   ├── node/              # Node 24.24.0, satisfies ^24.22.3
    │   └── pnpm/              # pnpm 11.28.5 standalone, matches packageManager
    └── SHA256SUMS
```

## Restore

```sh
./recovery/restore-offline.sh
```

The script resolves the bundle to `../offline` by default, installs strictly from the store with `--offline --frozen-lockfile`, builds, then starts the Web UI on http://127.0.0.1:3080. Arguments pass through to `dsh web`, for example `--patch ./recovery/providers.example.yml`. Set `DSH_RECOVERY_BUNDLE` to point at a bundle elsewhere.

Manual equivalent:

```sh
export PATH="$PWD/../offline/toolchain/node/bin:$PATH"
../offline/toolchain/pnpm/pnpm install --offline --frozen-lockfile --store-dir "$PWD/../offline/store"
pnpm run build
pnpm dsh web
```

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

## Regenerate the bundle

On a machine with network access:

```sh
./recovery/offline-bundle.sh ~/dsh-offline
```

The script fetches the store from the committed lockfile, downloads the pinned Node and pnpm for the detected platform, verifies the Node tarball against nodejs.org `SHASUMS256.txt` and the pnpm tarball against its published digest when available, then writes `SHA256SUMS`.
