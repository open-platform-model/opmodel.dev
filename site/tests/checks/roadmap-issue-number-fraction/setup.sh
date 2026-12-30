#!/bin/sh
# A number that is no whole number.
r=$SITE/roadmap/roadmap.yaml
sed 's/issue: {number: 57, status: accepted}/issue: {number: 57.5, status: accepted}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
