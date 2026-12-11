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
last-rung fallback, refresh (`30m` default / `session` / `off`), browse, Claude
files, and which repos keep a code vault (default: active in the last 90 days).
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
| `fefo doctor` | check tools, manifest, sync, vaults, graph, automation, federation |
| `fefo graph [--out FILE]` | write and open the visual graph (`--out` writes without opening) |

Agents (`AGENTS.md` drives the orchestrator and subagents; you rarely run them):

| Command | Purpose |
|---|---|
| `fefo vault [--changed] [--fetch] [--force] [NAME...]` | rebuild code vaults |
| `fefo graph --query TERM` | search `kind<TAB>label<TAB>path:line` |
| `fefo handoff TASK [LANE]... [--status]` | create a handoff dir or list its lanes |
| `fefo sync [--check]` | write generated files (`DRIFT` on `--check`) |

`fefo --help` lists both groups; `fefo --version` prints `fefo 3 (zsh)`.

## Knowledge base

Two layers, one graph:

- **Business**: hand-written Markdown in `docs/vault/` (workspace root) and in each repo's `docs/vault/` or `docs/vaults/`; frontmatter `type:` and `about:` link a note to code, `[[wikilinks]]` and relative links connect notes.
- **Code**: `docs/vault/<slug>-vault/` generated by `fefo vault` from a
  tracked ref, never a checkout and never a write inside the repo. A repo's
  `ref=` sets the branch (`origin/<ref>`, else the local branch); otherwise
  `origin/develop`, `origin/HEAD`, `origin/main`, `origin/master`, `HEAD`.
  `.stamp` holds `<ref> <sha>` and `00-INDEX.md` shows `ref <ref> @ <sha7>`;
  uncommitted work is not in it.

Session flow: `fefo vault --changed` (rebuilds moved refs only; instant when
nothing moved) → `fefo graph --query <term>` → open the note or `path:line` →
`git -C <repo> grep -n` only inside the files the answer named.

## Refresh

`refresh off|session|<N>m|<N>h` in the manifest controls the generated refresh
block. With a periodic value (default `30m`), the orchestrator creates one
OpenCode automation named `fefo-refresh`: shell, every `<N>`, running
`"<abs fefo>" vault --fetch --changed` in the workspace. `fefo doctor` reports
it active, paused, missing or unknown. Manage it in OpenCode Desktop →
Automations.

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

Written by `fefo sync`: `opencode.json`, `AGENTS.md`, `AGENTS.local.md`
(once), `.fefo/federation.json`, `.fefo/FEDERATION.md`,
`docs/vault/00-INDEX.md`, `docs/vault/federation.md`,
`docs/vault/repos/<slug>.md` (your `## Notes` section is kept),
`docs/vault/decisions.md` (once), `.opencode/bin/mcp` (`browse-mcp` when
browse on), `.agents/skills/vault-search/SKILL.md`; with `claude on`:
`CLAUDE.md`, `.mcp.json`, `.claude/skills/`. `fefo vault` writes
`docs/vault/<slug>-vault/` and `docs/vault/graph.json` + `graph.tsv`; all
generated and gitignored, and `sync` ensures the ignore lines.

Yours: business notes under `docs/vault/`, `AGENTS.local.md` after the first
write, `.env`, `.env.mcp`, `opencode.jsonc`, `.opencode/opencode.json`.

## Federation

`share/fefo.zsh` exports `OPENCODE_CONFIG=<ws>/.fefo/federation.json` and
`FEFO_WORKSPACE=<ws>` when `OPENCODE_CONFIG` is unset and the registry resolves
a workspace that has a federation file. Work inside any repo of the workspace then picks up `.fefo/FEDERATION.md` (workspace knowledge base and safety). The
repo's own `AGENTS.md` wins inside it.

## Handoff protocol

`fefo handoff <task> <lane>...` creates `<handoff-root>/<ws-slug>/<task>/`
(mode 700) with `README.md` (targets, rules, decisions, lane table) and lane
dirs; default `/var/tmp/fefo/<ws-slug>/<task>`. Each lane writes `report.md`,
then an empty
`DONE`; `fefo handoff <task> --status` shows which lanes are done. Resume
stopped subagents by session id.

## Agents and skills

FEFO ships the `vault-search` skill and recommends two more: ponytail (code style) and caveman
(agent brevity). Everything else is an OpenCode builtin — browse, sessions, subagents, worktrees,
automations. FEFO adds no other tool or index.

`fefo init` and `fefo sync` copy missing default agents into
`.opencode/agents/` (23 subagents, `mode: subagent`, no model pin) and the
`vault-search` skill into `.agents/skills/` (and, with Claude on, a relative
symlink from `.claude/skills/`). FEFO generates no AI-scoped agents.

## Using Claude

Recommended: OpenCode plus the Claude Agent integration. Run `opencode auth
login`, pick "Claude Agent"; it reuses your Claude Code login, so a Claude
subscription works inside OpenCode with no OpenCode plan. The OpenCode Go plan
is recommended for cheap workers and higher free-model limits.

With `claude on` (default) FEFO also writes `CLAUDE.md` (imports `AGENTS.md` and `AGENTS.local.md`),
`.mcp.json` and `.claude/skills/`. Claude is the secondary harness: `.mcp.json` carries only the portable
servers declared in the manifest — no `browse`, nothing with a `{file:PATH}` header, and
nothing marked `claude=off`. Basic support: no OpenCode model pinning; subagents run on Claude models.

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

`docs/architecture.md` (layout, manifest DSL, config merge), `docs/context.md`
(knowledge base internals), `docs/workflow.md` (method), `CONTRIBUTING.md`, `CHANGELOG.md`.

## Claude Code portability

`claude on` (default) makes `fefo sync` write `CLAUDE.md` (imports `AGENTS.md`
and `AGENTS.local.md`), a portable `.mcp.json`, and `.claude/skills/`. Shared
with OpenCode: the underlying instructions (`AGENTS.md` and `AGENTS.local.md`),
the manifest's portable MCP servers, and the `vault-search` skill
(`.claude/skills/<name>` is a relative symlink to
`../../.agents/skills/<name>`). OpenCode-only: `opencode.json`, the federation
layer, model pinning and the subagent policy, `browse`, and OpenCode
automations, worktrees and sessions. `.mcp.json` excludes `browse`, servers
marked `claude=off`, and servers whose headers use `{file:PATH}`; `{env:VAR}`
becomes `${VAR}`. Requirements: Claude Code installed, `claude on` in
`.fefo/workspace.zsh`, and a `fefo sync` after manifest changes. Basic support
only: no OpenCode model pinning; subagents run on Claude models.
Leaks through shared `AGENTS.md` (OpenCode-only instructions Claude cannot
follow literally): Automations/Desktop management, `opencode api` /
`opencode models` commands, the browse MCP, and the `.opencode/agents/` pack.

For a 24-hour challenge walkthrough, see [docs/hackerrank-orchestrate.md](docs/hackerrank-orchestrate.md).
For a runnable agent skeleton for that format, see [challenge-kit/](challenge-kit/).
