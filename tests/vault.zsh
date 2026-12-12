#!/usr/bin/env zsh
# tests/vault.zsh — code vaults: ref resolution, build from a tracked sha, notes + graph.tsv records
emulate -L zsh
setopt local_options extended_glob no_unset pipe_fail

FEFO_ROOT=${0:A:h:h}
export FEFO_HOME=$FEFO_ROOT
FEFO=$FEFO_ROOT/bin/fefo
PASS=0
FAIL=0

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

HOME=$tmp/home; mkdir -p "$HOME/.config" "$HOME/.cache"
export HOME
export XDG_CONFIG_HOME=$HOME/.config
export XDG_CACHE_HOME=$HOME/.cache
export FEFO_YES=1
export FEFO_SKIP_UPDATE_CHECK=1
export PATH=$FEFO_ROOT/bin:$PATH
git config --global user.email t@t
git config --global user.name t
git config --global init.defaultBranch main

t() {  # t NAME CONDITION...
  local name=$1; shift
  if eval "$*"; then ((PASS++)); print "PASS $name"
  else ((FAIL++)); print "FAIL $name" >&2
  fi
}

has() {  # has LINE FILE
  local l
  while IFS= read -r l; do
    [[ $l == $1 ]] && return 0
  done < "$2"
  return 1
}

tsv_shape() {  # every line is N (7 fields) or E (4 fields)
  local l; local -a f
  while IFS= read -r l; do
    [[ -n $l ]] || continue
    f=(); IFS=$'\t' read -r -A f <<< "$l"
    case ${f[1]} in
      N) (( ${#f} == 7 )) || return 1 ;;
      E) (( ${#f} == 4 )) || return 1 ;;
      *) return 1 ;;
    esac
  done < "$1"
  return 0
}

tsv_layers() {  # every N record is layer=code
  local l; local -a f
  while IFS= read -r l; do
    [[ $l == N* ]] || continue
    f=(); IFS=$'\t' read -r -A f <<< "$l"
    [[ ${f[4]} == code ]] || return 1
  done < "$1"
  return 0
}

mkmanifest() {  # mkmanifest WS "repo lines..."
  local ws=$1
  mkdir -p "$ws/.fefo"
  print -r -- 'fefo 2' 'workspace testws' 'subagents cheap' > "$ws/.fefo/workspace.zsh"
  shift
  local l
  for l in "$@"; do print -r -- "$l" >> "$ws/.fefo/workspace.zsh"; done
}

mkbare() {  # mkbare BARE BRANCH → seed path on stdout
  local bare=$1 br=$2 seed
  seed=$(mktemp -d "$tmp/seed.XXXXXX")
  git init -q --bare "$bare"
  git -C "$bare" symbolic-ref HEAD "refs/heads/$br"
  mkdir -p "$seed"
  git -C "$seed" init -q
  git -C "$seed" checkout -q -b "$br"
  print -r -- "$seed"
}
# ========== 1. default ref: origin/develop, build from sha ==========
BARE=$tmp/origin.git
SEED=$(mkbare "$BARE" develop)

mkdir -p "$SEED/app1" "$SEED/app2" "$SEED/api" "$SEED/a/b/c"
print -r -- '#!/usr/bin/env python' > "$SEED/manage.py"
: > "$SEED/app1/__init__.py"
cat > "$SEED/app1/apps.py" <<'EOF'
from django.apps import AppConfig


class App1Config(AppConfig):
    name = 'app1'
    verbose_name = "First App"
EOF
cat > "$SEED/app1/models.py" <<'EOF'
from django.db import models


class Author(models.Model):
    name = models.CharField(max_length=100)
EOF
cat > "$SEED/app1/views.py" <<'EOF'
from django.http import JsonResponse
from .models import Author


def author_list(request):
    return JsonResponse({'n': Author.objects.count()})
EOF
cat > "$SEED/app1/urls.py" <<'EOF'
from django.urls import path
from . import views

urlpatterns = [
    path('authors/', views.author_list, name='author-list'),
    path('authors/', views.author_list, name='author-list-dup'),
]
EOF
cat > "$SEED/app1/services.py" <<'EOF'
from app2.models import Item


def sync_item():
    return Item.objects.count()
EOF
cat > "$SEED/app1/serializers.py" <<'EOF'
from rest_framework import serializers
from .models import Author


class AuthorSerializer(serializers.ModelSerializer):
    class Meta:
        model = Author


class AuthorViewSet(viewsets.ModelViewSet):
    pass


class AuthorForm(forms.ModelForm):
    class Meta:
        model = Author
EOF
print -r -- 'def test_x():\n    pass' > "$SEED/app1/tests.py"
mkdir -p "$SEED/app1/migrations"
print -r -- 'x = 1' > "$SEED/app1/migrations/0001_initial.py"
: > "$SEED/app2/__init__.py"
cat > "$SEED/app2/apps.py" <<'EOF'
from django.apps import AppConfig


class App2Config(AppConfig):
    name = 'app2'
    verbose_name = 'Second App'
EOF
cat > "$SEED/app2/models.py" <<'EOF'
from django.db import models


class Item(models.Model):
    name = models.CharField(max_length=100)
EOF
cat > "$SEED/app2/api.py" <<'EOF'
from fastapi import FastAPI

app = FastAPI()


@app.get("/items/{id}")
def get_item(id):
    return id
EOF
cat > "$SEED/app2/web.js" <<'EOF'
import express from 'express'
const router = express.Router()

export function createItem(req, res) {
  res.json({})
}

router.post('/items', createItem)
EOF
print -r -- 'openapi: 3.0.0' > "$SEED/openapi.yaml"
print -r -- 'type: object' > "$SEED/api/schema.yaml"
print -r -- 'deep: skipped' > "$SEED/a/b/c/schema.yaml"
print -r -- 'export default {}' > "$SEED/openapi-ts.config.ts"
git -C "$SEED" add -A
git -C "$SEED" commit -qm init
git -C "$SEED" remote add origin "$BARE"
git -C "$SEED" push -q origin develop

WS=$tmp/ws; mkdir -p "$WS"
git clone -q "$BARE" "$WS/myapp"
REPO=$WS/myapp
mkmanifest "$WS" 'repo myapp myapp role=service stack=python vault=on'

# working tree on another branch: local commit + uncommitted + untracked work
git -C "$REPO" checkout -q -b feature
printf '\n\nclass LocalCommitted(models.Model):\n    pass\n' >> "$REPO/app1/models.py"
git -C "$REPO" add -A
git -C "$REPO" commit -qm 'local only'
printf '\n\nclass LocalOnly(models.Model):\n    pass\n' >> "$REPO/app1/models.py"
printf 'class Untracked:\n    pass\n' > "$REPO/app1/extra.py"

sha=$(git -C "$REPO" rev-parse origin/develop)
sha7=${sha[1,7]}
status_before=$(git -C "$REPO" status --porcelain)
cksum_before=$(cksum "$REPO/.git/index")
wt_before=$(git -C "$REPO" worktree list --porcelain)

cd "$WS"
vout=$("$FEFO" vault 2>&1); vrc=$?

status_after=$(git -C "$REPO" status --porcelain)
cksum_after=$(cksum "$REPO/.git/index")
wt_after=$(git -C "$REPO" worktree list --porcelain)

OUT=$WS/docs/vault/myapp-vault
IDX=$OUT/00-INDEX.md
A1=$OUT/modules/app1.md
A2=$OUT/modules/app2.md
TSV=$OUT/graph.tsv

t 'vault rc 0' '(( vrc == 0 ))'
t 'vault prints modules+seconds' '[[ $vout == *"fefo: vault myapp ("*"modules, "*"s)"* ]]'
t 'repo status untouched' '[[ $status_after == $status_before ]]'
t 'git index untouched' '[[ $cksum_after == $cksum_before ]]'
t 'worktree list untouched' '[[ $wt_after == $wt_before ]]'
t '07 stamp ref+sha' '[[ $(<$OUT/.stamp) == "origin/develop $sha" ]]'
t '00-INDEX header' '[[ $(head -1 "$IDX") == "# myapp — code vault" ]]'
t '00-INDEX ref line' 'grep -q "^repo myapp · stack python · ref origin/develop @ $sha7 · generated by fefo vault$" "$IDX"'
t 'modules app1/app2 notes' '[[ -f $A1 && -f $A2 ]]'
t 'index 2 module rows' '[[ $(grep -c "^| app" "$IDX") == 2 ]]'
t 'index app1 files+role' 'grep -q "^| app1 | First App | 7 | \[\[modules/app1\]\] |$" "$IDX"'
t 'index entry points' 'grep -q "^- myapp/app1/urls.py$" "$IDX"'
t 'how to use 4 lines' '[[ $(awk "/## How to use/{f=1;next} f&&NF{n++} END{print n}" "$IDX") == 4 ]]'
t 'usages scoped grep' 'grep -q "git -C myapp grep -n" "$IDX"'

t 'app1 def model path:line' 'grep -q "^myapp/app1/models.py — Author:4$" "$A1"'
t 'app1 files prefixed' 'grep -q "^myapp/app1/models.py$" "$A1"'
t 'app1 def view path:line' 'grep -q "^myapp/app1/views.py — author_list:5$" "$A1"'
t 'app1 def service path:line' 'grep -q "^myapp/app1/services.py — sync_item:4$" "$A1"'
t 'app1 django route' 'grep -q "^- authors/ → views.author_list$" "$A1"'
t 'app1 model note' 'grep -q "^- Author (myapp/app1/models.py:4)$" "$A1"'
t 'app1 serializer defs' 'grep -q "^myapp/app1/serializers.py — AuthorSerializer:5, AuthorViewSet:10, AuthorForm:14$" "$A1"'
t 'app1 serializer not a model' '! grep -q "^- AuthorSerializer (" "$A1"'
t 'app2 model note' 'grep -q "^- Item (myapp/app2/models.py:4)$" "$A2"'
t 'app2 fastapi route' 'grep -q "^- GET /items/{id} → get_item$" "$A2"'
t 'app2 express route' 'grep -q "^- POST /items → createItem$" "$A2"'
t 'app2 express export def' 'grep -q "^myapp/app2/web.js — createItem:4$" "$A2"'
t 'app1 imports from app2' 'grep -q "\[\[modules/app2\]\]" "$A1"'
t 'app2 imported by app1' 'grep -q "\[\[modules/app1\]\]" "$A2"'
t 'app2 used by Item' 'grep -q "Item → myapp/app1/services.py" "$A2"'
t 'app1 used by Author' 'grep -q "Author → myapp/app1/serializers.py, myapp/app1/views.py" "$A1"'
t 'local commit not in vault' '! grep -q LocalCommitted "$OUT"/modules/*.md'
t 'uncommitted change not in vault' '! grep -q LocalOnly "$OUT"/modules/*.md'
t 'untracked file not in vault' '! grep -q Untracked "$OUT"/modules/*.md'
t 'tests.py skipped' '! grep -q "tests.py" "$OUT"/modules/*.md'
t 'migrations skipped' '! grep -q "migrations" "$OUT"/modules/*.md'
t 'recent commit line' 'grep -qE "^- [0-9a-f]+ [0-9-]+ init — app1\([0-9]+\), app2\([0-9]+\)$" "$OUT/recent.md"'

# graph.tsv (§6)
exp=$'N\trepo:myapp\trepo\tcode\tmyapp\tmyapp\t1'
t 'tsv repo node' 'has "$exp" "$TSV"'
exp=$'N\tmod:myapp:app1\tmodule\tcode\tapp1\tdocs/vault/myapp-vault/modules/app1.md\t1'
t 'tsv module node' 'has "$exp" "$TSV"'
exp=$'N\tmodel:myapp:app1/models.py#Author\tmodel\tcode\tAuthor\tmyapp/app1/models.py\t4'
t 'tsv model node' 'has "$exp" "$TSV"'
exp=$'N\tsym:myapp:app1/views.py#author_list\tsymbol\tcode\tauthor_list\tmyapp/app1/views.py\t5'
t 'tsv symbol node' 'has "$exp" "$TSV"'
exp=$'N\tsym:myapp:app1/serializers.py#AuthorSerializer\tsymbol\tcode\tAuthorSerializer\tmyapp/app1/serializers.py\t5'
t 'tsv serializer is symbol' 'has "$exp" "$TSV"'
exp=$'N\tsym:myapp:app1/serializers.py#AuthorViewSet\tsymbol\tcode\tAuthorViewSet\tmyapp/app1/serializers.py\t10'
t 'tsv viewset is symbol' 'has "$exp" "$TSV"'
exp=$'N\tsym:myapp:app1/serializers.py#AuthorForm\tsymbol\tcode\tAuthorForm\tmyapp/app1/serializers.py\t14'
t 'tsv modelform is symbol' 'has "$exp" "$TSV"'
t 'tsv no false models' '! grep -q "model:myapp:app1/serializers.py" "$TSV"'
symkind=$'\tsym\t'
t 'tsv kind is symbol not sym' '! grep -qF -- "$symkind" "$TSV"'
exp=$'N\troute:myapp:app1/urls.py#authors/\troute\tcode\tauthors/\tmyapp/app1/urls.py\t5'
t 'tsv django route node' 'has "$exp" "$TSV"'
rid=$'N\troute:myapp:app1/urls.py#authors/\t'
t 'tsv duplicate route id collapsed' '[[ $(grep -cF -- "$rid" "$TSV") == 1 ]]'
exp=$'N\troute:myapp:app2/api.py#GET /items/{id}\troute\tcode\tGET /items/{id}\tmyapp/app2/api.py\t6'
t 'tsv fastapi route node' 'has "$exp" "$TSV"'
exp=$'N\tcontract:myapp:openapi.yaml\tcontract\tcode\topenapi.yaml\tmyapp/openapi.yaml\t1'
t 'tsv contract node' 'has "$exp" "$TSV"'
exp=$'N\tcontract:myapp:api/schema.yaml\tcontract\tcode\tapi/schema.yaml\tmyapp/api/schema.yaml\t1'
t 'tsv nested contract node' 'has "$exp" "$TSV"'
t 'deep schema not a contract' '! grep -q "a/b/c/schema.yaml" "$TSV"'
exp=$'N\tcontract:myapp:openapi-ts.config.ts\tcontract\tcode\topenapi-ts.config.ts\tmyapp/openapi-ts.config.ts\t1'
t 'tsv openapi-ts contract node' 'has "$exp" "$TSV"'
exp=$'N\tcommit:myapp:'"$sha7"$'\tcommit\tcode\t'"$sha7 init"$'\tdocs/vault/myapp-vault/recent.md\t1'
t 'tsv commit node' 'has "$exp" "$TSV"'
exp=$'E\trepo:myapp\tmod:myapp:app1\tcontains'
t 'tsv repo→mod contains' 'has "$exp" "$TSV"'
exp=$'E\tmod:myapp:app1\tmodel:myapp:app1/models.py#Author\tcontains'
t 'tsv mod→model contains' 'has "$exp" "$TSV"'
exp=$'E\tmod:myapp:app1\tmod:myapp:app2\timports'
t 'tsv mod→mod imports' 'has "$exp" "$TSV"'
exp=$'E\trepo:myapp\tcontract:myapp:openapi.yaml\tcontains'
t 'tsv repo→contract contains' 'has "$exp" "$TSV"'
exp=$'E\tcommit:myapp:'"$sha7"$'\tmod:myapp:app1\ttouches'
t 'tsv commit→mod touches' 'has "$exp" "$TSV"'
t 'tsv shape N7/E4' 'tsv_shape "$TSV"'
t 'tsv layer=code' 'tsv_layers "$TSV"'
t '.gitignore has vault ignores' 'grep -Fxq "/docs/vault/*-vault/" "$WS/.gitignore"'

# ========== 2. --changed, --fetch, lock ==========
cout=$("$FEFO" vault --changed 2>&1)
t '07 --changed unchanged' '[[ $cout == *"fefo: vault myapp unchanged"* ]]'

printf '\n\nclass Extra(models.Model):\n    pass\n' >> "$SEED/app2/models.py"
git -C "$SEED" add -A
git -C "$SEED" commit -qm 'add Extra'
git -C "$SEED" push -q origin develop
newsha=$(git -C "$SEED" rev-parse develop)

cout2=$("$FEFO" vault --changed 2>&1)
t '07 --changed stale remote ref: unchanged' '[[ $cout2 == *unchanged* ]]'
fout=$("$FEFO" vault --fetch --changed 2>&1)
t '07 --fetch rebuilds' '[[ $fout == *"fefo: vault myapp ("* ]]'
t '--fetch new model present' 'grep -q "^- Extra (myapp/app2/models.py:" "$A2"'
t '07 --fetch stamp moved' '[[ $(<$OUT/.stamp) == "origin/develop $newsha" ]]'

# write failures never advance the stamp (review #5)
printf '\n\nclass Later(models.Model):\n    pass\n' >> "$SEED/app2/models.py"
git -C "$SEED" commit -qam 'add Later'
git -C "$SEED" push -q origin develop
later=$(git -C "$SEED" rev-parse develop)
stamp_before=$(<$OUT/.stamp)
chmod 500 "$OUT"
wout=$("$FEFO" vault --fetch --force 2>&1); wrc=$?
chmod 755 "$OUT"
t 'failed write: rc 0' '(( wrc == 0 ))'
t 'failed write: warned' '[[ $wout == *"write failed"* ]]'
t 'failed write: stamp kept' '[[ $(<$OUT/.stamp) == $stamp_before ]]'
rout=$("$FEFO" vault --changed 2>&1)
t 'failed write: recovers next run' '[[ $rout == *"fefo: vault myapp ("* ]]'
t 'failed write: stamp advances after recovery' '[[ $(<$OUT/.stamp) == "origin/develop $later" ]]'
t 'failed write: recovered note has Later' 'grep -q "^- Later (myapp/app2/models.py:" "$A2"'

f1=$(stat -c %Y "$A1" 2>/dev/null || stat -f %m "$A1")
sleep 1
"$FEFO" vault --force >/dev/null 2>&1
f2=$(stat -c %Y "$A1" 2>/dev/null || stat -f %m "$A1")
t 'unchanged note not rewritten' '[[ $f1 == $f2 ]]'

mkdir -p "$WS/.fefo/.vault.lock"
lockout=$("$FEFO" vault --force 2>&1); lrc=$?
t 'lock busy message' '[[ $lockout == *"fefo: vault busy"* ]]'
t 'lock busy rc 0' '(( lrc == 0 ))'
t 'lock busy no build' '[[ $lockout != *"fefo: vault myapp ("* ]]'
t 'fresh lock kept' '[[ -d $WS/.fefo/.vault.lock ]]'
touch -d '2 hours ago' "$WS/.fefo/.vault.lock"
sout=$("$FEFO" vault --force 2>&1)
t 'stale lock taken over' '[[ $sout == *"fefo: vault myapp ("* ]]'
t 'stale lock removed after run' '[[ ! -d $WS/.fefo/.vault.lock ]]'

cp "$WS/.fefo/workspace.zsh" "$tmp/ws.bak"
if sed --version >/dev/null 2>&1; then sed -i 's/vault=on/vault=off/' "$WS/.fefo/workspace.zsh"; else sed -i '' 's/vault=on/vault=off/' "$WS/.fefo/workspace.zsh"; fi
poff=$("$FEFO" vault --force 2>&1)
t 'per-repo vault=off skips' '[[ $poff != *"fefo: vault myapp ("* ]]'
cp "$tmp/ws.bak" "$WS/.fefo/workspace.zsh"

# ========== 3. ref fallback chain ==========
W2=$tmp/w2; mkdir -p "$W2"
B2=$tmp/trunk.git
S2=$(mkbare "$B2" trunk)
print -r -- 'def hello():' '    pass' > "$S2/a.py"
git -C "$S2" add -A; git -C "$S2" commit -qm init
git -C "$S2" remote add origin "$B2"; git -C "$S2" push -q origin trunk
git clone -q "$B2" "$W2/withhead"

B3=$tmp/main.git
S3=$(mkbare "$B3" main)
print -r -- 'def hello():' '    pass' > "$S3/a.py"
git -C "$S3" add -A; git -C "$S3" commit -qm init
git -C "$S3" remote add origin "$B3"; git -C "$S3" push -q origin main
git clone -q "$B3" "$W2/withmain"
git -C "$W2/withmain" symbolic-ref --delete refs/remotes/origin/HEAD

B4=$tmp/master.git
S4=$(mkbare "$B4" master)
print -r -- 'def hello():' '    pass' > "$S4/a.py"
git -C "$S4" add -A; git -C "$S4" commit -qm init
git -C "$S4" remote add origin "$B4"; git -C "$S4" push -q origin master
git clone -q "$B4" "$W2/withmaster"
git -C "$W2/withmaster" symbolic-ref --delete refs/remotes/origin/HEAD

mkdir -p "$W2/localonly"
git -C "$W2/localonly" init -q
git -C "$W2/localonly" checkout -q -b main
print -r -- 'def hello():' '    pass' > "$W2/localonly/a.py"
git -C "$W2/localonly" add -A; git -C "$W2/localonly" commit -qm init
locsha=$(git -C "$W2/localonly" rev-parse HEAD)

git clone -q "$B3" "$W2/broken"
git -C "$W2/broken" remote set-url origin "$tmp/no-such-origin.git"

mkmanifest "$W2" \
  'repo withhead withhead role=service stack=python vault=on' \
  'repo withmain withmain role=service stack=python vault=on' \
  'repo withmaster withmaster role=service stack=python vault=on' \
  'repo localonly localonly role=service stack=python vault=on' \
  'repo broken broken role=service stack=python vault=on'

cd "$W2"
"$FEFO" vault --force >/dev/null 2>&1
t 'origin/HEAD resolves symbolic' '[[ $(<$W2/docs/vault/withhead-vault/.stamp) == "origin/trunk $(git -C "$W2/withhead" rev-parse origin/trunk)" ]]'
t 'fallback origin/main' '[[ $(<$W2/docs/vault/withmain-vault/.stamp) == "origin/main $(git -C "$W2/withmain" rev-parse origin/main)" ]]'
t 'fallback origin/master' '[[ $(<$W2/docs/vault/withmaster-vault/.stamp) == "origin/master $(git -C "$W2/withmaster" rev-parse origin/master)" ]]'
t 'fallback HEAD (no remote)' '[[ $(<$W2/docs/vault/localonly-vault/.stamp) == "HEAD $locsha" ]]'

bout=$("$FEFO" vault --fetch --force broken 2>&1); brc=$?
t 'fetch failure warns' '[[ $bout == *"fefo: warning: fetch broken failed"* ]]'
t 'fetch failure still builds' '[[ $bout == *"fefo: vault broken ("* ]]'
t 'fetch failure rc 0' '(( brc == 0 ))'

# integ: ref= override (manifest-core FEFO_R_REF)
B5=$tmp/ref.git
S5=$(mkbare "$B5" develop)
print -r -- 'def hello():' '    pass' > "$S5/a.py"
git -C "$S5" add -A; git -C "$S5" commit -qm init
git -C "$S5" checkout -q -b master
print -r -- 'def hello():' '    return 1' > "$S5/a.py"
git -C "$S5" add -A; git -C "$S5" commit -qm 'master only'
git -C "$S5" checkout -q develop
git -C "$S5" remote add origin "$B5"
git -C "$S5" push -q origin develop master
git clone -q "$B5" "$W2/refrepo"
refmaster=$(git -C "$W2/refrepo" rev-parse origin/master)
cp "$W2/.fefo/workspace.zsh" "$tmp/w2.bak"
print -r -- 'repo refrepo refrepo role=service stack=python vault=on ref=master' >> "$W2/.fefo/workspace.zsh"
rout=$("$FEFO" vault --force refrepo 2>&1); rrc=$?
if [[ $rout == *"unknown repo attr"* || $rout == *"bad repo attr"* ]]; then
  print "SKIP integ: ref= override (manifest lacks ref attr)"
else
  t 'integ ref= override wins' '[[ $(<$W2/docs/vault/refrepo-vault/.stamp) == "origin/master $refmaster" ]]'
  t 'integ ref= override rc 0' '(( rrc == 0 ))'
fi
cp "$tmp/w2.bak" "$W2/.fefo/workspace.zsh"

# ========== 4. nested repo path rendering ==========
W3=$tmp/w3; mkdir -p "$W3" "$tmp/origin/app/lib"
git -C "$tmp/origin/app" init -q
git -C "$tmp/origin/app" checkout -q -b main
print -r -- 'def hello():' '    pass' > "$tmp/origin/app/lib/x.py"
git -C "$tmp/origin/app" add -A; git -C "$tmp/origin/app" commit -qm init
mkmanifest "$W3" 'repo app ../origin/app role=service stack=python vault=on'
cd "$W3"
"$FEFO" vault --force >/dev/null 2>&1
N3=$W3/docs/vault/app-vault/modules/lib.md
t 'nested repo note path' 'grep -q "^\.\./origin/app/lib/x.py — hello:1$" "$N3"'
t 'nested repo records path' 'has $'"'"'N\tsym:app:lib/x.py#hello\tsymbol\tcode\thello\t../origin/app/lib/x.py\t1'"'"' "$W3/docs/vault/app-vault/graph.tsv"'

# ========== 4b. coarse modules for a single-root layout ==========
W4=$tmp/w4; mkdir -p "$W4"
mkdir -p "$W4/webrepo/src/services" "$W4/webrepo/src/components"
print -r -- 'def boot():' '    pass' > "$W4/webrepo/src/main.py"
print -r -- 'def svc_a():' '    pass' > "$W4/webrepo/src/services/a.py"
print -r -- 'def svc_b():' '    pass' > "$W4/webrepo/src/services/b.py"
print -r -- 'export function X() {' '}' > "$W4/webrepo/src/components/x.ts"
print -r -- 'export function Y() {' '}' > "$W4/webrepo/src/components/y.ts"
git -C "$W4/webrepo" init -q
git -C "$W4/webrepo" checkout -q -b main
git -C "$W4/webrepo" add -A; git -C "$W4/webrepo" commit -qm init

mkdir -p "$W4/splitrepo/api" "$W4/splitrepo/web"
print -r -- 'def api():' '    pass' > "$W4/splitrepo/api/a.py"
print -r -- 'def web():' '    pass' > "$W4/splitrepo/web/b.py"
git -C "$W4/splitrepo" init -q
git -C "$W4/splitrepo" checkout -q -b main
git -C "$W4/splitrepo" add -A; git -C "$W4/splitrepo" commit -qm init

mkdir -p "$W4/onechild/src/only"
print -r -- 'def boot():' '    pass' > "$W4/onechild/src/main.py"
print -r -- 'export function A() {' '}' > "$W4/onechild/src/only/x.ts"
git -C "$W4/onechild" init -q
git -C "$W4/onechild" checkout -q -b main
git -C "$W4/onechild" add -A; git -C "$W4/onechild" commit -qm init

mkmanifest "$W4" \
  'repo webrepo webrepo role=service stack=python vault=on' \
  'repo splitrepo splitrepo role=service stack=python vault=on' \
  'repo onechild onechild role=service stack=python vault=on'
cd "$W4"
"$FEFO" vault --force >/dev/null 2>&1
WB=$W4/docs/vault/webrepo-vault
t 'coarse: top module note' '[[ -f $WB/modules/src.md ]]'
t 'coarse: child module notes' '[[ -f $WB/modules/src/services.md && -f $WB/modules/src/components.md ]]'
t 'coarse: direct file in top module' 'grep -q "^webrepo/src/main.py$" "$WB/modules/src.md"'
t 'coarse: child file not in top module' '! grep -q "src/services/a.py" "$WB/modules/src.md"'
t 'coarse: child file in child module' 'grep -q "^webrepo/src/services/a.py$" "$WB/modules/src/services.md"'
t 'coarse: child def path:line' 'grep -q "^webrepo/src/services/a.py — svc_a:1$" "$WB/modules/src/services.md"'
exp=$'N\tmod:webrepo:src/services\tmodule\tcode\tsrc/services\tdocs/vault/webrepo-vault/modules/src/services.md\t1'
t 'coarse: child module record' 'has "$exp" "$WB/graph.tsv"'
exp=$'N\tsym:webrepo:src/services/a.py#svc_a\tsymbol\tcode\tsvc_a\twebrepo/src/services/a.py\t1'
t 'coarse: child symbol record' 'has "$exp" "$WB/graph.tsv"'
SM=$W4/docs/vault/splitrepo-vault
t 'no coarse on split tops' '[[ -f $SM/modules/api.md && -f $SM/modules/web.md ]]'
t 'no coarse: no nested ids' '! grep -q "mod:splitrepo:api/" "$SM/graph.tsv"'
OM=$W4/docs/vault/onechild-vault
t 'single child keeps top module' '[[ -f $OM/modules/src.md && ! -f $OM/modules/src/only.md ]]'
t 'single child: no nested module id' '! grep -q "mod:onechild:src/only" "$OM/graph.tsv"'

# ========== 5. _fefo_vault_ref interface ==========
nowsha=$(git -C "$REPO" rev-parse origin/develop)
unit=$(zsh -c '
  source "$1/lib/core.zsh"
  source "$1/lib/vault.zsh"
  typeset -A FEFO_R_PATH
  FEFO_R_PATH[$2]=$2
  _fefo_vault_ref "$3" "$2"
' _ "$FEFO_ROOT" myapp "$WS" 2>&1)
t '_fefo_vault_ref prints ref+sha' '[[ $unit == "origin/develop $nowsha" ]]'
unit2=$(zsh -c '
  source "$1/lib/core.zsh"
  source "$1/lib/vault.zsh"
  typeset -A FEFO_R_PATH
  FEFO_R_PATH[localonly]=localonly
  _fefo_vault_ref "$2" localonly
' _ "$FEFO_ROOT" "$W2" 2>&1)
t '_fefo_vault_ref HEAD fallback' '[[ $unit2 == "HEAD $locsha" ]]'

# ========== 6. graph failure never fails the vault run ==========
W6=$tmp/w6; mkdir -p "$W6/repo/lib"
git -C "$W6/repo" init -q
git -C "$W6/repo" checkout -q -b main
print -r -- 'def hello():' '    pass' > "$W6/repo/lib/a.py"
git -C "$W6/repo" add -A; git -C "$W6/repo" commit -qm init
mkmanifest "$W6" 'repo repo repo role=service stack=python vault=on'
gout=$(zsh -c '
  cd -- "$2" || exit 9
  unset FEFO_ROOT FEFO_WS FEFO_WORKSPACE
  source "$1/lib/core.zsh"
  source "$1/lib/manifest.zsh"
  source "$1/lib/gen.zsh"
  source "$1/lib/vault.zsh"
  source "$1/lib/cmd.zsh"
  _fefo_graph_build() { print -r -- "graph-boom" >&2; return 1 }
  _fefo_cmd_vault --force
' _ "$FEFO_ROOT" "$W6" 2>&1); grc=$?
t 'graph failure: vault rc 0' '(( grc == 0 ))'
t 'graph failure: warned' '[[ $gout == *"fefo: warning: graph build failed"* ]]'
t 'graph failure: no lock left' '[[ ! -d $W6/.fefo/.vault.lock ]]'

# ========== 7. oversized line guard in the imports parse ==========
W7=$tmp/w7; mkdir -p "$W7/bigrepo/pkga" "$W7/bigrepo/pkgb" "$W7/bigrepo/pkgc"
cat > "$W7/bigrepo/pkga/a.py" <<'EOF'
from pkgb.models import Item


def a_fn():
    return Item
EOF
cat > "$W7/bigrepo/pkgb/models.py" <<'EOF'
from django.db import models


class Item(models.Model):
    name = models.CharField(max_length=100)
EOF
{ print -rn -- "import evil from '../pkgb/evil';const pad='"; printf 'x%.0s' {1..9000}; print -rn -- "';"; } > "$W7/bigrepo/pkgc/big.js"
git -C "$W7/bigrepo" init -q
git -C "$W7/bigrepo" checkout -q -b main
git -C "$W7/bigrepo" add -A; git -C "$W7/bigrepo" commit -qm init
mkmanifest "$W7" 'repo bigrepo bigrepo role=service stack=python vault=on'
cd "$W7"
bgout=$("$FEFO" vault --force bigrepo 2>&1); brc=$?
BTSV=$W7/docs/vault/bigrepo-vault/graph.tsv
t 'oversized fixture line >8192' '[[ $(wc -c < "$W7/bigrepo/pkgc/big.js") -gt 8192 ]]'
t 'oversized imports: build rc 0' '(( brc == 0 ))'
exp=$'E\tmod:bigrepo:pkga\tmod:bigrepo:pkgb\timports'
t 'oversized imports: normal edge kept' 'has "$exp" "$BTSV"'
exp=$'E\tmod:bigrepo:pkgc\tmod:bigrepo:pkgb\timports'
t 'oversized imports: giant-line edge skipped' '! grep -qF -- "$exp" "$BTSV"'

print -r -- "== RESULT: PASS=$PASS FAIL=$FAIL"
(( FAIL == 0 )) || exit 1
exit 0
