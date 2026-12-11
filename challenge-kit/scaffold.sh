#!/bin/sh
# scaffold.sh — copy the kit into a new challenge repo in one command.
#
#   ./scaffold.sh ../my-challenge
#
# Copies the code, the cases, the prompt and the Makefile, writes a judge-facing
# README skeleton and a CI workflow, and initialises git. Nothing is installed
# and nothing is downloaded: the result runs with `make demo`.
set -eu

dest=${1:-}
if [ -z "$dest" ]; then
  printf 'usage: %s <dir>\n' "$0" >&2
  exit 2
fi

src=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$dest"
dest=$(cd "$dest" && pwd)

if [ "$src" = "$dest" ]; then
  printf 'refusing to scaffold into the kit itself\n' >&2
  exit 2
fi

for item in agentkit cases prompts fixtures tests Makefile; do
  cp -R "$src/$item" "$dest/"
done
rm -rf "$dest/agentkit/__pycache__" "$dest/tests/__pycache__" "$dest/out"
cp "$src/templates/challenge-README.md" "$dest/README.md"
cp "$src/docs/ADR.md" "$dest/DECISIONS.md"
mkdir -p "$dest/.github/workflows"
cp "$src/templates/ci.yml" "$dest/.github/workflows/ci.yml"

if [ ! -d "$dest/.git" ]; then
  git -C "$dest" init -q 2>/dev/null || true
fi

printf 'scaffolded %s\n' "$dest"
printf 'CI is already configured in .github/workflows/ci.yml\n\n'
printf 'next:\n'
printf '  1. replace cases/*.jsonl with the challenge inputs\n'
printf '  2. rewrite policy.decide() and the Signal fields\n'
printf '  3. export AGENTKIT_MODEL and run: make record\n'
printf '  4. cp out/replay.json fixtures/replay.json\n'
printf '  5. make eval   # tune until false notify is 0\n'
printf '  6. make report # output.csv + the two reports\n'
