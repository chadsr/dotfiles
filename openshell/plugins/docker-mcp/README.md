# docker-mcp plugin

Mounts the host's Docker MCP downloads read-only and provides `MCP_GATEWAY_AUTH_TOKEN` to OpenShell providers.

- Needs `docker-mcp-token` (from the `docker` package) and `docker-mcp-gateway.socket`.
- Mounts `docker-mcp-downloads` at `/mnt/mcp-downloads` (`ro`),
  configures `MCP_GATEWAY` in `/etc/opencode/opencode.json` and allows it in `/etc/opencode/opencode.jsonc`,
  and appends the `/mnt/mcp-downloads` instruction to `/etc/opencode/sandbox.AGENTS.md`.
- Ships `mcp-gateway.yaml`, linked into `~/.config/openshell/profiles/` by `setup.sh` when `docker mcp` is available.
- Supplies `MCP_GATEWAY_AUTH_TOKEN` from `${XDG_STATE_HOME:-$HOME/.local/state}/docker-mcp-gateway/token`.
- Restarts `docker-mcp-gateway.service` if the token rotates and warns if it drifts from the last `oshbx setup`.
- Checks the token file and gateway socket in `oshbx diagnose`.
