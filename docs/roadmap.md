# Roadmap

Future work only. Shipped state lives in `README.md`, `docs/architecture.md`
and `docs/context.md` (release notes in `CHANGELOG.md`) — including the thin
graph query flags (`--limit/--kind/--layer/--repo/--explain/--full/--json`,
`--stats`, staleness
warn, unresolved-`about` list; defaults unchanged) and the opt-in `fefo` MCP
(`fefo-mcp on`, 5 read-only tools). Neither is planned work any more.

## In progress

- `fefo init` prompt coverage: tests exercise `--yes` and non-TTY defaults, not
  every interactive answer path.
- Viewer: template JS is syntax-checked; a headless render test is pending.

## Planned

- Automatic OpenCode upgrade behind the existing version check.
- Optional semantic search over the vault.
- Graph expansion past v1, only with a measured gain over the shipped thin
  baseline: `file` nodes, call/file-import edges, extra extractors (e.g.
  `.rs`/`.mjs`), tool nodes, hybrid ranking. No daemon, cache service or
  upfront LLM summaries as the base — each item reopens with a fixture/bench.
