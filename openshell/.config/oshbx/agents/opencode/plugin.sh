# shellcheck shell=bash

oshbx_agent opencode
oshbx_persist /sandbox/.local/share/opencode data
oshbx_persist /sandbox/.local/state/opencode state

opencode_push_clean() {
  sx -- rm -rf -- /sandbox/.config/opencode /sandbox/.opencode /sandbox/opencode.json /sandbox/opencode.jsonc \
    /sandbox/AGENTS.md /sandbox/CLAUDE.md /sandbox/.claude
}

opencode_push_post() {
  oshbx_copy_in "${XDG_CONFIG_HOME:-$HOME/.config}/opencode" opencode /sandbox/.config \
    AGENTS.md agents cli.json commands dcp.jsonc opencode.jsonc
}

opencode_image_built() { oshbx_runs; }
