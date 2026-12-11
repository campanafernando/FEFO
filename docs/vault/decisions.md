# Decisions

Durable design decisions: context, decision, reason. Not a task tracker.

## CLI-only, zsh engine, POSIX entry

FEFO is one zsh CLI, no other runtimes in its own code. The engine stays zsh 5.8+ (macOS ships it;
Linux/WSL gets it from the installer). The entry points that run before zsh exists are POSIX `sh`:
`install.sh` installs zsh through the distro package manager (or prints the command with `--no-deps`), and
`share/fefo.sh` exports the workspace federation for bash logins. A bash port was rejected: it would rewrite
~4k lines (associative arrays, glob qualifiers) for no functional gain. Reason: zero-install bootstrap on
any Unix, without giving up the engine.

zsh policy: minimum 5.8. The installer installs zsh when missing, upgrades when older, and
`--upgrade-zsh` forces the newest the distro offers. It never elevates privileges silently: a TTY asks,
a pipe prints the command and exits; `--install-deps` unlocks the automated install for CI. NixOS,
FreeBSD and Termux are outside the package-manager table and get their exact command printed.

## OpenCode-first, basic Claude Code support

OpenCode is the primary harness (model pinning, subagent policy). With
`claude on` (default; question at `fefo init`), `fefo sync` also writes
`CLAUDE.md`, `.mcp.json` and `.claude/skills/`. No Claude agents, commands,
settings or hooks are generated.

Minimum OpenCode 2.4.3: Desktop 2.4.3 is where the Automations view used by
`fefo-refresh` lives. `fefo doctor` and `fefo update` warn when OpenCode is
behind the latest release (`FEFO_SKIP_UPDATE_CHECK=1` skips the check for
CI/offline).

## Method lives in AGENTS.md

The orchestration method is generated into `AGENTS.md`, so any OpenCode session
follows it with no FEFO agent, plugin, mode or slash command. The manifest is
`.fefo/workspace.zsh`, a line-oriented DSL that is never sourced.

## Two layers, one graph

Business notes are hand-written Markdown with frontmatter `type:` and
`about:`; the code layer is generated from a tracked ref and never edited by
hand. One zsh-built graph (`docs/vault/graph.json` + `graph.tsv`) indexes both.
`fefo graph --query` searches it, `fefo graph` renders it locally with no CDN
and no MCP server. The viewer stays part of the product: seeing clusters and
layers answers questions the raw index cannot.

The code layer follows a ref, not the working tree: `ref=` → `origin/<ref>` (or
the local branch) → `origin/develop` → `origin/HEAD` → `origin/main` →
`origin/master` → `HEAD`, with `.stamp` = `<ref> <sha>`. Building reads only
`<sha>` (`ls-tree`/`archive`/`grep`/`log`), so a refresh never checks out and
never writes inside a repo; local or uncommitted work is checked with scoped
`git grep`.

## Federation via OPENCODE_CONFIG

`share/fefo.zsh` exports `OPENCODE_CONFIG=<ws>/.fefo/federation.json` from the
workspace registry (`~/.config/fefo/workspaces`), so work inside any repo of the workspace picks up
`.fefo/FEDERATION.md` (workspace knowledge base and safety) without FEFO
writing inside the repo. The repo's own `AGENTS.md` wins inside it.

## Refresh automation

`fefo vault --changed` runs at session start. A periodic `refresh` value
(default `30m`) makes the generated method ask the orchestrator to create one
OpenCode automation `fefo-refresh` (shell, `vault --fetch --changed` in the
workspace). FEFO renders the instruction, not the automation: runtime state
belongs to OpenCode and the user approves it once. `refresh session` keeps only
the session-start step; `refresh off` drops the block.

## Model policy

Mode `cheap` pins the strongest allowed free model per dispatch; `default`
pins one configured model. `free on|zdr|off` decides the allowed set, default
`zdr` (zero retention / no training). A repo's `free=` overrides for lanes
touching it. Fallback is always on: sibling provider, next allowed free model,
then the configured last rung (`fallback`, `auto` = own model). Waves use at
most 3 lanes per free model over at least 2 free models. Variant is never
asked; the highest is used.

## Config merge order

Lowest to highest: global `~/.config/opencode`, `OPENCODE_CONFIG`, project
`opencode.json`/`opencode.jsonc`, `.opencode/opencode.json`/`opencode.jsonc`,
managed `/etc/opencode`. FEFO writes only `opencode.json` and the federation
file; personal overrides live in the user-owned files.

## Handoff root /var/tmp/fefo

Handoffs live outside the repos at `/var/tmp/fefo/<ws-slug>/<task>` (mode 700)
so lane reports never pollute Git.

## Installation built in

FEFO is the whitelabel; installation built in: `install.sh` + `install.zsh` +
`share/fefo.zsh` in this repo download FEFO as a tarball and install the CLI
plus the cmg/bng/doit helpers. `install.zsh --update` swaps `FEFO_HOME` in
place and keeps `~/.config/fefo`. `fefo init` owns setup; the installer asks no
model or agent questions.

## Agents: default set

`fefo init` and `fefo sync` copy missing agents from `.opencode/agents/`
(23 subagents, `mode: subagent`, no model pin) into the workspace. Only the
`vault-search` skill ships. FEFO generates no AI-scoped agents.
