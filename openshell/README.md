# OpenShell

> Run OpenCode for a git repository inside an OpenShell sandbox via [oshbx](https://github.com/chadsr/oshbx).

`setup.sh` clones `oshbx` into `.git_submodules/oshbx` and links the `oshbx` command
before stowing. oshbx finds the plugins it bundles in that checkout; this package holds only what is yours:

- `.config/oshbx/config`: the plugins to load, the harness, and the plugin that gives secrets.
- `.config/oshbx/plugins/user/`: your plugin: the network access, the tools of the sandbox image,
  and the sync of the gateway token.
- `.config/oshbx/plugins/docker-mcp/profile.yaml`: replaces the profile oshbx bundles for `docker-mcp`,
  which lets every method through, with one that allows the MCP tools on its list.
  `setup.sh` links the rest of that plugin from the checkout.

## Quick start

```sh
pass insert openshell/ZAI_CODING_PLAN_API_KEY  # once
./setup.sh                                    # links oshbx and stows
oshbx setup                                   # once, and after an edit of a profile
oshbx                                         # from inside a git repository
```

## Configuration

| To change                             | Edit                                               | Then          |
| ------------------------------------- | -------------------------------------------------- | ------------- |
| Plugins, harness, secret plugin       | `.config/oshbx/config` (`oshbx plugins` edits it)  | `oshbx setup` |
| The MCP tool allowlist                | `.config/oshbx/plugins/docker-mcp/profile.yaml`    | `oshbx setup` |
| Allowed network access                | `.config/oshbx/plugins/user/network.yaml`      | `oshbx`       |
| The sandbox image                     | `.config/oshbx/plugins/user/image/`            | `oshbx`       |

- **A provider oshbx bundles**: `pass insert openshell/<KEY>`, `oshbx plugins enable <plugin>`, `oshbx setup`.
- **Secrets** come from `pass`, under `openshell/`.
  `oshbx setup` stores the gateway token there itself.
  Rotate a secret and run `oshbx setup`.
- **Image layers** stack in the order of the plugin names, and a later layer replaces the files of an earlier one:
  `user` sorts after `opencode` and `docker-mcp` on purpose.
- **Image, policy, or profile changes** replace the sandbox at the next `oshbx` (refused while it holds unpulled work).

## Troubleshooting

- **`no gateway token`**: stow `docker` and run `systemctl --user enable --now docker-mcp-gateway.socket`.
- **`MCP 403`**: `openshell logs <sandbox> --source sandbox | grep DENIED` shows what to allow in the profile,
  then run `oshbx setup`.
- **Anything else**: `oshbx diagnose` checks the gateway, the token, and the socket.
- **OpenCode database mismatch after downgrade:** `docker volume rm <sandbox>-data <sandbox>-state`.

## Limits

- The agent cannot run containers or push to GitHub from inside the sandbox.
- `<sandbox>-data` and `<sandbox>-state` outlive sandboxes; remove them by hand when a repository is gone.
- Browser MCP servers run in host containers outside the sandbox's network policy;
  the blocklists in `docker/.docker/mcp/catalogs/` are guardrails only
  (no CIDR ranges, Playwright does not cover redirects, and host aliases bypass literal matching).
