#!/bin/sh
# Installs the plugins at the versions package-lock.json pins; the Dockerfile copies them into place.
set -eu

npm ci --ignore-scripts --no-audit --no-fund
# One tree: both plugin caches link to it.
mkdir -p /stage/lib /stage/bin /out /out-ponytail
cp -R /node_modules /stage/lib/
ln -s /usr/local/lib/node_modules /out/node_modules
ln -s /usr/local/lib/node_modules /out-ponytail/node_modules
bin="$(node -p "require('/node_modules/@fission-ai/openspec/package.json').bin.openspec")"
ln -s "../lib/node_modules/@fission-ai/openspec/$bin" /stage/bin/openspec
