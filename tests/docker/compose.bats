# shellcheck shell=bats
load '../test_helper'

DOCKER_DIR="${TESTS_DIR%/*}/docker"

setup() { common_setup; }

@test "the chown container is a one-shot: removed first, run with --rm under a fixed name, never up" {
  # The script calls docker by absolute path: a copy goes through the mock.
  local script="$BATS_TEST_TMPDIR/docker-mcp-gateway-run"
  sed 's#/usr/bin/docker#docker#g' "$DOCKER_DIR/.local/bin/docker-mcp-gateway-run" >"$script"
  mkdir -p -- "${XDG_STATE_HOME}/docker-mcp-gateway"
  printf t >"${XDG_STATE_HOME}/docker-mcp-gateway/token"
  run bash "$script"
  [ "$status" -eq 0 ]
  local calls='docker rm -f docker-mcp-chown-downloads|run --rm --no-deps --name docker-mcp-chown-downloads'
  run grep -nE "$calls" "$MOCK_LOG"
  [ "${#lines[@]}" -eq 2 ]
  [[ "$output" == *"docker rm -f docker-mcp-chown-downloads"$'\n'*"chown-downloads chown-downloads"* ]]
  run grep -E 'docker compose.* (up|create)( |$)' "$MOCK_LOG"
  assert_failure
  grep -qF 'docker mcp gateway run --transport streaming --host 172.17.0.1 --port 18811 --profile dev-tools' "$MOCK_LOG"
}

@test "compose reads the file; the volume is external, the image pinned by digest" {
  docker compose version >/dev/null 2>&1 || skip "no docker compose"
  docker compose -f "$DOCKER_DIR/.config/docker-mcp/compose.yaml" config --quiet
  grep -qE '^\s+external: true' "$DOCKER_DIR/.config/docker-mcp/compose.yaml"
  grep -qE '^\s+image: \S+@sha256:[a-f0-9]{64}$' "$DOCKER_DIR/.config/docker-mcp/compose.yaml"
}
