# syntax=docker/dockerfile:1
ARG BASE
FROM ${BASE}
USER root

COPY opencode.json /etc/opencode/opencode.json
# OpenCode ignores the allow anywhere but this file.
RUN awk ' \
    /"policies": \[/ { p = 1 } \
    p && !a && /^  \],?$/ { \
        print "    ,{ \"action\": \"mcp.use\", \"effect\": \"allow\", \"resource\": \"MCP_GATEWAY\" }"; \
        a = 1 \
    } \
    { print } END { exit a ? 0 : 1 }' \
    /etc/opencode/opencode.jsonc >/tmp/opencode.jsonc \
  && mv /tmp/opencode.jsonc /etc/opencode/opencode.jsonc
RUN [ ! -f /etc/opencode/sandbox.AGENTS.md ] \
  || printf "\n- When saving files with an MCP tool, give an absolute path under \`/mnt/mcp-downloads\`.\n" \
    >> /etc/opencode/sandbox.AGENTS.md

USER 1000
