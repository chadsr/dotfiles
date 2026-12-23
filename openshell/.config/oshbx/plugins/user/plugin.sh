# shellcheck shell=bash

user_TOKEN_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/docker-mcp-gateway/token"
user_STAMP="$STATE_DIR/docker-mcp.token.sha256"

user_token() {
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
  if [[ "$CMD" != setup && -f "$user_STAMP" ]] &&
    ! sha256sum --check --status "$user_STAMP" 2>/dev/null; then
    log "the gateway token differs from the one oshbx setup passed to the OpenShell provider: run oshbx setup"
  fi
}

user_pass_sync() {
  local entry=openshell/MCP_GATEWAY_AUTH_TOKEN
  [[ -s "$user_TOKEN_FILE" ]] || return 0
  [[ "$(pass show "$entry" 2>/dev/null)" == "$(cat -- "$user_TOKEN_FILE")" ]] && return 0
  # -m prints its prompt to stdout; this pass refuses -m together with -e.
  pass insert -m -f "$entry" <"$user_TOKEN_FILE" >/dev/null
}

user_session_pre() {
  if is_on docker-mcp; then user_token; fi
}

user_setup_pre() {
  if is_on docker-mcp; then
    user_token
    user_pass_sync
  fi
}

user_setup_post() {
  if is_on docker-mcp && [[ -e "$user_TOKEN_FILE" ]]; then
    mkdir -p -- "$STATE_DIR"
    sha256sum "$user_TOKEN_FILE" >"$user_STAMP"
  else
    rm -f -- "$user_STAMP"
  fi
}

# shellcheck disable=SC2034
user_diagnose() {
  is_on docker-mcp || return 0
  if [[ -s "$user_TOKEN_FILE" ]]; then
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
