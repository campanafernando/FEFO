#!/bin/sh
# tests/matrix.sh — run the FEFO suites in clean Docker containers.
#
#   sh tests/matrix.sh [ubuntu|alpine|macos|all]
#
# The repo is mounted read-only and copied inside the container; nothing is
# written to the checkout. Exit status is non-zero on any unexpected suite
# failure. The alpine job keeps busybox tools on purpose (grep/sed/tar/timeout)
# to catch GNU assumptions; a failure is a real finding, not a skip.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
target=${1:-all}
case $target in
  ubuntu|alpine|macos|all) ;;
  *)
    printf 'usage: %s [ubuntu|alpine|macos|all]\n' "$0" >&2
    exit 2
    ;;
esac

if ! command -v docker >/dev/null 2>&1; then
  printf '%s: docker not found. Install Docker and retry.\n' "$0" >&2
  exit 1
fi
if ! docker info >/dev/null 2>&1; then
  printf '%s: docker is installed but the daemon is not reachable (start Docker).\n' "$0" >&2
  exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/fefo-matrix.XXXXXX") || exit 1
runner=$tmp/runner.sh
name=

cleanup() {
  rm -rf "$tmp"
  if [ -n "$name" ] && [ "${FEFO_MATRIX_KEEP:-0}" != 1 ]; then
    docker rm -f "$name" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT HUP INT TERM

cat > "$runner" <<'RUNNER'
#!/bin/sh
# Runs inside the container. $1 is the target name.
set -u
target=$1
pass=0
skip=0
fail=0

case $target in
  ubuntu)
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq || exit 1
    # curl: install.zsh fetches the offline tarballs with file:// and the
    # ubuntu base image has neither curl nor wget. ca-certificates: HTTPS.
    apt-get install -y -qq zsh git ca-certificates curl || exit 1
    ;;
  alpine)
    # Keep busybox for grep/sed/tar/timeout; curl only fetches file:// tarballs
    # (busybox wget rejects file://).
    apk add --no-cache zsh git bash curl || exit 1
    ;;
esac

# Copy out of the read-only mount. The checkout may be a git worktree whose
# .git is a file pointing outside the container, so build a throwaway repo.
rm -rf /tmp/fefo /tmp/matrix-home
mkdir -p /tmp/fefo /tmp/matrix-home
tar -C /src -cf - . | tar -C /tmp/fefo -xf - || exit 1
rm -rf /tmp/fefo/.git
chown -R "$(id -u):$(id -g)" /tmp/fefo || exit 1
cd /tmp/fefo || exit 1
git init -q
git config user.email matrix@fefo.test
git config user.name matrix
git add -A
git commit -qm matrix || exit 1
export HOME=/tmp/matrix-home
export FEFO_MATRIX_TARGET=$target

# Suites assume a non-root developer (the installer skips sudo as root). Run them
# as an unprivileged user; the container setup above stays root.
if [ "$(id -u)" -eq 0 ]; then
  ( getent passwd tester >/dev/null 2>&1 || adduser -D tester >/dev/null 2>&1 || useradd -m tester ) || exit 1
  chown -R tester /tmp/fefo /tmp/matrix-home 2>/dev/null || exit 1
  as_tester=1
else
  as_tester=0
fi

# run_suite <name> <command...>
run_suite() {
  suite=$1
  shift
  log=/tmp/matrix-$suite.log
  rm -f "$log" "$log.rc"
  printf '\n===== %s\n' "$suite"
  printf '%s\n' "$@" > /tmp/suite.args
  if [ "$as_tester" -eq 1 ]; then
    ( su tester -s /bin/sh -c 'cd /tmp/fefo && set -- $(cat /tmp/suite.args) && HOME=/tmp/matrix-home exec "$@"' ; echo $? > "$log.rc" ) 2>&1 | tee "$log"
  else
    ( "$@" ; echo $? > "$log.rc" ) 2>&1 | tee "$log"
  fi
  rc=$(cat "$log.rc" 2>/dev/null || echo 1)
  failures=$(grep '^FAIL ' "$log" 2>/dev/null || true)
  unknown=0
  skipped=0

  while IFS= read -r line; do
    [ -n "$line" ] || continue
    reason=
    case "$target:$line" in
      # Known busybox differences go here with a reason; anything else is a real failure.
    esac
    if [ -n "$reason" ]; then
      skipped=$((skipped + 1))
      printf 'MATRIX SKIP %s: %s — %s\n' "$suite" "${line#FAIL }" "$reason"
    else
      unknown=$((unknown + 1))
      printf 'MATRIX FAIL %s: %s\n' "$suite" "${line#FAIL }"
    fi
  done <<EOF
$failures
EOF

  if [ "$rc" -eq 0 ] && [ -z "$failures" ]; then
    pass=$((pass + 1))
    printf 'MATRIX PASS %s\n' "$suite"
    return 0
  fi
  if [ "$target" = alpine ] && [ "$unknown" -eq 0 ] && [ -n "$failures" ]; then
    skip=$((skip + 1))
    printf 'MATRIX SKIP %s (%s known alpine checks)\n' "$suite" "$skipped"
    return 0
  fi
  fail=$((fail + 1))
  printf 'MATRIX FAIL %s (rc=%s)\n' "$suite" "$rc"
  return 1
}

run_suite portability sh tests/portability.sh || true
run_suite manifest zsh tests/manifest.zsh || true
run_suite graph zsh tests/graph.zsh || true
# The installer suite drives apt/dnf/sudo shims and asserts Debian-shaped output;
# it is meaningful on ubuntu only. Alpine exercises its own zsh bootstrap through
# portability/manifest/fefo.
if [ "$target" = ubuntu ]; then
  run_suite install zsh tests/install.zsh || true
else
  printf '\nMATRIX SKIP install: installer suite asserts apt/dnf/sudo commands (ubuntu only)\n'
fi
run_suite fefo zsh tests/fefo.zsh || true

printf '\nMATRIX RESULT target=%s pass=%s skip=%s fail=%s\n' "$target" "$pass" "$skip" "$fail"
[ "$fail" -eq 0 ]
RUNNER

run_container() {
  t=$1
  image=$2
  name=fefo-matrix-$t-$$

  if [ "${FEFO_MATRIX_PULL:-0}" = 1 ]; then
    printf '\n===== pulling %s\n' "$image"
    docker pull "$image" || exit 1
  fi

  printf '\n===== %s (%s)\n' "$t" "$image"
  docker run -i --name "$name" -v "$ROOT:/src:ro" "$image" sh -s "$t" < "$runner"
  rc=$?

  if [ "${FEFO_MATRIX_KEEP:-0}" = 1 ]; then
    printf '\nkept container %s; inspect with: docker start %s && docker exec -it %s sh\n' "$name" "$name" "$name"
  else
    docker rm -f "$name" >/dev/null 2>&1 || true
  fi
  name=
  return "$rc"
}

macos_hint() {
  printf '\nmacOS cannot run in Docker; CI covers it in .github/workflows/portability.yml (job macos).\n'
  printf 'Run locally on macOS:\n'
  printf '  cd %s\n' "$ROOT"
  printf '  sh -n install.sh share/fefo.sh\n'
  printf '  sh tests/portability.sh\n'
  printf '  zsh tests/manifest.zsh\n'
  printf '  zsh tests/graph.zsh\n'
  printf '  zsh tests/fefo.zsh\n'
  printf '  # tests/install.zsh is skipped on macOS: FEFO_MATRIX_SKIP_INSTALL=1\n'
  printf '  # (it asserts Linux package-manager commands and the Linux file:// bootstrap).\n'
}

rc=0
case $target in
  ubuntu) run_container ubuntu ubuntu:24.04 || rc=1 ;;
  alpine) run_container alpine alpine:3.20 || rc=1 ;;
  macos) macos_hint ;;
  all)
    run_container ubuntu ubuntu:24.04 || rc=1
    run_container alpine alpine:3.20 || rc=1
    printf '\nmacOS: not runnable in Docker; CI covers it (sh tests/matrix.sh macos for the commands).\n'
    ;;
esac

exit "$rc"
