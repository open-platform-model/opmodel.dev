#!/bin/sh
# A misspelled field beside the two of an issue: the page would not show it.
r=$SITE/roadmap/roadmap.yaml
sed 's/issue: {number: 57, status: accepted}/issue: {number: 57, status: accepted, state: open}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
