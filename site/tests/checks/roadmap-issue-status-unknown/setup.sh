#!/bin/sh
# A status that an enhancement can have and an issue cannot: the label would be green.
r=$SITE/roadmap/roadmap.yaml
sed 's/issue: {number: 57, status: accepted}/issue: {number: 57, status: delivered}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
