# qfstore.nvim Agent Guidelines

## Scope and compatibility

- Support Neovim 0.13 and newer.
- Preserve every `Qf*` and `Ll*` command and the Lua API documented in
  `README.md` and `doc/qfstore.txt`.
- Preserve the project-local `.vim/lists/*.json` format without migration.
- Keep quickfix loads as new stack entries and continue opening the quickfix
  window when configured. Location-list loads remain window-local.
- Oil is optional and browse commands must continue falling back to `:edit`.

## Repository structure

- Runtime modules live under `lua/qfstore/`.
- Automatic user-command registration remains in `plugin/qfstore.lua`.
- Specs and fixtures live under `test/` and use the upstream Neovim runner.
- Vim help lives in `doc/qfstore.txt`; keep `doc/tags` synchronized.
- Isolate XDG state, logs, fixtures, and working directories under ignored
  `.test-home/` and `.test-work/`.

## Development commands

- `make check` is the canonical non-mutating lint, test, and help check.
- `make test NVIM_VERSION=v0.13.0` verifies the pinned Neovim version.
- `make format` formats Lua sources.

Do not commit, push, tag, or publish unless the user explicitly asks.
