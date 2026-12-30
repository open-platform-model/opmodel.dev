#!/bin/sh
# The field with nothing in it: the card would say that nobody has designed it.
r=$SITE/roadmap/roadmap.yaml
sed 's/issue: {number: 57, status: accepted}/issue:/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
