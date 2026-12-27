#!/bin/sh
# A card without a title.
r=$SITE/roadmap/roadmap.yaml
sed '/- id: dream$/,/title:/{/title:/d;}' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
