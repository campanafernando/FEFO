#!/bin/sh
# tests/portability.sh — POSIX entrypoints, portable tool use, viewer without a server.
# Runs under sh and zsh: no arrays, no [[ ]], no local.

ROOT=$(cd "$(dirname "$0")/.." && pwd)
FEFO=$ROOT/bin/fefo
PASS=0
FAIL=0
SKIP=0

pass() { PASS=$((PASS + 1)); printf 'PASS %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1" >&2; }
skip() { SKIP=$((SKIP + 1)); printf 'SKIP %s\n' "$1"; }

tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
HOME=$tmp/home
mkdir -p "$HOME/.config" "$HOME/.cache" "$tmp/bin"
export HOME
export XDG_CONFIG_HOME=$HOME/.config XDG_CACHE_HOME=$HOME/.cache
export FEFO_HOME=$ROOT FEFO_SKIP_UPDATE_CHECK=1 FEFO_YES=1

# ---------- 1. POSIX entrypoints parse with sh ----------
# Discovered, not listed: a new .sh is covered the day it lands.
find "$ROOT" -name '*.sh' -not -path '*/.git/*' -not -path '*/node_modules/*' -print \
  > "$tmp/sh.list" 2>/dev/null
while IFS= read -r f; do
  rel=${f#"$ROOT"/}
  if sh -n "$f" 2>"$tmp/sh.err"; then
    pass "sh -n $rel"
  else
    fail "sh -n $rel"
    cat "$tmp/sh.err" >&2
  fi
done < "$tmp/sh.list"

# The CLI is zsh. Run through sh it must refuse with a hint, not fail halfway.
if sh "$FEFO" --version >"$tmp/shcli.out" 2>&1; then
  fail "sh bin/fefo refuses with a zsh hint"
elif grep -qi 'zsh' "$tmp/shcli.out"; then
  pass "sh bin/fefo refuses with a zsh hint"
else
  fail "sh bin/fefo refuses with a zsh hint"
  cat "$tmp/shcli.out" >&2
fi

# ---------- 2. no GNU/BSD-only traps in shipped shell code ----------
bad=$(grep -rn -e 'sed -i' -e 'grep -P' -e 'readlink -f' \
  "$ROOT/bin" "$ROOT/lib" "$ROOT/share" "$ROOT/install.sh" "$ROOT/install.zsh" 2>/dev/null)
if [ -z "$bad" ]; then
  pass "no unguarded sed -i / grep -P / readlink -f"
else
  fail "no unguarded sed -i / grep -P / readlink -f"
  printf '%s\n' "$bad" >&2
fi

if grep -q -e 'ztcp' -e 'zsh/net/tcp' "$ROOT/lib/graph.zsh"; then
  fail "graph viewer has no TCP server"
else
  pass "graph viewer has no TCP server"
fi

# ---------- fixture: minimal workspace ----------
ws=$tmp/ws
mkdir -p "$ws/.fefo" "$ws/docs/vault"
printf 'fefo 2\nworkspace Portable\n' > "$ws/.fefo/workspace.zsh"
printf '# Index\n' > "$ws/docs/vault/00-INDEX.md"

# an opener that records the argument instead of launching a browser
for o in open xdg-open wslview cmd.exe; do
  printf '#!/bin/sh\necho "$*" > "%s"\n' "$tmp/opened" > "$tmp/bin/$o"
  chmod +x "$tmp/bin/$o"
done
: > "$tmp/opened"

# ---------- 3. --out writes, never opens ----------
(cd "$ws" && PATH="$tmp/bin:$PATH" "$FEFO" graph --out "$tmp/out.html" >"$tmp/out.log" 2>&1)
rc=$?
if [ "$rc" -eq 0 ] && [ -f "$tmp/out.html" ] && grep -q '"nodes"' "$tmp/out.html"; then
  pass "graph --out writes the page"
else
  fail "graph --out writes the page"
  cat "$tmp/out.log" >&2
fi
if [ -s "$tmp/opened" ]; then
  fail "graph --out does not open"
else
  pass "graph --out does not open"
fi

# ---------- 4. FEFO_NO_OPEN=1: rc 0, cache page, no opener, no server ----------
: > "$tmp/opened"
(cd "$ws" && FEFO_NO_OPEN=1 PATH="$tmp/bin:$PATH" "$FEFO" graph >"$tmp/graph.log" 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then
  pass "graph FEFO_NO_OPEN rc 0"
else
  fail "graph FEFO_NO_OPEN rc 0"
  cat "$tmp/graph.log" >&2
fi
if [ -s "$tmp/opened" ]; then
  fail "FEFO_NO_OPEN skips the opener"
else
  pass "FEFO_NO_OPEN skips the opener"
fi
page=
if [ -s "$tmp/graph.log" ]; then
  page=$(sed -n 's/.*fefo: graph: \(.*know-graph.html\).*/\1/p' "$tmp/graph.log" | tail -n 1)
fi
if [ -z "$page" ] || [ ! -f "$page" ]; then
  page=$(find "$XDG_CACHE_HOME" "$HOME/.cache" -name know-graph.html 2>/dev/null | head -n 1)
fi
if [ -n "$page" ] && grep -q '"id":"ws:' "$page"; then
  pass "graph writes the cache page"
else
  fail "graph writes the cache page"
  cat "$tmp/graph.log" >&2
fi
if grep -q 'http://' "$tmp/graph.log"; then
  fail "graph prints no server url (FEFO_NO_OPEN)"
else
  pass "graph prints no server url (FEFO_NO_OPEN)"
fi

# ---------- 5. default run hands a local file to the opener ----------
: > "$tmp/opened"
(cd "$ws" && PATH="$tmp/bin:$PATH" "$FEFO" graph >/dev/null 2>&1)
i=0
while [ ! -s "$tmp/opened" ] && [ "$i" -lt 40 ]; do
  sleep 0.05
  i=$((i + 1))
done
if grep -q 'know-graph.html' "$tmp/opened" && ! grep -q 'http' "$tmp/opened"; then
  pass "graph opens a local file"
else
  fail "graph opens a local file"
  cat "$tmp/opened" >&2
fi

# ---------- 6. --port / --open are gone (help and parsing) ----------
if "$FEFO" help >"$tmp/help" 2>&1 && ! grep -q -e '--port' -e '--open' "$tmp/help"; then
  pass "help has no --port/--open"
else
  fail "help has no --port/--open"
fi
(cd "$ws" && "$FEFO" graph --port 1234 >/dev/null 2>&1)
rc=$?
if [ "$rc" -eq 2 ]; then pass "graph --port rc 2"; else fail "graph --port rc 2 (got $rc)"; fi
(cd "$ws" && "$FEFO" graph --open >/dev/null 2>&1)
rc=$?
if [ "$rc" -eq 2 ]; then pass "graph --open rc 2"; else fail "graph --open rc 2 (got $rc)"; fi

# ---------- 7. doctor portability section, read-only ----------
(cd "$ws" && find . -type f | sort) >"$tmp/before.list"
(cd "$ws" && "$FEFO" doctor >"$tmp/doctor.log" 2>&1)
(cd "$ws" && find . -type f | sort) >"$tmp/after.list"
if cmp -s "$tmp/before.list" "$tmp/after.list"; then
  pass "doctor is read-only"
else
  fail "doctor is read-only"
fi
if grep -q '^portability:' "$tmp/doctor.log"; then pass "doctor portability section"; else fail "doctor portability section"; cat "$tmp/doctor.log" >&2; fi
if grep -q 'OS: ' "$tmp/doctor.log"; then pass "doctor reports OS"; else fail "doctor reports OS"; fi
if grep -q 'zsh .*>= 5.8' "$tmp/doctor.log"; then pass "doctor reports zsh >= 5.8"; else fail "doctor reports zsh >= 5.8"; fi
if grep -q 'tools: ' "$tmp/doctor.log" && grep -q 'opener: ' "$tmp/doctor.log"; then
  pass "doctor reports tools and opener"
else
  fail "doctor reports tools and opener"
fi

printf '== RESULT: PASS=%d FAIL=%d SKIP=%d\n' "$PASS" "$FAIL" "$SKIP"
[ "$FAIL" -eq 0 ]
