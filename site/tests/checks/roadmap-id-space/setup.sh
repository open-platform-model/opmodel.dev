#!/bin/sh
# An id with a space, which the warning would cut.
r=$SITE/roadmap/roadmap.yaml
sed 's/- id: dream$/- id: my dream/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
