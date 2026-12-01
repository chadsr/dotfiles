# OpenShell

> Run OpenCode for a git repository inside an OpenShell sandbox: your working tree goes in,
> and the agent's work comes back when you quit.

## Quick start

You need the `openshell` CLI with its gateway running, Docker and `pass`.
The MCP servers also need the `docker` package.
`setup.sh` stows this package and links `gateway.toml` for the gateway.

```sh
# 1. the secret (once)
pass insert openshell/ZAI_CODING_PLAN_API_KEY
# 2. the profiles and providers (once)
oc setup
# 3. a session, from anywhere inside a git repository
oc
```

The first `oc` builds the image `openshell-opencode` and creates the sandbox.
So does the first one after a change in `images/opencode/`.
OpenCode works on a copy of the repository; when you quit,
the agent's commits land on your branch and its uncommitted edits on your working tree.

## Usage

| Command            | Does                                                  |
| ------------------ | ----------------------------------------------------- |
| `oc [dir]`         | Sync in, run OpenCode, sync out.                      |
| `oc pull [dir]`    | Bring the sandbox's commits and edits back.           |
| `oc push [dir]`    | Send your branch and uncommitted files.               |
| `oc stop [dir]`    | Sync out, then stop the sandbox.                      |
| `oc rebuild [dir]` | Rebuild the image even when its files did not change. |
| `oc setup`         | Import or update the profiles and providers.         |

`[dir]` defaults to the current directory.
One session per repository at a time: a second `oc` there stops at a lock.

## How it works

1. **In:** the commits of your branch as a git bundle, then the tracked and not-ignored files,
   uncommitted edits included.
   Your `~/.agents/skills` and OpenCode config are copied in too, and `mise install` runs for the repository's tools.
   A declared openspec store (`store:` in `openspec/config.yaml`) goes in the same way, registered in the sandbox.
2. **Run:** OpenCode in the sandbox, with nothing of yours mounted and placeholders instead of secrets.
   The one mount is the host's Docker MCP downloads, read-only at `/mnt/mcp-downloads`.
   MCP servers stay on the host, behind the allowlist of the `mcp-gateway` profile.
3. **Out:** the agent's commits fast-forward your branch,
   or wait on `refs/oc-sync/<sandbox>` for a `git merge` when your branch moved since launch.
   A second tip parked there goes to `refs/oc-sync/<sandbox>-<hash>`.
   A fast-forward keeps your uncommitted files; staged changes become unstaged.
   The agent's uncommitted edits come back as one patch;
   a hunk that clashes with your own edits is left in a `<file>.rej` file.

## Configuration

Everything lives in `.config/openshell/`.
The code is `.local/bin/oc` and its sandbox side, `.local/lib/oc/sandbox.sh`.

| To change              | Edit                        | Then         |
| ---------------------- | --------------------------- | ------------ |
| The MCP tool allowlist | `profiles/mcp-gateway.yaml` | `oc setup`   |
| Allowed network access | `policies/opencode.yaml`    | `oc`         |
| The sandbox image      | `images/opencode/`          | `oc`         |
| The downloads mount    | `oc` (`DOWNLOADS_MOUNT`)    | `oc`         |

The downloads path is also in `policies/opencode.yaml`.

In the profile, `deny_rules` win over `rules`.
Do not add the MCP endpoint to the policy: the profile contributes it.

`oc setup` works one way: it replaces the gateway's stored profile with the repo file.
A change made with the CLI is lost unless you copy it into the file first.
`oc` stops with `run 'oc setup'` when a profile file changed since the last one.
A sandbox gets `policies/opencode.yaml` when it is created,
so an edit made with `openshell policy` is replaced at the next recreation.

The downloads mount needs `allow_driver_config` in `gateway.toml`, which the gateway reads when it starts.
`docker-mcp-gateway-run` creates the `docker-mcp-downloads` volume with the labels the gateway requires,
and gives its root to uid 1000, the user of the servers that write to it, at every start.
`oc` creates the labelled volume only when it is missing; the sandbox only reads it.

> [!IMPORTANT]
> A changed image, policy or profile makes the next `oc` replace the sandbox,
> and work that was not pulled is gone with it.
> `oc` refuses while the sandbox holds unsynced work.

## Secrets

`pass` is where every secret comes from, except the gateway token:
`docker-mcp-token` generates that once and keeps it in `$XDG_STATE_HOME/docker-mcp-gateway/token`
(mode 600), on disk because the OpenShell gateway holds a copy of it.
`oc setup` creates each provider from the `pass` entry `openshell/<ENV_VAR>` named in its profile,
stores that entry's current value again on every run, and stores the token file's value.

To rotate a value, update the `pass` entry, then run `oc setup`: it updates the providers.
To rotate the token, delete the token file and run `oc setup`: the token comes back,
a running gateway restarts and the provider follows.
A session that is already open, in a sandbox or on the host, needs a restart.

## Troubleshooting

- **`WARNING: no gateway token` or `WARNING: docker-mcp-token not found`**: MCP is refused, the session still runs.
  Stow the `docker` package and start the gateway socket:

  ```sh
  systemctl --user enable --now docker-mcp-gateway.socket
  ```

  A start that fails (exit status 78) could not write the token file: see `docker/README.md`.

- **`ERROR: missing pass entry openshell/<VAR>`**: add it with `pass insert openshell/<VAR>`, then run `oc setup` again.

- **MCP 403 in the sandbox** (`Version negotiation failed`):
  `openshell logs <sandbox> --source sandbox | grep DENIED` prints the denied protocol version or method.
  Allow it in `profiles/mcp-gateway.yaml` and run `oc setup`.

- **`… holds unsynced work`**: the sandbox has work that is not on the host yet.
  `oc pull <dir>` brings it back; delete the state file it names to discard it.

- **`ERROR: the work is still in sandbox …`**: nothing is lost.
  Fix the cause, then run `oc pull <dir>`.

- **`ERROR: … is gone`**: the checkout is no longer in the sandbox, or the sandbox itself is gone.
  What changed there since the last sync cannot be pulled;
  `oc` drops the state file and the next `oc` sends a full copy.

- **`ERROR: sandbox … does not start`**: `oc` prints the gateway's message.
  A sandbox that stays in an error state needs `openshell sandbox stop <sandbox>`, then `oc` again.
  With unsynced work inside, `oc` keeps the sandbox and names the state file.

- **`sandbox create` fails naming a label of `docker-mcp-downloads`**:
  a Docker MCP server created the volume without it.
  Run `docker volume rm docker-mcp-downloads` while no MCP server or sandbox holds it; the next `oc` creates it again.

- **`*.rej` files**: the agent changed lines you had changed too.
  Merge them by hand; the whole patch is kept as `~/.local/state/oc-sync/<sandbox>.rejected-<time>.patch`.

- **`ERROR: nothing was applied: git apply drops a file …`**:
  you deleted or renamed on the host a file the agent edited,
  or you created a file with the name of one the agent added.
  Nothing is applied and the pull is not recorded.
  Set the host file right and run `oc pull <dir>`, or delete the state file to discard the sandbox's work.

## Limits

- Host edits reach the sandbox at the next `oc`; the sandbox's work reaches the host only through a pull.
- gitignored files are not sent.
- A submodule goes in as a plain directory: its files are there, but edits inside it do not come back.
- Stashes and commits on other branches stay in the sandbox; they are gone when the sandbox is replaced.
- Containers cannot run inside a sandbox: the agent can write a Dockerfile or compose file, but you run it on the host.
- Two sessions that declare one openspec store pull one after the other;
  the second one's commits wait on `refs/oc-sync/<sandbox>` in the store.
- Only the store itself is synced, not the `members` its context lists.
- The agent cannot push to GitHub from inside the sandbox.
  Commits leave through a pull.
- `basedpyright-langserver` is not in the image; a repository that needs it must provide it through mise.
- Nothing removes `refs/oc-sync/<sandbox>` or the `*.rejected-*.patch` and `*.lock` files under the state directory.
- The MCP tools are deliberate egress: navigation, `browser_evaluate`, `evaluate_script`, and anymd's `read`,
  `outline` and `search`, which take a URL.
  What an injected agent can send out is what it has read, never a credential: the sandbox holds placeholders.
  The browser catalogs block the docker0 address and the host aliases as a guardrail
  (a redirect bypasses it); the LAN stays reachable.
