#!/bin/sh
# A card names an enhancement that the section does not hold.
r=$SITE/roadmap/roadmap.yaml
sed '/- id: drafted$/,/enhancement:/s/enhancement: .*/enhancement: "0099"/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
