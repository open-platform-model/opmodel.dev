#!/bin/sh
# A card with an enhancement and an issue: two places would say its status.
r=$SITE/roadmap/roadmap.yaml
sed '/- id: drafted$/,/enhancement:/s/enhancement: .*/&\n    issue: {number: 57, status: accepted}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
