# Claude compatibility test (FEFO)

Date: 2026-12-05 (local run)
Scope: empirical check of the `claude on` portability path, using a throwaway workspace. No core logic changes; no commits.

## How Claude generation works (read)

- `lib/gen.zsh`
  - `_fefo_gen_claude_md()` emits `CLAUDE.md` as `@AGENTS.md` (or `@.fefo/AGENTS.md` for template checkout) + `@AGENTS.local.md` + the note: "OpenCode is the primary harness; the subagent model policy applies only inside OpenCode."
  - `_fefo_gen_mcp_json()` emits `.mcp.json` (`mcpServers`) with only portable MCPs: skips `claude=off` servers; skips any server whose headers contain `{file:...}` (Claude Code cannot expand it) and warns outside `--check`; rewrites `{env:VAR}` to `${VAR}` for Claude. `browse` is not special-cased for Claude (it is only emitted by the OpenCode generator as a local MCP command), so it appears in Claude `.mcp.json` only if present as a manifest MCP entry and portable — in this default case there was no manifest MCP entry to emit.
  - `_fefo_link_claude_skill()` creates `.claude/skills/<name>` as a relative symlink to `../../.agents/skills/<name>` (falls back to copy if symlink fails).
  - `_fefo_gen_all()` runs Claude generation only when `FEFO_CLAUDE` is on: writes `CLAUDE.md`, `.mcp.json`, then links Claude skills.
- `lib/cmd.zsh` (`_fefo_init_ask`): prompts "Claude basic files on? y/n" (default from `FEFO_CLAUDE`, default 1). `--yes` keeps defaults.
- `lib/manifest.zsh`: manifest DSL `claude on|off` (default on), persisted by `fefo sync`/manifest save.
- `templates/`: no `templates/claude/` directory; Claude output is generated inline by `lib/gen.zsh`. Skills come from `.agents/skills/`.
- `README.md` ("Using Claude" / "Workspace files"): documents `claude on` (default) writing `CLAUDE.md` (imports `AGENTS.md` and `AGENTS.local.md`), `.mcp.json`, `.claude/skills/`; states Claude is secondary harness, `.mcp.json` carries only portable manifest servers (no `browse`, no `{file:PATH}` header, nothing `claude=off`), and no OpenCode model pinning.

## Throwaway workspace

Location: `/tmp/fefo-claude-test` (deleted/recreated for the test).

### Exact commands

```sh
set -euo pipefail
TMP=/tmp/fefo-claude-test
rm -rf "$TMP"
mkdir -p "$TMP/repos/api" "$TMP/repos/web" "$TMP/ws"

cd "$TMP/repos/api"
git init -q
git config user.email test@test.com
git config user.name Test
cat > package.json <<'JSON'
{"name":"api","scripts":{"test":"echo test","lint":"echo lint"}}
JSON
mkdir -p src
cat > src/index.js <<'JS'
export function hello() { return 'hi'; }
JS
git add -A && git commit -qm init

cd "$TMP/repos/web"
git init -q
git config user.email test@test.com
git config user.name Test
cat > pyproject.toml <<'TOML'
[project]
name="web"
TOML
mkdir -p app
cat > app/main.py <<'PY'
def main():
    return 'ok'
PY
git add -A && git commit -qm init

cd "$TMP/ws"
# claude is on by default; --yes accepts defaults (no interactive toggle needed)
/home/fefo/fefo/campanafernando/FEFO/bin/fefo init --yes --name claude-test \
  --repo "$TMP/repos/api" --repo "$TMP/repos/web"
```

### Observed init output (relevant)

```
fefo: git init (OpenCode reads project config only inside a Git repository)
fefo: added api (service/generic)
fefo: added web (service/generic)
wrote opencode.json
wrote AGENTS.md
wrote AGENTS.local.md
wrote .fefo/federation.json
wrote .fefo/FEDERATION.md
wrote docs/vault/00-INDEX.md
wrote docs/vault/federation.md
wrote docs/vault/repos/api.md
wrote docs/vault/repos/web.md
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
fefo: graph: 14 nodes, 17 edges, 0 unresolved about
fefo: claude-test ready at /tmp/fefo-claude-test/ws
```

Exit: success (no missing zsh/git; `fefo` ran from the repo under test). No `claude` or `opencode` binary required for generation.

## Generated files inspected

Workspace tree (excluding `.git` internals):

```
.agents/skills/vault-search/SKILL.md
.claude/skills/vault-search -> ../../.agents/skills/vault-search   (symlink)
.opencode/agents/*.md (23 files) + .opencode/bin/{mcp,browse-mcp}
.fefo/workspace.zsh  .fefo/federation.json  .fefo/FEDERATION.md
AGENTS.md  AGENTS.local.md  CLAUDE.md  .mcp.json  opencode.json
.env.example  .env.mcp.example  .gitignore
docs/vault/{00-INDEX.md,federation.md,decisions.md,graph.json,graph.tsv}
docs/vault/repos/{api.md,web.md}
docs/vault/{api,web}-vault/{00-INDEX.md,graph.tsv,recent.md,.stamp,modules/}
```

Key contents (actual):

- `CLAUDE.md`:
  ```
  @AGENTS.md
  @AGENTS.local.md
  OpenCode is the primary harness; the subagent model policy applies only inside OpenCode.
  ```
- `.mcp.json`: `{"mcpServers": {}}` (empty — no portable manifest MCP servers configured; browse is not exported to Claude).
- `.claude/skills/vault-search` is a symlink to `../../.agents/skills/vault-search` (resolved target exists).
- `.fefo/workspace.zsh` contains `claude on`, `browse on`, `subagents cheap`, `refresh 30m`, two repos.
- `opencode.json` includes OpenCode-only blocks: `permissions`, `watcher`, `experimental`, `references`, `mcp.servers.browse` (`["zsh", ".opencode/bin/browse-mcp"]`).
- `.fefo/federation.json` points `instructions` at an absolute workspace path and carries permissions (OpenCode federation config).

## Comparison / findings

| Area | OpenCode equivalent | Claude artifact | Verdict | Notes |
|---|---|---|---|---|
| Root instructions | `AGENTS.md` (+ `AGENTS.local.md`) loaded via `opencode.json instructions` | `CLAUDE.md` imports `@AGENTS.md` + `@AGENTS.local.md` | Works | Import wiring is correct and minimal. `CLAUDE.md` is a thin shim, not a divergent copy. |
| Claude-only disclaimer | n/a | "OpenCode is the primary harness..." line | Partial | Correctly warns about model policy, but does not mention other OpenCode-only instructions in AGENTS (see below). |
| MCP config | `opencode.json` `mcp.servers` (includes `browse` local stdio via zsh) | `.mcp.json` `mcpServers` | Partial (by design) | Empty here because only `browse` existed and browse is intentionally not exported to Claude; portable manifest MCPs would be exported. Correct per README/code, but a Claude user gets no FEFO-provided MCP. |
| Skills | `.agents/skills/vault-search/SKILL.md` copied | `.claude/skills/vault-search` symlink to `../../.agents/skills/vault-search` | Works | Symlink valid; target exists; avoids drift. |
| Agents | `.opencode/agents/*.md` (23, `mode: subagent`, no model pin) | none generated | Partial (expected) | OpenCode-specific agent packaging; Claude has no equivalent generated. Not broken, but OpenCode-only capability. |
| Permissions / safety | `opencode.json` + `federation.json` permission rules | none in Claude files | Partial | Safety rules are still stated in AGENTS.md text (usable by Claude), but enforceable permission config is OpenCode-only. |
| Federation pointer | `.fefo/federation.json` + `.fefo/FEDERATION.md` (absolute path) | none | OpenCode-only | Harmless extra files; Claude won't consume them. `.fefo/FEDERATION.md` content itself is readable/true. |
| Knowledge base / vault / graph | same files | same files | Works | `fefo vault`/`fefo graph` are CLI (zsh) outputs; generated artifacts are harness-agnostic. |
| AGENTS body (shared) | used by OpenCode | imported by Claude | Partial | AGENTS contains OpenCode-specific operational instructions: "create it with the automation tool..." / "Manage it in OpenCode Desktop → Automations", `opencode api session.get|interrupt`, `opencode models`, "resume by its sessionID" phrasing tied to OpenCode tooling. Core workflow (vault/graph/grep/ponytail/safety) is portable. |
| Browse | `.opencode/bin/browse-mcp` + opencode MCP entry | not in `.mcp.json` | OpenCode-only (expected) | Matches README. No broken Claude reference; just unavailable. |
| `fefo` CLI dependency | used by workflows | same | Works with caveat | Commands are shell/zsh; work in Claude if `fefo` is installed/on PATH. AGENTS refresh example already falls back to `command -v fefo` path. |

## Broken references / portability issues

1. **No hard-broken file references in Claude artifacts.** `CLAUDE.md` imports resolve (`AGENTS.md`, `AGENTS.local.md` exist). `.claude/skills/vault-search` symlink resolves. `.mcp.json` is valid JSON.
2. **OpenCode-specific instructions leak into shared AGENTS (soft break for Claude):** AGENTS tells the agent to use "the automation tool" and "OpenCode Desktop → Automations", and gives `opencode api session.*` / `opencode models` commands. Claude cannot follow those literally. Impact: confusing/partially inapplicable guidance; not a file/path break.
3. **`.mcp.json` empty in default setup:** not a bug (no portable MCPs configured), but means Claude gets zero MCP servers from FEFO while OpenCode gets `browse`. This is a capability gap, documented.
4. **No Claude agent/command equivalents:** `.opencode/agents/*` are not mirrored for Claude (expected; README states basic support).
5. **No zsh-in-Claude blocker observed:** generated Claude files themselves contain no zsh-only syntax; the zsh dependency is in `fefo`/scripts, which is an environment requirement, not a Claude-file defect.

## Verdict

`claude on` portability path **works for basic file generation**: `fefo init --yes` (defaults, which include `claude on`) generated valid `CLAUDE.md`, valid `.mcp.json`, and a working `.claude/skills/vault-search` symlink alongside the normal OpenCode/vault outputs. No generation errors.

Portability is **partial (by design, with minor doc/wording gaps)**: Claude receives the shared knowledge-base workflow via AGENTS import, but OpenCode-only operational features (model pinning/ladders, automations/Desktop, `opencode api/models` commands, browse MCP, agent pack, enforceable permissions) are either absent or only described in OpenCode terms inside shared AGENTS. The only explicit Claude-side caveat currently mentions model policy, not the other OpenCode-specific instructions.

## Recommendations (minimal)

1. **Docs-only (recommended):** In README "Using Claude" (or a short note in generated/templated guidance), explicitly list the OpenCode-only bits that remain in shared AGENTS: Automations/Desktop, `opencode api`/`opencode models` commands, browse MCP, and agent pack; keep "basic support" expectation crisp.
2. **Docs-only (optional):** In `CLAUDE.md` generation line, consider widening the caveat from "subagent model policy applies only inside OpenCode" to "subagent model policy and OpenCode automations/API/model commands apply only inside OpenCode" — but this is a template-string change (one line in `lib/gen.zsh`) so only do with explicit approval; not applied.
3. **No code change made.** No template/core edits; no commits. The observed behavior matches current README and code.

## Files touched in FEFO repo

- Created: `docs/claude-compat-test.md` (this report). No other repo files changed.
