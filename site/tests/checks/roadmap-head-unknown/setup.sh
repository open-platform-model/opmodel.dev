#!/bin/sh
# A misspelled headline.
r=$SITE/roadmap/roadmap.yaml
sed 's/^headline:/headlin:/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
