# FEFO

FEFO is a thin federation layer for OpenCode: one zsh CLI that writes a
workspace's root instructions (`AGENTS.md`), OpenCode config, a two-layer
knowledge base (business notes plus generated per-repo code vaults), and one
graph over both. The orchestration method lives in the generated `AGENTS.md`,
so any OpenCode session in the workspace follows it with no FEFO agent,
plugin, mode, or slash command.

This checkout is the FEFO source, not a generated workspace (installed via
`curl -fsSL https://raw.githubusercontent.com/campanafernando/FEFO/main/install.sh | sh`,
no clone; then run `fefo init`). In this contributor checkout the generated
root instructions live in `.fefo/AGENTS.md`.

Read `README.md`, `docs/architecture.md` and `CONTRIBUTING.md` before changing
anything; run the test suites listed there.
