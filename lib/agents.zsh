# lib/agents.zsh — copy FEFO's default OpenCode agents into a workspace

_fefo_agents_install() {
  emulate -L zsh; setopt local_options extended_glob no_unset pipe_fail
  local ws=${FEFO_WS:-}
  if [[ -z $ws ]]; then
    ws=$(_fefo_root 2>/dev/null) || true
  fi
  if [[ -z $ws ]]; then
    _fefo_die "no workspace root"
    return 1
  fi
  local home=${FEFO_HOME:-}
  if [[ -z $home ]]; then
    _fefo_die "FEFO_HOME not set"
    return 1
  fi

  local srcdir=$home/.opencode/agents
  local dstdir=$ws/.opencode/agents
  local f name copied=0
  for f in "$srcdir"/*.md(N); do
    name=${f:t}
    [[ -e $dstdir/$name ]] && continue
    mkdir -p -- "$dstdir" || return 1
    cp -- "$f" "$dstdir/$name" || return 1
    (( copied++ ))
  done
  (( copied )) && print -r -- "fefo: agents copied $copied"
  return 0
}
