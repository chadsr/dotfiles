# shellcheck shell=bats
load '../test_helper'

setup() {
  common_setup
  TOKEN_FILE="$XDG_RUNTIME_DIR/docker-mcp-gateway/token"
  # The script checks for the .gpg file before it calls pass.
  export PASSWORD_STORE_DIR="$HOME/.password-store"
  mkdir -p -- "$PASSWORD_STORE_DIR/openshell"
  touch "$PASSWORD_STORE_DIR/openshell/MCP_GATEWAY_AUTH_TOKEN.gpg"
}
# Writes $1 to the token file.
write_token() {
  mkdir -p -- "${TOKEN_FILE%/*}"
  printf '%s' "$1" >"$TOKEN_FILE"
}
# Runs docker-mcp-token from the host checkout.
token() { bash "${TESTS_DIR%/*}/docker/.local/bin/docker-mcp-token" "$@"; }

@test "writes the token from pass when the file is missing" {
  MOCK_PASS_TOKEN=new run token
  assert_success
  assert_output ''
  assert_equal new "$(cat "$TOKEN_FILE")"
}

@test "--refresh prints changed and writes the new token" {
  write_token old
  MOCK_PASS_TOKEN=new run token --refresh
  assert_success
  assert_output changed
  assert_equal new "$(cat "$TOKEN_FILE")"
}

@test "--refresh prints unchanged when the token is the same" {
  write_token same
  MOCK_PASS_TOKEN=same run token --refresh
  assert_success
  assert_output unchanged
  assert_equal same "$(cat "$TOKEN_FILE")"
}

@test "a token with other characters is refused; the file is left as it was" {
  write_token old
  MOCK_PASS_TOKEN='ab cd' run token --refresh
  assert_failure
  assert_output --partial 'characters outside'
  assert_equal old "$(cat "$TOKEN_FILE")"
}

@test "docker-mcp-gateway-run exits 78 when the token cannot be written" {
  MOCK_PASS_RC=1 run bash "${TESTS_DIR%/*}/docker/.local/bin/docker-mcp-gateway-run"
  assert_failure
  assert_equal 78 "$status"
  assert_output --partial 'could not decrypt'
}
