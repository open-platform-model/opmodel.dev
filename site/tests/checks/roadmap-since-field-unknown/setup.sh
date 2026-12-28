#!/bin/sh
# A field too many in since: the page would not show it.
r=$SITE/roadmap/roadmap.yaml
sed 's/version: "1.0", day:/version: "1.0", note: first, day:/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
