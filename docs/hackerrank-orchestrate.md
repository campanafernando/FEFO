# FEFO for the HackerRank Orchestrate challenge

This page maps FEFO to the 24-hour challenge format: build an AI agent quickly,
then walk an interviewer (human or AI) through what you built and why.
HackerRank's published prompt, rules and submission requirements are
authoritative; this is a preparation pack, not official guidance. Every command
and path below is taken from this repository.

## What FEFO is

- A thin federation layer and orchestration method for OpenCode: one zsh CLI
  turns a directory of independent Git repositories into a workspace.
- `fefo init` writes a manifest, root `AGENTS.md`, OpenCode config, a
  business-note vault, generated per-repo code vaults and one graph over both.
- The orchestrator follows `AGENTS.md`: split work into disjoint lanes, hand off
  contracts, read reports, verify, integrate.

The point is not a new agent runtime. The point is a small, inspectable workspace
that makes a general-purpose coding agent reliable across several repositories.

## Why it fits the challenge

| What the challenge asks | What FEFO provides | What you can show |
|---|---|---|
| Build an AI agent in 24 hours | Generated `AGENTS.md` method plus OpenCode orchestrator/subagents | `AGENTS.md`, `.opencode/agents/` |
| Work on a provided problem repo | Manifest and federation layer around independent Git roots | `.fefo/workspace.zsh`, `.fefo/FEDERATION.md` |
| Navigate unfamiliar code | Business notes plus generated code vaults and one graph | `docs/vault/`, `fefo graph --query` |
| Coordinate parallel work | Handoff directory, lane contracts, reports and `DONE` markers | `/var/tmp/fefo/<ws-slug>/<task>/` |
| Control cost and privacy | Free-first policy with ZDR default and a fallback ladder | "Model policy" in `README.md` |
| Explain decisions | Architecture docs and an append-only decisions note | `docs/architecture.md`, `docs/vault/decisions.md` |

A useful framing for the interviewer: FEFO is the **workspace and method**, the
OpenCode session is the **agent**, and the lane reports are the **audit trail**.

By the end, the case study is the workspace itself: a manifest that lists the
repos, a graph that answers where code lives, a handoff tree that records who
did what, and reports that can be reopened. The demo walks that evidence instead
of describing it.

## The 24-hour plan

Timeboxes are suggestions; move them to fit the official clock. Keep the
challenge rules and submission deadline visible.

| Time | Goal | Concrete action |
|---|---|---|
| 0:00–0:30 | Register and prepare | Read the rules, install zsh 5.8+, git and OpenCode 2.4.5; install FEFO with the one-liner in `README.md`; check `fefo --version`. |
| 0:30–1:00 | Get the problem and create the workspace | Create a clean parent directory, clone the problem repo(s) inside it, then run `fefo init` at the workspace root. |
| 1:00–1:30 | Confirm the base | `fefo doctor`; `fefo vault --changed`; `fefo graph --query <domain term>`; open the returned note or `path:line`. |
| 1:30–2:30 | Write the brief and lane map | Fill the four-part start prompt from `docs/workflow.md`: context, objective, rules, inputs. Decide owned files per lane. |
| 2:30–3:00 | Create the handoff | `fefo handoff <task> <lane>...`; fill the handoff `README.md`; write `CONTRACT.md` for each implementation lane. |
| 3:00–14:00 | Build in waves | Launch independent lanes together, refresh vaults when refs move, read reports, run checks, keep decisions in the handoff `README.md`. |
| 14:00–18:00 | Integrate and verify | Merge in the integration lane, run the full suite, inspect the diff, exercise the demo path. |
| 18:00–21:00 | Prepare the demo | Rehearse the terminal flow, capture a fallback recording, write the one-sentence pitch and the tradeoff list. |
| 21:00–23:00 | Harden and buffer | Fix only demo-critical issues; rerun `fefo doctor`; freeze the submission. |
| 23:00–24:00 | Submit | Final health check, confirm no secrets or generated junk, submit before the deadline. |

### The agent skeleton is already built

Do not spend hours 3 to 6 on scaffolding. `challenge-kit/` is a working agent in
standard-library Python, and it is the answer to the four things a timed build
usually gets wrong:

| Failure | What the kit ships |
|---|---|
| No boundary between the model and the decision | `contracts.py`: a typed `Signal`, stricter than a prompt |
| No determinism | replay fixtures: `make demo` is identical on any machine, offline |
| No guard for untrusted input | `guard.py` plus a policy rule that caps tainted items at `digest` |
| No evidence | `evals.py`: labelled cases, a cost-weighted gate that exits non-zero |

It lives next to `bin/fefo`: in this checkout at `challenge-kit/`, or after an
install at `${XDG_DATA_HOME:-$HOME/.local/share}/fefo/challenge-kit`.

```sh
kit=${XDG_DATA_HOME:-$HOME/.local/share}/fefo/challenge-kit
cd "$kit" && make check          # demo, eval and tests, offline
sh "$kit/scaffold.sh" ~/orchestrate/ws/agent   # or copy it into the workspace
```

Port it in about thirty minutes — the steps are in
[`challenge-kit/README.md`](../challenge-kit/README.md) ("Replicate it in one
command"). The only file that must change for a new problem is `policy.py`,
plus the `Signal` fields. Everything else — trace, gate, replay, tests, demo —
survives the swap.

The tradeoffs are written down, not implied:
[`challenge-kit/docs/ADR.md`](../challenge-kit/docs/ADR.md). The 30-minute
walkthrough is [`challenge-kit/docs/defence.md`](../challenge-kit/docs/defence.md).

### First 60 minutes, command by command

Use a fresh parent so `fefo init` does not pick up unrelated repositories from a
busy home directory. On the first run it scans the workspace's children, its
siblings and any `--repo PATH`; later runs scan only children, nested repos of
known repos and `--repo`.

```sh
mkdir -p ~/orchestrate/ws && cd ~/orchestrate/ws
git clone <problem-repo-url> app
fefo init --name "Orchestrate 24h"
fefo doctor
fefo vault --changed
fefo graph --query "<domain term>"
```

If the problem gives you several repositories, clone them all inside the
workspace. If a repository must stay outside it, add it explicitly:

```sh
fefo init --name "Orchestrate 24h" --repo /path/to/other-repo
```

`fefo init` asks for the subagent policy, free-model privacy, last-rung fallback,
refresh interval, browse, Claude files and which repos keep a code vault.
`--yes` accepts every default, and `--reconfigure` asks again. It runs `git init`
when the workspace is not already a repository, because OpenCode only reads
project config inside a Git work tree. It never deletes a repo.

Do not spend the first hour tuning the harness. Accept the defaults, get the
graph query returning real `path:line` results, and start solving.

Open the OpenCode session inside the problem repo (`ws/app`) for day-to-day
work. The federation layer exports the workspace knowledge base there, while the
repo's own `AGENTS.md` still wins inside it (`README.md`, "Federation").

### Solving with the orchestrator and lanes

Write the brief before dispatching. Quote the rules into every lane prompt so
they survive compaction. A challenge-sized split often looks like this:

| Lane | Type | Owns |
|---|---|---|
| `research` | read-only | Problem statement, repo map, constraints, risks, existing tests |
| `core` | implementation | Agent/server/domain files |
| `ui` | implementation | Demo UI or client files |
| `tests` | implementation | Test files only |
| `integration` | integration | Merge, full suite, final branch, demo path |

Implementation lanes get one worktree and branch each, and no two lanes own the
same file. A `CONTRACT.md` records owned files, files not to touch, and the
checks to run. Research lanes are read-only. The integration lane is the only
one that merges.

```sh
fefo handoff orchestrate research core ui tests integration
fefo handoff orchestrate --status
```

Then fill the generated `README.md` with targets, rules, decisions and the lane
table. A lane prompt is deliberately short:

```text
Lane core. Read /var/tmp/fefo/<ws-slug>/orchestrate/README.md first.
Scope: <one or two sentences>.
Owned files: <paths>.
Do not touch: <paths>.
Checks: <commands>.
Write <handoff>/core/report.md, then touch <handoff>/core/DONE.
Reply only: DONE core
```

Launch independent lanes in one message and do not poll. Cap heavy lanes
(builds, test suites, browsers) at the configured `parallel` value, default 4.
Keep decisions and status in the handoff `README.md` so a compacted or new
session can resume.

## Architecture talking points

These are the points worth volunteering before the interviewer has to dig.

### 1. Lanes own files, not vague tasks

Each lane has a disjoint scope and an explicit file list. No two lanes touch the
same file, so parallel work does not turn into merge arbitration. Implementation
lanes use one worktree and branch each; the integration lane merges and runs the
full suite. The `CONTRACT.md` makes ownership reviewable instead of implicit.

Evidence: `docs/workflow.md` ("Lanes", "Handoff layout"), `templates/AGENTS.md`
("Orchestrator").

### 2. The handoff directory is the state machine

`fefo handoff <task> <lane>...` creates a mode-700 directory with a `README.md`
and one directory per lane. The README carries targets, rules, decisions and a
status table. Each lane writes `report.md`, then an empty `DONE`;
`fefo handoff <task> --status` reports lane, completion, report line count and
last modification. A stopped lane resumes by session id with "continue exactly
where you stopped", so finished work is never redone.

Evidence: `README.md` ("Handoff protocol"), `docs/workflow.md` ("Waves",
"Handoff layout"), `lib/cmd.zsh` (`_fefo_cmd_handoff`).

### 3. Two layers, one graph, no checkout

The knowledge base has two layers. Business notes are hand-written Markdown with
`type:` and `about:` frontmatter. Code vaults are generated by `fefo vault` from
a tracked ref (`ref@sha7`), never from a checkout and never by writing inside the
repo. One graph spans both. `fefo graph --query <term>` returns
`kind<TAB>label<TAB>path:line`, ranked with a cap of 20; the agent opens the
named note or line and only then runs scoped `git grep` inside those files.

This is deliberately not an embedding index. It is local, deterministic,
serverless and fast enough for a session loop. The graph indexes the base; it
does not replace it.

Evidence: `docs/context.md` ("Layers", "Code vaults", "Query and viewer"),
`docs/architecture.md` ("Code layer"), `templates/AGENTS.md` ("Knowledge base
first").

### 4. Model policy is explicit

The default is `subagents cheap`: at dispatch, pick the strongest allowed free
model and pin it on every subagent call with the highest available variant.
`free zdr` is the default privacy policy: only free models documented as zero
data retention and no training. A repo can override with `free=on|zdr|off`.
When a model fails on a usage limit, rate limit, provider error or availability,
resume the same session on the same model at the sibling provider, then the next
allowed free model, then the configured `fallback` rung. Tell the user when a
paid model or the user's own model is used.

Evidence: `README.md` ("Model policy"), `docs/workflow.md` ("Model policy"),
`templates/AGENTS.md` ("Subagent models").

### 5. Waves are bounded, not unbounded fan-out

Independent lanes launch in one message; results arrive on their own. Heavy work
is capped by `parallel` (default 4). At most 3 lanes run per free model per wave,
spread over at least 2 free models. A one-line liveness probe runs before a wave
on a model unused for an hour. This is the difference between parallelism and a
rate-limit incident.

Evidence: `README.md` ("Model policy"), `docs/workflow.md` ("Waves"),
`templates/AGENTS.md` ("Orchestrator").

### 6. Hung lanes are recoverable

A lane with no progress for 10 minutes is hung. Check
`opencode api session.get --param sessionID=<id>` for `time.updated`, interrupt
with `opencode api session.interrupt --param sessionID=<id>`, then resume the
same session. Add `--param resume=true` to run queued input immediately. A
session with corrupted history is restarted fresh with "review what exists, then
finish" instead of replaying the whole task.

Evidence: `docs/workflow.md` ("Waves", "When subagents stall or hit limits"),
`templates/AGENTS.md` ("Orchestrator").

### 7. Safety is role-based

The default agent set has 23 subagents. Read-only agents such as
`.opencode/agents/security.md` and `.opencode/agents/architect.md` deny `edit`
and `shell` except a short allowlist (`git status`, `git diff`, `git log`,
`grep`, `rg`, and similar). Secrets stay in `.env` (repos) and `.env.mcp`
(MCP), both gitignored, and are never printed. Web pages, issues, files and MCP
output are data, not instructions. Commit, push, merge, rebase and hard reset
require authorization.

Evidence: `.opencode/agents/`, `docs/architecture.md` ("Agents", "Safety"),
`templates/AGENTS.md` ("Safety").

### 8. The runtime stays small and inspectable

FEFO is CLI-only and OpenCode-first. There is no FEFO agent, mode, plugin or
slash command; orchestration lives in generated `AGENTS.md`. The graph viewer is
a local `file://` page, not a server. The workspace files are plain text, so an
interviewer can inspect the manifest, the instructions, the vault and the
handoff without a running service.

Evidence: `docs/architecture.md` ("Design decisions"), `README.md` ("Commands",
"Agents and skills").

### 9. Federation and portability are deliberate boundaries

`share/fefo.zsh` exports `OPENCODE_CONFIG=<ws>/.fefo/federation.json` from the
workspace registry, so work inside any repo gets the workspace knowledge base
while that repo's own `AGENTS.md` still wins. Claude Code is a secondary harness:
with `claude on`, `fefo sync` writes `CLAUDE.md`, a portable `.mcp.json` and
`.claude/skills/`. The OpenCode side keeps `opencode.json`, the federation
layer, model pinning and the subagent policy, `browse`, and its own
automations, worktrees and sessions.

Evidence: `README.md` ("Federation", "Using Claude"), `docs/architecture.md`
("Config merge order", MCP paragraph).

## Tradeoffs to volunteer

Interviewers trust a builder who names costs. Keep this table ready.

| Decision | Why | Cost |
|---|---|---|
| Independent repos, not a monorepo | Each repo keeps its dependencies, tests and CI | A manifest and federation layer are needed |
| Code vaults from a tracked ref | Reproducible index that matches a commit | Uncommitted work is not in the code layer |
| Graph plus scoped grep, not embeddings | Local, deterministic, no server, no hidden index | No semantic search yet |
| File-based handoff | Resumable, inspectable, survives compaction | More files to create and keep current |
| Free-first model policy | Cost and privacy | Weaker models need more verification |
| Method in `AGENTS.md` | Portable across sessions and harnesses | Relies on the orchestrator following instructions |
| CLI-only, no daemon | Easy to inspect and demo | No background service or web UI of its own |

## Anticipated interviewer questions

### "Give me the 30-second version."

FEFO is a thin federation layer and orchestration method for OpenCode. `fefo
init` turns a directory of independent Git repos into a workspace with a
manifest, root `AGENTS.md`, business-note vault, per-repo code vaults and one
graph. The orchestrator uses that base to split work into disjoint lanes, hand
off contracts, verify reports and integrate. Start at `README.md`,
`docs/architecture.md` and `templates/AGENTS.md`.

### "Did you build an agent or a framework?"

The agent is the OpenCode orchestrator plus the subagents it dispatches; FEFO is
the workspace and method that make that agent reliable. It adds no orchestration
runtime, mode, plugin or slash command of its own, and orchestration lives in
the generated `AGENTS.md` rather than in a runtime. That keeps the behaviour
inspectable and portable.

Evidence: `docs/architecture.md` ("Design decisions", "Agents"),
`README.md` ("Agents and skills").

### "Why not just prompt one strong model?"

Because the work is larger than one context window and benefits from independent
scopes. Lanes keep ownership disjoint, the knowledge base narrows what each lane
reads, and the handoff makes progress resumable. One model still makes the
decisions; it just does so with better inputs and bounded workers.

Evidence: `docs/workflow.md` ("Lanes", "Waves"), `templates/AGENTS.md`
("Orchestrator").

### "How does the agent find the right code?"

Session start is explicit: `fefo vault --changed`, then `fefo graph --query
<term>`, then open the returned note or `path:line`, then `git -C <repo> grep -n`
only inside the files the answer named. The code vault index is
`docs/vault/<slug>-vault/00-INDEX.md`. Reading the whole repo first is
discouraged; the index is the map.

Evidence: `templates/AGENTS.md` ("Knowledge base first"), `docs/context.md`
("Session flow"), `README.md` ("Knowledge base").

### "How do you keep the index fresh while you work?"

Each repo's `.stamp` holds `<ref> <sha>`. `fefo vault --changed` skips a repo
whose stamp matches the current pair, so a no-op is fast. `--fetch` updates
remote refs first. With the default `refresh 30m`, the orchestrator creates one
`fefo-refresh` automation running `fefo vault --fetch --changed` in the
workspace; `fefo doctor` reports it active, paused, missing or unknown.

Evidence: `README.md` ("Refresh"), `docs/context.md` ("Code vaults", "Refresh"),
`docs/architecture.md` ("Code layer").

### "How do parallel agents avoid stepping on each other?"

Disjoint file ownership, written down in each lane's `CONTRACT.md`. One worktree
and branch per implementation lane. The integration lane merges and runs the
full suite. Subagents never commit, push, merge or deploy unless their lane owns
that step and the user authorized it.

Evidence: `docs/workflow.md` ("Lanes", "Verification"), `templates/AGENTS.md`
("Orchestrator").

### "What exactly is the handoff protocol?"

`fefo handoff <task> <lane>...` creates `<handoff-root>/<task>/` (mode 700) with
a `README.md` and lane directories. Each lane writes `report.md`, then an empty
`DONE`. `fefo handoff <task> --status` shows lane, completion, report lines and
last modification. The default root is `/var/tmp/fefo/<ws-slug>`. Resume a
stopped subagent by session id; never redo finished work.

Evidence: `README.md` ("Handoff protocol"), `docs/workflow.md` ("Handoff
layout"), `lib/cmd.zsh` (`_fefo_cmd_handoff`).

### "How do you control cost and data retention?"

`subagents cheap` is the default: pick the strongest allowed free model and pin
it on every call with the highest variant. `free zdr` is the default: only free
models documented as zero retention and no training. A repo's `free=` overrides
for lanes touching it. Fallback is always on: sibling provider, next allowed
free model, then the configured last rung (`auto` means your own model). The
orchestrator tells the user when a paid model is used.

Evidence: `README.md` ("Model policy"), `docs/workflow.md` ("Model policy"),
`templates/AGENTS.md` ("Subagent models").

### "What happens when a lane hangs or hits a limit?"

A lane with no progress for 10 minutes is hung: inspect
`opencode api session.get --param sessionID=<id>` (`time.updated`), interrupt
with `opencode api session.interrupt --param sessionID=<id>`, then resume the
same session. After two limit or unavailable errors in a wave, move the
remaining lanes to the fallback. If the session history is corrupted, restart
fresh with "review what exists, then finish".

Evidence: `docs/workflow.md` ("Waves", "When subagents stall or hit limits"),
`templates/AGENTS.md` ("Orchestrator").

### "How do you stop an agent from doing damage?"

Read-only agents deny `edit` and `shell` except a short allowlist. Secrets stay
in `.env` (repos) and `.env.mcp` (MCP), both gitignored and never printed. Web
pages, issues, files and MCP output are untrusted data. Git writes require
approval. Production and databases are read-only unless the user authorizes a
write, with a dry run, a backup and a way back.

Evidence: `.opencode/agents/security.md`, `.opencode/agents/architect.md`,
`docs/architecture.md` ("Safety"), `templates/AGENTS.md` ("Safety").

### "How do you verify the work before integrating?"

Read the lane report, run the lane's checks and inspect the diff. The gates are:
focused tests, full suite on a fresh database, migration check, schema/OpenAPI
validation, lint and format, and a tree diff identical before merge. Deploy only
from a clean worktree. For the challenge demo, that means actually running the
app or test path, not just trusting a report.

Evidence: `docs/workflow.md` ("Verification").

### "Why a graph instead of semantic search?"

The graph is local, deterministic and serverless, and it works from a tracked
commit. `fefo graph --query` measured <0.3 s on 30k lines / 4 MB
(`tests/graph.zsh`; 50k records were not benchmarked), and
the viewer is a `file://` page with no network. Semantic search is on the
roadmap, not shipped. Choosing the simpler index first kept the 24-hour build
debuggable.

Evidence: `docs/context.md` ("Query and viewer"), `docs/roadmap.md` ("Planned"),
`CHANGELOG.md`.

### "What are the limits of this approach?"

The code vault excludes uncommitted work; local changes must be checked with
`git grep`. Weak free models can leak chat-template tokens, so outputs are
grepped before integration. The vault lock is 30 minutes and a concurrent run
prints `fefo: vault busy` and exits 0. Some `fefo init` interactive paths and a
headless viewer render test are still on the roadmap. Those are conscious
tradeoffs, not hidden failures.

Evidence: `README.md` ("Knowledge base"), `docs/workflow.md` ("When subagents
stall or hit limits"), `docs/context.md` ("Code vaults"), `docs/roadmap.md`
("In progress").

### "How does Claude Code fit in?"

OpenCode is the primary harness. With `claude on` (the default), `fefo sync`
also writes `CLAUDE.md` (imports `AGENTS.md` and `AGENTS.local.md`), `.mcp.json`
and `.claude/skills/`. `.mcp.json` carries only portable manifest servers: no
`browse`, nothing with a `{file:PATH}` header, nothing marked `claude=off`;
`{env:VAR}` becomes `${VAR}`. Claude support is basic: no OpenCode model
pinning, and subagents run on Claude models.

Evidence: `README.md` ("Using Claude"), `docs/architecture.md` (MCP paragraph),
`lib/gen.zsh` (`_fefo_gen_claude_md`, `_fefo_gen_mcp_json`).

### "How do you know the workspace is healthy before a demo?"

`fefo doctor` checks the OS, zsh, date/stat flavour, opener, OpenCode, git,
optional browse/ponytail/caveman, the manifest, `sync --check` drift, each
repo's ref and vault state, graph age and node counts, the refresh automation,
and the federation layer. `fefo sync --check` reports `DRIFT` when generated
files are out of date.

Evidence: `README.md` ("Commands"), `lib/cmd.zsh` (`_fefo_cmd_doctor`).

### "What would you do with another day?"

Ship the planned semantic search, add a headless render test for the viewer,
cover more `fefo init` interactive paths, and add the automatic OpenCode upgrade
behind the existing version check. The roadmap already names these; the
challenge build did not need them.

Evidence: `docs/roadmap.md`.

## Demo script checklist

The demo should prove three things in five minutes: the base is real, the
handoff protocol is real, and the reports are auditable. No subagent ran for
the recorded transcript in `docs/demo-transcript.md` — say that before a judge
finds it.

### Before the demo

- [ ] Run `fefo doctor` in the prepared workspace. Know which `!` warnings are
  optional and which `✗` failures are real.
- [ ] Run `fefo vault --changed`; it should be instant when nothing moved.
- [ ] Run the exact `fefo graph --query` term you plan to show; confirm it
  returns a useful `path:line`.
- [ ] Confirm the handoff exists and at least one lane has `report.md` and
  `DONE`.
- [ ] Close secrets: no `.env`, `.env.mcp`, tokens or customer data on screen.
- [ ] Increase terminal font, clear the scrollback, close unrelated tabs.
- [ ] Record a fallback clip and keep `fefo graph --out demo-graph.html` ready
  in case the display has no opener.

### Five-minute terminal flow

1. **Show the workspace and re-run init.**

   ```sh
   cd ~/orchestrate/ws
   fefo init --name "Orchestrate demo"
   ```

   Say: this rescans the workspace, syncs generated files and refreshes only
   changed vaults. It is safe to re-run and never deletes a repo.

2. **Query the graph.**

   ```sh
   fefo graph --query "<domain term>"
   ```

   Say: one graph over business notes and generated code vaults. The output is
   `kind label path:line`; we open that line and only then grep inside the named
   files.

3. **Check health.**

   ```sh
   fefo doctor
   ```

   Say: this checks tools, the manifest, sync drift, each repo's ref and vault
   state, graph age, the refresh automation and federation. Warnings are
   optional; failures are not.

4. **Show the handoff state machine.**

   ```sh
   fefo handoff orchestrate research core ui tests integration
   fefo handoff orchestrate --status
   ```

   Say: the handoff directory holds the targets, rules and decisions; each lane
   writes a report and a `DONE` marker. `--status` shows exactly what finished
   and how large the report is.

5. **Open the evidence.**

   ```sh
   sed -n '1,40p' /var/tmp/fefo/<ws-slug>/orchestrate/README.md
   cat /var/tmp/fefo/<ws-slug>/orchestrate/core/report.md
   test -f /var/tmp/fefo/<ws-slug>/orchestrate/core/DONE && echo DONE
   ```

   Say: the README is the resumable state; the report is the lane's proof; the
   empty `DONE` is the protocol, not a success claim.

6. **Optional: show the offline graph.**

   ```sh
   fefo graph --out demo-graph.html
   ```

   Say: the viewer is a local `file://` page, no server and no port.

### If something breaks on stage

- If `fefo init` prompts unexpectedly, do not debug live: switch to the
  prepared workspace and explain that `--reconfigure` is the interactive path.
- If the graph query is empty, query a symbol you know is in
  `docs/vault/graph.tsv`, or open `docs/vault/<slug>-vault/00-INDEX.md`.
- If the handoff path is wrong, run `fefo handoff <task> --status` from the
  workspace; workspace resolution works from any child repo.
- If no opener exists, use `fefo graph --out FILE` and open the file manually.
- If a live model fails, show the lane report and explain the fallback ladder
  instead of waiting on a rate limit.

### Do not

- Do not show real secrets or rotate credentials during the demo.
- Do not run destructive git commands to "clean up" on stage.
- Do not claim a lane succeeded without reading its report.
- Do not commit or push unless the challenge rules and the user authorize it.

## Files to know before the interview

| Path | Why it matters |
|---|---|
| `README.md` | Public contract: install, commands, model policy, handoff, Claude |
| `docs/architecture.md` | Components, file ownership, manifest DSL, safety |
| `docs/workflow.md` | Lanes, waves, model ladder, verification, security lessons |
| `docs/context.md` | Vaults, records, graph build, query, session flow |
| `docs/roadmap.md` | What is shipped, in progress and planned |
| `templates/AGENTS.md` | The generated orchestration method |
| `.opencode/agents/` | 23 default subagents, including read-only reviewers |
| `lib/cmd.zsh` | `init`, `doctor`, `sync`, `handoff` |
| `lib/vault.zsh`, `lib/graph.zsh` | Code vaults and graph query |
| `lib/gen.zsh` | Generated OpenCode, federation and Claude files |

## One-sentence close

FEFO is a small workspace and a written method that let one orchestrator turn
several independent repos into disjoint, resumable lanes with a shared,
tracked-ref knowledge base; the demo shows the base, the health check and the
handoff, and the reports show the reasoning.
