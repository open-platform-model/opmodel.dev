#!/bin/sh
# A misspelled field of a card: it would only be missing on the page.
r=$SITE/roadmap/roadmap.yaml
sed 's/enhancement: "0042"/enhancment: "0042"/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
