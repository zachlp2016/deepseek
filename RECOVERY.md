# Offline recovery

This branch carries everything needed to rebuild and run DeepSeek Harness without any DeepSeek-operated service and without a package registry. The source mirror alone is not installable offline: a fresh `pnpm install` pulls 1,865 packages from `registry.npmjs.org` (plus `cdn.sheetjs.com` and one GitHub tarball) and needs a Node runtime and a pnpm binary that git does not carry. The bundle in `recovery/bundle/` supplies all of it.

## Layout

```
deepseek/                      # this repository, branch recovery/offline
├── recovery/
│   ├── bundle/                # committed bundle, 580 MB
│   │   ├── tree.tar.gz.part-* # installed node_modules, six 90 MiB parts
│   │   ├── node-v24.24.0-darwin-arm64.tar.gz
│   │   ├── pnpm-darwin-arm64.tar.gz
│   │   └── SHA256SUMS
│   ├── restore-offline.sh
│   ├── offline-bundle.sh      # rebuild the bundle on a networked machine
│   ├── providers.example.yml
│   └── .toolchain/            # unpacked at restore, gitignored
└── state/                     # DSH_HOME beside the checkout at restore
```

## Restore

```sh
./recovery/restore-offline.sh
```

The script verifies `SHA256SUMS`, unpacks the pinned Node and pnpm, decompresses the tree, builds, and starts the Web UI on http://127.0.0.1:3080. It never contacts a registry, and it needs no `pnpm install`. Arguments pass through to `dsh web`, for example `--patch ./recovery/providers.example.yml`.

`DSH_RECOVERY_BUNDLE` selects another bundle; `DSH_RECOVERY_STATE` selects another state directory. `DSH_HOME` is always set to the state directory, ignoring an inherited value, because a session that already points at `~/.dsh` would reintroduce a dependency on the home directory that a restricted sandbox blocks.

Parts, not one file: GitHub rejects any blob above 100 MiB, so the tree ships as six 90 MiB chunks concatenated at restore.

## What the bundle leaves out

The tree was installed with two workspace projects filtered out:

| Project | Vendor binaries | Why it is safe |
| --- | --- | --- |
| `@deepseek-ai/dsh-subagent-codex` | `@openai/codex` 275 MB | Not mounted by the shipped Web or Desktop profiles; only `packages/bundle/base` tests reference it |
| `@deepseek-ai/dsh-subagent-claude-code` | `@anthropic-ai/claude-agent-sdk` 191 MB | Same |

That is 466 MB of the 2.3 GB tree, and it brings the compressed payload from 766 MB to 506 MB. The lockfile is untouched, so a networked machine can still install both with a plain `pnpm install`.

Consequence: `tsc -p tsconfig.host.json` fails on those two projects because their dependencies are absent. The build's typecheck gate therefore reports a failure while the Web and CLI artifacts are written normally. `restore-offline.sh` continues past a failed build only when `apps/cli/lib` and `apps/web/dist` exist, and says so.

## Measured on this machine

darwin-arm64, restoring from the committed parts with the working tree deleted:

| Step | Result |
| --- | --- |
| checksum verification, toolchain and tree extraction | clean |
| `pnpm run build` | 9 of 11 gates; the two failures are the sandboxed Swift animator and the typecheck of the two excluded projects |
| `pnpm dsh web` | HTTP 200, page title `DSH Local Build` |
| payload | 580 MB: 483 MB tree, 97 MB toolchain |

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
- **Other platforms.** The bundle targets `darwin-arm64`; the tree contains only that platform's native binaries. `recovery/offline-bundle.sh` detects the host platform when rebuilding. `native/system` compiles a host addon and needs a C toolchain (Xcode CLT on macOS, build-essential on Linux).
- **Model weights.** No model is contained in this repository.

## Rebuild the bundle

On a machine with network access:

```sh
./recovery/offline-bundle.sh
```

The script installs with the two excludes, tars the tree into 90 MiB parts, downloads the pinned Node and pnpm, verifies the Node tarball against nodejs.org `SHASUMS256.txt`, and rewrites `SHA256SUMS`.

Git history cost: each rebuild adds another ~580 MB, because Git cannot delta-compress these archives usefully. Refresh the bundle only when the lockfile actually changes.
