#!/bin/sh
# A release on a card that still stands under a later stage.
r=$SITE/roadmap/roadmap.yaml
sed 's/- id: dream$/&\n    since: {version: "1.2", day: "2026-12-24"}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
