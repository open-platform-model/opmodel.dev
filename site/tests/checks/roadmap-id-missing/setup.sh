#!/bin/sh
# A card without an id, named by its title.
r=$SITE/roadmap/roadmap.yaml
sed 's/- id: dream$/- x: 1/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
