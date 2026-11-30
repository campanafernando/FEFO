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
  local -A hasnotes=()
  local slug rpath role abs before rslug
  for slug in "${FEFO_REPOS[@]}"; do
    rslug=$(_fefo_slug "$slug")
    rpath=${FEFO_R_PATH[$slug]:-}
    [[ -n $rpath ]] || rpath=$slug
    if [[ $rpath == /* ]]; then abs=${rpath:a}; else abs=${${:-$ws/$rpath}:a}; fi
    before=${#_FG_NOTEFILES}
    _fefo__g_add_note_files "$rslug" "$abs/docs/vault" "$rpath/docs/vault"
    _fefo__g_add_note_files "$rslug" "$abs/docs/vaults" "$rpath/docs/vaults"
    (( ${#_FG_NOTEFILES} > before )) && hasnotes["$rslug"]=1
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
    role=${FEFO_R_ROLE[$slug]:-service}
    local parent=""
    (( ${+FEFO_R_PARENT} )) && parent=${FEFO_R_PARENT[$slug]:-}
    local layer=code
    if [[ $role == orchestrator || ( -n ${hasnotes["$rslug"]:-} && -z $parent ) ]]; then
      layer=business
    fi
    _fefo__graph_add_node "repo:$rslug" repo "$layer" "$rslug" "$rpath" 1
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
  local -a p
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

  print -r -- "fefo: graph: ${#sn} nodes, ${#se} edges, $unresolved unresolved about" >&2
  return 0
}

# ---------- query ----------

_fefo_graph_query() {  # <term>; prints kind TAB label TAB path:line
  emulate -L zsh; setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local term=${1:-}
  [[ -n $term ]] || return 0
  local ws
  ws=$(_fefo_root) || { _fefo_die "not a fefo workspace"; return 1 }
  local tsv=$ws/docs/vault/graph.tsv
  if [[ ! -f $tsv ]]; then
    _fefo_graph_build "$ws" >/dev/null || return 1
  fi
  local tl=${term:l}
  command grep -iF -- "$term" "$tsv" | command awk -F'\t' -v t="$tl" '
    function better(r1, o1, l1, p1, r2, o2, l2, p2) {
      if (r1 != r2) return r1 < r2
      if (o1 != o2) return o1 < o2
      if (l1 != l2) return l1 < l2
      return p1 < p2
    }
    BEGIN {
      nk = split("symbol model route module contract note repo commit workspace", K, " ")
      for (i = 1; i <= nk; i++) ko[K[i]] = i
      nb = 0
    }
    NF >= 5 {
      kind = $1; label = tolower($2); path = tolower($3)
      if (index(label, t) == 0 && index(path, t) == 0) next
      if (label == t) r = 0
      else if (substr(label, 1, length(t)) == t) r = 1
      else if (index(label, t) > 0) r = 2
      else r = 3
      o = (kind in ko) ? ko[kind] : 99
      if (nb < 20) nb++
      else if (!better(r, o, $2, $3, R[nb], O[nb], L[nb], P[nb])) next
      pos = nb
      while (pos > 1 && better(r, o, $2, $3, R[pos-1], O[pos-1], L[pos-1], P[pos-1])) {
        R[pos]=R[pos-1]; O[pos]=O[pos-1]; L[pos]=L[pos-1]; P[pos]=P[pos-1]
        KK[pos]=KK[pos-1]; LL[pos]=LL[pos-1]; PP[pos]=PP[pos-1]
        pos--
      }
      R[pos]=r; O[pos]=o; L[pos]=$2; P[pos]=$3; KK[pos]=kind; LL[pos]=$2; PP[pos]=$3
    }
    END { for (i = 1; i <= nb; i++) printf "%s\t%s\t%s\n", KK[i], LL[i], PP[i] }' "$tsv"
  return 0
}

# ---------- viewer ----------

_fefo_cmd_graph() {
  emulate -L zsh; setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local port="" open=0 out="" query=""
  while (( $# )); do
    case $1 in
      --query) [[ -n ${2:-} ]] || { _fefo_die "--query needs TERM"; return 2; }; query=$2; shift 2 ;;
      --port) [[ -n ${2:-} ]] || { _fefo_die "--port needs N"; return 2; }; port=$2; shift 2 ;;
      --open) open=1; shift ;;
      --out) [[ -n ${2:-} ]] || { _fefo_die "--out needs FILE"; return 2; }; out=$2; shift 2 ;;
      *) _fefo_die "unknown option: $1"; return 2 ;;
    esac
  done
  if [[ -n $query ]]; then
    if [[ -n $port || $open == 1 || -n $out ]]; then
      _fefo_die "--query cannot be combined with --port/--open/--out"; return 2
    fi
    _fefo_graph_query "$query"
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
  mkdir -p "$cachedir" || { _fefo_die "cannot create $cachedir"; return 1; }
  local jsonfile="$root/docs/vault/graph.json"
  if [[ ! -f "$jsonfile" ]]; then
    _fefo_graph_build "$root" || return 1
  fi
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
  local outfile="$cachedir/know-graph.html"
  printf '%s' "$html" > "$outfile" || { _fefo_die "cannot write $outfile"; return 1; }

  zmodload zsh/net/tcp
  local lfd user_port=0
  if [[ -n "$port" ]]; then user_port=1; fi
  if (( user_port )); then
    ztcp -l "$port" 2>/dev/null || { _fefo_die "port busy: $port"; return 1; }
    lfd=$REPLY
  else
    port=7737
    while ! ztcp -l "$port" 2>/dev/null; do
      (( port++ ))
      (( port > 7800 )) && { _fefo_die "no free port"; return 1; }
    done
    lfd=$REPLY
  fi

  print "know-graph: http://127.0.0.1:$port/"

  if (( open )); then
    local url="http://127.0.0.1:$port/"
    if command -v open >/dev/null 2>&1; then
      open "$url" >/dev/null 2>&1 &
    elif command -v xdg-open >/dev/null 2>&1; then
      xdg-open "$url" >/dev/null 2>&1 &
    fi
  fi

  trap 'ztcp -c '"$lfd"' 2>/dev/null; exit 0' INT TERM
  while true; do
    ztcp -a "$lfd" 2>/dev/null || break
    local cfd=$REPLY
    local req="" rpath=""
    IFS= read -r -t 2 -u "$cfd" req 2>/dev/null || true
    rpath=${req#GET }
    rpath=${rpath%% *}
    if [[ "$rpath" == "/" || "$rpath" == "/index.html" ]]; then
      print -rnu "$cfd" -- "HTTP/1.1 200 OK"$'\r\n'"Content-Type: text/html; charset=utf-8"$'\r\n'"Connection: close"$'\r\n\r\n'
      cat "$outfile" >&$cfd
    else
      print -rnu "$cfd" -- "HTTP/1.1 404 Not Found"$'\r\n'"Content-Type: text/plain"$'\r\n'"Connection: close"$'\r\n\r\nNot found'
    fi
    ztcp -c "$cfd" 2>/dev/null
  done
  ztcp -c "$lfd" 2>/dev/null
}
