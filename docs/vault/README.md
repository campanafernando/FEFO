# FEFO Knowledge Vault

Durable knowledge for this workspace: one fact per note, notes linked with
`[[wikilinks]]` or relative `.md` links. Markdown is the source of truth.

- `00-INDEX.md` — entry point
- `federation.md` — generated workspace snapshot
- `repos/<slug>.md` — generated repo facts plus your `## Notes` section
- `decisions.md` — durable decisions
- `<slug>-vault/` — generated per-repo code vaults (`fefo vault`, gitignored,
  never edited by hand)

Business notes carry frontmatter `type:` and `about: <slug>:<path>` so the
graph can link them to code. `fefo vault` builds one graph over these notes and
the code vaults (`graph.json`, `graph.tsv`); `fefo graph --query <term>`
searches it and `fefo graph` renders it. Run `fefo sync` after changing
`.fefo/workspace.zsh`; run `fefo vault [--changed]` to refresh the code layer.
