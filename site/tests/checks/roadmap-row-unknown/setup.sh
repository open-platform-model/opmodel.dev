#!/bin/sh
# A card stands in a row that the file does not have, so no cell would show it.
r=$SITE/roadmap/roadmap.yaml
sed '/- id: undesigned$/,/row:/s/row: .*/row: nowhere/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
