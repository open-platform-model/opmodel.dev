#!/bin/sh
# A stage without a name.
r=$SITE/roadmap/roadmap.yaml
sed 's/{id: v2, name: [^,]*,/{id: v2,/' "$r" > "$r.tmp" && mv "$r.tmp" "$r"
