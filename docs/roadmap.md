# Roadmap

## Shipped

- Thin CLI surface: user commands `init`, `update`, `doctor`, `graph`; agent
  commands `vault`, `graph --query`, `handoff`, `sync`.
- Manifest DSL `.fefo/workspace.zsh`: `refresh`, `free`, repo attrs `parent=`,
  `ref=`, `free=`, comments, secret-header guard.
- Two-layer knowledge base: business notes plus code vaults built from a
  tracked ref (`ref@sha7`, `.stamp`, `graph.tsv` records).
- FEFO graph over both layers: `graph.json` + `graph.tsv`,
  `fefo graph --query` (ranked, cap 20) and the local viewer.
- Federation layer via `OPENCODE_CONFIG` (`.fefo/federation.json`,
  `.fefo/FEDERATION.md`), exported by `share/fefo.zsh` from the workspace
  registry (`~/.config/fefo/workspaces`).
- Refresh: `fefo vault --changed` at session start and the `fefo-refresh`
  automation created by the orchestrator.
- Default agent set copy, `vault-search` skill, `fefo handoff` protocol.
- Installer with `--update`; cmg/bng/doit helpers ship too.
- `challenge-kit/`: reference agent + eval harness in standard-library Python,
  not loaded by the CLI.

## In progress

- `fefo init` prompt coverage: tests exercise `--yes` and non-TTY defaults, not
  every interactive answer path.
- Viewer: template JS is syntax-checked; a headless render test is pending.

## Planned

- Automatic OpenCode upgrade behind the existing version check.
- Optional semantic search over the vault.
