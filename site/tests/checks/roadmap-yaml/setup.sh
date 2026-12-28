#!/bin/sh
# A file that is no YAML.
r=$SITE/roadmap/roadmap.yaml
sed "s/^headline: .*/headline: 'It's broken'/" "$r" > "$r.tmp" && mv "$r.tmp" "$r"
