# OpenCode upgrade notes for FEFO

Verified on 2026-12-06 against the official changelog, the release/update endpoints, the V2 docs, and a local `opencode v2.4.5` binary. “Unverified” marks something not proven on this machine. No upgrade was run. This document is the only file added by this review.

Sources:

- <https://opencode.ai/changelog>
- <https://opencode.ai/changelog/v2.4.5>
- <https://github.com/anomalyco/opencode/releases/tag/v2.4.5>
- <https://opencode.ai/update/api/latest/cli/npm>
- <https://opencode.ai/docs/config>
- <https://opencode.ai/docs/mcp-servers>
- <https://opencode.ai/docs/tools>
- <https://opencode.ai/docs/agents>
- <https://opencode.ai/docs/skills>
- <https://opencode.ai/docs/cli/commands>

## Latest stable and Linux update command

**Latest stable: OpenCode v2.4.5, released 2026-12-04.**

Evidence:

- The changelog entry for v2.4.5 is dated 2026-12-04: <https://opencode.ai/changelog/v2.4.5>.
- The release API returns `tag_name: v2.4.5` with `published_at: 2026-12-04T23:55:08Z`: <https://github.com/anomalyco/opencode/releases/tag/v2.4.5>.
- The update endpoint returns `{"name":"cli","version":"2.4.5"}`: <https://opencode.ai/update/api/latest/cli/npm>.
- The local binary reports `opencode v2.4.5`.

Some GitHub release-page labels can lag behind the update endpoint. FEFO already uses the update endpoint in `_fefo_check_opencode_version` (`lib/cmd.zsh`), which is the right source for automation.

Linux install (official curl installer):

```sh
curl -fsSL https://opencode.ai/v2/install | bash
```

Upgrade:

```sh
opencode upgrade
```

`update` is an alias. A specific version and installation method are also supported:

```sh
opencode upgrade 2.4.5 --method curl
opencode --version
```

`opencode upgrade --help` on 2.4.5 lists `--method` choices `curl`, `npm`, `pnpm`, `bun`, `yarn`, `vp`, `brew`, and `winget`. FEFO currently documents a minimum of 2.4.3 (`README.md`). Raise the tested minimum to 2.4.5 so every workspace gets the MCP resilience and config fixes in 2.4.4–2.4.5.

## Changelog highlights

FEFO already requires 2.4.3, so the direct delta is **2.4.4 (2026-12-03)** and **2.4.5 (2026-12-04)**. Entries from 2.4.0–2.4.3 are included only where they explain the baseline FEFO already relies on.

### Automations and sessions API

- **2.4.5:** Desktop timer automations get **Run now**, which counts as a normal run and does not move the schedule. The SDK gets `client.experimental.automation.run`; the scheduler survives storage failures. Server plugins can list, create, read, answer, and cancel session forms through `session.form`. Queued prompts survive a restart that resumes a turn; moving an idle session no longer wakes it; deleting or moving a session cancels its pending forms and permission requests.
- **2.4.4:** Desktop can jump to a session by pasted ID, and sessions get `opencode://session/<id>` deep links. The `session.http.request` plugin hook can set `event.response` to answer model HTTP requests directly.
- **2.4.3:** Desktop ships the **Automations** view (sidebar, titlebar, Home) with schedule/event details and pause/resume/delete. Agent Markdown files get an optional `name` frontmatter field. Claude Agent subagent processes stop when the subagent goes idle.
- **2.4.2:** A failed automation run keeps its schedule. Sending to an archived session unarchives it.
- **2.4.0:** Automations are introduced: prompts, Code Mode scripts, or fixed shell commands on a one-off, interval, cron, or MCP event trigger. A shell action asks for approval once at creation. `"automations": false` disables them.

FEFO impact: `_fefo_doctor_automation` still uses `opencode api experimental.automation.list`; no signature change is documented in 2.4.4–2.4.5. The `session.get` and `session.interrupt` routes used by the handoff instructions still exist on 2.4.5 (a fake ID returns the normal `SessionNotFoundError` 404), so the documented recovery flow is intact.

### Subagent model pinning and fallback

- There is **no 2.4.4 or 2.4.5 changelog entry** that changes subagent model selection. 2.4.3 changed Claude Agent idle-process cleanup; 2.4.4 fixed parent wakes after subagent reports; 2.4.5 makes no-default-model runs reuse the most recent session model.
- Official V2 docs for the `subagent` tool document only the agent ID, `description`, and `prompt`: <https://opencode.ai/docs/tools#subagent>. They do **not** document a per-call `model` parameter.
- Agent frontmatter does document `model` (including variants such as `provider/model#high`): <https://opencode.ai/docs/agents>.
- GitHub issue #51071 (opened 2026-09-24, still open on 2026-12-06) states that V2’s `subagent` tool exposes an optional `model` argument, with precedence `override ?? agent.model ?? parent.model`, and that the model is not part of the subagent permission check: <https://github.com/anomalyco/opencode/issues/51071>.

FEFO impact: `templates/AGENTS.md` instructs the orchestrator to pass `model` on every subagent call and to use a fallback ladder. That behavior is real in current V2 builds but is **undocumented and advisory**, not a stable contract. It is not an evidenced outage on 2.4.5, but it is a compatibility caveat. The documented alternative is to pin `model` in each agent’s frontmatter.

### Plugins, skills, and MCP

- **2.4.5:** MCP servers survive dropped connections. Tools stay listed, the next call reconnects, failed first starts retry, and new sessions start from saved tool lists instead of waiting for slow servers. A server that is truly gone (missing command, or a URL answering 404/410) is dropped. The `mcp_resilience` flag was removed. Code Mode’s catalog now lists namespaces and pinned tools and uses `search` for the rest. The SDK’s experimental `push.relays` option and `OPENCODE_EXPERIMENTAL_PUSH_RELAYS` were removed.
- **2.4.4:** Versioned MCP skills run without asking by default; attached MCP clients are included in MCP instructions. `opencode machine update` was added for remote worker updates. MCP skill per-version approval prompts arrived in 2.4.3.
- **2.4.0:** MCP servers are probed on the newest protocol first, then fall back to the legacy handshake; set `protocol: "legacy"` for a server that misbehaves. The image tool rename (`experimental_image_generate` → `generate_image`) also landed here. Plugins that follow `@latest`, a version range, a Git branch, or a Git `semver:` range now auto-update on startup and every 24 hours; bare names and exact revisions stay pinned. Plugin loading became asynchronous again.

FEFO impact: the `.agents/skills` location used by FEFO is explicitly supported as a project compatibility source in V2: <https://opencode.ai/docs/skills#discovery>. FEFO installs ponytail with a bare package name (`opencode plugin add @dietrichgebert/ponytail`), so 2.4.0’s automatic update does not apply; `opencode plugin check` / `opencode plugin update` still do.

### Config

- **2.4.5:** Added `compatibility.requireSignature` for Anthropic-compatible endpoints that stream thinking without a signature (GLM, DeepSeek, others). A `.opencode` folder inside the global config directory (`~/.config/opencode/.opencode`) now loads.
- **2.4.4:** Each model’s recommended API from `models.dev` is enabled by default; the `recommended_api` flag was removed. The shell result field `outputPath` was renamed `fullOutputPath`.
- **2.4.2:** “Always allow” for a web fetch now allows that site only, not every URL. Existing saved approvals are unchanged.
- **2.4.1:** Config-only providers show their models.

FEFO impact: the generated `opencode.json` is already native V2: `permissions`, `plugins`, `mcp.servers`, `references`, `experimental.subagent_depth`, `experimental.todo`, `watcher.ignore`, and `instructions` are all valid. FEFO does not reference `recommended_api`, `outputPath`, or `mcp_resilience`; a repository-wide grep found no matches. One config mismatch remains: per-server MCP `timeout` is written as a number, while V2 documents an object. See the risks section.

### Permissions

- **2.4.4:** Added the managed policy actions `experimental.tool.auto` and `experimental.permission.save`, plus required prompts for unparseable shell commands when shell deny policies are active.
- **2.4.5:** Declining a permission ends the turn cleanly; a failed tool call stops its parallel siblings; interrupted or broken provider streams no longer leave steps open.
- **2.4.2:** Web fetch “Always allow” is site-only, as above.
- **V2 baseline (not a 2.4.x change):** V1 `permission`/`bash`/`task` names are translated, but FEFO already uses V2 `permissions`/`shell`/`subagent`.

FEFO impact: the generated permission array uses V2 actions (`shell`) and ask/deny rules; no FEFO change is required for 2.4.4–2.4.5. The 2.4.4 policy actions are optional and would only matter if FEFO starts shipping managed policy.

### Providers and models

- **2.4.5:** With no default model configured, `opencode run` without `-m`, ACP, and API clients that do not name a model use the model of the most recent session; a session keeps the model it last ran on. Anthropic-compatible endpoints keep unsigned thinking across turns, retry once without it if rejected, and can be forced with `compatibility.requireSignature`.
- **2.4.4:** Recommended APIs from `models.dev` are on by default. OpenRouter models are filtered by account preferences; ChatGPT model and speed lists come from the account. Default header timeouts for Gemini and DeepSeek models increased to 10 minutes. GitLab, xAI, and DigitalOcean sign-out revokes OAuth tokens.
- **2.4.1:** Config-only providers show their models.
- **2.4.0:** GitHub Copilot no longer reads `GITHUB_TOKEN`; use `COPILOT_GITHUB_TOKEN` or OAuth. OpenCode Go connects through the OpenCode account. Claude Agent gets `configDir` and multi-account failover.

FEFO impact: `opencode models` and `-m/--model` remain the model-selection interface. The no-default-model change in 2.4.5 can affect fallback behavior when FEFO’s `fallback auto` is used: “omit `model`” now means “reuse the most recent session model”, not necessarily the parent model. Test this with a fresh workspace before relying on it.

### CLI

- **2.4.5:** `opencode` and `opencode mini` accept `-p` as a short form of `--prompt`. `opencode api` streams responses and stops cleanly when piped to `head`. `@file#7` attaches only line 7; use `@file#7-` for line 7 to end of file. `opencode serve --port` rejects out-of-range ports with a clear error.
- **2.4.4:** Added `opencode machine update`; TUI textarea keybindings reload live on config change.
- **2.4.0:** Code Mode session tool paths moved from `tools.opencode.session_rename` / `session_move` to `tools.opencode.session.rename` / `.move`. Direct tool names and permission actions are unchanged. Plugins can auto-update as described above.

FEFO impact: `share/fefo.zsh` uses `opencode run -m … --archived --title … --file …`; all of those flags still exist on 2.4.5 (verified with `opencode run --help`). FEFO does not use `-p`, Code Mode session tool paths, or the removed push-relay option. `--standalone` still exists and is relevant to the federation risk below.

## Prioritized minimal FEFO increments

| # | Priority | Increment | Effort | Files | Risk |
| --- | --- | --- | --- | --- | --- |
| 1 | P0 | Make workspace federation load reliably under the V2 shared server, or fail loudly | M | `lib/cmd.zsh`, `share/fefo.zsh`, `share/fefo.sh`, `lib/gen.zsh`, `README.md`, `docs/architecture.md`, `docs/vault/decisions.md` | Medium: `--standalone` changes service behavior; a single shared service cannot hold a different `OPENCODE_CONFIG` per workspace |
| 2 | P0 | Normalize MCP timeout shape and decide the browse protocol explicitly | S | `lib/gen.zsh`, `docs/architecture.md` | Medium: wrong timeout mapping can cause premature MCP failures; forcing `legacy` can hide a server that supports the new revision |
| 3 | P1 | Align subagent model policy with the documented surface | S | `templates/AGENTS.md`, `lib/gen.zsh`, `lib/cmd.zsh`, `README.md` | Medium: per-call `model` is undocumented; moving to frontmatter pinning changes FEFO’s cheap-model dispatch |
| 4 | P1 | Add a 2.4.5 minimum + config/plugin health checks | S | `lib/cmd.zsh`, `README.md` | Low: doctor gets slower if it runs `plugin check` on every invocation; cache or gate it |
| 5 | P2 | Adopt the 2.4.5 automation/session ergonomics without changing FEFO’s model | S | `lib/cmd.zsh`, `README.md`, `docs/architecture.md` | Low: “Run now” and `machine update` are additive; keep existing automation list/status behavior as fallback |

### 1. Make federation loading observable and reliable (P0, M)

FEFO exports `OPENCODE_CONFIG=<ws>/.fefo/federation.json` from `share/fefo.zsh` and `share/fefo.sh`. On 2.4.5 that file is honored by a standalone process but not by the already-running shared background server; see the risk section. A minimal, non-invasive increment is:

1. In `_fefo_cmd_doctor`, run `opencode debug config` (or `opencode --standalone debug config`) in a workspace repo and assert that the federation instruction is present. Print a clear failure instead of reporting a healthy workspace.
2. Use `--standalone` for FEFO’s own one-shot `opencode run` calls (`cmg`, `bng`, `doit`) when `OPENCODE_CONFIG` is set. A per-workspace env value cannot be represented by one global `opencode service set env` entry, so the shared service is the wrong transport for this design.
3. Document the interactive case in `README.md` and `docs/architecture.md`: if a session must see the federation layer on 2.4.5, start it with `opencode --standalone`, or accept a service-level value that is fixed for the whole user account.
4. Optionally add the absolute `${FEFO_WS}/.fefo/FEDERATION.md` path to the generated workspace-root `opencode.json` `instructions` array. This is safe because `/opencode.json` is gitignored, and it covers child repos because OpenCode also loads ancestor configs. It does **not** cover sibling repos (`repo api ../api`), so it is a complement, not a replacement for the env path.

Do not silently drop `OPENCODE_CONFIG`: it still works with `--standalone`, and removing it would break V1-compatible setups.

### 2. Normalize MCP timeout shape and protocol (P0, S)

`lib/gen.zsh` writes a numeric per-server `timeout` at lines 107 and 131. V2 documents an object:

```jsonc
"timeout": {
  "startup": 45000,
  "catalog": 30000,
  "execution": 600000
}
```

Keep the manifest’s `timeout=<ms>` syntax, but emit a V2 object. The minimal mapping is `{"startup": <ms>}` if the value is a startup budget; if callers intend execution time, add explicit `timeout.startup=`, `timeout.catalog=`, and `timeout.execution=` parsing instead of guessing. Verify with `opencode mcp list` and one real tool call.

For the custom browse wrapper (`templates/browse-mcp` → `.opencode/bin/browse-mcp`), do not set `protocol: "legacy"` blindly. Test it first. If the wrapper ignores the `server/discover` probe, 2.4.0+ adds a startup delay and then falls back; setting `legacy` is the documented fix for that case. If it supports 2026-07-28, leave `auto`.

### 3. Align subagent model policy with the documented surface (P1, S)

FEFO’s `templates/AGENTS.md` currently says “Pass `model` on every subagent call” and defines the fallback ladder. That is the most capable behavior on 2.4.5, but the per-call `model` is not in the official `subagent` tool reference and issue #51071 shows it is not permission-checked.

Minimal change:

- Keep the per-call dispatch for cheap mode only if the team accepts the undocumented contract.
- When `subagents default <model>` is configured, prefer pinning that model in the generated agent frontmatter, which is documented.
- Add a short note in `README.md` and the generated `AGENTS.md` that the fallback ladder depends on an undocumented optional argument, and that `agent.model` is the stable fallback.
- Add a smoke check in `doctor` or a test: launch one subagent with an explicit model, then one without, and verify the expected session model. Do not add a runtime permission claim that V2 does not enforce.

### 4. Add a 2.4.5 minimum and health checks (P1, S)

- Change the README requirement from 2.4.3 to 2.4.5.
- In `_fefo_cmd_doctor`, fail or warn when `opencode --version` is below 2.4.5; keep `_fefo_check_opencode_version` for the “behind latest” hint.
- Add `opencode debug config` as a config sanity check and `opencode plugin check` as an opt-in or cached check. The latter is useful because FEFO’s ponytail plugin is a bare name and will not auto-update.
- Do not add a hard dependency on `opencode api config.get`; it is an API operation, not a stable user-facing contract.

### 5. Adopt automation/session ergonomics (P2, S)

- Add `fefo refresh --now` (not implemented — or a doctor hint) that runs the `fefo-refresh` automation on demand. Desktop exposes **Run now** in 2.4.5 and the SDK adds `client.experimental.automation.run`; confirm the equivalent `opencode api` operation ID against the running server before wiring it, because that CLI spelling was not verified here.
- Mention `opencode machine update` in the remote-worker/automation docs; it is additive and does not change local workflows.
- Use 2.4.4+ session deep links (`opencode://session/<id>`) in handoff/status output where a clickable link is useful.
- Keep `experimental.automation.list` as the status source; no breaking change is documented.

## Breakage risks (evidenced)

### 1. `OPENCODE_CONFIG` is not reliable under the default shared server — high

FEFO’s federation layer depends on `OPENCODE_CONFIG`:

- `share/fefo.zsh` exports it (lines 38–52).
- `share/fefo.sh` exports it (lines 37–57).
- `lib/gen.zsh` generates `.fefo/federation.json` as the “OPENCODE_CONFIG layer”.
- `docs/architecture.md` and `docs/vault/decisions.md` document the merge order and the choice.

Evidence that this is at risk on V2:

- The V2 config docs list global, project, system, and managed locations; `OPENCODE_CONFIG` is not among them: <https://opencode.ai/docs/config>. The V1 “custom path” documentation did describe it: <https://opencode.ai/v1/docs/config#custom-path>.
- GitHub issue #48853, “v2 regression: OPENCODE_CONFIG environment variable is ignored”, was filed against v2.0.3 and closed on 2026-09-13: <https://github.com/anomalyco/opencode/issues/48853>.
- Pull request #48858, which restores the V1 resolution, was closed unmerged on 2026-10-13: <https://github.com/anomalyco/opencode/pull/48858>.
- Local 2.4.5 test on 2026-12-06 with a config file outside the project tree:

  ```sh
  OPENCODE_CONFIG=/tmp/oc-fed-test/fed.json opencode --standalone debug config
  # FED.md present

  OPENCODE_CONFIG=/tmp/oc-fed-test/fed.json opencode debug config
  # FED.md absent
  ```

  The second command used the already-running shared background service. This is consistent with the issue: the env var is read by a process that starts with it, not by an existing service.

Consequence: a session can load the repo’s `AGENTS.md` while silently missing `.fefo/FEDERATION.md`. The federation safety rules (secrets, production read-only, no unauthorized commit/push) and workspace knowledge-base instructions may be absent. FEFO’s doctor currently does not detect this. This is the top upgrade risk.

Mitigation: increment 1 above. The practical choices are `--standalone` for FEFO-launched one-shots and interactive sessions that need federation, or a service-level env value that is fixed for the whole account. Do not assume the shared service will pick up a per-workspace export.

### 2. Per-server MCP `timeout` is a numeric value, not the documented object — medium

FEFO writes `"timeout": <milliseconds>` at `lib/gen.zsh:107` and `lib/gen.zsh:131`. V2 docs specify an object with `startup`, `catalog`, and `execution` keys: <https://opencode.ai/docs/mcp-servers#timeouts>.

Local 2.4.5 probe: `opencode debug config` accepted a numeric per-server timeout and normalized it to `{"startup":30000}` in the effective config. That suggests a compatibility shim rather than an immediate hard failure, but the semantic is still wrong for long tool calls: a manifest value intended as a general timeout may only affect startup, while `execution` remains at its 12-hour default. This is an evidenced schema mismatch; a full outage was not reproduced. Test a real slow server before declaring it benign.

### 3. Custom browse MCP may pay the new-protocol probe — medium, unverified for this server

2.4.0 changed MCP to probe the 2026-07-28 revision first and fall back to the classic handshake; the upgrade note recommends `protocol: "legacy"` for a server that misbehaves: <https://opencode.ai/changelog/v2.4.0>. V2 docs repeat that an older local server can add a short-lived extra process and wait up to the startup timeout when it ignores unknown requests: <https://opencode.ai/docs/mcp-servers#protocol-version>.

FEFO’s browse server is a local zsh wrapper that execs `browse mcp` (`templates/browse-mcp`). It does not set `protocol`. No failure was observed in this review, so this is a watch item, not a confirmed break. Test `browse` connect time and a real browser tool call on 2.4.5; only set `legacy` if the probe causes a delay or failure.

### 4. Removed fields and flags that FEFO does not use — no impact

These were checked because they are upgrade-note items, but FEFO has no references:

- `mcp_resilience` — removed in 2.4.5. No FEFO reference.
- `recommended_api` — removed in 2.4.4. No FEFO reference.
- Shell result `outputPath` → `fullOutputPath` — 2.4.4. No FEFO reference.
- Code Mode `tools.opencode.session_rename` / `session_move` → `tools.opencode.session.rename` / `.move` — 2.4.0. FEFO does not use those Code Mode paths.
- `experimental.push.relays` and `OPENCODE_EXPERIMENTAL_PUSH_RELAYS` — removed in 2.4.5. No FEFO reference.
- `experimental_image_generate` → `generate_image` — 2.4.0. FEFO does not use image generation.

## Compatibility caveats (not confirmed breakage)

- **Per-call subagent `model`:** documented only by issue #51071, not by the official `subagent` tool reference. FEFO’s fallback ladder is therefore a best-effort contract. Keep the fallback, but prefer agent frontmatter for stable pinning.
- **No-default-model behavior:** on 2.4.5, `opencode run` without `-m`, ACP, and API clients that do not name a model reuse the most recent session model. FEFO’s one-shot helpers always pass `-m`, so they are unaffected. The subagent `fallback auto` path is separate and still relies on the undocumented omit-`model` behavior; do not read the 2.4.5 change as proof that omitting `model` on a subagent call uses “your own model”.
- **`compatibility.requireSignature`:** new in 2.4.5 and relevant only to Anthropic-compatible providers. FEFO does not set it; default behavior is retry-once-without-signature. This is safe to leave unset unless a specific provider requires strict signatures.
- **MCP skill approvals:** 2.4.4 lets versioned MCP skills run without asking by default. FEFO’s project-local `.agents/skills/vault-search` is unaffected; this matters only if FEFO starts consuming MCP-hosted skills.

## Verification checklist for the upgrade

1. `opencode --version` reports `v2.4.5` or newer; `opencode upgrade --help` still lists the expected methods.
2. In a workspace repo, `opencode --standalone debug config` includes the federation instruction; the default shared-server path is checked separately and reported honestly.
3. `opencode mcp list` shows browse and every manifest server; one real tool call per server succeeds.
4. A subagent launched with an explicit model and one without both report the expected session model; the fallback ladder still works on a simulated usage-limit error.
5. `opencode plugin check` reports the ponytail plugin state; no automatic update is expected for a bare name.
6. `fefo doctor` reports the `fefo-refresh` automation, and `Run now` / `experimental.automation.run` works without moving the schedule.
7. The shell-result field rename and Code Mode path changes are absent from FEFO logs and scripts.
