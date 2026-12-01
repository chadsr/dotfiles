#!/bin/sh
# Installs the OpenCode plugins at the versions package-lock.json pins; the Dockerfile copies them into place.
set -eu
locked() { node -p "require('/package-lock.json').packages['node_modules/$1'].version"; }

npm install --prefix /out --omit=dev --ignore-scripts --no-audit --no-fund \
  "@tarquinen/opencode-dcp@$(locked @tarquinen/opencode-dcp)"
npm install --prefix /out-ponytail --omit=dev --ignore-scripts --no-audit --no-fund \
  "@dietrichgebert/ponytail@$(locked @dietrichgebert/ponytail)"
npm install --global --prefix /stage --ignore-scripts --no-audit --no-fund \
  "@fission-ai/openspec@$(locked @fission-ai/openspec)"
