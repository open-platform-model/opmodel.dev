#!/bin/sh
# A release that lies ahead: the roadmap names no such day.
r=$SITE/roadmap/roadmap.yaml
sed 's/2026-12-21"}/2999-01-31"}/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
