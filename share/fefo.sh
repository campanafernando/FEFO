# FEFO federation for POSIX shells (bash, dash, ...): export the workspace
# config unless the user set one. Same logic as share/fefo.zsh `_fefo_federation`.
if [ -z "${OPENCODE_CONFIG:-}" ]; then
  _fefo_pointer=${XDG_CONFIG_HOME:-$HOME/.config}/fefo/workspace
  if [ -r "$_fefo_pointer" ]; then
    _fefo_ws=""
    IFS= read -r _fefo_ws < "$_fefo_pointer" || true
    if [ -n "$_fefo_ws" ] && [ -f "$_fefo_ws/.fefo/federation.json" ]; then
      FEFO_WORKSPACE=$_fefo_ws
      OPENCODE_CONFIG=$_fefo_ws/.fefo/federation.json
      export FEFO_WORKSPACE OPENCODE_CONFIG
    fi
  fi
  unset _fefo_pointer _fefo_ws
fi
