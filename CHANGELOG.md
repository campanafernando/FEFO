# Release notes

## Unreleased

- 2026-12-12 — Federation resolution parity: `share/fefo.sh` (bash/sh)
  resolves the workspace registry-first (longest-prefix match) before the
  ancestor walk, matching `share/fefo.zsh`; preset
  `OPENCODE_CONFIG`+`FEFO_WORKSPACE` pairs are still never overwritten.

- 2026-12-12 — `graph_neighbors` edge scan is now a portable literal scan
  (index/substr loop in awk) instead of a regex `split` on `"},{ "`; a
  regression test exercises it under busybox awk when that binary exists.

- 2026-12-12 — Graph query no longer double-scans: the awk matcher reads
  grep's stdout directly instead of re-reading the whole TSV; output and
  ranking are unchanged, and a no-match query still exits 0 empty under
  `pipe_fail`.

- 2026-12-12 — Federation enforcement for the MCP: `fefo doctor` now warns
  when the `fefo` server or the prefer-MCP instruction line is missing from
  the resolved config while `fefo-mcp` is on, and generated instructions
  prefer the `fefo_*` tools when present (CLI remains the fallback).

- 2026-12-12 — Fixed: the `templates/fefo-mcp` shim now also exports
  `FEFO_ROOT` (in addition to `FEFO_WORKSPACE`), so a session started in a
  child repo nested under another fefo workspace resolves the shim's own
  (inner) workspace instead of the outer one found by the cwd walk-up.

- 2026-12-12 — Graph query flags and stats: `fefo graph --query` gains
  `--limit N` (default 20), repeatable `--kind K`, `--layer business|code`,
  `--repo SLUG`, `--explain` (per-hit tier/kind_order/match), `--full`
  (`id kind layer label path line`) and `--json`; new `fefo graph --stats
  [--json]` prints counts by kind/layer/repo plus `generated` and stamp refs.
  A query warns `! graph stale — run: fefo vault --changed` when newer sources
  exist (no rebuild); the vault build lists unresolved `about` targets; repo
  nodes are now always layer `business`.

- 2026-12-12 — Thin `fefo` MCP server: `bin/fefo-mcp` is a stdio wrapper over
  `bin/fefo` and the generated graph files (`graph.json`/`graph.tsv`), with no
  rebuild or writes. Five read-only tools: `graph_query`, `graph_node`,
  `graph_neighbors`, `vault_status`, `handoff_status`. Manifest flag `fefo-mcp`
  (default off; see `.fefo/workspace.example.zsh`); when on, `fefo sync` wires
  the server into the workspace OpenCode/federation config via the
  `templates/fefo-mcp` shim.

- 2026-12-12 — `graph_neighbors` fix: the edge scan is now a single awk pass
  over `graph.json` instead of the old zsh char-by-char scanner, which hung on
  the real graph; edge chunks containing a backslash are skipped as
  unparseable rather than guessed.

- 2026-12-12 — Vault imports guard: source lines longer than 8192 characters
  (e.g. minified files) are skipped in the imports parse, so oversized lines
  no longer stall the build; normal import edges are unaffected.

- 2026-12-12 — Docs: `README.md` and `docs/` (`architecture`, `context`,
  `roadmap`, `workflow`) trimmed and de-duplicated after the graph flags and
  the MCP landed, so the docs match the current commands.

- Add `challenge-kit/`: a runnable agent in about 1,957 lines of standard-library
  Python, the method in `templates/AGENTS.md` made concrete. One rule — the model
  describes, the code decides. Ships a typed `Signal` contract with a citation
  check, a deterministic ordered policy, taint detection that caps a tainted item
  at `digest`, replayable model output so `make demo` is identical offline, a
  labelled eval set with a cost-weighted gate, a JSONL trace, a schema-checked
  `output.csv`, and generated `evaluation_report.md` / `usage_report.md`. 30
  tests, no dependencies. See `challenge-kit/README.md`,
  `challenge-kit/docs/ADR.md` and `challenge-kit/docs/defence.md`.
- `docs/hackerrank-orchestrate.md`: the 24-hour plan now points at
  `challenge-kit/` so hours 3–6 are not spent on scaffolding.

- Claims now match code, after a judge-perspective audit: "workspace pointer" was
  wrong everywhere — `fefo init` writes the registry
  `${XDG_CONFIG_HOME}/fefo/workspaces` and `share/fefo.zsh`/`share/fefo.sh` read
  it (`README.md`, `docs/architecture.md` ×2, `docs/roadmap.md`,
  `docs/hackerrank-orchestrate.md`); the `challenge-kit` block no longer splits
  the 24-hour table; the OpenCode minimum is 2.4.5 everywhere; the counts in
  `README.md`, `challenge-kit/docs/ADR.md` and `defence.md` are the real ones
  (62 tests, 1,957 lines); `challenge-kit/scaffold.sh` is executable; the kit's
  determinism check compares every decision field, not only the action, and the
  text says that instead of "byte-identical"; the usage report says "describer
  calls" rather than counting replay as a model call; the heuristic describer
  always caps confidence; `fixtures/replay.json` carries `_meta` declaring the
  shipped set hand-authored, not model output; the demo claim is now "the handoff
  protocol is real, no subagent ran for the recorded transcript"; and
  `fefo vault` warns instead of silently writing an empty vault for a repo whose
  sources sit only at the root (`docs/context.md`).

- challenge-kit hardening after a second audit: the keyword "heuristic" describer
  is gone — an item with no recorded answer is now an `error:no_fixture` decision,
  so a green eval can never be the regex matcher grading itself. The guard
  normalises NFKC, removes zero-width joiners (both readings), maps Cyrillic/Greek
  confusables and covers Portuguese and Spanish, and scans sender and channel as
  well as the body; `frame` neutralises any tag, not just `<untrusted>`. The
  contract rejects boolean or string confidence, missing and extra keys, spans
  under three characters, more than three spans, non-string spans, and an action
  category (`spam`/`promo`/`urgent`) without a citation. `load_cases` rejects a
  duplicated id instead of silently scoring fewer cases than it counts. Fixture
  provenance is checked by a test that recomputes the prompt hash, and generated
  reports use paths relative to the kit. 56 tests, 12/12 dev, 6/6 holdout.

- Portability (zsh → sh), with the boundary now stated and tested:
  `bin/fefo` refuses to run under sh — the first block is valid POSIX, so
  `sh bin/fefo` prints a zsh hint and exits 1 instead of dying on
  `emulate: not found`; `tests/portability.sh` discovers every `.sh` with
  `find` instead of a hardcoded list, so a new POSIX script is covered the day
  it lands, and it asserts the refusal path; the cache-page check reads the path
  the CLI prints rather than guessing `$XDG_CACHE_HOME`, which made it fail under
  an environment that resets HOME; `tests/darwin.sh` renamed to
  `tests/darwin.zsh` because it is zsh, not POSIX — it was the only `.sh` that
  failed `sh -n`. `docs/portability.md` gains "zsh and sh: the boundary": which
  layer uses which shell, the constructs forbidden in `.sh`, and why there is no
  sh port of the CLI.

- OpenCode: tested minimum raised from 2.4.3 to 2.4.5 (see
  `docs/opencode-upgrade-notes.md`); Windows native is not supported — use WSL.
- Docs/version alignment: `README.md` documents the 2.4.5 minimum and lists the
  OpenCode-only instructions that leak through shared `AGENTS.md` for Claude
  (Automations/Desktop, `opencode api`/`opencode models`, browse MCP, agent
  pack); the generated `AGENTS.md` template notes per-call subagent `model`
  pinning is undocumented — prefer documented agent-frontmatter `model` for a
  configured default, fallback ladder unchanged.
- Federation/MCP P0 fixes for OpenCode 2.4.5 (shared-server `OPENCODE_CONFIG`
  loading and MCP timeout/protocol shape, per `docs/opencode-upgrade-notes.md`
  P0 items 1–2) handled in Lane G (`lib/`, `share/`); portability/Claude docs
  added in `docs/portability.md` and `docs/claude-compat-test.md`.

- Docs: add `docs/hackerrank-orchestrate.md` (24-hour challenge plan,
  architecture talking points, anticipated interviewer questions and a demo
  checklist) and a `## Claude Code portability` subsection in `README.md`.

- `fefo --version` reports `fefo 3 (zsh)`.

- `fefo` zsh CLI: user commands `init`, `update`, `doctor`, `graph`; agent
  commands `vault`, `graph --query`, `handoff`, `sync`. Init creates or
  reconfigures and adds git roots with `parent=` links: the first run scans
  workspace children + siblings + `--repo`, later runs only workspace children,
  nested repos of tracked repos and `--repo`; per-repo `ref=`/`free=`, and
  `--yes` for every default.
- Thin OpenCode layer: FEFO writes the manifest, generated `AGENTS.md`,
  `opencode.json`, the federation config and the knowledge base; automations,
  worktrees, sessions, skills and MCP stay OpenCode-native.
- Two-layer knowledge base: hand-written business notes plus generated code
  vaults built from a tracked ref (`origin/develop` → `origin/HEAD` →
  `origin/main` → `origin/master` → `HEAD`) with no checkout and no write in
  the repo; `.stamp` = `<ref> <sha>`, `ref@sha7` in `00-INDEX.md`.
- FEFO graph over both layers: `docs/vault/graph.json` and `graph.tsv`
  (`kind<TAB>label<TAB>path:line<TAB>id<TAB>layer`, ids `repo:`/`mod:`/`sym:`/
  `route:`/`model:`/`contract:`/`commit:`/`note:`/`ws:`). `fefo graph --query
  <term>` ranks exact label › prefix › substring › path, cap 20.
- Graph viewer: `fefo graph [--out FILE]` writes a self-contained HTML and opens it from `file://`
  (`open`/`xdg-open`/`wslview`/`cmd.exe`); no local server, no port, `FEFO_NO_OPEN=1` for tests.
  Vanilla JS, no network, layer and kind filters, search with neighbours, click panel.
- Refresh: `refresh off|session|<N>m|<N>h` (default `30m`); the orchestrator
  creates one `fefo-refresh` automation (`vault --fetch --changed`) that runs
  in the workspace; `fefo doctor` reports its state.
- Model policy in the generated method: `free on|zdr|off` (default `zdr`),
  per-repo `free=`, wave rules (≤3 lanes per free model, ≥2 free models),
  ladder ending at the configured `fallback` (`auto` = own model).
- Federation layer: `share/fefo.zsh` exports
  `OPENCODE_CONFIG=<ws>/.fefo/federation.json` from the workspace registry;
  `.fefo/FEDERATION.md` carries the workspace knowledge base, the repo's own
  `AGENTS.md` wins.
- Installer: one-liner tarball install keeps `~/.config/fefo`; `--update`
  swaps `FEFO_HOME` in place; no model or agent setup prompts; components
  browse, ponytail, caveman stay opt-in.
- zsh policy: minimum 5.8; install when missing, upgrade when older, `--upgrade-zsh` for the newest the
  distro offers. The installer never elevates privileges silently: a TTY asks (default no), a pipe prints
  the command and exits, `--install-deps` allows the automated install. NixOS, FreeBSD and Termux get
  their exact command printed.
- MCP manifest attrs: `env=K=V` (repeatable, local), `oauth=on|off` and `timeout=<ms>` (remote/local);
  secret headers accept `{env:VAR}` or `{file:PATH}`. `.mcp.json` for Claude Code skips servers with a
  `{file:PATH}` header (it cannot expand them) and warns once.
- Claude Code config is minimal and portable: `CLAUDE.md` imports `AGENTS.md`/`AGENTS.local.md`;
  `.mcp.json` carries only manifest servers that Claude can run — never `browse`, nothing with
  `{file:PATH}`, nothing marked `claude=off`; `{env:VAR}` becomes
  `${VAR}` in env values too. `.claude/skills/<name>` is a relative symlink.
- The generated refresh automation uses bare `fefo` (with a `command -v fefo` fallback), so `AGENTS.md`
  no longer embeds a machine-specific absolute path and does not diff across checkouts.
- Manifest DSL: `refresh`, `free`, repo attrs `parent= ref= free=`, blank
  lines and `#` comments; MCP headers that look secret must use `{env:VAR}`.
- Performance: `fefo vault` cold 1.5–11 s on repos of 425–1,160 tracked
  files, `--changed` no-op ~0.1 s, graph query ~0.2 s on 50k records.
- OpenCode: minimum 2.4.5. Desktop 2.4.3 shows the Automations view used by
  `fefo-refresh`; web-fetch "Always allow" is per site; automations keep
  running after a failed run.
