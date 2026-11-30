# Release notes

## Unreleased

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
  `OPENCODE_CONFIG=<ws>/.fefo/federation.json` from the workspace pointer;
  `.fefo/FEDERATION.md` carries the workspace knowledge base, the repo's own
  `AGENTS.md` wins.
- Installer: one-liner tarball install keeps `~/.config/fefo`; `--update`
  swaps `FEFO_HOME` in place; no model or agent setup prompts; components
  browse, ponytail, caveman stay opt-in.
- Portability: `install.sh` installs zsh through the distro package manager when it is missing (apt, dnf,
  yum, pacman, zypper, apk, brew), or prints the exact command with `--no-deps`; a non-zsh login shell
  gets a `~/.profile` block sourcing the POSIX `share/fefo.sh`; `fefo doctor` reports OS (Darwin/Linux/WSL),
  zsh version, BSD/GNU tool differences and the opener; tests are BSD-safe and `tests/portability.sh`
  guards the entry points.
- Manifest DSL: `refresh`, `free`, repo attrs `parent= ref= free=`, blank
  lines and `#` comments; MCP headers that look secret must use `{env:VAR}`.
- Performance: `fefo vault` cold 1.5–11 s on repos of 425–1,160 tracked
  files, `--changed` no-op ~0.1 s, graph query ~0.2 s on 50k records.
- OpenCode: minimum 2.4.3. Desktop 2.4.3 shows the Automations view used by
  `fefo-refresh`; web-fetch "Always allow" is per site; automations keep
  running after a failed run.
