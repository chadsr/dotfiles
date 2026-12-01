# Docker

> The Docker MCP gateway: one per host, shared by every client and stopped when idle.

## Requirements and troubleshooting

- `docker-secrets-engine-shim.service` comes from another package: the gateway unit requires it,
  and without it every start fails with "Unit not found".
  `setup.sh` warns when it is missing.
- Exit 78 means the gateway found no token and could not generate the file (`docker-mcp-token` says why).
  Fix the cause, then: `systemctl --user restart docker-mcp-gateway.service`.
- Every container server failing with `initialize: EOF` at once: the gateway's log names no cause;
  `journalctl --user -u docker-secrets-engine-shim.service` shows the secret lookups of that start.
- `chrome-devtools` and `penpot` run from the volumes `setup.sh` fills:
  after a Renovate bump of `docker/.config/docker-mcp/`, run `setup.sh` again.

A server's `tools:` list in `docker/.docker/mcp/profiles/dev-tools.yaml` names the tools the gateway serves;
its other tools are disabled.
A server without a list serves all of them.
An export rewrites the file, so keep comments out of it.

The disabled tools of every server, one line each:

```sh
filter='[.servers[] | .snapshot.server.name as $n'
filter+=' | (((.snapshot.server.tools // []) | map(.name))'
filter+=' - (.tools // ((.snapshot.server.tools // []) | map(.name)))) as $off'
filter+=' | {"server": $n, "off": $off}]'
filter+=' | map(select(.off | length > 0)'
filter+=' | (.server + ": " + (.off | join(", "))))'
docker mcp profile show dev-tools --format json --yq "$filter"
```

For example: `github-official: add_issue_comment, create_branch`.
