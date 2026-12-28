#!/bin/sh
# A day that is none.
r=$SITE/roadmap/roadmap.yaml
sed 's/version: "1.0", day: [^}]*}/version: "1.0", day: "last week"}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
