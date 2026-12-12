#!/usr/bin/env zsh
# FEFO know-graph: business notes + code records -> graph.json/graph.tsv, query and viewer.

# ---------- helpers (no forks in hot loops) ----------

_fefo__g_trim() {  # REPLY = $1 without surrounding blanks
  emulate -L zsh; setopt local_options extended_glob no_unset
  local v=${1:-}
  v=${v#"${v%%[![:space:]]*}"}
  v=${v%"${v##*[![:space:]]}"}
  REPLY=$v
}

_fefo__g_esc() {  # REPLY = $1 escaped for a JSON string
  emulate -L zsh; setopt local_options extended_glob no_unset
  local s=${1:-}
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\t'/\\t}
  s=${s//$'\r'/\\r}
  REPLY=$s
}

_fefo__g_normrel() {  # REPLY = normalized relative path (., .. collapsed)
  emulate -L zsh; setopt local_options extended_glob no_unset
  local -a parts=("${(@s:/:)${1:-}}") out=()
  local x
  for x in "${parts[@]}"; do
    [[ -z $x || $x == . ]] && continue
    if [[ $x == .. ]]; then
      (( ${#out} )) && out[-1]=()
    else
      out+=("$x")
    fi
  done
  REPLY="${(j:/:)out}"
}

_fefo__graph_add_node() {  # id kind layer label path line [type]
  local id=$1 kind=$2 layer=$3 label=$4 path=$5 line=${6:-1} type=${7:-}
  [[ -n ${_FG_NODE_SEEN["$id"]+x} ]] && return 0
  _FG_NODE_SEEN["$id"]=1
  local ei=$id el=$label ep=$path
  ei=${ei//\\/\\\\}; ei=${ei//\"/\\\"}
  el=${el//\\/\\\\}; el=${el//\"/\\\"}; el=${el//$'\n'/\\n}; el=${el//$'\t'/\\t}
  ep=${ep//\\/\\\\}; ep=${ep//\"/\\\"}
  local j="{\"id\":\"$ei\",\"kind\":\"$kind\",\"layer\":\"$layer\",\"label\":\"$el\",\"path\":\"$ep\",\"line\":$line"
  if [[ -n $type ]]; then
    local et=$type
    et=${et//\\/\\\\}; et=${et//\"/\\\"}; et=${et//$'\n'/\\n}; et=${et//$'\t'/\\t}
    j+=",\"type\":\"$et\""
  fi
  _FG_NODES+=("$j}")
  _FG_TSV+=("$kind"$'\t'"${label//[$'\t\n']/ }"$'\t'"${path//[$'\t\n']/ }:$line"$'\t'"${id//[$'\t\n']/ }"$'\t'"$layer")
}

_fefo__graph_add_edge() {  # s t kind
  local key="$1|$2|$3"
  [[ -n ${_FG_EDGE_SEEN["$key"]+x} ]] && return 0
  _FG_EDGE_SEEN["$key"]=1
  local s=${1//\\/\\\\} t=${2//\\/\\\\}
  s=${s//\"/\\\"}; t=${t//\"/\\\"}
  _FG_EDGES+=("{\"s\":\"$s\",\"t\":\"$t\",\"kind\":\"$3\"}")
}

# ---------- note index / resolution ----------

_fefo__g_add_note_files() {  # <slug> <vault dir> <workspace-relative prefix>
  emulate -L zsh; setopt local_options extended_glob no_unset
  local slug=$1 dir=$2 prefix=$3
  [[ -d $dir ]] || return 0
  local f
  while IFS= read -r f; do
    [[ -n $f ]] || continue
    _FG_NOTEFILES+=("$f")
    _FG_NOTERELS+=("${f#$dir/}")
    _FG_NOTESLUGS+=("$slug")
    _FG_NOTEPREFIX+=("$prefix")
  done < <(find "$dir" -type d \( -name .obsidian -o -name .git -o -name node_modules -o -name '*-vault' \) -prune -o -type f -name '*.md' -print | command sort)
  return 0
}

_fefo__g_note_resolve() {  # <slug> <rel> <target> -> REPLY "slug:rel"
  emulate -L zsh; setopt local_options extended_glob no_unset
  local slug=$1 target=${3:-}
  REPLY=
  [[ -n $target ]] || return 1
  local cand=$target
  [[ $cand == *.md ]] || cand+=.md
  _fefo__g_normrel "$cand"
  local r=$REPLY base=${${REPLY:t}:r:l}
  [[ -n $r ]] || return 1
  if [[ -n ${_FG_NOTE_BYREL["$slug/$r"]+x} ]]; then REPLY="$slug:$r"; return 0; fi
  if [[ -n ${_FG_NOTE_BYBASE["$slug/$base"]+x} ]]; then REPLY="$slug:${_FG_NOTE_BYBASE["$slug/$base"]}"; return 0; fi
  if [[ -n ${_FG_NOTE_ANYBASE["$base"]+x} ]]; then REPLY=${_FG_NOTE_ANYBASE["$base"]}; return 0; fi
  return 1
}

_fefo__g_about_resolve() {  # <value> -> REPLY = code node id (slugged repo part)
  emulate -L zsh; setopt local_options extended_glob no_unset
  local v=${1:-}
  REPLY=
  [[ -n $v ]] || return 1
  if [[ $v != *:* ]]; then
    local rslug=$(_fefo_slug "$v")
    [[ -n ${_FG_NODE_SEEN["repo:$rslug"]+x} ]] && { REPLY="repo:$rslug"; return 0 }
    return 1
  fi
  local slug=$(_fefo_slug "${v%%:*}") rest=${v#*:}
  if [[ $rest == *\#* ]]; then
    local rp=${rest%%\#*} name=${rest#*\#} id
    for id in "sym:$slug:$rp#$name" "model:$slug:$rp#$name" "route:$slug:$rp#$name"; do
      [[ -n ${_FG_NODE_SEEN["$id"]+x} ]] && { REPLY=$id; return 0 }
    done
    return 1
  fi
  local id
  for id in "contract:$slug:$rest" "mod:$slug:$rest"; do
    [[ -n ${_FG_NODE_SEEN["$id"]+x} ]] && { REPLY=$id; return 0 }
  done
  return 1
}

# ---------- build ----------

_fefo_graph_build() {  # <workspace> [out.json]
  emulate -L zsh; setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local ws=${1:-} out=${2:-}
  [[ -n $ws && -d $ws ]] || { _fefo_die "workspace not found: $ws"; return 1 }
  ws=${ws:A}
  local vaultdir=$ws/docs/vault
  [[ -n $out ]] || out=$vaultdir/graph.json
  mkdir -p "$vaultdir" "${out:h}" 2>/dev/null || return 1

  if (( ! ${#FEFO_REPOS} )); then
    local mf=$ws/.fefo/workspace.zsh
    [[ -f $mf ]] && _fefo_manifest_load "$mf" >/dev/null 2>&1
  fi

  typeset -ga _FG_NODES=() _FG_TSV=() _FG_EDGES=() _FG_NOTEFILES=() _FG_NOTERELS=() _FG_NOTESLUGS=() _FG_NOTEPREFIX=() _FG_LINKS=() _FG_ABOUT=()
  typeset -gA _FG_NODE_SEEN=() _FG_EDGE_SEEN=() _FG_NOTE_BYREL=() _FG_NOTE_BYBASE=() _FG_NOTE_ANYBASE=()

  local wsslug=$(_fefo_slug "${FEFO_NAME:-${ws:t}}")
  local wsname=${FEFO_NAME:-${ws:t}}
  local wslabel=$wsname

  # 1. collect business note files (workspace first, then every manifest repo)
  _fefo__g_add_note_files "$wsslug" "$vaultdir" "docs/vault"
  local slug rpath abs rslug
  for slug in "${FEFO_REPOS[@]}"; do
    rslug=$(_fefo_slug "$slug")
    rpath=${FEFO_R_PATH[$slug]:-}
    [[ -n $rpath ]] || rpath=$slug
    if [[ $rpath == /* ]]; then abs=${rpath:a}; else abs=${${:-$ws/$rpath}:a}; fi
    _fefo__g_add_note_files "$rslug" "$abs/docs/vault" "$rpath/docs/vault"
    _fefo__g_add_note_files "$rslug" "$abs/docs/vaults" "$rpath/docs/vaults"
  done

  # 2. note lookup indexes
  local i rel f base
  for (( i = 1; i <= ${#_FG_NOTEFILES}; i++ )); do
    slug=${_FG_NOTESLUGS[i]}; rel=${_FG_NOTERELS[i]}
    _FG_NOTE_BYREL["$slug/$rel"]=1
    base=${${rel:t}:r:l}
    [[ -n ${_FG_NOTE_BYBASE["$slug/$base"]+x} ]] || _FG_NOTE_BYBASE["$slug/$base"]=$rel
    [[ -n ${_FG_NOTE_ANYBASE["$base"]+x} ]] || _FG_NOTE_ANYBASE["$base"]="$slug:$rel"
  done

  # 3. workspace + repo nodes, containment edges
  local wpath=docs/vault/00-INDEX.md
  [[ -f $ws/$wpath ]] || wpath=.
  _fefo__graph_add_node "ws:$wsslug" workspace business "$wslabel" "$wpath" 1
  for slug in "${FEFO_REPOS[@]}"; do
    rslug=$(_fefo_slug "$slug")
    rpath=${FEFO_R_PATH[$slug]:-}
    [[ -n $rpath ]] || rpath=$slug
    local parent=""
    (( ${+FEFO_R_PARENT} )) && parent=${FEFO_R_PARENT[$slug]:-}
    _fefo__graph_add_node "repo:$rslug" repo business "$rslug" "$rpath" 1
    if [[ -n $parent ]]; then
      _fefo__graph_add_edge "repo:$(_fefo_slug "$parent")" "repo:$rslug" contains
    else
      _fefo__graph_add_edge "ws:$wsslug" "repo:$rslug" contains
    fi
  done

  # 4. notes: node, containment, labels/type, pending links and about refs
  local content nline title ntype label hline body_start j
  for (( i = 1; i <= ${#_FG_NOTEFILES}; i++ )); do
    f=${_FG_NOTEFILES[i]}; rel=${_FG_NOTERELS[i]}; slug=${_FG_NOTESLUGS[i]}
    content=$(<"$f")
    local -a nlines=("${(@f)content}")
    local -a abouts=()
    local n=${#nlines}
    title=""; ntype=""; hline=1; body_start=1
    if [[ ${nlines[1]:-} == '---' ]]; then
      local inabout=0 fl v
      body_start=2
      while (( body_start <= n )) && [[ ${nlines[body_start]:-} != '---' ]]; do
        fl=${nlines[body_start]}
        if (( inabout )); then
          if [[ $fl == [[:space:]]#-[[:space:]]* ]]; then
            v=${fl#*-}
            _fefo__g_trim "$v"; v=$REPLY
            v=${v#\"}; v=${v%\"}; v=${v#\'}; v=${v%\'}
            [[ -n $v ]] && abouts+=("$v")
          else
            inabout=0
          fi
        fi
        if (( ! inabout )); then
          if [[ $fl == title:* ]]; then
            v=${fl#title:}
            _fefo__g_trim "$v"; v=$REPLY
            title=${v#\"}; title=${title%\"}; title=${title#\'}; title=${title%\'}
          elif [[ $fl == type:* ]]; then
            v=${fl#type:}
            _fefo__g_trim "$v"; v=$REPLY
            ntype=${v#\"}; ntype=${ntype%\"}; ntype=${ntype#\'}; ntype=${ntype%\'}
          elif [[ $fl == about:* ]]; then
            v=${fl#about:}
            _fefo__g_trim "$v"; v=$REPLY
            if [[ -z $v ]]; then
              inabout=1
            elif [[ $v == '['* ]]; then
              v=${v#\[}; v=${v%\]}
              local -a parts=("${(@s:,:)v}")
              local p
              for p in "${parts[@]}"; do
                _fefo__g_trim "$p"; p=$REPLY
                p=${p#\"}; p=${p%\"}; p=${p#\'}; p=${p%\'}
                [[ -n $p ]] && abouts+=("$p")
              done
            else
              v=${v#\"}; v=${v%\"}; v=${v#\'}; v=${v%\'}
              [[ -n $v ]] && abouts+=("$v")
            fi
          fi
        fi
        (( body_start++ ))
      done
      (( body_start++ ))
      (( body_start > n )) && body_start=$n
      (( body_start < 1 )) && body_start=1
    fi
    local h
    for (( j = body_start; j <= n; j++ )); do
      if [[ ${nlines[j]:-} == '#'[[:space:]]* ]]; then
        h=${nlines[j]#'#'}
        _fefo__g_trim "$h"; h=$REPLY
        title=${title:-$h}
        hline=$j
        break
      fi
    done
    label=${title:-${rel:t:r}}
    if [[ -z $ntype ]]; then
      if [[ ${rel:t} == decisions*.md ]]; then ntype=decision; else ntype=note; fi
    fi
    _fefo__graph_add_node "note:$slug:$rel" note business "$label" "${_FG_NOTEPREFIX[i]}/$rel" "$hline" "$ntype"
    if [[ $slug == "$wsslug" && ${_FG_NOTEPREFIX[i]} == docs/vault ]]; then
      _fefo__graph_add_edge "ws:$wsslug" "note:$slug:$rel" contains
    else
      _fefo__graph_add_edge "repo:$slug" "note:$slug:$rel" contains
    fi

    local ln rest seg inner tgt dir cp fence=0 k
    for (( j = body_start; j <= n; j++ )); do
      ln=${nlines[j]}
      [[ -n $ln ]] || continue
      if [[ $ln == '```'* || $ln == '~~~'* ]]; then
        if (( fence )); then fence=0; else fence=1; fi
        continue
      fi
      (( fence )) && continue
      rest=$ln
      while [[ $rest == *'[['* ]]; do
        seg=${rest#*'[['}
        [[ $seg == $rest ]] && break
        inner=${seg%%']]'*}
        [[ $inner == $seg ]] && break
        tgt=${inner%%|*}
        tgt=${tgt%%\#*}
        _fefo__g_trim "$tgt"; tgt=$REPLY
        [[ -n $tgt ]] && _FG_LINKS+=("$slug"$'\t'"$rel"$'\t'"$tgt")
        rest=${seg#*']]'}
      done
      rest=$ln
      while [[ $rest == *']('* ]]; do
        seg=${rest#*']('}
        [[ $seg == $rest ]] && break
        inner=${seg%%)*}
        [[ $inner == $seg ]] && break
        _fefo__g_trim "$inner"; tgt=$REPLY
        rest=${seg#*')'}
        [[ $tgt == http* || $tgt == //* || $tgt == '#'* ]] && continue
        tgt=${tgt%%\#*}
        [[ ${tgt:l} == *.md ]] || continue
        dir=${rel:h}
        cp=$tgt
        if [[ $cp == /* ]]; then
          cp=${cp#/}
        elif [[ $dir != . ]]; then
          cp="$dir/$cp"
        fi
        _fefo__g_normrel "$cp"
        [[ -n $REPLY ]] && _FG_LINKS+=("$slug"$'\t'"$rel"$'\t'"$REPLY")
      done
    done
    for k in "${abouts[@]}"; do
      _FG_ABOUT+=("$slug"$'\t'"$rel"$'\t'"$k")
    done
  done

  # 5. code records from every built vault
  local rec
  for f in "$vaultdir"/*-vault/graph.tsv(N); do
    content=$(<"$f")
    local -a rlines=("${(@f)content}")
    for rec in "${rlines[@]}"; do
      [[ -n $rec ]] || continue
      local -a p=("${(@ps:\t:)rec}")
      if [[ ${p[1]:-} == N && ${#p} -ge 7 ]]; then
        _fefo__graph_add_node "${p[2]}" "${p[3]}" "${p[4]}" "${p[5]}" "${p[6]}" "${p[7]}"
      elif [[ ${p[1]:-} == E && ${#p} -ge 4 ]]; then
        _fefo__graph_add_edge "${p[2]}" "${p[3]}" "${p[4]}"
      fi
    done
  done

  # 6. resolve note links then about refs (code nodes now known)
  local src_slug src_rel tgt unresolved=0
  local -a p unres=()
  for rec in "${_FG_LINKS[@]}"; do
    p=("${(@ps:\t:)rec}")
    src_slug=${p[1]:-}; src_rel=${p[2]:-}; tgt=${p[3]:-}
    _fefo__g_note_resolve "$src_slug" "$src_rel" "$tgt" || continue
    [[ $REPLY == "$src_slug:$src_rel" ]] && continue
    _fefo__graph_add_edge "note:$src_slug:$src_rel" "note:$REPLY" links
  done
  for rec in "${_FG_ABOUT[@]}"; do
    p=("${(@ps:\t:)rec}")
    src_slug=${p[1]:-}; src_rel=${p[2]:-}
    if _fefo__g_about_resolve "${p[3]:-}"; then
      _fefo__graph_add_edge "note:$src_slug:$src_rel" "$REPLY" about
    else
      (( unresolved++ ))
      (( ${#unres} < 20 )) && unres+=("note:$src_slug:$src_rel -> ${p[3]:-}")
    fi
  done

  # 7. refs from vault stamps
  local -a refs=()
  local stamp v ref sha
  for f in "$vaultdir"/*-vault/.stamp(N); do
    slug=${${f:h}:t}
    slug=${slug%-vault}
    stamp=$(<"$f")
    ref=${${(s: :)stamp}[1]:-}
    sha=${${(s: :)stamp}[2]:-}
    [[ -n $ref ]] || continue
    _fefo__g_esc "$slug"; local jslug=$REPLY
    _fefo__g_esc "$ref@${sha:0:7}"; local jval=$REPLY
    refs+=("\"$jslug\":\"$jval\"")
  done

  # 8. write json + tsv
  local -a sn=("${(@o)_FG_NODES}")
  local -a st=("${(@o)_FG_TSV}")
  local -a se=("${(@o)_FG_EDGES}")
  local ts
  ts=${(%):-%D{%Y-%m-%dT%H:%M:%SZ}}
  _fefo__g_esc "$wsname"; local jws=$REPLY
  local tmpf
  tmpf=$(mktemp "${out:h}/.graph.XXXXXX") || return 1
  if ! printf '{"generated":"%s","workspace":"%s","refs":{%s},"nodes":[%s],"edges":[%s]}\n' \
      "$ts" "$jws" "${(j:,:)refs}" "${(j:,:)sn}" "${(j:,:)se}" > "$tmpf"; then
    rm -f "$tmpf"; return 1
  fi
  mv -f "$tmpf" "$out" || { rm -f "$tmpf"; return 1 }

  local tsv=$vaultdir/graph.tsv
  tmpf=$(mktemp "$vaultdir/.graph.XXXXXX") || return 1
  if ! print -rl -- "${st[@]}" > "$tmpf"; then
    rm -f "$tmpf"; return 1
  fi
  mv -f "$tmpf" "$tsv" || { rm -f "$tmpf"; return 1 }

  local u
  for u in "${unres[@]}"; do
    print -r -- "fefo: graph: unresolved about: $u" >&2
  done
  if (( unresolved > ${#unres} )); then
    print -r -- "fefo: graph: and $(( unresolved - ${#unres} )) more unresolved about" >&2
  fi
  print -r -- "fefo: graph: ${#sn} nodes, ${#se} edges, $unresolved unresolved about" >&2
  return 0
}

# ---------- query ----------

_fefo__g_stale_warn() {  # <ws> <graph file>: warn on stderr when newer sources exist (no rebuild)
  emulate -L zsh; setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local ws=${1:-} g=${2:-}
  [[ -n $ws && -n $g && -f $g ]] || return 0
  local msg='! graph stale — run: fefo vault --changed'
  local hit=""
  if [[ -d $ws/docs/vault ]]; then
    hit=$(find "$ws/docs/vault" -name '*-vault' -prune -o -name '*.md' -newer "$g" -print -quit 2>/dev/null)
    [[ -n $hit ]] && { print -r -- "$msg" >&2; return 0; }
  fi
  local sf
  for sf in "$ws/docs/vault"/*-vault/.stamp(N); do
    if [[ $sf -nt $g ]]; then
      print -r -- "$msg" >&2
      return 0
    fi
  done
  if (( ! ${#FEFO_REPOS} )) && [[ -f $ws/.fefo/workspace.zsh ]]; then
    _fefo_manifest_load "$ws/.fefo/workspace.zsh" >/dev/null 2>&1 || true
  fi
  local slug rpath abs d
  for slug in "${FEFO_REPOS[@]}"; do
    rpath=${FEFO_R_PATH[$slug]:-}
    [[ -n $rpath ]] || rpath=$slug
    if [[ $rpath == /* ]]; then abs=${rpath:a}; else abs=${${:-$ws/$rpath}:a}; fi
    for d in "$abs/docs/vault" "$abs/docs/vaults"; do
      [[ -d $d ]] || continue
      hit=$(find "$d" \( -name .obsidian -o -name .git -o -name node_modules \) -prune -o -name '*.md' -newer "$g" -print -quit 2>/dev/null)
      [[ -n $hit ]] && { print -r -- "$msg" >&2; return 0; }
    done
  done
  return 0
}

_fefo_graph_query() {  # <term> [limit explain mode kinds layer repo]; mode 0=tsv 1=full 2=json
  emulate -L zsh; setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local term=${1:-} lim=${2:-20} explain=${3:-0} mode=${4:-0} kinds=${5:-} layerf=${6:-} repof=${7:-}
  [[ -n $term ]] || return 0
  local ws
  ws=$(_fefo_root) || { _fefo_die "not a fefo workspace"; return 1 }
  local tsv=$ws/docs/vault/graph.tsv
  if [[ ! -f $tsv ]]; then
    _fefo_graph_build "$ws" >/dev/null || return 1
  fi
  _fefo__g_stale_warn "$ws" "$tsv"
  local tl=${term:l}
  local kindsawk=""
  [[ -n $kinds ]] && kindsawk=",$kinds,"
  { command grep -iF -- "$term" "$tsv" || true; } | command awk -F'\t' -v t="$tl" -v lim="$lim" -v explain="$explain" -v mode="$mode" -v kinds="$kindsawk" -v layerf="$layerf" -v repof="$repof" '
    function better(r1, o1, l1, p1, r2, o2, l2, p2) {
      if (r1 != r2) return r1 < r2
      if (o1 != o2) return o1 < o2
      if (l1 != l2) return l1 < l2
      return p1 < p2
    }
    function esc(s,   t) {
      t = s
      gsub(/\\/, "\\\\", t)
      gsub(/"/, "\\\"", t)
      gsub("\t", "\\t", t)
      gsub("\r", "\\r", t)
      return t
    }
    function lastcol(s,   i) {
      for (i = length(s); i >= 1; i--) if (substr(s, i, 1) == ":") return i
      return 0
    }
    BEGIN {
      nk = split("symbol model route module contract note repo commit workspace", K, " ")
      for (i = 1; i <= nk; i++) ko[K[i]] = i
      nb = 0
    }
    NF >= 5 {
      kind = $1; label = tolower($2); path = tolower($3)
      if (kinds != "" && index(kinds, "," kind ",") == 0) next
      if (layerf != "" && $5 != layerf) next
      if (repof != "") {
        nr = split($4, idp, ":")
        if ((nr >= 2 ? idp[2] : "") != repof) next
      }
      if (index(label, t) == 0 && index(path, t) == 0) next
      if (label == t) r = 0
      else if (substr(label, 1, length(t)) == t) r = 1
      else if (index(label, t) > 0) r = 2
      else r = 3
      mf = (r == 0 ? "label-exact" : r == 1 ? "label-prefix" : r == 2 ? "label-sub" : "path-sub")
      o = (kind in ko) ? ko[kind] : 99
      if (nb < lim) nb++
      else if (!better(r, o, $2, $3, R[nb], O[nb], L[nb], P[nb])) next
      pos = nb
      while (pos > 1 && better(r, o, $2, $3, R[pos-1], O[pos-1], L[pos-1], P[pos-1])) {
        R[pos]=R[pos-1]; O[pos]=O[pos-1]; L[pos]=L[pos-1]; P[pos]=P[pos-1]
        KK[pos]=KK[pos-1]; LL[pos]=LL[pos-1]; PP[pos]=PP[pos-1]
        ID[pos]=ID[pos-1]; LY[pos]=LY[pos-1]; MF[pos]=MF[pos-1]
        pos--
      }
      R[pos]=r; O[pos]=o; L[pos]=$2; P[pos]=$3; KK[pos]=kind; LL[pos]=$2; PP[pos]=$3
      ID[pos]=$4; LY[pos]=$5; MF[pos]=mf
    }
    END {
      for (i = 1; i <= nb; i++) {
        if (mode == 2) {
          c = lastcol(PP[i]); pa = (c ? substr(PP[i], 1, c - 1) : PP[i]); li = (c ? substr(PP[i], c + 1) : "")
          printf("{\"id\":\"%s\",\"kind\":\"%s\",\"layer\":\"%s\",\"label\":\"%s\",\"path\":\"%s\",\"line\":", esc(ID[i]), esc(KK[i]), esc(LY[i]), esc(LL[i]), esc(pa))
          if (li ~ /^[0-9]+$/) printf("%s", li)
          else printf("\"%s\"", esc(li))
          if (explain) printf(",\"tier\":%d,\"kind_order\":%d,\"match\":\"%s\"", R[i], O[i], MF[i])
          printf("}\n")
        } else if (mode == 1) {
          c = lastcol(PP[i]); pa = (c ? substr(PP[i], 1, c - 1) : PP[i]); li = (c ? substr(PP[i], c + 1) : "")
          printf("%s\t%s\t%s\t%s\t%s\t%s", ID[i], KK[i], LY[i], LL[i], pa, li)
          if (explain) printf("\t%s\t%s\t%s", R[i], O[i], MF[i])
          printf("\n")
        } else {
          printf("%s\t%s\t%s", KK[i], LL[i], PP[i])
          if (explain) printf("\t%s\t%s\t%s", R[i], O[i], MF[i])
          printf("\n")
        }
      }
    }'
  return 0
}

_fefo_graph_stats() {  # [json 0|1]
  emulate -L zsh; setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local json=${1:-0}
  local ws
  ws=$(_fefo_root) || { _fefo_die "not a fefo workspace"; return 1 }
  local tsv=$ws/docs/vault/graph.tsv jsonfile=$ws/docs/vault/graph.json
  if [[ ! -f $tsv ]]; then
    _fefo_graph_build "$ws" >/dev/null || return 1
  fi
  local generated=""
  if [[ -f $jsonfile ]]; then
    generated=$(command awk -F'"' '{ for (i = 1; i <= NF; i++) if ($i == "generated") { print $(i + 2); exit } }' "$jsonfile")
  fi
  local nodes=0 kt="" lt="" rt="" kj="" lj="" rj=""
  local sec key cnt esc
  while IFS=$'\t' read -r sec key cnt; do
    [[ -n $sec && -n $key ]] || continue
    _fefo__g_esc "$key"; esc=$REPLY
    case $sec in
      kind)
        (( nodes += cnt ))
        kt+=" $key=$cnt"; kj+="\"$esc\":$cnt,"
        ;;
      layer)
        lt+=" $key=$cnt"; lj+="\"$esc\":$cnt,"
        ;;
      repo)
        rt+=" $key=$cnt"; rj+="\"$esc\":$cnt,"
        ;;
    esac
  done < <(command awk -F'\t' '
    NF >= 5 {
      kind[$1]++
      layer[$5]++
      n = split($4, p, ":")
      repo[(n >= 2 ? p[2] : "-")]++
    }
    END {
      for (k in kind) print "kind\t" k "\t" kind[k]
      for (k in layer) print "layer\t" k "\t" layer[k]
      for (k in repo) print "repo\t" k "\t" repo[k]
    }' "$tsv" | LC_ALL=C sort)
  local reft="" refj="" sf slug stamp ref sha val
  for sf in "$ws/docs/vault"/*-vault/.stamp(N); do
    slug=${${sf:h}:t}
    slug=${slug%-vault}
    stamp=$(<"$sf")
    ref=${${(s: :)stamp}[1]:-}
    sha=${${(s: :)stamp}[2]:-}
    [[ -n $ref ]] || continue
    val="$ref@${sha:0:7}"
    _fefo__g_esc "$slug"; esc=$REPLY
    local eslug=$esc
    _fefo__g_esc "$val"; esc=$REPLY
    reft+=" $slug=$val"; refj+="\"$eslug\":\"$esc\","
  done
  if (( json )); then
    local genj="null"
    if [[ -n $generated ]]; then
      _fefo__g_esc "$generated"; genj="\"$REPLY\""
    fi
    print -r -- "{\"generated\":$genj,\"nodes\":$nodes,\"refs\":{${refj%,}},\"kind\":{${kj%,}},\"layer\":{${lj%,}},\"repo\":{${rj%,}}}"
    return 0
  fi
  print -r -- "generated: ${generated:--}"
  print -r -- "nodes: $nodes"
  print -r -- "refs:${reft:- -}"
  print -r -- "kind:${kt:- -}"
  print -r -- "layer:${lt:- -}"
  print -r -- "repo:${rt:- -}"
  return 0
}

# ---------- viewer ----------

_fefo_os_name() {  # REPLY = Darwin | Linux | Linux (WSL) | <uname -s> | unknown
  emulate -L zsh; setopt local_options no_unset
  local s
  s=$(command uname -s 2>/dev/null)
  if [[ ${s:-} == Linux ]] && command grep -qi microsoft /proc/version 2>/dev/null; then
    REPLY='Linux (WSL)'
  else
    REPLY=${s:-unknown}
  fi
}

_fefo_opener() {  # REPLY = command that opens a file; rc 1 when none
  emulate -L zsh; setopt local_options no_unset
  _fefo_os_name
  local -a cand
  case $REPLY in
    Darwin) cand=(open) ;;
    'Linux (WSL)') cand=(wslview cmd.exe xdg-open) ;;
    *) cand=(xdg-open open) ;;
  esac
  local c
  for c in "${cand[@]}"; do
    (( $+commands[$c] )) && { REPLY=$c; return 0; }
  done
  REPLY=
  return 1
}

_fefo_open_file() {  # <file>: open it in the background, silent on failure
  emulate -L zsh; setopt local_options no_unset
  local f=$1
  _fefo_opener || return 1
  case $REPLY in
    cmd.exe) command cmd.exe /c start "" "$(command wslpath -w "$f" 2>/dev/null || print -r -- "$f")" >/dev/null 2>&1 &! ;;
    *) command $REPLY "$f" >/dev/null 2>&1 &! ;;
  esac
  return 0
}

_fefo_cmd_graph() {
  emulate -L zsh; setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local out="" query="" limit=20 explain=0 full=0 json=0 stats=0 qopt=0 layer="" repo=""
  local -a kinds=()
  while (( $# )); do
    case $1 in
      --query) [[ -n ${2:-} ]] || { _fefo_die "--query needs TERM"; return 2; }; query=$2; shift 2 ;;
      --out) [[ -n ${2:-} ]] || { _fefo_die "--out needs FILE"; return 2; }; out=$2; shift 2 ;;
      --limit)
        [[ -n ${2:-} ]] || { _fefo_die "--limit needs N"; return 2; }
        [[ $2 == <-> ]] || { _fefo_die "--limit needs a positive integer"; return 2; }
        limit=$((10#$2))
        (( limit >= 1 )) || { _fefo_die "--limit needs a positive integer"; return 2; }
        qopt=1; shift 2 ;;
      --explain) explain=1; qopt=1; shift ;;
      --full) full=1; qopt=1; shift ;;
      --json) json=1; shift ;;
      --kind) [[ -n ${2:-} ]] || { _fefo_die "--kind needs K"; return 2; }; kinds+=("$2"); qopt=1; shift 2 ;;
      --layer)
        [[ -n ${2:-} ]] || { _fefo_die "--layer needs business or code"; return 2; }
        case $2 in
          business|code) layer=$2 ;;
          *) _fefo_die "--layer needs business or code"; return 2 ;;
        esac
        qopt=1; shift 2 ;;
      --repo) [[ -n ${2:-} ]] || { _fefo_die "--repo needs SLUG"; return 2; }; repo=$(_fefo_slug "$2"); qopt=1; shift 2 ;;
      --stats) stats=1; shift ;;
      --port|--open) _fefo_die "$1 is gone: the graph opens as a local file"; return 2 ;;
      *) _fefo_die "unknown option: $1"; return 2 ;;
    esac
  done
  if (( stats )); then
    if [[ -n $query || -n $out ]]; then
      _fefo_die "--stats cannot be combined with --query or --out"; return 2
    fi
    if (( qopt )); then
      _fefo_die "--stats cannot be combined with query options"; return 2
    fi
    _fefo_graph_stats "$json"
    return $?
  fi
  if (( qopt )) && [[ -z $query ]]; then
    _fefo_die "query options need --query"; return 2
  fi
  if (( json )) && [[ -z $query ]]; then
    _fefo_die "--json needs --query or --stats"; return 2
  fi
  if [[ -n $query ]]; then
    if [[ -n $out ]]; then
      _fefo_die "--query cannot be combined with --out"; return 2
    fi
    local mode=0
    if (( full )); then mode=1; fi
    if (( json )); then mode=2; fi
    local kindsarg=""
    (( ${#kinds} )) && kindsarg="${(j:,:)kinds}"
    _fefo_graph_query "$query" "$limit" "$explain" "$mode" "$kindsarg" "$layer" "$repo"
    return $?
  fi
  local root
  root=$(_fefo_root 2>/dev/null) || root=$PWD
  [[ -d "$root/docs/vault" ]] || { _fefo_die "vault not found: $root/docs/vault"; return 1; }
  local home=${FEFO_HOME:-}
  if [[ -z "$home" ]]; then
    home=${${(%):-%x}:A:h:h}
  fi
  local slug
  slug=$(_fefo_slug "${root:t}")
  local cachedir="${XDG_CACHE_HOME:-$HOME/.cache}/fefo/$slug"
  local jsonfile="$root/docs/vault/graph.json"
  if [[ ! -f "$jsonfile" ]]; then
    _fefo_graph_build "$root" || return 1
  fi
  _fefo__g_stale_warn "$root" "$jsonfile"
  local json
  json=$(<"$jsonfile")
  json=${json//</\\u003c}
  local template="$home/templates/know-graph.html"
  [[ -f "$template" ]] || { _fefo_die "template missing: $template"; return 1; }
  local html
  html=$(<"$template")
  local mark='/*@@GRAPH@@*/'
  html="${html%%"$mark"*}$json${html#*"$mark"}"
  if [[ -n "$out" ]]; then
    [[ -d ${out:h} ]] || mkdir -p "${out:h}" 2>/dev/null || { _fefo_die "cannot create ${out:h}"; return 1; }
    printf '%s' "$html" > "$out" || { _fefo_die "cannot write $out"; return 1; }
    return 0
  fi
  mkdir -p "$cachedir" || { _fefo_die "cannot create $cachedir"; return 1; }
  local outfile="$cachedir/know-graph.html"
  printf '%s' "$html" > "$outfile" || { _fefo_die "cannot write $outfile"; return 1; }
  print -r -- "fefo: graph: $outfile"
  [[ ${FEFO_NO_OPEN:-0} == 1 ]] && return 0
  _fefo_open_file "$outfile" || print -r -- "fefo: no opener (open/xdg-open/wslview/cmd.exe); open the file above" >&2
  return 0
}
