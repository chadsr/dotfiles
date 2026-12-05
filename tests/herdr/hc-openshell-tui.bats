# shellcheck shell=bats
load '../test_helper'
setup() { common_setup; }

# The script in the host checkout.
TUI="${TESTS_DIR%/*}/herdr/.local/bin/hc-openshell-tui"
tui() { bash "$TUI" "$@"; }
b64() { printf -- '%s' "$1" | base64 | tr -d '\n'; }

@test "starts a kept terminal that Sheprd shows as a tab of the OpenShell workspace" {
  local expected="herdr-core run --keep --bg --name openshell-tui --no-parent"
  expected+=" --label sheprd.new_workspace=$HOME --label sheprd.new_workspace_title=OpenShell"
  run tui
  assert_success
  assert_output ''
  assert_equal "$expected -- $(readlink -f -- "$TUI") --run" "$(cat "$MOCK_LOG")"
}

@test "starts nothing when openshell is not installed" {
  PATH="${PATH#"$TESTS_DIR/bin:"}" run tui
  assert_success
  assert_output ''
  assert_not_called herdr-core
}

@test "inside the terminal: tells herdr-core how to resume it, then runs the TUI" {
  local re body mac
  # pid, time, argv, and the signature of the body, between ESC ] 7577 ; and ESC \.
  re=$'^\e\\]7577;pid=([0-9]+):time=([0-9]+):argv=([A-Za-z0-9+/=]+),([A-Za-z0-9+/=]+):mac=([0-9a-f]{64})\e\\\\$'
  export OSC7577_TOKEN=tok
  run tui --run
  assert_success
  assert_equal 'zsh -c exec openshell term' "$(cat "$MOCK_LOG")"
  [[ "$output" =~ $re ]]
  body="pid=${BASH_REMATCH[1]}:time=${BASH_REMATCH[2]}:argv=${BASH_REMATCH[3]},${BASH_REMATCH[4]}"
  assert_equal "$(b64 "$(readlink -f -- "$TUI")")" "${BASH_REMATCH[3]}"
  assert_equal "$(b64 --run)" "${BASH_REMATCH[4]}"
  mac=$(printf '%s:%s' "$body" tok | sha256sum)
  assert_equal "${mac%% *}" "${BASH_REMATCH[5]}"
}
