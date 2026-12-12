# FEFO federation for POSIX shells (bash, dash, ...): export the config of the
# workspace owning the current directory. Same resolution as share/fefo.zsh:
# the registry map (longest prefix of $PWD), then the nearest
# .fefo/workspace.zsh, then explicit FEFO_WORKSPACE. The registry wins over
# the ancestor walk so a workspace nested inside another workspace's tree
# (or a repo under an outer workspace root) resolves to its own workspace,
# not to the outer ancestor that shadows it.
# A value preset before this file loads is never overridden.
_fefo_federation() {
  [ "${_FEFO_SHELL_LOCK:-0}" = 1 ] && return 0
  # _fefo_abs <path>: _fefo_abs_result = absolute physical path (like zsh :A)
  _fefo_abs() {
    case ${1:-} in
      '') _fefo_abs_result= ;;
      /*) _fefo_abs_result=$1 ;;
      *) _fefo_abs_result=$PWD/$1 ;;
    esac
    if [ -n "$_fefo_abs_result" ] && [ -d "$_fefo_abs_result" ]; then
      _fefo_r=$(cd "$_fefo_abs_result" 2>/dev/null && pwd -P)
      [ -n "$_fefo_r" ] && _fefo_abs_result=$_fefo_r
    fi
    unset _fefo_r
  }
  _fefo_cfg_dir=${XDG_CONFIG_HOME:-$HOME/.config}
  _fefo_phys=$(pwd -P 2>/dev/null || pwd)
  _fefo_tab=$(printf '\t')
  _fefo_ws=
  _fefo_d=$PWD
  if [ -r "$_fefo_cfg_dir/fefo/workspaces" ]; then
    _fefo_best= _fefo_bestlen=0
    while IFS=$_fefo_tab read -r _fefo_p _fefo_w || [ -n "${_fefo_p:-}" ]; do
      [ -n "${_fefo_p:-}" ] && [ -n "${_fefo_w:-}" ] || continue
      _fefo_abs "$_fefo_p"; _fefo_p=$_fefo_abs_result
      [ -n "$_fefo_p" ] || continue
      case "$PWD" in "$_fefo_p"|"$_fefo_p"/*) ;; *)
        case "$_fefo_phys" in "$_fefo_p"|"$_fefo_p"/*) ;; *) continue ;; esac ;;
      esac
      _fefo_len=${#_fefo_p}
      if [ "$_fefo_len" -gt "$_fefo_bestlen" ]; then
        _fefo_abs "$_fefo_w"
        _fefo_best=$_fefo_abs_result _fefo_bestlen=$_fefo_len
      fi
    done < "$_fefo_cfg_dir/fefo/workspaces"
    [ -n "$_fefo_best" ] && _fefo_ws=$_fefo_best
  fi
  if [ -z "$_fefo_ws" ]; then
    while :; do
      if [ -f "$_fefo_d/.fefo/workspace.zsh" ]; then _fefo_ws=$_fefo_d; break; fi
      [ "$_fefo_d" = / ] && break
      _fefo_d=${_fefo_d%/*}
      [ -n "$_fefo_d" ] || _fefo_d=/
    done
  fi
  if [ -z "$_fefo_ws" ] && [ -n "${FEFO_WORKSPACE:-}" ]; then
    _fefo_abs "$FEFO_WORKSPACE"; _fefo_env=$_fefo_abs_result
    _fefo_abs "${_FEFO_SHELL_WS:-}"; _fefo_prev=$_fefo_abs_result
    [ "$_fefo_env" != "$_fefo_prev" ] && _fefo_ws=$_fefo_env
  fi
  if [ -n "$_fefo_ws" ] && [ -f "$_fefo_ws/.fefo/federation.json" ]; then
    FEFO_WORKSPACE=$_fefo_ws
    OPENCODE_CONFIG=$_fefo_ws/.fefo/federation.json
    export FEFO_WORKSPACE OPENCODE_CONFIG
    _FEFO_SHELL_WS=$_fefo_ws
    _FEFO_SHELL_CFG=$OPENCODE_CONFIG
  else
    if [ "${OPENCODE_CONFIG:-}" = "${_FEFO_SHELL_CFG:-}" ]; then unset OPENCODE_CONFIG; fi
    if [ "${FEFO_WORKSPACE:-}" = "${_FEFO_SHELL_WS:-}" ]; then unset FEFO_WORKSPACE; fi
    _FEFO_SHELL_WS= _FEFO_SHELL_CFG=
  fi
  unset _fefo_cfg_dir _fefo_phys _fefo_tab _fefo_ws _fefo_d \
    _fefo_p _fefo_w _fefo_best _fefo_bestlen _fefo_len \
    _fefo_abs_result _fefo_env _fefo_prev
  unset -f _fefo_abs
  return 0
}

# values already set by the user belong to the user; ours look like our export
if [ -n "${OPENCODE_CONFIG:-}" ] && [ -n "${FEFO_WORKSPACE:-}" ] \
    && [ "$OPENCODE_CONFIG" = "$FEFO_WORKSPACE/.fefo/federation.json" ]; then
  _FEFO_SHELL_WS=$FEFO_WORKSPACE
  _FEFO_SHELL_CFG=$OPENCODE_CONFIG
elif [ -n "${OPENCODE_CONFIG:-}" ] || [ -n "${FEFO_WORKSPACE:-}" ]; then
  _FEFO_SHELL_LOCK=1
fi
_fefo_federation

# Bash has no chpwd; resolve before each prompt.
if [ -n "${BASH_VERSION:-}" ]; then
  case ";${PROMPT_COMMAND:-};" in
    *";_fefo_federation;"*) ;;
    *) PROMPT_COMMAND="_fefo_federation${PROMPT_COMMAND:+;$PROMPT_COMMAND}" ;;
  esac
fi
