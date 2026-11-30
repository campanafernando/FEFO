# FEFO federation for POSIX shells (bash, dash, ...): export the config of the
# workspace owning the current directory. Same resolution as share/fefo.zsh:
# nearest .fefo/workspace.zsh, explicit FEFO_WORKSPACE, the registry map.
# A value preset before this file loads is never overridden.
_fefo_federation() {
  [ "${_FEFO_SHELL_LOCK:-0}" = 1 ] && return 0
  _fefo_cfg_dir=${XDG_CONFIG_HOME:-$HOME/.config}
  _fefo_phys=$(pwd -P 2>/dev/null || pwd)
  _fefo_tab=$(printf '\t')
  _fefo_ws=
  _fefo_d=$PWD
  while :; do
    if [ -f "$_fefo_d/.fefo/workspace.zsh" ]; then _fefo_ws=$_fefo_d; break; fi
    [ "$_fefo_d" = / ] && break
    _fefo_d=${_fefo_d%/*}
    [ -n "$_fefo_d" ] || _fefo_d=/
  done
  if [ -z "$_fefo_ws" ] && [ -n "${FEFO_WORKSPACE:-}" ] \
      && [ "$FEFO_WORKSPACE" != "${_FEFO_SHELL_WS:-}" ]; then
    _fefo_ws=$FEFO_WORKSPACE
  fi
  if [ -z "$_fefo_ws" ] && [ -r "$_fefo_cfg_dir/fefo/workspaces" ]; then
    _fefo_best= _fefo_bestlen=0
    while IFS=$_fefo_tab read -r _fefo_p _fefo_w || [ -n "${_fefo_p:-}" ]; do
      [ -n "${_fefo_p:-}" ] && [ -n "${_fefo_w:-}" ] || continue
      case "$PWD/" in "$_fefo_p"/*) ;; *)
        case "$_fefo_phys/" in "$_fefo_p"/*) ;; *) continue ;; esac ;;
      esac
      _fefo_len=${#_fefo_p}
      if [ "$_fefo_len" -gt "$_fefo_bestlen" ]; then
        _fefo_best=$_fefo_w _fefo_bestlen=$_fefo_len
      fi
    done < "$_fefo_cfg_dir/fefo/workspaces"
    [ -n "$_fefo_best" ] && _fefo_ws=$_fefo_best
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
    _fefo_p _fefo_w _fefo_best _fefo_bestlen _fefo_len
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
