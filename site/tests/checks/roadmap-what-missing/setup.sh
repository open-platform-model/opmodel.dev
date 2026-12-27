#!/bin/sh
# A card without its text.
r=$SITE/roadmap/roadmap.yaml
sed '/- id: dream$/,/what:/{/what:/d;}' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
