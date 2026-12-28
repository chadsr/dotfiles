# shellcheck shell=bats
load '../test_helper'
bats_require_minimum_version 1.5.0

REPO="${TESTS_DIR%/*}"
CATALOGS="$REPO/docker/.docker/mcp/catalogs"
GATEWAY="$REPO/docker/.docker/mcp/profiles/dev-tools.yaml"
BUNDLED="$REPO/.git_submodules/oshbx/plugins/docker-mcp/profile.yaml"
DENY="$REPO/openshell/.config/oshbx/plugins/docker-mcp.d/20-gateway-tools.yaml"

@test "a browser cannot upload files, run code, or install a browser" {
  for name in browser_drop browser_file_upload browser_run_code_unsafe browser_emulate_media browser_find; do
    run ! grep -qw "$name" "$GATEWAY"
    grep -qw "playwright__$name" "$DENY"
  done
  run ! grep -qw upload_file "$GATEWAY"
  grep -qw chrome_devtools__upload_file "$DENY"
  test -f "$CATALOGS/camoufox.yaml"
  for var in CAMOUFOX_MCP_ALLOW_EVALUATE CAMOUFOX_MCP_ALLOW_UNSAFE_OPTIONS; do
    run ! grep -qw "$var" "$CATALOGS/camoufox.yaml" "$GATEWAY"
  done
}

@test "every browser blocks the host's addresses, in the catalogs and in the gateway profile" {
  for host in 172.17.0.1 host.docker.internal host.openshell.internal localhost 127.0.0.1 169.254.169.254; do
    grep -qF -- "--blockedUrlPattern='*://$host:*/*'" "$CATALOGS/chrome-devtools.yaml"
    grep -qF -- "--blockedUrlPattern='*://$host:*/*'" "$GATEWAY"
    playwright="http://$host;https://$host;http://$host:*;https://$host:*"
    grep -qF "$playwright" "$CATALOGS/playwright.yaml"
    grep -qF "$playwright" "$GATEWAY"
  done
  grep -qF -- '--fileNavigations=false' "$CATALOGS/chrome-devtools.yaml" "$GATEWAY"
  grep -qF PLAYWRIGHT_MCP_BLOCKED_ORIGINS "$CATALOGS/playwright.yaml" "$GATEWAY"
  run ! grep -qw CAMOUFOX_MCP_ALLOWED_PRIVATE_HOSTS "$CATALOGS/camoufox.yaml" "$GATEWAY"
}

# The tools the profile serves, as the gateway names them; with "unserved", those a `tools` list excludes.
profile_tools() {
  awk -v mode="$1" '
    function out(name) { print prefix ? prefix "__" name : name }
    function emit(   name) {
      if (mode == "unserved") { for (name in all) if (n && !(name in listed)) out(name) }
      else if (n) { for (name in listed) out(name) }
      else { for (name in all) out(name) }
    }
    /^  - type: / {
      emit()
      for (name in all) delete all[name]
      for (name in listed) delete listed[name]
      n = 0
      prefix = ""
    }
    $0 == "    tools:" { picking = 1; next }
    picking && /^      - / { listed[substr($0, 9)] = 1; n++; next }
    picking && !NF { next }
    picking { picking = 0 }
    $0 == "        tools:" { dumping = 1; next }
    dumping && /^          - name: / { all[substr($0, 19)] = 1; next }
    dumping && !/^          / && NF { dumping = 0 }
    /^        prefix: / { prefix = substr($0, 17) }
    END { emit() }
  ' "$2"
}

denied() {
  awk '/^ +tool: / { sub(/^ +tool: /, ""); print }' "$1"
}

endpoint() {
  awk '
    /^ *binaries: \[/ {
      line = $0; sub(/^ *binaries: \[/, "", line); sub(/\]$/, "", line)
      n = split(line, path, ", "); for (i = 1; i <= n; i++) print "binary " path[i]; next
    }
    /^ *- path: / { print "binary " $NF; next }
    /^ *(host|port|path|protocol|enforcement|allow_all_known_mcp_methods|versions): / { sub(/^ */, ""); print }
  ' "$1"
}

@test "every catalog prefix reaches the gateway profile" {
  local catalog prefix
  for catalog in "$CATALOGS"/*.yaml; do
    prefix=$(sed -n 's/^prefix: //p' "$catalog")
    [[ -n "$prefix" ]] || continue
    grep -qx "        prefix: $prefix" "$GATEWAY"
  done
}

@test "the drop-in gives the endpoint as the bundled profile does" {
  [[ -f "$BUNDLED" ]] || skip "the oshbx checkout is absent"
  run diff <(endpoint "$BUNDLED" | sort) <(endpoint "$DENY" | sort)
  assert_success
}

@test "no tool the gateway profile serves is denied, under the name it is served as" {
  run comm -12 <(profile_tools served "$GATEWAY" | sort) <(denied "$DENY" | sort)
  assert_output ""
}

@test "every tool the profile lists and keeps a server from serving is denied" {
  run comm -23 <(profile_tools unserved "$GATEWAY" | sort) <(denied "$DENY" | sort)
  assert_output ""
}

@test "the tools the gateway adds to itself are denied" {
  local tool
  for tool in mcp-find mcp-add mcp-remove code-mode mcp-exec mcp-config-set mcp-create-profile \
    mcp-activate-profile find-tools; do
    grep -qx " *tool: $tool" "$DENY"
  done
}
