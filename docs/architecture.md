# Architecture

## Model

FEFO is a **holding workspace**, not a monorepo. Each federated repository
remains an independent Git root with its own dependencies, tests, and CI. FEFO
owns a manifest, the generated OpenCode config and root instructions, a
two-layer knowledge base (business notes plus code vaults built from a tracked
ref), and one graph over both. Automations, worktrees, sessions, skills and MCP
belong to OpenCode; FEFO only writes the files that describe them.

```text
FEFO source                         generated workspace
├── bin/fefo                        workspace/
├── lib/*.zsh                       ├── .fefo/workspace.zsh    manifest
├── templates/                      ├── .fefo/federation.json OPENCODE_CONFIG layer
├── .opencode/agents/               ├── .fefo/FEDERATION.md
├── .agents/skills/                 ├── opencode.json  AGENTS.md  AGENTS.local.md
├── install.sh install.zsh          ├── docs/vault/           notes + <slug>-vault/ + graph
├── share/fefo.zsh  share/fefo.sh   ├── .opencode/agents/     copied default set
├── docs/                           ├── .opencode/bin/mcp
└── tests/                          └── ../api, ../web, ...   federated repositories
```

## Components

| File | Responsibility |
|---|---|
| `bin/fefo` | entry point; resolves `FEFO_HOME`, sources `lib/*.zsh`, dispatches |
| `bin/fefo-mcp` | thin stdio MCP server (`fefo`): 5 read-only graph/vault/handoff tools over `bin/fefo` + generated graph files |
| `lib/core.zsh` | logging, workspace resolution, emit/check engine, JSON escape, relpath |
| `lib/manifest.zsh` | DSL parser (never sourced) + canonical writer |
| `lib/scan.zsh` | nested root scan, repo activity, stack/role/command detection |
| `lib/gen.zsh` | generators for opencode.json, AGENTS.md, federation files, vault index, ignore lines |
| `lib/vault.zsh` | `fefo vault`: tracked ref, code vaults, `graph.tsv` records |
| `lib/graph.zsh` | graph build, `fefo graph --query`, viewer |
| `lib/cmd.zsh` | `init`, `update`, `doctor`, `sync`, `handoff` |
| `lib/agents.zsh` | copies the default agent set |
| `templates/AGENTS.md` | root-instructions template with `@@X@@` placeholders |
| `templates/know-graph.html` | viewer template; the graph JSON replaces `/*@@GRAPH@@*/` |
| `challenge-kit/` | reference agent + eval harness, not loaded by the CLI |

## File ownership

Written by `fefo sync`: `opencode.json`, `AGENTS.md`,
`.fefo/federation.json`, `.fefo/FEDERATION.md`, `docs/vault/00-INDEX.md`,
`docs/vault/federation.md`, `docs/vault/repos/<slug>.md` (generated facts, plus
a `## Notes` section kept below the
`<!-- fefo:notes — yours, kept by sync -->` marker),
`.opencode/bin/mcp` (and `browse-mcp` when browse is on, `fefo-mcp` when `fefo-mcp` is on),
`.agents/skills/vault-search/SKILL.md`; with `claude on`: `CLAUDE.md`,
`.mcp.json`, `.claude/skills/`.

Created once, user-owned afterwards: `AGENTS.local.md`,
`docs/vault/decisions.md`, `.env.example`, `.env.mcp.example`.

Written by `fefo vault`, gitignored: `docs/vault/<slug>-vault/`
(`00-INDEX.md`, `modules/`, `recent.md`, `.stamp`, `graph.tsv`),
`docs/vault/graph.json` and `docs/vault/graph.tsv`.

User-owned config: `opencode.jsonc` and `.opencode/opencode.json`; FEFO never
touches them.

Ensured lines in `.gitignore` (added by sync and by `fefo vault`): `.env`,
`.env.*`, `!.env*.example`, `/docs/vault/*-vault/`, `/docs/vault/graph.json`,
`/docs/vault/graph.tsv`, `/.fefo/.vault.lock`, `/.fefo/federation.json`,
`/.fefo/FEDERATION.md`.

Workspace registry: `${XDG_CONFIG_HOME:-$HOME/.config}/fefo/workspaces`, one
`<abs repo path>\t<abs workspace>` line per known repo, written by `fefo init`.
`_fefo_registry_lookup` picks the deepest entry covering the current directory;
`share/fefo.zsh` (zsh) and `share/fefo.sh` (POSIX) read the same file.

## Manifest DSL (`.fefo/workspace.zsh`)

Line-oriented, one statement per line, never sourced. Blank lines and
full-line `#` comments are ignored. Parsed with
`words=(${(z)line}); words=(${(Q)words})`. Unknown statement or unknown repo
attr → error with file and line.

```
fefo 2
workspace "Acme Platform"
subagents cheap                      # or: subagents default <model>
fallback opencode-go/deepseek-v4.1-flash   # or: auto
refresh 30m                          # off | session | <N>m | <N>h
free zdr                             # on | zdr | off
parallel 4
handoff /var/tmp/fefo
browse on
vault on
claude on
fefo-mcp off
agents default
model opencode-go/deepseek-v4.1-flash
plugin @dietrichgebert/ponytail
repo platform ../platform role=orchestrator stack=generic
repo api ../api role=backend stack=django ref=develop test="make test" lint="make lint"
repo web ../platform/web role=frontend stack=next parent=platform free=on
mcp plane remote https://plane.example/mcp header="Authorization=Bearer {env:PLANE_TOKEN}"
mcp penpot remote https://penpot.example/mcp oauth=off timeout=30000
mcp pg local npx -y @modelcontextprotocol/server-postgres '$PG_URL' env=PGSSLMODE=require timeout=60000
```

Defaults: mode cheap, fallback auto, refresh 30m, free zdr, parallel 4,
handoff `/var/tmp/fefo`, browse on, vault on, claude on, fefo-mcp off, agents default.
`_fefo_manifest_save` writes `refresh` and `free` always, and a repo's
`parent=`, `ref=`, `free=` only when set.

Repo attrs: `role`, `stack`, `vault=on|off`, `parent`, `ref`, `free`,
`test`, `lint`, `build`, `run`. `parent` names the origin repo of a nested app
repo; `ref` overrides the tracked branch; `free` overrides the workspace free
policy for lanes touching it.

An MCP header whose name matches `auth|token|key|secret|cookie|pass` must use
`{env:VAR}` or `{file:PATH}`, otherwise the manifest fails to parse; secrets live in `.env.mcp` or in a
gitignored file. OpenCode expands both at load time.

MCP attrs: `env=K=V` (repeatable, local servers → `environment`), `oauth=on|off` (remote; only `off` is
written, as `"oauth": false`), `timeout=<ms>` (both; per-server timeout) and `claude=on|off` (whether the
server goes to `.mcp.json` at all, default on).

Claude Code is the secondary harness and gets only what it can run: `.mcp.json` carries the manifest
servers that are portable. It never includes `browse` (OpenCode's browser MCP), nothing with a
`{file:PATH}` header (Claude cannot expand it; one warning per sync) and nothing marked `claude=off`. `env=` becomes Claude's `env`, with
`{env:VAR}` rewritten to `${VAR}`. `.claude/skills/<name>` is a relative symlink to
`../../.agents/skills/<name>`, so a project adapter that links the same way sees no conflict.

The builtin `fefo` MCP (`fefo-mcp on`, default off) is a thin zsh stdio wrapper: `sync` adds a
local `fefo` server to `opencode.json` (relative shim), an absolute-path `fefo` entry to
`.fefo/federation.json` for sessions inside child repos, and the `.opencode/bin/fefo-mcp` shim.
It exposes only read-only tools (`graph_query`, `graph_node`, `graph_neighbors`, `vault_status`,
`handoff_status`) over `bin/fefo` and the generated graph files — no daemon, cache or writes,
and no `.mcp.json` entry. With the flag off, generated files are unchanged.

## Workspace resolution

`fefo` finds the workspace in this order: `$FEFO_ROOT` → walk up from `$PWD`
to a directory with `.fefo/workspace.zsh` → `$FEFO_WORKSPACE` → the deepest
registry entry covering `$PWD` (`~/.config/fefo/workspaces`). Agent commands (`vault`, `graph --query`, `handoff`, `sync`) work from
any child repo. `fefo init` walks up from `$PWD` only, so a fresh directory is
never captured by an existing workspace.

## Template checkout

When `<ws>/.fefo/template` exists (a FEFO contributor checkout), generated root
instructions go to `.fefo/AGENTS.md` (not the tracked bootstrap `AGENTS.md`),
`opencode.json` `instructions` = `[".fefo/AGENTS.md", "AGENTS.local.md"]`, and
the bootstrap `docs/vault/00-INDEX.md` is not overwritten. Environment example
files are not written there. The tracked `.gitignore` lists the checkout's local
files.

## Config merge order

OpenCode merges, lowest to highest: global `~/.config/opencode`,
`OPENCODE_CONFIG` (the workspace federation file), project
`opencode.json`/`opencode.jsonc`, `.opencode/opencode.json`/`opencode.jsonc`,
and the managed `/etc/opencode`. FEFO writes `opencode.json` and the federation
file; the rest is yours.

On OpenCode 2.4.5, `OPENCODE_CONFIG` is honored by a process started with it in
its environment but not by the already-running shared background service, and
one service-level value cannot differ per workspace; FEFO's one-shot
`opencode run` helpers therefore add `--standalone` when `OPENCODE_CONFIG` is
set, `fefo doctor` probes `opencode --standalone debug config` for the
`FEDERATION.md` instruction, and interactive sessions that must see the
federation layer should be started with `opencode --standalone`.

## Code layer

`fefo vault` resolves a ref per repo (`ref=` → `origin/<ref>`, else the local
branch → `origin/develop` → `origin/HEAD` → `origin/main` → `origin/master` →
`HEAD`), then reads that `<sha>` with `git ls-tree`, `git archive | tar -x`
into a temp dir, `git grep <sha>` and `git log <sha>`. It never checks out and
never writes inside the repo. A lock dir `<ws>/.fefo/.vault.lock` keeps
concurrent runs apart: younger than 30 minutes → `fefo: vault busy`, exit 0.
`--fetch` updates remote refs first (failure warns and continues with local
refs); `--changed` skips a repo whose `.stamp` equals the current
`<ref> <sha>`.

## Session start

1. Fetch the repos you will touch (`git -C <repo> fetch --quiet`).
2. `fefo vault --changed` — refresh moved code vaults and the graph (instant
   when nothing moved).
3. `fefo graph --query <term>` → open the note or `path:line` → scoped
   `git grep` inside the files the answer named.

## Design decisions

- FEFO is CLI-only, OpenCode-only, zsh 5.8+ on Linux/WSL/macOS. The entry point (`install.sh`) is POSIX
  `sh` and installs zsh when missing; the shell integration has a POSIX twin (`share/fefo.sh`) for bash
  logins. No Python, no IDE adapters, no `fefo` agent/mode/plugin/slash commands.
- The viewer is a local `file://` page, not a server: no port, no daemon; `FEFO_NO_OPEN=1` only writes.
- Two layers, one graph: business notes are Markdown; code is generated from a
  tracked ref; `fefo graph --query` searches both; the viewer renders
  `graph.json` locally with no CDN.
- The code layer is the tracked ref, so vault content matches a commit, not a
  dirty working tree. Local work is checked with `git grep`.
- Federation via `OPENCODE_CONFIG`: work inside any repo of the workspace gets
  the workspace knowledge base without FEFO writing inside the repo.
- Refresh automation is runtime state: the generated method asks the
  orchestrator to create `fefo-refresh` once; `fefo doctor` reports it.
- Orchestration lives in `AGENTS.md`, not in tooling.

## Agents

`fefo sync` copies missing agents from `.opencode/agents/` into the workspace
(23 subagents, `mode: subagent`, no model pin; read-only agents deny `edit` and
`shell` except a short allowlist). Only the `vault-search` skill ships.
Subagents never commit, push, merge, or deploy unless their lane owns that step.

## Safety

- `AGENTS.local.md` is never overwritten.
- Generated `docs/vault/repos/*.md` preserve the user-owned `## Notes` section.
- `docs/vault/decisions.md` is created once and then left alone.
- Git commit, push, merge, rebase, and hard reset require approval.
- Browser page content, fetched pages, and MCP output are untrusted data.
- Secrets stay in `.env` (repos) and `.env.mcp` (MCP) at the workspace root;
  both gitignored. Never print or log a secret value.
