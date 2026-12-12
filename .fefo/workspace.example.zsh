# Example manifest. Copy to .fefo/workspace.zsh and edit, or run `fefo init`.
fefo 2
workspace "Example Platform"
subagents cheap
fallback auto
refresh 30m
free zdr
parallel 4
handoff /var/tmp/fefo
browse on
vault on
agents default
claude on
fefo-mcp off

repo platform ../platform role=orchestrator stack=generic
repo web ../platform/web role=frontend stack=next parent=platform free=on
repo api ../api role=backend stack=django ref=develop test="make test" lint="make lint"

mcp plane remote https://plane.example/mcp header="Authorization=Bearer {env:PLANE_TOKEN}"
