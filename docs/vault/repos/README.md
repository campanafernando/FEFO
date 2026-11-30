# Repository notes

FEFO writes one note per manifest repo here (`<slug>.md`): a generated facts
block (role, stack, path, commands, a pointer to the repo's `AGENTS.md`) and a
user-owned `## Notes` section below `<!-- fefo:notes — yours, kept by sync -->`.

Run `fefo sync` after changing the manifest. Do not edit the generated block by
hand; edit `## Notes` or `AGENTS.local.md`. Durable business facts belong in a
note with frontmatter `type:` and `about: <slug>:<path>`.
