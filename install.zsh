#!/usr/bin/env zsh
# FEFO installer: installs FEFO (tarball), the fefo CLI and the cmg/bng/doit shell helpers. zsh only.
emulate -L zsh
setopt extended_glob

autoload -Uz is-at-least

data=${XDG_DATA_HOME:-$HOME/.local/share}
helper_dir=$data/fefo/install-cache
helper_share=$data/fefo/share
dir=${FEFO_DIR:-$data/fefo}
ref=${FEFO_REF:-main}
yes=0
with_all=0
uninstall=0
update=0
from_dir=
dir_set=0

while (( $# > 0 )); do
  case $1 in
    --dir) dir=$2; dir_set=1; shift 2 ;;
    --ref) ref=$2; shift 2 ;;
    --yes) yes=1; shift ;;
    --with-all) with_all=1; shift ;;
    --uninstall) uninstall=1; shift ;;
    --update) update=1; shift ;;
    --from) from_dir=$2; shift 2 ;;
    --no-deps) shift ;; # handled by install.sh; no-op once zsh is here
    *) print "fefo: unknown flag: $1" >&2; exit 2 ;;
  esac
done

dry=0
[[ ${FEFO_INSTALL_DRY:-0} == 1 ]] && dry=1

is-at-least 5.8 || { print "fefo: zsh >= 5.8 required (found $ZSH_VERSION)" >&2; exit 1; }

marker=$helper_dir/downloaded

_has_tty() { [[ -t 0 ]] || { [[ -r /dev/tty ]] && ( : </dev/tty ) 2>/dev/null; }; }
_read_line() {
  if [[ -t 0 ]]; then
    printf '%s' "$1" >&2
    read -r REPLY
  elif [[ -r /dev/tty ]] && ( : </dev/tty ) 2>/dev/null; then
    printf '%s' "$1" >/dev/tty 2>/dev/null
    read -r REPLY </dev/tty 2>/dev/null || REPLY=""
  else
    REPLY=""
  fi
}
_confirm() {
  (( yes == 1 || ${FEFO_YES:-0} == 1 )) && return 0
  if _has_tty; then
    _read_line "$1 [y/N] "
    [[ $REPLY == [yY]* ]]
  else
    return 1
  fi
}
_remove_block() {
  local rc=$1
  [[ -f $rc ]] || return 0
  local tmp=${rc}.fefo.tmp
  awk '
    $0 ~ /^# >>> fefo >>>$/ { skip=1; next }
    $0 ~ /^# <<< fefo <<<$/ { skip=0; next }
    !skip { print }
  ' "$rc" > "$tmp" && mv "$tmp" "$rc"
}
_write_block() { # rc line...
  local rc=$1
  shift
  mkdir -p "${rc:h}" 2>/dev/null || true
  touch "$rc" 2>/dev/null || true
  _remove_block "$rc"
  {
    print "# >>> fefo >>>"
    print -rl -- "$@"
    print "# <<< fefo <<<"
  } >> "$rc"
}
_bin_dir=${XDG_BIN_HOME:-$HOME/.local/bin}

_fetch() {
  if whence -p curl >/dev/null 2>&1; then
    curl -fsSL "$1" -o "$2"
  elif whence -p wget >/dev/null 2>&1; then
    wget -qO "$2" "$1"
  else
    print "fefo: curl or wget is required" >&2
    return 1
  fi
}

_swap() {
  local src=$1 dst=$2 old=$2.old
  rm -rf "$old"
  if [[ -e $dst ]]; then mv "$dst" "$old" || return 1; fi
  if ! mv "$src" "$dst"; then
    [[ -e $old ]] && mv "$old" "$dst"
    return 1
  fi
  rm -rf "$old"
}

_copy_helper() {
  local src=$1 dst=$helper_share/${1:t}
  if [[ ! -f $src ]]; then
    print "fefo: warning: $src missing; skipped" >&2
    return 0
  fi
  [[ ${src:A} == ${dst:A} ]] && return 0
  mkdir -p "$helper_share" && cp "$src" "$dst"
}

url=${FEFO_INSTALL_TARBALL:-https://codeload.github.com/campanafernando/FEFO/tar.gz/$ref}

# --update: replace $FEFO_HOME with the tarball. No prompts, no ~/.zshrc edits,
# no component installs, no ~/.config/fefo writes; refuses a git checkout.
if (( update )); then
  target=${FEFO_HOME:-}
  [[ -z $target && $dir_set == 1 ]] && target=$dir
  # A piped install.sh runs this script from a temp extraction; the marker names the real install.
  if [[ -z $target && -r $marker ]]; then
    dl=$(<"$marker")
    [[ -n $dl && -f $dl/bin/fefo ]] && target=$dl
  fi
  [[ -z $target ]] && target=${0:A:h}
  [[ -f $target/bin/fefo ]] || { print "fefo: not a FEFO install: $target" >&2; exit 1; }
  [[ -e $target/.git ]] && { print "fefo: $target is a git checkout; update it with git" >&2; exit 1; }
  tmpd=$(mktemp -d "${target:h}/.fefo.update.XXXXXX") || exit 1
  if ! _fetch "$url" "$tmpd.tgz" || ! tar -xzf "$tmpd.tgz" --strip-components=1 -C "$tmpd"; then
    rm -rf "$tmpd" "$tmpd.tgz"
    print "fefo: update of FEFO ($ref) failed to download" >&2
    exit 1
  fi
  rm -f "$tmpd.tgz"
  if [[ ! -f $tmpd/bin/fefo ]] || ! _swap "$tmpd" "$target"; then
    rm -rf "$tmpd"
    print "fefo: update failed; $target left as it was" >&2
    exit 1
  fi
  chmod +x "$target/bin/fefo" "$target/bin/fefo-mcp" 2>/dev/null || true
  _copy_helper "$target/share/fefo.zsh"
  _copy_helper "$target/share/fefo.sh"
  print "FEFO updated."
  "$target/bin/fefo" --version || true
  exit 0
fi

if (( uninstall == 0 )) && ! whence -p opencode >/dev/null 2>&1; then
  print "opencode not found. Install the latest OpenCode first:" >&2
  print "  curl -fsSL https://opencode.ai/install | bash" >&2
  exit 1
fi

if (( uninstall == 0 )) && [[ ${FEFO_SKIP_UPDATE_CHECK:-0} != 1 ]]; then
  installed=$(opencode --version 2>/dev/null)
  installed=${installed##* }
  installed=${installed#v}
  if [[ -z $installed ]]; then
    print "fefo: could not determine OpenCode version; run: opencode upgrade" >&2
    exit 1
  fi
  latest=$(curl -fsSL --max-time 10 https://opencode.ai/update/api/latest/cli/npm 2>/dev/null)
  if [[ $latest =~ '"version"[[:space:]]*:[[:space:]]*"([^"]+)"' ]]; then
    latest=$match[1]
  else
    latest=""
  fi
  if [[ -n $latest ]]; then
    if ! is-at-least "$latest" "$installed"; then
      print "OpenCode $installed is older than latest $latest." >&2
      if _confirm "Run 'opencode upgrade' now?"; then
        opencode upgrade || { print "fefo: upgrade failed" >&2; exit 1; }
      else
        print "Run: opencode upgrade" >&2
        exit 1
      fi
    fi
  else
    print "fefo: warning: could not check latest OpenCode version; continuing." >&2
  fi
fi

if (( uninstall == 0 )) && ! whence -p git >/dev/null 2>&1; then
  print "git not found" >&2
  exit 1
fi

if (( uninstall == 1 )); then
  if ! _confirm "Uninstall FEFO (remove link, shell blocks, helper dir, downloaded FEFO)?"; then
    print "cancelled"
    exit 0
  fi
  rm -f "$_bin_dir/fefo" "$_bin_dir/fefo-mcp"
  _remove_block "$HOME/.zshrc"
  _remove_block "$HOME/.profile"
  # Only a FEFO dir this installer downloaded is removed; a --from checkout never is.
  if [[ -f $marker ]]; then
    dl=$(<"$marker")
    [[ -n $dl && $dl != / && $dl != $HOME ]] && rm -rf "$dl"
  fi
  # helper cache removed: copied helpers, marker dir, cached shell model
  rm -f "$helper_share/fefo.zsh" "$helper_share/fefo.sh"
  rmdir "$helper_share" 2>/dev/null
  rm -rf "$helper_dir"
  rmdir "$data/fefo" 2>/dev/null
  rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/fefo"
  print "FEFO uninstalled."
  exit 0
fi

mkdir -p "$helper_dir"
if [[ -n $from_dir ]]; then
  [[ -f $from_dir/bin/fefo ]] || { print "fefo: --from: no bin/fefo in $from_dir" >&2; exit 1; }
  FEFO_HOME=${from_dir:A}
  : > "$marker"
else
  mkdir -p "${dir:h}"
  tmpd=$(mktemp -d "${dir:h}/.fefo.XXXXXX") || exit 1
  if ! _fetch "$url" "$tmpd.tgz" || ! tar -xzf "$tmpd.tgz" --strip-components=1 -C "$tmpd"; then
    rm -rf "$tmpd" "$tmpd.tgz"
    print "fefo: download of FEFO ($ref) failed" >&2
    exit 1
  fi
  rm -f "$tmpd.tgz"
  if [[ ! -f $tmpd/bin/fefo ]] || ! _swap "$tmpd" "$dir"; then
    rm -rf "$tmpd"
    print "fefo: install failed" >&2
    exit 1
  fi
  FEFO_HOME=${dir:A}
  print -r -- "$FEFO_HOME" > "$marker"
fi

chmod +x "$FEFO_HOME/bin/fefo" "$FEFO_HOME/bin/fefo-mcp" 2>/dev/null || true

mkdir -p "$_bin_dir"
ln -sf "$FEFO_HOME/bin/fefo" "$_bin_dir/fefo"
ln -sf "$FEFO_HOME/bin/fefo-mcp" "$_bin_dir/fefo-mcp"

# copy shipped helpers next to the CLI home; shell rc sources THAT copy
_copy_helper "$FEFO_HOME/share/fefo.zsh"
_copy_helper "$FEFO_HOME/share/fefo.sh"

# zsh users keep .zshrc; any other $SHELL gets the POSIX helper from .profile.
if [[ ${SHELL:-} == *zsh* ]]; then
  _write_block "$HOME/.zshrc" \
    "export PATH=\"$_bin_dir:\$PATH\"" \
    "source \"$helper_share/fefo.zsh\""
elif [[ -f $helper_share/fefo.sh ]]; then
  _write_block "$HOME/.profile" \
    "export PATH=\"$_bin_dir:\$PATH\"" \
    ". \"$helper_share/fefo.sh\""
fi

_run_component() {
  local cmd="$*"
  if (( dry == 1 )); then
    print "DRY: $cmd"
    return 0
  fi
  eval "$cmd"
}
_component_yes() {
  local name=$1
  if (( with_all == 1 )); then return 0; fi
  if _has_tty; then
    _read_line "Install $name? [y/N] "
    [[ $REPLY == [yY]* ]]
  else
    return 1
  fi
}

if _component_yes "browse"; then
  _run_component browse "curl -fsSL https://opencode.ai/browse/install | bash"
fi
if _component_yes "ponytail"; then
  _run_component ponytail "opencode plugin add @dietrichgebert/ponytail"
fi
if _component_yes "caveman"; then
  _run_component caveman "mkdir -p \"\$HOME/.agents/skills/caveman\" && curl -fsSL https://raw.githubusercontent.com/juliusbrussee/caveman/main/skills/caveman/SKILL.md -o \"\$HOME/.agents/skills/caveman/SKILL.md\""
fi

print ""
print "FEFO installed."
print "  CLI:  $_bin_dir/fefo"
print "  Home: $FEFO_HOME"
print ""
print "Next:"
print "  mkdir -p ~/workspace && cd ~/workspace"
print "  fefo init"
print ""
