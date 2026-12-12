# Contributing

FEFO is intentionally small and dependency-free. The CLI is zsh; git and
OpenCode are the only external tools it calls.

## Change flow

1. Change canonical sources:
   - `bin/fefo` and `lib/` for CLI behavior
   - `templates/` for text FEFO writes (root instructions, graph viewer, MCP launchers)
   - `.opencode/agents/` for the default agent set
   - `.agents/skills/` for skills
   - `install.sh`, `install.zsh`, `share/fefo.zsh` for install and shell helpers
   - `docs/` for documentation
2. Run `zsh -n` on every changed `.sh`/`.zsh` file and `sh -n install.sh`.
3. Run the test suites:
   ```sh
   export FEFO_SKIP_UPDATE_CHECK=1
   for t in manifest gen vault graph install fefo fefo-mcp; do zsh tests/$t.zsh; done
sh tests/portability.sh
# containers: ubuntu (all suites, non-root) and alpine (busybox tools)
sh tests/matrix.sh ubuntu
sh tests/matrix.sh alpine
   ```
4. Run the CLI against a temporary workspace (HOME and XDG isolated):
   ```sh
   ws=$(mktemp -d) && cd "$ws"
   /path/to/FEFO/bin/fefo init --name Test --repo /path/to/some-repo --yes
   /path/to/FEFO/bin/fefo doctor
   /path/to/FEFO/bin/fefo sync --check
   ```
5. Check for leaked template tokens: `grep -rn '<[|]' lib bin templates tests`.
6. Keep generated files in sync; never hand-edit a generated file.

## Portability rules

- Every function starts with `emulate -L zsh; setopt local_options extended_glob no_unset pipe_fail`.
- Private helpers `_fefo_*`; command entry points `_fefo_cmd_<name>`.
- No `sed -i`, `readlink -f`, `stat -c` alone, or `date -d`.
- Mtime via `zmodload -F zsh/stat b:zstat; zstat +mtime`.
- Quote every expansion; arrays as `"${arr[@]}"`.

## Adding an agent

- One responsibility per agent. Frontmatter: `description`,
  `mode: subagent`, no `model:` pin.
- Read-only agents deny `edit` and `shell` except a short allowlist.
- Put it in `.opencode/agents/<id>.md`; `fefo sync` copies missing agents into
  a workspace (`agents default`).

## Adding a skill

- Put it under `.agents/skills/<id>/SKILL.md`.
- Use frontmatter `name` and `description`.
- Keep it procedural and under one page; `fefo sync` copies it into the
  workspace.

## Changing the graph or the vault

- `lib/vault.zsh` writes `docs/vault/<slug>-vault/graph.tsv` records and the
  code notes; `lib/graph.zsh` reads them plus the business notes.
- Keep the record format in `docs/context.md` and the code in step: ids,
  columns and edge kinds are the interface between the two files.

## Style

- English documentation.
- Plain Markdown.
- No secrets, real customer data, or personal paths.
- Small, focused changes; deletion beats addition.
