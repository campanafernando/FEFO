emulate -L zsh
setopt local_options extended_glob no_unset pipe_fail typeset_silent

_fefo_warn() { print -r -- "fefo: warning: $*" >&2; }

_fefo_die() { print -r -- "fefo: $*" >&2; return 1; }

# bookkeeping only: one "<abs repo path>\t<abs workspace>" line per known repo
_fefo_workspace_registry() {
  print -r -- "${XDG_CONFIG_HOME:-$HOME/.config}/fefo/workspaces"
}

# workspace owning the deepest registry entry that covers DIR; prints nothing otherwise
_fefo_registry_lookup() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local dir=${1:A} file
  file=$(_fefo_workspace_registry)
  [[ -r $file ]] || return 1
  local p w best="" bestlen=0
  while IFS=$'\t' read -r p w || [[ -n ${p:-} ]]; do
    [[ -n ${w:-} ]] || continue
    p=${p:A}
    [[ $dir == "$p" || $dir == "$p"/* ]] || continue
    (( ${#p} > bestlen )) || continue
    [[ -f $w/.fefo/workspace.zsh ]] || continue
    best=${w:A}
    bestlen=${#p}
  done < "$file"
  [[ -n $best ]] || return 1
  print -r -- "$best"
}

# rewrite this workspace's registry lines, keeping every other workspace's
_fefo_registry_write() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local ws=${1:A} file dir r p w
  file=$(_fefo_workspace_registry)
  local -a paths=("$ws")
  local -A seen=()
  # A repo that is its own workspace owns its registry line: never claim it here.
  for r in "${FEFO_REPOS[@]}"; do
    _fefo_vault_repo_dir "$ws" "$r"
    [[ -d $REPLY ]] || continue
    [[ ${REPLY:A} != $ws && -f ${REPLY:A}/.fefo/workspace.zsh ]] && continue
    paths+=("$REPLY")
  done
  mkdir -p -- "${file:h}" || return 1
  local tmp
  tmp=$(mktemp "${file:h}/.workspaces.XXXXXX") || return 1
  if [[ -f $file ]]; then
    while IFS=$'\t' read -r p w || [[ -n ${p:-} ]]; do
      if [[ -z ${w:-} ]]; then
        [[ -n $p ]] && print -r -- "$p" >> "$tmp"
      elif [[ ${w:A} != $ws && ${${(M)paths:#${p:A}}:+0} == "" ]]; then
        # keep other workspaces' lines unless the path is one this workspace owns
        print -r -- "$p"$'\t'"$w" >> "$tmp"
      fi
    done < "$file"
  fi
  for dir in "${paths[@]}"; do
    [[ -n ${seen[$dir]:-} ]] && continue
    seen[$dir]=1
    print -r -- "$dir"$'\t'"$ws" >> "$tmp"
  done
  if [[ -f $file ]] && cmp -s "$file" "$tmp"; then
    rm -f "$tmp"
    return 0
  fi
  mv -f "$tmp" "$file" || { rm -f "$tmp"; return 1; }
  return 0
}

_fefo_root() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  typeset -g REPLY_SRC=""
  local root
  if [[ -n ${FEFO_ROOT:-} ]]; then
    root=${FEFO_ROOT:A}
  else
    root=$PWD
    while [[ -n $root && $root != / ]]; do
      if [[ -f $root/.fefo/workspace.zsh ]]; then
        REPLY=$root; REPLY_SRC=cwd; print -r -- "$root"; return 0
      fi
      root=${root:h}
    done
    if [[ -f /.fefo/workspace.zsh ]]; then
      REPLY=/; REPLY_SRC=cwd; print -r -- /; return 0
    fi
    local ws=${FEFO_WORKSPACE:-}
    if [[ -n $ws && -f $ws/.fefo/workspace.zsh ]]; then
      root=${ws:A}; REPLY_SRC=env
    else
      root=$(_fefo_registry_lookup "$PWD") || root=""
      [[ -n $root ]] && REPLY_SRC=registry
    fi
    [[ -n $root ]] || return 1
  fi
  [[ -n ${REPLY_SRC:-} ]] || REPLY_SRC=root
  REPLY=$root
  print -r -- "$root"
  return 0
}

_fefo_emit() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local rel=$1; shift
  local fn=$1; shift
  local ws=${FEFO_WS:-}
  if [[ -z $ws ]]; then
    ws=$(_fefo_root) || return 1
  fi
  local target=$ws/$rel
  local dir=${target:h}
  mkdir -p "$dir" 2>/dev/null
  local tmp
  tmp=$(mktemp "$dir/.fefo.emit.XXXXXX") || return 1
  if ! "$fn" "$@" >"$tmp"; then
    rm -f "$tmp"
    return 1
  fi
  if [[ -f $target ]] && cmp -s "$target" "$tmp"; then
    rm -f "$tmp"
    return 0
  fi
  if [[ ${FEFO_CHECK:-0} == 1 ]]; then
    print -r -- "DRIFT $rel"
    typeset -g FEFO_DRIFT=1
    export FEFO_DRIFT
    rm -f "$tmp"
    return 0
  fi
  mv -f "$tmp" "$target" || { rm -f "$tmp"; return 1; }
  if [[ ${FEFO_QUIET:-0} != 1 ]]; then
    print -r -- "wrote $rel"
  fi
  return 0
}

_fefo_emit_once() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local rel=$1
  local ws=${FEFO_WS:-}
  if [[ -z $ws ]]; then
    ws=$(_fefo_root) || return 1
  fi
  local target=$ws/$rel
  if [[ -f $target ]]; then
    return 0
  fi
  _fefo_emit "$@"
}

_fefo_json() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\t'/\\t}
  s=${s//$'\r'/\\r}
  print -r -- "\"$s\""
}

_fefo_relpath() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local target=${1:A}
  local base=${2:A}
  if [[ $target == $base ]]; then
    print -r -- "."
    return 0
  fi
  local t=${target#/}
  local b=${base#/}
  local -a ta ba
  ta=(${(s:/:)t})
  ba=(${(s:/:)b})
  local i=0
  while (( i < ${#ta} && i < ${#ba} )); do
    [[ ${ta[i+1]:-} == ${ba[i+1]:-} ]] || break
    ((i++))
  done
  local up=$(( ${#ba} - i ))
  local res=""
  local j
  for ((j=0;j<up;j++)); do
    res+="../"
  done
  for ((j=i;j<${#ta};j++)); do
    res+="${ta[j+1]}/"
  done
  res=${res%/}
  [[ -z $res ]] && res="."
  print -r -- "$res"
}

_fefo_version_ge() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  autoload -Uz is-at-least
  is-at-least "${2#v}" "${1#v}"
}

_fefo_slug() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local s=${1:l}
  s=${s//[^a-z0-9]/-}
  while [[ $s == *--* ]]; do
    s=${s//--/-}
  done
  s=${s#-}
  s=${s%-}
  [[ -z $s ]] && s=repo
  print -r -- "$s"
}