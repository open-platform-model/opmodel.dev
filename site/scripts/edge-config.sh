#!/bin/sh
# Derives the edge build's pull config from site/bundles.cue (openspec
# add-edge-build, design Decision 1): every line of the input in order, the
# registry, the signer, tabs, docs, any later block (sections) and every
# comment included, except every top-level versions declaration (from its
# "versions:" line through the line that closes its braces), then one
# appended site version, named after the newest (highest) "vN.N" key those
# declarations hold, whose anchor is cli at edge and whose tags put every
# other quoted key of docs at edge, in the order docs lists them, with no
# pinned (docs-kit C16: an anchor at edge pins nothing it chooses). Beside
# <out> it writes versions.conf, the display keys of that one version, which
# the edge build reads instead of site/versions.conf (OPM_VERSIONS_CONF).
# Derived, never committed: the trust policy (signer, each project's repo)
# has one copy, site/bundles.cue.
#
#   edge-config.sh [<in> [<out>]]   default site/bundles.cue -> site/.edge/bundles.cue
#
# Paths are relative to the repository root. It refuses, naming the input and
# writing nothing: a config with no "cli" key under docs, a docs: line that
# does not open a block or a docs key it cannot read (unquoted, or an entry
# over several lines), no top-level versions declaration, a versions: line
# that opens no brace, a versions block whose braces never close, and
# versions declarations that name no "vN.N" version. POSIX
# sh and awk; runs on the host (task build:edge) and in the build image
# (task test:site).
set -eu
repo=$(cd "$(dirname "$0")/../.." && pwd -P)
cd "$repo"
in=${1:-site/bundles.cue}
out=${2:-site/.edge/bundles.cue}
die() { echo "edge-config: $*" >&2; exit 1; }
[ -f "$in" ] || die "$in does not exist"

# The quoted keys of the top-level docs block, as run-in-image.sh reads them.
# That reader sees only a multi-line "docs: {" block with quoted keys, so
# anything else is refused rather than silently left out of tags: a docs:
# line that does not open a block (exit 3), an unquoted key or a multi-line
# entry in it (exit 4).
rc=0
keys=$(awk '
  /^docs:/ { if ($0 !~ /^docs:[[:space:]]*\{[[:space:]]*(\/\/.*)?\r?$/) { print "docs: " $0; exit 3 } on = 1; next }
  on && /^\}/ { on = 0; next }
  on && /^[[:space:]]*[A-Za-z0-9_-]+[[:space:]]*:/ { print "key: " $0; exit 4 }
  on && match($0, /^[[:space:]]*"[a-z0-9]+(-[a-z0-9]+)*"[[:space:]]*:/) { k = substr($0, RSTART, RLENGTH); gsub(/[[:space:]":]/, "", k); print k }' "$in") || rc=$?
case $rc in
  0) ;;
  3) die "$in: the top-level docs: line does not open a block on its own line (${keys##*docs: }); write docs: {, one quoted key per line" ;;
  4) die "$in: docs holds an unquoted key or a multi-line entry (${keys##*key: }); write one quoted key per line, \"<project>\": {repo: ...}" ;;
  *) die "reading $in failed (awk exit $rc)" ;;
esac
case " $(printf '%s' "$keys" | tr '\n' ' ') " in
  *" cli "*) ;;
  *) die "$in names no \"cli\" under docs: the edge build's anchor is the cli's edge bundle" ;;
esac

tmp=$(mktemp)
names=$(mktemp)
trap 'rm -f "$tmp" "$names"' EXIT
# Copy every line but the top-level versions declarations (every one: a
# second site version, or v1.0's fields split over several declarations).
# Each ends on the line where the braces opened on its versions: line
# balance again, comments ("//" to the end of a line) not counted. Exit 3: no
# versions declaration; 4: one never closes; 5: a versions: line that opens
# no brace (its end could not be found).
rc=0
awk -v names="$names" '
  !skip && /^versions:/ {
    seen = 1; skip = 1; depth = 0
    line = $0; sub(/\/\/.*/, "", line)
    if (line !~ /\{/) { bad = 1; exit 5 }
  }
  skip {
    line = $0; sub(/\/\/.*/, "", line)
    o = gsub(/\{/, "{", line); c = gsub(/\}/, "}", line)
    depth += o - c
    while (match(line, /"v[0-9]+\.[0-9]+"[[:space:]]*:/)) {
      k = substr(line, RSTART, RLENGTH); line = substr(line, RSTART + RLENGTH)
      gsub(/[":[:space:]]/, "", k); print k > names
    }
    if (depth <= 0) skip = 0
    next
  }
  { print }
  END { if (bad) exit 5; if (!seen) exit 3; if (skip) exit 4 }' "$in" > "$tmp" || rc=$?
case $rc in
  0) ;;
  3) die "$in has no top-level versions: block to replace" ;;
  4) die "$in: a top-level versions: block never closes" ;;
  5) die "$in: a top-level versions: line opens no brace; write versions: \"vN.N\": { on one line" ;;
  *) die "reading $in failed (awk exit $rc)" ;;
esac

# The newest version: by MAJOR, then MINOR, as numbers.
newest=$(sed 's/^v//' "$names" | sort -t. -k1,1n -k2,2n | tail -n 1)
[ -n "$newest" ] || die "$in: its versions: declarations name no site version (\"vN.N\":)"
newest=v$newest

tags=""
for k in $keys; do
  [ "$k" = cli ] && continue
  tags="${tags:+$tags, }\"$k\": \"edge\""
done
{
  echo "// The edge build (task build:edge, CI's sources-main), written by"
  echo "// site/scripts/edge-config.sh in place of bundles.cue's versions: every"
  echo "// docs project at its edge bundle, the cli as the anchor."
  printf 'versions: "%s": {\n' "$newest"
  printf '\tanchor: {project: "cli", tag: "edge"}\n'
  [ -z "$tags" ] || printf '\ttags: {%s}\n' "$tags"
  echo '}'
} >> "$tmp"
mkdir -p "$(dirname "$out")"
mv "$tmp" "$out"
printf '; written by site/scripts/edge-config.sh: the edge build shows one version.\n[version "%s"]\n\tlabel = %s\n\tweight = 1\n\tdefault = true\n' \
  "$newest" "$newest" > "$(dirname "$out")/versions.conf"
rm -f "$names"
trap - EXIT
echo "edge-config: wrote $out and versions.conf beside it from $in ($newest: cli at edge${tags:+, tags $(printf '%s' "$keys" | grep -vx cli | tr '\n' ' ' | sed 's/ $//') at edge})"
