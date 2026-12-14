# OpenCode upgrade notes

## 2.5.x review (2026-12-14, 2.4.6 → 2.5.1)

Checked v2.5.0 + v2.5.1: no `serve`/session-format break, no MCP tool rename, no
subagent/automation/model-variant change, no config schema change. Relevant:

- **Code Mode `search` matches non-ASCII terms** (2.5.0): Portuguese `graph_query` terms match better.
- **Remote MCP pooling** (2.5.0): only for remote servers; `fefo`/`browse`/`railway` are local stdio.
- **Stricter `plugin.use`** source matching (2.5.0): no `plugin.use` in this workspace.
- **Blob-hash migration retry** (2.5.1): safer on the 451 MB `opencode.db`.
- **`ui://` MCP App resources** leave the model resource list (2.5.1): token win.

`opencode models` on 2.4.6 lists base ids only (no `#variant`): keep the variant ladder
best-effort and prefer `model` in agent frontmatter (issue #51071).

Pin policy: production runs the image pin in `ephemeral-opencode/opencode/Dockerfile`
(`@opencode/cli@2.5.1`, `@opencode/browse@0.3.1`). `opencode upgrade` inside the container is
ephemeral and fails the redeploy gates — update = new pin + `scripts/deploy/redeploy-opencode.sh`.
Afterwards update the hardcoded `current` versions of the `update-check-daily` automation, or it
reports the same update forever.
