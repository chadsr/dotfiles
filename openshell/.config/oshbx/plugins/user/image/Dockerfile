# syntax=docker/dockerfile:1
ARG BASE

FROM alpine:3.25.0@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc AS plugins

# hadolint ignore=DL3018
RUN apk add --no-cache nodejs npm
COPY install-plugins.sh package*.json /
RUN sh /install-plugins.sh

FROM ${BASE}
USER root

# hadolint ignore=DL3018
RUN --mount=type=cache,target=/var/cache/apk \
  echo "https://dl-cdn.alpinelinux.org/alpine/latest-stable/community" >> /etc/apk/repositories \
  && apk update \
  && apk add --no-cache \
  patch xz tzdata linux-headers gcompat zstd \
  curl wget grep sed gawk bash zsh fish perl \
  ripgrep diffutils coreutils findutils jq parallel \
  just make pkgconf build-base libxml2-utils \
  cargo rustup go nodejs npm pnpm yarn python3 python3-dev uv \
  rsvg-convert imagemagick

RUN install -d -o sandbox -g sandbox \
    /sandbox/.config/opencode /sandbox/.cache/opencode \
    /sandbox/.opencode /sandbox/.opencode/plan \
  && install -d -o sandbox -g sandbox -m 700 /tmp/opencode

# Root-owned under /etc so the agent cannot modify it.
COPY opencode.jsonc package.json providers.json /tmp/
# hadolint ignore=DL4006
RUN cur=/tmp/cur.json \
  && if [ -f /etc/opencode/opencode.json ]; then \
      cp /etc/opencode/opencode.json "$cur"; \
    else printf '{}\n' > "$cur"; fi \
  && sed -E 's#^[[:space:]]*//.*$##' /tmp/opencode.jsonc \
    | jq -e --slurpfile cur "$cur" --slurpfile pkg /tmp/package.json --slurpfile prov /tmp/providers.json ' \
      select(.policies) \
      | ($cur[0] * { \
          plugins: (["-*", "opencode.*"] + ($pkg[0].dependencies | keys)), \
          providers: $prov[0].providers \
        }) \
      + {policies: (($cur[0].policies // []) + .policies)} \
    ' > /etc/opencode/opencode.json \
  && rm /tmp/opencode.jsonc /tmp/package.json /tmp/providers.json "$cur"

COPY --from=plugins /stage/ /usr/local/
COPY --chown=1000:1000 --from=plugins /cache/sandbox/ /sandbox/

COPY mise-config.toml /etc/mise/config.toml
COPY mise.lock /etc/mise/mise.lock

ENV MISE_NODE_FLAVOR=musl \
  MISE_LOCKFILE=false \
  BUN_RUNTIME_TRANSPILER_CACHE_PATH=0 \
  OPENCODE_DISABLE_AUTOUPDATE=1 \
  CARGO_HTTP_CAINFO=/run/openshell-supervisor-ca/material/ca-bundle.crt

USER 1000
