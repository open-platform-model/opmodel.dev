#!/bin/sh
# A field too many in a link: the page would not show it.
r=$SITE/roadmap/roadmap.yaml
sed 's/{title: What a fixture is,/{title: What a fixture is, sub: more,/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
