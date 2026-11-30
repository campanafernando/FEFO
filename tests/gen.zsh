#!/usr/bin/env zsh
# gen-method checks: sync --check zero-write, AGENTS.md method, federation layer.
emulate -L zsh
setopt local_options extended_glob no_unset pipe_fail

FEFO_ROOT=${0:A:h:h}
PASS=0
FAIL=0

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

HOME=$tmp/home; mkdir -p "$HOME/.config" "$HOME/.cache" "$HOME/.local/share" "$HOME/.local/bin"
export HOME
export XDG_CONFIG_HOME=$HOME/.config
export XDG_CACHE_HOME=$HOME/.cache
export XDG_DATA_HOME=$HOME/.local/share
export FEFO_SKIP_UPDATE_CHECK=1
export FEFO_YES=1
export FEFO_HOME=$FEFO_ROOT
export PATH=$FEFO_ROOT/bin:$PATH

t() {
  local name=$1; shift
  local cmd="$*"
  if eval "$cmd"; then
    ((PASS++)); print "PASS $name"
  else
    ((FAIL++)); print "FAIL $name" >&2
  fi
}

# mkws <dir> [extra manifest lines...]: a workspace with two repos, no git needed
mkws() {
  local ws=$1; shift
  rm -rf "$ws"; mkdir -p "$ws/.fefo" "$ws/api" "$ws/web"
  {
    print -r -- 'fefo 2'
    print -r -- 'workspace "Gen Test"'
    print -r -- 'subagents cheap'
    print -r -- 'fallback opencode-go/deepseek-v4.1-flash'
    print -r -- 'parallel 4'
    print -r -- 'handoff /var/tmp/fefo'
    print -r -- 'browse on'
    print -r -- 'vault on'
    print -r -- 'claude on'
    print -r -- 'repo api ../api role=backend stack=django test="make test"'
    print -r -- 'repo web ../web role=frontend stack=next vault=off'
    local l
    for l in "$@"; do print -r -- "$l"; done
  } > "$ws/.fefo/workspace.zsh"
}

# Files and directory set plus content hashes: any write changes it.
snap() {
  ( cd "$1" && find . -not -path './.git*' | sort
    cd "$1" && find . -type f -not -path './.git/*' | sort | xargs sha256sum )
}

ws=$tmp/ws; mkws "$ws"; cd "$ws"
t "sync runs" 'fefo sync >/dev/null 2>&1'
t "sync writes AGENTS.md" '[[ -f AGENTS.md ]]'
t "sync writes federation.json" '[[ -f .fefo/federation.json ]]'
t "sync writes FEDERATION.md" '[[ -f .fefo/FEDERATION.md ]]'
t "sync writes skill" '[[ -f .agents/skills/vault-search/SKILL.md ]]'

# --- sync --check: zero writes, DRIFT, non-zero rc -------------------------
t "sync --check clean rc 0" 'fefo sync --check >/dev/null 2>&1'
snap "$ws" > "$tmp/snap_clean"
t "sync --check clean writes nothing" 'fefo sync --check >/dev/null 2>&1; snap "$ws" | cmp -s - "$tmp/snap_clean"'

out=$(fefo sync --check 2>&1); rc=$?
t "sync --check clean no DRIFT" '[[ -z "$out" ]]'

printf '\nmanual\n' >> AGENTS.md
rm -f .gitignore
rm -rf .agents
snap "$ws" > "$tmp/snap_drift"
out=$(fefo sync --check 2>&1); rc=$?
t "sync --check drift rc != 0" '(( rc != 0 ))'
t "sync --check drift names AGENTS.md" 'print -r -- "$out" | grep -qx "DRIFT AGENTS.md"'
t "sync --check drift names .gitignore" 'print -r -- "$out" | grep -qx "DRIFT .gitignore"'
t "sync --check drift names skill" 'print -r -- "$out" | grep -qx "DRIFT .agents/skills/vault-search/SKILL.md"'
t "sync --check drift writes nothing" 'snap "$ws" | cmp -s - "$tmp/snap_drift"'
t "sync --check does not recreate .gitignore" '[[ ! -f .gitignore ]]'
t "sync --check does not recreate .agents" '[[ ! -d .agents ]]'

rm -rf "$ws"; mkws "$ws"; cd "$ws"; fefo sync >/dev/null 2>&1
snap "$ws" > "$tmp/snap_a"
fefo sync >/dev/null 2>&1
t "sync idempotent" 'snap "$ws" | cmp -s - "$tmp/snap_a"'

# --- gitignore -------------------------------------------------------------
gi_lines=(
  '.env' '.env.*' '!.env*.example' '/docs/vault/*-vault/' '/docs/vault/graph.json'
  '/docs/vault/graph.tsv' '/.fefo/.vault.lock' '/.fefo/federation.json' '/.fefo/FEDERATION.md'
)
for l in "${gi_lines[@]}"; do
  t "gitignore has $l once" '[[ $(grep -Fxc -- "$l" .gitignore) == 1 ]]'
done
printf '/keep/' > .gitignore
fefo sync >/dev/null 2>&1
t "gitignore keeps user lines" 'grep -Fxq "/keep/" .gitignore'
t "gitignore appends after missing newline" 'grep -Fxq "/docs/vault/graph.tsv" .gitignore'

# --- AGENTS.md -------------------------------------------------------------
rm -rf "$ws"; mkws "$ws"; cd "$ws"; fefo sync >/dev/null 2>&1
t "AGENTS.md <= 81 + repos + slack" 'nrepos=$(( $(grep -c "^| " AGENTS.md) - 2 )); (( $(wc -l < AGENTS.md) <= 81 + nrepos + 9 ))'
t "AGENTS repo table header" 'grep -Fxq "| Repo | Parent | Path | Role | Stack | Ref | Commands |" AGENTS.md'
t "AGENTS repo row api" 'grep -Fxq "| api | — | ../api | backend | django | auto | test: make test |" AGENTS.md'
t "AGENTS marks vault off" 'grep -q "^| web | — | ../web | frontend · vault off | next | auto | — |$" AGENTS.md'
t "AGENTS vault index pattern" 'grep -qF "docs/vault/<slug>-vault/00-INDEX.md" AGENTS.md && grep -q "slug = the repo name in the table" AGENTS.md'
t "AGENTS no per-repo vault lines" '! grep -q "docs/vault/api-vault" AGENTS.md && ! grep -q "docs/vault/web-vault" AGENTS.md'
t "AGENTS has knowledge first" 'grep -qx "## Knowledge base first" AGENTS.md'
t "AGENTS has refresh automation" 'grep -qx "## Refresh automation" AGENTS.md'
t "AGENTS refresh name" 'grep -q "fefo-refresh" AGENTS.md'
t "AGENTS refresh period 30m" 'grep -q "trigger every 30m" AGENTS.md'
t "AGENTS refresh abs fefo path" 'grep -Fq "\"$FEFO_ROOT/bin/fefo\" vault --fetch --changed" AGENTS.md'
t "AGENTS cheap policy zdr" 'grep -q "Mode \*\*cheap\*\*" AGENTS.md && grep -q "zero data retention" AGENTS.md'
t "AGENTS ladder fallback" 'grep -q "then \`opencode-go/deepseek-v4.1-flash\`" AGENTS.md'
t "AGENTS no codegraph" '! grep -qi codegraph AGENTS.md'

# --- federation ------------------------------------------------------------
t "FEDERATION.md <= 25 lines" '(( $(wc -l < .fefo/FEDERATION.md) <= 25 ))'
t "FEDERATION.md names workspace" 'grep -q "FEFO workspace \*\*Gen Test\*\*" .fefo/FEDERATION.md'
t "FEDERATION.md abs workspace" 'grep -Fq "\`$ws\`" .fefo/FEDERATION.md'
t "FEDERATION.md repo AGENTS wins" 'grep -q "own \`AGENTS.md\` wins" .fefo/FEDERATION.md'
t "FEDERATION.md graph query" 'grep -q "fefo graph --query" .fefo/FEDERATION.md'
t "FEDERATION.md no codegraph" '! grep -qi codegraph .fefo/FEDERATION.md'

t "federation.json schema" 'grep -q "\"\\\$schema\": \"https://opencode.ai/config.json\"" .fefo/federation.json'
t "federation.json abs instruction" 'grep -Fq "\"instructions\": [\"$ws/.fefo/FEDERATION.md\"]" .fefo/federation.json'
t "federation.json permissions" 'grep -q "\"permissions\": \[" .fefo/federation.json && grep -q "git commit \*" .fefo/federation.json && grep -q "git push --force\*" .fefo/federation.json'
t "federation.json no mcp" '! grep -q "\"mcp\"" .fefo/federation.json'
t "federation.json one instruction" '[[ $(grep -c "\"instructions\"" .fefo/federation.json) == 1 ]]'

# --- default model mode ----------------------------------------------------
ws=$tmp/ws_def; mkws "$ws" 'subagents default opencode-go/deepseek-v4.1-flash'; cd "$ws"
fefo sync >/dev/null 2>&1
t "default policy pins model" 'grep -q "Mode \*\*default\*\*: pin \`opencode-go/deepseek-v4.1-flash\`" AGENTS.md'
t "default policy has no cheap wave" '! grep -q "Mode \*\*cheap\*\*" AGENTS.md'

# --- template checkout -----------------------------------------------------
ws=$tmp/ws_tpl; mkws "$ws"; cd "$ws"; touch .fefo/template
fefo sync >/dev/null 2>&1
t "template AGENTS.md goes to .fefo" '[[ -f .fefo/AGENTS.md && ! -f AGENTS.md ]]'
t "template still writes federation" '[[ -f .fefo/federation.json && -f .fefo/FEDERATION.md ]]'
t "template no .env.example" '[[ ! -f .env.example ]]'

# --- failure propagation ---------------------------------------------------
broken=$tmp/fefo-broken
mkdir -p "$broken"
cp -R "$FEFO_ROOT/bin" "$FEFO_ROOT/lib" "$FEFO_ROOT/templates" "$FEFO_ROOT/.agents" "$broken/"
rm -f "$broken/templates/AGENTS.md"
ws=$tmp/ws_broken; mkws "$ws"; cd "$ws"
out=$("$broken/bin/fefo" sync 2>&1); rc=$?
t "sync fails when a managed file cannot be generated" '(( rc == 1 ))'
t "sync reports the missing template" 'print -r -- "$out" | grep -q "template missing"'
t "sync leaves the missing AGENTS.md absent" '[[ ! -f AGENTS.md ]]'

# --- handoff env override --------------------------------------------------
ws=$tmp/ws_ho; mkws "$ws"; cd "$ws"
FEFO_HANDOFF=$tmp/hoff fefo sync >/dev/null 2>&1
t "handoff env override in AGENTS.md" 'grep -Fq "$tmp/hoff/gen-test/<task>/" AGENTS.md'
t "handoff default path absent" '! grep -q "/var/tmp/fefo/gen-test" AGENTS.md'

# integ: manifest-core statements (refresh/free/parent/ref) end to end
ws=$tmp/ws_int; mkws "$ws" 'refresh 45m' 'free on' 'repo app ../web parent=web ref=develop'; cd "$ws"
fefo sync >/dev/null 2>&1
t "integ refresh 45m" 'grep -q "trigger every 45m" AGENTS.md'
t "integ free on allows any free" 'grep -q "Allowed: any free model" AGENTS.md'
t "integ parent column" 'grep -q "^| app | web | ../web |" AGENTS.md'
t "integ ref column" 'grep -q "| develop |" AGENTS.md'
t "integ nested repo not a root reference" '! grep -q "\"app\"" opencode.json'

ws=$tmp/ws_int2; mkws "$ws" 'refresh session' 'free off'; cd "$ws"
fefo sync >/dev/null 2>&1
t "integ refresh session drops section" '! grep -q "## Refresh automation" AGENTS.md'
t "integ free off has no free model" 'grep -q "no free models allowed" AGENTS.md && ! grep -q "Allowed: any free model" AGENTS.md'

ws=$tmp/ws_int3; mkws "$ws" 'refresh off'; cd "$ws"
fefo sync >/dev/null 2>&1
t "integ refresh off drops section" '! grep -q "## Refresh automation" AGENTS.md'

# --- no CodeGraph remnants in generated files ------------------------------
t "generated files no codegraph" '! grep -rqi codegraph . --exclude-dir=.git'

print "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]]
