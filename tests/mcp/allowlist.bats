# shellcheck shell=bats
load '../test_helper'
bats_require_minimum_version 1.5.0

REPO="${TESTS_DIR%/*}"
CATALOGS="$REPO/docker/.docker/mcp/catalogs"
GATEWAY="$REPO/docker/.docker/mcp/profiles/dev-tools.yaml"
OPENSHELL="$REPO/openshell/.config/openshell/profiles/mcp-gateway.yaml"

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

@test "each browser's tools are allowed under the name they are served as, prefix included" {
  for server in playwright chrome-devtools camoufox; do
    prefix=$(sed -n 's/^prefix: //p' "$CATALOGS/$server.yaml")
    grep -qx "        prefix: $prefix" "$GATEWAY"
    names=$(awk -v s="$server" '$0 == "    tools:" { n = 0; next }
      /^      - / { t[++n] = substr($0, 9); next }
      $0 == "        name: " s { for (i = 1; i <= n; i++) print t[i]; exit }' "$GATEWAY")
    [[ -n "$names" ]]
    mapfile -t tools <<<"$names"
    for name in "${tools[@]}"; do
      grep -qx "          tool: ${prefix}__$name" "$OPENSHELL"
    done
  done
}
