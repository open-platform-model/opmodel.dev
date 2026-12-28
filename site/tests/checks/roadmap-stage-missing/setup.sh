#!/bin/sh
# A card names no stage at all.
r=$SITE/roadmap/roadmap.yaml
sed '/- id: undesigned$/,/stage:/{/stage:/d;}' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
