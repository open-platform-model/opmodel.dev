#!/bin/sh
# A card stands under a stage that the file does not have, so no cell would show it.
r=$SITE/roadmap/roadmap.yaml
sed '/- id: undesigned$/,/stage:/s/stage: .*/stage: nowhere/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
