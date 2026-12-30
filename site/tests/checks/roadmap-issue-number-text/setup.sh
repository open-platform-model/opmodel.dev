#!/bin/sh
# Words in place of the number.
r=$SITE/roadmap/roadmap.yaml
sed 's/issue: {number: 57, status: accepted}/issue: {number: fifty-seven, status: accepted}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
