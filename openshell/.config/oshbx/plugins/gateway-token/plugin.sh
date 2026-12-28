# shellcheck shell=bash

gateway_token_TOKEN_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/docker-mcp-gateway/token"
gateway_token_STAMP="$STATE_DIR/docker-mcp.token.sha256"

gateway_token_ensure() {
  local out
  if ! command -v docker-mcp-token >/dev/null; then
    echo "WARNING: docker-mcp-token not found (stow the docker package); MCP servers will be refused" >&2
    return 0
  fi
  out="$(docker-mcp-token 7>&- 9>&-)" || echo "WARNING: no gateway token; MCP servers will be refused" >&2
  if [[ "$out" == changed ]]; then
    [[ "$CMD" == setup ]] || log "gateway token changed: run oshbx setup to pass it to the OpenShell provider"
    if systemctl --user is-active --quiet docker-mcp-gateway.service; then
      log "restarting docker-mcp-gateway.service"
      systemctl --user restart docker-mcp-gateway.service ||
        echo "WARNING: docker-mcp-gateway.service did not restart: MCP servers may be refused until it does" >&2
    fi
  fi
  if [[ "$CMD" != setup && -f "$gateway_token_STAMP" ]] &&
    ! sha256sum --check --status "$gateway_token_STAMP" 2>/dev/null; then
    log "the gateway token differs from the one oshbx setup passed to the OpenShell provider: run oshbx setup"
  fi
}

gateway_token_pass_sync() {
  local entry=openshell/MCP_GATEWAY_AUTH_TOKEN
  [[ -s "$gateway_token_TOKEN_FILE" ]] || return 0
  [[ "$(pass show "$entry" 2>/dev/null)" == "$(cat -- "$gateway_token_TOKEN_FILE")" ]] && return 0
  # -m prints its prompt to stdout; this pass refuses -m together with -e.
  pass insert -m -f "$entry" <"$gateway_token_TOKEN_FILE" >/dev/null
}

gateway_token_session_pre() {
  if is_on docker-mcp; then gateway_token_ensure; fi
}

gateway_token_setup_pre() {
  if is_on docker-mcp; then
    gateway_token_ensure
    gateway_token_pass_sync
  fi
}

gateway_token_setup_post() {
  if is_on docker-mcp && [[ -e "$gateway_token_TOKEN_FILE" ]]; then
    mkdir -p -- "$STATE_DIR"
    sha256sum "$gateway_token_TOKEN_FILE" >"$gateway_token_STAMP"
  else
    rm -f -- "$gateway_token_STAMP"
  fi
}

# shellcheck disable=SC2034
gateway_token_diagnose() {
  is_on docker-mcp || return 0
  if [[ -s "$gateway_token_TOKEN_FILE" ]]; then
    echo "ok    Docker MCP gateway token"
  else
    echo "FAIL  Docker MCP gateway token: stow the docker package"
    DIAG_FAILED=1
  fi
}
