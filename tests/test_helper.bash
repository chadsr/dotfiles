# Shared by every test file: `load '../test_helper'` and `setup() { common_setup; }`.
# CI's bats-action sets its own path.
export BATS_LIB_PATH="${BATS_LIB_PATH:-/usr/lib/bats}"
bats_load_library bats-support
bats_load_library bats-assert
bats_load_library bats-file

TESTS_DIR="$(cd -- "${BASH_SOURCE[0]%/*}" && pwd)"
# shellcheck disable=SC2034
OSHBX="${TESTS_DIR%/*}/.git_submodules/oshbx/oshbx"

common_setup() {
  export HOME="$BATS_TEST_TMPDIR/home"
  # docker-mcp-token writes under the state directory: never the live one.
  export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state" TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p -- "$HOME" "$XDG_CONFIG_HOME" "$XDG_STATE_HOME" "$TMPDIR"
  # shellcheck disable=SC2034
  OSHBX_STATE_DIR="$XDG_STATE_HOME/oshbx-sync"
  # The mock openshell's filesystem and its sandbox and provider markers.
  export OSHBX_TEST_ROOT="$BATS_TEST_TMPDIR/sandbox" OSHBX_TEST_SBOX="$BATS_TEST_TMPDIR/sandboxes"
  mkdir -p -- "$OSHBX_TEST_ROOT" "$OSHBX_TEST_SBOX"
  # Every mock logs each call as a line here.
  export MOCK_LOG="$BATS_TEST_TMPDIR/calls.log"
  : >"$MOCK_LOG"
  export PATH="$TESTS_DIR/bin:$PATH"
  # Never the developer's real tools.
  local mock
  for mock in openshell docker openssl pass docker-mcp-token systemctl herdr-core zsh mise; do
    [[ "$(command -v "$mock")" == "$TESTS_DIR/bin/$mock" ]] || fail "mock $mock is not first in PATH"
  done
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
  export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@test GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@test
}

# No logged call starts with $1.
assert_not_called() {
  run grep "^$1" "$MOCK_LOG"
  assert_failure
}

# Forget the calls logged so far.
forget_calls() { : >"$MOCK_LOG"; }
