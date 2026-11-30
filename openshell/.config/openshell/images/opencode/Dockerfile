# OpenCode sandbox image for OpenShell

FROM alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS plugins

# hadolint ignore=DL3018
RUN apk add --no-cache nodejs npm
WORKDIR /
COPY package*.json .
RUN v="$(node -p "require('/package-lock.json').packages['node_modules/@tarquinen/opencode-dcp'].version")" \
  && npm install --prefix /out --omit=dev --ignore-scripts --no-audit --no-fund "@tarquinen/opencode-dcp@$v"
RUN npm install --prefix /out-ponytail --omit=dev --ignore-scripts --no-audit --no-fund \
  "@dietrichgebert/ponytail@latest"
RUN v="$(node -p "require('/package-lock.json').packages['node_modules/@fission-ai/openspec'].version")" \
  && npm install -g --prefix /stage --ignore-scripts --no-audit --no-fund "@fission-ai/openspec@$v"

FROM ghcr.io/anomalyco/opencode:2.4.1@sha256:10e340e3e86d7b23e95cd9960f5a934beae8a87593d7398b5629b6112ed1fc63

# OpenShell needs a passwd entry for USER 1000; its shell runs OpenCode's commands.
# hadolint ignore=DL3018
RUN apk add --no-cache \
  bash patch xz tzdata \
  ca-certificates curl jq wget \
  git \
  just make pkgconf \
  cargo go nodejs npm pnpm yarn python3 uv \
  mise \
  && addgroup -g 1000 opencode \
  && adduser -D -H -u 1000 -G opencode -h /sandbox -s /bin/bash opencode \
  && mkdir -p /sandbox/.config/opencode /sandbox/.cache/opencode \
  && chown -R opencode:opencode /sandbox

RUN install -d -o opencode -g opencode -m 700 /tmp/opencode

COPY --chown=1000:1000 sandbox.jsonc /sandbox/opencode.jsonc
COPY --chown=1000:1000 --from=plugins /out /sandbox/.cache/opencode/npm/@tarquinen/opencode-dcp@latest/1
COPY --chown=1000:1000 --from=plugins /out-ponytail /sandbox/.cache/opencode/npm/@dietrichgebert/ponytail@latest/1
COPY --from=plugins /stage/ /usr/local/

ENV HOME=/sandbox
# cargo's libcurl ignores the SSL_CERT_FILE of OpenShell's supervisor: give it the same bundle.
ENV CARGO_HTTP_CAINFO=/run/openshell-supervisor-ca/material/ca-bundle.crt
# The login shell of `openshell sandbox exec` resets PATH: put the mise shims back.
RUN <<'EOF' cat > /etc/profile.d/mise.sh
export PATH="/sandbox/.local/share/mise/shims:$PATH"
EOF

# mise's system config: the prebuilt musl builds that this image needs.
COPY mise-system.toml /etc/mise/config.toml

USER 1000
