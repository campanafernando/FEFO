# Demo transcript: FEFO over a two-repo orders app

Audience: AI interviewer. Length: about six minutes. This is a script with
verbatim commands and outputs from a real run, not a mock-up.

- FEFO CLI under test: `/home/fefo/fefo/campanafernando/FEFO/bin/fefo`
  (`fefo 3 (zsh)`)
- Demo workspace: `/tmp/fefo-demo`
- Environment: Linux, zsh 5.9, git 2.43, OpenCode 2.4.5
- Handoff root: `/var/tmp/fefo/fefo-demo/demo-task`
- No FEFO source was changed by this lane; this document is the only file it
  added.

`fefo` is not installed on `PATH` in this sandbox. The transcript uses the
absolute CLI path for `init`; for the shorter commands below, export the repo's
`bin` directory first:

```sh
export PATH="/home/fefo/fefo/campanafernando/FEFO/bin:$PATH"
cd /tmp/fefo-demo
fefo --version        # fefo 3 (zsh)
```

## 1. Problem framing

The challenge is to build an AI agent in 24 hours and then explain it. My answer
separates the agent from the workspace:

- The **agent** is the OpenCode orchestrator session plus the subagents it
  dispatches. It reads, decides and coordinates.
- **FEFO** is the workspace and written method around it: one manifest, one
  generated `AGENTS.md`, one knowledge base over independent Git repos, one
  graph, and a file-based handoff protocol.

To make that concrete without a giant codebase, the demo uses two tiny repos
with one real cross-repo flow and one deliberate bug:

```text
api/   FastAPI service
       GET /orders/{order_id} -> calculate_order_total
       calculate_order_total applies a 10% discount twice (the demo TODO)

web/   static page + small ES module
       loadOrder(1) -> GET http://localhost:8000/orders/1 -> renderOrder
```

The demo proves three things: the base is real, the orchestration is real, and
the handoff is auditable. It is deliberately not a chat UI demo.

## 2. The prepared workspace

```text
/tmp/fefo-demo
├── .fefo/workspace.zsh          # manifest: repos, policy, handoff root
├── AGENTS.md                    # generated orchestration method
├── opencode.json                # generated OpenCode config
├── AGENTS.local.md              # user-owned overrides (scaffold)
├── docs/vault/
│   ├── 00-INDEX.md              # workspace knowledge index
│   ├── api-vault/               # generated from HEAD @ 930d0be
│   ├── web-vault/               # generated from HEAD @ e39d940
│   ├── graph.json / graph.tsv   # one graph over notes + code
│   └── repos/{api,web}.md       # generated repo notes
├── api/                         # its own Git repo, FastAPI
└── web/                         # its own Git repo, static JS
```

The manifest is the source of truth:

```text
fefo 2
workspace fefo-demo
subagents cheap
fallback opencode-go/deepseek-v4.1-flash
refresh 30m
free zdr
parallel 4
handoff /var/tmp/fefo
browse on
vault on
claude on
agents default
repo api api role=api stack=fastapi vault=on test=pytest lint='ruff check .' run='uvicorn main:app --reload'
repo web web role=web stack=react vault=on
```

`fefo init` discovered both Git roots, detected the stacks, wrote the managed
files, and built one code vault per repo plus one graph over both. `--yes`
accepted the defaults: `subagents cheap`, `free zdr`, `refresh 30m`, browse on,
Claude files on, the default agent set, and a code vault for active repos. It
never deletes a repo.

## 3. `fefo init`

```sh
cd /tmp/fefo-demo
/home/fefo/fefo/campanafernando/FEFO/bin/fefo init --yes
```

First-run output in this sandbox:

```text
fefo: git init (OpenCode reads project config only inside a Git repository)
fefo: added api (api/fastapi)
fefo: added web (web/react)
fefo: added fefo-test-copy (service/generic)
fefo: added oc49-test (service/generic)
wrote opencode.json
wrote AGENTS.md
wrote AGENTS.local.md
wrote .fefo/federation.json
wrote .fefo/FEDERATION.md
wrote docs/vault/00-INDEX.md
wrote docs/vault/federation.md
wrote docs/vault/repos/api.md
wrote docs/vault/repos/web.md
wrote docs/vault/repos/fefo-test-copy.md
wrote docs/vault/repos/oc49-test.md
wrote docs/vault/decisions.md
wrote .opencode/bin/mcp
wrote .opencode/bin/browse-mcp
wrote .env.example
wrote .env.mcp.example
wrote CLAUDE.md
wrote .mcp.json
fefo: agents copied 23
fefo: vault api (1 modules, 0s)
fefo: vault web (1 modules, 0s)
fefo: vault fefo-test-copy (0 modules, 1s)
fefo: graph: 50 nodes, 35 edges, 0 unresolved about
fefo: fefo-demo ready at /tmp/fefo-demo
next: open opencode here; the orchestrator creates the refresh automation (approve once); manage it in OpenCode Desktop → Automations
```

Why four repos? The workspace's parent is `/tmp`, which already held two
unrelated sibling Git roots (`/tmp/fefo-test-copy` and `/tmp/oc49-test`), and
first-run discovery scans the workspace's siblings as documented. This is a
real FEFO behavior, not a failure. For a two-repo demo I removed those two
entries from the manifest and their generated notes/vaults, then re-ran the
generators:

```sh
cd /tmp/fefo-demo
# remove the two sibling `repo ...` lines from .fefo/workspace.zsh
rm -rf docs/vault/fefo-test-copy-vault docs/vault/repos/fefo-test-copy.md \
       docs/vault/oc49-test-vault docs/vault/repos/oc49-test.md
fefo sync
fefo vault --force
```

```text
fefo: vault api (1 modules, 1s)
fefo: vault web (1 modules, 0s)
fefo: graph: 22 nodes, 25 edges, 0 unresolved about
```

A second `fefo init --yes` is safe and idempotent; it does not re-add siblings
and only refreshes moved vaults:

```sh
$ fefo init --yes
fefo: vault api unchanged
fefo: vault web unchanged
fefo: fefo-demo ready at /tmp/fefo-demo
next: open opencode here; the orchestrator creates the refresh automation (approve once); manage it in OpenCode Desktop → Automations
```

Talking point: on a clean parent directory the first run lists only `api` and
`web`; the sibling behavior is exactly why the challenge preparation doc says
to use a fresh parent.

## 4. Graph queries with real `path:line`

The query output format is `kind<TAB>label<TAB>path:line`. From the workspace
root:

```sh
$ fefo graph --query calculate_order_total
symbol	calculate_order_total	api/app/services.py:4

$ fefo graph --query formatCurrency
symbol	formatCurrency	web/src/main.js:3
```

The CLI resolves the workspace by walking up, so the same query works from
inside either repo:

```sh
$ cd /tmp/fefo-demo/api
$ fefo graph --query calculate_order_total
symbol	calculate_order_total	api/app/services.py:4

$ cd /tmp/fefo-demo/web
$ fefo graph --query formatCurrency
symbol	formatCurrency	web/src/main.js:3
```

A broader term shows the cross-repo edges:

```sh
$ fefo graph --query Order
model	Order	api/app/models.py:4
symbol	calculate_order_total	api/app/services.py:4
symbol	get_order	api/app/main.py:15
symbol	renderOrder	web/src/main.js:10
route	GET /orders/{order_id}	api/app/main.py:14
commit	930d0be feat: seed orders API with total calculation TODO	docs/vault/api-vault/recent.md:1
commit	e39d940 feat: seed static order page	docs/vault/web-vault/recent.md:1
```

The interviewer-facing point: the agent does not read both repositories first.
It opens `api/app/services.py:4`, sees the double subtraction at lines 10–11,
and only then runs scoped `git grep` inside the files the graph named:

```python
# api/app/services.py
4:  def calculate_order_total(order: Order) -> float:
10:     total = order.subtotal - (order.subtotal * order.discount_pct / 100)
11:     total = total - (total * order.discount_pct / 100)   # annotation: applied twice
```

The call site is `api/app/main.py:18` inside the route declared at
`api/app/main.py:14`; the web side formats the returned total at
`web/src/main.js:3` and renders it at `web/src/main.js:10`.

## 5. Vaults come from tracked refs, not checkouts

```sh
$ fefo vault --changed
fefo: vault api unchanged
fefo: vault web unchanged
```

`docs/vault/api-vault/00-INDEX.md` header:

```text
repo api · stack fastapi · ref HEAD @ 930d0be · generated by fefo vault
```

Each vault's `.stamp` holds the exact pair used:

```text
$ cat docs/vault/api-vault/.stamp
HEAD 930d0be6c956b212ec0bc9728b3d93f41c890c34
$ cat docs/vault/web-vault/.stamp
HEAD e39d9404decb87ee8f14bbed1156e48e9a685edd
```

The generated module note is the map from module to symbols:

```text
## Files (4)
api/app/__init__.py
api/app/main.py
api/app/models.py
api/app/services.py

## Definitions
api/app/main.py — health:10, get_order:15
api/app/models.py — Order:4, LineItem:10
api/app/services.py — calculate_order_total:4, format_receipt_line:15

## Routes
- GET /health → health
- GET /orders/{order_id} → get_order

## Models
- LineItem (api/app/models.py:10)
- Order (api/app/models.py:4)
```

Talking point: the build reads `<sha>` with `git ls-tree`, `git archive` into a
temporary directory, `git grep <sha>` and `git log <sha>`. It never checks out
the repo and never writes inside it. Uncommitted work is not in the code layer;
that is checked with scoped `git grep`. `--changed` compares the stamp and is
instant when the ref has not moved. `--fetch` updates remote refs first, and the
default `refresh 30m` turns into one `fefo-refresh` automation in OpenCode.

## 6. One handoff, two disjoint lanes

```sh
$ fefo handoff demo-task research implementation
/var/tmp/fefo/fefo-demo/demo-task
```

Generated layout (mode 700 root):

```text
/var/tmp/fefo/fefo-demo/demo-task
├── README.md                 # targets, rules, decisions, lane table
├── research/
│   ├── CONTRACT.md           # read-only questions and output
│   ├── report.md             # real graph results + smallest safe change
│   └── DONE                  # empty marker, present
└── implementation/
    └── CONTRACT.md           # owned files, do-not-touch, checks
```

Filled lane table from `README.md`:

```text
## Lanes
| Lane | Dir | Status | Owns |
|---|---|---|---|
| research | research/ | done | read-only |
| implementation | implementation/ | pending | api/app/services.py, api/tests/test_services.py |
```

The status command is the audit trail:

```sh
$ fefo handoff demo-task --status
lane | DONE? | report lines | last modified
implementation | no | 0 | 2026-12-05 23:58
research | yes | 32 | 2026-12-05 23:58
```

Talking point: lanes own files, not vague tasks. Research is read-only; the
implementation lane owns only `api/app/services.py` and
`api/tests/test_services.py`, and is told not to touch `api/app/main.py`,
`api/app/models.py` or anything under `web/`. `CONTRACT.md` makes that
reviewable. The handoff README is the resumable state; a lane writes
`report.md` and then an empty `DONE`, and `--status` shows exactly what
finished. The implementation lane is intentionally left pending so the demo can
show the dispatch step rather than pre-baked success.

## 7. `fefo doctor`

```sh
$ fefo doctor
workspace: /tmp/fefo-demo (cwd)
portability:
  ✓ OS: Linux
  ✓ zsh 5.9 (>= 5.8)
  ✓ tools: GNU (date -d, stat -c)
  ✓ opener: xdg-open
✓ opencode (opencode v2.4.5)
✓ git
✓ browse
! ponytail plugin missing (optional)
! caveman skill missing (optional)
✓ workspace is in a Git repository
✓ manifest parses
✓ sync --check clean
repos:
  repo | parent | ref@sha | vault
  api | - | HEAD@930d0be | fresh
  web | - | HEAD@e39d940 | fresh
✓ graph.json (3m old)
  nodes: business 6, code 16 (22 records)
! refresh automation: unknown (opencode api unavailable)
! federation layer not exported — open a new shell (share/fefo.zsh exports OPENCODE_CONFIG for the current directory)
FEFO itself: fefo update
```

Read the warnings honestly:

- `ponytail` and `caveman` are optional recommendations; their absence does not
  affect the workspace.
- `refresh automation: unknown` is a headless-sandbox result: the automation
  probe needs the OpenCode API. In a session, the orchestrator creates
  `fefo-refresh` once and doctor reports active, paused or missing.
- The federation warning is specific to this image: the installed
  `/home/fefo/.local/bin/zsh` wrapper forces `HOME`/`ZDOTDIR`, and a global
  `.zshenv` exports another workspace's `OPENCODE_CONFIG`. With the workspace's
  own environment, doctor prints `✓ federation layer active`:

  ```text
  $ OPENCODE_CONFIG=/tmp/fefo-demo/.fefo/federation.json ... fefo doctor
  ...
  ! refresh automation missing — create it in OpenCode Desktop → Automations
  ✓ federation layer active
  ```

  A normal shell gets the same export from `share/fefo.zsh`; the exact
  clean-environment invocation used here is in the appendix.

Everything FEFO owns — manifest, sync check, both refs/vaults, graph — is
green. `✓ sync --check clean` means no generated file has drifted from the
manifest.

## 8. Talking points to volunteer

### Disjoint lanes, not parallel chaos

Each lane has an explicit, non-overlapping file list in `CONTRACT.md`.
Implementation lanes get one worktree and branch each; the integration lane is
the one that merges and runs the full suite. Subagents never commit, push,
merge or deploy unless their lane owns that step and the user authorized it.
The handoff directory keeps targets, rules, decisions and status so a compacted
or brand-new session resumes instead of redoing finished work.

### Model policy is explicit

The manifest says `subagents cheap`: at dispatch, pick the strongest allowed
free model, use its highest variant, and pin it on every subagent call. The
default privacy policy is `free zdr` — only free models documented as zero data
retention and no training. `on` allows any free model, `off` allows none, and a
repo can override with `free=`. Fallback is always on: same model on the sibling
provider, then the next allowed free model, then the configured last rung
(here `opencode-go/deepseek-v4.1-flash`). A wave runs at most three lanes per
free model and spreads over at least two free models, so parallelism does not
become a rate-limit incident. The orchestrator tells the user when a paid model
or its own model is used.

### Vaults from tracked refs

Every repo's vault is tied to `<ref> <sha>`: `HEAD @ 930d0be` and
`HEAD @ e39d940` in this demo. The build is read-only against the repository
and derived from the commit, so the index is reproducible. The tradeoff is
explicit: uncommitted work is not in the code layer; use scoped `git grep` for
that. `fefo vault --changed` is the fast path, `--fetch` updates remotes, and
`fefo doctor` reports `fresh`/`stale` per repo.

### Why a graph instead of embeddings

It is local, deterministic, serverless, fast (roughly 0.2 s in the documented
target), and works from an exact commit. The graph indexes the base; it does not
replace reading the file. There is no semantic search yet, and that is a named
roadmap item rather than a hidden limitation.

### What the demo proves

The base is real (`init`/`vault`/`graph` produce inspectable files), the
orchestration is real (`handoff`/`CONTRACT.md`/`report.md`/`DONE`), and the
audit trail is real (`--status` shows completion and report size without asking
the model to remember).

## 9. Likely AI-interviewer questions

**Did you build an agent or a framework?**
The agent is the OpenCode orchestrator plus the subagents it dispatches. FEFO
is the workspace and the written method that makes those agents reliable across
independent repos. FEFO adds no runtime, mode, plugin or slash command;
orchestration lives in the generated `AGENTS.md`.

**How does the agent find the right code?**
`fefo vault --changed`, then `fefo graph --query <term>`, then open the returned
note or `path:line`, then `git grep` only inside the named files. In the demo,
`calculate_order_total` resolves to `api/app/services.py:4` from anywhere in the
workspace.

**How do parallel agents avoid stepping on each other?**
Disjoint file ownership written into each lane's `CONTRACT.md`, one
worktree/branch per implementation lane, and a single integration lane. The
handoff README is the shared state; the `--status` table is the audit.

**How do you control cost and data retention?**
Free-first with `free zdr` by default, a pinned model per call, a bounded number
of lanes per model, and an explicit fallback ladder with notification when a
paid or user model is used.

**What breaks or what are the limits?**
Uncommitted work is outside the code vault; weak free models can leak
chat-template tokens and need output checks; first-run sibling discovery can
add unexpected repos on a busy parent; the refresh automation needs OpenCode;
the graph is lexical, not semantic. Each has a documented workaround or is on
the roadmap.

**What would you do with another day?**
Semantic search on top of the existing graph, a headless render test for the
viewer, broader `fefo init` interactive coverage, and an automatic OpenCode
upgrade behind the existing version check.

## 10. One-sentence close

FEFO is a small workspace and a written method that let one orchestrator turn
several independent repos into disjoint, resumable lanes with a shared,
tracked-ref knowledge base; this demo shows the base, the graph lookup, the
handoff state machine and the health check, with real `path:line` results.

## Appendix: reproduction details

The commands above were run from `/tmp/fefo-demo`. The two sample repos were
created first and committed so the vault had tracked refs:

```sh
cd /tmp/fefo-demo/api
git init -q -b main
git config user.name "FEFO Demo"
git config user.email "demo@example.com"
git add -A
git commit -q -m "feat: seed orders API with total calculation TODO"

cd /tmp/fefo-demo/web
git init -q -b main
git config user.name "FEFO Demo"
git config user.email "demo@example.com"
git add -A
git commit -q -m "feat: seed static order page"

cd /tmp/fefo-demo
/home/fefo/fefo/campanafernando/FEFO/bin/fefo init --yes
```

Handoff content is real but sample work: `research/report.md` records the
`calculate_order_total` findings above and `research/DONE` exists;
`implementation/` has only its `CONTRACT.md`, so the dispatch step remains
visible. No subagent was run for this demo, and no commit, push, merge or
deploy was performed outside the two sample repos.

Clean-environment doctor check used in section 7 (the sandbox wrapper otherwise
overrides `OPENCODE_CONFIG`):

```sh
# /tmp/opencode/fefo-zdotdir/.zshenv
module_path=(/home/fefo/.local/opt/zsh/usr/lib/x86_64-linux-gnu/zsh/5.9)
fpath=(/home/fefo/.local/opt/zsh/usr/share/zsh/functions/*(N) $fpath)
export PATH="/home/fefo/.local/bin:$PATH"
export OPENCODE_CONFIG=/tmp/fefo-demo/.fefo/federation.json
export FEFO_WORKSPACE=/tmp/fefo-demo
```

```sh
cd /tmp/fefo-demo
ZDOTDIR=/tmp/opencode/fefo-zdotdir HOME=/home/isabella \
OPENCODE_CONFIG=/tmp/fefo-demo/.fefo/federation.json \
/home/fefo/.local/opt/zsh/bin/zsh \
/home/fefo/fefo/campanafernando/FEFO/bin/fefo doctor
```

Known sandbox-specific notes:

- The first `fefo init` also saw `/tmp/fefo-test-copy` and `/tmp/oc49-test`
  because `/tmp` was a busy parent; the two entries were pruned as shown above.
- The installed `zsh` wrapper forces `HOME` and `ZDOTDIR`; this is why the
  default `fefo doctor` federation line is a warning in this image.
- `opencode api` is not serving an automation list here, so the refresh
  automation probe reports `unknown` (or `missing` in the clean-environment
  run).
