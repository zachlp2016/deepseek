# Recovery bundle

Contents, all from the committed lockfile at the time of packaging:

- `tree.tar.gz.part-*`: the installed `node_modules` tree, gzip-compressed and
  split into 90 MiB parts. Six parts carry 483 MB; no blob may exceed 100 MiB
  on GitHub.
- `node-v24.24.0-darwin-arm64.tar.gz`: the pinned Node runtime.
- `pnpm-darwin-arm64.tar.gz`: pnpm 11.28.5, matching `packageManager`.
- `SHA256SUMS`: digests for every file above.

The tree was produced by

```sh
pnpm install --frozen-lockfile --filter '!@deepseek-ai/dsh-subagent-codex' \
  --filter '!@deepseek-ai/dsh-subagent-claude-code'
tar -czf - node_modules | split -b 90m - tree.tar.gz.part-
```

Excluding those two projects drops the Codex and Claude Code subagent
bridges, about 466 MB of vendor binaries. Neither package is mounted by the
shipped Web or Desktop profiles; only `packages/bundle/base` tests reference
them. The lockfile is unchanged, so a networked machine can still install
them with a plain `pnpm install`.

`recovery/restore-offline.sh` verifies the checksums, extracts the toolchain
and the tree, builds, and starts the Web UI. It never contacts a registry.
