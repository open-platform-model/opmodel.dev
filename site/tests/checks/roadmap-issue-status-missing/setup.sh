#!/bin/sh
# An issue without its status: the card would have no label.
r=$SITE/roadmap/roadmap.yaml
sed 's/issue: {number: 57, status: accepted}/issue: {number: 57}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
