#!/bin/sh
# A list in place of the status.
r=$SITE/roadmap/roadmap.yaml
sed 's/issue: {number: 57, status: accepted}/issue: {number: 57, status: [accepted]}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
