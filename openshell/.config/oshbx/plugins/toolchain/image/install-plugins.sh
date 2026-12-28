#!/bin/sh
set -eu

npm ci --ignore-scripts --no-audit --no-fund
mkdir -p /stage/lib
cp -R /node_modules /stage/lib/
node -p "Object.keys(require('/package.json').dependencies).join('\n')" | while IFS= read -r name; do
  entry="/cache/sandbox/.cache/opencode/npm/$name@latest/1"
  mkdir -p "$entry"
  ln -s /usr/local/lib/node_modules "$entry/node_modules"
done
