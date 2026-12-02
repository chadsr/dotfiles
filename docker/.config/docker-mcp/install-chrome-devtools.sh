#!/bin/sh
# Installs chrome-devtools-mcp into /opt/mcp from the lockfile; a no-op while the lock is unchanged.
set -eu
[ "$(cat /opt/mcp/.lock-sha256 2>/dev/null)" = "$(sha256sum /src/package-lock.json | cut -d' ' -f1)" ] && exit 0
cp /src/package.json /src/package-lock.json /opt/mcp/
npm ci --prefix /opt/mcp --ignore-scripts --no-audit --no-fund
sha256sum /src/package-lock.json | cut -d' ' -f1 >/opt/mcp/.lock-sha256
