# Docker

> The Docker MCP gateway: one per host, shared by every client and stopped when idle.

`setup.sh` imports `dev-tools` into the gateway, then exports the profile back into the file,
so the file remains the source of truth and loses its comments.
Run `setup.sh` again after a Renovate bump of `docker/.config/docker-mcp/`, so the servers are reinstalled.

- **The gateway fails with "Unit not found"**: `docker-secrets-engine-shim.service` comes from another package,
  and the gateway unit requires it.
- **Every container server fails with `initialize: EOF`**: the gateway's log names no cause.
  `journalctl --user -u docker-secrets-engine-shim.service` shows the secret lookups of that start.
