# OpenCode sandbox image for OpenShell

FROM ghcr.io/anomalyco/opencode:2.4.4@sha256:6ef7f1ddb425e21d9bcae4d22dbaa32d8db588365a98e084c2f953aabfa6dabd \
  AS opencode

FROM alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS plugins

# hadolint ignore=DL3018
RUN apk add --no-cache nodejs npm
COPY install-plugins.sh package*.json /
RUN sh /install-plugins.sh

FROM alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf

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

COPY --chown=1000:1000 sandbox.jsonc /sandbox/opencode.jsonc
COPY --chown=1000:1000 sandbox.AGENTS.md /sandbox/AGENTS.md
COPY --from=opencode /usr/local/bin/ /usr/local/bin/

COPY --chown=1000:1000 --from=plugins /out /sandbox/.cache/opencode/npm/@tarquinen/opencode-dcp@latest/1
COPY --chown=1000:1000 --from=plugins /out-ponytail /sandbox/.cache/opencode/npm/@dietrichgebert/ponytail@latest/1
# retry is a symlink into opencode/.config/opencode/plugins/retry; oc dereferences it.
COPY --chown=1000:1000 retry /sandbox/.config/opencode/plugins/retry
COPY --from=plugins /stage/ /usr/local/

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
