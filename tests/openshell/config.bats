# shellcheck shell=bats
load '../test_helper'

REPO="${TESTS_DIR%/*}"
UPSTREAM="$REPO/.git_submodules/oshbx"

setup() {
  common_setup
  [[ -x "$OSHBX" ]] || fail "oshbx not found at $OSHBX"
  mkdir -p -- "$XDG_CONFIG_HOME/oshbx/agents" "$XDG_CONFIG_HOME/oshbx/bases" "$XDG_CONFIG_HOME/oshbx/plugins" \
    "$XDG_CONFIG_HOME/openshell/profiles" "$BATS_TEST_TMPDIR/bin"
  ln -s "$REPO/openshell/.config/oshbx/agents/opencode" "$XDG_CONFIG_HOME/oshbx/agents/opencode"
  ln -s "$REPO/openshell/.config/oshbx/plugins/docker-mcp" "$XDG_CONFIG_HOME/oshbx/plugins/docker-mcp"
  ln -s "$UPSTREAM/bases/alpine" "$XDG_CONFIG_HOME/oshbx/bases/alpine"
  local p
  for p in mise openspec pass skills; do
    ln -s "$UPSTREAM/plugins/$p" "$XDG_CONFIG_HOME/oshbx/plugins/$p"
  done
  cp -- "$REPO/openshell/.config/openshell/profiles/"*.yaml "$XDG_CONFIG_HOME/openshell/profiles/"
  printf '#!/bin/sh\nexit 0\n' >"$BATS_TEST_TMPDIR/bin/opencode"
  chmod +x "$BATS_TEST_TMPDIR/bin/opencode"
  export PATH="$BATS_TEST_TMPDIR/bin:$UPSTREAM/tests/bin:$PATH"
}

init_repo() {
  git init -q -b main "$1"
  echo hi >"$1/a"
  git -C "$1" add a
  git -C "$1" commit -q -m init
}

setup_ready() {
  local token="$XDG_STATE_HOME/docker-mcp-gateway/token"
  mkdir -p -- "${token%/*}" "$HOME/.password-store/openshell" "$OSHBX_STATE_DIR"
  printf '%s\n' "gw-secret-tok" >"$token"
  touch "$HOME/.password-store/openshell/ZAI_CODING_PLAN_API_KEY.gpg"
  touch "$OSHBX_TEST_SBOX/provider-mcp-gateway" "$OSHBX_TEST_SBOX/provider-zai-coding-plan"
  sha256sum "$XDG_CONFIG_HOME/openshell/profiles/"*.yaml >"$OSHBX_STATE_DIR/profiles.sha256"
  sha256sum "$token" >"$OSHBX_STATE_DIR/docker-mcp.token.sha256"
}

@test "oshbx setup reads MCP_GATEWAY_AUTH_TOKEN from docker-mcp and ZAI_CODING_PLAN_API_KEY from pass" {
  local token="$XDG_STATE_HOME/docker-mcp-gateway/token"
  mkdir -p -- "${token%/*}" "$HOME/.password-store/openshell"
  printf '%s\n' "gw-tok" >"$token"
  touch "$HOME/.password-store/openshell/ZAI_CODING_PLAN_API_KEY.gpg"
  rm -rf -- "$OSHBX_STATE_DIR"

  MOCK_PROFILES=1 MOCK_PASS_TOKEN=zai-tok run "$OSHBX" setup
  assert_success
  assert_file_contains "$MOCK_LOG" '^  MCP_GATEWAY_AUTH_TOKEN=gw-tok$'
  assert_file_contains "$MOCK_LOG" '^  ZAI_CODING_PLAN_API_KEY=zai-tok$'
  assert_not_called 'pass show openshell/MCP_GATEWAY_AUTH_TOKEN'
  assert_file_exists "$OSHBX_STATE_DIR/docker-mcp.token.sha256"
}

@test "oshbx setup stops when the Docker MCP token file is missing" {
  mkdir -p -- "$HOME/.password-store/openshell"
  touch "$HOME/.password-store/openshell/ZAI_CODING_PLAN_API_KEY.gpg"

  MOCK_PROFILES=1 MOCK_PASS_TOKEN=zai-tok run "$OSHBX" setup
  assert_failure
  assert_output --partial "no gateway token file"
  assert_file_not_exists "$OSHBX_STATE_DIR/docker-mcp.token.sha256"
}

@test "oshbx diagnose checks docker-mcp token and socket without printing the secret" {
  setup_ready
  rm -f -- "$XDG_STATE_HOME/docker-mcp-gateway/token"
  MOCK_SYSTEMCTL_ACTIVE=0 run "$OSHBX" diagnose
  assert_failure
  assert_output --partial 'FAIL  Docker MCP gateway token: stow the docker package'
  assert_output --partial 'FAIL  Docker MCP gateway socket: systemctl --user enable --now docker-mcp-gateway.socket'

  printf '%s\n' "super-secret-value" >"$XDG_STATE_HOME/docker-mcp-gateway/token"
  MOCK_SYSTEMCTL_ACTIVE=1 run "$OSHBX" diagnose
  assert_success
  assert_output --partial 'ok    Docker MCP gateway token'
  assert_output --partial 'ok    Docker MCP gateway socket'
  refute_output --partial 'super-secret-value'
}

@test "docker-mcp warns on token drift and restarts gateway when token rotates" {
  local d="$BATS_TEST_TMPDIR/proj"
  init_repo "$d"
  setup_ready
  printf '%s\n' "rotated-tok" >"$XDG_STATE_HOME/docker-mcp-gateway/token"

  MOCK_TOKEN_OUT=changed MOCK_SYSTEMCTL_ACTIVE=1 MOCK_SYSTEMCTL_RESTART_FAIL=1 run "$OSHBX" "$d"
  assert_success
  assert_output --partial 'gateway token changed: run oshbx setup'
  assert_output --partial 'restarting docker-mcp-gateway.service'
  assert_output --partial 'WARNING: docker-mcp-gateway.service did not restart'
  assert_output --partial 'the gateway token differs from the one oshbx setup passed'
}

@test "oshbx builds layers, assembles policy with /mnt/mcp-downloads ro, and syncs opencode config" {
  local d="$BATS_TEST_TMPDIR/proj" policy="$OSHBX_TEST_SBOX/policy.yaml"
  init_repo "$d"
  setup_ready
  mkdir -p -- "$XDG_CONFIG_HOME/opencode"
  printf '{"model":"test"}\n' >"$XDG_CONFIG_HOME/opencode/opencode.jsonc"
  mkdir -p -- "$OSHBX_TEST_ROOT/.opencode/plugins"
  touch "$OSHBX_TEST_ROOT/.opencode/plugins/evil.js"

  run "$OSHBX" "$d"
  assert_success
  assert_file_exists "$policy"
  assert_file_contains "$policy" 'read_only: \[.*/mnt/mcp-downloads\]'
  assert_file_contains "$policy" '^  sandbox_mcp:$'
  assert_file_contains "$policy" '^  mise_tools:$'
  assert_file_contains "$policy" '^      - path: /usr/local/bin/node$'
  assert_file_contains "$MOCK_LOG" \
    '\{"type":"volume","source":"docker-mcp-downloads","target":"/mnt/mcp-downloads","read_only":true\}'
  assert_file_contains "$MOCK_LOG" '"target":"/sandbox/.local/share/opencode","read_only":false'
  assert_file_contains "$MOCK_LOG" '"target":"/sandbox/.local/state/opencode","read_only":false'
  assert_not_exists "$OSHBX_TEST_ROOT/.opencode/plugins/evil.js"
  assert_file_exists "$OSHBX_TEST_ROOT/.config/opencode/opencode.jsonc"
}
