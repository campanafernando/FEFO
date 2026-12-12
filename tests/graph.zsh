#!/usr/bin/env zsh
# tests/graph.zsh — FEFO know-graph: business + code layers, query, viewer stats
emulate -L zsh
setopt local_options extended_glob no_unset pipe_fail

ROOT=${0:A:h:h}
export FEFO_HOME=$ROOT
FEFO=$ROOT/bin/fefo
PASS=0
FAIL=0
SKIP=0

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
HOME=$tmp/home
mkdir -p "$HOME/.config" "$HOME/.cache"
export HOME XDG_CONFIG_HOME=$HOME/.config XDG_CACHE_HOME=$HOME/.cache
export FEFO_YES=1 FEFO_SKIP_UPDATE_CHECK=1
zmodload zsh/datetime

t() {
  local name=$1; shift
  if eval "$*"; then ((PASS++)); print "PASS $name"
  else ((FAIL++)); print "FAIL $name" >&2; fi
}
skip() { ((SKIP++)); print "SKIP $1"; }

# ---------- fixture: workspace + repos, hand-written records and notes ----------
REPOS=$tmp/repos
WS=$tmp/ws
mkdir -p "$WS/.fefo" "$WS/docs/vault/decisions" "$WS/docs/vault/api-vault/modules" \
  "$REPOS/api/docs/vaults/decisions" "$REPOS/orch" "$REPOS/web" "$REPOS/app/docs/vault" \
  "$WS/docs/vault/app-vault"
cat > "$WS/.fefo/workspace.zsh" <<'EOF'
fefo 2
workspace GraphNotes
subagents cheap
fallback auto
repo api ../repos/api role=service stack=generic vault=on
repo orch ../repos/orch role=orchestrator stack=docs vault=on
repo web ../repos/web role=service stack=generic vault=on
repo App ../repos/app role=service stack=generic vault=on
EOF

printf '%s\n' '# Notes' '' 'Index of notes.' > "$WS/docs/vault/00-INDEX.md"
printf '%s\n' '---' 'title: Overview' '---' '# Overview' '' 'Top note: [[mirror]], [[unique]], [[dup]], [[decisions/dup]], [readme](../readme.md).' > "$WS/docs/vault/overview.md"
printf '%s\n' '# WS Mirror' '' 'Workspace mirror.' > "$WS/docs/vault/mirror.md"
printf '%s\n' '# Root Dup' '' 'Root duplicate.' > "$WS/docs/vault/dup.md"
printf '%s\n' '# Dir Dup' '' 'Directory duplicate.' > "$WS/docs/vault/decisions/dup.md"
cat > "$WS/docs/vault/decisions/pick-db.md" <<'EOF'
---
title: Pick DB
type: decision
about:
  - api:api/models.py#Farm
  - api:openapi.yaml
  - web
  - api:missing
---
# Pick DB

We picked the database. Rel [[overview]] and [rel](../overview.md).
EOF
printf '%s\n' 'No frontmatter here.' > "$WS/docs/vault/decisions/rollback.md"
printf '%s\n' 'Decision by file name only.' > "$WS/docs/vault/decisions/decisions-log.md"
printf '%s\n' '---' 'title: Inline About' 'type: decision' 'about: [api:api/models.py#Farm, api:openapi.yaml]' '---' '# Inline About' '' 'Anchors [[overview#Top]] and aliases [[unique|only here]].' > "$WS/docs/vault/decisions/inline.md"
cat > "$WS/docs/vault/app-link.md" <<'EOF'
---
title: App About
type: decision
about:
  - App:src/a.py#hello
  - app:openapi.yaml
---
# App About
EOF
printf '%s\n' '---' 'title: Bad Type' 'type: a"b' '---' '# Bad Type' > "$WS/docs/vault/bad-type.md"

printf '%s\n' '# API Mirror' '' 'Repo mirror.' > "$REPOS/api/docs/vaults/mirror.md"
printf '%s\n' '# API Readme' '' 'Repo readme.' > "$REPOS/api/docs/vaults/readme.md"
printf '%s\n' '# Unique' '' 'Only here.' > "$REPOS/api/docs/vaults/unique.md"
printf '%s\n' '---' 'type: decision' 'about: api:api/models.py#Farm' '---' '# Deploy' '' 'Rule. See [[pick-db]], [[mirror]], [[unique]] and [readme](readme.md).' > "$REPOS/api/docs/vaults/decisions/deploy.md"
printf '%s\n' '# App readme' '' 'Notes for the App repo.' > "$REPOS/app/docs/vault/readme.md"

cat > "$WS/docs/vault/api-vault/graph.tsv" <<'EOF'
N	repo:api	repo	code	api	../repos/api	1
N	mod:api:models	module	code	models	docs/vault/api-vault/modules/models.md	1
N	sym:api:api/models.py#Farm	symbol	code	Farm	../repos/api/api/models.py	12
N	model:api:api/models.py#Farm	model	code	Farm	../repos/api/api/models.py	12
N	route:api:api/views.py#GET /farms	route	code	GET /farms	../repos/api/api/views.py	30
N	contract:api:openapi.yaml	contract	code	openapi.yaml	../repos/api/openapi.yaml	1
N	commit:api:abc1234	commit	code	abc1234 fix farms	docs/vault/api-vault/recent.md	5
N	odd:api:mystery	oddity	code	Mystery	../repos/api/mystery.txt	7
E	repo:api	mod:api:models	contains
E	mod:api:models	sym:api:api/models.py#Farm	contains
E	commit:api:abc1234	mod:api:models	touches
EOF
printf 'develop abc1234def456\n' > "$WS/docs/vault/api-vault/.stamp"

cat > "$WS/docs/vault/app-vault/graph.tsv" <<'EOF'
N	repo:app	repo	code	app	../repos/app	1
N	mod:app:core	module	code	core	docs/vault/app-vault/modules/core.md	1
N	sym:app:src/a.py#hello	symbol	code	hello	../repos/app/src/a.py	3
N	contract:app:openapi.yaml	contract	code	openapi.yaml	../repos/app/openapi.yaml	1
E	repo:app	mod:app:core	contains
EOF

G=$WS/docs/vault/graph.json
TSV=$WS/docs/vault/graph.tsv
HTML=$tmp/know-graph.html
cd "$WS"
"$FEFO" graph --out "$HTML" >/dev/null 2>"$tmp/build.err" || { print "FAIL build" >&2; exit 1; }

j=$(<"$G")
ts=$(<"$TSV")

EXP_WS=$'workspace\tGraphNotes\tdocs/vault/00-INDEX.md:1\tws:graphnotes\tbusiness'
EXP_ORCH=$'repo\torch\t../repos/orch:1\trepo:orch\tbusiness'
EXP_API=$'repo\tapi\t../repos/api:1\trepo:api\tbusiness'
EXP_WEB=$'repo\tweb\t../repos/web:1\trepo:web\tbusiness'
EXP_SYM=$'symbol\tFarm\t../repos/api/api/models.py:12\tsym:api:api/models.py#Farm\tcode'
EXP_ROUTE=$'route\tGET /farms\t../repos/api/api/views.py:30\troute:api:api/views.py#GET /farms\tcode'
EXP_CONTRACT=$'contract\topenapi.yaml\t../repos/api/openapi.yaml:1\tcontract:api:openapi.yaml\tcode'
EXP_COMMIT=$'commit\tabc1234 fix farms\tdocs/vault/api-vault/recent.md:5\tcommit:api:abc1234\tcode'
EXP_ODD=$'oddity\tMystery\t../repos/api/mystery.txt:7\todd:api:mystery\tcode'
EXP_APP_REPO=$'repo\tapp\t../repos/app:1\trepo:app\tbusiness'
EXP_APP_NOTE=$'note\tApp readme\t../repos/app/docs/vault/readme.md:1\tnote:app:readme.md\tbusiness'
EXP_BADTYPE='"type":"a\"b"'
EXP_PICK=$'note\tPick DB\tdocs/vault/decisions/pick-db.md:10\tnote:graphnotes:decisions/pick-db.md\tbusiness'
EXP_DUP=$'note\tRoot Dup\tdocs/vault/dup.md:1\tnote:graphnotes:dup.md\tbusiness'
EXP_MIRROR=$'note\tAPI Mirror\t../repos/api/docs/vaults/mirror.md:1\tnote:api:mirror.md\tbusiness'
EXP_ROLLBACK=$'note\trollback\tdocs/vault/decisions/rollback.md:1\tnote:graphnotes:decisions/rollback.md\tbusiness'

t 'json exists' '[[ -f $G ]]'
t 'tsv exists' '[[ -f $TSV ]]'
t 'json header' 'head -c 40 "$G" | grep -q "^{\"generated\":\"20"'
t 'json workspace name' 'grep -qF "\"workspace\":\"GraphNotes\"" "$G"'
t 'refs from stamp' 'grep -qF "\"refs\":{\"api\":\"develop@abc1234\"}" "$G"'

t 'ws node' 'grep -qxF -- "$EXP_WS" "$TSV"'
t 'orchestrator repo is business' 'grep -qxF -- "$EXP_ORCH" "$TSV"'
t 'repo with business vault is business' 'grep -qxF -- "$EXP_API" "$TSV"'
t 'plain repo is business (every repo is)' 'grep -qxF -- "$EXP_WEB" "$TSV"'
t 'symbol record kept' 'grep -qxF -- "$EXP_SYM" "$TSV"'
t 'route record kept' 'grep -qxF -- "$EXP_ROUTE" "$TSV"'
t 'contract record kept' 'grep -qxF -- "$EXP_CONTRACT" "$TSV"'
t 'commit record kept' 'grep -qxF -- "$EXP_COMMIT" "$TSV"'
t 'unknown kind kept' 'grep -qxF -- "$EXP_ODD" "$TSV"'
t 'repo id uses slug' 'grep -qxF -- "$EXP_APP_REPO" "$TSV"'
t 'repo note id uses slug' 'grep -qxF -- "$EXP_APP_NOTE" "$TSV"'
t 'no raw manifest name in ids' '! grep -qF "repo:App" "$G"'
t 'note label from frontmatter title' 'grep -qxF -- "$EXP_PICK" "$TSV"'
t 'note label from heading' 'grep -qxF -- "$EXP_DUP" "$TSV"'
t 'repo note path workspace-relative' 'grep -qxF -- "$EXP_MIRROR" "$TSV"'
t 'note label from file name' 'grep -qxF -- "$EXP_ROLLBACK" "$TSV"'

EXP_PICK_JSON='{"id":"note:graphnotes:decisions/pick-db.md","kind":"note","layer":"business","label":"Pick DB","path":"docs/vault/decisions/pick-db.md","line":10,"type":"decision"}'
EXP_LOG_JSON='{"id":"note:graphnotes:decisions/decisions-log.md","kind":"note","layer":"business","label":"decisions-log","path":"docs/vault/decisions/decisions-log.md","line":1,"type":"decision"}'
EXP_OV_JSON='{"id":"note:graphnotes:overview.md","kind":"note","layer":"business","label":"Overview","path":"docs/vault/overview.md","line":4,"type":"note"}'
t 'frontmatter type decision' 'grep -qF -- "$EXP_PICK_JSON" "$G"'
t 'decisions file defaults to decision' 'grep -qF -- "$EXP_LOG_JSON" "$G"'
t 'plain note type' 'grep -qF -- "$EXP_OV_JSON" "$G"'
t 'type quote escaped in json' 'grep -qF -- "$EXP_BADTYPE" "$G"'
t 'type quote not raw in json' '! grep -qF "\"type\":\"a\"b\"" "$G"'

t 'ws contains root repo' 'grep -qF "{\"s\":\"ws:graphnotes\",\"t\":\"repo:api\",\"kind\":\"contains\"}" "$G"'
t 'ws contains ws note' 'grep -qF "{\"s\":\"ws:graphnotes\",\"t\":\"note:graphnotes:overview.md\",\"kind\":\"contains\"}" "$G"'
t 'repo contains repo note' 'grep -qF "{\"s\":\"repo:api\",\"t\":\"note:api:decisions/deploy.md\",\"kind\":\"contains\"}" "$G"'
t 'record contains edge' 'grep -qF "{\"s\":\"mod:api:models\",\"t\":\"sym:api:api/models.py#Farm\",\"kind\":\"contains\"}" "$G"'
t 'record touches edge' 'grep -qF "{\"s\":\"commit:api:abc1234\",\"t\":\"mod:api:models\",\"kind\":\"touches\"}" "$G"'
t 'repo contains slug note' 'grep -qF "{\"s\":\"repo:app\",\"t\":\"note:app:readme.md\",\"kind\":\"contains\"}" "$G"'

t 'links same vault relpath' 'grep -qF "{\"s\":\"note:graphnotes:overview.md\",\"t\":\"note:graphnotes:decisions/dup.md\",\"kind\":\"links\"}" "$G"'
t 'links same repo beats any repo' 'grep -qF "{\"s\":\"note:graphnotes:overview.md\",\"t\":\"note:graphnotes:mirror.md\",\"kind\":\"links\"}" "$G"'
t 'links same repo in other repo' 'grep -qF "{\"s\":\"note:api:decisions/deploy.md\",\"t\":\"note:api:mirror.md\",\"kind\":\"links\"}" "$G"'
t 'links basename any repo' 'grep -qF "{\"s\":\"note:graphnotes:overview.md\",\"t\":\"note:api:unique.md\",\"kind\":\"links\"}" "$G"'
t 'links relative md same repo' 'grep -qF "{\"s\":\"note:api:decisions/deploy.md\",\"t\":\"note:api:readme.md\",\"kind\":\"links\"}" "$G"'
t 'links relative md any repo' 'grep -qF "{\"s\":\"note:graphnotes:overview.md\",\"t\":\"note:api:readme.md\",\"kind\":\"links\"}" "$G"'
t 'links cross repo basename' 'grep -qF "{\"s\":\"note:api:decisions/deploy.md\",\"t\":\"note:graphnotes:decisions/pick-db.md\",\"kind\":\"links\"}" "$G"'
t 'no self links' '! grep -qF "{\"s\":\"note:graphnotes:overview.md\",\"t\":\"note:graphnotes:overview.md\",\"kind\":\"links\"}" "$G"'

t 'about to symbol' 'grep -qF "{\"s\":\"note:graphnotes:decisions/pick-db.md\",\"t\":\"sym:api:api/models.py#Farm\",\"kind\":\"about\"}" "$G"'
t 'about to contract' 'grep -qF "{\"s\":\"note:graphnotes:decisions/pick-db.md\",\"t\":\"contract:api:openapi.yaml\",\"kind\":\"about\"}" "$G"'
t 'about to repo' 'grep -qF "{\"s\":\"note:graphnotes:decisions/pick-db.md\",\"t\":\"repo:web\",\"kind\":\"about\"}" "$G"'
t 'about from repo note' 'grep -qF "{\"s\":\"note:api:decisions/deploy.md\",\"t\":\"sym:api:api/models.py#Farm\",\"kind\":\"about\"}" "$G"'
t 'about raw manifest name resolves' 'grep -qF "{\"s\":\"note:graphnotes:app-link.md\",\"t\":\"sym:app:src/a.py#hello\",\"kind\":\"about\"}" "$G"'
t 'about slug resolves' 'grep -qF "{\"s\":\"note:graphnotes:app-link.md\",\"t\":\"contract:app:openapi.yaml\",\"kind\":\"about\"}" "$G"'
t 'about inline yaml list' 'grep -qF "{\"s\":\"note:graphnotes:decisions/inline.md\",\"t\":\"contract:api:openapi.yaml\",\"kind\":\"about\"}" "$G" && grep -qF "{\"s\":\"note:graphnotes:decisions/inline.md\",\"t\":\"sym:api:api/models.py#Farm\",\"kind\":\"about\"}" "$G"'
t 'links anchor stripped' 'grep -qF "{\"s\":\"note:graphnotes:decisions/inline.md\",\"t\":\"note:graphnotes:overview.md\",\"kind\":\"links\"}" "$G"'
t 'links alias stripped' 'grep -qF "{\"s\":\"note:graphnotes:decisions/inline.md\",\"t\":\"note:api:unique.md\",\"kind\":\"links\"}" "$G"'
t 'unresolved about counted' 'grep -q "1 unresolved about" "$tmp/build.err"'
t 'unresolved about listed' 'grep -qF "unresolved about: note:graphnotes:decisions/pick-db.md -> api:missing" "$tmp/build.err"'

grep -o '"id":"[^"]*"' "$G" | sed 's/^"id":"//; s/"$//' | sort > "$tmp/json.ids"
cut -f4 "$TSV" | sort > "$tmp/tsv.ids"
t 'tsv ids == json ids' 'cmp -s "$tmp/json.ids" "$tmp/tsv.ids"'
t 'tsv line count == json node count' '[[ $(grep -c . "$TSV") == $(grep -o "\"id\":\"" "$G" | wc -l) ]]'
t 'no old node kinds' '! grep -qE "\"kind\":\"(location|heading|tag|concept|file)\"" "$G"'

# ---------- query ----------
q=$("$FEFO" graph --query 'Pick DB')
first=${q%%$'\n'*}
EXP_Q_PICK=$'note\tPick DB\tdocs/vault/decisions/pick-db.md:10'
t 'query exact label' '[[ $first == "$EXP_Q_PICK" ]]'
q=$("$FEFO" graph --query farm)
first=${q%%$'\n'*}
t 'query case-insensitive exact + kind order' '[[ $first == "symbol"$'"'"'\t'"'"'"Farm"$'"'"'\t'"'"'"../repos/api/api/models.py:12" ]]'
q=$("$FEFO" graph --query 'models.py')
t 'query matches path' '[[ $q == *$'"'"'symbol\tFarm\t../repos/api/api/models.py:12'"'"'* ]]'
q=$("$FEFO" graph --query 'NO-SUCH-TERM')
t 'query no match prints nothing' '[[ -z $q ]]'

# grep -> awk stdin (D5): grep rc1 on no-match must not leak through pipe_fail
q=$("$FEFO" graph --query 'zzz-no-such-term-xyz' 2>/dev/null); rc=$?
t 'query no-match rc0 empty under pipe_fail' '[[ $rc == 0 && -z $q ]]'
q=$("$FEFO" graph --query 'zzz-no-such-term-xyz' --json 2>/dev/null); rc=$?
t 'query no-match --json rc0 empty under pipe_fail' '[[ $rc == 0 && -z $q ]]'
q=$("$FEFO" graph --query 'views.py' 2>/dev/null); rc=$?
t 'query path-only match via grep stdin' '[[ $rc == 0 && $q == $'"'"'route\tGET /farms\t../repos/api/api/views.py:30'"'"' ]]'
q=$("$FEFO" graph --query 'models.py' --limit 1 --json 2>/dev/null); rc=$?
EXP_Q_PATH_JSON='{"id":"sym:api:api/models.py#Farm","kind":"symbol","layer":"code","label":"Farm","path":"../repos/api/api/models.py","line":12}'
t 'query path match --json unchanged' '[[ $rc == 0 && $q == "$EXP_Q_PATH_JSON" ]]'
q=$("$FEFO" graph --query over)
ncols=$(print -r -- "${q%%$'\n'*}" | awk -F'\t' '{print NF}')
t 'query output is 3 columns' '[[ $ncols == 3 ]]'
t 'query rejects extra flags' '! "$FEFO" graph --query Farm --out "$tmp/x.html" >/dev/null 2>&1'

rm -f "$TSV" "$G"
q=$("$FEFO" graph --query 'Pick DB' 2>/dev/null)
t 'query rebuilds missing graph' '[[ $q == *"Pick DB"* && -f $TSV ]]'

# cap at 20
CAP=$tmp/capws
mkdir -p "$CAP/docs/vault" "$CAP/.fefo"
printf 'fefo 2\nworkspace Cap\nrepo web ../repos/web role=service stack=generic vault=on\n' > "$CAP/.fefo/workspace.zsh"
: > "$CAP/docs/vault/graph.tsv"
for i in {1..30}; do
  print -r -- "note"$'\t'"Needle $i"$'\t'"docs/vault/n$i.md:1"$'\t'"note:cap:n$i.md"$'\t'"business" >> "$CAP/docs/vault/graph.tsv"
done
cd "$CAP"
t 'query caps at 20' '[[ $("$FEFO" graph --query needle | wc -l) == 20 ]]'

# ---------- query flags: limit ----------
cd "$CAP"
t 'query --limit 3' '[[ $("$FEFO" graph --query needle --limit 3 | wc -l) == 3 ]]'
t 'query --limit 1' '[[ $("$FEFO" graph --query needle --limit 1 | wc -l) == 1 ]]'
t 'query --limit 100 past default cap' '[[ $("$FEFO" graph --query needle --limit 100 | wc -l) == 30 ]]'
"$FEFO" graph --query needle --limit 0 >/dev/null 2>&1; rc=$?
t 'query --limit 0 rc 2' '[[ $rc == 2 ]]'
"$FEFO" graph --query needle --limit abc >/dev/null 2>&1; rc=$?
t 'query --limit non-numeric rc 2' '[[ $rc == 2 ]]'
"$FEFO" graph --query needle --limit >/dev/null 2>&1; rc=$?
t 'query --limit without value rc 2' '[[ $rc == 2 ]]'
"$FEFO" graph --explain >/dev/null 2>&1; rc=$?
t 'query flags without --query rc 2' '[[ $rc == 2 ]]'
"$FEFO" graph --json >/dev/null 2>&1; rc=$?
t 'graph --json without --query/--stats rc 2' '[[ $rc == 2 ]]'
"$FEFO" graph --stats --query needle >/dev/null 2>&1; rc=$?
t 'graph --stats with --query rc 2' '[[ $rc == 2 ]]'
"$FEFO" graph --stats --limit 3 >/dev/null 2>&1; rc=$?
t 'graph --stats with --limit rc 2' '[[ $rc == 2 ]]'
"$FEFO" graph --query needle --layer bogus >/dev/null 2>&1; rc=$?
t 'query --layer bogus rc 2' '[[ $rc == 2 ]]'
"$FEFO" graph --query needle --kind >/dev/null 2>&1; rc=$?
t 'query --kind without value rc 2' '[[ $rc == 2 ]]'

# ---------- query flags: explain/filters/full/json on the main fixture ----------
cd "$WS"
q=$("$FEFO" graph --query 'Pick DB' --explain)
first=${q%%$'\n'*}
EXP_Q_EXPLAIN=$'note\tPick DB\tdocs/vault/decisions/pick-db.md:10\t0\t6\tlabel-exact'
t 'query --explain adds tier/kind_order/match' '[[ $first == "$EXP_Q_EXPLAIN" ]]'
q=$("$FEFO" graph --query Pick --explain)
first=${q%%$'\n'*}
t 'query --explain label-prefix tier' '[[ $first == *$'"'"'\t1\t6\tlabel-prefix'"'"'* ]]'
q=$("$FEFO" graph --query 'models.py' --explain --limit 1)
t 'query --explain path-sub tier' '[[ $q == $'"'"'symbol\tFarm\t../repos/api/api/models.py:12\t3\t1\tpath-sub'"'"' ]]'
q=$("$FEFO" graph --query farm --kind note)
t 'query --kind filters out other kinds' '[[ -z $q ]]'
q=$("$FEFO" graph --query farm --kind symbol)
ok=0; [[ $q == $'symbol\tFarm\t../repos/api/api/models.py:12' ]] && ok=1
t 'query --kind symbol only' '[[ $ok == 1 ]]'
q=$("$FEFO" graph --query farm --kind symbol --kind model)
t 'query --kind repeatable' '[[ $(print -r -- "$q" | wc -l) == 2 ]]'
q=$("$FEFO" graph --query Farm --layer business)
t 'query --layer business excludes code hits' '[[ -z $q ]]'
q=$("$FEFO" graph --query Farm --layer code)
ok=0; [[ $(print -r -- "$q" | wc -l) == 4 ]] && ok=1
t 'query --layer code keeps code hits (symbol+model+route+commit)' '[[ $ok == 1 ]]'
q=$("$FEFO" graph --query 'Pick DB' --layer business)
ok=0; [[ $q == $'note\tPick DB\tdocs/vault/decisions/pick-db.md:10' ]] && ok=1
t 'query --layer business keeps note hits' '[[ $ok == 1 ]]'
q=$("$FEFO" graph --query Farm --repo api)
ok=0; [[ $(print -r -- "$q" | wc -l) == 4 ]] && ok=1
t 'query --repo matches sym id slug' '[[ $ok == 1 ]]'
q=$("$FEFO" graph --query Farm --repo app)
t 'query --repo excludes other sym slug' '[[ -z $q ]]'
q=$("$FEFO" graph --query 'Pick DB' --repo graphnotes)
ok=0; [[ $q == $'note\tPick DB\tdocs/vault/decisions/pick-db.md:10' ]] && ok=1
t 'query --repo matches note id slug' '[[ $ok == 1 ]]'
q=$("$FEFO" graph --query 'Pick DB' --repo api)
t 'query --repo excludes other note slug' '[[ -z $q ]]'
q=$("$FEFO" graph --query web --kind repo --repo web)
t 'query --repo matches repo id slug' '[[ $q == $'"'"'repo\tweb\t../repos/web:1'"'"' ]]'
q=$("$FEFO" graph --query 'Pick DB' --full)
first=${q%%$'\n'*}
EXP_Q_FULL=$'note:graphnotes:decisions/pick-db.md\tnote\tbusiness\tPick DB\tdocs/vault/decisions/pick-db.md\t10'
t 'query --full columns id/kind/layer/label/path/line' '[[ $first == "$EXP_Q_FULL" ]]'
q=$("$FEFO" graph --query 'Pick DB' --full --explain)
first=${q%%$'\n'*}
t 'query --full --explain appends tier cols' '[[ $first == "$EXP_Q_FULL"$'"'"'\t0\t6\tlabel-exact'"'"' ]]'
q=$("$FEFO" graph --query 'Pick DB' --json)
first=${q%%$'\n'*}
EXP_Q_JSON='{"id":"note:graphnotes:decisions/pick-db.md","kind":"note","layer":"business","label":"Pick DB","path":"docs/vault/decisions/pick-db.md","line":10}'
t 'query --json object fields' '[[ $first == "$EXP_Q_JSON" ]]'
q=$("$FEFO" graph --query 'Pick DB' --json --explain)
t 'query --json --explain adds tier fields' '[[ $q == *'"'"'"tier":0,"kind_order":6,"match":"label-exact"'"'"'* ]]'
q=$("$FEFO" graph --query Farm --json --kind symbol)
t 'query --json honours --kind' '[[ $q == *'"'"'"id":"sym:api:api/models.py#Farm"'"'"'* && $q != *'"'"'"kind":"model"'"'"'* ]]'

# ---------- stats ----------
s=$("$FEFO" graph --stats)
t 'stats text generated' '[[ $s == *"generated: 20"* ]]'
t 'stats text nodes' '[[ $s == *$'"'"'nodes: 31'"'"'* ]]'
t 'stats text refs' '[[ $s == *"refs: api=develop@abc1234"* ]]'
t 'stats text kind counts' '[[ $s == *"kind: commit=1 contract=2 model=1 module=2 note=16 oddity=1 repo=4 route=1 symbol=2 workspace=1"* ]]'
t 'stats text layer counts' '[[ $s == *"layer: business=21 code=10"* ]]'
t 'stats text repo counts' '[[ $s == *"repo: api=12 app=5 graphnotes=12 orch=1 web=1"* ]]'
s=$("$FEFO" graph --stats --json)
ok=0; [[ $s == *'"generated":"20'* ]] && ok=1
t 'stats json generated' '[[ $ok == 1 ]]'
ok=0; [[ $s == *'"nodes":31'* ]] && ok=1
t 'stats json nodes' '[[ $ok == 1 ]]'
ok=0; [[ $s == *'"refs":{"api":"develop@abc1234"}'* ]] && ok=1
t 'stats json refs' '[[ $ok == 1 ]]'
ok=0; [[ $s == *'"symbol":2'* ]] && ok=1
t 'stats json kind counts' '[[ $ok == 1 ]]'
ok=0; [[ $s == *'"business":21,"code":10'* ]] && ok=1
t 'stats json layer counts' '[[ $ok == 1 ]]'
ok=0; [[ $s == *'"graphnotes":12'* ]] && ok=1
t 'stats json repo counts' '[[ $ok == 1 ]]'
cd "$CAP"
s=$("$FEFO" graph --stats --json)
ok=0; [[ $s == *'"generated":null,"nodes":30'* ]] && ok=1
t 'stats json generated null without graph.json' '[[ $ok == 1 ]]'
printf '%s\n' "symbol"$'\t'"Say \"hi\""$'\t'"docs/vault/say-yes.md:7"$'\t'"sym:cap:say-yes.md#Say"$'\t'"code" >> "$CAP/docs/vault/graph.tsv"
q=$("$FEFO" graph --query Say --json)
ok=0; [[ $q == *'"label":"Say \"hi\""'* ]] && ok=1
t 'query --json escapes quotes in label' '[[ $ok == 1 ]]'

# ---------- stale warning: query + viewer ----------
cd "$WS"
"$FEFO" graph --query over >/dev/null 2>"$tmp/fresh.err"
t 'fresh graph: no stale warn on query' '[[ ! -s $tmp/fresh.err ]]'
touch -d '2030-01-01 00:00:00' "$WS/docs/vault/overview.md"
"$FEFO" graph --query over >/dev/null 2>"$tmp/stale.err"
t 'query warns when a business note is newer' 'grep -qF "! graph stale" "$tmp/stale.err"'
FEFO_NO_OPEN=1 "$FEFO" graph --out "$tmp/stale-view.html" >/dev/null 2>"$tmp/stalev.err"
t 'viewer warns when a business note is newer' 'grep -qF "! graph stale" "$tmp/stalev.err"'
touch -d '2000-01-01 00:00:00' "$WS/docs/vault/overview.md"
"$FEFO" graph --query over >/dev/null 2>"$tmp/fresh2.err"
t 'no stale warn after note older again' '[[ ! -s $tmp/fresh2.err ]]'
touch -d '2030-01-01 00:00:00' "$WS/docs/vault/api-vault/.stamp"
"$FEFO" graph --query over >/dev/null 2>"$tmp/stale2.err"
t 'query warns when a stamp is newer' 'grep -qF "! graph stale" "$tmp/stale2.err"'
touch -d '2000-01-01 00:00:00' "$WS/docs/vault/api-vault/.stamp"

# query time: synthetic tsv >= 25k lines and >= 4 MB (real graph is ~21.6k nodes / 4.3 MB)
PERF=$tmp/perfws
mkdir -p "$PERF/docs/vault" "$PERF/.fefo"
printf 'fefo 2\nworkspace Perf\nrepo web ../repos/web role=service stack=generic vault=on\n' > "$PERF/.fefo/workspace.zsh"
: > "$PERF/docs/vault/graph.tsv"
pad=/very/deep/generated/vault/path/with/lots/of/segments/to/make/the/line/long/
lines=()
for i in {1..30000}; do
  lines+=("note"$'\t'"Node $i"$'\t'"docs/vault${pad}n$i.md:1"$'\t'"note:perf:n$i.md"$'\t'"business")
done
print -rl -- "${lines[@]}" > "$PERF/docs/vault/graph.tsv"
psize=$(command stat -c %s "$PERF/docs/vault/graph.tsv" 2>/dev/null || command stat -f %z "$PERF/docs/vault/graph.tsv")
print "INFO perf tsv: $(grep -c . "$PERF/docs/vault/graph.tsv") lines, $(( psize / 1024 / 1024 )) MB"
t 'perf tsv >= 25k lines' '[[ $(grep -c . "$PERF/docs/vault/graph.tsv") -ge 25000 ]]'
t 'perf tsv >= 4 MB' '[[ $psize -ge 4194304 ]]'
cd "$PERF"
qms=99999
for i in 1 2 3; do
  start=$EPOCHREALTIME
  "$FEFO" graph --query 'Node 29999' >/dev/null
  end=$EPOCHREALTIME
  (( t = (end - start) * 1000 ))
  (( t < qms )) && qms=$t
done
print "INFO query on 30k lines / 4 MB tsv (best of 3): ${qms%.*} ms"
t 'query 30k/4MB under 0.3 s' '(( qms < 300 ))'
t 'query no match rc 0' '"$FEFO" graph --query zzz-no-such-term >/dev/null 2>&1'

# build time: 600 notes, 4.2k links
BLD=$tmp/bldws
mkdir -p "$BLD/docs/vault" "$BLD/.fefo"
printf 'fefo 2\nworkspace Build\nrepo web ../repos/web role=service stack=generic vault=on\n' > "$BLD/.fefo/workspace.zsh"
for i in {0..599}; do
  printf '%s\n' "---" "title: Note $i" "---" "# Note $i" "" "See [[note$(( (i + 1) % 600 ))]], [[note$(( (i + 7) % 600 ))]], [[note$(( (i + 13) % 600 ))]], [[note$(( (i + 29) % 600 ))]], [[note$(( (i + 53) % 600 ))]], [[note$(( (i + 97) % 600 ))]], [[note$(( (i + 151) % 600 ))]]." > "$BLD/docs/vault/note$i.md"
done
cd "$BLD"
start=$EPOCHREALTIME
"$FEFO" graph --out "$tmp/build.html" >/dev/null 2>&1
end=$EPOCHREALTIME
(( bms = (end - start) * 1000 ))
print "INFO build 600 notes/4.2k links: ${bms%.*} ms"
t 'build 600 notes under 15 s' '(( bms < 15000 ))'
t 'build resolved links' '[[ $(grep -o "\"kind\":\"links\"" "$BLD/docs/vault/graph.json" | wc -l) -ge 4000 ]]'
t 'build ids agree' '[[ $(grep -c . "$BLD/docs/vault/graph.tsv") == $(grep -o "\"id\":\"" "$BLD/docs/vault/graph.json" | wc -l) ]]'

# ---------- viewer ----------
t 'html has graph data' 'grep -qF "\"id\":\"note:graphnotes:decisions/pick-db.md\"" "$HTML"'
t 'html has search box' 'grep -qF "id=\"q\"" "$HTML"'
t 'html has layer toggle' 'grep -qF "layerOn" "$HTML" && grep -qF "business" "$HTML" && grep -qF "code" "$HTML"'
t 'html has kind filters' 'for k in workspace repo module note contract symbol route model commit; do grep -qF "$k" "$HTML" || return 1; done'
t 'html has cap notice' 'grep -qF "refine filters" "$HTML"'
t 'html has fit control' 'grep -qF "id=\"fit\"" "$HTML" && grep -qF "function fitView" "$HTML"'
t 'html refits unless user moved' 'grep -qF "userMoved" "$HTML" && grep -qF "function refit(){if(!userMoved)fitView();}" "$HTML"'
t 'html labels default kinds' 'grep -qF "LABEL_KINDS=new Set(" "$HTML"'
t 'html unknown kind fallback color' 'grep -qF "colorOf" "$HTML" && grep -qF "EXTRA_COLORS" "$HTML"'
t 'html unknown kinds listed' 'grep -qF "BASE_KINDS.concat(PRESENT" "$HTML" && grep -qF "\"kind\":\"oddity\"" "$HTML"'
t 'html type quote escaped' 'grep -qF -- "$EXP_BADTYPE" "$HTML"'
t 'html highlights about edges' 'grep -qF "kind==='"'"'about'"'"'" "$HTML"'
t 'html has no old kinds' '! grep -qE "\"(location|heading|tag|concept|file)\"" "$HTML"'

# ---------- viewer: cache page, opener, no server ----------
SHIMBIN=$tmp/shim
mkdir -p "$SHIMBIN"
for o in open xdg-open wslview cmd.exe; do
  printf '#!/bin/sh\necho "$*" > "%s"\n' "$tmp/opened" > "$SHIMBIN/$o"
  chmod +x "$SHIMBIN/$o"
done
: > "$tmp/opened"
cd "$WS"
FEFO_NO_OPEN=1 "$FEFO" graph >"$tmp/view.log" 2>&1; rc=$?
t 'graph no-open rc 0' '[[ $rc == 0 ]]'
t 'graph writes cache page' '[[ -n $(find "$XDG_CACHE_HOME/fefo" -name know-graph.html) ]]'
t 'graph prints page path' 'grep -q "know-graph.html" "$tmp/view.log" && ! grep -q "http://" "$tmp/view.log"'
PATH="$SHIMBIN:$PATH" "$FEFO" graph >/dev/null 2>&1; rc=$?
for i in {1..40}; do [[ -s "$tmp/opened" ]] && break; sleep 0.05; done
t 'graph opens the cached file' '[[ $rc == 0 ]] && grep -q "know-graph.html" "$tmp/opened"'
t 'graph opens a file not a url' '! grep -q "http" "$tmp/opened"'
: > "$tmp/opened"
PATH="$SHIMBIN:$PATH" "$FEFO" graph --out "$tmp/nofollow.html" >/dev/null 2>&1
sleep 0.2
t 'graph --out writes without opening' '[[ -f $tmp/nofollow.html && ! -s $tmp/opened ]]'
: > "$tmp/opened"
FEFO_NO_OPEN=1 PATH="$SHIMBIN:$PATH" "$FEFO" graph >/dev/null 2>&1
sleep 0.2
t 'FEFO_NO_OPEN skips the opener' '! [[ -s $tmp/opened ]]'

# flags: missing values, removed flags and failed writes
cd "$WS"
"$FEFO" graph --out >/dev/null 2>"$tmp/out.err"; rc=$?
t 'graph --out without value rc 2' '[[ $rc == 2 ]]'
t 'graph --out without value message' 'grep -qF -- "--out needs" "$tmp/out.err" && ! grep -qF "parameter not set" "$tmp/out.err"'
"$FEFO" graph --port 1234 >/dev/null 2>"$tmp/port.err"; rc=$?
t 'graph --port removed rc 2' '[[ $rc == 2 ]]'
t 'graph --port removed message' 'grep -qF -- "gone" "$tmp/port.err"'
"$FEFO" graph --open >/dev/null 2>"$tmp/open.err"; rc=$?
t 'graph --open removed rc 2' '[[ $rc == 2 ]]'
: > "$tmp/notadir"
"$FEFO" graph --out "$tmp/notadir/x.html" >/dev/null 2>&1; rc=$?
t 'graph --out write failure rc 1' '[[ $rc == 1 ]]'

# ---------- integ: parent= edges need manifest-core ----------
PWS=$tmp/pws
mkdir -p "$PWS/.fefo" "$PWS/docs/vault" "$REPOS/api/app/docs/vault" "$REPOS/solo"
cat > "$PWS/.fefo/workspace.zsh" <<'EOF'
fefo 2
workspace Nested
subagents cheap
fallback auto
repo API ../repos/api role=service stack=generic vault=on
repo App ../repos/api/app role=service stack=generic vault=on parent=API
repo Solo ../repos/solo role=service stack=generic vault=on
EOF
printf '%s\n' '# App note' > "$REPOS/api/app/docs/vault/readme.md"
printf '%s\n' '# Solo' '' 'Root repo, no vault.' > "$REPOS/solo/README.md"
cd "$PWS"
if "$FEFO" graph --out "$tmp/parent.html" >/dev/null 2>"$tmp/parent.err" && [[ -f $PWS/docs/vault/graph.json ]]; then
  pj=$(<"$PWS/docs/vault/graph.json")
  t 'parent edge contains' 'grep -qF "{\"s\":\"repo:api\",\"t\":\"repo:app\",\"kind\":\"contains\"}" "$PWS/docs/vault/graph.json"'
  t 'root repo under ws' 'grep -qF "{\"s\":\"ws:nested\",\"t\":\"repo:solo\",\"kind\":\"contains\"}" "$PWS/docs/vault/graph.json"'
  t 'child repo not under ws' '! grep -qF "{\"s\":\"ws:nested\",\"t\":\"repo:app\",\"kind\":\"contains\"}" "$PWS/docs/vault/graph.json"'
  t 'child with notes+parent is business (every repo is)' 'grep -qF "\"id\":\"repo:app\",\"kind\":\"repo\",\"layer\":\"business\"" "$PWS/docs/vault/graph.json"'
else
  skip 'parent= edges (manifest parser lacks parent)'
fi

print -r -- "== RESULT: PASS=$PASS FAIL=$FAIL SKIP=$SKIP"
(( FAIL == 0 )) || exit 1
exit 0
