# shellcheck shell=bats
load '../test_helper'

REPO="${TESTS_DIR%/*}"
LOCAL_IMAGE="$REPO/openshell/.config/oshbx/plugins/local/image"
MCP_IMAGE="$REPO/openshell/plugins/docker-mcp/image"
HOST_CONFIG="$REPO/opencode/.config/opencode/opencode.jsonc"

@test "each plugin is locked in its lockfile, and the image takes its names only from the package files" {
  local name
  local -a names=()
  mapfile -t names < <(jq -r '.dependencies | keys[]' "$LOCAL_IMAGE/package.json")
  assert_not_equal '' "${names[*]}"
  for name in "${names[@]}"; do
    run jq -e ".packages[\"node_modules/$name\"] | .version // .link" "$LOCAL_IMAGE/package-lock.json"
    assert_success
    refute grep -qF "$name" "$LOCAL_IMAGE/Dockerfile" "$LOCAL_IMAGE/install-plugins.sh"
  done
  assert grep -qF 'COPY --chown=1000:1000 --from=plugins /cache/sandbox/ /sandbox/' "$LOCAL_IMAGE/Dockerfile"
}

@test "the host config minus its comment lines is JSON with policies" {
  run sed -E 's#^[[:space:]]*//.*$##' "$HOST_CONFIG"
  assert_success
  run jq -e '.policies | length > 0' <<<"$output"
  assert_success
}

@test "docker-mcp opencode.json configures and admits only MCP_GATEWAY" {
  run jq -e '.mcp.servers.MCP_GATEWAY and (keys == ["mcp", "policies"])' "$MCP_IMAGE/opencode.json"
  assert_success
  assert_equal 'allow MCP_GATEWAY' "$(jq -r '.policies[] | "\(.effect) \(.resource)"' "$MCP_IMAGE/opencode.json")"
  assert grep -qF '/mnt/mcp-downloads' "$MCP_IMAGE/Dockerfile"
}

# The awk program of the docker-mcp Dockerfile's RUN line.
mcp_allow_filter() {
  sed -n "/^RUN awk ' \\\\$/,/' \\\\$/ { /^RUN awk /d; s/ \\\\$//; s/'$//; p; }" "$MCP_IMAGE/Dockerfile" |
    tr '\n' ' '
}

@test "docker-mcp appends its allow to the .jsonc after the deny, and fails without a policies block" {
  local jsonc="$BATS_TEST_TMPDIR/opencode.jsonc" program
  program="$(mcp_allow_filter)"
  assert_not_equal '' "$program"
  printf '%s\n' '{' '  "permissions": [' '    {}' '  ],' '  "policies": [' \
    '    { "action": "mcp.use", "effect": "deny", "resource": "*" }' '  ]' '}' >"$jsonc"
  run awk "$program" "$jsonc"
  assert_success
  run jq -e '.permissions == [{}] and .policies == [
    { "action": "mcp.use", "effect": "deny", "resource": "*" },
    { "action": "mcp.use", "effect": "allow", "resource": "MCP_GATEWAY" } ]' <<<"$output"
  assert_success
  run awk "$program" /dev/null
  assert_failure
}

# The jq filter of the local Dockerfile's RUN line.
system_filter() {
  sed -n "/| jq -e .*' \\\\$/,/^    ' > / { /| jq -e /d; /^    ' > /d; s/ \\\\$//; p; }" \
    "$LOCAL_IMAGE/Dockerfile" | tr '\n' ' '
}

@test "the local build locks plugins, sets providers, and merges policies with or without docker-mcp" {
  local built filter host="$BATS_TEST_TMPDIR/opencode.json" empty="$BATS_TEST_TMPDIR/empty.json"
  filter="$(system_filter)"
  assert_not_equal '' "$filter"
  sed -E 's#^[[:space:]]*//.*$##' "$HOST_CONFIG" >"$host"
  printf '{}\n' >"$empty"

  # Without docker-mcp: no mcp block, host policies + locked plugins + providers.
  built="$(jq -c --slurpfile cur "$empty" --slurpfile pkg "$LOCAL_IMAGE/package.json" \
    --slurpfile prov "$LOCAL_IMAGE/providers.json" "$filter" "$host")"
  run jq -c --slurpfile host "$host" --slurpfile pkg "$LOCAL_IMAGE/package.json" \
    --slurpfile prov "$LOCAL_IMAGE/providers.json" \
    '(.plugins == (["-*", "opencode.*"] + ($pkg[0].dependencies | keys))),
    (.providers == $prov[0].providers),
    (.policies == $host[0].policies),
    (keys == ["plugins", "policies", "providers"])' <<<"$built"
  assert_success
  assert_equal $'true\ntrue\ntrue\ntrue' "$output"

  # With docker-mcp: preserves MCP_GATEWAY and prepends its allow policy.
  built="$(jq -c --slurpfile cur "$MCP_IMAGE/opencode.json" --slurpfile pkg "$LOCAL_IMAGE/package.json" \
    --slurpfile prov "$LOCAL_IMAGE/providers.json" "$filter" "$host")"
  run jq -c --slurpfile host "$host" --slurpfile mcp "$MCP_IMAGE/opencode.json" \
    '(.mcp == $mcp[0].mcp),
    (.policies == ($mcp[0].policies + $host[0].policies)),
    (keys == ["mcp", "plugins", "policies", "providers"])' <<<"$built"
  assert_success
  assert_equal $'true\ntrue\ntrue' "$output"
}

@test "the build fails when opencode.jsonc has no policies; the plugins of package.json are the ones on" {
  local filter empty="$BATS_TEST_TMPDIR/empty.json"
  printf '{}\n' >"$empty"
  run grep -F '| jq -e ' "$LOCAL_IMAGE/Dockerfile"
  assert_success
  filter="$(system_filter)"
  run jq -e --slurpfile cur "$empty" --slurpfile pkg "$LOCAL_IMAGE/package.json" \
    --slurpfile prov "$LOCAL_IMAGE/providers.json" "$filter" <<<'{}'
  assert_failure
  run jq -c --slurpfile cur "$empty" --slurpfile pkg "$LOCAL_IMAGE/package.json" \
    --slurpfile prov "$LOCAL_IMAGE/providers.json" "$filter" \
    <<<'{"policies":[{"action":"a","effect":"deny","resource":"r"}]}'
  assert_success
  run jq -c '.plugins' <<<"$output"
  assert_equal "$(jq -c '["-*","opencode.*"] + (.dependencies | keys)' "$LOCAL_IMAGE/package.json")" "$output"
}

@test "local layer does not overwrite upstream /etc/opencode/opencode.jsonc or /sandbox/opencode.jsonc" {
  run grep -F -- '/etc/opencode/opencode.jsonc' "$LOCAL_IMAGE/Dockerfile"
  assert_failure
  run grep -F -- '/sandbox/opencode.jsonc' "$LOCAL_IMAGE/Dockerfile"
  assert_failure
}
