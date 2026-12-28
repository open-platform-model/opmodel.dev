#!/bin/sh
# A misspelled field of a stage: the stage would have no name on the page.
r=$SITE/roadmap/roadmap.yaml
sed 's/{id: v2, name:/{id: v2, nam:/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
