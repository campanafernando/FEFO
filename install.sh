#!/bin/sh
# FEFO bootstrap: needs zsh and curl or wget. Args go to install.zsh.
set -eu

# --no-deps: never install anything; print the command instead.
no_deps=0
for arg in "$@"; do
  if [ "$arg" = --no-deps ]; then no_deps=1; fi
done

# zsh missing: pick the package manager. brew first, except on WSL (Linuxbrew).
if ! command -v zsh >/dev/null 2>&1; then
  zsh_cmd=
  if command -v brew >/dev/null 2>&1 && ! grep -qi microsoft /proc/version 2>/dev/null; then
    zsh_cmd='brew install zsh'
  elif command -v apt-get >/dev/null 2>&1; then
    zsh_cmd='apt-get install -y zsh'
  elif command -v dnf >/dev/null 2>&1; then
    zsh_cmd='dnf install -y zsh'
  elif command -v yum >/dev/null 2>&1; then
    zsh_cmd='yum install -y zsh'
  elif command -v pacman >/dev/null 2>&1; then
    zsh_cmd='pacman -S --noconfirm zsh'
  elif command -v zypper >/dev/null 2>&1; then
    zsh_cmd='zypper --non-interactive install zsh'
  elif command -v apk >/dev/null 2>&1; then
    zsh_cmd='apk add zsh'
  else
    echo "fefo: zsh is required; no known package manager found. Install zsh and re-run." >&2
    exit 1
  fi
  if [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1; then
    case $zsh_cmd in brew*) ;; *) zsh_cmd="sudo $zsh_cmd" ;; esac
  fi
  if [ "$no_deps" = 1 ]; then
    echo "fefo: zsh is required; install it and re-run:" >&2
    echo "  $zsh_cmd" >&2
    exit 1
  fi
  echo "fefo: zsh not found; installing with: $zsh_cmd" >&2
  if ! sh -c "$zsh_cmd"; then
    echo "fefo: zsh install failed; nothing was installed. Run: $zsh_cmd" >&2
    exit 1
  fi
  if ! command -v zsh >/dev/null 2>&1; then
    echo "fefo: zsh still not found after: $zsh_cmd (check PATH)" >&2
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
