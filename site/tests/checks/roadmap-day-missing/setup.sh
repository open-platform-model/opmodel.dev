#!/bin/sh
# A release without its day.
r=$SITE/roadmap/roadmap.yaml
sed 's/version: "1.0", day: [^}]*}/version: "1.0"}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
