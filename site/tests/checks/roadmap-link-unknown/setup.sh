#!/bin/sh
# A card names a page to read more that the docs do not have.
r=$SITE/roadmap/roadmap.yaml
sed 's#path: /concepts/fixture-concept/#path: /concepts/nowhere/#' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
