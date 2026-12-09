# OpenCode sandbox image for OpenShell

FROM ghcr.io/anomalyco/opencode:2.4.5@sha256:43f16071bfdb76c734c30d9b93d56cbfd6702846f821ac28ada5d2dc386ba15a \
  AS opencode

FROM alpine:3.25.0@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc AS plugins

# hadolint ignore=DL3018
RUN apk add --no-cache nodejs npm
COPY install-plugins.sh package*.json /
RUN sh /install-plugins.sh

FROM alpine:3.25.0@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc

# hadolint ignore=DL3018
RUN apk add --no-cache \
  bash patch xz tzdata linux-headers \
  ca-certificates curl wget \
  git ripgrep diffutils coreutils findutils jq \
  just make pkgconf build-base libxml2-utils \
  cargo rustup go nodejs npm pnpm yarn python3 uv \
  mise

# OpenShell needs a passwd entry for USER 1000; its shell runs OpenCode's commands.
RUN addgroup -g 1000 opencode \
  && adduser -D -H -u 1000 -G opencode -h /sandbox -s /bin/bash opencode \
  && install -d -o opencode -g opencode /sandbox /sandbox/.config /sandbox/.cache \
      /sandbox/.config/opencode /sandbox/.cache/opencode \
      /sandbox/.local/share /sandbox/.local/state \
  && install -d -o opencode -g opencode -m 700 /tmp/opencode

# The agent can replace any file in its HOME, so the config is placed in /etc
COPY sandbox.AGENTS.md /etc/opencode/sandbox.AGENTS.md
COPY sandbox.jsonc /etc/opencode/opencode.jsonc
COPY opencode.jsonc package.json /tmp/
# hadolint ignore=DL4006
RUN sed -E 's#^[[:space:]]*//.*$##' /tmp/opencode.jsonc | jq -e --slurpfile pkg /tmp/package.json \
    '{plugins: ["-*", "opencode.*"] + ($pkg[0].dependencies | keys), policies} | select(.policies)' \
    > /etc/opencode/opencode.json \
  && rm /tmp/opencode.jsonc /tmp/package.json
COPY --from=opencode /usr/local/bin/ /usr/local/bin/

COPY --from=plugins /stage/ /usr/local/
# Root-owned source of each local plugin
RUN --mount=type=bind,target=/ctx \
    for dir in $(jq -r '.dependencies[] | select(startswith("file:")) | .[5:]' /ctx/package.json); do \
      cp -RL "/ctx/$dir" "/usr/local/lib/$dir"; \
    done
COPY --chown=1000:1000 --from=plugins /cache/sandbox/ /sandbox/

COPY mise.sh /etc/profile.d/mise.sh
COPY mise-config.toml /etc/mise/config.toml
COPY mise.lock /etc/mise/mise.lock

ENV HOME=/sandbox

# cargo's libcurl ignores the SSL_CERT_FILE of OpenShell's supervisor: give it the same bundle.
ENV CARGO_HTTP_CAINFO=/run/openshell-supervisor-ca/material/ca-bundle.crt

# make mise pick musl node builds
ENV MISE_NODE_FLAVOR=musl

# Opencode envs
ENV BUN_RUNTIME_TRANSPILER_CACHE_PATH=0 OPENCODE_DISABLE_AUTOUPDATE=1

USER 1000
