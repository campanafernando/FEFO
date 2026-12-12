emulate -L zsh
setopt local_options extended_glob no_unset pipe_fail typeset_silent
zmodload zsh/datetime zsh/stat 2>/dev/null

typeset -g FEFO_CHECK=0
typeset -g FEFO_DRIFT=0

_fefo_usage() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  print -r -- "usage: fefo <command> [args]"
  print -r -- ""
  print -r -- "user:"
  print -r -- "  init [--yes] [--reconfigure] [--name N] [--repo PATH]...  create or update a workspace"
  print -r -- "  update [--yes]                                            update FEFO, then sync and refresh vaults"
  print -r -- "  doctor                                                    check tools, manifest, sync, vaults, graph"
  print -r -- "  graph [--out FILE]                                        open or write the visual graph"
  print -r -- ""
  print -r -- "agent:"
  print -r -- "  vault [--changed] [--fetch] [--force] [NAME...]           rebuild code vaults"
  print -r -- "  graph --query TERM [--limit N] [--kind K] [--layer business|code] [--repo SLUG] [--explain] [--full|--json]  search kind<TAB>label<TAB>path:line"
  print -r -- "  graph --stats [--json]                                    counts by kind/layer/repo + generated/refs"
  print -r -- "  handoff TASK [LANE]... | TASK --status                    create a handoff dir or list its lanes"
  print -r -- "  sync [--check]                                            write generated files (DRIFT on --check)"
  print -r -- ""
  print -r -- "  --help|-h  this help · --version|-v  version"
}

_fefo_cmd_help() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  _fefo_usage
}

_fefo_cmd_version() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  print -r -- "fefo 3 (zsh)"
}

_fefo_ws() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local ws
  ws=$(_fefo_root) || { _fefo_die "not a fefo workspace (no .fefo/workspace.zsh)"; return 1; }
  FEFO_WS=$ws
  export FEFO_WS
  print -r -- "$ws"
}

# ---------- init ----------
# prompt helper: FEFO_YES, a non-TTY or Enter keep the default
_fefo_ask() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local prompt=$1 default=$2 ans=""
  REPLY=$default
  [[ ${FEFO_YES:-0} == 1 || ! -t 0 ]] && return 0
  print -rn -- "$prompt [$default]: " >&2
  read -r ans || ans=""
  [[ -n $ans ]] && REPLY=$ans
  return 0
}

_fefo_cmd_init() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent

  local name="" reconfigure=0 yes=${FEFO_YES:-0}
  local -a repos=()
  while (( $# )); do
    case $1 in
      --name) [[ -n ${2:-} ]] || { _fefo_die "--name needs a value: --name Foo"; return 2 }; name=$2; shift 2 ;;
      --name=*) _fefo_die "use --name Foo, not --name=Foo"; return 2 ;;
      --repo) [[ -n ${2:-} ]] || { _fefo_die "--repo needs a value: --repo PATH"; return 2 }; repos+=("$2"); shift 2 ;;
      --repo=*) _fefo_die "use --repo PATH, not --repo=PATH"; return 2 ;;
      --reconfigure) reconfigure=1; shift ;;
      --yes) yes=1; shift ;;
      *) _fefo_die "unknown flag: $1 (see fefo --help)"; return 2 ;;
    esac
  done
  export FEFO_YES=$yes

  local ws=${FEFO_ROOT:-}
  if [[ -z $ws ]]; then
    # init creates/updates the workspace here: walk-up only, no global pointer
    ws=${PWD:A}
    local d=$ws
    while [[ $d != / ]]; do
      if [[ -f $d/.fefo/workspace.zsh ]]; then ws=$d; break; fi
      d=${d:h}
    done
  fi
  ws=${ws:A}
  FEFO_WS=$ws
  export FEFO_WS
  local manifest=$ws/.fefo/workspace.zsh
  local first=0
  if [[ -f $manifest ]]; then
    _fefo_manifest_load "$manifest" || return 1
  else
    first=1
  fi
  [[ -n $name ]] && FEFO_NAME=$name
  [[ -n $FEFO_NAME ]] || FEFO_NAME=${ws:t}

  # OpenCode loads project config (and MCP servers) only inside a Git work tree
  if ! git -C "$ws" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git -C "$ws" init -q && print -r -- "fefo: git init (OpenCode reads project config only inside a Git repository)"
  fi

  _fefo_init_discover "$ws" "$first" "${repos[@]}" || return 1
  if (( first || reconfigure )); then
    _fefo_init_ask
  fi

  _fefo_manifest_save "$manifest" || return 1
  _fefo_cmd_sync || return 1
  if (( $+functions[_fefo_cmd_vault] )); then
    _fefo_cmd_vault --changed || _fefo_warn "vault refresh failed"
  fi
  print -r -- "fefo: $FEFO_NAME ready at $ws"
  print -r -- "next: open opencode here; the orchestrator creates the refresh automation (approve once); manage it in OpenCode Desktop → Automations"
  return 0
}

# first init: children + siblings of the workspace; rerun: children + nested roots of known repos;
# both add --repo paths. Siblings of a real workspace are unrelated repos and must not creep in on a rerun.
_fefo_init_discover() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local ws=$1 first=$2
  shift 2
  local -a cands=()
  local -A seen=()
  local d r root sub pname
  for r in "${FEFO_REPOS[@]}"; do
    _fefo_vault_repo_dir "$ws" "$r"
    root=$REPLY
    [[ -d $root ]] || continue
    seen[$root]=1
    for sub in ${(f)"$(_fefo_scan_nested "$root")"}; do
      [[ -n $sub ]] && _fefo_init_add "$ws" "$sub" "$r" || return 1
    done
  done
  if (( first )); then
    for d in "$ws"/*(N/) "$ws:h"/*(N/); do
      [[ ${d:A} == $ws ]] && continue
      cands+=("${d:A}")
    done
  else
    for d in "$ws"/*(N/); do cands+=("${d:A}"); done
  fi
  for d in "$@"; do
    if [[ -d $d ]]; then cands+=("${d:A}"); else _fefo_warn "repo path not found: $d"; fi
  done
  for d in "${cands[@]}"; do
    root=$(_fefo_init_root "$d") || continue
    [[ $root == $ws ]] && continue
    (( ${+seen[$root]} )) && continue
    seen[$root]=1
    _fefo_init_add "$ws" "$root" "" || return 1
    pname=$REPLY_NAME
    for sub in ${(f)"$(_fefo_scan_nested "$root")"}; do
      [[ -n $sub ]] && _fefo_init_add "$ws" "$sub" "$pname" || return 1
    done
  done
  return 0
}

_fefo_init_root() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local d=${1:A}
  [[ -d $d ]] || return 1
  if [[ -e $d/.git ]]; then print -r -- "$d"; return 0; fi
  local r
  r=$(_fefo_git_root "$d" 2>/dev/null) || return 1
  [[ -n $r ]] || return 1
  print -r -- "${r:A}"
}

# is NAME free, or already the repo at REL? (printed by _fefo_init_name)
_fefo_init_name_free() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local name=$1 rel=$2 r
  for r in "${FEFO_REPOS[@]}"; do
    if [[ $r == $name && ${FEFO_R_PATH[$r]} != $rel ]]; then return 1; fi
  done
  return 0
}

_fefo_init_name() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local root=$1 rel name base parent n=2
  rel=$(_fefo_relpath "$root" "$FEFO_WS")
  base=$(_fefo_slug "${root:t}")
  parent=$(_fefo_slug "${root:h:t}")
  name=$base
  if ! _fefo_init_name_free "$name" "$rel"; then name=$parent-$base; fi
  while ! _fefo_init_name_free "$name" "$rel"; do
    name=$parent-$base-$n
    (( n++ ))
  done
  print -r -- "$name"
}

# add one repo root; REPLY_NAME = the name it has (new or existing)
_fefo_init_add() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local ws=$1 root=$2 parent=${3:-}
  local rel r
  rel=$(_fefo_relpath "$root" "$ws")
  for r in "${FEFO_REPOS[@]}"; do
    if [[ ${FEFO_R_PATH[$r]} == $rel ]]; then REPLY_NAME=$r; return 0; fi
  done
  local name stack role vault=1
  name=$(_fefo_init_name "$root")
  stack=$(_fefo_detect_stack "$root")
  role=$(_fefo_detect_role "$stack")
  if [[ -n $(_fefo_scan_nested "$root") ]]; then role=orchestrator; fi
  if ! _fefo_repo_active "$root"; then vault=0; fi
  _fefo_detect_commands "$root" "$stack"
  FEFO_REPOS+=("$name")
  FEFO_R_PATH[$name]=$rel
  FEFO_R_ROLE[$name]=$role
  FEFO_R_STACK[$name]=$stack
  FEFO_R_VAULT[$name]=$vault
  FEFO_R_PARENT[$name]=$parent
  FEFO_R_REF[$name]=""
  FEFO_R_FREE[$name]=""
  FEFO_R_TEST[$name]=${REPLY_TEST:-}
  FEFO_R_LINT[$name]=${REPLY_LINT:-}
  FEFO_R_BUILD[$name]=${REPLY_BUILD:-}
  FEFO_R_RUN[$name]=${REPLY_RUN:-}
  REPLY_NAME=$name
  print -r -- "fefo: added $name ($role/$stack)"
  return 0
}

_fefo_init_ask() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local paid=opencode-go/deepseek-v4.1-flash
  local ans mode_default=1

  # 1) subagent policy
  [[ ${FEFO_MODE:-cheap} == default ]] && mode_default=2
  _fefo_ask "Subagent policy [1] free first [2] paid cheap ($paid) [3] fixed model" "$mode_default"
  ans=$REPLY
  case $ans in
    2) FEFO_MODE=default; FEFO_SUBMODEL=$paid ;;
    3)
      FEFO_MODE=default
      local picked
      picked=$(_fefo_pick_model) || picked=""
      [[ -n $picked ]] || { _fefo_warn "no model selected: using $paid"; picked=$paid }
      FEFO_SUBMODEL=$picked
      ;;
    *) FEFO_MODE=cheap; FEFO_SUBMODEL="" ;;
  esac

  # 2) free model privacy
  _fefo_ask "Free models: zdr (zero-retention only) / on / off" "${FEFO_FREE:-zdr}"
  case $REPLY in
    on|zdr|off) FEFO_FREE=$REPLY ;;
    *) _fefo_warn "invalid free policy '$REPLY': keeping ${FEFO_FREE:-zdr}" ;;
  esac
  FEFO_FREE=${FEFO_FREE:-zdr}

  # 3) last-rung fallback
  local fbdef=${FEFO_FALLBACK:-}
  [[ $fbdef == auto ]] && fbdef=$paid
  _fefo_ask "Last-rung fallback model" "$fbdef"
  FEFO_FALLBACK=$REPLY

  # 4) refresh
  _fefo_ask "Refresh vaults: off / session / <N>m / <N>h" "${FEFO_REFRESH:-30m}"
  case $REPLY in
    off|session|<->[mh]) FEFO_REFRESH=$REPLY ;;
    *) _fefo_warn "invalid refresh '$REPLY': keeping ${FEFO_REFRESH:-30m}" ;;
  esac
  FEFO_REFRESH=${FEFO_REFRESH:-30m}

  # 5) browse
  _fefo_ask "Browser tools on? y/n" "$( (( ${FEFO_BROWSE:-1} )) && print -r -- y || print -r -- n )"
  [[ $REPLY == [nN]* ]] && FEFO_BROWSE=0 || FEFO_BROWSE=1

  # 5b) fefo graph MCP (thin, read-only; default n)
  _fefo_ask "FEFO graph MCP on? y/n" "$( (( ${FEFO_FEFO_MCP:-0} )) && print -r -- y || print -r -- n )"
  [[ $REPLY == [nN]* ]] && FEFO_FEFO_MCP=0 || FEFO_FEFO_MCP=1

  # 6) Claude basic
  _fefo_ask "Claude basic files on? y/n" "$( (( ${FEFO_CLAUDE:-1} )) && print -r -- y || print -r -- n )"
  [[ $REPLY == [nN]* ]] && FEFO_CLAUDE=0 || FEFO_CLAUDE=1

  # 7) repos + code vaults
  _fefo_init_ask_repos
  return 0
}

_fefo_init_ask_repos() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local r n
  [[ ${#FEFO_REPOS} -eq 0 ]] && return 0
  if [[ ${FEFO_YES:-0} != 1 && -t 0 ]]; then
    for r in "${FEFO_REPOS[@]}"; do
      local v=on
      (( ${FEFO_R_VAULT[$r]:-1} )) || v=off
      print -r -- "  $r: vault $v" >&2
    done
  fi
  _fefo_ask "vault off for which? (space-separated names, empty = defaults)" ""
  for n in ${=REPLY}; do
    if (( ${+FEFO_R_VAULT[$n]} )); then
      FEFO_R_VAULT[$n]=0
    else
      _fefo_warn "unknown repo: $n"
    fi
  done
  return 0
}

# ---------- sync ----------
_fefo_cmd_sync() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local check=0
  while (( $# )); do
    case $1 in
      --check) check=1; shift ;;
      *) _fefo_die "unknown flag: $1"; return 2 ;;
    esac
  done
  local ws
  ws=$(_fefo_ws) || return 1
  _fefo_manifest_load "$ws/.fefo/workspace.zsh" || return 1
  FEFO_WS=$ws
  export FEFO_WS
  if (( ! check )); then
    _fefo_registry_write "$ws" || _fefo_warn "could not write the workspace registry"
  fi
  FEFO_CHECK=$check
  FEFO_DRIFT=0
  export FEFO_CHECK FEFO_DRIFT

  if (( $+functions[_fefo_gen_all] )); then
    _fefo_gen_all || return 1
  else
    _fefo_die "gen lane unavailable: _fefo_gen_all not found"; return 1
  fi
  if (( ! check )) && [[ ${FEFO_AGENTS:-default} == default ]] \
      && (( $+functions[_fefo_agents_install] )); then
    _fefo_agents_install || _fefo_warn "agents copy failed"
  fi
  # gen signals drift through FEFO_DRIFT in check mode
  (( check )) && [[ ${FEFO_DRIFT:-0} == 1 ]] && return 1
  return 0
}

# ---------- model picker (init option 3) ----------
_fefo_pick_model() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local query=${1:-}
  local -a models
  models=(${(f)"$(opencode models 2>/dev/null)"})
  while true; do
    local -a matches=()
    local m
    if [[ -z $query ]]; then
      matches=("${models[@]}")
    else
      for m in "${models[@]}"; do
        if print -r -- "$m" | grep -qi -- "$query"; then
          matches+=("$m")
        fi
      done
    fi
    local shown=0
    local i
    for ((i=1;i<=${#matches} && i<=30;i++)); do
      print -r -- "  $i) ${matches[i]}" >&2
      shown=$i
    done
    if (( ${#matches} > 30 )); then
      print -r -- "  ... and $(( ${#matches}-30 )) more" >&2
    fi
    local ans
    if [[ -t 0 ]]; then
      print -rn -- "number, new search, or Enter to cancel: " >&2
    fi
    read -r ans || return 1
    [[ -z $ans ]] && return 1
    if [[ $ans == <-> ]]; then
      local n=$ans
      if (( n >= 1 && n <= shown )); then
        print -r -- "${matches[n]}"
        return 0
      fi
      print -r -- "invalid number" >&2
    else
      query=$ans
    fi
  done
}

# ---------- handoff ----------
_fefo_cmd_handoff() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local show_status=0
  local -a lanes=()
  local -a pos=()
  while (( $# )); do
    case $1 in
      --status) show_status=1; shift ;;
      *) pos+=("$1"); shift ;;
    esac
  done

  local ws
  ws=$(_fefo_ws) || return 1
  _fefo_manifest_load "$ws/.fefo/workspace.zsh" || return 1
  FEFO_WS=$ws; export FEFO_WS

  local task=${pos[1]:-}
  [[ -n $task ]] || { _fefo_die "usage: fefo handoff TASK [LANE]..."; return 2; }
  local -a rest=("${pos[@]:1}")

  local ws_slug task_slug
  ws_slug=$(_fefo_slug "$FEFO_NAME")
  task_slug=$(_fefo_slug "$task")
  local root=${FEFO_HANDOFF_ENV:-$FEFO_HANDOFF}/${ws_slug}/${task_slug}

  if (( show_status )); then
    if [[ ! -d $root ]]; then
      _fefo_die "handoff not found: $root"
      return 1
    fi
    print -r -- "lane | DONE? | report lines | last modified"
    local lane
    for lane in "$root"/*(N/); do
      local lname=${lane:t}
      local done="no"
      [[ -f $lane/DONE ]] && done="yes"
      local lines=0
      if [[ -f $lane/report.md ]]; then
        lines=$(wc -l < "$lane/report.md")
      fi
      local -a st
      local mtime=0
      local mtime_src=$lane
      [[ -f $lane/report.md ]] && mtime_src=$lane/report.md
      zstat -A st +mtime "$mtime_src" 2>/dev/null && mtime=${st[1]:-0}
      local pretty
      pretty=$(strftime '%Y-%m-%d %H:%M' $mtime 2>/dev/null)
      print -r -- "$lname | $done | $lines | $pretty"
    done
    return 0
  fi

  mkdir -p "$root"
  chmod 700 "$root"
  lanes=("${rest[@]}")
  local readme=$root/README.md
  local lane
  for lane in "${lanes[@]}"; do
    mkdir -p "$root/$lane"
    # existing handoff state wins: only add a row for a lane the README does not list yet
    if [[ -f $readme ]] && ! grep -Fq "| $lane |" "$readme"; then
      [[ -s $readme && -n $(tail -c1 "$readme") ]] && print >> "$readme"
      print -r -- "| $lane | $lane/ | pending |" >> "$readme"
    fi
  done

  if [[ ! -f $readme ]]; then
    {
      print -r -- "# Handoff: $task"
      print -r -- ""
      print -r -- "Workspace: $FEFO_NAME"
      print -r -- "Root: $ws"
      print -r -- "Handoff: $root"
      print -r -- ""
      print -r -- "## Targets"
      print -r -- "- (fill in)"
      print -r -- ""
      print -r -- "## Rules"
      print -r -- "- (fill in)"
      print -r -- ""
      print -r -- "## Protocol"
      print -r -- "- (fill in)"
      print -r -- ""
      print -r -- "## Lanes"
      print -r -- "| Lane | Dir | Status |"
      print -r -- "|---|---|---|"
      for lane in "${lanes[@]}"; do
        print -r -- "| $lane | $lane/ | pending |"
      done
    } > "$readme"
  fi

  print -r -- "$root"
  return 0
}

# ---------- update ----------
_fefo_cmd_update() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local yes=${FEFO_YES:-0}
  while (( $# )); do
    case $1 in
      --yes) yes=1; shift ;;
      *) _fefo_die "unknown flag: $1"; return 2 ;;
    esac
  done
  export FEFO_YES=$yes

  local home=${FEFO_HOME:-}
  [[ -n $home ]] || { _fefo_die "FEFO_HOME not set"; return 1; }
  if [[ -e $home/.git ]]; then
    print -r -- "fefo: contributor checkout: update with git"
  else
    zsh "$home/install.zsh" --update || { _fefo_die "update failed: install.zsh --update"; return 1; }
  fi

  local ws
  ws=$(_fefo_root 2>/dev/null) || ws=""
  if [[ -n $ws ]]; then
    _fefo_cmd_sync || _fefo_warn "sync failed"
    if (( $+functions[_fefo_cmd_vault] )); then
      _fefo_cmd_vault --changed || _fefo_warn "vault refresh failed"
    fi
  else
    _fefo_warn "not in a FEFO workspace: skipping sync and vault"
  fi

  if whence -p opencode >/dev/null 2>&1; then
    _fefo_check_opencode_version
  else
    print -r -- "! opencode missing"
  fi
  print -r -- "fefo: update done"
  return 0
}

# prints the version line and, when a newer release exists, the upgrade hint
_fefo_check_opencode_version() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  [[ ${FEFO_SKIP_UPDATE_CHECK:-0} == 1 ]] && return 0
  local cache=${XDG_CACHE_HOME:-$HOME/.cache}/fefo/latest
  local latest="" body
  local -a st
  zmodload zsh/stat zsh/datetime 2>/dev/null
  if [[ -f $cache ]] && zstat -A st +mtime "$cache" 2>/dev/null && (( EPOCHSECONDS - st[1] < 21600 )); then
    latest=$(<$cache)
  else
    body=$(curl -fsSL --max-time 10 https://opencode.ai/update/api/latest/cli/npm 2>/dev/null)
    if [[ $body =~ '"version"[[:space:]]*:[[:space:]]*"([^"]+)"' ]]; then
      latest=$match[1]
      mkdir -p "${cache:h}"
      print -r -- "$latest" > "$cache"
    fi
  fi
  if [[ -z $latest ]]; then
    print -r -- "! could not check latest opencode version"
  elif ! _fefo_version_ge "$(opencode --version 2>/dev/null)" "$latest"; then
    print -r -- "! opencode behind latest $latest — run: opencode upgrade"
  fi
  return 0
}

# ---------- doctor ----------
# vault state for the doctor table: fresh|stale|off|missing|unknown
_fefo_doctor_vault_state() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local ws=$1 r=$2 dir
  _fefo_vault_repo_dir "$ws" "$r"
  dir=$REPLY
  [[ -d $dir ]] || { print -r -- missing; return 0; }
  case ${FEFO_R_VAULT[$r]:-1} in
    (0|off|no|false) print -r -- off; return 0 ;;
  esac
  local stampfile=$ws/docs/vault/$(_fefo_slug "$r")-vault/.stamp
  [[ -f $stampfile ]] || { print -r -- missing; return 0; }
  local pair=""
  (( $+functions[_fefo_vault_ref] )) && pair=$(_fefo_vault_ref "$ws" "$r" 2>/dev/null)
  [[ -n $pair ]] || { print -r -- unknown; return 0; }
  local stamp=$(<$stampfile)
  if [[ $stamp == $pair ]]; then print -r -- fresh; else print -r -- stale; fi
}

# refresh automation state from OpenCode; failure prints unknown, never an error
_fefo_doctor_automation() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local ws=$1 refresh=${FEFO_REFRESH:-30m}
  [[ $refresh == (off|session) ]] && return 0
  local body st
  local -a lim=()
  if whence -p timeout >/dev/null 2>&1; then
    lim=(timeout 5)
  elif whence -p gtimeout >/dev/null 2>&1; then
    lim=(gtimeout 5)
  fi
  # Output goes to a file, not a pipe: BusyBox timeout kills only the direct child, and an
  # orphaned grandchild would otherwise hold the pipe open past the limit.
  local outf
  outf=$(mktemp "${TMPDIR:-/tmp}/fefo-doctor.XXXXXX") || outf=
  if [[ -n $outf ]]; then
    "${lim[@]}" opencode api experimental.automation.list --param "directory=$ws" >"$outf" 2>/dev/null
    body=$(<"$outf")
    rm -f "$outf"
  else
    body=
  fi
  if [[ -n $body ]]; then
    st=$(print -r -- "$body" | tr -d '\n' | sed 's/},{/}\n{/g' \
      | grep -F 'fefo-refresh' | grep -o '"status"[[:space:]]*:[[:space:]]*"[^"]*"' \
      | head -n 1 | sed 's/.*"status"[[:space:]]*:[[:space:]]*"//; s/"$//')
    case $st in
      active) print -r -- "✓ refresh automation active" ;;
      paused) print -r -- "! refresh automation paused — resume it in OpenCode Desktop → Automations" ;;
      "") print -r -- "! refresh automation missing — create it in OpenCode Desktop → Automations" ;;
      *) print -r -- "! refresh automation $st" ;;
    esac
  else
    print -r -- "! refresh automation: unknown (opencode api unavailable)"
  fi
  return 0
}

# federation probe: --standalone honors OPENCODE_CONFIG; the shared background
# service may ignore a per-workspace value it did not start with
_fefo_doctor_federation() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local ws=$1 fed=$ws/.fefo/federation.json
  [[ -f $fed ]] || return 0
  if ! whence -p opencode >/dev/null 2>&1; then
    print -r -- "! federation probe unavailable (opencode missing) — the shared server may ignore OPENCODE_CONFIG"
    return 0
  fi
  local -a lim=()
  # 10 s, not 5: --standalone starts a private server before answering
  if whence -p timeout >/dev/null 2>&1; then
    lim=(timeout 10)
  elif whence -p gtimeout >/dev/null 2>&1; then
    lim=(gtimeout 10)
  fi
  # file, not a pipe: same orphaned-grandchild concern as _fefo_doctor_automation
  local outf body=""
  outf=$(mktemp "${TMPDIR:-/tmp}/fefo-doctor.XXXXXX") || outf=
  if [[ -n $outf ]]; then
    (cd "$ws" && OPENCODE_CONFIG=$fed "${lim[@]}" opencode --standalone debug config >"$outf" 2>/dev/null)
    body=$(<"$outf")
    rm -f "$outf"
  fi
  if [[ -n $body && $body == *FEDERATION.md* ]]; then
    print -r -- "✓ federation instruction loads (--standalone debug config)"
  else
    print -r -- "! federation instruction not in --standalone debug config — the shared server may ignore OPENCODE_CONFIG; start interactive sessions with: opencode --standalone"
  fi
  return 0
}

_fefo_cmd_doctor() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local ws="" src=""
  _fefo_root >/dev/null 2>&1 && { ws=$REPLY; src=$REPLY_SRC; }
  local fails=0

  print -r -- "workspace: ${ws:-none} (${src:-none})"

  # portability (read-only; ! is a warning, never fails the run)
  _fefo_os_name
  local os=$REPLY
  print -r -- "portability:"
  if [[ $os == unknown ]]; then
    print -r -- "  ! OS: unknown"
  else
    print -r -- "  ✓ OS: $os"
  fi
  if _fefo_version_ge "$ZSH_VERSION" "5.8"; then
    print -r -- "  ✓ zsh $ZSH_VERSION (>= 5.8)"
  else
    print -r -- "  ! zsh $ZSH_VERSION (need >= 5.8) — run: fefo update"
  fi
  local tools=""
  if command date -d @0 +%s >/dev/null 2>&1 && command stat -c %s / >/dev/null 2>&1; then
    tools="GNU (date -d, stat -c)"
  elif command date -r 0 +%s >/dev/null 2>&1 && command stat -f %z / >/dev/null 2>&1; then
    tools="BSD (date -r, stat -f)"
  fi
  if [[ -n $tools ]]; then
    print -r -- "  ✓ tools: $tools"
  else
    print -r -- "  ! tools: unknown date/stat flavour"
  fi
  if _fefo_opener; then
    print -r -- "  ✓ opener: $REPLY"
  else
    print -r -- "  ! opener: none (fefo graph --out FILE still writes the page)"
  fi

  # opencode
  if whence -p opencode >/dev/null 2>&1; then
    local ocv ocv_num
    ocv=$(opencode --version 2>/dev/null)
    print -r -- "✓ opencode ($ocv)"
    ocv_num=$ocv
    if [[ $ocv_num =~ '([0-9]+(\.[0-9]+)+)' ]]; then
      ocv_num=$match[1]
    else
      ocv_num=""
    fi
    if [[ -n $ocv_num ]] && ! _fefo_version_ge "$ocv_num" "2.4.5"; then
      print -r -- "! opencode $ocv_num is below the minimum 2.4.5 — run: opencode upgrade"
    fi
    _fefo_check_opencode_version
  else
    print -r -- "✗ opencode missing"; ((fails++))
  fi

  # git
  if whence -p git >/dev/null 2>&1; then
    print -r -- "✓ git"
  else
    print -r -- "✗ git"; ((fails++))
  fi

  # browse
  if whence -p browse >/dev/null 2>&1; then
    print -r -- "✓ browse"
  else
    print -r -- "! browse missing (optional)"
  fi

  # ponytail plugin
  local -a ptf=("${XDG_CONFIG_HOME:-$HOME/.config}"/opencode/opencode.json*(N))
  if (( ${#ptf} )) && grep -qs ponytail "${ptf[@]}" \
      || grep -qs ponytail "$PWD"/opencode.json "$PWD"/opencode.jsonc "$PWD"/.opencode/opencode.json \
      ${ws:+"$ws"/opencode.json "$ws"/opencode.jsonc "$ws"/.opencode/opencode.json} 2>/dev/null; then
    print -r -- "✓ ponytail plugin"
  else
    print -r -- "! ponytail plugin missing (optional)"
  fi

  # caveman skill
  if [[ -f ${HOME}/.agents/skills/caveman/SKILL.md ]]; then
    print -r -- "✓ caveman skill"
  else
    print -r -- "! caveman skill missing (optional)"
  fi

  # manifest
  if [[ -n $ws ]]; then
    if git -C "$ws" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      print -r -- "✓ workspace is in a Git repository"
    else
      print -r -- "✗ workspace is not in a Git repository (OpenCode ignores its config) — run: git init"; ((fails++))
    fi
    if _fefo_manifest_load "$ws/.fefo/workspace.zsh" 2>/dev/null; then
      print -r -- "✓ manifest parses"
      FEFO_WS=$ws; export FEFO_WS
      # sync --check
      if _fefo_cmd_sync --check >/dev/null 2>&1 && [[ ${FEFO_DRIFT:-0} != 1 ]]; then
        print -r -- "✓ sync --check clean"
      else
        print -r -- "! sync --check drift — run: fefo sync"
      fi
      if (( ${FEFO_FEFO_MCP:-0} )); then
        if [[ -f $ws/.opencode/bin/fefo-mcp ]]; then
          print -r -- "✓ fefo-mcp on"
        else
          print -r -- "! fefo-mcp on but shim missing — run: fefo sync"
        fi
        # wiring: server `fefo` in a resolved config + prefer-MCP line present
        local has_srv=0 has_pref=0 cfgf
        for cfgf in "$ws/.fefo/federation.json" "$ws/opencode.json"; do
          [[ -f $cfgf ]] && grep -qs '"fefo"[[:space:]]*:' "$cfgf" && { has_srv=1; break; }
        done
        for cfgf in "$ws/AGENTS.md" "$ws/.fefo/FEDERATION.md"; do
          [[ -f $cfgf ]] && grep -qs 'graph_query' "$cfgf" && { has_pref=1; break; }
        done
        if (( has_srv && has_pref )); then
          print -r -- "✓ fefo-mcp wiring (server fefo + prefer-MCP line)"
        else
          print -r -- "! fefo-mcp on but wiring incomplete (server fefo / prefer-MCP line missing) — run: fefo sync"
        fi
      else
        print -r -- "  fefo-mcp off"
      fi

      # repos
      print -r -- "repos:"
      print -r -- "  repo | parent | ref@sha | vault"
      local r parent pair ref sha short state dir
      for r in "${FEFO_REPOS[@]}"; do
        parent=${FEFO_R_PARENT[$r]:--}
        pair=""
        (( $+functions[_fefo_vault_ref] )) && pair=$(_fefo_vault_ref "$ws" "$r" 2>/dev/null)
        ref=${pair%% *}
        sha=${pair##* }
        [[ $pair == *" "* ]] || sha=""
        short=${sha[1,7]}
        state=$(_fefo_doctor_vault_state "$ws" "$r")
        print -r -- "  $r | $parent | ${ref:-?}@${short:-?} | $state"
        _fefo_vault_repo_dir "$ws" "$r"
        dir=$REPLY
        [[ -d $dir ]] || print -r -- "! repo $r path missing: $dir"
      done

      # knowledge base
      local gj=$ws/docs/vault/graph.json gt=$ws/docs/vault/graph.tsv
      if [[ -f $gj ]]; then
        local age="?" secs lines counts
        local -a st
        if zstat -A st +mtime "$gj" 2>/dev/null; then
          secs=$(( EPOCHSECONDS - st[1] ))
          if (( secs < 3600 )); then age="$(( secs / 60 ))m"
          elif (( secs < 86400 )); then age="$(( secs / 3600 ))h"
          else age="$(( secs / 86400 ))d"; fi
        fi
        print -r -- "✓ graph.json (${age} old)"
        if [[ -f $gt ]]; then
          lines=$(grep -c . "$gt" 2>/dev/null || true)
          counts=$(awk -F'\t' '$1!="N"{c[$5]++} END{printf "business %d, code %d", c["business"], c["code"]}' "$gt" 2>/dev/null)
          print -r -- "  nodes: ${counts:-?} (${lines:-0} records)"
        else
          print -r -- "! graph.tsv missing — run: fefo vault"
        fi
      else
        print -r -- "! graph.json missing — run: fefo vault"
      fi

      # refresh automation
      _fefo_doctor_automation "$ws"

      # federation layer
      if [[ ${OPENCODE_CONFIG:-} == "$ws/.fefo/federation.json" ]]; then
        if [[ -f $OPENCODE_CONFIG ]]; then
          print -r -- "✓ federation layer active"
        else
          print -r -- "! federation.json missing — run: fefo sync"
        fi
      else
        print -r -- "! federation layer not exported — open a new shell (share/fefo.zsh exports OPENCODE_CONFIG for the current directory)"
      fi
      _fefo_doctor_federation "$ws"

      if (( ! ${FEFO_CLAUDE:-1} )); then
        local cf
        for cf in CLAUDE.md .mcp.json .claude/skills; do
          [[ -e $ws/$cf ]] && print -r -- "! claude off but $cf exists (remove it if unused)"
        done
      fi
    else
      print -r -- "✗ manifest parses"; ((fails++))
    fi
  else
    print -r -- "! not in a workspace"
    print -r -- "  fix: run fefo init in the workspace, or set FEFO_WORKSPACE=/path/to/workspace"
  fi

  # legacy artifacts (inspect $PWD when no workspace was found)
  local lw=${ws:-$PWD} legacy=0
  # outside a workspace, only a real old-FEFO marker makes $PWD a legacy workspace
  # (so ~/.claude/settings.json in $HOME is never flagged)
  [[ -z $ws && ! -f $PWD/.fefo/workspace.json && ! -f $PWD/tools/fefo.py ]] && lw=/nonexistent
  _fefo_legacy() { print -r -- "! legacy $1 present — $2"; (( legacy++ )); }
  local hint="fefo init"
  [[ -n $ws ]] && hint=remove
  [[ -f $lw/tools/fefo.py ]] && _fefo_legacy tools/fefo.py "$hint"
  [[ -f $lw/.fefo/workspace.json ]] && _fefo_legacy .fefo/workspace.json "fefo init"
  if [[ -f $lw/opencode.json ]] && grep -q '"default_agent"' "$lw/opencode.json" 2>/dev/null; then
    _fefo_legacy "default_agent in opencode.json" "$hint"
  fi
  [[ -d $lw/.cursor ]] && _fefo_legacy ".cursor/" "$hint"
  [[ -f $lw/.github/copilot-instructions.md ]] && _fefo_legacy .github/copilot-instructions.md "$hint"
  [[ -d $lw/.claude/agents ]] && _fefo_legacy .claude/agents/ "$hint"
  [[ -d $lw/.claude/commands ]] && _fefo_legacy .claude/commands/ "$hint"
  [[ -f $lw/.claude/settings.json ]] && _fefo_legacy .claude/settings.json "$hint"
  [[ -f $lw/.opencode/agents/fefo.md ]] && _fefo_legacy .opencode/agents/fefo.md "$hint"
  unfunction _fefo_legacy
  [[ -z $ws ]] && (( legacy > 0 )) && ((fails++))

  print -r -- "FEFO itself: fefo update"

  (( fails > 0 )) && return 1
  return 0
}
