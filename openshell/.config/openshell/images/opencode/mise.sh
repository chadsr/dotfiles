# shellcheck shell=sh
# The login shell of `openshell sandbox exec` resets PATH: put the mise shims back.
export PATH="/sandbox/.local/share/mise/shims:$PATH"
