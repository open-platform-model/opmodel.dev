#!/bin/sh
# A released card that still says how far its issue is.
r=$SITE/roadmap/roadmap.yaml
sed 's/- id: released-plain$/&\n    issue: {number: 57, status: accepted}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
