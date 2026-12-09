# shellcheck shell=sh
# The login shell of `openshell sandbox exec` resets PATH: put the mise shims back.
export PATH="/sandbox/.local/share/mise/shims:$PATH"

export MISE_NODE_FLAVOR=musl

# The sandbox's mise can predate the lockfile format.
export MISE_LOCKFILE=false
