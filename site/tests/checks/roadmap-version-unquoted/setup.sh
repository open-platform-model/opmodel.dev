#!/bin/sh
# A version without quotes, which YAML reads as a number.
r=$SITE/roadmap/roadmap.yaml
sed 's/version: "1.0"/version: 1.0/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
