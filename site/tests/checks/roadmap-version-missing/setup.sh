#!/bin/sh
# A card under the done stage with the day of its release and no version.
r=$SITE/roadmap/roadmap.yaml
sed '/- id: released-plain$/,/since:/s/since: .*/since: {day: "2026-12-21"}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
