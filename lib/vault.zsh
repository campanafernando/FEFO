# lib/vault.zsh — code vaults: markdown notes + graph.tsv records built from a tracked ref (no checkout)
emulate -L zsh
setopt local_options extended_glob no_unset pipe_fail typeset_silent

zmodload zsh/datetime 2>/dev/null
zmodload zsh/stat 2>/dev/null

typeset -ga _FEFO_VAULT_DIRTY=()
typeset -ga _FEFO_VAULT_RECS=()
typeset -ga _FEFO_VAULT_TMPS=()
typeset -ga _LOG_TEXT=() _LOG_SHORT=() _LOG_LABEL=() _LOG_MODS=()
typeset -g  _FEFO_VAULT_LOCK=""

_fefo_vault_cleanup() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local t
  for t in "${_FEFO_VAULT_TMPS[@]}"; do
    [[ -n $t ]] && rm -rf -- "$t"
  done
  _FEFO_VAULT_TMPS=()
  [[ -n $_FEFO_VAULT_LOCK ]] && rmdir -- "$_FEFO_VAULT_LOCK" 2>/dev/null
  _FEFO_VAULT_LOCK=""
  return 0
}

# top-level source extensions
_fefo_vault_src_exts=(py ts tsx js jsx dart go rb java kt rs php)

_fefo_vault_is_src() {  # $1 relpath
  local e=${1:e} x
  for x in "${_fefo_vault_src_exts[@]}"; do
    [[ $e == $x ]] && return 0
  done
  return 1
}

_fefo_vault_skip() {  # $1 relpath → 0 if skipped
  local p=$1 c base
  local -a parts=(${(s:/:)p})
  for c in "${parts[@]}"; do
    case $c in
      tests|test|__tests__|migrations|venv|.venv|node_modules|dist|build|coverage|__pycache__) return 0 ;;
    esac
  done
  base=${p:t}
  case $base in
    test_*.py|*_test.py|tests.py|*.spec.*|*.test.*) return 0 ;;
  esac
  return 1
}

# write target only if content changed; content $2 (newline-terminated)
_fefo_vault_write() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local target=$1 content=$2 tmp
  if ! mkdir -p "${target:h}" 2>/dev/null; then
    _fefo_warn "write failed: $target"
    return 1
  fi
  if ! tmp=$(mktemp "${target:h}/.vault.XXXXXX"); then
    _fefo_warn "write failed: $target"
    return 1
  fi
  if ! print -rn -- "$content" > "$tmp"; then
    rm -f "$tmp"
    _fefo_warn "write failed: $target"
    return 1
  fi
  if [[ -f $target ]] && cmp -s "$target" "$tmp"; then rm -f "$tmp"; return 0; fi
  if ! mv -f "$tmp" "$target"; then
    rm -f "$tmp"
    _fefo_warn "write failed: $target"
    return 1
  fi
  return 0
}

_fefo_vault_clean() {  # strip pipes, trim, strip leading '# '
  local s=${1//|/}
  s=${s##[[:space:]]##}; s=${s%%[[:space:]]##}
  s=${s#\# }
  print -r -- "$s"
}

_fefo_vault_flat() {  # $1 → REPLY with tabs/newlines as spaces
  local s=$1
  s=${s//$'\t'/ }
  s=${s//$'\n'/ }
  s=${s//$'\r'/ }
  REPLY=$s
}

# ---------- graph.tsv records (§6), layer=code ----------

_fefo_vault_rec_node() {  # id kind label path line
  local id=$1 kind=$2 label=$3 npath=$4 line=$5
  _fefo_vault_flat "$id"; id=$REPLY
  _fefo_vault_flat "$label"; label=$REPLY
  _fefo_vault_flat "$npath"; npath=$REPLY
  _FEFO_VAULT_RECS+=("N"$'\t'"$id"$'\t'"$kind"$'\t'"code"$'\t'"$label"$'\t'"$npath"$'\t'"${line:-1}")
}

_fefo_vault_rec_edge() {  # src dst kind
  local s=$1 t=$2
  _fefo_vault_flat "$s"; s=$REPLY
  _fefo_vault_flat "$t"; t=$REPLY
  _FEFO_VAULT_RECS+=("E"$'\t'"$s"$'\t'"$t"$'\t'"$3")
}

# ---------- ref resolution ----------

_fefo_vault_repo_dir() {  # $1 ws $2 name → REPLY abs repo dir
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local rpath=.
  if (( ${+FEFO_R_PATH} )) && [[ -n ${FEFO_R_PATH[$2]:-} ]]; then rpath=${FEFO_R_PATH[$2]}; fi
  if [[ $rpath == /* ]]; then REPLY=${rpath:A}; else REPLY=${1:A}/${rpath}; fi
  REPLY=${REPLY:A}
}

_fefo_vault_ref() {  # $1 ws $2 name → "<ref> <sha>"; 1 when the repo has no usable ref
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local ws=$1 name=$2 repo out line nm sym sha want="" cand=""
  _fefo_vault_repo_dir "$ws" "$name"
  repo=$REPLY
  git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || return 1
  if (( ${+FEFO_R_REF} )); then want=${FEFO_R_REF[$name]:-}; fi
  typeset -A rsha rsym
  out=$(git -C "$repo" for-each-ref --format='%(refname)%09%(symref)%09%(objectname)' refs/remotes/origin 2>/dev/null)
  for line in ${(f)out}; do
    [[ -n $line ]] || continue
    nm=${line%%$'\t'*}; line=${line#*$'\t'}
    sym=${line%%$'\t'*}; sha=${line#*$'\t'}
    nm=${nm#refs/remotes/}
    rsha[$nm]=$sha
    [[ -n $sym ]] && rsym[$nm]=${sym#refs/remotes/}
  done
  if [[ -n $want ]]; then
    if [[ -n ${rsha[origin/$want]:-} ]]; then
      print -r -- "origin/$want ${rsha[origin/$want]}"
      return 0
    fi
    sha=$(git -C "$repo" rev-parse --verify --quiet "${want}^{commit}" 2>/dev/null) || return 1
    print -r -- "$want $sha"
    return 0
  fi
  if [[ -n ${rsha[origin/develop]:-} ]]; then
    cand=origin/develop
  elif [[ -n ${rsha[origin/HEAD]:-} ]]; then
    cand=${rsym[origin/HEAD]:-origin/HEAD}
    [[ -n ${rsha[$cand]:-} ]] || cand=origin/HEAD
  elif [[ -n ${rsha[origin/main]:-} ]]; then
    cand=origin/main
  elif [[ -n ${rsha[origin/master]:-} ]]; then
    cand=origin/master
  fi
  if [[ -n $cand ]]; then
    print -r -- "$cand ${rsha[$cand]}"
    return 0
  fi
  sha=$(git -C "$repo" rev-parse --verify --quiet 'HEAD^{commit}' 2>/dev/null) || return 1
  print -r -- "HEAD $sha"
}

_fefo_vault_enabled() {  # $1 name → 0 unless the manifest sets vault=off
  if (( ${+FEFO_R_VAULT} )) && [[ -n ${FEFO_R_VAULT[$1]:-} ]]; then
    case ${FEFO_R_VAULT[$1]} in
      0|off|no|false) return 1 ;;
    esac
  fi
  return 0
}

# ---------- per-file scanning (zsh builtins over the extracted sha) ----------

_fefo_vault_is_models_file() {  # $1 relpath → 0 for models*.py or a models/ package
  local base=${1:t} parent=${1:h:t}
  [[ $base == models* ]] && return 0
  [[ $parent == models ]] && return 0
  return 1
}

_fefo_vault_model_base() {  # $1 class base list → 0 for a Django Model base
  local b last
  local -a bases=(${(s:,:)1})
  for b in "${bases[@]}"; do
    b=${b##[[:space:]]##}; b=${b%%[[:space:]]##}
    [[ -n $b ]] || continue
    last=${b##*.}
    case $last in
      *Serializer|*ViewSet|*Form|*Admin) return 1 ;;
    esac
    [[ $last == *Model ]] && return 0
  done
  return 1
}

typeset -ga _VS_DEFS _VS_MODELS _VS_ROUTES _VS_ROUTE_META

_fefo_vault_scan_file() {  # $1 disk path $2 ext $3 relpath → _VS_* arrays
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local disk=$1 ext=$2 rel=$3
  local is_models=0
  _fefo_vault_is_models_file "$rel" && is_models=1
  local -a lines
  lines=("${(@f)$(< "$disk")}")
  local n=${#lines} i=0 l j chunk rest q route view verb label nm
  local verbs='get post put delete patch options head trace'
  local xverbs='get post put delete patch options head all use'
  _VS_DEFS=(); _VS_MODELS=(); _VS_ROUTES=(); _VS_ROUTE_META=()
  for ((i=1;i<=n;i++)); do
    l=${lines[i]}
    case $ext in
      py)
        if [[ $l == 'class '* ]]; then
          if [[ $l =~ '^class[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)' ]]; then
            nm=$match[1]
            if (( is_models )) && [[ $l =~ '\(([^)]*)\)' ]] && _fefo_vault_model_base "${match[1]}"; then
              _VS_MODELS+=("$nm:$i")
            else
              _VS_DEFS+=("$nm:$i")
            fi
          fi
        elif [[ $l == 'def '* || $l == 'async def '* ]]; then
          if [[ $l =~ '^(async[[:space:]]+)?def[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)' ]]; then
            _VS_DEFS+=("${match[2]}:$i")
          fi
        fi
        ;;
      ts|tsx|js|jsx)
        if [[ $l == 'export '* ]]; then
          if [[ $l =~ '^export[[:space:]]+(default[[:space:]]+)?(function|class|const|interface|type)[[:space:]]+([A-Za-z_$][A-Za-z0-9_$]*)' ]]; then
            _VS_DEFS+=("${match[3]}:$i")
          fi
        fi
        ;;
      dart)
        if [[ $l == (class|enum|mixin|extension)' '* ]]; then
          if [[ $l =~ '^(class|enum|mixin|extension)[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)' ]]; then
            _VS_DEFS+=("${match[2]}:$i")
          fi
        fi
        ;;
      go)
        if [[ $l == 'func '* || $l == 'type '* ]]; then
          if [[ $l =~ '^func[[:space:]]+\([^)]*\)[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)' ]]; then
            _VS_DEFS+=("${match[1]}:$i")
          elif [[ $l =~ '^func[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)' ]]; then
            _VS_DEFS+=("${match[1]}:$i")
          elif [[ $l =~ '^type[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)' ]]; then
            _VS_DEFS+=("${match[1]}:$i")
          fi
        fi
        ;;
    esac
    [[ $l == *'path('* || $l == *'router.'* || $l == *'@app.'* || $l == *'@router.'* ]] || continue
    # django path()/re_path()
    if [[ $l == *'path('* ]]; then
      chunk=$l; j=$i
      while (( j < n && j < i+5 )) && [[ $chunk != *')'* ]]; do
        (( j++ )); chunk+=" ${lines[j]:-}"
      done
      rest=${chunk#*path\(}
      rest=${rest##[[:space:]]##}
      q=${rest[1]:-}
      if [[ $q == \" || $q == \' ]]; then
        rest=${rest[2,-1]}
        if [[ $rest == *$q* ]]; then
          route=${rest%%$q*}
          rest=${rest#*$q}; rest=${rest##[[:space:]]##}
          if [[ $rest == ,* ]]; then
            rest=${rest[2,-1]}; rest=${rest##[[:space:]]##}
            view=${rest%%,*}; view=${view%%)*}; view=${view%%[[:space:]]##}
            label=$route
            _VS_ROUTES+=("- $label → $view")
            [[ -n $label ]] && _VS_ROUTE_META+=("$i"$'\t'"$label")
          fi
        fi
      fi
    fi
    # DRF router.register()
    if [[ $l == *'router.register('* ]]; then
      rest=${l#*router.register\(}; rest=${rest##[[:space:]]##}
      rest=${rest#r}
      q=${rest[1]:-}
      if [[ $q == \" || $q == \' ]]; then
        rest=${rest[2,-1]}
        if [[ $rest == *$q* ]]; then
          route=${rest%%$q*}
          rest=${rest#*$q}; rest=${rest##[[:space:]]##}
          if [[ $rest == ,* ]]; then
            rest=${rest[2,-1]}; rest=${rest##[[:space:]]##}
            view=${rest%%,*}; view=${view%%)*}; view=${view%%[[:space:]]##}
            label=$route
            _VS_ROUTES+=("- $label → $view")
            [[ -n $label ]] && _VS_ROUTE_META+=("$i"$'\t'"$label")
          fi
        fi
      fi
    fi
    # FastAPI @app/@router.<verb>()
    local hit=0
    for verb in ${=verbs}; do
      if [[ $l == *@app.$verb\(* || $l == *@router.$verb\(* ]]; then
        hit=1
        rest=${l#*$verb\(}; rest=${rest##[[:space:]]##}
        q=${rest[1]:-}; route=""
        if [[ $q == \" || $q == \' ]]; then
          rest=${rest[2,-1]}
          [[ $rest == *$q* ]] && route=${rest%%$q*}
        fi
        view=""; j=$i+1
        while (( j <= n && j < i+6 )); do
          if [[ ${lines[j]} =~ '^[[:space:]]*(async[[:space:]]+)?def[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)' ]]; then
            view=${match[2]}; break
          fi
          (( j++ ))
        done
        label="${verb:u} $route"
        _VS_ROUTES+=("- $label → $view")
        [[ -n $route ]] && _VS_ROUTE_META+=("$i"$'\t'"$label")
        break
      fi
    done
    (( hit )) && continue
    # express router.<verb>()
    for verb in ${=xverbs}; do
      if [[ $l == *router.$verb\(* ]]; then
        rest=${l#*router.$verb\(}; rest=${rest##[[:space:]]##}
        q=${rest[1]:-}; route=""
        if [[ $q == \" || $q == \' ]]; then
          rest=${rest[2,-1]}
          [[ $rest == *$q* ]] && route=${rest%%$q*}
        fi
        view=""
        rest=${rest#*,}; rest=${rest##[[:space:]]##}
        view=${rest%%,*}; view=${view%%)*}; view=${view%%[[:space:]]##}
        label="${verb:u} $route"
        _VS_ROUTES+=("- $label → $view")
        [[ -n $route ]] && _VS_ROUTE_META+=("$i"$'\t'"$label")
        break
      fi
    done
  done
}

# ---------- module edges ----------

_fefo_vault_file_module() {  # $1 relpath → module + REPLY; modlist global
  local f=$1 m best=""
  local -a mods=(${(f)_fefo_vault_modlist})
  for m in "${mods[@]}"; do
    [[ -n $m ]] || continue
    if [[ $f == $m/* ]]; then
      (( ${#m} > ${#best} )) && best=$m
    fi
  done
  REPLY=$best
}

_fefo_vault_match_module() {  # $1 slash path → longest-prefix module + REPLY
  local p=$1 m best=""
  while [[ $p == ./* ]]; do p=${p#./}; done
  p=${p%/}; [[ $p == . || -z $p ]] && p=""
  local -a mods=(${(f)_fefo_vault_modlist})
  for m in "${mods[@]}"; do
    [[ -n $m ]] || continue
    if [[ $p == $m || $p == $m/* ]]; then
      (( ${#m} > ${#best} )) && best=$m
    fi
  done
  REPLY=$best
}

_fefo_vault_resolve_py() {  # $1 base $2 cur module → prints slash path
  local base=$1 cur=$2 S=/
  if [[ $base == .* ]]; then
    local dots=${base%%[^.]*}
    local rest=${base#$dots}
    local nd=${#dots}
    local dir=$cur
    rest=${rest##[[:space:]]##}
    while (( nd > 1 )); do dir=${dir:h}; (( nd-- )); done
    if [[ $dir == . ]]; then dir=""; fi
    if [[ -n $rest ]]; then
      local conv=${rest//./$S}
      if [[ -n $dir ]]; then REPLY=$dir/$conv; else REPLY=$conv; fi
      print -r -- "$REPLY"
    else
      REPLY=${dir:-.}
      print -r -- "$REPLY"
    fi
    return 0
  fi
  REPLY=${base//./$S}
}

_fefo_vault_resolve_js() {  # $1 target $2 cur module → prints slash path
  local t=$1 cur=$2 p=$1 dir=$cur
  if [[ $t == ./* || $t == ../* || $t == . || $t == .. ]]; then
    while [[ $p == ../* || $p == .. ]]; do
      dir=${dir:h}
      if [[ $p == .. ]]; then p=""; break; fi
      p=${p#../}
    done
    [[ $p == ./* ]] && p=${p#./}
    [[ $p == . ]] && p=""
    REPLY=${dir%/}/$p
  else
    REPLY=$t
  fi
}

# ---------- role ----------

_fefo_vault_role() {  # $1 repo base dir $2 module → prints role
  local repo=$1 m=$2 line
  local readme=$repo/$m/README.md
  if [[ -f $readme ]]; then
    while IFS= read -r line || [[ -n $line ]]; do
      [[ ${line##[[:space:]]##} == *[^[:space:]]* ]] || continue
      print -r -- "$(_fefo_vault_clean "$line")"; return 0
    done < "$readme"
  fi
  local apps=$repo/$m/apps.py
  if [[ -f $apps ]]; then
    local re="verbose_name[[:space:]]*=[[:space:]]*[\"']([^\"']+)[\"']"
    while IFS= read -r line || [[ -n $line ]]; do
      if [[ $line =~ $re ]]; then print -r -- "${match[1]}"; return 0; fi
    done < "$apps"
  fi
  local init=$repo/$m/__init__.py
  if [[ -f $init ]]; then
    local started=0 after before dq='"""' sq="'''"
    while IFS= read -r line || [[ -n $line ]]; do
      if (( ! started )); then
        if [[ $line == *$dq* || $line == *$sq* ]]; then
          started=1
          after=${line#*$dq}; after=${after#*$sq}
          if [[ $after == *$dq* || $after == *$sq* ]]; then
            before=${after%%$dq*}; before=${before%%$sq*}
            [[ -n ${before##[[:space:]]##} ]] && { print -r -- "$(_fefo_vault_clean "$before")"; return 0; }
            break
          fi
          if [[ -n ${after##[[:space:]]##} ]]; then
            print -r -- "$(_fefo_vault_clean "$after")"; return 0
          fi
        else
          [[ ${line##[[:space:]]##} == *[^[:space:]]* ]] || continue
          break
        fi
      else
        if [[ $line == *$dq* || $line == *$sq* ]]; then
          before=${line%%$dq*}; before=${before%%$sq*}
          [[ -n ${before##[[:space:]]##} ]] && { print -r -- "$(_fefo_vault_clean "$before")"; return 0; }
          break
        fi
        if [[ -n ${line##[[:space:]]##} ]]; then
          print -r -- "$(_fefo_vault_clean "$line")"; return 0
        fi
      fi
    done < "$init"
  fi
  print -r -- "—"
}

# ---------- recent commits ----------

_fefo_vault_log() {  # $1 repo $2 sha → _LOG_TEXT _LOG_SHORT _LOG_LABEL _LOG_MODS
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  _LOG_TEXT=(); _LOG_SHORT=(); _LOG_LABEL=(); _LOG_MODS=()
  local log l h date subj f m k
  local -A cnt
  local -a order parts
  local cur=0
  log=$(git -C "$1" log -n20 --date=short --format='@@%h%x09%ad%x09%s' --name-only "$2" 2>/dev/null) || log=""
  for l in ${(f)log}; do
    if [[ $l == '@@'* ]]; then
      if (( cur )); then
        parts=()
        for k in "${order[@]}"; do parts+=("$k(${cnt[$k]})"); done
        if (( ${#parts} )); then
          _LOG_TEXT+=("- $h $date $subj — ${(j:, :)parts}")
        else
          _LOG_TEXT+=("- $h $date $subj — no module files")
        fi
        _LOG_SHORT+=("$h"); _LOG_LABEL+=("$h ${subj[1,60]}"); _LOG_MODS+=("${(F)order}")
      fi
      h=${l#@@}
      date=${h#*$'\t'}; h=${h%%$'\t'*}
      subj=${date#*$'\t'}; date=${date%%$'\t'*}
      cnt=(); order=(); cur=1
      continue
    fi
    (( cur )) || continue
    [[ -n $l ]] || continue
    _fefo_vault_file_module "$l"; m=$REPLY
    [[ -n $m ]] || continue
    if (( ${+cnt[$m]} )); then (( cnt[$m]++ )); else cnt[$m]=1; order+=("$m"); fi
  done
  if (( cur )); then
    parts=()
    for k in "${order[@]}"; do parts+=("$k(${cnt[$k]})"); done
    if (( ${#parts} )); then
      _LOG_TEXT+=("- $h $date $subj — ${(j:, :)parts}")
    else
      _LOG_TEXT+=("- $h $date $subj — no module files")
    fi
    _LOG_SHORT+=("$h"); _LOG_LABEL+=("$h ${subj[1,60]}"); _LOG_MODS+=("${(F)order}")
  fi
}

# ---------- contracts ----------

_fefo_vault_contract() {  # $1 relpath → 0 when the file is a contract
  local p=$1
  local -a parts
  if [[ $p =~ '(^|/)(openapi|swagger)[^/]*\.(ya?ml|json)$' ]]; then return 0; fi
  if [[ $p =~ '(^|/)schema\.(ya?ml|json)$' ]]; then
    parts=(${(s:/:)p})
    (( ${#parts} <= 3 )) && return 0
    return 1
  fi
  [[ ${p:t} == openapi-ts.config.* ]] && return 0
  return 1
}

# ---------- per-repo generation ----------

_fefo_vault_repo() {  # $1 ws $2 name $3 changed $4 force
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local ws=$1 name=$2 changed=$3 force=$4
  local rpath=. repo pre="" slug out ref sha short
  if (( ${+FEFO_R_PATH} )) && [[ -n ${FEFO_R_PATH[$name]:-} ]]; then rpath=${FEFO_R_PATH[$name]}; fi
  [[ $rpath != . ]] && pre=${rpath%/}
  _fefo_vault_repo_dir "$ws" "$name"; repo=$REPLY
  slug=$(_fefo_slug "$name")
  out=$ws/docs/vault/$slug-vault

  local rr
  rr=$(_fefo_vault_ref "$ws" "$name") || { _fefo_warn "vault $name: not a git repo, skipped"; return 0; }
  ref=${rr%% *}; sha=${rr#* }

  if (( changed && ! force )) && [[ -f $out/.stamp ]]; then
    local stamp
    stamp=$(<$out/.stamp)
    [[ $stamp == "$ref $sha" ]] && { print -r -- "fefo: vault $name unchanged"; return 0; }
  fi

  _FEFO_VAULT_DIRTY+=("$slug")
  _FEFO_VAULT_RECS=()
  local start=$EPOCHSECONDS
  local writefail=0
  short=${sha[1,7]}

  # tracked files at <sha>: never read the working tree, never write the repo
  local treelist
  treelist=$(git -C "$repo" ls-tree -r --name-only "$sha" 2>/dev/null) || { _fefo_warn "vault $name: cannot read $ref"; return 0; }
  local -a tracked=() kept=() src=()
  tracked=("${(@f)treelist}")
  local f
  for f in "${tracked[@]}"; do
    [[ -n $f ]] || continue
    _fefo_vault_skip "$f" && continue
    kept+=("$f")
    _fefo_vault_is_src "$f" && src+=("$f")
  done

  # ---- module detection: apps.py dirs, else top dirs, else one child module per dir in a single root ----
  local -a appsdirs=() tops=() modules=() comps kids=()
  local -A topn
  local d t best="" bestn=0 child
  for f in "${kept[@]}"; do
    if [[ ${f:t} == apps.py ]]; then
      d=${f:h}
      [[ $d == . ]] && continue
      comps=(${(s:/:)d})
      (( ${#comps} <= 2 )) && appsdirs+=("$d")
    fi
  done
  if (( ${#appsdirs} )); then
    modules=("${(@ou)appsdirs}")
  else
    for f in "${src[@]}"; do
      [[ $f == */* ]] || continue
      t=${f%%/*}
      topn[$t]=$(( ${topn[$t]:-0} + 1 ))
    done
    for t in "${(@k)topn}"; do
      (( topn[$t] > bestn )) && { best=$t; bestn=${topn[$t]}; }
    done
    if [[ -n $best ]] && (( ${#src} > 0 && bestn * 100 >= ${#src} * 80 )); then
      for f in "${src[@]}"; do
        [[ $f == $best/*/* ]] || continue
        child=${f#"$best/"}
        kids+=("$best/${child%%/*}")
      done
      kids=("${(@ou)kids}")
      if (( ${#kids} >= 2 )); then
        modules=("$best" "${kids[@]}")
      fi
    fi
    if (( ${#modules} == 0 )); then
      for f in "${src[@]}"; do
        [[ $f == */* ]] || continue
        tops+=("${f%%/*}")
      done
      modules=("${(@ou)tops}")
    fi
  fi
  typeset -g _fefo_vault_modlist="${(F)modules}"

  # A repo whose source files all sit at the root has no directory to name as a
  # module, so the vault would be silently empty. Say it instead.
  if (( ${#modules} == 0 )) && (( ${#src} > 0 )); then
    _fefo_warn "vault $name: ${#src} source file(s) only at the repository root; the code layer indexes directories, so this vault has no modules — use git grep in the repo"
  fi

  # ---- extract <sha> outside the repo ----
  local tmp=""
  if (( ${#modules} )); then
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/fefo-vault.XXXXXX") || { _fefo_warn "vault $name: mktemp failed"; return 0; }
    _FEFO_VAULT_TMPS+=("$tmp")
    if ! git -C "$repo" archive --format=tar "$sha" -- "${modules[@]}" 2>/dev/null | tar -xf - -C "$tmp" 2>/dev/null; then
      _fefo_warn "vault $name: archive failed"
      rm -rf -- "$tmp"
      return 0
    fi
  fi

  # ---- per-module scan: definitions, routes, models, records ----
  local -A modfiles modnfiles moddefs modroles modmodels modroutes modfiles_raw
  local -A impfrom_list impby_list impfrom_n impby_n usedfiles
  local m sf ext disk wpath dn rm other2 fm
  for f in "${kept[@]}"; do
    _fefo_vault_file_module "$f"; fm=$REPLY
    [[ -n $fm ]] && modfiles_raw[$fm]+="$f"$'\n'
  done
  for m in "${modules[@]}"; do
    local -a files=() deflines=() routes=() models=()
    [[ -n ${modfiles_raw[$m]:-} ]] && files=("${(@f)modfiles_raw[$m]}")
    files=("${(@ou)files:#}")
    modfiles[$m]="${(F)files}"
    modnfiles[$m]=${#files}
    for sf in "${files[@]}"; do
      _fefo_vault_is_src "$sf" || continue
      ext=${sf:e}
      disk=$tmp/$sf
      [[ -f $disk ]] || continue
      wpath=$sf; [[ -n $pre ]] && wpath=$pre/$sf
      _fefo_vault_scan_file "$disk" "$ext" "$sf"
      local -a allnames
      allnames=("${_VS_DEFS[@]}" "${_VS_MODELS[@]}")
      if (( ${#allnames} )); then
        deflines+=("$wpath — ${(j:, :)allnames}")
      fi
      for dn in "${_VS_DEFS[@]}"; do
        _fefo_vault_rec_node "sym:$slug:$sf#${dn%%:*}" symbol "${dn%%:*}" "$wpath" "${dn##*:}"
        _fefo_vault_rec_edge "mod:$slug:$m" "sym:$slug:$sf#${dn%%:*}" contains
      done
      for dn in "${_VS_MODELS[@]}"; do
        models+=("${dn%%:*} ($wpath:${dn##*:})")
        _fefo_vault_rec_node "model:$slug:$sf#${dn%%:*}" model "${dn%%:*}" "$wpath" "${dn##*:}"
        _fefo_vault_rec_edge "mod:$slug:$m" "model:$slug:$sf#${dn%%:*}" contains
      done
      for dn in "${_VS_ROUTES[@]}"; do routes+=("$dn"); done
      for rm in "${_VS_ROUTE_META[@]}"; do
        _fefo_vault_rec_node "route:$slug:$sf#${rm#*$'\t'}" route "${rm#*$'\t'}" "$wpath" "${rm%%$'\t'*}"
        _fefo_vault_rec_edge "mod:$slug:$m" "route:$slug:$sf#${rm#*$'\t'}" contains
      done
    done
    deflines=("${(@ou)deflines}")
    routes=("${(@ou)routes}")
    models=("${(@ou)models}")
    moddefs[$m]="${(F)deflines}"
    modroutes[$m]="${(F)routes}"
    modmodels[$m]="${(F)models}"
    modroles[$m]="$(_fefo_vault_role "$tmp" "$m")"
  done

  # ---- edges: ONE git grep per repo, parsed in memory ----
  if (( ${#modules} )); then
    local gout line rest ln content base names cur other target resolved resclean q k1 k2
    local curfile="" S=/
    gout=$(git -C "$repo" grep -n -E '^(from|import) |from .' "$sha" 2>/dev/null || true)
    for line in ${(f)gout}; do
      [[ -n $line ]] || continue
      line=${line#"$sha":}
      f=${line%%:*}
      rest=${line#*:}; ln=${rest%%:*}; content=${rest#*:}
      # skip oversized lines: minified lines yield no useful imports and zsh string ops are superlinear on them
      (( ${#content} > 8192 )) && continue
      _fefo_vault_skip "$f" && continue
      _fefo_vault_is_src "$f" || continue
      wpath=$f; [[ -n $pre ]] && wpath=$pre/$f
      if [[ $f != $curfile ]]; then
        curfile=$f
        _fefo_vault_file_module "$f"; cur=$REPLY
      fi
      [[ -n $cur ]] || continue
      ext=${f:e}
      case $ext in
        py)
          if [[ $content =~ '^from[[:space:]]+([.][.]*[A-Za-z_][A-Za-z0-9_.]*|[.]+|[A-Za-z_][A-Za-z0-9_.]*)' ]]; then
            base=${match[1]}; names=""
            if [[ $content == *' import '* ]]; then
              names=${content#* import }
              names=${names%%)*}; names=${names#\(}
              names=${names##[[:space:]]##}; names=${names%%[[:space:]]##}
            fi
            _fefo_vault_resolve_py "$base" "$cur"; resolved=$REPLY
            _fefo_vault_match_module "$resolved"; other=$REPLY
            if [[ -n $other ]]; then
              for nm in ${(s:,:)names}; do
                nm=${nm##[[:space:]]##}; nm=${nm%%[[:space:]]##}
                nm=${nm%% as *}
                [[ -n $nm && $nm != '*' ]] || continue
                k1=$other$'\t'$nm
                usedfiles[$k1]+="$wpath"$'\n'
              done
            fi
            if [[ -n $other && $other != $cur ]]; then
              k1=$cur$'\t'$other; k2=$other$'\t'$cur
              impfrom_n[$k1]=$(( ${impfrom_n[$k1]:-0} + 1 ))
              impfrom_list[$cur]+="$other"$'\n'
              impby_n[$k2]=$(( ${impby_n[$k2]:-0} + 1 ))
              impby_list[$other]+="$cur"$'\n'
            fi
          elif [[ $content =~ '^import[[:space:]]+([A-Za-z_][A-Za-z0-9_.]*)' ]]; then
            base=${match[1]}
            resolved=${base//./$S}
            _fefo_vault_match_module "$resolved"; other=$REPLY
            if [[ -n $other ]]; then
              k1=$other$'\t'${base##*.}
              usedfiles[$k1]+="$wpath"$'\n'
            fi
            if [[ -n $other && $other != $cur ]]; then
              k1=$cur$'\t'$other; k2=$other$'\t'$cur
              impfrom_n[$k1]=$(( ${impfrom_n[$k1]:-0} + 1 ))
              impfrom_list[$cur]+="$other"$'\n'
              impby_n[$k2]=$(( ${impby_n[$k2]:-0} + 1 ))
              impby_list[$other]+="$cur"$'\n'
            fi
          fi
          ;;
        ts|tsx|js|jsx)
          if [[ $content == *from\ * ]]; then
            rest=${content#*from }; rest=${rest##[[:space:]]##}
            q=${rest[1]:-}
            if [[ $q == \" || $q == \' ]]; then
              rest=${rest[2,-1]}
              if [[ $rest == *$q* ]]; then
                target=${rest%%$q*}
                _fefo_vault_resolve_js "$target" "$cur"; resolved=$REPLY
                resclean=${resolved%.*}
                _fefo_vault_match_module "$resolved"; other=$REPLY
                if [[ -z $other ]]; then _fefo_vault_match_module "$resclean"; other=$REPLY; fi
                if [[ -n $other && $other != $cur ]]; then
                  k1=$cur$'\t'$other; k2=$other$'\t'$cur
                  impfrom_n[$k1]=$(( ${impfrom_n[$k1]:-0} + 1 ))
                  impfrom_list[$cur]+="$other"$'\n'
                  impby_n[$k2]=$(( ${impby_n[$k2]:-0} + 1 ))
                  impby_list[$other]+="$cur"$'\n'
                fi
              fi
            fi
          fi
          ;;
      esac
    done
  fi

  # ---- records: repo, modules, imports ----
  _fefo_vault_rec_node "repo:$slug" repo "$slug" "${pre:-.}" 1
  for m in "${modules[@]}"; do
    _fefo_vault_rec_node "mod:$slug:$m" module "$m" "docs/vault/$slug-vault/modules/$m.md" 1
    _fefo_vault_rec_edge "repo:$slug" "mod:$slug:$m" contains
  done
  local imp m2
  for imp in "${(@k)impfrom_n}"; do
    m=${imp%%$'\t'*}; m2=${imp#*$'\t'}
    _fefo_vault_rec_edge "mod:$slug:$m" "mod:$slug:$m2" imports
  done

  # ---- contracts ----
  local cpath
  for f in "${tracked[@]}"; do
    [[ -n $f ]] || continue
    _fefo_vault_contract "$f" || continue
    cpath=$f; [[ -n $pre ]] && cpath=$pre/$f
    _fefo_vault_rec_node "contract:$slug:$f" contract "$f" "$cpath" 1
    _fefo_vault_rec_edge "repo:$slug" "contract:$slug:$f" contains
  done

  # ---- write outputs ----
  local stack=${FEFO_R_STACK[$name]:-generic}
  local -a idx=()
  idx+=("# $name — code vault")
  idx+=("")
  idx+=("repo ${pre:-.} · stack $stack · ref $ref @ $short · generated by fefo vault")
  idx+=("")
  idx+=("| module | role | files | note |")
  idx+=("|---|---|---|---|")
  for m in "${modules[@]}"; do
    idx+=("| $m | $(_fefo_vault_clean "${modroles[$m]:-—}") | ${modnfiles[$m]} | [[modules/$m]] |")
  done
  idx+=("")
  idx+=("## Entry points")
  local -a eps=()
  local e base2
  for f in "${kept[@]}"; do
    base2=${f:t}
    case $f in
      manage.py|package.json|pubspec.yaml|go.mod) eps+=("$f"); continue ;;
    esac
    if [[ $base2 == main.* ]]; then eps+=("$f"); continue; fi
    if [[ $f == */* && ( $base2 == settings.py || $base2 == urls.py ) ]]; then eps+=("$f"); continue; fi
    if [[ $f == cmd/*/main.go ]]; then eps+=("$f"); continue; fi
  done
  eps=("${(@ou)eps}")
  for e in "${eps[@]}"; do idx+=("- ${pre:+$pre/}$e"); done
  idx+=("")
  idx+=("## Commands")
  [[ -n ${FEFO_R_TEST[$name]:-} ]] && idx+=("- test: ${FEFO_R_TEST[$name]}")
  [[ -n ${FEFO_R_LINT[$name]:-} ]] && idx+=("- lint: ${FEFO_R_LINT[$name]}")
  [[ -n ${FEFO_R_BUILD[$name]:-} ]] && idx+=("- build: ${FEFO_R_BUILD[$name]}")
  [[ -n ${FEFO_R_RUN[$name]:-} ]] && idx+=("- run: ${FEFO_R_RUN[$name]}")
  idx+=("")
  idx+=("## How to use")
  idx+=("1. index → module note: read 00-INDEX.md, then modules/<m>.md for files, definitions, routes, models and edges.")
  idx+=("2. path:line: definitions and routes give workspace-relative path and line; open <path> at that line.")
  idx+=("3. usages: git -C ${pre:-.} grep -n inside the files listed")
  idx+=("4. code layer: tracked ref $ref @ $short; uncommitted local work is not in it.")
  _fefo_vault_write "$out/00-INDEX.md" "${(F)idx}"$'\n' || writefail=1

  # ---- module notes ----
  for m in "${modules[@]}"; do
    local -a note=() fromlist=() bylist=() usedlines=()
    note+=("# $m")
    note+=("")
    note+=("Role: ${modroles[$m]:-—}")
    note+=("")
    note+=("## Files (${modnfiles[$m]})")
    local lf
    for lf in ${(f)modfiles[$m]}; do
      [[ -n $lf ]] || continue
      note+=("${pre:+$pre/}$lf")
    done
    note+=("")
    note+=("## Definitions")
    local dl2
    for dl2 in ${(f)moddefs[$m]}; do [[ -n $dl2 ]] && note+=("$dl2"); done
    note+=("")
    note+=("## Routes")
    local rt
    for rt in ${(f)modroutes[$m]}; do [[ -n $rt ]] && note+=("$rt"); done
    note+=("")
    note+=("## Models")
    local ml2
    for ml2 in ${(f)modmodels[$m]}; do [[ -n $ml2 ]] && note+=("- $ml2"); done
    note+=("")
    note+=("## Imports from")
    if [[ -n ${impfrom_list[$m]:-} ]]; then
      local nk
      for other2 in ${(f)impfrom_list[$m]}; do
        [[ -n $other2 ]] || continue
        nk=$m$'\t'$other2
        fromlist+=("- [[modules/$other2]] (${impfrom_n[$nk]:-0})")
      done
      fromlist=("${(@u)fromlist}")
    fi
    if (( ${#fromlist} == 0 )); then note+=("- none"); else note+=("${fromlist[@]}"); fi
    note+=("")
    note+=("## Imported by")
    if [[ -n ${impby_list[$m]:-} ]]; then
      local nk2
      for other2 in ${(f)impby_list[$m]}; do
        [[ -n $other2 ]] || continue
        nk2=$m$'\t'$other2
        bylist+=("- [[modules/$other2]] (${impby_n[$nk2]:-0})")
      done
      bylist=("${(@u)bylist}")
    fi
    if (( ${#bylist} == 0 )); then note+=("- none"); else note+=("${bylist[@]}"); fi
    note+=("")
    note+=("## Used by")
    local uk uname
    local -a ufiles=() shown=()
    for uk in "${(@k)usedfiles}"; do
      [[ ${uk%%$'\t'*} == $m ]] || continue
      uname=${uk#*$'\t'}
      ufiles=("${(@f)usedfiles[$uk]}")
      ufiles=("${(@uo)ufiles[@]:#}")
      shown=("${ufiles[@]:0:10}")
      local extra=""
      (( ${#ufiles} > 10 )) && extra=", …"
      usedlines+=("- $uname → ${(j:, :)shown}$extra")
    done
    usedlines=("${(@o)usedlines}")
    if (( ${#usedlines} )); then note+=("${usedlines[@]}"); else note+=("- none"); fi

    # ---- split guard: >1500 lines → split Definitions per 2nd-level dir ----
    if (( ${#note} > 1500 )); then
      local indefs=0 in2=0 ln2 sub key2
      local -a restdefs=() links=() newnote=()
      local -A subgroups
      subgroups=()
      for ln2 in "${note[@]}"; do
        if [[ $ln2 == '## Definitions' ]]; then indefs=1; continue; fi
        if (( indefs )) && [[ $ln2 == '## '* ]]; then indefs=0; fi
        (( indefs )) && restdefs+=("$ln2")
      done
      local p rel basep
      for ln2 in "${restdefs[@]}"; do
        [[ -n $ln2 ]] || continue
        p=${ln2%% — *}
        basep=$p; [[ -n $pre ]] && basep=${p#$pre/}
        rel=${basep#$m/}
        if [[ $rel == */* ]]; then sub=${rel%%/*}; else sub="_root"; fi
        subgroups[$sub]+="$ln2"$'\n'
      done
      for sub in "${(@ko)subgroups}"; do
        _fefo_vault_write "$out/modules/$m/$sub.md" "# $m/$sub"$'\n\n'"${subgroups[$sub]}" || writefail=1
        links+=("- [[modules/$m/$sub]]")
      done
      for ln2 in "${note[@]}"; do
        if [[ $ln2 == '## Definitions' ]]; then
          in2=1; newnote+=("$ln2"); newnote+=("${links[@]}"); continue
        fi
        if (( in2 )) && [[ $ln2 == '## '* ]]; then in2=0; fi
        (( in2 )) && continue
        newnote+=("$ln2")
      done
      note=("${newnote[@]}")
    fi

    _fefo_vault_write "$out/modules/$m.md" "${(F)note}"$'\n' || writefail=1
  done

  # ---- recent commits + commit records ----
  _fefo_vault_log "$repo" "$sha"
  local -a recent
  recent=("# Recent commits (last 20)" "")
  (( ${#_LOG_TEXT} )) && recent+=("${_LOG_TEXT[@]}")
  _fefo_vault_write "$out/recent.md" "${(F)recent}"$'\n' || writefail=1
  local ci mods
  for (( ci=1; ci<=${#_LOG_SHORT}; ci++ )); do
    _fefo_vault_rec_node "commit:$slug:${_LOG_SHORT[ci]}" commit "${_LOG_LABEL[ci]}" "docs/vault/$slug-vault/recent.md" 1
    for mods in ${(f)_LOG_MODS[ci]}; do
      [[ -n $mods ]] || continue
      _fefo_vault_rec_edge "commit:$slug:${_LOG_SHORT[ci]}" "mod:$slug:$mods" touches
    done
  done

  # ---- records first, stamp last: a failed write keeps the old stamp ----
  local -a recs=()
  local -A seenid
  local rline rid
  for rline in "${(@u)_FEFO_VAULT_RECS}"; do
    if [[ $rline == N$'\t'* ]]; then
      rid=${rline#N$'\t'}; rid=${rid%%$'\t'*}
      [[ -n ${seenid[$rid]:-} ]] && continue
      seenid[$rid]=1
    fi
    recs+=("$rline")
  done
  if (( ${#recs} )); then
    _fefo_vault_write "$out/graph.tsv" "${(F)recs}"$'\n' || writefail=1
  else
    _fefo_vault_write "$out/graph.tsv" "" || writefail=1
  fi
  if (( writefail )); then
    _fefo_warn "vault $name: incomplete write, stamp not updated"
  else
    _fefo_vault_write "$out/.stamp" "$ref $sha"$'\n' || _fefo_warn "vault $name: stamp not updated"
  fi

  [[ -n $tmp ]] && rm -rf -- "$tmp"
  print -r -- "fefo: vault $name (${#modules} modules, $(( EPOCHSECONDS - start ))s)"
}

# ---------- command ----------

_fefo_cmd_vault() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  zmodload zsh/datetime 2>/dev/null
  zmodload zsh/stat 2>/dev/null
  _FEFO_VAULT_DIRTY=()
  _FEFO_VAULT_TMPS=()

  local changed=0 force=0 fetch=0
  local -a names=()
  while (( $# )); do
    case $1 in
      --changed) changed=1; shift ;;
      --force) force=1; shift ;;
      --fetch) fetch=1; shift ;;
      --) shift; names+=("$@"); break ;;
      -*) _fefo_die "unknown flag: $1"; return 2 ;;
      *) names+=("$1"); shift ;;
    esac
  done

  local ws=${FEFO_WS:-}
  if [[ -z $ws ]]; then ws=$(_fefo_root) || return 1; fi
  ws=${ws:A}
  FEFO_WS=$ws; export FEFO_WS

  _fefo_manifest_load "$ws/.fefo/workspace.zsh" || return 1

  # global vault on/off (default on)
  if (( ! ${FEFO_VAULT:-1} )); then return 0; fi

  local -a repos=()
  local r n found
  if (( ${#names} )); then
    for n in "${names[@]}"; do
      found=0
      for r in "${FEFO_REPOS[@]}"; do
        if [[ $r == $n ]]; then repos+=("$r"); found=1; break; fi
      done
      if (( ! found )); then _fefo_die "unknown repo: $n"; return 1; fi
    done
  else
    repos=("${FEFO_REPOS[@]}")
  fi

  # ---- lock: fresh (<30 min) → busy, stale → take over ----
  local lock=$ws/.fefo/.vault.lock got=0
  mkdir -p "$ws/.fefo" 2>/dev/null
  if mkdir -- "$lock" 2>/dev/null; then
    got=1
  else
    local age=0
    local -a lst
    if zstat -A lst +mtime -- "$lock" 2>/dev/null; then
      age=$(( EPOCHSECONDS - lst[1] ))
    fi
    if (( age >= 1800 )); then
      rmdir -- "$lock" 2>/dev/null
      mkdir -- "$lock" 2>/dev/null && got=1
    fi
  fi
  if (( ! got )); then
    print -r -- "fefo: vault busy"
    return 0
  fi
  _FEFO_VAULT_LOCK=$lock
  trap '_fefo_vault_cleanup' EXIT INT TERM HUP

  # ---- --fetch: refresh remote refs first; failure warns and continues ----
  if (( fetch )); then
    local rp
    for r in "${repos[@]}"; do
      _fefo_vault_enabled "$r" || continue
      _fefo_vault_repo_dir "$ws" "$r"; rp=$REPLY
      git -C "$rp" remote get-url origin >/dev/null 2>&1 || continue
      git -C "$rp" fetch --quiet origin || _fefo_warn "fetch $r failed"
    done
  fi

  for r in "${repos[@]}"; do
    _fefo_vault_enabled "$r" || continue
    _fefo_vault_repo "$ws" "$r" "$changed" "$force"
  done

  # gitignore via gen-method (idempotent)
  _fefo_ensure_gitignore || _fefo_warn "gitignore update failed"

  # ---- graph: rebuild when vaults or business notes moved ----
  local g=$ws/docs/vault/graph.json need=0
  (( force )) && need=1
  (( ${#_FEFO_VAULT_DIRTY} )) && need=1
  if (( ! need )) && [[ ! -f $g ]]; then need=1; fi
  if (( ! need )); then
    local hit d
    hit=$(find "$ws/docs/vault" -name '*-vault' -prune -o -name '*.md' -newer "$g" -print -quit 2>/dev/null)
    [[ -n $hit ]] && need=1
    if (( ! need )); then
      for r in "${repos[@]}"; do
        _fefo_vault_repo_dir "$ws" "$r"
        for d in "$REPLY/docs/vault" "$REPLY/docs/vaults"; do
          [[ -d $d ]] || continue
          hit=$(find "$d" \( -name .obsidian -o -name .git -o -name node_modules \) -prune -o -name '*.md' -newer "$g" -print -quit 2>/dev/null)
          [[ -n $hit ]] && { need=1; break 2; }
        done
      done
    fi
  fi
  if (( need )); then
    # subshell: a graph builder bug (or a lane mismatch) must not abort the vault run
    ( _fefo_graph_build "$ws" ) || _fefo_warn "graph build failed"
  fi

  _fefo_vault_cleanup
  trap - EXIT INT TERM HUP
  return 0
}
