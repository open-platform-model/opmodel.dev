#!/bin/sh
# Two cards with one id: one would open what the other says.
r=$SITE/roadmap/roadmap.yaml
sed 's/- id: agreed-again$/- id: agreed/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
