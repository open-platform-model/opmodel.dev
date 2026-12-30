#!/bin/sh
# An issue without its number: the button would lead nowhere.
r=$SITE/roadmap/roadmap.yaml
sed 's/issue: {number: 57, status: accepted}/issue: {status: accepted}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
