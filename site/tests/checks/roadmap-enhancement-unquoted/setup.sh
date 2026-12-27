#!/bin/sh
# The number of an enhancement without its quotes: YAML reads 0042 as another number.
r=$SITE/roadmap/roadmap.yaml
sed '/- id: drafted$/,/enhancement:/s/enhancement: .*/enhancement: 0042/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
