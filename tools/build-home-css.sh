#!/bin/sh
# Regenerate the purged Tailwind stylesheet for the homepage.
#
# The homepage (layouts/index.html) uses only a small subset of Tailwind
# 2.2.19 utilities, so instead of loading the full ~2.9 MB CDN build we
# commit a purged build at static/css/tailwind-home.min.css and refresh
# it here when the homepage changes.
#
# Requires node/npx. Not run automatically by build.sh (the purged CSS is
# committed); run this manually after editing layouts/index.html, then
# rebuild and commit the updated static/css/tailwind-home.min.css.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

printf '@tailwind base;\n@tailwind components;\n@tailwind utilities;\n' > "$tmp/input.css"

cd "$tmp"
NODE_ENV=production npx -y tailwindcss@2.2.19 \
    -i input.css \
    -o "$root/static/css/tailwind-home.min.css" \
    --config "$root/tools/tailwind-home.config.js"

echo "Regenerated: static/css/tailwind-home.min.css"
