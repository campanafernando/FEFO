emulate -L zsh
setopt local_options extended_glob no_unset pipe_fail typeset_silent

typeset -g FEFO_NAME=""
typeset -g FEFO_MODE=cheap
typeset -g FEFO_SUBMODEL=""
typeset -g FEFO_FALLBACK=auto
typeset -g FEFO_REFRESH=30m
typeset -g FEFO_FREE=zdr
typeset -g FEFO_PARALLEL=4
typeset -g FEFO_HANDOFF_ENV=${FEFO_HANDOFF:-}  # caller override, survives manifest defaults
typeset -g FEFO_HANDOFF=/var/tmp/fefo
typeset -g FEFO_BROWSE=1
typeset -g FEFO_VAULT=1
typeset -g FEFO_CLAUDE=1
typeset -g FEFO_AGENTS=default
typeset -g FEFO_MODEL=""
typeset -ga FEFO_PLUGINS=()
typeset -ga FEFO_REPOS=()
typeset -gA FEFO_R_PATH FEFO_R_ROLE FEFO_R_STACK FEFO_R_VAULT FEFO_R_TEST FEFO_R_LINT FEFO_R_BUILD FEFO_R_RUN FEFO_R_PARENT FEFO_R_REF FEFO_R_FREE
typeset -ga FEFO_MCPS=()
typeset -gA FEFO_M_TYPE FEFO_M_TARGET FEFO_M_HEADERS FEFO_M_ENV FEFO_M_OAUTH FEFO_M_TIMEOUT FEFO_M_CLAUDE

_fefo_manifest_reset() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  FEFO_NAME=""
  FEFO_MODE=cheap
  FEFO_SUBMODEL=""
  FEFO_FALLBACK=auto
  FEFO_REFRESH=30m
  FEFO_FREE=zdr
  FEFO_PARALLEL=4
  FEFO_HANDOFF=/var/tmp/fefo
  FEFO_BROWSE=1
  FEFO_VAULT=1
  FEFO_CLAUDE=1
  FEFO_AGENTS=default
  FEFO_MODEL=""
  FEFO_PLUGINS=()
  FEFO_REPOS=()
  FEFO_R_PATH=()
  FEFO_R_ROLE=()
  FEFO_R_STACK=()
  FEFO_R_VAULT=()
  FEFO_R_TEST=()
  FEFO_R_LINT=()
  FEFO_R_BUILD=()
  FEFO_R_RUN=()
  FEFO_R_PARENT=()
  FEFO_R_REF=()
  FEFO_R_FREE=()
  FEFO_MCPS=()
  FEFO_M_TYPE=()
  FEFO_M_TARGET=()
  FEFO_M_HEADERS=()
  FEFO_M_ENV=()
  FEFO_M_OAUTH=()
  FEFO_M_TIMEOUT=()
}

_fefo_manifest_parse() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local file=$1
  [[ -f $file ]] || { _fefo_die "manifest not found: $file"; return 1; }
  local lineno=0
  local line
  while IFS= read -r line || [[ -n $line ]]; do
    ((lineno++))
    [[ $line == [[:space:]]#[#]* ]] && continue
    local -a words
    words=(${(z)line})
    (( ${#words} == 0 )) && continue
    words=(${(Q)words})
    local stmt=$words[1]
    case $stmt in
      fefo)
        [[ ${words[2]:-} == 2 ]] || { _fefo_die "$file:$lineno: expected 'fefo 2'"; return 1; }
        ;;
      workspace)
        FEFO_NAME=${words[2]:-}
        ;;
      subagents)
        if [[ ${words[2]:-} == cheap ]]; then
          FEFO_MODE=cheap
          FEFO_SUBMODEL=""
        elif [[ ${words[2]:-} == default ]]; then
          FEFO_MODE=default
          FEFO_SUBMODEL=${words[3]:-}
        else
          _fefo_die "$file:$lineno: bad subagents"; return 1
        fi
        ;;
      fallback)
        FEFO_FALLBACK=${words[2]:-auto}
        ;;
      refresh)
        local rf=${words[2]:-}
        [[ $rf == (off|session|<->m|<->h) ]] || { _fefo_die "$file:$lineno: bad refresh '$rf' (off|session|<N>m|<N>h)"; return 1; }
        FEFO_REFRESH=$rf
        ;;
      free)
        local fr=${words[2]:-}
        [[ $fr == (on|zdr|off) ]] || { _fefo_die "$file:$lineno: bad free '$fr' (on|zdr|off)"; return 1; }
        FEFO_FREE=$fr
        ;;
      parallel)
        FEFO_PARALLEL=${words[2]:-4}
        ;;
      handoff)
        FEFO_HANDOFF=${words[2]:-}
        ;;
      browse)
        [[ ${words[2]:-} == on ]] && FEFO_BROWSE=1 || FEFO_BROWSE=0
        ;;
      vault)
        [[ ${words[2]:-} == on ]] && FEFO_VAULT=1 || FEFO_VAULT=0
        ;;
      codegraph)
        _fefo_die "$file:$lineno: unknown statement 'codegraph' (FEFO owns the graph; remove the line)"; return 1
        ;;
      claude)
        [[ ${words[2]:-} == on ]] && FEFO_CLAUDE=1 || FEFO_CLAUDE=0
        ;;
      agents)
        FEFO_AGENTS=${words[2]:-default}
        ;;
      ai-model)
        _fefo_die "$file:$lineno: unknown statement 'ai-model' (no AI indexing; remove the line)"; return 1
        ;;
      model)
        FEFO_MODEL=${words[2]:-}
        ;;
      plugin)
        FEFO_PLUGINS+=("${words[2]:-}")
        ;;
      repo)
        local name=${words[2]:-}
        local rpath=${words[3]:-}
        [[ -n $name && -n $rpath ]] || { _fefo_die "$file:$lineno: bad repo"; return 1; }
        FEFO_REPOS+=("$name")
        FEFO_R_PATH[$name]=$rpath
        FEFO_R_ROLE[$name]=service
        FEFO_R_STACK[$name]=generic
        FEFO_R_VAULT[$name]=1
        FEFO_R_TEST[$name]=""
        FEFO_R_LINT[$name]=""
        FEFO_R_BUILD[$name]=""
        FEFO_R_RUN[$name]=""
        FEFO_R_PARENT[$name]=""
        FEFO_R_REF[$name]=""
        FEFO_R_FREE[$name]=""
        local i
        for ((i=4;i<=${#words};i++)); do
          local w=$words[i]
          [[ $w == *=* ]] || { _fefo_die "$file:$lineno: bad repo attr '$w'"; return 1; }
          local key=${w%%=*}
          local val=${w#*=}
          case $key in
            role) FEFO_R_ROLE[$name]=$val ;;
            stack) FEFO_R_STACK[$name]=$val ;;
            vault) [[ $val == off ]] && FEFO_R_VAULT[$name]=0 || FEFO_R_VAULT[$name]=1 ;;
            parent) FEFO_R_PARENT[$name]=$val ;;
            ref) FEFO_R_REF[$name]=$val ;;
            free)
              [[ $val == (on|zdr|off) ]] || { _fefo_die "$file:$lineno: bad repo attr free='$val' (on|zdr|off)"; return 1; }
              FEFO_R_FREE[$name]=$val
              ;;
            codegraph)
              _fefo_die "$file:$lineno: unknown repo attr 'codegraph' (FEFO owns the graph; remove it)"; return 1
              ;;
            test) FEFO_R_TEST[$name]=$val ;;
            lint) FEFO_R_LINT[$name]=$val ;;
            build) FEFO_R_BUILD[$name]=$val ;;
            run) FEFO_R_RUN[$name]=$val ;;
            *) _fefo_die "$file:$lineno: unknown repo attr '$key'"; return 1 ;;
          esac
        done
        # default role from stack if still service? keep detected? manifest should have role
        ;;
      mcp)
        local mname=${words[2]:-}
        local mtype=${words[3]:-}
        [[ -n $mname && ( $mtype == remote || $mtype == local ) ]] || { _fefo_die "$file:$lineno: bad mcp"; return 1; }
        FEFO_MCPS+=("$mname")
        FEFO_M_TYPE[$mname]=$mtype
        FEFO_M_ENV[$mname]=""
        FEFO_M_OAUTH[$mname]=""
        FEFO_M_TIMEOUT[$mname]=""
        FEFO_M_CLAUDE[$mname]=""
        local w val
        if [[ $mtype == remote ]]; then
          FEFO_M_TARGET[$mname]=${words[4]:-}
          local headers=""
          local i
          for ((i=5;i<=${#words};i++)); do
            w=$words[i]
            case $w in
              header=*)
                val=${w#header=}
                local hk=${val%%=*}
                if [[ ${hk:l} == *auth* || ${hk:l} == *token* || ${hk:l} == *key* || ${hk:l} == *secret* || ${hk:l} == *cookie* || ${hk:l} == *pass* ]]; then
                  [[ $val == *'{env:'* || $val == *'{file:'* ]] || { _fefo_die "$file:$lineno: mcp header '$hk' looks secret; use {env:VAR} or {file:PATH}; secrets live in .env.mcp"; return 1; }
                fi
                if [[ -z $headers ]]; then headers=$val; else headers+=$'\n'$val; fi
                ;;
              oauth=*)
                val=${w#oauth=}
                [[ $val == (on|off) ]] || { _fefo_die "$file:$lineno: bad mcp oauth '$val' (on|off)"; return 1; }
                FEFO_M_OAUTH[$mname]=$val
                ;;
              timeout=*)
                val=${w#timeout=}
                [[ $val == <-> ]] || { _fefo_die "$file:$lineno: bad mcp timeout '$val' (digits only)"; return 1; }
                FEFO_M_TIMEOUT[$mname]=$val
                ;;
              claude=*)
                val=${w#claude=}
                [[ $val == (on|off) ]] || { _fefo_die "$file:$lineno: bad mcp claude '$val' (on|off)"; return 1; }
                FEFO_M_CLAUDE[$mname]=$val
                ;;
            esac
          done
          FEFO_M_HEADERS[$mname]=$headers
        else
          local joined=""
          local first=1
          local i
          for ((i=4;i<=${#words};i++)); do
            w=$words[i]
            case $w in
              env=*)
                val=${w#env=}
                [[ $val == ?*=* ]] || { _fefo_die "$file:$lineno: bad mcp env '$val' (K=V)"; return 1; }
                if [[ -z ${FEFO_M_ENV[$mname]} ]]; then FEFO_M_ENV[$mname]=$val; else FEFO_M_ENV[$mname]+=$'\n'$val; fi
                ;;
              timeout=*)
                val=${w#timeout=}
                [[ $val == <-> ]] || { _fefo_die "$file:$lineno: bad mcp timeout '$val' (digits only)"; return 1; }
                FEFO_M_TIMEOUT[$mname]=$val
                ;;
              claude=*)
                val=${w#claude=}
                [[ $val == (on|off) ]] || { _fefo_die "$file:$lineno: bad mcp claude '$val' (on|off)"; return 1; }
                FEFO_M_CLAUDE[$mname]=$val
                ;;
              *)
                if (( first )); then joined=$w; first=0; else joined+=$'\0'$w; fi
                ;;
            esac
          done
          FEFO_M_TARGET[$mname]=$joined
          FEFO_M_HEADERS[$mname]=""
        fi
        ;;
      *)
        _fefo_die "$file:$lineno: unknown statement '$stmt'"; return 1
        ;;
    esac
  done < "$file"
  return 0
}

_fefo_manifest_load() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  _fefo_manifest_reset
  local file=${1:-}
  if [[ -z $file ]]; then
    local ws
    ws=$(_fefo_root) || return 1
    file=$ws/.fefo/workspace.zsh
  fi
  [[ -f $file ]] || return 1
  _fefo_manifest_parse "$file"
}

_fefo_manifest_save() {
  emulate -L zsh
  setopt local_options extended_glob no_unset pipe_fail typeset_silent
  local file=${1:-}
  if [[ -z $file ]]; then
    local ws
    ws=$(_fefo_root) || return 1
    file=$ws/.fefo/workspace.zsh
  fi
  local dir=${file:h}
  mkdir -p "$dir" 2>/dev/null
  local tmp
  tmp=$(mktemp "$dir/.manifest.XXXXXX") || return 1
  {
    print -r -- "fefo 2"
    print -r -- "workspace ${(q-)FEFO_NAME}"
    if [[ $FEFO_MODE == default ]]; then
      print -r -- "subagents default ${(q-)FEFO_SUBMODEL}"
    else
      print -r -- "subagents cheap"
    fi
    print -r -- "fallback ${(q-)FEFO_FALLBACK}"
    print -r -- "refresh $FEFO_REFRESH"
    print -r -- "free $FEFO_FREE"
    print -r -- "parallel $FEFO_PARALLEL"
    print -r -- "handoff ${(q-)FEFO_HANDOFF}"
    if (( FEFO_BROWSE )); then print -r -- "browse on"; else print -r -- "browse off"; fi
    if (( FEFO_VAULT )); then print -r -- "vault on"; else print -r -- "vault off"; fi
    if (( FEFO_CLAUDE )); then print -r -- "claude on"; else print -r -- "claude off"; fi
    print -r -- "agents $FEFO_AGENTS"
    [[ -n $FEFO_MODEL ]] && print -r -- "model ${(q-)FEFO_MODEL}"
    local p
    for p in "${FEFO_PLUGINS[@]}"; do
      print -r -- "plugin ${(q-)p}"
    done
    local r
    for r in "${FEFO_REPOS[@]}"; do
      local rv=on
      (( FEFO_R_VAULT[$r] )) || rv=off
      local rl="repo ${(q-)r} ${(q-)FEFO_R_PATH[$r]} role=${(q-)FEFO_R_ROLE[$r]} stack=${(q-)FEFO_R_STACK[$r]} vault=$rv"
      [[ -n ${FEFO_R_TEST[$r]} ]] && rl+=" test=${(q-)FEFO_R_TEST[$r]}"
      [[ -n ${FEFO_R_LINT[$r]} ]] && rl+=" lint=${(q-)FEFO_R_LINT[$r]}"
      [[ -n ${FEFO_R_BUILD[$r]} ]] && rl+=" build=${(q-)FEFO_R_BUILD[$r]}"
      [[ -n ${FEFO_R_RUN[$r]} ]] && rl+=" run=${(q-)FEFO_R_RUN[$r]}"
      [[ -n ${FEFO_R_PARENT[$r]:-} ]] && rl+=" parent=${(q-)FEFO_R_PARENT[$r]}"
      [[ -n ${FEFO_R_REF[$r]:-} ]] && rl+=" ref=${(q-)FEFO_R_REF[$r]}"
      [[ -n ${FEFO_R_FREE[$r]:-} ]] && rl+=" free=${(q-)FEFO_R_FREE[$r]}"
      print -r -- "$rl"
    done
    local m
    for m in "${FEFO_MCPS[@]}"; do
      if [[ ${FEFO_M_TYPE[$m]} == remote ]]; then
        local line="mcp ${(q-)m} remote ${(q-)FEFO_M_TARGET[$m]}"
        local hdr
        local -a hdrs
        hdrs=(${(f)FEFO_M_HEADERS[$m]})
        for hdr in "${hdrs[@]}"; do
          [[ -z $hdr ]] && continue
          line+=" header=${(q-)hdr}"
        done
        [[ -n ${FEFO_M_OAUTH[$m]:-} ]] && line+=" oauth=${FEFO_M_OAUTH[$m]}"
        [[ -n ${FEFO_M_TIMEOUT[$m]:-} ]] && line+=" timeout=${FEFO_M_TIMEOUT[$m]}"
        [[ -n ${FEFO_M_CLAUDE[$m]:-} ]] && line+=" claude=${FEFO_M_CLAUDE[$m]}"
        print -r -- "$line"
      else
        local -a parts
        parts=(${(ps:\0:)FEFO_M_TARGET[$m]})
        local line="mcp ${(q-)m} local"
        local w
        for w in "${parts[@]}"; do
          line+=" ${(q-)w}"
        done
        local e
        for e in "${(@f)${FEFO_M_ENV[$m]:-}}"; do
          [[ -z $e ]] && continue
          line+=" env=${(q-)e}"
        done
        [[ -n ${FEFO_M_TIMEOUT[$m]:-} ]] && line+=" timeout=${FEFO_M_TIMEOUT[$m]}"
        [[ -n ${FEFO_M_CLAUDE[$m]:-} ]] && line+=" claude=${FEFO_M_CLAUDE[$m]}"
        print -r -- "$line"
      fi
    done
  } > "$tmp"
  mv -f "$tmp" "$file"
}