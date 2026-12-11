#!/usr/bin/env zsh
# FEFO installer tests. Plain zsh; isolated HOME/XDG; fully offline (file:// tarballs only).
emulate -L zsh
setopt extended_glob
FEFO_ROOT=${0:A:h:h}
PASS=0
FAIL=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
t() { local n=$1; shift
  if eval "$@"; then ((PASS++)); print "PASS $n"; else ((FAIL++)); print "FAIL $n" >&2; fi
}
env_for() {
  export HOME=$tmp/$1/home XDG_DATA_HOME=$tmp/$1/home/.local/share XDG_CONFIG_HOME=$tmp/$1/home/.config
  export XDG_CACHE_HOME=$tmp/$1/home/.cache
  export SHELL=/bin/zsh
  unset XDG_BIN_HOME FEFO_DIR FEFO_MODE FEFO_MODEL FEFO_AGENTS FEFO_HOME OPENCODE_CONFIG FEFO_WORKSPACE
  mkdir -p $HOME
  H=$XDG_DATA_HOME/fefo/share
}
ZSH_REAL=$(whence -p zsh)
# PATH dir with every current command except zsh, sudo and the package managers;
# tests add the fake manager they need.
nzbin() {
  local d=$1 p f
  mkdir -p $d
  for p in ${(s.:.)PATH}; do
    [[ -d $p && $p != $d ]] || continue
    for f in $p/*(N:t); do
      case $f in zsh*|sudo|apt-get|dnf|yum|pacman|zypper|apk|brew) continue ;; esac
      [[ -e $d/$f || -L $d/$f ]] || ln -s "$p/$f" "$d/$f"
    done
  done
}
fake_pm() { # dir pm ok log
  local d=$1 pm=$2 ok=$3 log=$4
  if (( ok )); then
    print -rl -- '#!/bin/sh' "echo \"$pm \$*\" >> '$log'" "ln -sf '$ZSH_REAL' '$d/zsh'" > $d/$pm
  else
    print -rl -- '#!/bin/sh' "echo \"$pm \$*\" >> '$log'" 'exit 1' > $d/$pm
  fi
  chmod +x $d/$pm
}
fake_zsh() { # dir version: old zsh for --version, real zsh for the install
  local d=$1
  print -rl -- '#!/bin/sh' "case \$1 in --version|-version) echo 'zsh $2 (fake)'; exit 0;; esac" "exec '$ZSH_REAL' \"\$@\"" > $d/zsh
  chmod +x $d/zsh
}
fake_sudo() { # dir log: record then run the command
  print -rl -- '#!/bin/sh' "echo \"sudo \$*\" >> '$2'" 'exec "$@"' > $1/sudo
  chmod +x $1/sudo
}
fake_uname() { # dir system
  rm -f $1/uname
  print -rl -- '#!/bin/sh' "echo '$2'" > $1/uname
  chmod +x $1/uname
}
fake_pm_stuck() { # dir pm log: succeeds, never upgrades zsh
  print -rl -- '#!/bin/sh' "echo \"$2 \$*\" >> '$3'" 'exit 0' > $1/$2
  chmod +x $1/$2
}
fake_exe() { # dir name
  rm -f $1/$2
  print -rl -- '#!/bin/sh' 'exit 0' > $1/$2
  chmod +x $1/$2
}
tty_wrap() { # path bin args...: run install.sh with a pty-friendly wrapper
  local w=$1 bin=$2
  shift 2
  print -rl -- '#!/bin/sh' "PATH='$bin' exec /bin/sh '$FEFO_ROOT/install.sh' ${(j: :)${(q)@}}" > $w
  chmod +x $w
}
mkpkg() { # dir version marker
  local p=$1
  mkdir -p $p/FEFO/bin $p/FEFO/lib $p/FEFO/share
  cp $FEFO_ROOT/install.zsh $FEFO_ROOT/install.sh $p/FEFO/
  cp $FEFO_ROOT/share/fefo.zsh $FEFO_ROOT/share/fefo.sh $p/FEFO/share/
  print -rl -- "#!/usr/bin/env zsh" "print 'fefo $2'" > $p/FEFO/bin/fefo
  chmod +x $p/FEFO/bin/fefo
  print -r -- "$3" > $p/FEFO/lib/marker
}
export PATH=$FEFO_ROOT/tests/shims:$FEFO_ROOT/bin:$PATH
export FEFO_INSTALL_DRY=1 FEFO_SKIP_UPDATE_CHECK=1 FEFO_YES=1
IN=--with-all

for f in install.sh install.zsh share/fefo.zsh tests/install.zsh; do
  t "zsh -n ${f:t}" "zsh -n $FEFO_ROOT/$f"
done
t "sh -n install.sh" "sh -n $FEFO_ROOT/install.sh"
t "sh -n share/fefo.sh" "sh -n $FEFO_ROOT/share/fefo.sh"
t "install.sh shebang is /bin/sh" '[[ $(head -1 $FEFO_ROOT/install.sh) == "#!/bin/sh" ]]'
t "install.sh no bashisms" '! grep -nE "\[\[|(^|[^a-z])local |function " $FEFO_ROOT/install.sh'
t "no template-token garbage" '! grep -nE "<[|]" $FEFO_ROOT/install.sh $FEFO_ROOT/install.zsh $FEFO_ROOT/share/fefo.zsh $FEFO_ROOT/share/fefo.sh $FEFO_ROOT/README.md'

# 1. --from checkout (FEFO checkout as source)
env_for a
zsh $FEFO_ROOT/install.zsh --from $FEFO_ROOT $IN >$tmp/a.out 2>&1
t "from: helper copied" '[[ -f $H/fefo.zsh && -f $H/fefo.sh ]]'
t "from: zshrc sources helper" 'grep -q "source \"$H/fefo.zsh\"" $HOME/.zshrc'
t "from: dry components" 'grep -q "^DRY: .*browse" $tmp/a.out'
t "from: no legacy config" '[[ ! -e $XDG_CONFIG_HOME/fefo/config.zsh ]]'
zsh $FEFO_ROOT/install.zsh --from $FEFO_ROOT $IN >/dev/null 2>&1
t "twice: one zshrc block" '(( $(grep -c "^# >>> fefo >>>" $HOME/.zshrc) == 1 ))'
t "helper functions load" 'zsh -c "source $H/fefo.zsh; whence -w cmg bng doit" | grep -c ":" | grep -q 3'

# cmg/bng/doit with shim
G=$tmp/a/repo; mkdir -p $G; git -C $G init -q; print x > $G/f.txt; git -C $G add f.txt
out=$(cd $G && zsh -c "source $H/fefo.zsh; cmg" 2>&1)
t "cmg suggests commit" '[[ $out == *"git commit -m"* ]]'
out=$(cd $G && zsh -c "source $H/fefo.zsh; bng" 2>&1)
t "bng makes branch" '[[ $out == *"→"* ]]'
out=$(cd $G && zsh -c "source $H/fefo.zsh; doit -C $G do-it" 2>&1)
t "doit runs" '[[ $out == *"doit: opencode model="* ]]'

# 2. piped install.sh (curl | sh shape): download happens from a local file:// tarball
env_for b; mkdir -p $tmp/b/cwd $tmp/b/pkg/FEFO
cp -R $FEFO_ROOT/install.sh $FEFO_ROOT/install.zsh $FEFO_ROOT/share $FEFO_ROOT/bin $tmp/b/pkg/FEFO/
tar -czf $tmp/b/fefo.tgz -C $tmp/b/pkg FEFO
# a decoy install.zsh in the current directory must never run when piped
print -r -- 'touch "$HOME/DECOY_RAN"' > $tmp/b/cwd/install.zsh
(cd $tmp/b/cwd && cat $FEFO_ROOT/install.sh | FEFO_INSTALL_TARBALL=file://$tmp/b/fefo.tgz sh -s -- --from $FEFO_ROOT --dir $tmp/b/fefo ${=IN} >/dev/null 2>&1)
t "piped sh install" '[[ -L $HOME/.local/bin/fefo && -f $H/fefo.zsh && -f $H/fefo.sh ]]'
t "piped sh ignores cwd install.zsh" '[[ ! -e $HOME/DECOY_RAN ]]'

# 2b. zsh bootstrap: --no-deps exits 1 with the exact command
env_for n
nzbin $tmp/n/bin; fake_pm $tmp/n/bin apt-get 0 $tmp/n/pm.log
out=$(PATH=$tmp/n/bin /bin/sh $FEFO_ROOT/install.sh --no-deps 2>&1); rc=$?
t "no zsh --no-deps: rc 1" '(( $rc == 1 ))'
t "no zsh --no-deps: exact command" '[[ $out == *"apt-get install -y zsh"* ]]'
t "no zsh --no-deps: no package manager run" '[[ ! -e $tmp/n/pm.log ]]'
t "no zsh --no-deps: nothing installed" '[[ ! -e $HOME/.local/bin/fefo && ! -e $XDG_DATA_HOME/fefo ]]'
out=$(cd $tmp/n && cat $FEFO_ROOT/install.sh | PATH=$tmp/n/bin /bin/sh -s -- --no-deps 2>&1); rc=$?
t "piped no zsh --no-deps: rc 1 + command" '(( $rc == 1 )) && [[ $out == *"apt-get install -y zsh"* ]]'

# 2c. zsh bootstrap: fake package manager installs zsh, then the normal install runs
env_for z
nzbin $tmp/z/bin; fake_pm $tmp/z/bin apt-get 1 $tmp/z/pm.log
out=$(PATH=$tmp/z/bin SHELL=/bin/bash /bin/sh $FEFO_ROOT/install.sh --install-deps --from $FEFO_ROOT ${=IN} 2>&1); rc=$?
t "no zsh: fake apt-get ran" 'grep -q "apt-get install -y zsh" $tmp/z/pm.log'
t "no zsh: install completes" '(( $rc == 0 )) && [[ -L $HOME/.local/bin/fefo && -f $H/fefo.sh ]]'
t "no zsh: bash .profile block" 'grep -q "^# >>> fefo >>>" $HOME/.profile && grep -q "fefo.sh" $HOME/.profile'
t "no zsh: no .zshrc block" '[[ ! -e $HOME/.zshrc ]]'

# 2d. zsh bootstrap: install failure is loud and leaves nothing
env_for y
nzbin $tmp/y/bin; fake_pm $tmp/y/bin apt-get 0 $tmp/y/pm.log
out=$(PATH=$tmp/y/bin /bin/sh $FEFO_ROOT/install.sh --install-deps --dir $tmp/y/fefo 2>&1); rc=$?
t "no zsh: install failure rc 1" '(( $rc == 1 )) && [[ $out == *"zsh install failed"* ]]'
t "no zsh: install failure leaves nothing" '[[ ! -e $HOME/.local/bin/fefo && ! -e $XDG_DATA_HOME/fefo && ! -e $tmp/y/fefo ]]'

# 2e. zsh version gate: 5.7 upgrades through the manager, 5.9 stays untouched
env_for v1
nzbin $tmp/v1/bin; fake_zsh $tmp/v1/bin 5.7
fake_pm $tmp/v1/bin apt-get 1 $tmp/v1/pm.log
fake_sudo $tmp/v1/bin $tmp/v1/sudo.log
out=$(PATH=$tmp/v1/bin /bin/sh $FEFO_ROOT/install.sh --install-deps --uninstall --yes 2>&1); rc=$?
t "old zsh 5.7: sudo apt --only-upgrade" '(( $rc == 0 )) && grep -qx "sudo apt-get install -y --only-upgrade zsh" $tmp/v1/sudo.log && grep -qx "apt-get install -y --only-upgrade zsh" $tmp/v1/pm.log'
t "old zsh 5.7: no plain install command" '! grep -qx "apt-get install -y zsh" $tmp/v1/pm.log'

env_for v2
nzbin $tmp/v2/bin; fake_zsh $tmp/v2/bin 5.7
fake_pm $tmp/v2/bin apt-get 1 $tmp/v2/pm.log
out=$(PATH=$tmp/v2/bin /bin/sh $FEFO_ROOT/install.sh --install-deps --uninstall --yes 2>&1); rc2=$?
t "old zsh 5.7: no sudo, direct apt" '(( $rc2 == 0 )) && grep -qx "apt-get install -y --only-upgrade zsh" $tmp/v2/pm.log'

env_for v3
nzbin $tmp/v3/bin; fake_zsh $tmp/v3/bin 5.9
fake_pm $tmp/v3/bin apt-get 1 $tmp/v3/pm.log
fake_sudo $tmp/v3/bin $tmp/v3/sudo.log
out=$(PATH=$tmp/v3/bin /bin/sh $FEFO_ROOT/install.sh --install-deps --uninstall --yes 2>&1); rc3=$?
t "new zsh 5.9: no manager call" '(( $rc3 == 0 )) && [[ ! -e $tmp/v3/pm.log && ! -e $tmp/v3/sudo.log ]]'
out=$(PATH=$tmp/v3/bin /bin/sh $FEFO_ROOT/install.sh --install-deps --upgrade-zsh --uninstall --yes 2>&1); rc3b=$?
t "new zsh 5.9 --upgrade-zsh: forces apt upgrade" '(( $rc3b == 0 )) && grep -qx "sudo apt-get install -y --only-upgrade zsh" $tmp/v3/sudo.log'
t "new zsh 5.9 --upgrade-zsh: flag not passed on" '[[ $out != *"unknown flag"* ]]'

env_for v4
nzbin $tmp/v4/bin; fake_zsh $tmp/v4/bin 5.7
fake_pm $tmp/v4/bin apt-get 1 $tmp/v4/pm.log
out=$(PATH=$tmp/v4/bin /bin/sh $FEFO_ROOT/install.sh --no-deps 2>&1); rc4=$?
t "old zsh 5.7 --no-deps: rc 1" '(( $rc4 == 1 ))'
t "old zsh 5.7 --no-deps: command printed" '[[ $out == *"apt-get install -y --only-upgrade zsh"* ]]'
t "old zsh 5.7 --no-deps: nothing run/installed" '[[ ! -e $tmp/v4/pm.log && ! -e $HOME/.local/bin/fefo && ! -e $XDG_DATA_HOME/fefo ]]'

env_for v5
nzbin $tmp/v5/bin; fake_zsh $tmp/v5/bin 5.7
fake_pm $tmp/v5/bin apt-get 0 $tmp/v5/pm.log
out=$(PATH=$tmp/v5/bin /bin/sh $FEFO_ROOT/install.sh --install-deps --dir $tmp/v5/fefo 2>&1); rc5=$?
t "old zsh 5.7: failed upgrade rc 1" '(( $rc5 == 1 )) && [[ $out == *"zsh install failed"* ]]'
t "old zsh 5.7: failed upgrade leaves nothing" '[[ ! -e $HOME/.local/bin/fefo && ! -e $XDG_DATA_HOME/fefo && ! -e $tmp/v5/fefo ]]'

env_for v6
nzbin $tmp/v6/bin; fake_zsh $tmp/v6/bin 5.7
fake_pm_stuck $tmp/v6/bin apt-get $tmp/v6/pm.log
out=$(PATH=$tmp/v6/bin /bin/sh $FEFO_ROOT/install.sh --install-deps --uninstall --yes 2>&1); rc6=$?
t "old zsh 5.7: still old after upgrade rc 1 + command" '(( $rc6 == 1 )) && [[ $out == *"--only-upgrade zsh"* ]] && [[ $out == *"still older"* ]]'

env_for v7
nzbin $tmp/v7/bin; fake_zsh $tmp/v7/bin 5.7
fake_pm $tmp/v7/bin brew 1 $tmp/v7/brew.log
fake_pm $tmp/v7/bin apt-get 1 $tmp/v7/apt.log
fake_sudo $tmp/v7/bin $tmp/v7/sudo.log
fake_uname $tmp/v7/bin Darwin
out=$(PATH=$tmp/v7/bin /bin/sh $FEFO_ROOT/install.sh --install-deps --uninstall --yes 2>&1); rc7=$?
t "darwin old zsh: brew upgrade, no sudo/apt" '(( $rc7 == 0 )) && grep -qx "brew upgrade zsh" $tmp/v7/brew.log && [[ ! -e $tmp/v7/sudo.log && ! -e $tmp/v7/apt.log ]]'

env_for v8
nzbin $tmp/v8/bin
fake_pm $tmp/v8/bin brew 1 $tmp/v8/brew.log
fake_sudo $tmp/v8/bin $tmp/v8/sudo.log
fake_uname $tmp/v8/bin Darwin
out=$(PATH=$tmp/v8/bin /bin/sh $FEFO_ROOT/install.sh --install-deps --uninstall --yes 2>&1); rc8=$?
t "darwin missing zsh: brew install, no sudo" '(( $rc8 == 0 )) && grep -qx "brew install zsh" $tmp/v8/brew.log && [[ ! -e $tmp/v8/sudo.log ]]'

env_for v9
nzbin $tmp/v9/bin
fake_pm $tmp/v9/bin apt-get 1 $tmp/v9/pm.log
fake_sudo $tmp/v9/bin $tmp/v9/sudo.log
out=$(PATH=$tmp/v9/bin /bin/sh $FEFO_ROOT/install.sh --install-deps --uninstall --yes 2>&1); rc9=$?
t "missing zsh: install through sudo" '(( $rc9 == 0 )) && grep -qx "sudo apt-get install -y zsh" $tmp/v9/sudo.log'

env_for v10
nzbin $tmp/v10/bin; fake_zsh $tmp/v10/bin 5.9
fake_pm $tmp/v10/bin apt-get 1 $tmp/v10/pm.log
out=$(PATH=$tmp/v10/bin FEFO_MIN_ZSH=9.9 /bin/sh $FEFO_ROOT/install.sh --no-deps 2>&1); rc10=$?
t "FEFO_MIN_ZSH: 5.9 below override, rc 1 + command" '(( $rc10 == 1 )) && [[ $out == *"zsh 5.9 is older than 9.9"* ]] && [[ $out == *"apt-get install -y --only-upgrade zsh"* ]] && [[ ! -e $tmp/v10/pm.log ]]'

typeset -A wantcmd
wantcmd=(apt-get 'apt-get install -y --only-upgrade zsh' dnf 'dnf upgrade -y zsh' yum 'yum update -y zsh' pacman 'pacman -S --noconfirm zsh' zypper 'zypper --non-interactive update zsh' apk 'apk add -u zsh' brew 'brew upgrade zsh')
for pm in ${(k)wantcmd}; do
  env_for m-$pm
  nzbin $tmp/m-$pm/bin
  fake_zsh $tmp/m-$pm/bin 5.7
  fake_uname $tmp/m-$pm/bin Linux
  fake_exe $tmp/m-$pm/bin $pm
  out=$(PATH=$tmp/m-$pm/bin /bin/sh $FEFO_ROOT/install.sh --no-deps 2>&1)
  t "upgrade command: $pm" '[[ $out == *"${wantcmd[$pm]}"* ]]'
done

# 2f. no silent elevation: non-TTY exits, --install-deps runs, TTY asks
env_for p1
nzbin $tmp/p1/bin; fake_zsh $tmp/p1/bin 5.7
fake_pm $tmp/p1/bin apt-get 1 $tmp/p1/pm.log
fake_sudo $tmp/p1/bin $tmp/p1/sudo.log
out=$(PATH=$tmp/p1/bin /bin/sh $FEFO_ROOT/install.sh </dev/null 2>&1); rc=$?
t "non-tty old zsh: rc 1, command, no run" '(( $rc == 1 )) && [[ $out == *"sudo apt-get install -y --only-upgrade zsh"* ]] && [[ ! -e $tmp/p1/pm.log && ! -e $tmp/p1/sudo.log ]]'

env_for p2
nzbin $tmp/p2/bin
fake_pm $tmp/p2/bin apt-get 1 $tmp/p2/pm.log
fake_sudo $tmp/p2/bin $tmp/p2/sudo.log
out=$(PATH=$tmp/p2/bin /bin/sh $FEFO_ROOT/install.sh </dev/null 2>&1); rc2=$?
t "non-tty missing zsh: rc 1, no run" '(( $rc2 == 1 )) && [[ $out == *"sudo apt-get install -y zsh"* ]] && [[ ! -e $tmp/p2/pm.log && ! -e $tmp/p2/sudo.log ]]'

env_for p3
nzbin $tmp/p3/bin; fake_zsh $tmp/p3/bin 5.7
fake_pm $tmp/p3/bin apt-get 1 $tmp/p3/pm.log
fake_sudo $tmp/p3/bin $tmp/p3/sudo.log
out=$(PATH=$tmp/p3/bin /bin/sh $FEFO_ROOT/install.sh --install-deps --uninstall --yes </dev/null 2>&1); rc3=$?
t "--install-deps non-tty: runs apt via sudo" '(( $rc3 == 0 )) && grep -qx "sudo apt-get install -y --only-upgrade zsh" $tmp/p3/sudo.log'

env_for p4
nzbin $tmp/p4/bin; fake_zsh $tmp/p4/bin 5.7
fake_pm $tmp/p4/bin apt-get 1 $tmp/p4/pm.log
fake_sudo $tmp/p4/bin $tmp/p4/sudo.log
out=$(PATH=$tmp/p4/bin /bin/sh $FEFO_ROOT/install.sh --install-deps --no-deps </dev/null 2>&1); rc4=$?
t "--no-deps wins over --install-deps" '(( $rc4 == 1 )) && [[ ! -e $tmp/p4/pm.log && ! -e $tmp/p4/sudo.log ]]'

env_for p5
nzbin $tmp/p5/bin; fake_zsh $tmp/p5/bin 5.7
fake_pm $tmp/p5/bin apt-get 1 $tmp/p5/pm.log
fake_sudo $tmp/p5/bin $tmp/p5/sudo.log
out=$(PATH=$tmp/p5/bin /bin/sh $FEFO_ROOT/install.sh --yes </dev/null 2>&1); rc5=$?
t "--yes alone does not unlock a non-tty" '(( $rc5 == 1 )) && [[ ! -e $tmp/p5/pm.log && ! -e $tmp/p5/sudo.log ]]'

env_for p6
nzbin $tmp/p6/bin; fake_zsh $tmp/p6/bin 5.7
fake_pm $tmp/p6/bin apt-get 1 $tmp/p6/pm.log
fake_sudo $tmp/p6/bin $tmp/p6/sudo.log
tty_wrap $tmp/p6/run $tmp/p6/bin --yes --uninstall
out=$(script -qec $tmp/p6/run /dev/null </dev/null 2>&1); rc6=$?
t "tty --yes: auto-approves" '(( $rc6 == 0 )) && grep -qx "sudo apt-get install -y --only-upgrade zsh" $tmp/p6/sudo.log'

env_for p7
nzbin $tmp/p7/bin; fake_zsh $tmp/p7/bin 5.7
fake_pm $tmp/p7/bin apt-get 1 $tmp/p7/pm.log
fake_sudo $tmp/p7/bin $tmp/p7/sudo.log
tty_wrap $tmp/p7/run $tmp/p7/bin --uninstall
out=$(printf 'y\n' | script -qec $tmp/p7/run /dev/null 2>&1); rc7=$?
t "tty answer y: runs the upgrade" '(( $rc7 == 0 )) && grep -qx "sudo apt-get install -y --only-upgrade zsh" $tmp/p7/sudo.log'
t "tty prompt names the default" '[[ $out == *"[y/N]"* ]]'

env_for p8
nzbin $tmp/p8/bin; fake_zsh $tmp/p8/bin 5.7
fake_pm $tmp/p8/bin apt-get 1 $tmp/p8/pm.log
fake_sudo $tmp/p8/bin $tmp/p8/sudo.log
tty_wrap $tmp/p8/run $tmp/p8/bin --uninstall
out=$(printf 'n\n' | script -qec $tmp/p8/run /dev/null 2>&1); rc8=$?
t "tty answer n: rc 1, nothing runs" '(( $rc8 == 1 )) && [[ $out == *"[y/N]"* ]] && [[ ! -e $tmp/p8/pm.log && ! -e $tmp/p8/sudo.log ]]'

# 2g. distros outside the table: exact command, exit 1, never run
env_for n1
nzbin $tmp/n1/bin; fake_exe $tmp/n1/bin nix-env
out=$(PATH=$tmp/n1/bin /bin/sh $FEFO_ROOT/install.sh </dev/null 2>&1); rcn1=$?
t "nixos: nix profile command + alternative" '(( $rcn1 == 1 )) && [[ $out == *"nix profile install nixpkgs#zsh"* ]] && [[ $out == *"nix-env -iA nixpkgs.zsh"* ]]'
out=$(PATH=$tmp/n1/bin /bin/sh $FEFO_ROOT/install.sh --install-deps </dev/null 2>&1); rcn1b=$?
t "nixos: --install-deps still refuses" '(( $rcn1b == 1 )) && [[ $out == *"nix profile install nixpkgs#zsh"* ]]'

env_for n2
nzbin $tmp/n2/bin; fake_uname $tmp/n2/bin FreeBSD
out=$(PATH=$tmp/n2/bin /bin/sh $FEFO_ROOT/install.sh </dev/null 2>&1); rcn2=$?
t "freebsd: pkg install command" '(( $rcn2 == 1 )) && [[ $out == *"pkg install -y zsh"* ]]'

env_for n3
nzbin $tmp/n3/bin
out=$(PATH=$tmp/n3/bin PREFIX=/data/data/com.termux/files/usr /bin/sh $FEFO_ROOT/install.sh </dev/null 2>&1); rcn3=$?
t "termux: pkg install command" '(( $rcn3 == 1 )) && [[ $out == *"pkg install -y zsh"* ]]'

# 3. tarball install (offline, file://)
env_for c
mkpkg $tmp/c/pkg '2 (test)' v1
tgz=$tmp/c/fefo.tgz; (cd $tmp/c/pkg && tar -czf $tgz FEFO)
FEFO_INSTALL_TARBALL=file://$tgz zsh $FEFO_ROOT/install.zsh --dir $tmp/c/fefo ${=IN} >$tmp/c.out 2>&1
t "tarball: bin/fefo exists" '[[ -x $tmp/c/fefo/bin/fefo && -f $tmp/c/fefo/share/fefo.zsh ]]'
t "tarball: no .git" '[[ ! -e $tmp/c/fefo/.git ]]'
t "tarball: link to downloaded" '[[ $(readlink $HOME/.local/bin/fefo) == $tmp/c/fefo/bin/fefo ]]'
FEFO_INSTALL_TARBALL=file://$tgz zsh $FEFO_ROOT/install.zsh --dir $tmp/c/fefo ${=IN} >/dev/null 2>&1
t "tarball: re-install ok, no leftovers" '[[ -f $tmp/c/fefo/bin/fefo && ! -e $tmp/c/fefo.old ]]'
zsh $FEFO_ROOT/install.zsh --uninstall --yes >/dev/null 2>&1
t "uninstall: downloaded FEFO removed" '[[ ! -e $tmp/c/fefo ]]'
t "uninstall: link, block, helper gone" '[[ ! -e $HOME/.local/bin/fefo && ! -e $XDG_DATA_HOME/fefo && ! -e $XDG_DATA_HOME/fefo/install-cache ]]'

# 3c. bash login shell: .profile block, idempotent, removed on uninstall with the zshrc one
env_for pf
SHELL=/bin/bash zsh $FEFO_ROOT/install.zsh --from $FEFO_ROOT $IN >/dev/null 2>&1
t "profile: sources fefo.sh" 'grep -q "\. \"$H/fefo.sh\"" $HOME/.profile'
t "profile: PATH exported" 'grep -q "^export PATH=\"$HOME/.local/bin:" $HOME/.profile'
t "profile: no zshrc block" '[[ ! -e $HOME/.zshrc ]]'
SHELL=/bin/bash zsh $FEFO_ROOT/install.zsh --from $FEFO_ROOT $IN >/dev/null 2>&1
t "profile: idempotent" '(( $(grep -c "^# >>> fefo >>>" $HOME/.profile) == 1 ))'
SHELL=/bin/zsh zsh $FEFO_ROOT/install.zsh --from $FEFO_ROOT $IN >/dev/null 2>&1
t "profile: zsh install keeps it, adds zshrc" 'grep -q "^# >>> fefo >>>" $HOME/.profile && grep -q "^# >>> fefo >>>" $HOME/.zshrc'
zsh $FEFO_ROOT/install.zsh --uninstall --yes >/dev/null 2>&1
t "profile: uninstall removes both blocks" '! grep -q "fefo" $HOME/.profile && ! grep -q "fefo" $HOME/.zshrc'

# 3d. ZDOTDIR (Alpine zshenv) must not move the POSIX .profile
env_for zd
mkdir -p $tmp/zd/zdot
SHELL=/bin/bash ZDOTDIR=$tmp/zd/zdot zsh $FEFO_ROOT/install.zsh --from $FEFO_ROOT $IN >/dev/null 2>&1
t "zdotdir: .profile stays in HOME" 'grep -q "^# >>> fefo >>>" $HOME/.profile'
t "zdotdir: no .profile in ZDOTDIR" '[[ ! -e $tmp/zd/zdot/.profile ]]'
zsh $FEFO_ROOT/install.zsh --uninstall --yes >/dev/null 2>&1
t "zdotdir: uninstall removes HOME .profile block" '! grep -q "fefo" $HOME/.profile'

# 3b. a real tarball carries everything bin/fefo needs
env_for r
git -c safe.directory="$FEFO_ROOT" -C $FEFO_ROOT archive --format=tar.gz --prefix=FEFO/ -o $tmp/r.tgz HEAD
FEFO_INSTALL_TARBALL=file://$tmp/r.tgz zsh $FEFO_ROOT/install.zsh --dir $tmp/r/fefo ${=IN} >/dev/null 2>&1
t "tarball: lib, templates, share, .agents, .opencode copied" '[[ -x $tmp/r/fefo/bin/fefo && -f $tmp/r/fefo/lib/core.zsh && -f $tmp/r/fefo/lib/cmd.zsh && -f $tmp/r/fefo/templates/AGENTS.md && -f $tmp/r/fefo/share/fefo.zsh && -d $tmp/r/fefo/.agents/skills && -d $tmp/r/fefo/.opencode/agents ]]'

# 4. --update: atomic swap, config/zshrc kept, git checkout refused
env_for u
mkpkg $tmp/u/old '2 (test)' old
tgz1=$tmp/u/old.tgz; (cd $tmp/u/old && tar -czf $tgz1 FEFO)
FEFO_INSTALL_TARBALL=file://$tgz1 zsh $FEFO_ROOT/install.zsh --dir $tmp/u/fefo ${=IN} >/dev/null 2>&1
mkdir -p $XDG_CONFIG_HOME/fefo
print -r -- 'mine' > $XDG_CONFIG_HOME/fefo/keep
print -r -- 'mine 1' > $XDG_CONFIG_HOME/fefo/config.zsh
cp $HOME/.zshrc $tmp/u/zshrc.before
mkpkg $tmp/u/new '9.9 (test)' new
rm -f $tmp/u/new/FEFO/lib/marker
print -r -- 'new' > $tmp/u/new/FEFO/lib/only-new
print -r -- '# updated helper' >> $tmp/u/new/FEFO/share/fefo.zsh
tgz2=$tmp/u/new.tgz; (cd $tmp/u/new && tar -czf $tgz2 FEFO)
FEFO_INSTALL_TARBALL=file://$tgz2 zsh $tmp/u/fefo/install.zsh --update >$tmp/u/up.out 2>&1
rc=$?
t "update: rc 0" '(( $rc == 0 ))'
t "update: version printed" 'grep -q "fefo 9.9 (test)" $tmp/u/up.out'
t "update: tree swapped" '[[ -f $tmp/u/fefo/lib/only-new && ! -e $tmp/u/fefo/lib/marker && ! -e $tmp/u/fefo.old ]]'
t "update: config kept" '[[ $(<$XDG_CONFIG_HOME/fefo/keep) == mine && -f $XDG_CONFIG_HOME/fefo/config.zsh ]]'
t "update: zshrc untouched" 'cmp -s $HOME/.zshrc $tmp/u/zshrc.before'
t "update: helper refreshed" 'grep -q "# updated helper" $H/fefo.zsh'

# piped install.sh --update must update the installed tree, not its temp extraction
env_for p
mkpkg $tmp/p/old '2 (test)' old
tgz1p=$tmp/p/old.tgz; (cd $tmp/p/old && tar -czf $tgz1p FEFO)
FEFO_INSTALL_TARBALL=file://$tgz1p zsh $FEFO_ROOT/install.zsh --dir $tmp/p/fefo ${=IN} >/dev/null 2>&1
(cd $tmp/p && cat $FEFO_ROOT/install.sh | FEFO_INSTALL_TARBALL=file://$tgz2 sh -s -- --update >$tmp/p/piped.out 2>&1)
t "update: piped install.sh updates the install" '[[ -f $tmp/p/fefo/lib/only-new && ! -e $tmp/p/fefo/lib/marker ]] && grep -q "fefo 9.9 (test)" $tmp/p/piped.out'

env_for g
mkdir -p $tmp/g/fefo/bin $tmp/g/fefo/.git
print -r -- "#!/usr/bin/env zsh" "print 'fefo 3 (test)'" > $tmp/g/fefo/bin/fefo; chmod +x $tmp/g/fefo/bin/fefo
out=$(FEFO_INSTALL_TARBALL=file://$tgz2 zsh $FEFO_ROOT/install.zsh --update --dir $tmp/g/fefo 2>&1); rc=$?
t "update: refuses git checkout" '(( $rc != 0 )) && [[ $out == *"git checkout"* ]] && [[ ! -e $tmp/g/fefo/lib ]]'

# uninstall keeps --from checkout
env_for a
zsh $FEFO_ROOT/install.zsh --uninstall --yes >/dev/null 2>&1
t "uninstall: --from checkout kept" '[[ -f $FEFO_ROOT/bin/fefo ]]'
t "uninstall: from link/block/helper gone" '[[ ! -e $HOME/.local/bin/fefo && ! -e $XDG_DATA_HOME/fefo && ! -e $XDG_DATA_HOME/fefo/install-cache ]]'

# 5. shell: OPENCODE_CONFIG/FEFO_WORKSPACE from the current directory
env_for e
src="source $FEFO_ROOT/share/fefo.zsh; print -r -- \${FEFO_WORKSPACE:-none}; print -r -- \${OPENCODE_CONFIG:-none}"
ws=$tmp/e/ws; mkdir -p $ws/.fefo $XDG_CONFIG_HOME/fefo
printf 'fefo 2\nworkspace E\n' > $ws/.fefo/workspace.zsh
print -r -- '{}' > $ws/.fefo/federation.json
print -r -- $ws > $XDG_CONFIG_HOME/fefo/workspace # stale pointer: must be ignored
zsh -c "cd $ws; $src" > $tmp/e/on.out
t "shell: cwd exports federation" '[[ $(sed -n 1p $tmp/e/on.out) == $ws && $(sed -n 2p $tmp/e/on.out) == $ws/.fefo/federation.json ]]'
OPENCODE_CONFIG=/custom/config zsh -c "cd $ws; $src" > $tmp/e/preset.out
t "shell: preset OPENCODE_CONFIG untouched" '[[ $(sed -n 1p $tmp/e/preset.out) == none && $(sed -n 2p $tmp/e/preset.out) == /custom/config ]]'
rm -f $ws/.fefo/federation.json
zsh -c "cd $ws; $src" > $tmp/e/nofed.out
t "shell: no federation.json, nothing" '[[ $(sed -n 1p $tmp/e/nofed.out) == none && $(sed -n 2p $tmp/e/nofed.out) == none ]]'
zsh -c "cd $tmp; $src" > $tmp/e/outside.out
t "shell: unrelated dir, nothing" '[[ $(sed -n 1p $tmp/e/outside.out) == none && $(sed -n 2p $tmp/e/outside.out) == none ]]'
rm -f $XDG_CONFIG_HOME/fefo/workspace
t "completion: current commands" 'grep -q "init:create or reconfigure" $FEFO_ROOT/share/fefo.zsh && grep -q "update:update FEFO" $FEFO_ROOT/share/fefo.zsh && grep -q "vault:build code vaults" $FEFO_ROOT/share/fefo.zsh'
t "completion: dropped commands" '! grep -q "add:add repo\|model:set model policy\|agents:install agents\|status:show workspace status" $FEFO_ROOT/share/fefo.zsh'
t "completion: no --flag=value specs" '! sed -n "/^_fefo()/,/^}/p" $FEFO_ROOT/share/fefo.zsh | grep -qE -- "--(name|query|out|port|repo)="'
t "completion: graph flags" 'grep -qE "graph\) _arguments .*--query.*--out" $FEFO_ROOT/share/fefo.zsh'
t "completion: no tcp flags" '! grep -qE -- "--port|--open" $FEFO_ROOT/share/fefo.zsh'

# 5b. share/fefo.sh: same federation export for POSIX shells
env_for s
ws=$tmp/s/ws; mkdir -p $ws/.fefo $XDG_CONFIG_HOME/fefo
printf 'fefo 2\nworkspace S\n' > $ws/.fefo/workspace.zsh
print -r -- '{}' > $ws/.fefo/federation.json
print -r -- $ws > $XDG_CONFIG_HOME/fefo/workspace # stale pointer: must be ignored
src=". $FEFO_ROOT/share/fefo.sh; printf '%s\n%s\n' \"\${FEFO_WORKSPACE:-none}\" \"\${OPENCODE_CONFIG:-none}\""
sh -c "cd $ws; $src" > $tmp/s/on.out
t "sh: cwd exports federation" '[[ $(sed -n 1p $tmp/s/on.out) == $ws && $(sed -n 2p $tmp/s/on.out) == $ws/.fefo/federation.json ]]'
OPENCODE_CONFIG=/custom/config sh -c "cd $ws; $src" > $tmp/s/preset.out
t "sh: preset OPENCODE_CONFIG untouched" '[[ $(sed -n 1p $tmp/s/preset.out) == none && $(sed -n 2p $tmp/s/preset.out) == /custom/config ]]'
rm -f $ws/.fefo/federation.json
sh -c "cd $ws; $src" > $tmp/s/nofed.out
t "sh: no federation.json, nothing" '[[ $(sed -n 1p $tmp/s/nofed.out) == none && $(sed -n 2p $tmp/s/nofed.out) == none ]]'
sh -c "cd $tmp; $src" > $tmp/s/outside.out
t "sh: unrelated dir, nothing" '[[ $(sed -n 1p $tmp/s/outside.out) == none && $(sed -n 2p $tmp/s/outside.out) == none ]]'
rm -f $XDG_CONFIG_HOME/fefo/workspace

print "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]]
