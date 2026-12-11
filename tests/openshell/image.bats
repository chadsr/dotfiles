# shellcheck shell=bats
load '../test_helper'
setup() { common_setup; }

REPO="${TESTS_DIR%/*}"
IMAGE="$REPO/openshell/.config/oshbx/agents/opencode/image"
HOST_CONFIG="$REPO/opencode/.config/opencode/opencode.jsonc"

@test "each plugin is locked in its lockfile, and the image takes its names only from the package files" {
  local name
  local -a names=()
  mapfile -t names < <(jq -r '.dependencies | keys[]' "$IMAGE/package.json")
  assert_not_equal '' "${names[*]}"
  for name in "${names[@]}"; do
    run jq -e ".packages[\"node_modules/$name\"] | .version // .link" "$IMAGE/package-lock.json"
    assert_success
    refute grep -qF "$name" "$IMAGE/Dockerfile" "$IMAGE/install-plugins.sh"
  done
  assert grep -qF 'COPY --chown=1000:1000 --from=plugins /cache/sandbox/ /sandbox/' "$IMAGE/Dockerfile"
}

@test "the host config minus its comment lines is JSON with policies" {
  run sed -E 's#^[[:space:]]*//.*$##' "$HOST_CONFIG"
  assert_success
  run jq -e '.policies | length > 0' <<<"$output"
  assert_success
}

# sandbox.jsonc for jq: its comment lines removed.
sandbox_json() { sed -E 's#^[[:space:]]*//.*$##' "$IMAGE/sandbox.jsonc"; }

@test "sandbox.jsonc names the gateway server, the provider, the permissions and the instructions" {
  local json
  json="$(sandbox_json)"
  run jq -e '.mcp.servers.MCP_GATEWAY and (.providers | length > 0) and (.permissions | length > 0) and .instructions' \
    <<<"$json"
  assert_success
}

@test "sandbox.jsonc admits the gateway MCP server only" {
  assert_equal $'deny *\nallow MCP_GATEWAY' "$(sandbox_json | jq -r '.policies[] | "\(.effect) \(.resource)"')"
}

# The jq filter of the Dockerfile's RUN line.
system_filter() { sed -nE "s/^ +'(.*)' +\\\\\$/\1/p" "$IMAGE/Dockerfile"; }

@test "the build turns every plugin off first, then package.json's plugins on, and keeps opencode.jsonc's policies" {
  local built filter host="$BATS_TEST_TMPDIR/opencode.json"
  filter="$(system_filter)"
  assert_not_equal '' "$filter"
  sed -E 's#^[[:space:]]*//.*$##' "$HOST_CONFIG" >"$host"
  built="$(jq -c --slurpfile pkg "$IMAGE/package.json" "$filter" "$host")"
  run jq -c --slurpfile host "$host" --slurpfile pkg "$IMAGE/package.json" \
    '(.plugins == (["-*", "opencode.*"] + ($pkg[0].dependencies | keys))),
    (.policies == $host[0].policies), (keys == ["plugins", "policies"])' <<<"$built"
  assert_success
  assert_equal $'true\ntrue\ntrue' "$output"
}

@test "the build fails when opencode.jsonc has no policies; the plugins of package.json are the ones on" {
  local filter
  run grep -F '| jq -e ' "$IMAGE/Dockerfile"
  assert_success
  filter="$(system_filter)"
  run jq -e --slurpfile pkg "$IMAGE/package.json" "$filter" <<<'{}'
  assert_failure
  run jq -c --slurpfile pkg "$IMAGE/package.json" "$filter" \
    <<<'{"policies":[{"action":"a","effect":"deny","resource":"r"}]}'
  assert_success
  run jq -c '.plugins' <<<"$output"
  assert_equal "$(jq -c '["-*","opencode.*"] + (.dependencies | keys)' "$IMAGE/package.json")" "$output"
}

@test "sandbox.jsonc is not copied into the sandbox" {
  run grep -F -- '/sandbox/opencode.jsonc' "$IMAGE/Dockerfile"
  assert_failure
}

@test "sandbox.jsonc is copied to /etc/opencode as it is" {
  run grep -F 'COPY sandbox.jsonc /etc/opencode/opencode.jsonc' "$IMAGE/Dockerfile"
  assert_success
}
