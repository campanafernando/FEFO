#!/usr/bin/env zsh
# tests/darwin.zsh — macOS branch coverage without a Mac.
#
# macOS cannot run in Docker (Linux kernel), so this simulates the parts that
# differ: uname says Darwin, `open` is the opener, `sed --version` fails (BSD
# sed needs `-i ''`) and sha256sum is absent (macOS ships shasum). The real
# macOS run is the `macos` job in .github/workflows/portability.yml or a Mac
# with `sh tests/matrix.sh macos` printed commands.
#
# It proves our branches, not the OS: a real Mac is still the only way to
# validate BSD userland end to end.
emulate -L zsh
setopt local_options extended_glob no_unset pipe_fail
FEFO_ROOT=${0:A:h:h}
FEFO=$FEFO_ROOT/bin/fefo
PASS=0
FAIL=0

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
HOME=$tmp/home; mkdir -p "$HOME/.config" "$HOME/.cache" "$tmp/bin"
export HOME XDG_CONFIG_HOME=$HOME/.config XDG_CACHE_HOME=$HOME/.cache
export FEFO_YES=1 FEFO_SKIP_UPDATE_CHECK=1
t() { local n=$1; shift; if eval "$@"; then ((PASS++)); print "PASS $n"; else ((FAIL++)); print "FAIL $n" >&2; fi }

# --- shims that make this Linux box look like Darwin to the code ---
cat > "$tmp/bin/uname" <<'SH'
#!/bin/sh
case ${1:-} in
  -s|"") echo Darwin ;;
  *) /usr/bin/uname "$@" ;;
esac
SH
cat > "$tmp/bin/open" <<SH
#!/bin/sh
echo "\$*" >> "$tmp/open.log"
SH
# BSD sed has no --version and needs an argument after -i; translate for the host.
cat > "$tmp/bin/sed" <<'SH'
#!/bin/sh
if [ "$1" = "--version" ]; then exit 1; fi
if [ "$1" = "-i" ]; then
  shift
  if [ "$1" = "" ]; then shift; fi
  case $1 in
    -e|s*|y*|/*) exec /usr/bin/sed -i "$@" ;;
    *) shift; exec /usr/bin/sed -i "$@" ;;
  esac
fi
exec /usr/bin/sed "$@"
SH
cat > "$tmp/bin/shasum" <<'SH'
#!/bin/sh
[ "$1" = "-a" ] && shift
exec /usr/bin/sha256sum "$@"
SH
# BSD date/stat: no -d / -c; -r takes an offset and -f a format.
cat > "$tmp/bin/date" <<'SH'
#!/bin/sh
for a in "$@"; do [ "$a" = "-d" ] && exit 1; done
if [ "${1:-}" = "-r" ]; then shift; exec /usr/bin/date -d "@$1" +%s; fi
exec /usr/bin/date "$@"
SH
cat > "$tmp/bin/stat" <<'SH'
#!/bin/sh
for a in "$@"; do [ "$a" = "-c" ] && exit 1; done
if [ "${1:-}" = "-f" ]; then
  fmt=$2; path=$3
  case $fmt in
    %m) exec /usr/bin/stat -c %Y "$path" ;;
    %z) exec /usr/bin/stat -c %s "$path" ;;
    *) exit 1 ;;
  esac
fi
exec /usr/bin/stat "$@"
SH
chmod +x "$tmp/bin/"*
# Hide sha256sum so the shasum fallback is the one taken.
nosha=$tmp/nosha; mkdir -p "$nosha"
for p in ${(s.:.)PATH}; do
  [[ -d $p ]] || continue
  for f in "$p"/*(N:t); do
    [[ $f == sha256sum ]] && continue
    [[ -e $nosha/$f ]] || ln -s "$p/$f" "$nosha/$f" 2>/dev/null
  done
done
export PATH="$tmp/bin:$nosha"

# --- workspace ---
ws=$tmp/ws; mkdir -p "$ws/.fefo" "$ws/repo"
git -C "$ws/repo" init -q
git -C "$ws/repo" config user.email t@t; git -C "$ws/repo" config user.name t
print 'x' > "$ws/repo/a.txt"
git -C "$ws/repo" add -A; git -C "$ws/repo" commit -qm init
printf 'fefo 2\nworkspace DarwinTest\nrepo app %s role=service stack=generic\n' "$ws/repo" > "$ws/.fefo/workspace.zsh"
cd "$ws"

# --- openers / OS detection ---
t "os name detects Darwin" '[[ $(zsh -c "source $FEFO_ROOT/lib/core.zsh; source $FEFO_ROOT/lib/graph.zsh; _fefo_os_name; print -r -- \$REPLY") == Darwin ]]'
t "opener picks open" '[[ $(zsh -c "source $FEFO_ROOT/lib/core.zsh; source $FEFO_ROOT/lib/graph.zsh; _fefo_opener; print -r -- \$REPLY") == open ]]'

# --- doctor portability block ---
out=$("$FEFO" doctor 2>&1)
t "doctor says Darwin" '[[ $out == *"OS: Darwin"* ]]'
t "doctor says BSD tools" '[[ $out == *"tools: BSD"* ]]'
t "doctor says opener open" '[[ $out == *"opener: open"* ]]'

# --- graph opens the file through `open` ---
"$FEFO" vault --force >/dev/null 2>&1
"$FEFO" graph >/dev/null 2>&1
t "graph calls open with the html" '[[ -s $tmp/open.log ]] && grep -q "know-graph.html" $tmp/open.log'
t "graph has no server" '! grep -q "127.0.0.1" $tmp/open.log'

# --- BSD sed / shasum branches used by the suite helpers ---
t "sed --version fails here" '! sed --version >/dev/null 2>&1'
print 'vault=on' > "$tmp/m.zsh"
t "BSD sed -i '' works" 'sed -i "" "s/vault=on/vault=off/" "$tmp/m.zsh" && grep -q vault=off "$tmp/m.zsh"'
t "shasum fallback works" '[[ $(print -n x | shasum | cut -d" " -f1) == $(print -n x | /usr/bin/sha256sum | cut -d" " -f1) ]]'

print "== RESULT: PASS=$PASS FAIL=$FAIL"
(( FAIL == 0 ))
