#!/bin/sh
set -eu

# npm 12's pacote still uses the tar 7 stream API. Keep the latest compatible
# patch until npm bundles a release that supports tar 8.
npm install --global --ignore-scripts --no-audit npm@12.2.3
patch_dir=$(mktemp -d)
trap 'rm -rf "$patch_dir"' EXIT
npm install --prefix "$patch_dir" --no-save --ignore-scripts --no-audit tar@7.5.24
npm_modules="$(npm root --global)/npm/node_modules"
test -f "$npm_modules/tar/package.json"
rm -rf "$npm_modules/tar"
cp -R "$patch_dir/node_modules/tar" "$npm_modules/"
npm --version
