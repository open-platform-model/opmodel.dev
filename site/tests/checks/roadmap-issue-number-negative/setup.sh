#!/bin/sh
# A number below 1: no issue has one.
r=$SITE/roadmap/roadmap.yaml
sed 's/issue: {number: 57, status: accepted}/issue: {number: -57, status: accepted}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
