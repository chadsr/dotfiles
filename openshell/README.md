# OpenShell

> Run OpenCode for a git repository inside an OpenShell sandbox via [oshbx](https://github.com/chadsr/oshbx).

`setup.sh` clones `oshbx` into `.git_submodules/oshbx` and links the `oshbx` command, the `alpine` base,
and the bundled `mise`, `openspec`, `pass`, and `skills` plugins into this package before stowing.

## Quick start

```sh
pass insert openshell/ZAI_CODING_PLAN_API_KEY  # once
oshbx setup                                    # once
oshbx                                          # from inside a git repository
```

## Configuration

| To change                        | Edit                                                     | Then          |
| -------------------------------- | -------------------------------------------------------- | ------------- |
| The MCP tool allowlist           | `.config/openshell/profiles/mcp-gateway.yaml`            | `oshbx setup` |
| Allowed network access           | `.config/oshbx/agents/opencode/network.yaml`             | `oshbx`       |
| The sandbox image                | `.config/oshbx/agents/opencode/image/`                   | `oshbx`       |
| MCP servers the sandbox may load | `.config/oshbx/agents/opencode/image/sandbox.jsonc`      | `oshbx`       |
| Docker MCP plugin                | `.config/oshbx/plugins/docker-mcp/`                      | `oshbx`       |

- **Secrets** come from `pass` (except `MCP_GATEWAY_AUTH_TOKEN`, from `docker-mcp`).
  Rotate a secret and run `oshbx setup`.
- **Profiles:** `oshbx setup` overwrites the gateway's stored profile with the repo file.
- **Image, policy, or profile changes** replace the sandbox at the next `oshbx` (refused while it holds unpulled work).

## Troubleshooting

- **`no gateway token`**: stow `docker` and run `systemctl --user enable --now docker-mcp-gateway.socket`.
- **`MCP 403`**: `openshell logs <sandbox> --source sandbox | grep DENIED` shows what to allow in
  `.config/openshell/profiles/mcp-gateway.yaml`, then run `oshbx setup`.
- **OpenCode database mismatch after downgrade:** `docker volume rm <sandbox>-data <sandbox>-state`.

## Limits

- The agent cannot run containers or push to GitHub from inside the sandbox.
- `<sandbox>-data` and `<sandbox>-state` outlive sandboxes; remove them by hand when a repository is gone.
- Browser MCP servers run in host containers outside the sandbox's network policy;
  the blocklists in `docker/.docker/mcp/catalogs/` are guardrails only
  (no CIDR ranges, Playwright does not cover redirects, and host aliases bypass literal matching).
