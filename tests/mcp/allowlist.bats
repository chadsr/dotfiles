# shellcheck shell=bats
load '../test_helper'
bats_require_minimum_version 1.5.0

REPO="${TESTS_DIR%/*}"
CATALOGS="$REPO/docker/.docker/mcp/catalogs"
GATEWAY="$REPO/docker/.docker/mcp/profiles/dev-tools.yaml"
OPENSHELL="$REPO/openshell/.config/oshbx/plugins/docker-mcp/profile.yaml"

@test "no allowlist lets a browser upload files, run code, or install a browser" {
  deny_from=$(grep -n 'deny_rules:' "$OPENSHELL" | cut -d: -f1)
  for name in browser_drop browser_file_upload browser_run_code_unsafe browser_emulate_media browser_find; do
    run ! grep -qw "$name" "$GATEWAY"
    grep -nw "playwright__$name" "$OPENSHELL" | cut -d: -f1 | awk -v from="$deny_from" '$1 < from { exit 1 }'
  done
  run ! grep -qw upload_file "$GATEWAY"
  grep -nw chrome_devtools__upload_file "$OPENSHELL" | cut -d: -f1 | awk -v from="$deny_from" '$1 < from { exit 1 }'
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

# The tools the policy's allow rules name.
allowed() {
  awk '/^    rules:/ { on = 1 } /^    deny_rules:/ { on = 0 } on && /^ +tool: / { sub(/^ +tool: /, ""); print }' "$1"
}

@test "every catalog prefix reaches the gateway profile" {
  local catalog prefix
  for catalog in "$CATALOGS"/*.yaml; do
    prefix=$(sed -n 's/^prefix: //p' "$catalog")
    [[ -n "$prefix" ]] || continue
    grep -qx "        prefix: $prefix" "$GATEWAY"
  done
}

@test "every tool the gateway profile serves is allowed, under the name it is served as" {
  run comm -23 <(profile_tools served "$GATEWAY" | sort) <(allowed "$OPENSHELL" | sort)
  assert_output ""
}

@test "nothing is allowed that the profile keeps a server from serving" {
  run comm -12 <(profile_tools unserved "$GATEWAY" | sort) <(allowed "$OPENSHELL" | sort)
  assert_output ""
}

@test "no allow rule outlives the tool it names" {
  run comm -13 <(profile_tools served "$GATEWAY" | sort) <(allowed "$OPENSHELL" | sort)
  assert_output ""
}
