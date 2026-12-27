#!/bin/sh
# main's doc model puts the older version of the expose trait on a page the
# bundle does not build, so neither the "Older version" badge nor the timeline
# has a target.
f=$SITE/.bundles/catalog-opm/edge/data/catalog.json
jq '(.members[] | select(.fqn == "opmodel.dev/catalogs/opm/traits/expose@v1alpha1") | .page) = "traits/expose-gone"' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
