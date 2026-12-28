#!/bin/sh
# A misspelled field of a row: its second line would be missing on the page.
r=$SITE/roadmap/roadmap.yaml
sed '/{id: run,/s/sub:/subb:/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
