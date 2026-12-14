# shellcheck shell=bash

oshbx_mount docker-mcp-downloads /mnt/mcp-downloads ro

docker_mcp_TOKEN_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/docker-mcp-gateway/token"
docker_mcp_STAMP="$STATE_DIR/docker-mcp.token.sha256"

docker_mcp_token() {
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
  if [[ "$CMD" != setup && -f "$docker_mcp_STAMP" ]] &&
    ! sha256sum --check --status "$docker_mcp_STAMP" 2>/dev/null; then
    log "the gateway token differs from the one oshbx setup passed to the OpenShell provider: run oshbx setup"
  fi
}
docker_mcp_session_pre() { docker_mcp_token; }
docker_mcp_setup_pre() { docker_mcp_token; }

# shellcheck disable=SC2034
docker_mcp_diagnose() {
  if [[ -s "$docker_mcp_TOKEN_FILE" ]]; then
    echo "ok    Docker MCP gateway token"
  else
    echo "FAIL  Docker MCP gateway token: stow the docker package"
    DIAG_FAILED=1
  fi
  if systemctl --user is-active --quiet docker-mcp-gateway.socket; then
    echo "ok    Docker MCP gateway socket"
  else
    echo "FAIL  Docker MCP gateway socket: systemctl --user enable --now docker-mcp-gateway.socket"
    DIAG_FAILED=1
  fi
}

docker_mcp_secret() {
  [[ "$1" == MCP_GATEWAY_AUTH_TOKEN ]] || return 1
  [[ -s "$docker_mcp_TOKEN_FILE" ]] || {
    echo "ERROR: no gateway token file $docker_mcp_TOKEN_FILE: stow the docker package" >&2
    return 2
  }
  cat -- "$docker_mcp_TOKEN_FILE"
}

docker_mcp_setup_post() {
  if [[ -e "$docker_mcp_TOKEN_FILE" ]]; then
    mkdir -p -- "$STATE_DIR"
    sha256sum "$docker_mcp_TOKEN_FILE" >"$docker_mcp_STAMP"
  else
    rm -f -- "$docker_mcp_STAMP"
  fi
}
