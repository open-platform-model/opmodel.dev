#!/bin/sh
# A released card that still says how it is without it.
r=$SITE/roadmap/roadmap.yaml
sed 's/- id: released-plain$/&\n    today: Not yet./' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
