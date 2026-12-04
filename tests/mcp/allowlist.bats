# shellcheck shell=bats
load '../test_helper'

REPO="${TESTS_DIR%/*}"
CATALOGS="$REPO/docker/.docker/mcp/catalogs"
GATEWAY="$REPO/docker/.docker/mcp/profiles/dev-tools.yaml"
OPENSHELL="$REPO/openshell/.config/openshell/profiles/mcp-gateway.yaml"

@test "no allowlist lets a browser upload files, run code, or install a browser" {
  deny_from=$(grep -n 'deny_rules:' "$OPENSHELL" | cut -d: -f1)
  for name in browser_drop browser_file_upload browser_run_code_unsafe browser_emulate_media browser_find \
    upload_file; do
    ! grep -qw "$name" "$GATEWAY"
    grep -nw "$name" "$OPENSHELL" | cut -d: -f1 | awk -v from="$deny_from" '$1 < from { exit 1 }'
  done
}

@test "both browsers block the host's addresses, in the catalogs and in the gateway profile" {
  for host in 172.17.0.1 host.docker.internal host.openshell.internal localhost 127.0.0.1; do
    grep -qF -- "--blockedUrlPattern='*://$host:*/*'" "$CATALOGS/chrome-devtools.yaml"
    grep -qF -- "--blockedUrlPattern='*://$host:*/*'" "$GATEWAY"
    grep -qF "http://$host:*" "$CATALOGS/playwright.yaml"
    grep -qF "http://$host:*" "$GATEWAY"
  done
  grep -qF -- '--fileNavigations=false' "$CATALOGS/chrome-devtools.yaml" "$GATEWAY"
  grep -qF PLAYWRIGHT_MCP_BLOCKED_ORIGINS "$CATALOGS/playwright.yaml" "$GATEWAY"
}

@test "endpoints the Brave plan or the GitHub token cannot use are not served, and not allowed" {
  deny_from=$(grep -n 'deny_rules:' "$OPENSHELL" | cut -d: -f1)
  # no list serves everything, and the snapshot names every tool: check the servers' own lists, both ways
  for name in brave_image_search brave_news_search brave_video_search brave_web_search; do
    grep -qx "      - $name" "$GATEWAY"
  done
  # brave_summarizer never returns data (cause unproven): disabled at the owner's request, with the plan gaps
  for name in brave_llm_context brave_local_search brave_place_search \
    brave_summarizer list_repository_collaborators; do
    ! grep -qx "      - $name" "$GATEWAY"
    grep -nw "$name" "$OPENSHELL" | cut -d: -f1 | awk -v from="$deny_from" '$1 < from { exit 1 }'
  done
}
