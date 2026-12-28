#!/bin/sh
# A day that the calendar does not have.
r=$SITE/roadmap/roadmap.yaml
sed 's/2026-12-21"}/2026-02-31"}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
