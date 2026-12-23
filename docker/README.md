# Docker

> The Docker MCP gateway: one per host, shared by every client and stopped when idle.

## Layout

- `.config/systemd/user/` holds the gateway units.
  The socket on docker0 starts a proxy, which starts the gateway and stops it after five idle minutes.
  The token service runs at the start of a graphical session.
- `.docker/mcp/profiles/dev-tools.yaml` is the profile the gateway serves.
  The server definitions it uses are in `.docker/mcp/catalogs/`.
- `.config/docker-mcp/` installs into volumes what the `chrome-devtools` and `penpot` servers run,
  pinned by its lockfiles, and what the `trawl` server runs, pinned by the digest of its image there.
- `.local/bin/` holds the scripts the units run: `docker-mcp-gateway-run`,
  `docker-mcp-gateway-wait` and `docker-mcp-token`.

## Setup

`setup.sh` enables the socket and the token service, runs the three installs and imports `dev-tools` into the gateway.
It then exports the profile back to the file, so the file remains the source of truth and loses any comments in it.
Run `setup.sh` again after a Renovate bump of `docker/.config/docker-mcp/`, so the servers are reinstalled.

A server's `tools:` list in the profile names the tools the gateway serves.
A server without a list serves all of its tools.

## Troubleshooting

- **The gateway fails with "Unit not found"**: `docker-secrets-engine-shim.service` comes from another package,
  and the gateway unit requires it.
- **Exit status 78**: the gateway found no token and could not generate one.
  `docker-mcp-token` says why.
  Fix the cause, then run `systemctl --user restart docker-mcp-gateway.service`.
- **Every container server fails with `initialize: EOF`**: the gateway's log names no cause.
  `journalctl --user -u docker-secrets-engine-shim.service` shows the secret lookups of that start.
