#!/usr/bin/env zsh
# tests/fefo-mcp.zsh — fefo MCP (bin/fefo-mcp): protocol smoke + graph_neighbors
# regression. The fixture has >=3000 edges so the old char-by-char zsh scan
# over the edges segment cannot pass by content (it hung on the real graph);
# correctness is asserted on neighbor content/order, never on timing.
emulate -L zsh
setopt local_options extended_glob no_unset pipe_fail
unset FEFO_ROOT

ROOT=${0:A:h:h}
export FEFO_HOME=$ROOT
MCP=$ROOT/bin/fefo-mcp
PASS=0
FAIL=0

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
HOME=$tmp/home
mkdir -p "$HOME/.config" "$HOME/.cache"
export HOME XDG_CONFIG_HOME=$HOME/.config XDG_CACHE_HOME=$HOME/.cache
export FEFO_SKIP_UPDATE_CHECK=1

t() {
  local name=$1; shift
  if eval "$*"; then ((PASS++)); print "PASS $name"
  else ((FAIL++)); print "FAIL $name" >&2; fi
}
has() { print -r -- "$1" | grep -qF -- "$2"; }  # text needle (fixed string)

# ---------- fixture: minimal workspace, hand-written graph.tsv/graph.json ----------
WS=$tmp/ws
mkdir -p "$WS/.fefo" "$WS/docs/vault"
printf 'fefo 2\nworkspace McpTest\nrepo web ../repos/web role=service stack=generic vault=on\n' > "$WS/.fefo/workspace.zsh"

{
  printf 'note\tTarget\tdocs/vault/target.md:1\tnote:test:target.md\tbusiness\n'
  printf 'note\tOutOne\tdocs/vault/out1.md:1\tnote:test:out1.md\tbusiness\n'
  printf 'note\tOutTwo\tdocs/vault/out2.md:1\tnote:test:out2.md\tbusiness\n'
  printf 'note\tInOne\tdocs/vault/in1.md:1\tnote:test:in1.md\tbusiness\n'
  printf 'note\tInContains\tdocs/vault/in-contains.md:1\tnote:test:in-contains.md\tbusiness\n'
} > "$WS/docs/vault/graph.tsv"

# Edge order is the neighbor order; target edges are interleaved with filler.
edges=()
edges+=('{"s":"note:test:fill0.md","t":"note:test:fillx0.md","kind":"contains"}')
edges+=('{"s":"note:test:target.md","t":"note:test:out1.md","kind":"links"}')
for i in {1..3100}; do
  edges+=("{\"s\":\"note:test:fill$i.md\",\"t\":\"note:test:fillx$i.md\",\"kind\":\"contains\"}")
done
edges+=('{"s":"note:test:in-contains.md","t":"note:test:target.md","kind":"contains"}')
edges+=('{"s":"note:test:target.md","t":"note:test:ghost.md","kind":"about"}')
# Chunk with a backslash escape: unparseable by the awk extractor, must be skipped.
edges+=('{"s":"note:test:target.md","t":"note:test:bad\\name.md","kind":"links"}')
edges+=('{"s":"note:test:in1.md","t":"note:test:target.md","kind":"links"}')
edges+=('{"s":"note:test:target.md","t":"note:test:out2.md","kind":"contains"}')
print -r -- "{\"generated\":\"2026-01-01T00:00:00Z\",\"workspace\":\"McpTest\",\"refs\":{},\"nodes\":[],\"edges\":[${(j:,:)edges}]}" > "$WS/docs/vault/graph.json"

nedges=$(grep -o '"s":' "$WS/docs/vault/graph.json" | wc -l); nedges=${nedges//[[:space:]]/}
t 'fixture has >=3000 edges' '[[ $nedges -ge 3000 ]]'

# ---------- helpers ----------
mcp_lines() {  # stdin lines -> stdout of one server run in $WS
  (cd "$WS" && FEFO_WORKSPACE="$WS" "$MCP")
}
mcp_call() {  # arguments-json [ws] -> unescaped tool text (or raw line on rpc error)
  local req="{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"graph_neighbors\",\"arguments\":$1}}"
  local run_ws=${2:-$WS}
  local resp=$(print -r -- "$req" | (cd "$run_ws" && FEFO_WORKSPACE="$run_ws" "$MCP"))
  print -r -- "$resp" | sed 's/\\"/"/g; s/\\\\/\\/g'
}
seq_of() {  # text -> neighbor "rel/kind/id" lines, in order
  print -r -- "$1" | grep -o '"rel":"[^"]*","edge_kind":"[^"]*","id":"[^"]*"' | sed 's/"rel":"//; s/","edge_kind":"/\//; s/","id":"/\//; s/"$//'
}

# ---------- protocol smoke ----------
resp=$(printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}' | mcp_lines)
t 'initialize answers protocolVersion' 'has "$resp" "\"protocolVersion\":\"2025-06-18\""'
t 'tools/list names graph_neighbors' 'has "$resp" "\"name\":\"graph_neighbors\""'
t 'tools/list names graph_query/graph_node/vault_status/handoff_status' 'has "$resp" "\"name\":\"graph_query\"" && has "$resp" "\"name\":\"graph_node\"" && has "$resp" "\"name\":\"vault_status\"" && has "$resp" "\"name\":\"handoff_status\""'

# ---------- graph_neighbors on the >=3000-edge fixture ----------
txt=$(mcp_call '{"id":"note:test:target.md","direction":"both","limit":10}')
seq=$(seq_of "$txt")
exp=$'out/links/note:test:out1.md\nin/contains/note:test:in-contains.md\nout/about/note:test:ghost.md\nin/links/note:test:in1.md\nout/contains/note:test:out2.md'
t 'both: neighbors correct and in file order' '[[ $seq == "$exp" ]]'
t 'both: not truncated under limit' 'has "$txt" "\"truncated\":false"'
t 'both: counterpart in TSV resolves to node' 'has "$txt" "\"id\":\"note:test:out1.md\",\"kind\":\"note\""'
t 'both: counterpart missing from TSV is node null' 'has "$txt" "\"edge_kind\":\"about\",\"id\":\"note:test:ghost.md\",\"node\":null"'
t 'both: backslash chunk skipped' '! has "$txt" bad'
t 'both: filler edges are not neighbors' '[[ $seq != *fill* ]]'

txt=$(mcp_call '{"id":"note:test:target.md","direction":"in","limit":100}')
seq=$(seq_of "$txt")
exp=$'in/contains/note:test:in-contains.md\nin/links/note:test:in1.md'
t 'direction=in filters out-edges' '[[ $seq == "$exp" ]]'

txt=$(mcp_call '{"id":"note:test:target.md","direction":"out","edge_kind":"contains","limit":100}')
seq=$(seq_of "$txt")
t 'direction=out + edge_kind=contains' '[[ $seq == "out/contains/note:test:out2.md" ]]'

txt=$(mcp_call '{"id":"note:test:target.md","direction":"both","edge_kind":"contains","limit":100}')
seq=$(seq_of "$txt")
exp=$'in/contains/note:test:in-contains.md\nout/contains/note:test:out2.md'
t 'edge_kind=contains both directions' '[[ $seq == "$exp" ]] && has "$txt" "\"truncated\":false"'

txt=$(mcp_call '{"id":"note:test:target.md","direction":"both","limit":2}')
seq=$(seq_of "$txt")
exp=$'out/links/note:test:out1.md\nin/contains/note:test:in-contains.md'
t 'limit=2 truncates and drops the extra' '[[ $seq == "$exp" ]] && has "$txt" "\"truncated\":true"'

txt=$(mcp_call '{"id":"note:test:target.md","direction":"both","limit":5}')
t 'limit == match count is not truncated' 'has "$txt" "\"truncated\":false" && [[ $(seq_of "$txt" | wc -l) == 5 ]]'

txt=$(mcp_call '{"id":"note:test:absent.md","limit":10}')
t 'unknown id: empty neighbors, not truncated' 'has "$txt" "\"neighbors\":[]" && has "$txt" "\"truncated\":false"'

txt=$(mcp_call '{"id":"note:test:target.md","direction":"sideways"}')
t 'bad direction is a tool error' 'has "$txt" "\"isError\":true"'

# ---------- gates ----------
EMPTY=$tmp/emptyws
mkdir -p "$EMPTY/.fefo" "$EMPTY/docs/vault"
printf 'fefo 2\nworkspace Empty\nrepo web ../repos/web role=service stack=generic vault=on\n' > "$EMPTY/.fefo/workspace.zsh"
txt=$(mcp_call '{"id":"note:test:target.md"}' "$EMPTY")
t 'missing graph isError (gate preserved)' 'has "$txt" "\"isError\":true" && has "$txt" "graph missing"'

print -r -- "== RESULT: PASS=$PASS FAIL=$FAIL"
(( FAIL == 0 )) || exit 1
exit 0
