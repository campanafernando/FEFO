#!/usr/bin/env zsh
emulate -L zsh
setopt local_options extended_glob no_unset pipe_fail

SRC=${0:A:h:h}
PASS=0
FAIL=0

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

HOME=$tmp/home; mkdir -p "$HOME/.config" "$HOME/.cache" "$HOME/.local/share" "$HOME/.local/bin"
export HOME
export XDG_CONFIG_HOME=$HOME/.config
export XDG_CACHE_HOME=$HOME/.cache
export XDG_DATA_HOME=$HOME/.local/share
unset FEFO_ROOT FEFO_WORKSPACE FEFO_HANDOFF

source "$SRC/lib/core.zsh"
source "$SRC/lib/manifest.zsh"
source "$SRC/lib/scan.zsh"

t() {
  local name=$1; shift
  local cmd="$*"
  if eval "$cmd"; then
    ((PASS++)); print "PASS $name"
  else
    ((FAIL++)); print "FAIL $name" >&2
  fi
}

mkrepo() {
  local d=$1
  mkdir -p "$d"
  git -C "$d" init -q >/dev/null 2>&1
  git -C "$d" config user.email t@t
  git -C "$d" config user.name t
  printf 'x\n' > "$d/f"
  git -C "$d" add -A
  git -C "$d" commit -q -m init
}

mf() {  # mf <file>: reset then parse
  _fefo_manifest_reset
  _fefo_manifest_parse "$1"
}

# parse error text into PERR, rc into PRC
perr() {
  local e
  _fefo_manifest_reset
  e=$(_fefo_manifest_parse "$1" 2>&1 >/dev/null)
  PRC=$?
  PERR=$e
}

# --- full manifest: comments, statements, attrs, mcp headers -------------
ws=$tmp/ws_full
mkdir -p "$ws/.fefo"
cat > "$ws/.fefo/workspace.zsh" <<'EOF'
# leading comment
fefo 2
   # indented comment

workspace "My # WS"
subagents default opencode-go/deepseek-v4.1-flash
fallback opencode-go/deepseek-v4.1-flash
refresh 2h
free on
parallel 6
handoff /var/tmp/x
browse off
vault on
claude off
fefo-mcp on
agents none
model opencode-go/x
plugin a
plugin b

repo api ../api role=backend stack=django vault=off test="make test" lint="make lint" build="make build" run="make run" parent=plat ref=develop free=zdr
repo web ../web role=frontend stack=next
repo plat . role=orchestrator stack=generic

mcp plane remote https://plane.example/mcp header="Authorization=Bearer {env:PLANE_TOKEN}" header="X-Request-Id=42" oauth=off timeout=5000
mcp pg local env=PG_URL=postgres://u:p@h/db env=DEBUG=1 timeout=30000 -- npx -y pg
mcp exclusive local claude=off -- npx -y exclusive
EOF
t "parse full manifest (comments, blanks)" 'mf "$ws/.fefo/workspace.zsh"'
t "comment in quoted workspace" '[[ $FEFO_NAME == "My # WS" ]]'
t "refresh 2h" '[[ $FEFO_REFRESH == 2h ]]'
t "free on" '[[ $FEFO_FREE == on ]]'
t "fefo-mcp on" '[[ $FEFO_FEFO_MCP == 1 ]]'
t "repo parent attr" '[[ $FEFO_R_PARENT[api] == plat ]]'
t "repo ref attr" '[[ $FEFO_R_REF[api] == develop ]]'
t "repo free attr" '[[ $FEFO_R_FREE[api] == zdr ]]'
t "repo attr defaults empty" '[[ -z ${FEFO_R_PARENT[web]:-} && -z ${FEFO_R_REF[web]:-} && -z ${FEFO_R_FREE[web]:-} ]]'
t "mcp two headers" '[[ ${FEFO_M_HEADERS[plane]} == *Authorization*X-Request-Id* ]]'
t "mcp env header kept" '[[ ${FEFO_M_HEADERS[plane]} == *"{env:PLANE_TOKEN}"* ]]'
t "mcp oauth attr" '[[ ${FEFO_M_OAUTH[plane]} == off ]]'
t "mcp timeout attr" '[[ ${FEFO_M_TIMEOUT[plane]} == 5000 && ${FEFO_M_TIMEOUT[pg]} == 30000 ]]'
t "mcp local env repeat" '[[ ${FEFO_M_ENV[pg]} == $'"'"'PG_URL=postgres://u:p@h/db\nDEBUG=1'"'"' ]]'
t "mcp claude attr" '[[ ${FEFO_M_CLAUDE[exclusive]} == off ]]'
t "mcp local attrs not in command" '[[ ${FEFO_M_TARGET[pg]} == $'"'"'--\0npx\0-y\0pg'"'"' ]]'

# --- save round-trip ------------------------------------------------------
rt=$tmp/rt.zsh
_fefo_manifest_save "$rt"
t "save writes refresh + free" 'grep -qx "refresh 2h" "$rt" && grep -qx "free on" "$rt"'
t "save keeps non-default attrs" 'grep -q "repo api .*parent=plat" "$rt" && grep -q "ref=develop" "$rt" && grep -q "free=zdr" "$rt"'
t "save omits default attrs" '! grep -q "repo web .*parent=" "$rt" && ! grep -q "repo web .*ref=" "$rt" && ! grep -q "repo web .*free=" "$rt" && ! grep -q "repo plat .*parent=" "$rt"'
t "save no ai-model" '! grep -q "ai-model" "$rt"'
t "round-trip parse" 'mf "$rt"'
t "round-trip attrs" '[[ $FEFO_R_PARENT[api] == plat && $FEFO_R_REF[api] == develop && $FEFO_R_FREE[api] == zdr ]]'
t "round-trip refresh/free" '[[ $FEFO_REFRESH == 2h && $FEFO_FREE == on ]]'
t "save writes fefo-mcp on" 'grep -qx "fefo-mcp on" "$rt"'
t "round-trip fefo-mcp" '[[ $FEFO_FEFO_MCP == 1 ]]'
t "round-trip mcp headers" '[[ ${FEFO_M_HEADERS[plane]} == *"{env:PLANE_TOKEN}"* && ${FEFO_M_HEADERS[plane]} == *X-Request-Id* ]]'
t "save keeps claude attr" 'grep -q "mcp exclusive .*claude=off" "$rt"'
t "save keeps mcp attrs" 'grep -q "mcp plane .*oauth=off" "$rt" && grep -q "timeout=5000" "$rt" && grep -q "env=PG_URL=postgres://u:p@h/db" "$rt" && grep -q "timeout=30000" "$rt"'
t "round-trip claude attr" '[[ ${FEFO_M_CLAUDE[exclusive]} == off ]]'
t "round-trip mcp attrs" '[[ ${FEFO_M_OAUTH[plane]} == off && ${FEFO_M_TIMEOUT[plane]} == 5000 && ${FEFO_M_TIMEOUT[pg]} == 30000 && ${FEFO_M_ENV[pg]} == *DEBUG=1* ]]'
t "round-trip mcp local cmd" '[[ ${FEFO_M_TARGET[pg]} == $'"'"'--\0npx\0-y\0pg'"'"' ]]'
rt2=$tmp/rt2.zsh
_fefo_manifest_save "$rt2"
t "save is stable" 'cmp -s "$rt" "$rt2"'

# --- defaults -------------------------------------------------------------
f=$tmp/defaults.zsh
printf 'fefo 2\nworkspace X\nrepo a ../a\n' > "$f"
t "defaults parse" 'mf "$f"'
t "default refresh 30m" '[[ $FEFO_REFRESH == 30m ]]'
t "default free zdr" '[[ $FEFO_FREE == zdr ]]'
t "default fefo-mcp off" '[[ $FEFO_FEFO_MCP == 0 ]]'
d=$tmp/defaults_saved.zsh
_fefo_manifest_save "$d"
t "defaults saved explicitly" 'grep -qx "refresh 30m" "$d" && grep -qx "free zdr" "$d" && grep -qx "fefo-mcp off" "$d"'
printf 'fefo 2\nfefo-mcp on\n' > "$f"
t "fefo-mcp on explicit" 'mf "$f" && [[ $FEFO_FEFO_MCP == 1 ]]'
printf 'fefo 2\nfefo-mcp off\n' > "$f"
t "fefo-mcp off explicit" 'mf "$f" && [[ $FEFO_FEFO_MCP == 0 ]]'

# --- refresh/free validation ---------------------------------------------
for v in off session 30m 2h; do
  printf 'fefo 2\nrefresh %s\n' "$v" > "$f"
  t "refresh $v ok" 'mf "$f" && [[ $FEFO_REFRESH == '$v' ]]'
done
for v in 30s 1.5h week ''; do
  printf 'fefo 2\nrefresh %s\n' "$v" > "$f"
  perr "$f"
  t "refresh '$v' rejected" '(( PRC != 0 )) && [[ $PERR == *"bad refresh"* ]]'
done
for v in on zdr off; do
  printf 'fefo 2\nfree %s\n' "$v" > "$f"
  t "free $v ok" 'mf "$f" && [[ $FEFO_FREE == '$v' ]]'
done
printf 'fefo 2\nfree maybe\n' > "$f"
perr "$f"
t "free maybe rejected" '(( PRC != 0 )) && [[ $PERR == *"bad free"* ]]'
printf 'fefo 2\nrepo a ../a free=nope\n' > "$f"
perr "$f"
t "repo free= rejected" '(( PRC != 0 )) && [[ $PERR == *"bad repo attr free"* ]]'

# --- dropped statements ---------------------------------------------------
printf 'fefo 2\nbogus on\n' > "$f"
perr "$f"
t "unknown statement rejected" '(( PRC != 0 )) && [[ $PERR == *"unknown statement '\''bogus'\''"* ]]'
printf 'fefo 2\nai-model foo\n' > "$f"
perr "$f"
t "ai-model statement rejected" '(( PRC != 0 )) && [[ $PERR == *"unknown statement '\''ai-model'\''"* ]]'
printf 'fefo 2\nrepo a ../a bogus=off\n' > "$f"
perr "$f"
t "unknown repo attr rejected" '(( PRC != 0 )) && [[ $PERR == *"unknown repo attr '\''bogus'\''"* ]]'

# --- mcp header secret guard ---------------------------------------------
printf 'fefo 2\nmcp p remote https://x/mcp header="Authorization=Bearer abc123"\n' > "$f"
perr "$f"
t "secret header rejected" '(( PRC != 0 )) && [[ $PERR == *"secrets live in .env.mcp"* ]]'
printf 'fefo 2\nmcp p remote https://x/mcp header="X-Api-Key=abc"\n' > "$f"
perr "$f"
t "api-key header rejected" '(( PRC != 0 )) && [[ $PERR == *".env.mcp"* ]]'
printf 'fefo 2\nmcp p remote https://x/mcp header="Cookie=sid=1"\n' > "$f"
perr "$f"
t "cookie header rejected" '(( PRC != 0 )) && [[ $PERR == *".env.mcp"* ]]'
printf 'fefo 2\nmcp p remote https://x/mcp header="Authorization=Bearer {env:T}"\n' > "$f"
t "env header ok" 'mf "$f" && [[ ${FEFO_M_HEADERS[p]} == *"{env:T}"* ]]'
printf 'fefo 2\nmcp p remote https://x/mcp header="X-Request-Id=42"\n' > "$f"
t "non-secret header ok" 'mf "$f" && [[ ${FEFO_M_HEADERS[p]} == "X-Request-Id=42" ]]'
printf 'fefo 2\nmcp p remote https://x/mcp header="Authorization=Bearer {file:/run/secrets/t}"\n' > "$f"
t "file header ok" 'mf "$f" && [[ ${FEFO_M_HEADERS[p]} == *"{file:/run/secrets/t}"* ]]'

# --- mcp env/oauth/timeout attrs ------------------------------------------
printf 'fefo 2\nmcp p local env=K=V -- cmd\n' > "$f"
t "env attr ok" 'mf "$f" && [[ ${FEFO_M_ENV[p]} == K=V ]]'
printf 'fefo 2\nmcp p local env=K=V env=A=B -- cmd\n' > "$f"
t "env attr repeat" 'mf "$f" && [[ ${FEFO_M_ENV[p]} == $'"'"'K=V\nA=B'"'"' ]]'
printf 'fefo 2\nmcp p local env=NOVALUE -- cmd\n' > "$f"
perr "$f"
t "env without = rejected" '(( PRC != 0 )) && [[ $PERR == *"bad mcp env"* ]]'
for v in on off; do
  printf 'fefo 2\nmcp p remote https://x/mcp oauth=%s\n' "$v" > "$f"
  t "oauth $v ok" 'mf "$f" && [[ $FEFO_M_OAUTH[p] == '$v' ]]'
done
printf 'fefo 2\nmcp p remote https://x/mcp oauth=maybe\n' > "$f"
perr "$f"
t "oauth maybe rejected" '(( PRC != 0 )) && [[ $PERR == *"bad mcp oauth"* ]]'
printf 'fefo 2\nmcp p remote https://x/mcp timeout=5s\n' > "$f"
perr "$f"
t "remote timeout letters rejected" '(( PRC != 0 )) && [[ $PERR == *"bad mcp timeout"* ]]'
printf 'fefo 2\nmcp p local timeout=5s -- cmd\n' > "$f"
perr "$f"
t "local timeout letters rejected" '(( PRC != 0 )) && [[ $PERR == *"bad mcp timeout"* ]]'

# --- _fefo_root fallbacks -------------------------------------------------
ws1=$tmp/root_ws; mkdir -p "$ws1/.fefo" "$ws1/sub/deep"
printf 'fefo 2\nworkspace R1\n' > "$ws1/.fefo/workspace.zsh"
ws2=$tmp/root_ws2; mkdir -p "$ws2/.fefo"
printf 'fefo 2\nworkspace R2\n' > "$ws2/.fefo/workspace.zsh"
reg=$(_fefo_workspace_registry)
mkdir -p "${reg:h}"

t "_fefo_workspace_registry path" '[[ $reg == "$XDG_CONFIG_HOME/fefo/workspaces" ]]'
t "root walks up" '( cd "$ws1/sub/deep" && [[ $(_fefo_root) == "$ws1" ]] )'
t "root walk-up source" '( cd "$ws1/sub/deep" && _fefo_root >/dev/null && [[ $REPLY_SRC == cwd ]] )'
t "root FEFO_ROOT wins" '( cd "$ws1/sub" && export FEFO_ROOT=$ws2; [[ $(_fefo_root) == "$ws2" ]] )'
t "root FEFO_ROOT source" '( cd "$ws1/sub" && export FEFO_ROOT=$ws2; _fefo_root >/dev/null && [[ $REPLY_SRC == root ]] )'
t "root walk-up beats FEFO_WORKSPACE" '( cd "$ws1/sub" && export FEFO_WORKSPACE=$ws2; [[ $(_fefo_root) == "$ws1" ]] )'
t "root FEFO_WORKSPACE fallback" '( cd "$tmp" && export FEFO_WORKSPACE=$ws2; _fefo_root >/dev/null && [[ $REPLY == "$ws2" && $REPLY_SRC == env ]] )'
t "root FEFO_WORKSPACE invalid skipped" '( cd "$tmp" && export FEFO_WORKSPACE=$tmp/nope; ! _fefo_root >/dev/null 2>&1 )'
mkdir -p "$tmp/reg_repo/sub"
printf '%s\t%s\n' "$tmp/reg_repo" "$ws2" > "$reg"
t "root registry fallback" '( cd "$tmp/reg_repo/sub" && _fefo_root >/dev/null && [[ $REPLY == "$ws2" && $REPLY_SRC == registry ]] )'
t "root registry ignores unrelated dir" '( cd "$tmp" && ! _fefo_root >/dev/null 2>&1 )'
printf '%s\n' "$ws2" > "$tmp/home/.config/fefo/workspace"
t "root ignores a stale pointer file" '( cd "$tmp" && ! _fefo_root >/dev/null 2>&1 )'
rm -f "$tmp/home/.config/fefo/workspace"
t "root no workspace fails" '( cd "$tmp" && ! _fefo_root >/dev/null 2>&1 )'
t "root from child finds manifest" '( cd "$ws1/sub" && _fefo_manifest_load && [[ $FEFO_NAME == R1 ]] )'

# --- _fefo_scan_nested ----------------------------------------------------
scan=$tmp/scan
mkdir -p "$scan"
git -C "$scan" init -q
mkrepo "$scan/app"
mkrepo "$scan/app/nested"
mkrepo "$scan/app/nested/deeper"
mkrepo "$scan/app/node_modules/pkg"
mkrepo "$scan/dist/app"
mkrepo "$scan/app/build/out"
git -C "$scan/app" worktree add -q "$scan/wt"
out=$(_fefo_scan_nested "$scan")
expected=$(printf '%s\n' "$scan/app" "$scan/app/nested" "$scan/wt" | sort)
t "scan_nested depth 2 + prune + .git file" '[[ $out == "$expected" ]]'
t "scan_nested excludes root" '[[ ${(f)out} != *"$scan" ]]'
t "scan_nested empty dir" 'mkdir -p "$tmp/scan_empty" && [[ -z $(_fefo_scan_nested "$tmp/scan_empty") ]]'

# --- _fefo_repo_active ----------------------------------------------------
act=$tmp/active
mkrepo "$act/new"
mkdir -p "$act/old"
git -C "$act/old" init -q
git -C "$act/old" config user.email t@t
git -C "$act/old" config user.name t
printf 'x\n' > "$act/old/f"
git -C "$act/old" add -A
GIT_AUTHOR_DATE='2020-01-01T00:00:00' GIT_COMMITTER_DATE='2020-01-01T00:00:00' \
  git -C "$act/old" commit -q -m old
t "repo_active new" '_fefo_repo_active "$act/new"'
t "repo_active old" '! _fefo_repo_active "$act/old"'
t "repo_active old with wide window" '_fefo_repo_active "$act/old" 4000'
mkdir -p "$act/empty"; git -C "$act/empty" init -q
t "repo_active no commits" '! _fefo_repo_active "$act/empty"'
t "repo_active non-repo" '! _fefo_repo_active "$tmp"'

# --- _fefo_version_ge -----------------------------------------------------
t "version_ge newer" '_fefo_version_ge 5.9 5.8'
t "version_ge equal" '_fefo_version_ge 5.8 5.8'
t "version_ge older" '! _fefo_version_ge 5.7 5.8'
t "version_ge v prefix" '_fefo_version_ge v5.9.0 v5.8.1'

print "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]]
