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

# Structural JSON check without a parser: balanced {}[] outside strings, no
# unterminated string, no trailing comma before }/].
json_ok() {
  local s; s=$(<"$1")
  local -i i=0 n=${#s} depth=0 adepth=0 inq=0 esc=0
  local ch
  while (( i < n )); do
    ch=$s[i+1]
    if (( inq )); then
      if (( esc )); then esc=0
      elif [[ $ch == '\\' ]]; then esc=1
      elif [[ $ch == '"' ]]; then inq=0
      fi
    else
      case $ch in
        '"') inq=1 ;;
        '{') (( depth++ )) ;;
        '}') (( depth-- )) ;;
        '[') (( adepth++ )) ;;
        ']') (( adepth-- )) ;;
      esac
      (( depth < 0 || adepth < 0 )) && return 1
    fi
    (( i++ ))
  done
  (( inq == 0 && depth == 0 && adepth == 0 )) || return 1
  ! grep -Eq ',[[:space:]]*[]}]' "$1"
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
t "AGENTS.md <= 83 + repos + slack" 'nrepos=$(( $(grep -c "^| " AGENTS.md) - 2 )); (( $(wc -l < AGENTS.md) <= 83 + nrepos + 9 ))'
t "AGENTS repo table header" 'grep -Fxq "| Repo | Parent | Path | Role | Stack | Ref | Commands |" AGENTS.md'
t "AGENTS repo row api" 'grep -Fxq "| api | — | ../api | backend | django | auto | test: make test |" AGENTS.md'
t "AGENTS marks vault off" 'grep -q "^| web | — | ../web | frontend · vault off | next | auto | — |$" AGENTS.md'
t "AGENTS vault index pattern" 'grep -qF "docs/vault/<slug>-vault/00-INDEX.md" AGENTS.md && grep -q "slug = the repo name in the table" AGENTS.md'
t "AGENTS no per-repo vault lines" '! grep -q "docs/vault/api-vault" AGENTS.md && ! grep -q "docs/vault/web-vault" AGENTS.md'
t "AGENTS has knowledge first" 'grep -qx "## Knowledge base first" AGENTS.md'
t "AGENTS has refresh automation" 'grep -qx "## Refresh automation" AGENTS.md'
t "AGENTS refresh name" 'grep -q "fefo-refresh" AGENTS.md'
t "AGENTS refresh period 30m" 'grep -q "trigger every 30m" AGENTS.md'
t "AGENTS refresh uses bare fefo" 'grep -Fq "`fefo vault --fetch --changed`" AGENTS.md'
t "AGENTS refresh has no machine path" '! grep -Eq "/home/|/Users/|$FEFO_ROOT" AGENTS.md'
t "AGENTS cheap policy zdr" 'grep -q "Mode \*\*cheap\*\*" AGENTS.md && grep -q "zero data retention" AGENTS.md'
t "AGENTS ladder fallback" 'grep -q "then \`opencode-go/deepseek-v4.1-flash\`" AGENTS.md'

# --- federation ------------------------------------------------------------
t "FEDERATION.md <= 25 lines" '(( $(wc -l < .fefo/FEDERATION.md) <= 25 ))'
t "FEDERATION.md names workspace" 'grep -q "FEFO workspace \*\*Gen Test\*\*" .fefo/FEDERATION.md'
t "FEDERATION.md abs workspace" 'grep -Fq "\`$ws\`" .fefo/FEDERATION.md'
t "FEDERATION.md repo AGENTS wins" 'grep -q "own \`AGENTS.md\` wins" .fefo/FEDERATION.md'
t "FEDERATION.md graph query" 'grep -q "fefo graph --query" .fefo/FEDERATION.md'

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

# --- MCP generation: 3 local, oauth/timeout, {file:} skipped --------------
ws=$tmp/ws_mcp; rm -rf "$ws"
mkdir -p "$ws/.fefo" "$ws/api" "$ws/web"
cat > "$ws/.fefo/workspace.zsh" <<'EOF'
fefo 2
workspace "MCP Test"
browse off
vault off
claude on
repo api ../api role=backend stack=django
mcp pg1 local env=PG_URL=postgres://u:p@h/db -- npx -y pg
mcp pg2 local -- npx -y pg2
mcp pg3 local env=DEBUG=1 env=TOKEN={env:MCP_TOKEN} timeout=30000 -- npx -y pg3
mcp plane remote https://plane.example/mcp oauth=off timeout=5000
mcp filesrv remote https://x.example/mcp header="Authorization=Bearer {file:/run/secrets/t}"
mcp envsrv remote https://y.example/mcp header="Authorization=Bearer {env:TOKEN}"
mcp hidden local claude=off -- npx -y hidden
EOF
cd "$ws"
out=$(fefo sync 2>&1 >/dev/null); rc=$?
t "mcp sync runs" '(( rc == 0 ))'
t "opencode.json no bare key= line" '! grep -Eq "^[a-z]+=" opencode.json'
t "opencode.json valid" 'json_ok opencode.json'
t "opencode local servers" '[[ $(grep -cF "\"type\": \"local\"" opencode.json) == 4 ]]'
t "opencode local env" 'grep -Fq "\"environment\":{\"PG_URL\":\"postgres://u:p@h/db\"}" opencode.json'
t "opencode local timeout" 'grep -Fq "\"startup\":30000" opencode.json && grep -Fq "\"catalog\":30000" opencode.json && grep -Fq "\"execution\":30000" opencode.json'
t "opencode remote oauth false" 'grep -Fq "\"oauth\":false" opencode.json'
t "opencode remote timeout" 'grep -Fq "\"startup\":5000" opencode.json && grep -Fq "\"catalog\":5000" opencode.json && grep -Fq "\"execution\":5000" opencode.json'
t "opencode file header kept" 'grep -Fq "{file:/run/secrets/t}" opencode.json'
t "mcp.json no bare key= line" '! grep -Eq "^[a-z]+=" .mcp.json'
t "mcp.json valid" 'json_ok .mcp.json'
t "mcp.json three local servers" '[[ $(grep -cF "\"type\": \"stdio\"" .mcp.json) == 3 ]]'
t "mcp.json skips file server" '! grep -q "filesrv" .mcp.json'
t "mcp.json has no browse" '! grep -q "browse" .mcp.json'
t "mcp.json honors claude=off" '! grep -q "hidden" .mcp.json'
t "claude skill is a symlink" '[[ -L .claude/skills/vault-search && $(readlink .claude/skills/vault-search) == ../../.agents/skills/vault-search ]]'
t "mcp.json warns once for file server" '[[ $(print -r -- "$out" | grep -c "^fefo: warning: mcp filesrv uses {file:...}; Claude Code does not expand it, skipped in .mcp.json$") == 1 ]]'
t "mcp.json env header rewritten" 'grep -Fq "Bearer \${TOKEN}" .mcp.json'
t "mcp.json no {file:}" '! grep -q "{file:" .mcp.json'
t "mcp.json local env" 'grep -Fq "\"env\":{\"PG_URL\":\"postgres://u:p@h/db\"}" .mcp.json'
t "mcp.json env {env:} becomes \${VAR}" 'grep -Fq "\"TOKEN\":\"\${MCP_TOKEN}\"" .mcp.json'
t "mcp.json env has no {env:}" '! grep -q "{env:" .mcp.json'
snap "$ws" > "$tmp/snap_mcp"
fefo sync >/dev/null 2>&1
t "mcp sync idempotent" 'snap "$ws" | cmp -s - "$tmp/snap_mcp"'
t "mcp sync --check clean" 'fefo sync --check >/dev/null 2>&1'

# --- builtin fefo MCP: flag off (default) generates nothing new -------------
ws=$tmp/ws_fmcp_off; mkws "$ws"; cd "$ws"; fefo sync >/dev/null 2>&1
t "fefo-mcp off: opencode.json no fefo server" '! grep -q "\"fefo\"" opencode.json'
t "fefo-mcp off: no shim" '[[ ! -e .opencode/bin/fefo-mcp ]]'
t "fefo-mcp off: AGENTS no MCP block" '! grep -q "graph_query" AGENTS.md'
t "fefo-mcp off: FEDERATION.md no MCP block" '! grep -q "graph_query" .fefo/FEDERATION.md'
t "fefo-mcp off: federation.json no mcp key" '! grep -q "\"mcp\"" .fefo/federation.json'
t "fefo-mcp off: .mcp.json exists" '[[ -f .mcp.json ]]'
t "fefo-mcp off: .mcp.json no fefo" '! grep -q "\"fefo\"" .mcp.json'
t "fefo-mcp off: sync --check clean" 'fefo sync --check >/dev/null 2>&1'

# --- builtin fefo MCP: flag on ----------------------------------------------
ws=$tmp/ws_fmcp_on; mkws "$ws" 'fefo-mcp on'; cd "$ws"; fefo sync >/dev/null 2>&1
t "fefo-mcp on: opencode.json fefo local" 'grep -Fq "\"fefo\": {\"type\": \"local\", \"command\": [\"zsh\", \".opencode/bin/fefo-mcp\"]}" opencode.json'
t "fefo-mcp on: opencode.json valid" 'json_ok opencode.json'
t "fefo-mcp on: federation.json valid" 'json_ok .fefo/federation.json'
t "fefo-mcp on: federation fefo absolute" 'grep -Fq "\"command\": [\"zsh\", \"$ws/.opencode/bin/fefo-mcp\"]" .fefo/federation.json'
t "fefo-mcp on: federation only fefo server" '[[ $(grep -c "\"fefo\"" .fefo/federation.json) == 1 ]]'
t "fefo-mcp on: shim executable" '[[ -x .opencode/bin/fefo-mcp ]]'
t "fefo-mcp on: shim exports workspace" 'grep -q "FEFO_WORKSPACE" .opencode/bin/fefo-mcp'
t "fefo-mcp on: shim loads no env.mcp" '! grep -q "env.mcp" .opencode/bin/fefo-mcp'
t "fefo-mcp on: AGENTS MCP block" 'grep -q "graph_query" AGENTS.md'
t "fefo-mcp on: AGENTS length" 'nrepos=$(( $(grep -c "^| " AGENTS.md) - 2 )); (( $(wc -l < AGENTS.md) <= 83 + nrepos + 9 ))'
t "fefo-mcp on: FEDERATION.md MCP line" 'grep -q "graph_query" .fefo/FEDERATION.md'
t "fefo-mcp on: FEDERATION.md <= 25 lines" '(( $(wc -l < .fefo/FEDERATION.md) <= 25 ))'
t "fefo-mcp on: .mcp.json no fefo" '! grep -q "\"fefo\"" .mcp.json'
t "fefo-mcp on: sync --check clean" 'fefo sync --check >/dev/null 2>&1'
snap "$ws" > "$tmp/snap_fmcp_on"
fefo sync >/dev/null 2>&1
t "fefo-mcp on: sync idempotent" 'snap "$ws" | cmp -s - "$tmp/snap_fmcp_on"'

print "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]]
