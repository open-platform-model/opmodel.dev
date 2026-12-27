#!/bin/sh
# A card under the done stage that says nothing of its release.
r=$SITE/roadmap/roadmap.yaml
sed '/- id: released-plain$/,/since:/{/since:/d;}' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
