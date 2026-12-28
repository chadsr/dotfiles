# shellcheck shell=bats
load '../test_helper'

setup() {
  common_setup
  TOKEN_FILE="$XDG_STATE_HOME/docker-mcp-gateway/token"
  # What the mock openssl prints: 64 hex characters, like openssl rand -hex 32.
  NEW_TOKEN=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
}
# Writes $1 to the token file.
write_token() {
  mkdir -p -- "${TOKEN_FILE%/*}"
  printf '%s' "$1" >"$TOKEN_FILE"
}
# Runs docker-mcp-token from the host checkout.
token() { bash "${TESTS_DIR%/*}/docker/.local/bin/docker-mcp-token" "$@"; }

@test "generates a 64-char hex token when the file is missing and prints changed" {
  MOCK_OPENSSL_TOKEN="$NEW_TOKEN" run token
  assert_success
  assert_output changed
  assert_equal "$NEW_TOKEN" "$(cat "$TOKEN_FILE")"
  assert_equal token "$(ls -A "${TOKEN_FILE%/*}")"
}

@test "the token file has mode 600 in a 700 directory and no trailing newline" {
  MOCK_OPENSSL_TOKEN="$NEW_TOKEN" run token
  assert_success
  assert_equal 700 "$(stat -c %a "${TOKEN_FILE%/*}")"
  assert_equal 600 "$(stat -c %a "$TOKEN_FILE")"
  assert_equal 64 "$(stat -c %s "$TOKEN_FILE")"
}

@test "an existing token is kept, nothing is printed and openssl is not asked" {
  write_token old
  MOCK_OPENSSL_RC=1 run token
  assert_success
  assert_output ''
  assert_equal old "$(cat "$TOKEN_FILE")"
}

@test "a token another run wrote meanwhile is kept, nothing is printed, no temp file is left" {
  MOCK_OPENSSL_RACE=1 MOCK_OPENSSL_TOKEN="$NEW_TOKEN" run token
  assert_success
  assert_output ''
  assert_equal other "$(cat "$TOKEN_FILE")"
  assert_equal token "$(ls -A "${TOKEN_FILE%/*}")"
}

@test "an argument is refused" {
  run token --refresh
  assert_failure
  assert_output --partial 'usage: docker-mcp-token'
}

@test "a generated token that is not 64 hex characters is refused; no file is written" {
  MOCK_OPENSSL_TOKEN='not hex' run token
  assert_failure
  assert_output --partial 'could not generate'
  assert_file_not_exists "$TOKEN_FILE"
}

@test "docker-mcp-gateway-run exits 78 when the token cannot be generated" {
  MOCK_OPENSSL_RC=1 run bash "${TESTS_DIR%/*}/docker/.local/bin/docker-mcp-gateway-run"
  assert_failure
  assert_equal 78 "$status"
  assert_output --partial 'could not generate'
}

# Sources the gateway-token plugin the way oshbx does, with docker-mcp on, and calls $3.
plugin() {
  bash -c '
    CMD=$1 STATE_DIR=$2
    is_on() { [[ $1 == docker-mcp ]]; }
    log() { echo "$*"; }
    source "$4"
    "$3"
  ' _ "$@" "${TESTS_DIR%/*}/openshell/.config/oshbx/plugins/gateway-token/plugin.sh"
}

@test "the gateway-token plugin warns on token drift and restarts gateway when token rotates" {
  write_token old-tok
  mkdir -p -- "$XDG_STATE_HOME/oshbx-sync"
  sha256sum "$TOKEN_FILE" >"$XDG_STATE_HOME/oshbx-sync/docker-mcp.token.sha256"
  write_token rotated-tok

  MOCK_TOKEN_OUT=changed MOCK_SYSTEMCTL_ACTIVE=1 MOCK_SYSTEMCTL_RESTART_FAIL=1 \
    run plugin session "$XDG_STATE_HOME/oshbx-sync" gateway_token_ensure
  assert_success
  assert_output --partial 'gateway token changed: run oshbx setup'
  assert_output --partial 'restarting docker-mcp-gateway.service'
  assert_output --partial 'WARNING: docker-mcp-gateway.service did not restart'
  assert_output --partial 'the gateway token differs from the one oshbx setup passed'
}

@test "oshbx setup stores the gateway token in pass, and again only once it differs from the entry" {
  export MOCK_PASS_STORE="$BATS_TEST_TMPDIR/store"
  write_token tok-1
  run plugin setup "$XDG_STATE_HOME/oshbx-sync" gateway_token_setup_pre
  assert_success
  assert_equal tok-1 "$(cat "$MOCK_PASS_STORE/openshell/MCP_GATEWAY_AUTH_TOKEN")"
  assert_equal 'pass show openshell/MCP_GATEWAY_AUTH_TOKEN
pass insert -m -f openshell/MCP_GATEWAY_AUTH_TOKEN' "$(grep '^pass ' "$MOCK_LOG")"
  : >"$MOCK_LOG"
  write_token tok-2
  run plugin setup "$XDG_STATE_HOME/oshbx-sync" gateway_token_setup_pre
  assert_success
  assert_equal tok-2 "$(cat "$MOCK_PASS_STORE/openshell/MCP_GATEWAY_AUTH_TOKEN")"
  : >"$MOCK_LOG"
  run plugin setup "$XDG_STATE_HOME/oshbx-sync" gateway_token_setup_pre
  assert_success
  assert_not_called 'pass insert'
}
