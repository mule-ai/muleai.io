#!/bin/sh
# Regenerate the purged Tailwind stylesheet for blog/taxonomy/terms pages.
#
# These pages previously loaded the Tailwind v3 play CDN
# (https://cdn.tailwindcss.com). The purged static build lives at
# static/css/tailwind-blog.min.css and is committed.
#
# Requires node/npm. Not run automatically by build.sh; run this manually
# after editing layouts/blog/*, layouts/_default/taxonomy.html,
# layouts/_default/terms.html, layouts/partials/head*.html or adding
# Tailwind utilities to blog posts, then rebuild and commit the updated
# static/css/tailwind-blog.min.css.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Locate the lotusdocs theme layouts dir inside the Hugo module cache so the
# purge scan can see the theme partials rendered around every blog page.
theme_dir="$(find /root/.cache/hugo_cache/modules/filecache/modules/pkg/mod/github.com/colinwilson -maxdepth 1 -type d -name 'lotusdocs@*' 2>/dev/null | sort | tail -n1 || true)"
if [ -n "$theme_dir" ] && [ -d "$theme_dir/layouts" ]; then
    export THEME_LAYOUTS_DIR="$theme_dir/layouts"
    echo "Scanning theme partials from: $THEME_LAYOUTS_DIR"
else
    echo "WARNING: lotusdocs theme cache not found; scanning local layouts only" >&2
fi

printf '@tailwind base;\n@tailwind components;\n@tailwind utilities;\n' > "$tmp/input.css"

# Install purge deps locally (tailwindcss v3 + typography plugin) so the
# config file can require('@tailwindcss/typography').
if [ ! -x "$root/tools/node_modules/.bin/tailwindcss" ]; then
    (cd "$root/tools" && npm install --no-audit --no-fund --loglevel=error)
fi

cd "$root"
NODE_ENV=production "$root/tools/node_modules/.bin/tailwindcss" \
    -i "$tmp/input.css" \
    -o "$root/static/css/tailwind-blog.min.css" \
    --config "$root/tools/tailwind-blog.config.js" \
    --minify

echo "Regenerated: static/css/tailwind-blog.min.css ($(wc -c < "$root/static/css/tailwind-blog.min.css") bytes)"
