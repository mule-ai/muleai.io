// Tailwind 2.2.19 config used to produce the purged homepage stylesheet
// (static/css/tailwind-home.min.css). The homepage previously loaded the
// full Tailwind CDN build (~2.9 MB raw); this purges it to only the
// utilities actually used by the rendered homepage (~19 KB).
//
// Regenerate with: ./tools/build-home-css.sh
module.exports = {
  // Content source: the static root index.html (checked-in pre-built copy
  // of the homepage). It is kept in sync with public/index.html by build.sh.
  purge: [__dirname + '/../index.html'],
  theme: { extend: {} },
  variants: {},
  plugins: [],
}
