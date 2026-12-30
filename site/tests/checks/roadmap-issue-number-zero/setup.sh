#!/bin/sh
# A number with zeros in front, as an enhancement has them: YAML reads 0060 as 48.
r=$SITE/roadmap/roadmap.yaml
sed 's/issue: {number: 57, status: accepted}/issue: {number: 0060, status: accepted}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
