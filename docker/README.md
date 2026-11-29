# Docker

> The Docker MCP gateway: one per host, shared by every client and stopped when idle.

## Disabled tools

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
