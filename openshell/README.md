# OpenShell

> Run OpenCode for a git repository inside an OpenShell sandbox.
> Your working tree goes in, and the agent's work comes back when you quit.

## Quick start

You need the `openshell` CLI with its gateway, Docker and `pass`.

```sh
pass insert openshell/ZAI_CODING_PLAN_API_KEY # once
oc setup                                     # once
oc                                           # from inside a git repository
```

The first `oc` builds the image and creates the sandbox.

## Usage

| Command            | Does                                                  |
| ------------------ | ----------------------------------------------------- |
| `oc [dir]`         | Sync in, run OpenCode, sync out.                      |
| `oc pull [dir]`    | Bring the sandbox's commits and edits back, anytime.  |
| `oc push [dir]`    | Send your branch and uncommitted files.               |
| `oc stop [dir]`    | Sync out, then stop the sandbox.                      |
| `oc rebuild [dir]` | Rebuild the image even when its files did not change. |
| `oc setup`         | Import or update the profiles and providers.         |
| `oc ls`            | List each sandbox with its checkout.                 |

`[dir]` defaults to the current directory.
Only one session can run in a repository at a time.
A sandbox is named `oc-`, 6 characters of the directory's basename, and 8 of the hash of its path.

## How it works

1. **In:** `oc` sends your branch and working tree, including uncommitted edits.
   Your skills and OpenCode config go in as well, as does any openspec store the repository declares.
   `mise install` runs for the repository's tools.
   This repository's are in the image already, installed from its `mise.lock` at build time.
2. **Run:** OpenCode runs in the sandbox with placeholders instead of secrets.
   The only thing of yours it can see is the MCP downloads volume, which is mounted read-only.
   The MCP servers stay on the host, behind the `mcp-gateway` allowlist.
   Its sessions and prompt history stay in Docker volumes, `<sandbox>-data` and `<sandbox>-state`.
   They outlive the sandbox: a replacement keeps them.
3. **Out:** when you quit, the agent's commits fast-forward your branch
   and its uncommitted edits land on your working tree.
   Hunks that clash with your own edits are written to `<file>.rej` files.
   Commits that cannot fast-forward, because your branch moved, wait on `refs/oc-sync/<sandbox>` for a `git merge`.
   Their changes still come back as uncommitted edits.

## Configuration

Everything lives in `.config/openshell/`.
The code is `.local/bin/oc` and `.local/lib/oc/sandbox.sh`.

| To change              | Edit                        | Then       |
| ---------------------- | --------------------------- | ---------- |
| The MCP tool allowlist | `profiles/mcp-gateway.yaml` | `oc setup` |
| Allowed network access | `policies/opencode.yaml`    | `oc`       |
| The sandbox image      | `images/opencode/`          | `oc`       |

`oc setup` overwrites the gateway's stored profile with the file in the repository, so edits made with the CLI are lost.
In the profile, `deny_rules` take precedence over `rules`.
When the image, policy or profile changes, the next `oc` replaces the sandbox.
It refuses to do so while the sandbox still holds unpulled work.

## Secrets

`oc setup` reads each provider's secret from the `pass` entry named in its profile.
To rotate a secret, update the entry and run `oc setup` again.
`docker-mcp-token` generates the gateway token, which is kept under `$XDG_STATE_HOME/docker-mcp-gateway/`.

## Troubleshooting

- **`no gateway token`**: MCP is off, but the session runs.
  Stow the `docker` package, then start the gateway with `systemctl --user enable --now docker-mcp-gateway.socket`.
- **`missing pass entry`**: run `pass insert openshell/<VAR>`, then `oc setup`.
- **`MCP 403`**: `openshell logs <sandbox> --source sandbox | grep DENIED` shows what to allow in
  `profiles/mcp-gateway.yaml`.
  Allow it, then run `oc setup`.
- **`holds unsynced work`**: run `oc pull <dir>` to bring the work back,
  or delete the state file it names to discard it.
- **`*.rej` files**: the agent changed lines you had changed too.
  Merge them by hand.
  The full patch is kept in `~/.local/state/oc-sync/<sandbox>.rejected-<time>.patch`.
- **OpenCode cannot read its sessions after an image downgrade**: a newer OpenCode may have upgraded its database.
  Start over with `docker volume rm <sandbox>-data <sandbox>-state`.

## Limits

- Your edits reach the sandbox at the next `oc`, and the agent's work reaches the host only through a pull:
  `oc pull` in another terminal, while the session runs, or the one at exit.
- A pull that fast-forwards your branch resets the index: what you had staged on the host stays in its working tree,
  unstaged.
- gitignored files are not sent.
  A submodule goes in as a plain directory, and edits inside it stay there.
- Stashes and commits on a branch the agent left stay in the sandbox.
- The agent cannot run containers or push to GitHub from inside the sandbox.
- The session volumes are yours: neither `oc` nor OpenShell removes them.
  Delete them by hand once a repository is gone.
