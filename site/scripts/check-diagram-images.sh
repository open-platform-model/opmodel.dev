#!/bin/sh
# Says when the image files of the diagrams (site/diagram-images/, made by
# task diagrams:images) are older than the diagrams. No build and no page uses
# them, so this is no step of build-all.sh: task check runs it.
#
#   check-diagram-images.sh            check; exit 1 when a picture is old,
#                                      missing, edited or left over
#   check-diagram-images.sh --record   write made-from.sha256 for the pictures
#                                      as they are; only the task runs this,
#                                      right after it made them
#
# made-from.sha256 holds the SHA-256 of every file a diagram is made of and of
# every picture. Every stylesheet of the site counts, not only diagrams.css
# and figures.css, because a rule in any of them can reach a diagram: a false
# alarm costs one run of the task, a missed change an old picture that nobody
# notices. So do the frame of a docs page, its sidebar, the head, the site's
# settings and the browser's image, which set the room, the fonts and the drawing itself. The
# theme's own templates are not watched. The three older SVG figures have no pictures and do not count.
set -eu
SITE_DIR=${SITE_DIR:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$SITE_DIR"
LC_ALL=C; export LC_ALL
DIR=diagram-images
RECORD=$DIR/made-from.sha256
BODIES=layouts/_partials/opm/diagrams

names() { for f in "$BODIES"/*.html; do n=${f##*/}; [ "$n" = arrow.html ] || echo "${n%.html}"; done; }
wanted() { for n in $(names); do printf '%s\n' "$DIR/$n-dark.png" "$DIR/$n-light.png"; done; }
sources() {
  find "$BODIES" assets/css themes/hextra/assets/css static/fonts -type f \( -name '*.html' -o -name '*.css' -o -name '*.woff2' \)
  grep -lF 'partial "opm/diagram.html"' layouts/_shortcodes/opm/*.html
  echo layouts/_partials/opm/diagram.html
  echo layouts/_partials/opm/docs-main.html
  echo layouts/_partials/sidebar.html
  echo layouts/_partials/custom/head-end.html
  echo config/_default/hugo.toml
  echo tests/browser/Dockerfile
  echo tools/diagram-images.py
}
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
wanted | sort > "$tmp/wanted"
find "$DIR" -name '*.png' 2>/dev/null | sort > "$tmp/have"
comm -23 "$tmp/wanted" "$tmp/have" | sed 's/^/  no picture: /' > "$tmp/faults"
comm -13 "$tmp/wanted" "$tmp/have" | sed 's/^/  belongs to no diagram: /' >> "$tmp/faults"
sources | sort | xargs sha256sum > "$tmp/sources"

if [ "${1:-}" = --record ]; then
  if [ -s "$tmp/faults" ]; then cat "$tmp/faults"; echo "check-diagram-images: FAILED, nothing recorded"; exit 1; fi
  { echo "# What the pictures beside this file were made from, and the pictures. Written by"
    echo "# task diagrams:images, never by hand; site/scripts/check-diagram-images.sh reads it."
    cat "$tmp/sources"; xargs sha256sum < "$tmp/have"; } > "$RECORD"
  echo "check-diagram-images: recorded $(wc -l < "$tmp/have" | tr -d ' ') pictures"
  exit 0
fi

if [ -f "$RECORD" ]; then
  xargs sha256sum < "$tmp/have" > "$tmp/pictures"
  # A line of sha256sum is the sum, two characters, then the path.
  awk -v d="$DIR/" '
    /^#/ { next }
    { sum = $1; path = substr($0, 67); pic = index(path, d) == 1 }
    NR == FNR { was[path] = sum; next }
    !(path in was) { print (pic ? "  not in the record: " : "  added since the pictures were made: ") path; next }
    was[path] != sum { print (pic ? "  not as the command made it: " : "  changed since the pictures were made: ") path }
    { delete was[path] }
    END { for (p in was) if (index(p, d) != 1) print "  gone since the pictures were made: " p }
  ' "$RECORD" "$tmp/sources" "$tmp/pictures" >> "$tmp/faults"
else
  echo "  no record of what the pictures were made from: site/$RECORD" >> "$tmp/faults"
fi
if [ -s "$tmp/faults" ]; then
  sort -u "$tmp/faults"
  echo "check-diagram-images: FAILED, the pictures in site/$DIR/ may be older than the diagrams. Run task diagrams:images, look at the pictures that changed, and commit them with $RECORD"
  exit 1
fi
echo "check-diagram-images: $(wc -l < "$tmp/have" | tr -d ' ') pictures, as new as the diagrams"
