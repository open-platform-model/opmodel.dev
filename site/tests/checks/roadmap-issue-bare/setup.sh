#!/bin/sh
# Only the number, as the enhancement field takes it.
r=$SITE/roadmap/roadmap.yaml
sed 's/issue: {number: 57, status: accepted}/issue: 57/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
