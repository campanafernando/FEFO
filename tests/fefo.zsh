#!/usr/bin/env zsh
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
export FEFO_TEST_UPDATE_LOG=$tmp/update.log
SHIMS=$FEFO_ROOT/tests/shims
export PATH=$SHIMS:$FEFO_ROOT/bin:$PATH

mkrepo() {
  local d=$1 kind=$2
  rm -rf "$d"; mkdir -p "$d"
  git -C "$d" init -q >/dev/null 2>&1
  git -C "$d" config user.email t@t >/dev/null 2>&1
  git -C "$d" config user.name t >/dev/null 2>&1
  case "$kind" in
    django) printf '%s\n' '#!/usr/bin/env python' > "$d/manage.py"; printf 'django\n' > "$d/requirements.txt" ;;
    next) printf '%s\n' '{"scripts":{"test":"vitest","lint":"eslint .","build":"next build"},"dependencies":{"next":"16","react":"19"}}' > "$d/package.json" ;;
    docs) printf '%s\n' '# docs' > "$d/README.md" ;;
  esac
  git -C "$d" add -A >/dev/null 2>&1
  git -C "$d" commit -q -m init >/dev/null 2>&1
}

# repo whose newest commit is old -> init default vault=off
mkold() {
  mkrepo "$1" docs
  GIT_COMMITTER_DATE="2020-01-01T00:00:00 +0000" git -C "$1" commit -q --allow-empty --amend --no-edit \
    --date "2020-01-01T00:00:00 +0000" >/dev/null 2>&1
}

newws() { rm -rf "$1"; mkdir -p "$1"; }

t() {
  local name=$1; shift
  local cmd="$*"
  if eval "$cmd"; then
    ((PASS++)); print "PASS $name"
  else
    ((FAIL++)); print "FAIL $name" >&2
  fi
}

tfile() { # expects file .fefo/workspace.zsh in $PWD
  local pat=$1
  t "manifest: $pat" "grep -q -- '$pat' .fefo/workspace.zsh"
}

# opencode shim with a fixed --version; everything else delegates to the real shim
mkocshim() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail
  local dir=$1 ver=$2
  mkdir -p "$dir"
  {
    print -r -- '#!/usr/bin/env zsh'
    print -r -- 'emulate -L zsh'
    print -r -- 'if [[ ${1:-} == --version ]]; then'
    print -r -- "  print -r -- 'opencode $ver'; exit 0"
    print -r -- 'fi'
    print -r -- "exec \"$SHIMS/opencode\" \"\$@\""
  } > "$dir/opencode"
  chmod +x "$dir/opencode"
}

# GNU sed -i takes no argument; BSD sed -i needs an extension argument
sedi() { if sed --version >/dev/null 2>&1; then sed -i "$@"; else sed -i '' "$@"; fi }
# Linux ships sha256sum, macOS ships shasum
if (( $+commands[sha256sum] )); then HASH=(sha256sum); else HASH=(shasum -a 256); fi

# run init in DIR with only the libs and ask/sync/vault stubbed; prints what _fefo_ask sees
unit_init() {
  local dir=$1; shift
  ( cd "$dir" && zsh -c '
    src=$1; shift
    for f in core manifest scan gen vault graph agents cmd; do source "$src/lib/$f.zsh"; done
    _fefo_cmd_sync() { return 0 }
    _fefo_cmd_vault() { return 0 }
    _fefo_ask() { print -r -- "ask:${FEFO_YES:-unset}"; REPLY=; }
    _fefo_cmd_init "$@"
  ' _ "$FEFO_ROOT" "$@" 2>&1 )
}

# ---------- static checks ----------
for f in $FEFO_ROOT/lib/*.zsh(N) $FEFO_ROOT/bin/fefo $FEFO_ROOT/bin/fefo-mcp; do
  if [[ -f "$f" ]]; then
    if zsh -n "$f"; then
      ((PASS++)); print "PASS zsh -n ${f#$FEFO_ROOT/}"
    else
      ((FAIL++)); print "FAIL zsh -n ${f#$FEFO_ROOT/}" >&2
    fi
  else
    ((FAIL++)); print "FAIL missing $f" >&2
  fi
done

scan=(${(f)"$(git -C "$FEFO_ROOT" ls-files --cached --others --exclude-standard)"})
scan=(${scan:#(tests/*|./tests/*)})
scan=(${scan:#(docs/assets/*)})  # binary/graphics: no shell text to scan
# command-position calls only; comments and prose never match
bad=$(cd "$FEFO_ROOT" && grep -n -E '(^|[;&|()]|\$\(|(then|do|else)[[:space:]])[[:space:]]*(python3|jq|node)([[:space:]]|$)' -- "${scan[@]}" 2>/dev/null \
  | grep -v -E '^[^:]+:[0-9]+:[[:space:]]*#' || true)
if [[ -z $bad ]]; then
  ((PASS++)); print "PASS no python/jq/node calls"
else
  ((FAIL++)); print "FAIL no python/jq/node calls" >&2; print -r -- "$bad" >&2
fi

lt='<'; pipe='|'
if (cd "$FEFO_ROOT" && grep -I -F -q -e "${lt}${pipe}" -- "${scan[@]}" 2>/dev/null); then
  ((FAIL++)); print "FAIL no tool-markup garbage" >&2
else
  ((PASS++)); print "PASS no tool-markup garbage"
fi

t "lib has only known files" '[[ -z "$(ls $FEFO_ROOT/lib | grep -v -E "^(core|manifest|scan|gen|cmd|graph|agents|vault)\.zsh$")" ]]'
t "no agents-prompt.md use" '! grep -q "agents-prompt" $FEFO_ROOT/lib/*.zsh(N)'

# ---------- surface ----------
cd "$tmp"
fefo --help > "$tmp/help.txt" 2>&1
t "help shows user group" 'grep -q "^user:" "$tmp/help.txt"'
t "help shows agent group" 'grep -q "^agent:" "$tmp/help.txt"'
t "help lists every command" 'for c in init update doctor graph vault handoff sync; do grep -q "^  $c " "$tmp/help.txt" || exit 1; done'
t "help flags equal" 'diff <(fefo -h) <(fefo help) >/dev/null'
fefo --version > "$tmp/version.txt"
t "version" 'grep -q "^fefo 3" "$tmp/version.txt"'
t "version flags equal" 'diff <(fefo -v) <(fefo --version) >/dev/null'
t "help has no DESIGN pointer" '! grep -qi "DESIGN.md" "$tmp/help.txt"'
for c in add remove status mcp model agents index; do
  t "no command: $c" "! fefo $c >/dev/null 2>&1"
done
t "no --ai path" '! fefo agents --ai >/dev/null 2>&1'
ws=$tmp/c1/ws; newws "$ws"
cd "$ws"
t "init unknown flag rc 2" 'fefo init --bogus >/dev/null 2>&1; [[ $? -eq 2 ]]'
t "init --name= hint" 'fefo init --name=Foo >"$tmp/eq1.log" 2>&1; [[ $? -eq 2 ]] && grep -q "use --name Foo" "$tmp/eq1.log"'
t "init --repo= hint" 'fefo init --repo=/x >"$tmp/eq2.log" 2>&1; [[ $? -eq 2 ]] && grep -q "use --repo PATH" "$tmp/eq2.log"'

# ---------- init: discovery, defaults, pointer ----------
newws "$ws"
mkrepo "$ws/api" django
mkrepo "$ws/web" next
mkrepo "$tmp/c1/sib" docs
cd "$ws"
t "init first run" 'fefo init --yes >"$tmp/init.log" 2>&1'
t "init prints added" 'grep -q "fefo: added api (api/django)" "$tmp/init.log"'
t "init prints next step" 'grep -q "refresh automation" "$tmp/init.log"'
t "init git init" 'git rev-parse --is-inside-work-tree >/dev/null 2>&1'
tfile "^workspace ws$"
tfile "^repo api .*role=api stack=django"
tfile "^repo web .*role=web stack=next"
tfile "^repo sib .*role=docs"
tfile "^refresh 30m$"
tfile "^free zdr$"
tfile "^fallback opencode-go/deepseek-v4.1-flash$"
tfile "^subagents cheap$"
tfile "^browse on$"
tfile "^claude on$"
t "fresh repo vault on" '! grep -q "^repo api .*vault=off" .fefo/workspace.zsh'
regline="$PWD"$'\t'"$PWD"
t "init writes registry" 'grep -qxF "$regline" "$XDG_CONFIG_HOME/fefo/workspaces"'
t "init writes no pointer" '[[ ! -e $XDG_CONFIG_HOME/fefo/workspace ]]'
t "agents copied by sync" '[[ -f .opencode/agents/architect.md ]]'
t "sync generated opencode.json" '[[ -f opencode.json ]]'
t "vault built on init" '[[ -f docs/vault/api-vault/00-INDEX.md ]]'
t "graph built on init" '[[ -f docs/vault/graph.json ]]'

# the cwd decides; outside any workspace no command resolves one
cd "$tmp"
t "outside workspace fails (no pointer)" '! fefo sync >/dev/null 2>&1'
cd "$ws"

# init is idempotent and appends only new repos
cp .fefo/workspace.zsh "$tmp/c1/manifest.before"
t "init rerun" 'fefo init --yes >"$tmp/init2.log" 2>&1'
t "init rerun keeps manifest" 'cmp -s "$tmp/c1/manifest.before" .fefo/workspace.zsh'
t "init rerun adds nothing" '! grep -q "fefo: added" "$tmp/init2.log"'

# nested repo: added with parent=, its root becomes role=orchestrator
mkrepo "$ws/root" django
mkrepo "$ws/root/app" next
t "init finds nested repo" 'fefo init --yes >/dev/null 2>&1'
tfile "^repo root .*role=orchestrator"
tfile "^repo app .*role=web stack=next .*parent=root"

# existing lines/attrs survive a rerun
sedi 's/^refresh 30m$/refresh 4h/; s/^free zdr$/free on/' .fefo/workspace.zsh
br=$(git -C api symbolic-ref --short HEAD)
awk -v ref="$br" 'BEGIN{done=0} $1=="repo" && $2=="api"{ if(!done){ print "repo api "$3" role=api stack=django vault=on ref=" ref " free=off"; done=1 } next } {print}' \
  .fefo/workspace.zsh > "$tmp/c1/m2" && mv "$tmp/c1/m2" .fefo/workspace.zsh
t "init rerun keeps customs" "fefo init --yes >/dev/null 2>&1 && grep -qx 'refresh 4h' .fefo/workspace.zsh && grep -qx 'free on' .fefo/workspace.zsh && grep -q '^repo api .*ref=$br free=off' .fefo/workspace.zsh"
sedi 's/^refresh 4h$/refresh 30m/; s/^free on$/free zdr/' .fefo/workspace.zsh

# vault=off default for an inactive repo
ws2=$tmp/c3/ws; newws "$ws2"
mkold "$ws2/old"
cd "$ws2"
t "init old repo" 'fefo init --yes >/dev/null 2>&1'
tfile "^repo old .*vault=off"
t "old repo not vaulted" '[[ ! -d docs/vault/old-vault ]]'

# --repo outside the workspace + name collision -> <parent>-<basename>
ws3=$tmp/c2/ws; newws "$ws3"
mkrepo "$tmp/c2/a/api" docs
mkrepo "$tmp/c2/b/api" docs
cd "$ws3"
t "init --repo" 'fefo init --yes --repo "$tmp/c2/a/api" --repo "$tmp/c2/b/api" >/dev/null 2>&1'
tfile "^repo api .*\.\./a/api"
tfile "^repo b-api .*\.\./b/api"

# rerun discovery: children + nested roots of known repos; siblings of the workspace are never scanned again
wsX=$tmp/c12/p/ws; newws "$wsX"; cd "$wsX"
mkrepo "$wsX/app" django
fefo init --yes >/dev/null 2>&1
mkrepo "$tmp/c12/p/sib" docs
mkrepo "$wsX/app/sub" next
t "init rerun finds nested repo only" 'fefo init --yes >"$tmp/c12/rerun.log" 2>&1 && grep -q "fefo: added sub (web/next)" "$tmp/c12/rerun.log" && ! grep -q "fefo: added sib" "$tmp/c12/rerun.log"'
t "init rerun ignores sibling repo" 'grep -q "^repo sub .*parent=app" .fefo/workspace.zsh && ! grep -q "^repo sib " .fefo/workspace.zsh'
t "init rerun --repo adds sibling" 'fefo init --yes --repo "$tmp/c12/p/sib" >/dev/null 2>&1 && grep -q "^repo sib .*\.\./sib" .fefo/workspace.zsh'

# --reconfigure re-asks with the current values as defaults
cd "$ws"
sedi 's/^browse on$/browse off/; s/^claude on$/claude off/' .fefo/workspace.zsh
t "init reconfigure" 'fefo init --reconfigure >/dev/null 2>&1'
tfile "^browse off$"
tfile "^claude off$"
t "reconfigure keeps repos" 'grep -c "^repo " .fefo/workspace.zsh | grep -qx 5'
sedi 's/^browse off$/browse on/; s/^claude off$/claude on/' .fefo/workspace.zsh
fefo sync >/dev/null 2>&1

# FEFO_YES in the environment counts as --yes (no prompts)
wsA=$tmp/yesenv/a; wsB=$tmp/yesenv/b; wsC=$tmp/yesenv/c; newws "$wsA"; newws "$wsB"; newws "$wsC"
yesenv1=$(FEFO_YES=1; export FEFO_YES; unit_init "$wsA")
t "init honors FEFO_YES env" '[[ $yesenv1 == *"ask:1"* && $yesenv1 != *"ask:0"* ]]'
yesenv0=$(FEFO_YES=0; export FEFO_YES; unit_init "$wsB")
t "init FEFO_YES=0 still asks" '[[ $yesenv0 == *"ask:0"* ]]'
yesflag=$(FEFO_YES=0; export FEFO_YES; unit_init "$wsC" --yes)
t "init --yes wins over env" '[[ $yesflag == *"ask:1"* ]]'

# ---------- sync ----------
find . -type f -not -path './.git/*' | sort | xargs "${HASH[@]}" > "$tmp/before_sync.txt" 2>/dev/null
fefo sync >/dev/null 2>&1
find . -type f -not -path './.git/*' | sort | xargs "${HASH[@]}" > "$tmp/after_sync.txt" 2>/dev/null
t "sync idempotent" 'cmp -s "$tmp/before_sync.txt" "$tmp/after_sync.txt"'
t "sync --check clean" 'fefo sync --check >/dev/null 2>&1'
t "sync --check drift" 'printf x >> opencode.json; fefo sync --check > "$tmp/drift.log" 2>&1; grep -q "DRIFT opencode.json" "$tmp/drift.log"'
t "sync heals drift" 'fefo sync >/dev/null 2>&1 && fefo sync --check >/dev/null 2>&1'
t "sync outside workspace fails" 'cd "$tmp" && ! fefo sync >/dev/null 2>&1'

# unknown manifest statements are a parse error
ws4=$tmp/c4/ws; newws "$ws4"; mkrepo "$ws4/api" docs; cd "$ws4"
fefo init --yes >/dev/null 2>&1
print -r -- 'bogus on' >> .fefo/workspace.zsh
t "unknown statement rejected" 'fefo sync > "$tmp/cg.log" 2>&1; grep -q "unknown statement .bogus." "$tmp/cg.log"'
sedi '$d' .fefo/workspace.zsh
t "sync after fix" 'fefo sync >/dev/null 2>&1'

# ---------- handoff ----------
export FEFO_HANDOFF=$tmp/handoff
ws5=$tmp/c5/ws; newws "$ws5"; cd "$ws5"
fefo init --name Hand --repo "$tmp/c1/sib" --yes >/dev/null 2>&1
t "handoff create" 'fefo handoff t a b >/dev/null 2>&1'
t "handoff readme" '[[ -f $tmp/handoff/hand/t/README.md ]]'
t "handoff lanes" '[[ -d $tmp/handoff/hand/t/a && -d $tmp/handoff/hand/t/b ]]'
t "handoff status" '[[ $(fefo handoff t --status 2>&1) == *"| no |"* ]]'
t "handoff rerun keeps readme" 'print -r -- "decision: keep" >> $tmp/handoff/hand/t/README.md; fefo handoff t c >/dev/null 2>&1 && grep -qx "decision: keep" $tmp/handoff/hand/t/README.md'
t "handoff rerun keeps old rows" 'grep -q "| a | a/ | pending |" $tmp/handoff/hand/t/README.md && grep -q "| b | b/ | pending |" $tmp/handoff/hand/t/README.md'
t "handoff rerun adds lane" '[[ -d $tmp/handoff/hand/t/c ]] && grep -q "| c | c/ | pending |" $tmp/handoff/hand/t/README.md'
t "handoff rerun same lane no dup" 'fefo handoff t a >/dev/null 2>&1; [[ $(grep -c "| a |" $tmp/handoff/hand/t/README.md) -eq 1 ]]'
t "handoff rerun idempotent" 'cp $tmp/handoff/hand/t/README.md $tmp/handoff/before; fefo handoff t c >/dev/null 2>&1; cmp -s $tmp/handoff/before $tmp/handoff/hand/t/README.md'
t "handoff status uses report.md mtime" '
  zmodload zsh/stat zsh/datetime
  mkdir -p $tmp/handoff/hand/t/ts
  print -r -- one > $tmp/handoff/hand/t/ts/report.md
  touch -t 202001010000 $tmp/handoff/hand/t/ts/report.md
  print -r -- two >> $tmp/handoff/hand/t/ts/report.md
  touch -t 201901010000 $tmp/handoff/hand/t/ts
  hsst=()
  zstat -A hsst +mtime $tmp/handoff/hand/t/ts/report.md || exit 1
  hswant=$(strftime "%Y-%m-%d %H:%M" $hsst[1])
  hsgot=$(fefo handoff t --status 2>/dev/null | grep "^ts |")
  [[ $hsgot == *"| $hswant" ]]
'
unset FEFO_HANDOFF

# ---------- graph ----------
ws6=$tmp/c6/ws; newws "$ws6"; mkrepo "$ws6/api" docs; cd "$ws6"
fefo init --yes >/dev/null 2>&1
mkdir -p docs/vault
printf '%s\n' '# Sample' '' 'See [[other]] and [x](other.md)' > docs/vault/sample.md
printf '%s\n' '# Other' > docs/vault/other.md
fefo vault --force >/dev/null 2>&1
t "graph --out" 'fefo graph --out "$tmp/know-graph.html" >/dev/null 2>&1'
t "graph html has note path" 'grep -q "sample.md" "$tmp/know-graph.html"'
t "graph --query" '[[ -n $(fefo graph --query Sample) ]]'
t "graph --query missing term fails" '! fefo graph --query >/dev/null 2>&1'

# ---------- doctor ----------
cd "$ws"
printf '%s' '{"plugin":["@dietrichgebert/ponytail"]}' > "$XDG_CONFIG_HOME/opencode/opencode.json" 2>/dev/null || {
  mkdir -p "$XDG_CONFIG_HOME/opencode"
  printf '%s' '{"plugin":["@dietrichgebert/ponytail"]}' > "$XDG_CONFIG_HOME/opencode/opencode.json"
}
unset OPENCODE_CONFIG
t "doctor rc 0 on a healthy workspace" 'fefo doctor >"$tmp/doc.log" 2>&1'
t "doctor tools" 'grep -q "✓ zsh" "$tmp/doc.log" && grep -q "✓ git" "$tmp/doc.log" && grep -q "✓ opencode" "$tmp/doc.log"'
t "doctor portability section" 'grep -q "^portability:" "$tmp/doc.log" && grep -q "OS: " "$tmp/doc.log" && grep -q "✓ zsh .*>= 5.8" "$tmp/doc.log" && grep -q "tools: " "$tmp/doc.log" && grep -q "opener: " "$tmp/doc.log"'
t "doctor ponytail from config" 'grep -q "✓ ponytail plugin" "$tmp/doc.log"'
mkocshim "$tmp/oc-old" "2.4.3"
mkocshim "$tmp/oc-new" "2.4.5"
t "doctor warns opencode below 2.4.5" 'PATH=$tmp/oc-old:$PATH fefo doctor > "$tmp/oc-old.log" 2>&1; grep -q "^! opencode 2\.4\.3 is below the minimum 2\.4\.5" "$tmp/oc-old.log"'
t "doctor accepts opencode 2.4.5" 'PATH=$tmp/oc-new:$PATH fefo doctor > "$tmp/oc-new.log" 2>&1; ! grep -q "^! opencode .* below the minimum" "$tmp/oc-new.log"'
t "doctor manifest" 'grep -q "✓ manifest parses" "$tmp/doc.log"'
t "doctor sync check" 'grep -q "✓ sync --check clean" "$tmp/doc.log"'
t "doctor fefo-mcp off" 'grep -qx "  fefo-mcp off" "$tmp/doc.log"'
t "doctor repos table" 'grep -q "^repos:" "$tmp/doc.log" && grep -Eq "^  api \| - \| [^@]+@[0-9a-f]{7} \| (fresh|stale|off|missing|unknown)$" "$tmp/doc.log"'
t "doctor parent column" 'grep -Eq "^  app \| root \| " "$tmp/doc.log"'
# absolute repo paths use _fefo_vault_repo_dir, not $ws/$path
newws "$tmp/cabs"; mkrepo "$tmp/cabs/app" docs
print -r -- "repo absapp $tmp/cabs/app role=service stack=docs vault=off" >> .fefo/workspace.zsh
fefo doctor > "$tmp/abs.log" 2>&1
t "doctor absolute repo path" 'grep -Eq "^  absapp \| - \| [^@]+@[0-9a-f]{7} \| off$" "$tmp/abs.log"'
t "doctor absolute repo path not missing" '! grep -q "absapp path missing" "$tmp/abs.log"'
sedi '$d' .fefo/workspace.zsh
fefo sync >/dev/null 2>&1
t "doctor graph json" 'grep -q "✓ graph.json" "$tmp/doc.log"'
t "doctor automation unknown" 'grep -q "refresh automation: unknown" "$tmp/doc.log"'
t "doctor federation not exported" 'grep -q "federation layer not exported" "$tmp/doc.log"'

export FEFO_TEST_AUTOMATION='{"data":[{"id":"aut_1","name":"fefo-refresh","status":"active"}]}'
t "doctor automation active" 'fefo doctor > "$tmp/auto.log" 2>&1; grep -q "refresh automation active" "$tmp/auto.log"'
export FEFO_TEST_AUTOMATION='{"data":[{"id":"aut_1","name":"fefo-refresh","status":"paused"}]}'
t "doctor automation paused" 'fefo doctor > "$tmp/auto.log" 2>&1; grep -q "refresh automation paused" "$tmp/auto.log"'
export FEFO_TEST_AUTOMATION='{"data":[{"id":"aut_1","name":"fefo-refresh","status":"done"}]}'
t "doctor automation done prints status" 'fefo doctor > "$tmp/auto.log" 2>&1; grep -q "refresh automation done" "$tmp/auto.log"'
export FEFO_TEST_AUTOMATION='{"data":[]}'
t "doctor automation missing" 'fefo doctor > "$tmp/auto.log" 2>&1; grep -q "refresh automation missing" "$tmp/auto.log"'
unset FEFO_TEST_AUTOMATION

# a hanging `opencode api` must not stall doctor (5 s limit when timeout is available)
if whence -p timeout >/dev/null 2>&1 || whence -p gtimeout >/dev/null 2>&1; then
  export FEFO_TEST_AUTOMATION_SLEEP=15
  SECONDS=0
  fefo doctor > "$tmp/slow.log" 2>&1
  slowsecs=$SECONDS
  unset FEFO_TEST_AUTOMATION_SLEEP
  t "doctor api timeout unknown" 'grep -q "refresh automation: unknown" "$tmp/slow.log"'
  t "doctor api timeout bounded" '(( slowsecs < 10 ))'
fi

t "doctor federation active" 'mkdir -p .fefo && : > .fefo/federation.json && OPENCODE_CONFIG="$PWD/.fefo/federation.json" fefo doctor > "$tmp/fed.log" 2>&1; grep -q "federation layer active" "$tmp/fed.log"'
t "doctor honors refresh off" 'sedi "s/^refresh 30m$/refresh off/" .fefo/workspace.zsh && fefo doctor > "$tmp/off.log" 2>&1; ! grep -q "refresh automation" "$tmp/off.log"'
sedi 's/^refresh off$/refresh 30m/' .fefo/workspace.zsh

# drift is a warning, not a failure
printf x >> opencode.json
t "doctor drift is not a failure" 'fefo doctor >"$tmp/doc2.log" 2>&1 && grep -q "sync --check drift" "$tmp/doc2.log"'
fefo sync >/dev/null 2>&1

# legacy leftovers
mkdir -p tools .claude/agents .cursor .opencode/agents
printf '' > tools/fefo.py
printf '{}' > .fefo/workspace.json
printf '%s\n' '---' 'mode: primary' > .opencode/agents/fefo.md
printf '{\n  "default_agent": "fefo"\n}\n' > opencode.json
DOCOUT=$(fefo doctor 2>&1)
t "doctor flags fefo.py" 'print -r -- "$DOCOUT" | grep -q "tools/fefo.py"'
t "doctor flags workspace.json" 'print -r -- "$DOCOUT" | grep -q ".fefo/workspace.json"'
t "doctor flags default_agent" 'print -r -- "$DOCOUT" | grep -q "default_agent"'
t "doctor flags .claude/agents" 'print -r -- "$DOCOUT" | grep -q ".claude/agents"'
rm -rf tools .claude .cursor .fefo/workspace.json .opencode/agents/fefo.md
fefo sync >/dev/null 2>&1

# doctor outside a workspace
tx=$tmp/c7/empty; newws "$tx"; cd "$tx"
fefo doctor > "$tmp/out.log" 2>&1
t "doctor outside workspace" 'grep -q "^! not in a workspace$" "$tmp/out.log"'
t "doctor outside workspace hint" 'grep -q "run fefo init in the workspace, or set FEFO_WORKSPACE=" "$tmp/out.log"'
# legacy marker without a workspace -> rc 1
mkdir -p .fefo .cursor; printf '{}' > .fefo/workspace.json
t "doctor legacy rc 1" 'fefo doctor >"$tmp/doc3.log" 2>&1; [[ $? -eq 1 ]]'
t "doctor legacy hint" 'grep -q "fefo init" "$tmp/doc3.log"'
rm -rf .fefo .cursor

# ---------- update ----------
ws7=$tmp/c8/ws; newws "$ws7"; mkrepo "$ws7/api" docs; cd "$ws7"
fefo init --yes >/dev/null 2>&1
t "update contributor checkout" 'fefo update --yes >"$tmp/upd.log" 2>&1 && grep -q "contributor checkout: update with git" "$tmp/upd.log"'
t "update syncs + summary" 'grep -q "fefo: update done" "$tmp/upd.log" && [[ -f opencode.json ]]'
t "update unknown flag rc 2" 'fefo update --bogus >/dev/null 2>&1; [[ $? -eq 2 ]]'

# non-git FEFO_HOME: runs install.zsh --update
fake=$tmp/fakehome
mkdir -p "$fake"
tar -C "$FEFO_ROOT" --exclude=.git -cf - . 2>/dev/null | tar -C "$fake" -xf - 2>/dev/null
cat > "$fake/install.zsh" <<'STUB'
#!/usr/bin/env zsh
print -r -- "stub-update $*" >> "${FEFO_TEST_UPDATE_LOG:?}"
STUB
ws8=$tmp/c9/ws; newws "$ws8"; mkrepo "$ws8/api" docs; cd "$ws8"
t "fake home has no .git" '[[ ! -e $fake/.git ]]'
"$fake/bin/fefo" init --yes >/dev/null 2>&1
t "update runs installer" '"$fake/bin/fefo" update --yes >"$tmp/upd2.log" 2>&1 && grep -q "stub-update --update" "$FEFO_TEST_UPDATE_LOG"'
t "update then sync" 'grep -q "fefo: update done" "$tmp/upd2.log" && [[ -f opencode.json ]]'

cd "$tmp"
fefo update --yes > "$tmp/upd3.log" 2>&1
t "update outside workspace warns" 'grep -q "not in a FEFO workspace" "$tmp/upd3.log"'

# ---------- federation: the cwd decides ----------
mkdir -p "$tmp/fed"
wsA=$tmp/fed/A/ws; wsB=$tmp/fed/B/ws; ext=$tmp/fed-ext/repo; plain=$tmp/fed-plain
newws "$wsA"; newws "$wsB"; newws "$plain"
mkrepo "$wsA/app" docs
mkrepo "$ext" docs
reg=$XDG_CONFIG_HOME/fefo/workspaces
cd "$wsA"; t "fed init A" 'fefo init --yes >/dev/null 2>&1'
cd "$wsB"; t "fed init B" 'fefo init --yes --repo "$ext" >/dev/null 2>&1'
regline() { print -r -- "$1"$'\t'"$2"; }
reg_has() { grep -qxF -- "$(regline "$1" "$2")" "$reg"; }
t "fed registry: workspace A" 'reg_has "$wsA" "$wsA"'
t "fed registry: repo of A" 'reg_has "$wsA/app" "$wsA"'
t "fed registry: workspace B" 'reg_has "$wsB" "$wsB"'
t "fed registry: out-of-tree repo of B" 'reg_has "$ext" "$wsB"'

wsrc() { ( cd "$1" && zsh -c 'source "$1/lib/core.zsh"; _fefo_root >/dev/null && print -r -- "$REPLY $REPLY_SRC"' _ "$FEFO_ROOT" ); }
t "fed resolve A by cwd" '[[ $(wsrc "$wsA") == "$wsA cwd" ]]'
t "fed resolve nested A by cwd" '[[ $(wsrc "$wsA/app") == "$wsA cwd" ]]'
t "fed resolve B by cwd" '[[ $(wsrc "$wsB") == "$wsB cwd" ]]'
t "fed resolve B repo by registry" '[[ $(wsrc "$ext") == "$wsB registry" ]]'
t "fed resolve plain dir fails" '[[ -z $(wsrc "$plain") ]]'

( cd "$wsA" && fefo doctor > "$tmp/fed/doctor-a.log" 2>&1 ) || true
( cd "$ext" && fefo doctor > "$tmp/fed/doctor-ext.log" 2>&1 ) || true
t "fed doctor line cwd" 'grep -qx "workspace: $wsA (cwd)" "$tmp/fed/doctor-a.log"'
t "fed doctor line registry" 'grep -qx "workspace: $wsB (registry)" "$tmp/fed/doctor-ext.log"'

printf '%s\n' "$wsA" > "$XDG_CONFIG_HOME/fefo/workspace"
cp "$reg" "$tmp/fed/reg.before"
cd "$wsA"; t "fed init A rerun" 'fefo init --yes >/dev/null 2>&1'
t "fed registry idempotent" 'diff <(sort "$tmp/fed/reg.before") <(sort "$reg") >/dev/null'
t "fed registry keeps B" 'reg_has "$wsB" "$wsB" && reg_has "$ext" "$wsB"'

t "fed registry resolves out-of-tree repo" '[[ $(wsrc "$ext") == "$wsB registry" ]]'
t "fed stale pointer ignored" '[[ -z $(wsrc "$plain") ]]'
t "fed init leaves a stale pointer alone" '[[ $(<$XDG_CONFIG_HOME/fefo/workspace) == $wsA ]]'
( cd "$plain" && fefo doctor > "$tmp/fed/doctor-plain.log" 2>&1 ) || true
t "fed doctor unresolved" 'grep -qx "workspace: none (none)" "$tmp/fed/doctor-plain.log" && grep -qx "! not in a workspace" "$tmp/fed/doctor-plain.log"'
t "fed doctor unresolved hint" 'grep -q "run fefo init in the workspace, or set FEFO_WORKSPACE=" "$tmp/fed/doctor-plain.log"'
t "fed agent command unresolved rc 1" '( cd "$plain" && ! fefo sync >/dev/null 2>&1 )'

# a repo that is its own workspace owns its registry line
wsC=$tmp/fed/C/ws; newws "$wsC"
cd "$wsC"; t "fed nested workspace init" 'fefo init --yes >/dev/null 2>&1'
printf 'repo c %s role=orchestrator stack=generic\n' "$wsC" >> "$wsA/.fefo/workspace.zsh"
cd "$wsA"; fefo sync >/dev/null 2>&1
t "fed registry does not claim a nested workspace" '! reg_has "$wsC" "$wsA" && reg_has "$wsC" "$wsC"'
printf '%s\n' "$(regline "$wsC" "$wsA")" >> "$reg"
cd "$wsC"; fefo sync >/dev/null 2>&1
t "fed nested workspace replaces a stale claim" 'reg_has "$wsC" "$wsC" && [[ $(grep -cF "$(regline "$wsC" "$wsA")" "$reg") -eq 0 ]]'
cd "$wsA"; fefo sync >/dev/null 2>&1
t "fed outer sync keeps the nested workspace line" 'reg_has "$wsC" "$wsC" && ! reg_has "$wsC" "$wsA"'
t "fed env override" '[[ $( (cd "$plain" && export FEFO_WORKSPACE=$wsA; wsrc "$plain") ) == "$wsA env" ]]'

zout=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE
  cd "$wsA"
  zsh -c 'source "$1/share/fefo.zsh"
    print -r -- "${FEFO_WORKSPACE:-none}:${OPENCODE_CONFIG:-none}"
    cd "$2"; print -r -- "${FEFO_WORKSPACE:-none}:${OPENCODE_CONFIG:-none}"
    cd "$3"; print -r -- "${FEFO_WORKSPACE:-none}:${OPENCODE_CONFIG:-none}"
    cd "$4"; print -r -- "${FEFO_WORKSPACE:-none}:${OPENCODE_CONFIG:-none}"' _ "$FEFO_ROOT" "$wsB" "$ext" "$plain" ) )
t "zsh hook follows cd" 'zl=(${(f)zout}); [[ ${#zl} -eq 4 && $zl[1] == "$wsA:$wsA/.fefo/federation.json" && $zl[2] == "$wsB:$wsB/.fefo/federation.json" && $zl[3] == "$wsB:$wsB/.fefo/federation.json" && $zl[4] == "none:none" ]]'
hooked=$(zsh -c 'source "$1/share/fefo.zsh"; print -r -- "${chpwd_functions[(I)_fefo_federation]}"' _ "$FEFO_ROOT")
t "zsh chpwd hook registered" '[[ $hooked == 1 ]]'
pout=$( ( unset FEFO_WORKSPACE; export OPENCODE_CONFIG=/custom/config
  zsh -c 'source "$1/share/fefo.zsh"; cd "$2"; print -r -- "${OPENCODE_CONFIG:-none}:${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" "$wsB" ) )
t "zsh preset config untouched" '[[ $pout == "/custom/config:none" ]]'

bout=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE
  cd "$wsA"
  bash -c 'source "$1/share/fefo.sh"
    case ";${PROMPT_COMMAND:-};" in *";_fefo_federation;"*) ;; *) exit 9 ;; esac
    printf "%s\n" "${FEFO_WORKSPACE:-none}"
    cd "$2"; _fefo_federation; printf "%s\n" "${FEFO_WORKSPACE:-none}"
    cd "$3"; _fefo_federation; printf "%s\n" "${FEFO_WORKSPACE:-none}"
    cd "$4"; _fefo_federation; printf "%s\n" "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" "$wsB" "$ext" "$plain" ) )
t "bash hook follows cd" 'bl=(${(f)bout}); [[ ${#bl} -eq 4 && $bl[1] == "$wsA" && $bl[2] == "$wsB" && $bl[3] == "$wsB" && $bl[4] == "none" ]]'
bout=$( ( unset FEFO_WORKSPACE; export OPENCODE_CONFIG=/custom/config
  bash -c 'source "$1/share/fefo.sh"; cd "$2"; printf "%s:%s\n" "${OPENCODE_CONFIG:-none}" "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" "$wsB" ) )
t "bash preset config untouched" '[[ $bout == "/custom/config:none" ]]'

sout=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE
  cd "$wsA"
  sh -c '. "$1/share/fefo.sh"
    printf "%s\n" "${FEFO_WORKSPACE:-none}"
    cd "$2"; _fefo_federation; printf "%s\n" "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" "$ext" ) )
t "sh hook follows cd" 'sl=(${(f)sout}); [[ ${#sl} -eq 2 && $sl[1] == "$wsA" && $sl[2] == "$wsB" ]]'

# registry-first (share/fefo.zsh): a registered child resolves to its own
# workspace, not to an outer ancestor workspace that shadows it
wsO=$tmp/fed/O/ws; wsI=$tmp/fed/I/ws; wsP=$tmp/fed/P/ws
mkdir -p "$wsO/app" "$wsO/.fefo" "$wsI/.fefo" "$wsP/.fefo"
for d in "$wsO" "$wsI" "$wsP"; do : > "$d/.fefo/workspace.zsh"; : > "$d/.fefo/federation.json"; done
{ regline "$wsO" "$wsO"; regline "$wsO/app" "$wsI"; } >> "$reg"
zreg=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE; cd "$wsO/app"
  zsh -c 'source "$1/share/fefo.zsh"; print -r -- "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" ) )
t "zsh hook registry beats ancestor" '[[ $zreg == "$wsI" ]]'
zp=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE; cd "$wsP"
  zsh -c 'source "$1/share/fefo.zsh"; print -r -- "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" ) )
t "zsh hook ancestor fallback" '[[ $zp == "$wsP" ]]'
zenv=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE
  zsh -c 'source "$1/share/fefo.zsh"; cd "$2"; export FEFO_WORKSPACE="$3"; _fefo_federation; print -r -- "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" "$plain" "$wsA" ) )
t "zsh hook env fallback" '[[ $zenv == "$wsA" ]]'

# registry-first (share/fefo.sh): same fixture, bash + sh parity with fefo.zsh
breg=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE; cd "$wsO/app"
  bash -c 'source "$1/share/fefo.sh"; printf "%s\n" "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" ) )
t "bash hook registry beats ancestor" '[[ $breg == "$wsI" ]]'
bouter=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE; cd "$wsO"
  bash -c 'source "$1/share/fefo.sh"; printf "%s\n" "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" ) )
t "bash hook registry outer" '[[ $bouter == "$wsO" ]]'
bp=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE; cd "$wsP"
  bash -c 'source "$1/share/fefo.sh"; printf "%s\n" "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" ) )
t "bash hook ancestor fallback" '[[ $bp == "$wsP" ]]'
benv=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE; cd "$plain"
  bash -c 'source "$1/share/fefo.sh"; export FEFO_WORKSPACE="$2"; _fefo_federation; printf "%s\n" "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" "$wsA" ) )
t "bash hook env fallback" '[[ $benv == "$wsA" ]]'
sreg=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE; cd "$wsO/app"
  sh -c '. "$1/share/fefo.sh"; printf "%s\n" "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" ) )
t "sh hook registry beats ancestor" '[[ $sreg == "$wsI" ]]'
souter=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE; cd "$wsO"
  sh -c '. "$1/share/fefo.sh"; printf "%s\n" "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" ) )
t "sh hook registry outer" '[[ $souter == "$wsO" ]]'
sp=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE; cd "$wsP"
  sh -c '. "$1/share/fefo.sh"; printf "%s\n" "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" ) )
t "sh hook ancestor fallback" '[[ $sp == "$wsP" ]]'
senv=$( ( unset OPENCODE_CONFIG FEFO_WORKSPACE; cd "$plain"
  sh -c '. "$1/share/fefo.sh"; export FEFO_WORKSPACE="$2"; _fefo_federation; printf "%s\n" "${FEFO_WORKSPACE:-none}"' _ "$FEFO_ROOT" "$wsA" ) )
t "sh hook env fallback" '[[ $senv == "$wsA" ]]'

# doctor fefo-mcp wiring (lib/cmd.zsh): on checks server + prefer-MCP line
wsM=$tmp/fed/M/ws; newws "$wsM"; mkrepo "$wsM/api" docs
cd "$wsM"; t "fed mcp init" 'fefo init --yes >/dev/null 2>&1'
if grep -q '^fefo-mcp' .fefo/workspace.zsh; then sedi 's/^fefo-mcp.*/fefo-mcp on/' .fefo/workspace.zsh; else print -r -- 'fefo-mcp on' >> .fefo/workspace.zsh; fi
fefo sync >/dev/null 2>&1
fefo doctor > "$tmp/fed/doctor-mcp.log" 2>&1 || true
t "doctor fefo-mcp on wiring" 'grep -q "^✓ fefo-mcp on" "$tmp/fed/doctor-mcp.log" && grep -q "^✓ fefo-mcp wiring" "$tmp/fed/doctor-mcp.log"'
sedi '/graph_query/d' AGENTS.md .fefo/FEDERATION.md
fefo doctor > "$tmp/fed/doctor-mcp2.log" 2>&1 || true
t "doctor fefo-mcp wiring incomplete" 'grep -q "fefo-mcp on but wiring incomplete" "$tmp/fed/doctor-mcp2.log"'
cd "$wsA"

# ---------- integ: needs gen-method/kb-build/kb-graph; run with FEFO_INTEG=1 ----------
if [[ ${FEFO_INTEG:-0} == 1 ]]; then
  ws9=$tmp/c10/ws; newws "$ws9"; mkrepo "$ws9/api" docs; cd "$ws9"
  fefo init --yes >/dev/null 2>&1
  t "integ sync --check rc 1" 'printf x >> opencode.json; fefo sync --check >/dev/null 2>&1; [[ $? -eq 1 ]]'
  fefo sync >/dev/null 2>&1
  t "integ doctor graph nodes" 'fefo doctor > "$tmp/doc4.log" 2>&1; grep -q "nodes: business .* code " "$tmp/doc4.log"'
  t "integ doctor vault fresh" 'grep -Eq "^  api \| - \| [^@]+@[0-9a-f]{7} \| fresh$" "$tmp/doc4.log"'
  find . -type f -not -path './.git/*' | sort | xargs "${HASH[@]}" > "$tmp/b4doc.txt" 2>/dev/null
  fefo doctor >/dev/null 2>&1
  find . -type f -not -path './.git/*' | sort | xargs "${HASH[@]}" > "$tmp/afdoc.txt" 2>/dev/null
  t "integ doctor read-only" 'cmp -s "$tmp/b4doc.txt" "$tmp/afdoc.txt"'
  t "integ doctor federation file" 'OPENCODE_CONFIG="$PWD/.fefo/federation.json" fefo doctor > "$tmp/doc5.log" 2>&1; grep -q "federation layer active" "$tmp/doc5.log"'
fi

print "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]]
