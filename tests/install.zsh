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
  unset XDG_BIN_HOME FEFO_DIR FEFO_MODE FEFO_MODEL FEFO_AGENTS FEFO_HOME OPENCODE_CONFIG FEFO_WORKSPACE
  mkdir -p $HOME
  H=$XDG_DATA_HOME/fefo/share
}
mkpkg() { # dir version marker
  local p=$1
  mkdir -p $p/FEFO/bin $p/FEFO/lib $p/FEFO/share
  cp $FEFO_ROOT/install.zsh $FEFO_ROOT/install.sh $p/FEFO/
  cp $FEFO_ROOT/share/fefo.zsh $p/FEFO/share/
  print -r -- "#!/usr/bin/env zsh" "print 'fefo $2'" > $p/FEFO/bin/fefo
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
t "install.sh <=30 lines" '(( $(wc -l < $FEFO_ROOT/install.sh) <= 30 ))'
t "no template-token garbage" '! grep -nE "<[|]" $FEFO_ROOT/install.sh $FEFO_ROOT/install.zsh $FEFO_ROOT/share/fefo.zsh $FEFO_ROOT/README.md'

# 1. --from checkout (FEFO checkout as source)
env_for a
zsh $FEFO_ROOT/install.zsh --from $FEFO_ROOT $IN >$tmp/a.out 2>&1
t "from: helper copied" '[[ -f $H/fefo.zsh ]]'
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
t "piped sh install" '[[ -L $HOME/.local/bin/fefo && -f $H/fefo.zsh ]]'
t "piped sh ignores cwd install.zsh" '[[ ! -e $HOME/DECOY_RAN ]]'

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

# 3b. a real tarball carries everything bin/fefo needs
env_for r
git -C $FEFO_ROOT archive --format=tar.gz --prefix=FEFO/ -o $tmp/r.tgz HEAD
FEFO_INSTALL_TARBALL=file://$tmp/r.tgz zsh $FEFO_ROOT/install.zsh --dir $tmp/r/fefo ${=IN} >/dev/null 2>&1
t "tarball: lib, templates, share, .agents, .opencode copied" '[[ -x $tmp/r/fefo/bin/fefo && -f $tmp/r/fefo/lib/core.zsh && -f $tmp/r/fefo/lib/cmd.zsh && -f $tmp/r/fefo/templates/AGENTS.md && -f $tmp/r/fefo/share/fefo.zsh && -d $tmp/r/fefo/.agents/skills && -d $tmp/r/fefo/.opencode/agents ]]'

# 4. --update: atomic swap, config/zshrc kept, git checkout refused
env_for u
mkpkg $tmp/u/old '2 (test)' old
tgz1=$tmp/u/old.tgz; (cd $tmp/u/old && tar -czf $tgz1 FEFO)
FEFO_INSTALL_TARBALL=file://$tgz1 zsh $FEFO_ROOT/install.zsh --dir $tmp/u/fefo ${=IN} >/dev/null 2>&1
mkdir -p $XDG_CONFIG_HOME/fefo
print -r -- $tmp/u/ws > $XDG_CONFIG_HOME/fefo/workspace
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
t "update: config kept" '[[ $(<$XDG_CONFIG_HOME/fefo/workspace) == $tmp/u/ws && -f $XDG_CONFIG_HOME/fefo/config.zsh ]]'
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

# 5. shell: OPENCODE_CONFIG/FEFO_WORKSPACE from the workspace pointer file
env_for e
src="source $FEFO_ROOT/share/fefo.zsh; print -r -- \${FEFO_WORKSPACE:-none}; print -r -- \${OPENCODE_CONFIG:-none}"
ws=$tmp/e/ws; mkdir -p $ws/.fefo $XDG_CONFIG_HOME/fefo
print -r -- '{}' > $ws/.fefo/federation.json
print -r -- $ws > $XDG_CONFIG_HOME/fefo/workspace
zsh -c "$src" > $tmp/e/on.out
t "shell: pointer exports federation" '[[ $(sed -n 1p $tmp/e/on.out) == $ws && $(sed -n 2p $tmp/e/on.out) == $ws/.fefo/federation.json ]]'
OPENCODE_CONFIG=/custom/config zsh -c "$src" > $tmp/e/preset.out
t "shell: preset OPENCODE_CONFIG untouched" '[[ $(sed -n 1p $tmp/e/preset.out) == none && $(sed -n 2p $tmp/e/preset.out) == /custom/config ]]'
rm -f $ws/.fefo/federation.json
zsh -c "$src" > $tmp/e/nofed.out
t "shell: no federation.json, nothing" '[[ $(sed -n 1p $tmp/e/nofed.out) == none && $(sed -n 2p $tmp/e/nofed.out) == none ]]'
rm -f $XDG_CONFIG_HOME/fefo/workspace
zsh -c "$src" > $tmp/e/nopointer.out
t "shell: no pointer, nothing" '[[ $(sed -n 1p $tmp/e/nopointer.out) == none && $(sed -n 2p $tmp/e/nopointer.out) == none ]]'
t "completion: current commands" 'grep -q "init:create or reconfigure" $FEFO_ROOT/share/fefo.zsh && grep -q "update:update FEFO" $FEFO_ROOT/share/fefo.zsh && grep -q "vault:build code vaults" $FEFO_ROOT/share/fefo.zsh'
t "completion: dropped commands" '! grep -q "add:add repo\|model:set model policy\|agents:install agents\|status:show workspace status" $FEFO_ROOT/share/fefo.zsh'
t "completion: no --flag=value specs" '! sed -n "/^_fefo()/,/^}/p" $FEFO_ROOT/share/fefo.zsh | grep -qE -- "--(name|query|out|port|repo)="'

print "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]]
