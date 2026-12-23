# shellcheck shell=bats
load '../test_helper'

REPO="${TESTS_DIR%/*}"
CONFIG="$REPO/openshell/.config/oshbx/config"
LOCAL_IMAGE="$REPO/openshell/.config/oshbx/plugins/user/image"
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

# The jq filter of the user Dockerfile's RUN line.
system_filter() {
  sed -n "/| jq -e .*' \\\\$/,/^    ' > / { /| jq -e /d; /^    ' > /d; s/ \\\\$//; p; }" \
    "$LOCAL_IMAGE/Dockerfile" | tr '\n' ' '
}

@test "the user build locks plugins, sets providers, and merges policies with or without docker-mcp" {
  local built filter host="$BATS_TEST_TMPDIR/opencode.json" empty="$BATS_TEST_TMPDIR/empty.json"
  local mcp="$BATS_TEST_TMPDIR/mcp.json"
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

  # With docker-mcp: what its layer left in /etc/opencode/opencode.json stays, the host policies follow.
  printf '%s\n' '{"mcp":{"servers":{"MCP_GATEWAY":{"type":"remote"}}},"policies":[' \
    '{"action":"mcp.use","effect":"deny","resource":"*"},' \
    '{"action":"mcp.use","effect":"allow","resource":"MCP_GATEWAY"}]}' >"$mcp"
  built="$(jq -c --slurpfile cur "$mcp" --slurpfile pkg "$LOCAL_IMAGE/package.json" \
    --slurpfile prov "$LOCAL_IMAGE/providers.json" "$filter" "$host")"
  run jq -c --slurpfile host "$host" --slurpfile mcp "$mcp" \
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

# The position of $1 among the plugins of the config, sorted as oshbx stacks their layers.
rank() { printf '%s\n' "${order[@]}" | grep -nxF -- "$1" | cut -d: -f1; }

@test "the user layer follows the opencode and docker-mcp layers, and leaves their .jsonc files alone" {
  local -a order
  mapfile -t order < <(sed -n 's/^plugins=//p' "$CONFIG" | tr ' ' '\n' | sort)
  assert_not_equal '' "$(rank docker-mcp)$(rank opencode)$(rank user)"
  run test "$(rank docker-mcp)" -lt "$(rank user)"
  assert_success
  run test "$(rank opencode)" -lt "$(rank user)"
  assert_success
  run grep -F -- '/etc/opencode/opencode.jsonc' "$LOCAL_IMAGE/Dockerfile"
  assert_failure
  run grep -F -- '/sandbox/opencode.jsonc' "$LOCAL_IMAGE/Dockerfile"
  assert_failure
}
