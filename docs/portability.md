# Portability

This note describes the supported runtime matrix for FEFO, the Claude Code
compatibility path, and common installation/runtime failures. Claims are based on
the current implementation and tests.

## Supported matrix

| Area | Status | Evidence |
|---|---|---|
| Linux | Supported | README states "zsh 5.8+ and git on Linux, WSL or macOS" (`README.md`). CI-style container matrix runs Ubuntu and Alpine (`tests/matrix.sh`). |
| macOS | Supported | README includes macOS (`README.md`). Darwin-specific behavior is covered by `tests/darwin.zsh` and the portability workflow (`tests/darwin.zsh`, `.github/workflows/portability.yml` referenced by the test header). |
| WSL | Supported | README includes WSL (`README.md`). `install.sh` detects WSL via `uname -r` containing `microsoft` and avoids preferring Linuxbrew on WSL (`install.sh`). Graph opener falls back to `wslview`/`cmd.exe` on WSL (`lib/graph.zsh`). |
| Windows native | Not supported | No native Windows installer/runtime path is shipped; entrypoints are POSIX/zsh (`install.sh`, `install.zsh`, `bin/fefo`, `share/fefo.sh`, `share/fefo.zsh`). Use WSL (`README.md` platform list implies WSL, not native Windows). |
| Other Unix-like systems | Best effort, not primary matrix | `install.sh` prints install hints for Termux (`$PREFIX`), FreeBSD (`pkg`), and Nix (`nix profile install` / `nix-env`) when no supported package manager is found, but these are not listed as supported platforms in README. |

## Runtime requirements

- **zsh >= 5.8**: required by bootstrap and installer (`install.sh`: `min=${FEFO_MIN_ZSH:-5.8}`, version check; `install.zsh`: `is-at-least 5.8`). `fefo doctor` reports zsh version and warns below 5.8 (`lib/cmd.zsh`).
- **git**: required. `install.zsh` exits when git is missing (non-uninstall path). Core workflows use git for workspace detection, repo scanning, vault builds, and graph inputs (`install.zsh`, `lib/scan.zsh`, `lib/vault.zsh`, `lib/cmd.zsh`).
- **OpenCode**: README states "OpenCode minimum 2.4.5 (Desktop 2.4.3 has the Automations view)" (`README.md`). `install.zsh` requires `opencode` on PATH for normal install and checks for a newer OpenCode release unless `FEFO_SKIP_UPDATE_CHECK=1` (`install.zsh`); it does not hard-enforce the 2.4.5 floor, so the README minimum is the compatibility contract.
- **curl or wget**: required by the bootstrap download path when not installing from a local checkout (`install.sh`).
- **POSIX shell tools**: shipped scripts avoid GNU-only traps (`sed -i`, `grep -P`, `readlink -f`) and the graph viewer has no TCP server (`tests/portability.sh` checks these constraints).

## Install behavior (portability-relevant)

- `install.sh` is the bootstrap entrypoint; it may install/upgrade zsh through a
  detected package manager, then execs/runs `install.zsh` (`install.sh`).
- Package manager detection order is: `brew` first (except WSL), then
  `apt-get`, `dnf`, `yum`, `pacman`, `zypper`, `apk` (`install.sh`).
- The installer does not elevate privileges silently: it runs the package-manager
  command only on a TTY after confirmation, with `--yes`, or with
  `--install-deps`. In non-TTY/pipe mode it prints the exact command and exits
  (`install.sh`). For non-brew managers it prefixes `sudo` when not root and
  `sudo` exists (`install.sh`).
- `--no-deps` disables package-manager installation/upgrade; `--upgrade-zsh`
  requests upgrade; `--install-deps` allows automated install (`install.sh`,
  `install.zsh` argument handling).
- `install.zsh` installs the CLI link, copies `share/fefo.zsh` (zsh) and
  `share/fefo.sh` (POSIX), writes a shell block to `~/.zshrc` for zsh shells or
  `~/.profile` for non-zsh login shells, and can install optional components
  (`install.zsh`, `README.md`).
- `fefo doctor` reports portability signals read-only: OS name, zsh version,
  detected date/stat flavor (GNU/BSD), and graph opener availability
  (`lib/cmd.zsh`, `tests/portability.sh`).

## zsh and sh: the boundary

FEFO uses two shells on purpose, and they never mix:

| Layer | Shell | Why |
|---|---|---|
| `bin/fefo`, `lib/*.zsh`, `share/fefo.zsh`, `install.zsh` | **zsh 5.8+** | associative arrays, `:A`/`:h` modifiers, `zsh/stat`, `setopt`, glob qualifiers |
| `install.sh`, `share/fefo.sh`, `tests/*.sh`, `challenge-kit/scaffold.sh` | **POSIX sh** | they run before zsh exists, or inside a bash/dash login shell |

Rules that keep the split honest:

- A `.sh` file must pass `sh -n` and must not use `[[ ]]`, arrays, `local`,
  `function`, `echo -e`, `sed -i`, `grep -P` or `readlink -f`. `tests/portability.sh`
  enforces both, and it discovers `.sh` files with `find` instead of a hardcoded
  list, so a new file is covered the day it lands.
- `install.sh` is the only entrypoint that runs before zsh is guaranteed: it
  detects or installs zsh, then hands off to `install.zsh`.
- `share/fefo.sh` is sourced by non-zsh login shells and only exports
  `FEFO_WORKSPACE` and `OPENCODE_CONFIG`. The `BASH_VERSION` branch exists
  because bash has no `chpwd` hook; without it the variable would go stale after
  a `cd`.
- `bin/fefo` refuses to run under sh instead of failing halfway: the first block
  is valid POSIX, so `sh bin/fefo` prints a zsh hint and exits 1 rather than
  dying on `emulate: not found`.
- There is no sh port of the CLI, and there will not be one. Rewriting
  associative arrays and glob qualifiers in POSIX would cost more than it buys,
  and the installer already removes the only case where zsh might be absent. The
  portable surface is the installer and the helper, not the engine.

## Claude Code path

FEFO's primary harness is OpenCode. Claude Code support is optional/basic and is
controlled by the manifest `claude on|off` setting (default on;
`lib/manifest.zsh`, `.fefo/workspace.example.zsh`).

When `claude on` and `fefo sync` runs, FEFO generates:

- `CLAUDE.md` importing `AGENTS.md` (or `.fefo/AGENTS.md` in template checkout)
  and `AGENTS.local.md` (`lib/gen.zsh`).
- `.mcp.json` containing only portable MCP servers declared in the manifest
  (`lib/gen.zsh`).
- `.claude/skills/` symlinks to `.agents/skills/*` for the copied skills
  (`lib/gen.zsh`, `lib/cmd.zsh` copies skills).

Claude compatibility constraints (from generator behavior):

- `browse` is not exported to `.mcp.json` (OpenCode-only browser MCP).
- MCP servers marked `claude=off` are excluded from `.mcp.json`.
- MCP servers whose headers contain `{file:...}` are skipped for `.mcp.json`
  because Claude Code does not expand that placeholder (`lib/gen.zsh` warns
  during normal sync).
- Local MCP env values rewrite OpenCode `{env:VAR}` to `${VAR}` for Claude
  (`lib/gen.zsh`).

What is shared vs OpenCode-only:

- **Shared/portable:** `AGENTS.md` method content (imported by `CLAUDE.md`),
  vault/graph files under `docs/vault/`, workspace notes, and portable manifest
  MCP servers exported to `.mcp.json`.
- **OpenCode-only or OpenCode-primary:** OpenCode config/permissions/plugins in
  `opencode.json`, OpenCode federation (`.fefo/federation.json`,
  `.fefo/FEDERATION.md`), browser MCP (`browse`), model pinning/subagent policy
  semantics, and OpenCode automations/desktop flows (`README.md`, `lib/gen.zsh`,
  `lib/cmd.zsh`, `docs/architecture.md`).

README also documents the recommended Claude subscription path as OpenCode's
Claude Agent integration (`opencode auth login` -> "Claude Agent"); Claude files
(`CLAUDE.md`/`.mcp.json`) are the secondary/basic harness (`README.md`).

## Common failure modes and fixes

| Symptom | Cause | Fix | Evidence |
|---|---|---|---|
| `fefo: zsh is required...` / `zsh X is older than 5.8` | zsh missing or too old | Run the command printed by `install.sh`, then rerun the installer. On a TTY you can confirm interactively; in pipes use `--install-deps` if you want the installer to run it. | `install.sh` |
| Installer prints package-manager command and exits | No TTY, or deps not explicitly allowed | Run the printed command manually, or rerun with `--install-deps` (and `--yes` for non-interactive confirmation paths as appropriate). | `install.sh` |
| `fefo: no supported package manager found` / "no known package manager found" | Unsupported/unusual environment | Install zsh >= 5.8 manually (Termux/FreeBSD/Nix hints may be printed), then rerun. | `install.sh` |
| `fefo: curl or wget is required` | Bootstrap cannot download FEFO tarball | Install curl or wget, or run from a local checkout where `install.sh` can exec local `install.zsh`. | `install.sh` |
| `opencode not found. Install the latest OpenCode first` | OpenCode missing during install | Install OpenCode (`https://opencode.ai/install`), then rerun installer. | `install.zsh` |
| `git not found` | git missing during install | Install git with your system package manager, then rerun installer. | `install.zsh` |
| `OpenCode X is older than latest Y` | Outdated OpenCode | Run `opencode upgrade` (installer offers this on TTY). | `install.zsh` |
| `not a fefo workspace...` | Command run outside a workspace and no registry match | Run inside a workspace containing `.fefo/workspace.zsh`, or run `fefo init` in the target workspace. | `lib/core.zsh`, `lib/cmd.zsh` |
| OpenCode ignores workspace config | Workspace is not a Git work tree | Run `fefo init` (it runs `git init` when needed) or `git init` manually. `fefo doctor` also reports this. | `lib/cmd.zsh`, `README.md` |
| Graph does not open a browser | No GUI opener in PATH / headless CI | Use `fefo graph --out FILE` or `FEFO_NO_OPEN=1 fefo graph`; the HTML is still written. | `lib/graph.zsh`, `tests/portability.sh` |
| Claude MCP server missing from `.mcp.json` | Server uses `{file:...}` header or `claude=off` | Use `{env:VAR}` for Claude-exported servers, or keep the server OpenCode-only (`claude=off`). | `lib/gen.zsh` |

## Validation commands

The existing portability checks are:

```sh
find . -name '*.sh' -not -path './.git/*' -exec sh -n {} +
zsh -n install.zsh bin/fefo lib/*.zsh
sh bin/fefo --version          # must exit 1 with a zsh hint
zsh tests/portability.sh
zsh tests/darwin.zsh
sh tests/matrix.sh ubuntu|alpine
```

`tests/portability.sh` is the quick local POSIX/portability smoke test; it
creates a temp HOME/workspace and does not modify the source checkout.
