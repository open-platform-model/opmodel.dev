#!/bin/sh
# A stage with a state that does not exist.
r=$SITE/roadmap/roadmap.yaml
sed 's/state: done/state: Done/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
