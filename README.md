# FEFO

![FEFO in a terminal: init detects the repos, builds the code vaults and the graph, and graph --query returns symbols, notes and commits](docs/assets/fefo-terminal.svg)

FEFO is a thin federation layer for OpenCode: one zsh CLI that writes a
workspace's root instructions (`AGENTS.md`), OpenCode config (`opencode.json`),
a two-layer knowledge base (business notes plus generated per-repo code
vaults), and one graph over both. The orchestration method lives in the
generated `AGENTS.md`, so any OpenCode session follows it with no FEFO agent,
plugin, mode, or slash command.

## Requirements

- zsh 5.8+ and git on Linux, WSL or macOS; OpenCode minimum 2.4.5 (Desktop Automations view available since 2.4.3).
- Windows native is not supported; use WSL.
- The installer ensures zsh 5.8+ (installs it when missing, upgrades it when older) through the distro
  package manager; it never elevates privileges silently: on a TTY it asks, in a pipe it prints the
  command and exits (`--install-deps` allows the automated install, `--no-deps` never installs,
  `--upgrade-zsh` forces the newest available)
- Recommended, detected by `fefo doctor`: `browse` (browser MCP), ponytail plugin, caveman skill.

## Install

Install built in: one line, no clone.

```sh
curl -fsSL https://raw.githubusercontent.com/campanafernando/FEFO/main/install.sh | sh
```

Installs the `fefo` CLI (link in `~/.local/bin`), the shell helpers
(`~/.local/share/fefo/share/`: `fefo.zsh` for zsh, with cmg/bng/doit, and `fefo.sh`, POSIX, which exports
`FEFO_WORKSPACE`/`OPENCODE_CONFIG`), and opt-in OpenCode components (browse, ponytail, caveman). The
zsh block goes to `~/.zshrc`; a login shell that is not zsh gets a block in `~/.profile` sourcing `fefo.sh`. Flags: `--dir`, `--ref`,
`--yes`, `--with-all`, `--uninstall`, `--update`, `--from`, `--install-deps`, `--no-deps`, `--upgrade-zsh`; env:
`FEFO_INSTALL_TARBALL`, `FEFO_INSTALL_DRY`, `FEFO_REF`, `FEFO_DIR`.
`--update` replaces the install in place and keeps `~/.config/fefo`; uninstall: the same one-liner with `sh -s -- --uninstall`.

On a machine without zsh the pipe stops and prints the exact package-manager command (no silent sudo);
run it and repeat, or add `--install-deps` to let the installer run it.

## Quick start

```sh
mkdir -p ~/work && cd ~/work
git clone <api-url> api && git clone <web-url> web
fefo init        # scans api/ and web/, builds vaults + graph
opencode         # then: "act as orchestrator: <spec>"
```

Use an empty parent directory for the workspace — the first `init` also scans
siblings, so a busy parent (such as your home directory) can pull in unrelated
repos.

`fefo init` adds the git roots it finds and marks nested repos with
`parent=`. The first run scans the workspace's children, its siblings and
`--repo PATH`; a rerun scans only the workspace's children, nested repos of
repos already in the manifest, and `--repo` (siblings are never re-added). On
the first run or with `--reconfigure` it asks: subagent policy (free first /
paid cheap / fixed model), free privacy (`zdr` default / `on` / `off`),
last-rung fallback, refresh (`30m` default / `session` / `off`), browse, FEFO
graph MCP (off by default), Claude files, and which repos keep a code vault
(default: active in the last 90 days).
OpenCode reads project config only inside a Git repo, so `init` runs `git init`
when needed. It writes the manifest, regenerates managed files, copies default
agents and the skill, records the workspace in the registry
`${XDG_CONFIG_HOME:-$HOME/.config}/fefo/workspaces` (one `<repo path>\t<workspace>`
line per known repo), and runs `fefo vault --changed`. `--yes` takes every default; it never deletes a repo.

The next step it prints: open opencode here; the orchestrator creates the
`fefo-refresh` automation (approve once) and manages it in OpenCode Desktop →
Automations.

## Commands

You:

| Command | Purpose |
|---|---|
| `fefo init [--yes] [--reconfigure] [--name N] [--repo PATH]...` | create or update a workspace |
| `fefo update [--yes]` | update FEFO, then sync and refresh vaults |
| `fefo doctor` | check tools, manifest, sync, vaults, graph, automation, federation, fefo-mcp |
| `fefo graph [--out FILE]` | write and open the visual graph (`--out` writes without opening) |

Agents (`AGENTS.md` drives the orchestrator and subagents; you rarely run them):

| Command | Purpose |
|---|---|
| `fefo vault [--changed] [--fetch] [--force] [NAME...]` | rebuild code vaults |
| `fefo graph --query TERM [--limit N] [--kind K] [--layer business\|code] [--repo SLUG] [--explain] [--full\|--json]` | search `kind<TAB>label<TAB>path:line` (defaults unchanged; flags in [docs/context.md](docs/context.md)) |
| `fefo graph --stats [--json]` | counts by kind/layer/repo + generated/refs |
| `fefo handoff TASK [LANE]... [--status]` | create a handoff dir or list its lanes |
| `fefo sync [--check]` | write generated files (`DRIFT` on `--check`) |

`fefo --help` lists both groups; `fefo --version` prints `fefo 3 (zsh)`.

## Knowledge base

Two layers, one graph:

- **Business**: hand-written Markdown in `docs/vault/` (workspace root) and in each repo's `docs/vault/` or `docs/vaults/`; frontmatter `type:` and `about:` link a note to code, `[[wikilinks]]` and relative links connect notes.
- **Code**: `docs/vault/<slug>-vault/` generated by `fefo vault` from a
  tracked ref, never a checkout and never a write inside the repo; uncommitted
  work is not in it. Ref resolution and `.stamp` format:
  [docs/context.md](docs/context.md).

Session flow: `fefo vault --changed` → `fefo graph --query <term>` → open the
note or `path:line` → `git -C <repo> grep -n` only inside the files named.

## Refresh

`refresh off|session|<N>m|<N>h` (default `30m`) controls the generated refresh
block and the `fefo-refresh` automation; `fefo doctor` reports it. Details:
[docs/context.md](docs/context.md) (Refresh).

## Model policy

- `subagents cheap` (default): at dispatch pick the strongest allowed free
  model and pin it on every subagent call, highest variant automatically.
- `free zdr` (default) allows only free models documented as zero data
  retention / no training; `on` allows any free model; `off` allows none. A
  repo `free=on|zdr|off` overrides for lanes touching it.
- `subagents default <model>` pins one model.
- Fallback is always on: same model on the sibling provider, next allowed free model, then the configured last rung (`fallback`; `auto` = your own model).
- Waves: at most 3 lanes per free model, spread over at least 2 free models; a
  lane with no progress for 10 minutes is hung → interrupt, resume.

Set at `fefo init`; edit `.fefo/workspace.zsh` and run `fefo sync` to change.

## Workspace files

Written by `fefo sync`: `opencode.json`, `AGENTS.md`, `.fefo/federation.json`,
`.fefo/FEDERATION.md`, the vault index/repo notes, `.opencode/bin/mcp`
(`browse-mcp` when browse on, `fefo-mcp` shim when `fefo-mcp` on) and the
`vault-search` skill; with `claude on`: `CLAUDE.md`, `.mcp.json`,
`.claude/skills/`. `fefo vault` writes the code vaults and `graph.json` +
`graph.tsv` (all gitignored). Full ownership table:
[docs/architecture.md](docs/architecture.md) (File ownership).

## Federation

`share/fefo.zsh` exports `OPENCODE_CONFIG=<ws>/.fefo/federation.json` and
`FEFO_WORKSPACE=<ws>` when unset and the registry resolves a workspace with a
federation file, so work inside any repo picks up `.fefo/FEDERATION.md`; the
repo's own `AGENTS.md` wins inside it. With `fefo-mcp on`, the federation file
also carries the absolute-path `fefo` MCP server (see Agents and skills).

## Handoff protocol

`fefo handoff <task> <lane>...` creates `<handoff-root>/<ws-slug>/<task>/`
(mode 700; default root `/var/tmp/fefo`); each lane writes `report.md` then an
empty `DONE`. Layout and lane protocol:
[docs/workflow.md](docs/workflow.md) (Handoff layout).

## Agents and skills

FEFO ships the `vault-search` skill and recommends two more: ponytail (code style) and caveman
(agent brevity). Everything else is an OpenCode builtin — browse, sessions, subagents, worktrees,
automations. The one FEFO-added tool is the opt-in thin `fefo` MCP (`fefo-mcp on`,
default off; `bin/fefo-mcp`): 5 read-only tools (`graph_query`, `graph_node`,
`graph_neighbors`, `vault_status`, `handoff_status`) over `bin/fefo` and the
generated graph files — no writes, daemon or `.mcp.json` entry. Contract:
[docs/architecture.md](docs/architecture.md) (Manifest DSL).

`fefo init` and `fefo sync` copy missing default agents into
`.opencode/agents/` (23 subagents, `mode: subagent`, no model pin) and the
`vault-search` skill into `.agents/skills/` (and, with Claude on, a relative
symlink from `.claude/skills/`). FEFO generates no AI-scoped agents.

## Using Claude

Recommended: OpenCode plus the Claude Agent integration. Run `opencode auth
login`, pick "Claude Agent"; it reuses your Claude Code login, so a Claude
subscription works inside OpenCode with no OpenCode plan. The OpenCode Go plan
is recommended for cheap workers and higher free-model limits.

With `claude on` (default) FEFO also writes `CLAUDE.md` (imports `AGENTS.md` and
`AGENTS.local.md`), a portable `.mcp.json` (manifest servers only — never
`browse`, `{file:PATH}` headers or `claude=off`) and `.claude/skills/`
(relative symlinks to `.agents/skills/`). Basic support: no OpenCode model
pinning; subagents run on Claude models. Needs Claude Code installed and a
`fefo sync` after manifest changes. Rules:
[docs/architecture.md](docs/architecture.md) (Manifest DSL). Leaks through the
shared `AGENTS.md`: Automations/Desktop management, `opencode api`/`models`
commands, the browse MCP and the `.opencode/agents/` pack.

## Challenge kit

`challenge-kit/` is the method made concrete: a runnable agent in about 1,957
lines of standard-library Python, built to survive a timed build and
the review that follows. One rule shapes it — **the model describes, the code
decides** — so the policy is testable without a model, a tainted input can
never trigger a notification, and every decision names the rule that fired.

```sh
cd challenge-kit
make demo    # 12 cases, offline, from saved answers
make eval    # accuracy, false notify, determinism, gate
make test    # 62 tests
```

It is the reference implementation of the method in `templates/AGENTS.md`:
typed boundary, deterministic policy, guard for untrusted input, labelled
evals, replayable model output, one JSON line per decision. Read
`challenge-kit/README.md`, `challenge-kit/docs/ADR.md` (decisions and their
costs) and `challenge-kit/docs/defence.md` (the 30-minute walkthrough).

## More

- [docs/architecture.md](docs/architecture.md) — layout, manifest DSL (incl.
  the `fefo` MCP contract), file ownership, config merge.
- [docs/context.md](docs/context.md) — vault/graph internals, `graph --query`
  flags and `--stats`, refresh.
- [docs/workflow.md](docs/workflow.md) — the agent method: lanes, handoffs,
  model policy, verification.
- [docs/roadmap.md](docs/roadmap.md) — future work only; shipped state is in
  the docs above and `CHANGELOG.md`.
- `CONTRIBUTING.md`, `CHANGELOG.md`.

For a 24-hour challenge walkthrough, see [docs/hackerrank-orchestrate.md](docs/hackerrank-orchestrate.md).
For a runnable agent skeleton for that format, see [challenge-kit/](challenge-kit/).
