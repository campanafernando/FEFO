#!/bin/sh
# FEFO bootstrap: needs zsh >= 5.8 and curl or wget. Args go to install.zsh.
set -eu

min=${FEFO_MIN_ZSH:-5.8}
no_deps=0
upgrade=0
install_deps=0
yes=0

# Keep the args for install.zsh; consume our own flags.
n=$#
i=1
while [ "$i" -le "$n" ]; do
  arg=$1
  shift
  i=$((i + 1))
  case $arg in
    --no-deps) no_deps=1 ;;
    --upgrade-zsh) upgrade=1 ;;
    --install-deps) install_deps=1 ;;
    --yes) yes=1; set -- "$@" "$arg" ;;
    *) set -- "$@" "$arg" ;;
  esac
done

# zsh --version -> "5.9"; fails on unknown output.
zsh_version() {
  v=$(zsh --version 2>/dev/null) || return 1
  v=${v#zsh }
  v=${v%% *}
  case $v in ''|*[!0-9.]*) return 1 ;; esac
  printf '%s\n' "$v"
}

# ver_lt A B: true when A < B, by numeric dot components.
ver_lt() (
  a=$1 b=$2
  while [ -n "$a" ] || [ -n "$b" ]; do
    x=${a%%.*} y=${b%%.*}
    case $a in *.*) a=${a#*.} ;; *) a= ;; esac
    case $b in *.*) b=${b#*.} ;; *) b= ;; esac
    [ -n "$x" ] || x=0
    [ -n "$y" ] || y=0
    [ "$x" -lt "$y" ] 2>/dev/null && return 0
    [ "$x" -gt "$y" ] 2>/dev/null && return 1
  done
  return 1
)

have=0
ver=
if command -v zsh >/dev/null 2>&1; then
  have=1
  ver=$(zsh_version || :)
fi
old=0
if [ "$have" = 1 ] && [ -n "$ver" ] && ver_lt "$ver" "$min"; then old=1; fi

act=
if [ "$have" = 0 ]; then
  act=install
elif [ "$old" = 1 ] || [ "$upgrade" = 1 ]; then
  act=upgrade
fi

if [ -n "$act" ]; then
  if [ "$act" = install ]; then
    why="zsh is missing"
    verb=Install
  elif [ "$old" = 1 ]; then
    why="zsh $ver is older than $min"
    verb=Upgrade
  else
    why="zsh upgrade requested"
    verb=Upgrade
  fi

  # brew first, except on WSL (Linuxbrew). uname, not /proc, so a fake uname works.
  pm=
  if command -v brew >/dev/null 2>&1 && ! uname -r 2>/dev/null | grep -qi microsoft; then
    pm=brew
  elif command -v apt-get >/dev/null 2>&1; then pm=apt-get
  elif command -v dnf >/dev/null 2>&1; then pm=dnf
  elif command -v yum >/dev/null 2>&1; then pm=yum
  elif command -v pacman >/dev/null 2>&1; then pm=pacman
  elif command -v zypper >/dev/null 2>&1; then pm=zypper
  elif command -v apk >/dev/null 2>&1; then pm=apk
  fi

  if [ -z "$pm" ]; then
    # Outside the manager table: name the command, never run it.
    alt=
    alt_note=
    case ${PREFIX:-} in *com.termux*) alt='pkg install -y zsh' ;; esac
    if [ -z "$alt" ] && [ "$(uname -s 2>/dev/null || :)" = FreeBSD ]; then
      alt='pkg install -y zsh'
    fi
    if [ -z "$alt" ] && { command -v nix-env >/dev/null 2>&1 || [ -e /nix/store ]; }; then
      alt='nix profile install nixpkgs#zsh'
      alt_note='nix-env -iA nixpkgs.zsh'
    fi
    if [ -n "$alt" ]; then
      echo "fefo: $why; no supported package manager found. Install it with:" >&2
      echo "  $alt" >&2
      [ -z "$alt_note" ] || echo "  (or: $alt_note)" >&2
      exit 1
    fi
    if [ "$act" = install ]; then
      echo "fefo: zsh is required; no known package manager found. Install zsh >= $min and re-run." >&2
    else
      echo "fefo: $why; no known package manager found. Upgrade zsh and re-run." >&2
    fi
    exit 1
  fi

  case $pm:$act in
    brew:install) cmd='brew install zsh' ;;
    brew:upgrade) cmd='brew upgrade zsh' ;;
    apt-get:install) cmd='apt-get install -y zsh' ;;
    apt-get:upgrade) cmd='apt-get install -y --only-upgrade zsh' ;;
    dnf:install) cmd='dnf install -y zsh' ;;
    dnf:upgrade) cmd='dnf upgrade -y zsh' ;;
    yum:install) cmd='yum install -y zsh' ;;
    yum:upgrade) cmd='yum update -y zsh' ;;
    pacman:install|pacman:upgrade) cmd='pacman -S --noconfirm zsh' ;;
    zypper:install) cmd='zypper --non-interactive install zsh' ;;
    zypper:upgrade) cmd='zypper --non-interactive update zsh' ;;
    apk:install) cmd='apk add zsh' ;;
    apk:upgrade) cmd='apk add -u zsh' ;;
  esac

  if [ "$pm" != brew ] && [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1; then
    cmd="sudo $cmd"
  fi

  # No silent elevation: run only on a TTY after a yes, with --yes, or with
  # --install-deps. A pipe/CI never gets a package manager call.
  run=0
  if [ "$no_deps" = 1 ]; then
    run=0
  elif [ "$install_deps" = 1 ]; then
    run=1
  elif [ -t 0 ]; then
    if [ "$yes" = 1 ]; then
      run=1
    else
      printf 'fefo: %s. %s it now with: %s? [y/N] ' "$why" "$verb" "$cmd" >&2
      ans=
      read -r ans || ans=
      case $ans in [yY]*) run=1 ;; esac
    fi
  fi
  if [ "$run" = 0 ]; then
    echo "fefo: $why; run this and re-run:" >&2
    echo "  $cmd" >&2
    exit 1
  fi

  echo "fefo: $why; running: $cmd" >&2
  if ! sh -c "$cmd"; then
    echo "fefo: zsh install failed; nothing was installed. Run: $cmd" >&2
    exit 1
  fi
  if ! command -v zsh >/dev/null 2>&1; then
    echo "fefo: zsh still not found after: $cmd (check PATH)" >&2
    exit 1
  fi
  ver=$(zsh_version || :)
  if [ -n "$ver" ] && ver_lt "$ver" "$min"; then
    echo "fefo: zsh $ver is still older than $min. Upgrade it and re-run: $cmd" >&2
    exit 1
  fi
fi

# Use a neighbouring install.zsh only when run as a real install.sh file (a clone);
# piped (curl | sh) $0 is the shell, so never pick up files from the current directory.
case $0 in
  install.sh|*/install.sh)
    here=$(cd "$(dirname "$0")" 2>/dev/null && pwd) || here=
    if [ -f "$0" ] && [ -n "$here" ] && [ -f "$here/install.zsh" ]; then
      exec zsh "$here/install.zsh" "$@"
    fi
    ;;
esac
url=${FEFO_INSTALL_TARBALL:-https://codeload.github.com/campanafernando/FEFO/tar.gz/${FEFO_REF:-main}}
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT INT TERM
if command -v curl >/dev/null 2>&1; then curl -fsSL "$url" -o "$tmp/src.tgz"
elif command -v wget >/dev/null 2>&1; then wget -qO "$tmp/src.tgz" "$url"
else echo "fefo: curl or wget is required" >&2; exit 1; fi
mkdir "$tmp/src" && tar -xzf "$tmp/src.tgz" -C "$tmp/src" --strip-components=1
zsh "$tmp/src/install.zsh" "$@"
