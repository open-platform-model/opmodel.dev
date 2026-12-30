#!/bin/sh
# Regression tests for the site build: the fixture docs bundles build green
# and render the page dialect, and every build check fails when it should.
# Runs in the build image with no network (site/scripts/run-in-image.sh
# test). It reads only fixtures under site/tests/, and writes only under
# site/.check/tests/: each case runs on its own copy of the site (the
# directories a build reads, and the top-level files) with the fixture
# bundles as its .bundles/, with SITE_DIR pointing at the copy, so a test run
# never touches site/public/ or a real build's generated config. Scratch
# files go to the container's own /tmp (mktemp), never to a host path. The
# page dialect is not tested here: opm-docs lint enforces it at pull (docs-kit
# C11), and docs-kit holds its conformance set.
#
#   site/tests/fixtures/bundles/               docs bundles: the Catalogs tab (catalog-opm 4.4,
#                                              4.5, edge) with its version history
#                                              (catalog-opm/history.json), the docs bundles of
#                                              site version v1.0 (_versions/v1.0/{cli,core,
#                                              library,opm-controller,opm,catalog-opm-docs},
#                                              docs-kit C15, C16: cli the anchor with pins, opm
#                                              and catalog-opm-docs by their own tags), the
#                                              Enhancements section bundle (enhancements/edge,
#                                              docs-kit C21) and the lock an all-local opm-docs
#                                              pull writes over them; the tests first re-pull
#                                              them offline with the pinned opm-docs and fail
#                                              unless the result is byte-identical, then every
#                                              site copy holds that pulled tree as .bundles/,
#                                              with tests/fixtures/bundles.cue as bundles.cue
#   site/tests/fixtures/roadmap.yaml           the roadmap of every site copy, whose cards name
#                                              the enhancements of the section bundle fixture
#   site/tests/fixtures/ws/enhancements/       a small enhancements repository in the
#                                              OpenSpec layout (changes, archived changes,
#                                              main specs) plus archived legacy entries
#                                              (0001, 0002, 0003, 0025), the source of the
#                                              section bundle fixture; no build reads it
#   site/tests/fixtures/edge/<project>/        edge docs bundles of cli, core, library,
#                                              opm-controller, opm and catalog-opm-docs (manifest
#                                              version edge), pulled offline under the derived
#                                              config and built through OPM_BUNDLES
#   site/tests/bundle-page.sh                  helpers that edit a copy of the fixture bundles
#                                              (add or drop a page, drop the tabs, add a version)
#   site/tests/subpath/env                     the base URL the fixture bundles also build
#                                              under (a two-segment path)
#   site/tests/checks/<case>/                  build-check cases; edge-*/ hold the edge build's
#                                              cases (openspec add-edge-build), run in their own
#                                              section: edge-config.sh's input and expected output,
#                                              and run-in-image.sh pull's under a stub docker
#   site/tests/dialect/                        pages whose build must render the dialect
#
# A case directory holds any of:
#   bundles/<project>/<path>  a page laid into the copy's v1.0 docs bundle of <project>, at
#                         content/<path>, and listed in its manifest (bundle-page.sh add_page)
#   site/...              files laid over the copy of the site (site-owned pages, config)
#   setup.sh              run after the copies, with SITE set to the site copy and BP to
#                         bundle-page.sh
#   env                   KEY=VALUE lines exported for the build (checks only)
#   expect                "+ text" lines the failed build must print and "- text" lines
#                         it must not
#
# Prints "ok" or "FAIL" per case; exits 1 on any unexpected result.
set -u
SCRIPTS=$(cd "$(dirname "$0")" && pwd)
SITE=$(cd "$SCRIPTS/.." && pwd)
TESTS=$SITE/tests
OUT=$SITE/.check/tests
BP=$TESTS/bundle-page.sh
# shellcheck source=../tests/bundle-page.sh
. "$BP"
# Only the site-dates-missing case turns this on; CI may export it for real builds.
export OPM_REQUIRE_DATES=0
# A case sets a base URL only through its own env file; CI's Pages build
# exports one for real builds.
unset OPM_BASE_URL
pass=0; fail=0

ok() { echo "ok   $1: $2"; pass=$((pass + 1)); }
bad() { echo "FAIL $1: $2"; fail=$((fail + 1)); [ -z "${3:-}" ] || tail -n 15 "$3" | sed 's/^/     | /'; }

# copy_site CASE: the site at OUT/CASE/site: the directories a build reads and
# the top-level files, never generated output (public/, .check/, ...), tests/
# or anything an old checkout left behind (site/dist/, site/.astro/, site/src/).
copy_site() {
  d=$OUT/$1/site
  mkdir -p "$d"
  for e in config content enhancements catalogs roadmap layouts assets static data i18n archetypes themes scripts; do
    [ -d "$SITE/$e" ] && cp -R "$SITE/$e" "$d/"
  done
  for e in "$SITE"/* "$SITE"/.[!.]*; do
    [ -f "$e" ] && cp "$e" "$d/"
  done
  rm -rf "$d/config/production" "$d/config/development" "$d/data/opm" "$d/.hugo_build.lock" "$d/.bundles" "$d/.gen"
  # The fixture docs bundles as opm-docs pulled them (BUNDLES, the
  # all-local pull below), with the bundles.cue they were pulled for: every
  # build reads its pages from them.
  cp -R "$BUNDLES" "$d/.bundles"
  cp "$TESTS/fixtures/bundles.cue" "$d/bundles.cue"
  # The roadmap that names the enhancements of those bundles.
  mkdir -p "$d/roadmap"
  cp "$TESTS/fixtures/roadmap.yaml" "$d/roadmap/roadmap.yaml"
  # And the display keys of the one version those bundles make.
  cp "$TESTS/fixtures/versions.conf" "$d/versions.conf"
  return 0
}

# overlay CASE DIR: lay DIR's bundles/<project>/ pages into the copy's v1.0
# docs bundles and its site/ tree over the site copy, then run its setup.sh.
overlay() {
  if [ -d "$2/bundles" ]; then
    for pd in "$2"/bundles/*/; do
      pr=${pd%/}; pr=${pr##*/}
      (cd "$pd" && find . -type f | sed 's#^\./##') | while IFS= read -r f; do
        add_page "$OUT/$1/site/.bundles" "$pr" "$f" "$pd$f" || echo "overlay: $1: could not add $pr/$f" >&2
      done
    done
  fi
  if [ -d "$2/site" ]; then cp -R "$2/site/." "$OUT/$1/site/"; fi
  if [ -f "$2/setup.sh" ]; then SITE=$OUT/$1/site BP=$BP sh "$2/setup.sh"; fi
  return 0
}

# build CASE [ENVFILE]: build-all.sh on the case's site copy, into its log.
build() {
  (
    # shellcheck disable=SC1090 # the case's own env file
    if [ -n "${2:-}" ] && [ -f "$2" ]; then set -a; . "$2"; set +a; fi
    SITE_DIR=$OUT/$1/site sh "$SCRIPTS/build-all.sh"
  ) > "$OUT/$1/log" 2>&1
}

# count PATTERN FILE: the number of grep -oE matches.
count() { grep -oE "$1" "$2" 2>/dev/null | wc -l | tr -d ' '; }

# line_of URL FILE: the line number of URL in a nav-order file, or 0.
line_of() { awk -v u="$1" '$0 == u { print NR; f = 1; exit } END { if (!f) print 0 }' "$2"; }

# dq FILE: the file without double quotes, so an assertion reads the same
# whether the minifier kept an attribute's quotes or not.
dq() { tr -d '"' < "$1"; }

# refresh_of FILE: the URL a meta-refresh page sends to.
refresh_of() { grep -oE 'url=[^"> ]+' "$1" | head -n 1 | cut -c5-; }

# figures_of FILE: every figure of a built page on a line of its own, in page
# order, from its <figure to its </figure>.
figures_of() {
  tr '\n' ' ' < "$1" | sed 's#</figure>#</figure>\n#g' |
    awk 'match($0, /<figure class="?opm-fig/) { print substr($0, RSTART) }'
}

# caption_of, label_of, drawing_of: the caption, the accessible label and the
# drawing (all between its role=img tag and the caption) of the figure on
# stdin. The label goes first: it may hold a ">". A name set as code in a
# caption counts as its words.
caption_of() { sed -n 's#.*<figcaption>\(.*\)</figcaption>.*#\1#p' | sed 's#</\{0,1\}code>##g'; }
label_of() { sed -n 's#.*aria-label="\([^"]*\)".*#\1#p'; }
drawing_of() { sed 's#aria-label="[^"]*"##; s#^.*role="\{0,1\}img"\{0,1\}[^>]*>##; s#<figcaption.*##; s#</figure>.*##'; }

# words_of: the words of the drawing on stdin, as a reader reads them (a place
# where a long word may break is not a space).
SHY=$(printf '\302\255')
words_of() { sed "s/<wbr>//g; s/&shy;//g; s/$SHY//g; s/<[^>]*>/ /g; s/&nbsp;/ /g; s/&lt;/</g; s/&gt;/>/g; s/&amp;/\&/g" | tr -s ' \t'; }

# diagram_faults FIGURE CAPTION WORDS NAMES [ORDER]: what is wrong with a figure (one
# line of figures_of) that _partials/opm/diagram.html should have drawn.
# CAPTION is the sentence under it, "" for the landing, which shows none.
# WORDS, one per line, must stand in the drawing; NAMES, separated by spaces,
# in the description too, in either case. ORDER is a pattern of words that
# follow each other.
diagram_faults() {
  [ -n "$1" ] || { echo "it is not drawn by opm/diagram.html"; return 0; }
  d=$(printf '%s\n' "$1" | drawing_of); w=$(printf '%s\n' "$d" | words_of)
  l=$(printf '%s\n' "$1" | label_of); c=$(printf '%s\n' "$1" | caption_of)
  if [ -n "$2" ]; then [ "$c" = "$2" ] || echo "its caption is \"$c\""
  else case "$1" in *'<figcaption'*) echo "it shows a caption" ;; esac; fi
  n=$(printf '%s\n' "$1" | sed 's#aria-label="[^"]*"##' | grep -oE 'role="?img' | wc -l | tr -d ' ')
  [ "$n" = 1 ] || echo "it is $n pictures for a screen reader, not one"
  [ -n "$l" ] && [ "$l" != "$c" ] && [ ${#l} -gt ${#2} ] || echo "it has no full description of its own"
  for t in $4; do
    printf '%s\n' "$l" | grep -qiF -- "$t" || echo "its description does not name $t"
  done
  printf '%s\n' "$3" | while IFS= read -r t; do
    [ -z "$t" ] || printf '%s\n' "$w" | grep -qiF -- "$t" || echo "it does not say \"$t\""
  done
  [ -z "${5:-}" ] || printf '%s\n' "$w" | grep -qi -- "$5" || echo "its steps are missing or in another order"
  # A diagram can stand twice on a page, so nothing in it has an id. The words
  # are "fits", "does not fit" and "refused", never a sign for them; Helm and
  # the old names of the people are not part of the story.
  printf '%s\n' "$d" | grep -qE '<[^>]* id=' && echo "something in it has an id"
  printf '%s\n%s\n' "$w" "$l" | grep -qiE '✓|✔|✗|✘|helm|deployer|module author' && echo "it shows a check or a cross, or names Helm, a deployer or a module author"
  return 0
}

# role_faults: the boxes of the drawings on stdin that do not have the colour
# of the one they name: the author, you, the platform, or nobody (neutral).
# In "One need, any provider" the app that asks is an author's only in the row
# of OPM, so those boxes are not held here.
role_faults() {
  grep -oE '<div class="?dia-card [^>]*>(<span class="?dia-who"?>[^<]*|<b>[^<]*)' |
    sed -E 's/<div class="?dia-card ([^">]*)"?[^>]*><[^>]*>/\1|/' | while IFS='|' read -r class who; do
    case "$who" in
      "The app asks") continue ;;
      *author*|"The app"|Component|Module|"Module "*) want=author ;;
      *platform*|Platform) want=team ;;
      "You get") want=neutral ;;
      You|"You "*|*". You "*|"Instance shop") want=deployer ;;
      *) want=neutral ;;
    esac
    has=$(printf '%s\n' $class | grep -xE 'author|deployer|team|neutral' | tr '\n' ' ')
    case "$has" in "$want ") ;; *) echo "the box \"$who\" has the colour of $class, not of $want" ;; esac
  done
}

# raw_colours: the colours in the stylesheet on stdin that are no token of the
# diagrams (--opm-fig-*, --role-*), so that they could not follow the theme
# switch: every word of a colour, border or background that is not a token, a
# mix of tokens, a line style or a length.
raw_colours() {
  tr '\n' ' ' | sed 's#/\*[^*]*\*\([^/*][^*]*\*\)*/##g' | tr '{};' '\n\n\n' |
    grep -E '^[[:space:]]*[a-z-]*(color|background|border|outline|fill|stroke|shadow|decoration|column-rule|filter)[a-z-]*:' | while IFS= read -r line; do
    printf '%s\n' "${line#*:}" | sed -E 's/var\(--(opm-fig|role)-[a-z0-9-]+//g' | tr ' ,()' '\n\n\n\n' |
      grep -vE '^(|solid|dashed|none|inherit|transparent|currentColor|color-mix|in|oklab|-?[0-9.]+(px|rem|em|%)?)$' | sed "s/^/$(printf '%s' "${line%%:*}" | tr -d '[:space:]'): /"
  done
}

# fixture_pull SRC DST [CONFIG]: the all-local opm-docs pull (docs-kit C7 and
# C16 --local, no network) of every bundle tree SRC/lock.json names into DST
# (a tab segment as <project>@<segment>, a docs bundle as
# <project>@<site version>), with CONFIG (default tests/fixtures/bundles.cue);
# then DST must be byte-identical to SRC, lock.json included. Output in
# DST.log.
fixture_pull() {
  (
    set -e
    cfg=${3:-$TESTS/fixtures/bundles.cue}
    set -- "$1" "$2" $(jq -r '(.bundles[] | "--local \(.project)@\(.segment)='"$1"'/\(.dir)"),
      (.docs // [] | .[] | "--local \(.project)@\(.site)='"$1"'/\(.dir)")' "$1/lock.json")
    src=$1; dst=$2; shift 2
    cache=$(mktemp -d)
    rc=0; XDG_CACHE_HOME=$cache opm-docs pull --config "$cfg" --out "$dst" --lock "$dst/lock.json" "$@" || rc=$?
    rm -rf "$cache"
    echo "fixture_pull: exit $rc"
    # Callers test this function in an if, where set -e does not apply.
    [ $rc -eq 0 ] || exit 1
    diff -r "$src" "$dst"
  ) > "$2.log" 2>&1
}

rm -rf "$OUT"
mkdir -p "$OUT"

# ---------------------------------------------------------------------------
# The fixture bundles through the real tool: the pinned opm-docs re-pulls them
# offline, validating every manifest, applying the unpack guards and linting
# each tree in bundle mode, and must write exactly the fixture tree and lock.
# Every later fixture build reads the pulled copy. A fixture edit regenerates
# lock.json with the same pull.
BUNDLES=$OUT/bundles
if fixture_pull "$TESTS/fixtures/bundles" "$BUNDLES"; then
  ok "catalogs/fixture-pull" "opm-docs $(opm-docs version | cut -d' ' -f2) pulls the fixture bundles offline, byte-identical to tests/fixtures/bundles/ (lock included)"
else
  bad "catalogs/fixture-pull" "the all-local pull failed or differs from tests/fixtures/bundles/; regenerate lock.json with it" "$BUNDLES.log"
  BUNDLES=$TESTS/fixtures/bundles
fi
# enh-fixture-regen: the Enhancements section fixture is exactly what the
# pinned opm-docs builds from ws/enhancements, plus the progress step of
# tests/fixtures/regen-enhancements.sh (offline), so no hand edit can drift it
# from docs-kit C21.
if sh "$TESTS/fixtures/regen-enhancements.sh" "$OUT/enh-regen" > "$OUT/enh-regen.log" 2>&1 &&
   diff -r "$TESTS/fixtures/bundles/enhancements/edge" "$OUT/enh-regen" >> "$OUT/enh-regen.log" 2>&1; then
  ok "enhancements/fixture-regen" "opm-docs $(opm-docs version | cut -d' ' -f2) rebuilds bundles/enhancements/edge/ from ws/enhancements byte-identical"
else
  bad "enhancements/fixture-regen" "regen-enhancements.sh failed or wrote another tree; run it and re-pull the fixture lock" "$OUT/enh-regen.log"
fi
# cat-fixture-drift: one edited byte (a commit in the lock) must fail it.
mkdir -p "$OUT/cat-fixture-drift"
cp -R "$TESTS/fixtures/bundles" "$OUT/cat-fixture-drift/src"
awk '!done && /"commit": "/ { c = substr($0, index($0, "\"commit\": \"") + 11, 1); sub(/"commit": "./, "\"commit\": \"" (c == "0" ? "1" : "0")); done = 1 } { print }' \
  "$TESTS/fixtures/bundles/lock.json" > "$OUT/cat-fixture-drift/src/lock.json"
if cmp -s "$TESTS/fixtures/bundles/lock.json" "$OUT/cat-fixture-drift/src/lock.json"; then
  bad "checks/cat-fixture-drift" "the case did not edit the fixture lock"
elif fixture_pull "$OUT/cat-fixture-drift/src" "$OUT/cat-fixture-drift/pulled"; then
  bad "checks/cat-fixture-drift" "a fixture lock edited by one byte still matched the pull" "$OUT/cat-fixture-drift/pulled.log"
elif grep -qF 'lock.json' "$OUT/cat-fixture-drift/pulled.log"; then
  ok "checks/cat-fixture-drift" "a fixture that is not what opm-docs pull writes fails, naming the file"
else
  bad "checks/cat-fixture-drift" "the pull failed, but not on the edited lock.json" "$OUT/cat-fixture-drift/pulled.log"
fi

# ---------------------------------------------------------------------------
# The site-owned pages' dates (gen-site-dates.sh, a host step; git is in the
# image, so it runs here on a throwaway repository): a full clone dates each
# page by its own last commit; a shallow clone dates none, so that
# OPM_REQUIRE_DATES=1 fails instead of publishing the one commit's date.
sd=$OUT/site-dates
mkdir -p "$sd/repo/site/scripts" "$sd/repo/site/content/docs"
cp "$SCRIPTS/gen-site-dates.sh" "$sd/repo/site/scripts/"
(
  set -e
  cd "$sd/repo"
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.org GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.org
  git init -q -b main .
  printf -- '---\ntitle: A\n---\n' > site/content/_index.md
  git add -A; GIT_AUTHOR_DATE=2026-01-01T00:00:00Z GIT_COMMITTER_DATE=2026-01-01T00:00:00Z git -c commit.gpgsign=false commit -q -m one
  printf -- '---\ntitle: B\n---\n' > site/content/docs/_index.md
  git add -A; GIT_AUTHOR_DATE=2026-02-01T00:00:00Z GIT_COMMITTER_DATE=2026-02-01T00:00:00Z git -c commit.gpgsign=false commit -q -m two
  sh site/scripts/gen-site-dates.sh
  git clone -q --depth 1 "file://$sd/repo" "$sd/shallow"
  sh "$sd/shallow/site/scripts/gen-site-dates.sh"
) > "$sd/log" 2>&1
if [ "$(jq -r '."opmodel.dev/site/content/_index.md"' "$sd/repo/site/data/opm/lastmod.json" 2>/dev/null | cut -c1-19)" = 2026-01-01T00:00:00 ] &&
   [ "$(jq -r '."opmodel.dev/site/content/docs/_index.md"' "$sd/repo/site/data/opm/lastmod.json" 2>/dev/null | cut -c1-19)" = 2026-02-01T00:00:00 ]; then
  ok "site-dates/full" "a full clone dates each site-owned page by its own last commit"
else bad "site-dates/full" "the pages' dates are not their own commits'" "$sd/log"; fi
if [ "$(jq -c . "$sd/shallow/site/data/opm/lastmod.json" 2>/dev/null)" = '{}' ] && grep -qF 'this is a shallow clone' "$sd/log"; then
  ok "site-dates/shallow" "a shallow clone dates no page and says why, so OPM_REQUIRE_DATES=1 fails (checks/site-dates-missing)"
else bad "site-dates/shallow" "a shallow clone wrote dates" "$sd/log"; fi

# ---------------------------------------------------------------------------
# Docs bundles at pull time, through the real tool (docs-kit C16): each case
# edits a copy of the fixture trees and the all-local pull must refuse it
# with the exit code and the message C16 gives. The registry case, a pin
# whose release has no bundle (exit 2), cannot run offline; the G2-pins
# check (an anonymous pull of the real config) is its test.
# docs_pull_case NAME RC TEXT EDIT: EDIT runs in the copy (sh -c, cwd the copy).
docs_pull_case() {
  d=$OUT/$1
  mkdir -p "$d"
  cp -R "$TESTS/fixtures/bundles" "$d/src"
  (cd "$d/src" && sh -c "$4") > "$d/edit.log" 2>&1 || { bad "$1" "the case's edit failed" "$d/edit.log"; return 0; }
  if fixture_pull "$d/src" "$d/pulled"; then bad "$1" "the pull accepted the edited trees" "$d/pulled.log"
  elif ! grep -qx "fixture_pull: exit $2" "$d/pulled.log"; then bad "$1" "the pull did not exit $2" "$d/pulled.log"
  elif ! grep -qF -- "$3" "$d/pulled.log"; then bad "$1" "the pull's message lacks: $3" "$d/pulled.log"
  else ok "$1" "the pull refuses it (exit $2): $3"; fi
}
docs_pull_case docs-pull-collision 2 "v1.0: operating/deploy-a-fixture.md is in both cli 1.0.0-beta.9 and core 2.0.0-beta.3" '
  mkdir -p _versions/v1.0/core/content/operating
  cp _versions/v1.0/cli/content/operating/deploy-a-fixture.md _versions/v1.0/core/content/operating/
  jq ".pages += [{path: \"operating/deploy-a-fixture.md\", source: \"docs/site/operating/deploy-a-fixture.md\", generated: false}] | .pages |= sort_by(.path)" _versions/v1.0/core/manifest.json > m && mv m _versions/v1.0/core/manifest.json'
docs_pull_case docs-pull-pin-version-mismatch 1 "the tree is core 2.0.0-beta.4, and cli 1.0.0-beta.9 pins core 2.0.0-beta.3" '
  jq ".version = \"2.0.0-beta.4\" | .source.ref = \"v2.0.0-beta.4\"" _versions/v1.0/core/manifest.json > m && mv m _versions/v1.0/core/manifest.json
  jq "(.docs[] | select(.project == \"core\") | .version) = \"2.0.0-beta.4\"" lock.json > l && mv l lock.json'
# The page dialect (docs-kit C11) is enforced only here, at pull: a bundle
# page that breaks it (a relative .md link) is refused, naming file and line.
docs_pull_case docs-pull-lint 2 "concepts/lint-bad.md:7:" '
  printf -- "---\ntitle: Lint bad\ndescription: A page that breaks the dialect.\ntype: explanation\n---\n\nSee [the concept](fixture-concept.md).\n" > _versions/v1.0/core/content/concepts/lint-bad.md
  jq ".pages += [{path: \"concepts/lint-bad.md\", source: \"docs/site/concepts/lint-bad.md\", generated: false}] | .pages |= sort_by(.path)" _versions/v1.0/core/manifest.json > m && mv m _versions/v1.0/core/manifest.json'
docs_pull_case docs-pull-pin-missing 2 "v1.0: cli 1.0.0-beta.9 (local) pins no version of library" '
  jq "del(.pins.library)" _versions/v1.0/cli/manifest.json > m && mv m _versions/v1.0/cli/manifest.json
  jq "del(.docs[] | select(.project == \"cli\") | .pins.library)" lock.json > l && mv l lock.json'
# docs-pull-placeholder: the pull fills a version placeholder (docs-kit C11,
# C16) in a docs bundle page with the version of that site version's bundle;
# that page is the only file that differs from the fixture. The edge fill is
# asserted on the built page in edge/build.
d=$OUT/docs-pull-placeholder
pg=_versions/v1.0/cli/content/operating/deploy-a-fixture.md
mkdir -p "$d"
cp -R "$TESTS/fixtures/bundles" "$d/src"
printf '\nInstall opm v{{opm:cli.version}} first.\n' >> "$d/src/$pg"
fixture_pull "$d/src" "$d/pulled"
if grep -qx 'fixture_pull: exit 0' "$d/pulled.log" && grep -qxF 'Install opm v1.0.0-beta.9 first.' "$d/pulled/$pg" &&
   [ "$(diff -rq "$d/src" "$d/pulled" | wc -l | tr -d ' ')" = 1 ]; then
  ok "docs-pull-placeholder" "the pull fills {{opm:cli.version}} with 1.0.0-beta.9, the cli bundle's version, in that page only"
else bad "docs-pull-placeholder" "the placeholder was not filled with 1.0.0-beta.9, or another file differs" "$d/pulled.log"; fi

# ---------------------------------------------------------------------------
# The fixture bundles build green and render the dialect.
name=fixture
copy_site "$name"
build "$name"; rc=$?
log=$OUT/$name/log
P=$OUT/$name/site/public/v1.0
if [ $rc -eq 0 ]; then ok "$name" "the fixture bundles build green"; else bad "$name" "the fixture build failed (exit $rc)" "$log"; fi

if [ $rc -eq 0 ]; then
  # GitHub alerts with a bold title line become Hextra alerts; no marker is left.
  q=$P/docs/start/quickstart/index.html
  if [ "$(count 'data-alert="?tip"? class="?hextra-alert"?' "$q")" = 1 ] && [ "$(count 'data-alert="?note"? class="?hextra-alert"?' "$q")" = 1 ] &&
     grep -q 'hextra-alert-content"\{0,1\}><p><strong>Deploying your own module</strong></p>' "$q" &&
     grep -q 'hextra-alert-content"\{0,1\}><p><strong>Two paragraphs</strong></p><p>The first paragraph of the note.</p><p>The second paragraph' "$q" &&
     ! grep -q '\[!' "$q"; then
    ok "dialect/alerts" "TIP and NOTE render as Hextra alerts with the bold title line; no [! left"
  else bad "dialect/alerts" "quickstart alerts did not render as Hextra alerts with their bold title" "$q"; fi

  # Parameterless figure shortcodes: all twelve render as drawn figures (the count
  # takes an alert standing in a figure's place as one of the twelve). In an
  # older drawing the svg[role=img] carries the caption as its accessible
  # label; a diagram (opm-dia) has a caption and a description of its own. The
  # escaped example shows as text, and no shortcode is left unexpanded.
  s=$P/docs/start/index.html
  raw=$(find "$P" -name '*.html' -exec grep -l '{{<' {} + 2>/dev/null)
  drawn=$(count '<figure class="?opm-fig' "$s")
  inplace=$(count 'data-alert=' "$s")
  labelled=$(figures_of "$s" | while IFS= read -r f; do
    c=$(printf '%s\n' "$f" | caption_of); l=$(printf '%s\n' "$f" | label_of)
    case "$f" in
      '<figure class="opm-fig opm-dia"'*) [ -n "$c" ] && [ -n "$l" ] && [ "$l" != "$c" ] && echo x ;;
      *) [ -n "$c" ] && [ "$l" = "$c" ] && echo x ;;
    esac
  done | wc -l | tr -d ' ')
  if [ "$drawn" -ge 1 ] && [ $((drawn + inplace)) -eq 12 ] && [ "$labelled" -eq "$drawn" ] &&
     [ "$(count '\{\{&lt; opm/helm-and-opm &gt;\}\}' "$s")" = 1 ] && [ "$(count '\{\{&lt;' "$s")" = 1 ] && [ -z "$raw" ]; then
    ok "dialect/shortcodes" "twelve opm/ shortcodes render ($drawn drawn, $inplace not drawn yet); each drawing is labelled by its caption, each diagram by a description of its own; the escaped one shows as text; no raw {{< left"
  else bad "dialect/shortcodes" "figure shortcodes did not render as expected ($drawn drawn, $inplace in place, $labelled labelled)${raw:+ (raw {{< in: $raw)}"; fi

  # The diagram "From a file to the cluster" (opm/module-to-cluster), and its
  # shorter form on the landing, which shows no caption: one picture with a
  # description, that tells the four steps and explains each word it uses.
  story='web_app
shop
the description of an app, published with a version
a module with your values, a name and a namespace
the catalogs that a cluster uses
rules
Deployment
Service
Record'
  steps='the author describes the app.*you fill in values.*the platform decides the objects.*it runs'
  mtc=$(figures_of "$s" | grep -F '<figure class="opm-fig opm-dia" data-title="From a file to the cluster"')
  why=$(diagram_faults "$mtc" "Your 3 goes into the instance and comes out in the Deployment. The app never says which Kubernetes objects it becomes: the platform does." "$story
one part of the app
the author describes the app Module web_app the description of an app, published with a version Setting: replicas a whole number, at least 1 Component: web one part of the app: a container that keeps no data, reachable on a port
you fill in values Instance shop a module with your values, a name and a namespace replicas: 3
the platform decides the objects Platform the catalogs that a cluster uses, with the rules
a container that keeps no data becomes a Deployment reachable on a port becomes a Service
it runs Your cluster Deployment shop-web replicas: 3 Service shop-web Record of shop what was applied" "web_app shop 3 Deployment Service" "$steps" | tr '\n' ';')
  if [ -z "$why" ]; then ok "diagram/module-to-cluster" "one picture with its caption and a full description; it tells the four steps and explains module, component, instance and platform"
  else bad "diagram/module-to-cluster" "$why"; fi
  why=$(diagram_faults "$(figures_of "$P/index.html" | grep -F '<figure class="opm-fig opm-dia"')" "" "$story
the author describes the app Module web_app the description of an app, published with a version a container that keeps no data, reachable on a port replicas: a whole number, at least 1
you fill in values Instance shop a module with your values, a name and a namespace replicas: 3
the platform decides the objects Platform the catalogs that a cluster uses, with their rules
keeps no data: a Deployment reachable on a port: a Service
it runs Your cluster Deployment replicas: 3 Service Record of shop" "web_app shop 3 Deployment Service" "$steps" | tr '\n' ';')
  if [ -z "$why" ]; then ok "diagram/landing-overview" "the landing shows the four steps as one picture with a full description and no caption"
  else bad "diagram/landing-overview" "$why"; fi

  # The other diagrams: five that took the place of an older drawing under the
  # same name, and three with a name of their own.
  # diagram_case NAME TITLE CAPTION WORDS NAMES ORDER [NUMBERS] [NEVER], as in
  # diagram_faults; web_app runs with 3 replicas wherever one of them shows a
  # number, and NUMBERS is a pattern of what else may stand there. NEVER is a
  # pattern of words, in this case, that the drawing must not say. What the
  # description says of facts that could change places stands in told below.
  diagram_case() {
    f=$(figures_of "$s" | grep -F "<figure class=\"opm-fig opm-dia\" data-title=\"$2\"")
    why=$(diagram_faults "$f" "$3" "$4" "$5" "$6" | tr '\n' ';')
    other=$(printf '%s\n' "$f" | drawing_of | words_of | grep -oE 'replicas:? [0-9]+|[0-9]+ replicas' | grep -vxE "replicas:? (3${7:+|$7})|3 replicas" | tr '\n' ';')
    [ -z "$other" ] || why="${why}another number than your 3: $other"
    never=""
    [ -z "${8:-}" ] || never=$(printf '%s\n' "$f" | drawing_of | words_of | grep -oE -- "$8" | sort -u | tr '\n' ';')
    [ -z "$never" ] || why="${why}it must not say: $never"
    if [ -z "$why" ]; then ok "diagram/$1" "\"$2\": one picture with its caption and a full description, and the words it has to explain"
    else bad "diagram/$1" "$why"; fi
  }
  diagram_case component-to-objects "How a component becomes objects" \
    "Every rule that finds what it needs in the component is used. The app does not choose between them." \
    'Component web
a rule that turns a component into objects
container
scaling
expose
stateless
shop-web
3 replicas
Autoscaler
fits
makes nothing
does not fit
Deployment needs: container, stateless Deployment shop-web 3 replicas
Service needs: container, expose Service shop-web
Autoscaler (HPA) needs: scaling fits, makes nothing the number is fixed
StatefulSet needs: container, stateful does not fit web is stateless
Component web what it has: container scaling expose stateless keeps no data' "web Deployment Service autoscaler StatefulSet shop-web 3" \
    'component web.*transformer.*deployment.*service.*statefulset.*does not fit'
  diagram_case roles-and-artifacts "Who brings what" \
    "The author builds with a catalog, and the platform team chooses which catalogs its cluster uses. Your instance brings the two together." \
    'Catalog
building blocks
rules
The author
The platform team
Module web_app
Instance shop
Platform
Building blocks container, scaling, expose Rules when to make a Deployment, a Service
The author Module web_app describes the app with the blocks
You Instance shop a module, your values, a name and a namespace
The platform team Platform chooses the catalogs that a cluster uses
Kubernetes objects your instance, turned into objects by the rules of the platform' "catalog author module platform instance objects" \
    'catalog.*the author.*module.*\<you\>.*instance.*kubernetes objects'
  diagram_case where-things-live "Where things live" \
    "The registry holds what is published, your machine holds your files, and the cluster holds what runs. Each arrow is a command, and points to where its result goes." \
    'where published things are kept
template
web_app
opm module init
opm module publish
opm instance init
opm instance apply
turn shop into Kubernetes objects
replicas: 3
Platform
only when the cluster has none
the versions that your instance names
the catalogs that this cluster uses
Deployment
Service
ModuleInstance
record
Registry where published things are kept Templates to start from Modules web_app Catalogs blocks and rules
opm module init a template
opm module publish your module
opm instance init web_app, to deploy
opm instance apply turn shop into Kubernetes objects
Module only when you write one Instance shop replicas: 3 Platform only when the cluster has none
Platform the catalogs that this cluster uses Objects of shop Deployment, Service ModuleInstance shop the record' "registry machine cluster template init publish apply shop 3 platform record" \
    'registry.*your machine.*only when the cluster has none.*cluster.*the catalogs that this cluster uses'
  diagram_case three-ways-to-deploy "Three ways to deploy" \
    "One instance has one owner: the CLI or the controller applies and records it, never both." \
    'You start from
Applied by
Recorded in
of shop, on your machine
ModuleInstance shop
ModulePackage shop
points at instance files, for example in Git
Instance files of shop, on your machine Applied by opm CLI Recorded in ModuleInstance shop owner: cli
ModuleInstance shop from kubectl or Git Applied by OPM controller Recorded in ModuleInstance shop the same one, owner: controller
ModulePackage shop points at instance files, for example in Git Applied by OPM controller Recorded in ModulePackage shop in its own status' "CLI controller ModuleInstance ModulePackage Git owner" \
    'instance files.*cli.*moduleinstance.*owner: cli.*moduleinstance.*controller.*owner: controller.*modulepackage.*controller.*modulepackage'
  diagram_case one-trait-any-provider "One need, any provider" \
    "The app says what it needs, and the platform decides who delivers it. Another provider needs no change in the app." \
    'provider
a catalog that makes the objects for a backup tool
Example
nobody has published a provider yet
Kubernetes does this for storage The app asks PersistentVolumeClaim storage: 10Gi The cluster decides StorageClass which storage system delivers it You get A volume
OPM does it for more, such as backup Example
The platform decides Provider a catalog that makes the objects for a backup tool, such as k8up or Velero You get Backups made by that tool' "PersistentVolumeClaim StorageClass volume backup provider example" \
    'persistentvolumeclaim.*storageclass.*volume.*backup.*provider.*backups'
  # The rule stands as in web_app; each value stands before its own result. The
  # refusal is said in plain words: the message of opm is another one from 1.4 on.
  diagram_case rule-and-value "A rule and a value" \
    "CUE puts the rule and your value together. When they agree you get a result, and when they do not, OPM stops." \
    'replicas: int & >=1 | *1
in module web_app
a whole number
at least 1
when you say nothing
author
you
replicas: 3
replicas: 0
refused
before anything reaches the cluster
the rule says at least 1
int a whole number >=1 at least 1 *1 1, when you say nothing
You write replicas: 3 = You get 3
You write nothing = You get 1 , the default
You write replicas: 0 = You get Refused' "replicas whole 3 nothing 1 0 refused cluster" \
    'replicas: int & >=1 | \*1.*replicas: 3.*3.*nothing.*1.*replicas: 0.*refused' '0|1' \
    'out of bounds?'
  # The lines stand in the order of web_app's components.cue, and no word in the
  # drawing is an object: that is the platform's part of the story.
  diagram_case inside-a-component "Inside a component" \
    "Two lines choose the building blocks, and spec fills them in. None of them asks for a Deployment or a Service." \
    'web_app
Component web
one part of
bp.#StatelessWorkload
tr.#Expose
Blueprint
a ready-made set of resources and traits
resource
something that must exist
trait
how it behaves
stateless
#config.replicas
bp.#StatelessWorkload Blueprint , a ready-made set of resources and traits. This one brings, among others:
container resource: something that must exist scaling trait: how it behaves stateless label: keeps no data
tr.#Expose expose trait: reachable on a port
image: #config.image
scaling: count: #config.replicas ... } Fills in the container and the scaling. #config holds the settings of the module, so your 3 arrives here. expose: {
type: #config.serviceType } } Fills in how it is reached.' "web component blueprint resource trait container scaling expose spec" \
    'web.*bp\.#statelessworkload.*container.*scaling.*tr\.#expose.*spec: {.*container.*#config\.replicas.*expose' "" \
    '\<(Deployment|Service|StatefulSet|Pod)s?\>'
  # The minifier drops the spaces before a line, but for the lines in a <pre>.
  if grep -qE '^    scaling: count: #config\.replicas' "$s" && grep -qE '^    type: #config\.serviceType' "$s"; then
    ok "diagram/indented" "the lines of components.cue keep their indentation"
  else bad "diagram/indented" "the lines of components.cue lost their indentation"; fi
  diagram_case one-module-many-objects "One module, many objects" \
    "Seafile, deployed as files with a web address, has three components. The same rules turn each of them into its objects." \
    'Component
web address
StatefulSet files-seafile, with a disk
Service files-seafile
HTTPRoute files-seafile
StatefulSet files-mariadb, with a disk
Service files-mariadb
Deployment files-memcached
Service files-memcached
Component seafile keeps data, is reachable on a port, has a web address Objects
Component mariadb keeps data, is reachable on a port Objects
Component memcached keeps no data, is reachable on a port Objects' "seafile mariadb memcached files-seafile files-mariadb files-memcached StatefulSet Deployment Service HTTPRoute disk" \
    'seafile.*files-seafile.*mariadb.*files-mariadb.*memcached.*files-memcached' "" \
    'PersistentVolumeClaims?|nine|seven'
  # The objects that a render makes with catalog 4 and with catalog 5, each drawn
  # once. The claims of the disks are not among them: catalog 4 makes them as
  # objects, in catalog 5 the StatefulSet does, and under other names.
  objects=$(figures_of "$s" | grep -F '<figure class="opm-fig opm-dia" data-title="One module, many objects"' | drawing_of | words_of |
    grep -oE '[A-Z][A-Za-z]+ files-[a-z-]+' | sort | tr '\n' ';')
  want='Deployment files-memcached;HTTPRoute files-seafile;Service files-mariadb;Service files-memcached;Service files-seafile;StatefulSet files-mariadb;StatefulSet files-seafile;'
  if [ "$objects" = "$want" ]; then ok "diagram/seafile-objects" "the diagram of Seafile shows the objects of every render, each once"
  else bad "diagram/seafile-objects" "it shows: ${objects:-no object}"; fi

  # told NAME TITLE PHRASES [PAGE]: each line of PHRASES stands in the
  # description of the diagram on PAGE, by default the start page. They are the facts that a reader who hears the diagram has only
  # from there, and that would still name every word if two changed places.
  told() {
    l=$(figures_of "${4:-$s}" | grep -F "<figure class=\"opm-fig opm-dia\" data-title=\"$2\"" | label_of)
    why=$(printf '%s\n' "$3" | while IFS= read -r t; do printf '%s\n' "$l" | grep -qF -- "$t" || echo "it does not say \"$t\""; done | tr '\n' ';')
    if [ -z "$why" ]; then ok "diagram/$1-told" "the description of \"$2\" says which fact belongs to what"
    else bad "diagram/$1-told" "$why"; fi
  }
  told module-to-cluster "From a file to the cluster" 'a component, web, one part of the app: a container that keeps no data and is reachable on a port
A container that keeps no data becomes a Deployment, and one that is reachable on a port becomes a Service.
You set replicas to 3.
the Deployment shop-web with 3 replicas'
  told landing-overview "From a file to the cluster" 'It has a container that keeps no data and is reachable on a port
Keeping no data makes a Deployment, and being reachable on a port makes a Service.
You set replicas to 3.
the Deployment with 3 replicas' "$P/index.html"
  told inside-a-component "Inside a component" 'It brings, among others, the resource container, something that must exist, the trait scaling, how it behaves, and the label stateless: it keeps no data.
tr.#Expose brings the trait expose: reachable on a port.
the container, with its image from #config.image, and the scaling, with its count from #config.replicas
its type from #config.serviceType'
  told rule-and-value "A rule and a value" 'You write replicas: 3 and get 3.
You write nothing and get 1, the default.
You write replicas: 0 and it is refused'
  told component-to-objects "How a component becomes objects" 'The Deployment transformer needs a container and stateless: it makes the Deployment shop-web with 3 replicas.
The Service transformer needs a container and expose: it makes the Service shop-web.
The autoscaler transformer needs scaling: it fits, but makes nothing, because the number is fixed.
The StatefulSet transformer needs a container and stateful: it does not fit, because web is stateless.'
  told roles-and-artifacts "Who brings what" 'building blocks for apps, such as container, scaling and expose, and the rules that turn them into objects, such as when to make a Deployment or a Service.
The building blocks go into the module web_app, with which the author describes the app.
The module goes into your instance, shop
The rules go into the platform: the platform team chooses the catalogs that a cluster uses.
your instance is turned into Kubernetes objects by the rules of the platform'
  told where-things-live "Where things live" 'The registry is where published things are kept
a platform only when the cluster has none: opm makes it from the versions that your instance names. The cluster is where shop runs
the ModuleInstance shop, the record
Each arrow is a command, and points to where its result goes.
From the registry to your machine, opm module init brings a template, and opm instance init writes an instance of web_app, to deploy.
From your machine to the registry, opm module publish brings your module.
From your machine to the cluster, opm instance apply brings shop'
  told three-ways-to-deploy "Three ways to deploy" 'You start from instance files on your machine. The opm CLI applies them and records them in a ModuleInstance with owner cli.
You start from a ModuleInstance from kubectl or Git. The OPM controller applies it and records it in the same ModuleInstance, with owner controller.
You start from a ModulePackage, which points at instance files, for example in Git. The OPM controller applies them and records them in the status of that ModulePackage.'
  told one-trait-any-provider "One need, any provider" 'the app asks with a PersistentVolumeClaim
the cluster decides with a StorageClass
nobody has published a provider yet
The platform decides on a provider, a catalog that makes the objects for a backup tool'
  told one-module-many-objects "One module, many objects" 'The component seafile keeps data, is reachable on a port and has a web address. It becomes the StatefulSet files-seafile with a disk, the Service files-seafile and the HTTPRoute files-seafile.
The component mariadb keeps data and is reachable on a port. It becomes the StatefulSet files-mariadb with a disk and the Service files-mariadb.
The component memcached keeps no data and is reachable on a port. It becomes the Deployment files-memcached and the Service files-memcached.'

  # The colour of a box says whose it is, and every colour is a token, so it
  # follows the theme switch. Each rule first finds a fault of its own.
  why=""
  [ "$(echo '<div class="dia-card team mod"><span class=dia-who>The author</span></div><div class="dia-card author"><b>Module</b></div>' | role_faults | wc -l)" -eq 1 ] || why="the rule does not see an author in the colour of the platform;"
  [ "$(echo '<div class="dia-card team neutral"><b>Platform</b></div>' | role_faults | wc -l)" -eq 1 ] || why="${why}the rule does not see a box with two colours;"
  cards=$(cat "$s" "$P/index.html" | tr '\n' ' ' | grep -oE '<div class="?dia-card' | wc -l)
  held=$(cat "$s" "$P/index.html" | tr '\n' ' ' | sed -E 's/> +</></g' | grep -oE '<div class="?dia-card [^>]*>(<span class="?dia-who"?>|<b>)' | wc -l)
  [ "$cards" -gt 0 ] && [ "$cards" = "$held" ] || why="${why}it reads $held of $cards boxes;"
  why=$why$(cat "$s" "$P/index.html" | tr '\n' ' ' | sed -E 's/> +</></g' | role_faults | tr '\n' ';')
  if [ -z "$why" ]; then ok "diagram/roles" "each of the $cards boxes has the colour of the one it names"
  else bad "diagram/roles" "$why"; fi
  why=""
  for c in 'border-left: 2px solid red' 'color: #fff' 'background: var(--hx-color-primary-600)' 'fill: rgb(1 2 3)' 'text-shadow: 0 0 1px #000' '-webkit-text-fill-color: red'; do
    [ -n "$(echo ".dia-x { $c; }" | raw_colours)" ] || why="${why}the rule does not see \"$c\";"
  done
  why=$why$(raw_colours < "$SITE/assets/css/opm/diagrams.css" | sort -u | tr '\n' ';')
  why=$why$(grep -rhoE '(style|fill|stroke|color)="[^"]*"' "$SITE/layouts/_partials/opm/diagrams" | grep -vxE 'style="--cols:[0-9]"|(fill|stroke)="(none|currentColor)"' | sort -u | tr '\n' ';')
  for t in $(grep -oE 'var\(--(opm-fig|role)-[a-z0-9-]+' "$SITE/assets/css/opm/diagrams.css" | sed 's/^var(//' | sort -u); do
    grep -qE -- "$t:" "$SITE/assets/css/opm/figures.css" || why="${why}$t is not defined in figures.css;"
  done
  if [ -z "$why" ]; then ok "diagram/colours" "every colour of diagrams.css and of the bodies is a token that figures.css defines"
  else bad "diagram/colours" "no token: $why"; fi

  # What only the replaced drawings used is gone: every drawing that is left is
  # one a shortcode calls, every class figures.css styles stands in a figure of
  # the start page, which draws them all, and every figure token is used.
  why=""
  for f in "$SITE"/layouts/_partials/opm/figures/*.html; do
    grep -rqF "partial \"opm/figures/${f##*/}\"" "$SITE/layouts/_shortcodes" || why="${why}no shortcode calls opm/figures/${f##*/};"
  done
  figures_of "$s" | grep -oE ' class=("[^"]*"|[^ >"]+)' | sed 's/^ class=//' | tr -d '"' | tr ' ' '\n' | sort -u > "$OUT/$name/figure-classes"
  styled=$(tr '\n' ' ' < "$SITE/assets/css/opm/figures.css" | sed 's#/\*[^*]*\*\([^/*][^*]*\*\)*/##g' | grep -oE '[^{};]+\{' |
    grep -F '.opm-fig' | grep -oE '\.[a-z][a-z0-9-]*' | cut -c2- | sort -u)
  [ -n "$styled" ] && [ -s "$OUT/$name/figure-classes" ] || why="${why}no class to compare;"
  for c in $styled; do
    grep -qxF -- "$c" "$OUT/$name/figure-classes" || why="${why}figures.css styles .$c, which no figure has;"
  done
  for t in $(grep -oE '^ *--opm-fig-[a-z0-9-]+:' "$SITE/assets/css/opm/figures.css" | tr -d ' :' | sort -u); do
    grep -rqE -- "var\($t[),]" "$SITE/assets/css" "$SITE/layouts" || why="${why}nothing uses $t;"
  done
  if [ -z "$why" ]; then ok "diagram/leftovers" "every drawing is called by a shortcode; every class and token of figures.css is used by a figure"
  else bad "diagram/leftovers" "$why"; fi

  # The search finds a diagram by its caption and never by a word inside it:
  # every run of three words or more in each drawing is looked for in the
  # page's search fragment (one gzip file a page), but for words that a caption
  # of the page says too.
  frag=$(for f in "$P"/pagefind/fragment/*; do zcat "$f" 2>/dev/null | grep -aF '"url":"/docs/start/"'; done)
  said=$(figures_of "$s" | caption_of)
  why=""
  [ -n "$frag" ] || why="no search fragment of /docs/start/"
  while IFS='|' read -r t c; do
    f=$(figures_of "$s" | grep -F "<figure class=\"opm-fig opm-dia\" data-title=\"$t\"")
    runs=$(printf '%s\n' "$f" | drawing_of | sed 's/<[^>]*>/\n/g; s/&nbsp;/ /g; s/&lt;/</g; s/&gt;/>/g; s/&amp;/\&/g' | sed 's/  */ /g; s/^ //; s/ $//' | grep -E '[^ ]+ [^ ]+ [^ ]+' |
      while IFS= read -r r; do printf '%s\n' "$said" | grep -qF -- "$r" || printf '%s\n' "$r"; done)
    [ -n "$runs" ] || why="${why:+$why; }$t: no words in the drawing to look for"
    printf '%s' "$frag" | grep -qaF -- "$c" || why="${why:+$why; }$t: the caption is not in the index"
    found=$(printf '%s\n' "$runs" | while IFS= read -r r; do [ -z "$r" ] || ! printf '%s' "$frag" | grep -qaF -- "$r" || echo "$r"; done)
    [ -z "$found" ] || why="${why:+$why; }$t: in the index: $(printf '%s' "$found" | tr '\n' '|')"
  done <<EOF
From a file to the cluster|Your 3 goes into the instance and comes out in the Deployment.
How a component becomes objects|Every rule that finds what it needs in the component is used.
Who brings what|The author builds with a catalog, and the platform team chooses which catalogs its cluster uses.
Where things live|The registry holds what is published, your machine holds your files, and the cluster holds what runs.
Three ways to deploy|One instance has one owner: the CLI or the controller applies and records it, never both.
One need, any provider|The app says what it needs, and the platform decides who delivers it.
A rule and a value|CUE puts the rule and your value together. When they agree you get a result, and when they do not, OPM stops.
Inside a component|None of them asks for a Deployment or a Service.
One module, many objects|The same rules turn each of them into its objects.
EOF
  if [ -z "$why" ]; then ok "search/diagrams" "the index of the start page holds the caption of each of the nine diagrams and none of the words inside them"
  else bad "search/diagrams" "$why"; fi

  # Inline figure SVG passes the minifier byte for byte.
  if grep -q 'component <tspan' "$s"; then ok "dialect/svg-space" "the figure keeps the space before its <tspan>"
  else bad "dialect/svg-space" "component<tspan: the minifier trimmed the figure's text"; fi

  # Order is weight, then title: in a source section and across the sections.
  # Reference is its own tab: the docs tree leaves it out, and the Reference
  # home's tree holds it (its order is asserted with the docs bundles below).
  nav=$OUT/$name/site/.check/v1.0/nav-order.txt
  rnav=$OUT/$name/site/.check/v1.0/nav-order-reference.txt
  prev=0; order_ok=1
  for u in start concepts authoring operating extending embedding diagnostics; do
    n=$(line_of "/v1.0/docs/$u/" "$nav")
    if [ "$n" -le "$prev" ]; then order_ok=0; fi; prev=$n
  done
  z=$(line_of /v1.0/docs/start/zeta-first/ "$nav"); a=$(line_of /v1.0/docs/start/alpha-second/ "$nav")
  fc=$(line_of /v1.0/docs/reference/fixture-contract/ "$rnav")
  dd=$(line_of /v1.0/docs/reference/fixture-contract/ "$nav"); rd=$(line_of /v1.0/docs/start/ "$rnav")
  if [ $order_ok = 1 ] && [ "$z" -gt 0 ] && [ "$z" -lt "$a" ] && [ "$fc" -gt 0 ] && [ "$dd" = 0 ] && [ "$rd" = 0 ]; then
    ok "dialect/weight" "nav-order.txt: zeta-first (weight 1) before alpha-second (weight 2); sections in weight order; Reference in its own tree"
  else bad "dialect/weight" "nav-order.txt or nav-order-reference.txt is not in weight order, or a tree holds the other's pages" "$nav"; fi

  # Root-absolute links resolve through the link hook in the current version.
  if grep -q 'href="\{0,1\}/v1.0/docs/concepts/fixture-concept/#why"\{0,1\}>the fixture concept</a>' "$q" &&
     grep -q 'href="\{0,1\}/v1.0/docs/start/"\{0,1\}>the start section</a>' "$q"; then
    ok "dialect/links" "/docs/concepts/fixture-concept/#why -> /v1.0/docs/concepts/fixture-concept/#why; a reference-style link resolves too"
  else bad "dialect/links" "root-absolute links did not resolve to /v1.0/docs/..."; fi

  # Planning comments reach no published text, llms.txt included.
  leak=$(find "$OUT/$name/site/public" \( -name '*.html' -o -name '*.txt' -o -name '*.md' -o -name '*.xml' -o -name '*.json' \) -exec grep -l -e '<!--' -e quokkabrief {} + 2>/dev/null)
  if [ -z "$leak" ] && grep -q 'Brief only.*: A planned page whose body is only its planning comment\.$' "$P/llms.txt"; then
    ok "comments" "no brief in any text output; llms.txt prints the description"
  else bad "comments" "a planning comment reached: ${leak:-llms.txt}" "$P/llms.txt"; fi

  # The landing's primary button leads to the Start here section of its own
  # version, not to the docs root (a relative href resolves against /v1.0/).
  cta=$(tr '\n' ' ' < "$P/index.html" | grep -oE '<a [^>]*href="?[^" >]+"?[^>]*>Get started</a>' | sed -nE 's/.*href="?([^" >]+).*/\1/p' | head -n 1)
  case "$cta" in /*) target=$cta ;; *) target=/v1.0/$cta ;; esac
  if [ "$target" = /v1.0/docs/start/ ] && [ -f "$P/docs/start/index.html" ]; then
    ok "landing" "Get started leads to /v1.0/docs/start/ (href $cta)"
  else bad "landing" "Get started leads to ${target:-nothing}, not /v1.0/docs/start/"; fi

  # Markdown outputs (Copy page): links point into the version, figures show
  # their title, and no shortcode is left outside a code fence.
  mdbad=$(find "$OUT/$name/site/public" -name '*.md' | sort | while IFS= read -r m; do
    awk -v F="${m#"$OUT/$name/site/public/"}" '
      /^ ? ? ?(```|~~~)/ { f = !f; next }
      !f && /[{][{][<%]/ { print "  " F ": " $0 }
      /[]][(]\/docs\// || /^ ? ? ?[[][^]]+[]]:[ \t]*\/docs\// { print "  " F ": " $0 }' "$m"
  done)
  if [ -z "$mdbad" ] && grep -q '^_Figure: From a file to the cluster_$' "$P/docs/start/index.md" &&
     grep -qF '](https://opmodel.dev/v1.0/docs/concepts/fixture-concept/#why)' "$P/docs/start/quickstart.md"; then
    ok "markdown" "the .md outputs link into /v1.0/, show figure titles, and hold no shortcode outside a code fence"
  else bad "markdown" "a Markdown output still holds /docs/ links or shortcodes:
$mdbad"; fi

  # The Markdown outputs name each figure as the page draws it. The fixture's
  # start page calls every figure shortcode once, so the titles its figures draw
  # (an svg <title>, a diagram's data-title) and its .md output's
  # "_Figure: <title>_" lines must be the same twelve, in page order: an entry of
  # _partials/opm/figure-titles.html that drifts from its shortcode's title
  # fails here.
  page_titles=$(figures_of "$P/docs/start/index.html" | awk '
    match($0, /^<figure[^>]* data-title="[^"]*"/) { t = substr($0, RSTART, RLENGTH); sub(/.* data-title="/, "", t); sub(/"$/, "", t); print t; next }
    match($0, /<title>[^<]*<\/title>/) { print substr($0, RSTART + 7, RLENGTH - 15) }')
  md_titles=$(sed -n 's/^_Figure: \(.*\)_$/\1/p' "$P/docs/start/index.md")
  if [ "$(printf '%s\n' "$page_titles" | grep -c .)" -eq 12 ] && [ "$page_titles" = "$md_titles" ]; then
    ok "markdown/figure-titles" "the .md output names all twelve figures as the page draws them"
  else bad "markdown/figure-titles" "the .md output names the figures differently from the page:
     page: $(printf '%s' "$page_titles" | tr '\n' '|')
     .md:  $(printf '%s' "$md_titles" | tr '\n' '|')"; fi

  # The production host is indexed, and the share image keeps its production
  # URL (params.images carries no leading slash).
  if ! dq "$q" | grep -qF 'name=robots content=noindex' &&
     dq "$q" | grep -qF 'name=twitter:image content=https://opmodel.dev/images/og-default.png'; then
    ok "indexing" "the quickstart page carries no robots noindex tag; twitter:image is https://opmodel.dev/images/og-default.png"
  else bad "indexing" "the default build's quickstart page has a noindex tag, or its twitter:image moved"; fi
fi

# ---------------------------------------------------------------------------
# The Enhancements section, from the fixture's section bundle: unversioned
# pages at /enhancements/, the tab, the producer's links resolved, the
# exclusions.
if [ $rc -eq 0 ]; then
  E=$OUT/$name/site/public/enhancements
  log=$OUT/$name/log
  if [ -f "$E/index.html" ] && [ -f "$E/graph/index.html" ] && [ -f "$E/0001/decisions/index.html" ] &&
     [ -f "$E/0002/questions/index.html" ] && [ ! -e "$E/0000" ] && [ ! -e "$P/enhancements" ] &&
     grep -qF 'enhancements: 60 pages expected, 66 built' "$log"; then
    ok "enhancements/pages" "the section page, the graph, every entry keyed by id (archive/0002 at /enhancements/0002/), 60 pages; nothing under /v1.0/"
  else bad "enhancements/pages" "the section's page set is wrong" "$log"; fi

  why=""
  for f in "$P/docs/start/quickstart/index.html" "$E/0001/index.html"; do
    dq "$f" | grep -qE '<a title href=/enhancements/ class=' || why="${why:+$why; }no Enhancements tab in ${f#"$OUT"/}"
  done
  dq "$E/0001/index.html" | grep -qE '<a title href=/enhancements/ class=[^>]*font-medium' || why="${why:+$why; }the tab is not current on an entry"
  ! grep -q 'opm-version-label' "$E/0001/index.html" || why="${why:+$why; }an entry shows the version label"
  if [ -z "$why" ]; then ok "enhancements/tab" "every page has the Enhancements tab, current on the section; no version label there"
  else bad "enhancements/tab" "$why"; fi

  r=$(dq "$E/0001/index.html")
  why=""
  for want in 'href=/enhancements/0001/design/>the design document' 'href=/enhancements/0001/decisions/#d1>D1' \
    'href=/enhancements/0002/>the archived entry' 'href=/enhancements/>the index' 'href=/enhancements/graph/>the relationship graph' \
    'href=/enhancements/0001/decisions/>0001: Decisions' \
    'href=https://github.com/open-platform-model/enhancements/blob/590eb85c71e4e17d287c3d6ced8544ccc4bbde92/archive/0001/schemas/target.cue' \
    'href=https://github.com/open-platform-model/enhancements/tree/590eb85c71e4e17d287c3d6ced8544ccc4bbde92/archive/0001/schemas' \
    'href=/v1.0/docs/start/>the start section'; do
    printf '%s' "$r" | grep -qF -- "$want" || why="${why:+$why; }missing: $want"
  done
  dq "$E/0002/index.html" | grep -qF 'href=/enhancements/0001/decisions/#d1>D1' || why="${why:+$why; }the archived entry's link to 0001's D1"
  dq "$E/index.html" | grep -qF 'href=/enhancements/0002/>0002' || why="${why:+$why; }the INDEX link to archive/0002"
  if [ -z "$why" ]; then ok "enhancements/links" "repository links map to section pages by id, other paths to GitHub (blob, tree), /docs/ into v1.0; a file-name label reads as its page"
  else bad "enhancements/links" "$why"; fi

  d=$E/0001/decisions/index.html
  if grep -qE 'id="?d1"?' "$d" && grep -qE 'id="?d2"?' "$d" && grep -qE 'id="?d1-a-first-decision"?' "$d"; then
    ok "enhancements/anchors" "a decision heading keeps its automatic id and gains d1, d2"
  else bad "enhancements/anchors" "no d1/d2 anchors on 0001's decisions" "$d"; fi

  why=""
  dq "$E/0001/index.html" | grep -qF 'name=robots content=noindex>' || why="the draft entry has no noindex"
  ! dq "$E/0002/index.html" | grep -qF 'content=noindex>' || why="${why:+$why; }the delivered entry has noindex"
  grep -q 'enhancements' "$P/llms.txt" "$P/sitemap.xml" && why="${why:+$why; }the section is in llms.txt or the sitemap"
  [ ! -e "$OUT/$name/site/public/latest/enhancements" ] || why="${why:+$why; }/latest/enhancements/ stubs"
  [ -f "$E/pagefind/pagefind.js" ] || why="${why:+$why; }no section Pagefind bundle"
  grep -qF 'enhancements/pagefind/' "$(find "$OUT/$name/site/public" -maxdepth 1 -name 'enhancements.*.pagefind.*js' | head -n 1)" 2>/dev/null || why="${why:+$why; }the section's search adapter does not load its bundle"
  grep -q 'Edit this page' "$E/0001/index.html" && why="${why:+$why; }an entry has an edit link"
  dq "$E/0001/index.html" | grep -qF 'class=opm-enh-status role=note data-pagefind-ignore=all data-status=draft' || why="${why:+$why; }no draft banner"
  if [ -z "$why" ]; then ok "enhancements/exclusions" "draft noindex, delivered indexed; out of llms.txt, the sitemap and /latest/; own search bundle; a status banner, no edit link"
  else bad "enhancements/exclusions" "$why"; fi

  why=""
  grep -rqF 'quokkabrief' "$E" && why="a planning comment reached the section"
  grep -qF 'author --&gt; platform' "$d" || why="${why:+$why; }the ASCII arrow is missing from the code block"
  grep -qE '<h1[^>]*>Enhancement 0001' "$E/0001/index.html" && why="${why:+$why; }the source title line was kept"
  if [ -z "$why" ]; then ok "enhancements/content" "comments and the title line stripped; an escaped --> in a code block passes the comment check"
  else bad "enhancements/content" "$why"; fi

  # A mermaid fence in the section is drawn: in a focusable, labelled
  # scroller, at its natural size, and only that page loads the vendored
  # Mermaid, fingerprinted with SRI; no other page loads it.
  why=""
  r=$(dq "$E/0001/index.html")
  printf '%s' "$r" | grep -qF '<div class=opm-enh-diagram tabindex=0 role=region aria-label=Diagram><pre class=mermaid>' || why="no focusable diagram scroller"
  printf '%s' "$r" | grep -qF '%%{init: {&#34;flowchart&#34;: {&#34;useMaxWidth&#34;: false}' || why="${why:+$why; }no useMaxWidth false directive"
  printf '%s' "$r" | grep -qE '<script defer src=/lib/mermaid/mermaid\.min\.581ed7d74bd9048d0e3a91363927d72ef22942d7722546b27f7cc29e35390eb8\.js integrity=sha256-[^ ]+ crossorigin=anonymous>' || why="${why:+$why; }the page does not load the pinned Mermaid with SRI"
  others=$(find "$OUT/$name/site/public" -name '*.html' -exec grep -lF 'lib/mermaid/' {} + | grep -vxF "$E/0001/index.html" | grep -vxF "$E/graph/index.html" | grep -vxF "$E/0026/design/index.html")
  [ -z "$others" ] || why="${why:+$why; }pages without a fence load Mermaid: $others"
  if [ -z "$why" ]; then ok "enhancements/diagrams" "a fence is drawn in a focusable scroller at natural size; only pages with a fence load the pinned Mermaid, with SRI"
  else bad "enhancements/diagrams" "$why"; fi
fi

# ---------------------------------------------------------------------------
# The Enhancements section from the OpenSpec-layout entries of the fixture
# bundle (docs-kit C21, schema v2): the same site plus a page that links retired
# slugs. An accepted entry shows its progress,
# the commit it was accepted at, "breaking" and what it comes after; a
# superseded one names every entry that replaced it; a withdrawn one has its
# own banner; the new pages, the capability pages and the redirect stubs of a
# migrated entry's retired slugs exist.
ev2=enhancements-openspec
copy_site "$ev2"
# A site-owned page that still links two slugs the migration retired, one with
# an anchor of the old page.
mkdir -p "$OUT/$ev2/site/content/docs/retired-links"
cat > "$OUT/$ev2/site/content/docs/retired-links/_index.md" <<'MD'
---
title: Retired links
description: A page that links slugs an entry retired.
---

See [the old problem page](/enhancements/0026/problem/) and [an old decision](/enhancements/0026/decisions/#d3).
MD
build "$ev2"; ev2rc=$?
ev2log=$OUT/$ev2/log
if [ $ev2rc -eq 0 ]; then ok "$ev2" "the site builds over the OpenSpec-layout entries"; else bad "$ev2" "the OpenSpec-layout build failed (exit $ev2rc)" "$ev2log"; fi

if [ $ev2rc -eq 0 ]; then
  E2=$OUT/$ev2/site/public/enhancements
  why=""
  for f in index.html graph/index.html 0026/index.html 0026/proposal/index.html 0026/design/index.html 0026/requirements/index.html 0026/tasks/index.html \
    0040/tasks/index.html 0042/proposal/index.html 0003/problem/index.html capabilities/index.html capabilities/registration-acceptance/index.html \
    capabilities/single-build-render/index.html; do
    [ -f "$E2/$f" ] || why="${why:+$why; }no $f"
  done
  [ ! -e "$OUT/$ev2/site/public/v1.0/enhancements" ] || why="${why:+$why; }the section published under /v1.0/"
  grep -qF 'enhancements: 60 pages expected, 66 built' "$ev2log" || why="${why:+$why; }the page-set line differs"
  grep -qF 'enhancements: 6 alias stubs expected' "$ev2log" || why="${why:+$why; }the stub count line differs"
  if [ -z "$why" ]; then ok "$ev2/pages" "an entry has proposal, design, requirements and tasks pages; a legacy entry its seven; the capability pages; 60 pages and 6 redirect stubs"
  else bad "$ev2/pages" "$why" "$ev2log"; fi

  why=""
  for s in "problem proposal" "decisions requirements" "graduation tasks" "risks design" "operational design" "questions proposal"; do
    from=${s% *}; to=${s#* }
    f=$E2/0026/$from/index.html
    [ -f "$f" ] || { why="${why:+$why; }no stub at /enhancements/0026/$from/"; continue; }
    [ "$(refresh_of "$f")" = "/enhancements/0026/$to/" ] || why="${why:+$why; }the stub at $from refreshes to $(refresh_of "$f")"
    grep -q 'content="\{0,1\}noindex' "$f" || why="${why:+$why; }the stub at $from has no noindex"
    grep -qxF "/enhancements/0026/$from/ /enhancements/0026/$to/ 301" "$OUT/$ev2/site/public/_redirects" || why="${why:+$why; }_redirects has no line for $from"
  done
  [ ! -e "$E2/0040/problem" ] && [ ! -e "$E2/0042/problem" ] || why="${why:+$why; }a new entry without aliases has a stub"
  grep -q 'enhancements/0026/problem' "$OUT/$ev2/site/public/sitemap.xml" "$OUT/$ev2/site/public/v1.0/sitemap.xml" 2>/dev/null && why="${why:+$why; }a stub is in a sitemap"
  if [ -z "$why" ]; then ok "$ev2/redirects" "the six retired slugs of 0026 each have a noindex stub at the old URL (outside /v1.0/), a 301 line in _redirects, and none for entries without aliases"
  else bad "$ev2/redirects" "$why"; fi

  why=""
  want_banner() { # PAGE TEXT
    dq "$E2/$1/index.html" | grep -qF -- "<strong>$2</strong>" || why="${why:+$why; }$1 lacks the banner: $2"
  }
  want_banner 0026 "Accepted design, not delivered."
  dq "$E2/0026/index.html" | grep -qF 'has not shipped in full: 2 of 5 tasks shipped. Nothing here' || why="${why:+$why; }0026's banner lacks its progress"
  want_banner 0042 "Draft design."
  dq "$E2/0042/index.html" | grep -qF 'data-status=draft><strong>Draft design.</strong> A proposal under discussion. Nothing here' || why="${why:+$why; }0042's draft banner changed"
  want_banner 0040 "Delivered, closed."
  want_banner 0041 "Rejected, closed."
  want_banner 0043 "Withdrawn, closed."
  dq "$E2/0043/index.html" | grep -qF 'data-status=withdrawn' || why="${why:+$why; }0043 is not data-status withdrawn"
  want_banner 0044 "Superseded by 0026, 0040, closed."
  want_banner 0003 "Superseded by 0025, closed."
  dq "$E2/capabilities/registration-acceptance/index.html" | grep -qF '<strong>A capability.</strong>' || why="${why:+$why; }a capability page lacks its banner"
  dq "$E2/0026/proposal/index.html" | grep -qF 'has not shipped in full: 2 of 5 tasks shipped' || why="${why:+$why; }a document of 0026 lacks the progress banner"
  if [ -z "$why" ]; then ok "$ev2/banners" "accepted (with progress), draft, delivered, rejected, withdrawn, superseded by a list and by one id, and a capability page each say what they are"
  else bad "$ev2/banners" "$why"; fi

  why=""
  r=$(dq "$E2/0026/index.html")
  for want in '<dt>Accepted</dt><dd>2026-10-16, <a href=https://github.com/open-platform-model/enhancements/commit/4be19d0>4be19d0</a></dd>' \
    '<dt>Breaking</dt><dd>yes</dd>' '<dt>Progress</dt><dd>2 of 5 tasks shipped</dd>' '<dt>After</dt><dd>0010, 0015, 0019</dd>' \
    '<dt>Capabilities</dt><dd>authored-platform, catalog-version-selection, <a href=/enhancements/capabilities/registration-acceptance/>Registration acceptance</a>, <a href=/enhancements/capabilities/single-build-render/>Single build render</a></dd>' \
    '<dt>Updated</dt><dd>2026-09-20</dd>'; do
    printf '%s' "$r" | grep -qF -- "$want" || why="${why:+$why; }0026 lacks: $want"
  done
  printf '%s' "$r" | grep -qF 'Superseded by' && why="${why:+$why; }0026 shows Superseded by"
  r=$(dq "$E2/0044/index.html")
  printf '%s' "$r" | grep -qF '<dt>Superseded by</dt><dd><a href=/enhancements/0026/>0026: ' || why="${why:+$why; }0044 does not link 0026 first"
  printf '%s' "$r" | grep -qF ', <a href=/enhancements/0040/>0040: Fixture Delivered</a></dd>' || why="${why:+$why; }0044 does not link 0040"
  printf '%s' "$r" | grep -qF '<dt>Breaking</dt><dd>no</dd>' || why="${why:+$why; }0044 lacks Breaking no"
  # The draft 0042 carries progress (1 of 4) in its data; the header still shows no Progress row.
  dq "$E2/0042/index.html" | grep -qF '1 of 4' && why="${why:+$why; }the draft 0042 shows its progress"
  dq "$E2/0040/index.html" | grep -qF '<dt>Progress</dt><dd>2 of 2 tasks shipped</dd>' || why="${why:+$why; }the delivered 0040 lacks Progress"
  r=$(dq "$E2/0042/index.html")
  for gone in 'Breaking' 'Progress' 'Accepted' 'Capabilities' 'After'; do
    printf '%s' "$r" | grep -qF "<dt>$gone</dt>" && why="${why:+$why; }the draft 0042 shows $gone"
  done
  r=$(dq "$E2/0003/index.html")
  for gone in 'Breaking' 'Progress' 'Accepted' 'Capabilities' 'After'; do
    printf '%s' "$r" | grep -qF "<dt>$gone</dt>" && why="${why:+$why; }the legacy 0003 shows $gone"
  done
  if [ -z "$why" ]; then ok "$ev2/header" "an accepted entry lists Accepted (the commit linked), Breaking, Progress, After and Capabilities (linked when the section has the page); a delivered one lists Progress; a superseded one links every replacement; a draft (even with tasks in its data) and a legacy entry show none of the v2 rows"
  else bad "$ev2/header" "$why"; fi

  why=""
  tail=$(dq "$E2/capabilities/registration-acceptance/index.html")
  printf '%s' "$tail" | grep -qF 'href=/enhancements/0040/>0040: Fixture Delivered</a>' || why="the capability page does not link its delivered entry"
  printf '%s' "$tail" | grep -qF '<td>seed</td>' || why="${why:+$why; }the capability page lacks the seed row"
  dq "$E2/capabilities/index.html" | grep -qF 'href=/enhancements/capabilities/registration-acceptance/>Registration acceptance</a>' || why="${why:+$why; }the capabilities index lacks its link"
  grep -q 'Edit this page' "$E2/0026/proposal/index.html" && why="${why:+$why; }a document has an edit link"
  if [ -z "$why" ]; then ok "$ev2/capabilities" "a capability page lists the entry that changed it (linked) and the seed; the index links each capability"
  else bad "$ev2/capabilities" "$why"; fi

  why=""
  r=$(dq "$OUT/$ev2/site/public/v1.0/docs/retired-links/index.html")
  printf '%s' "$r" | grep -qF 'href=/enhancements/0026/proposal/>the old problem page' || why="a link to a retired slug does not reach the replacing page"
  printf '%s' "$r" | grep -qF 'href=/enhancements/0026/requirements/>an old decision' || why="${why:+$why; }a link to a retired decision keeps its fragment or misses the page"
  if [ -z "$why" ]; then ok "$ev2/retired-links" "a link to a retired slug goes to the page that replaced it, the old anchor dropped (a miss still fails: checks/enh-docs-missing-entry)"
  else bad "$ev2/retired-links" "$why"; fi

  why=""
  grep -qE 'id="?d1"?></span>' "$E2/0003/decisions/index.html" || why="a legacy decision heading lost its d1 anchor"
  ! grep -qE 'id="?d1"?></span>' "$E2/0026/design/index.html" || why="${why:+$why; }a page of the OpenSpec layout got a d1 anchor"
  grep -qE 'id="?d1-a-numbered-heading"?' "$E2/0026/design/index.html" || why="${why:+$why; }the fixture heading lost its automatic id"
  i=$(dq "$E2/index.html")
  printf '%s' "$i" | grep -qF '<th class=opm-enh-col-nowrap>Capability</th><th class=opm-enh-col-nowrap>Requirements</th><th class=opm-enh-col-wide>Purpose</th>' || why="${why:+$why; }the Capabilities table columns are not classed"
  printf '%s' "$i" | grep -qF '<th class=opm-enh-col-nowrap>Progress</th><th class=opm-enh-col-wide>Breaking</th>' || why="${why:+$why; }the INDEX Progress and Breaking columns are not classed"
  if [ -z "$why" ]; then ok "$ev2/hooks" "the d1 anchor stays on a legacy page and is not added on an OpenSpec page; the INDEX's Progress, Breaking, Capability, Requirements and Purpose columns carry their classes"
  else bad "$ev2/hooks" "$why"; fi
fi

# ---------------------------------------------------------------------------
# The Catalogs section, from the fixture bundles: unversioned pages at
# /catalogs/<name>/<segment>/, one tree per segment, the tab, the stamp.
if [ $rc -eq 0 ]; then
  K=$OUT/$name/site/public/catalogs
  log=$OUT/$name/log
  why=""
  for f in index.html opm/4.4/index.html opm/4.4/traits/backup-v1alpha1/index.html opm/4.4/resources/volumes/index.html \
    opm/4.5/index.html opm/4.5/traits/expose/index.html opm/edge/index.html opm/edge/policies/retention/index.html; do
    [ -f "$K/$f" ] || why="${why:+$why; }no $f"
  done
  [ ! -e "$K/opm/4.5/traits/backup-v1alpha1" ] || why="${why:+$why; }4.5 has 4.4's older apiVersion page"
  [ ! -e "$P/catalogs" ] || why="${why:+$why; }the section published under /v1.0/"
  grep -qF 'catalogs: 26 pages and 9 alias stubs expected, 35 built' "$log" || why="${why:+$why; }check-pages did not count 26 catalog pages and 9 stubs"
  if [ -z "$why" ]; then ok "catalogs/pages" "/catalogs/ and every page of 4.4, 4.5 and edge, each segment its own tree; nothing under /v1.0/"
  else bad "catalogs/pages" "$why" "$log"; fi

  why=""
  m=$K/opm/4.4/traits/backup/index.html
  for f in "$P/docs/start/quickstart/index.html" "$m" "$OUT/$name/site/public/enhancements/0001/index.html"; do
    nav=$(dq "$f" | grep -oE '<a title href=/(v1.0/docs/|v1.0/docs/reference/|catalogs/|enhancements/) ' | sed -E 's#.*href=([^ ]*) #\1#' | tr '\n' ' ')
    [ "$nav" = "/v1.0/docs/ /v1.0/docs/reference/ /catalogs/ /enhancements/ " ] || why="${why:+$why; }${f#"$OUT"/} navbar: $nav"
  done
  dq "$m" | grep -qE '<a title href=/catalogs/ class=[^>]*font-medium' || why="${why:+$why; }the tab is not current on a member"
  dq "$K/index.html" | grep -qE '<a title href=/catalogs/ class=[^>]*font-medium' || why="${why:+$why; }the tab is not current on /catalogs/"
  ! dq "$m" | grep -qE '<a title href=/v1.0/docs/ class=[^>]*font-medium' || why="${why:+$why; }Docs is current on a member"
  ! grep -q 'opm-version-label' "$m" || why="${why:+$why; }a member shows the site version label"
  [ ! -e "$OUT/$name/site/public/latest/catalogs" ] || why="${why:+$why; }/latest/catalogs/ stubs"
  if [ -z "$why" ]; then ok "catalogs/tab" "Docs, Reference, Catalogs, Enhancements in that order; Catalogs current on every catalog page; no version label, no /latest/ stub"
  else bad "catalogs/tab" "$why"; fi

  why=""
  r=$(dq "$m")
  for want in 'href=/catalogs/opm/4.4/resources/volumes/>Volumes' 'href=/catalogs/opm/4.4/#contract-levels>contract levels' \
    'href=/v1.0/docs/concepts/>what enforces a rule' \
    'href=https://github.com/open-platform-model/catalog_opm/blob/dbefd8645e236dd07060772eaa5857c926b0b44f/opm/traits/v1alpha2/backup.cue' \
    'class=hextra-badge opm-type-badge' '<span>opm catalog 4.4</span>'; do
    printf '%s' "$r" | grep -qF -- "$want" || why="${why:+$why; }missing: $want"
  done
  ! grep -q 'Edit this page' "$m" || why="${why:+$why; }a member has an edit link"
  nav=$OUT/$name/site/.check/catalogs/nav-order-catalogs-4.4.txt
  [ "$(grep -c '^/catalogs/opm/' "$nav")" -gt 0 ] && ! grep -qE '^/catalogs/opm/(4\.5|edge)/' "$nav" || why="${why:+$why; }4.4's sidebar holds another segment: $nav"
  [ "$(line_of /catalogs/opm/4.4/blueprints/ "$nav")" -lt "$(line_of /catalogs/opm/4.4/resources/ "$nav")" ] &&
    [ "$(line_of /catalogs/opm/4.4/resources/ "$nav")" -lt "$(line_of /catalogs/opm/4.4/traits/ "$nav")" ] || why="${why:+$why; }4.4's kinds are not in weight order"
  grep -qF '](https://opmodel.dev/catalogs/opm/4.4/resources/volumes/)' "$K/opm/4.4/traits/backup/index.md" || why="${why:+$why; }the .md output does not link absolute"
  if [ -z "$why" ]; then ok "catalogs/content" "own-segment and /docs/ links resolve; View source at the bundle commit, no edit link; type badge; footer names catalog and segment; the sidebar is the segment's, kinds in weight order"
  else bad "catalogs/content" "$why"; fi

  # The switch: newest minor first, edge last; the same page where the
  # segment has it, else the nearest parent, else the landing.
  items() { dq "$1" | grep -oE 'role=menuitem href=[^ >]+[^>]*data-segment=[^ >]+' | sed -E 's#role=menuitem href=([^ >]+).*data-segment=([^ >]+)#\2=\1#' | tr '\n' ' '; }
  why=""
  got=$(items "$K/opm/4.4/traits/backup-v1alpha1/index.html")
  [ "$got" = "4.5=/catalogs/opm/4.5/traits/ 4.4=/catalogs/opm/4.4/traits/backup-v1alpha1/ edge=/catalogs/opm/edge/traits/ " ] || why="4.4 backup-v1alpha1: $got"
  got=$(items "$K/opm/4.5/traits/expose/index.html")
  [ "$got" = "4.5=/catalogs/opm/4.5/traits/expose/ 4.4=/catalogs/opm/4.4/traits/ edge=/catalogs/opm/edge/traits/expose/ " ] || why="${why:+$why; }4.5 expose: $got"
  got=$(items "$K/opm/edge/policies/retention/index.html")
  [ "$got" = "4.5=/catalogs/opm/4.5/ 4.4=/catalogs/opm/4.4/ edge=/catalogs/opm/edge/policies/retention/ " ] || why="${why:+$why; }edge retention: $got"
  r=$(dq "$K/opm/4.4/traits/backup-v1alpha1/index.html")
  printf '%s' "$r" | grep -qF 'aria-label=Catalog version: opm 4.4' || why="${why:+$why; }the button does not name opm 4.4"
  printf '%s' "$r" | grep -qE 'data-segment=4.5 class=opm-version-item[^>]*><span>4.5</span><span class=opm-version-tag>latest</span><span class=opm-version-hint>parent page</span>' || why="${why:+$why; }4.5 is not marked latest and parent page"
  dq "$K/opm/edge/index.html" | grep -qF '<span>main (unreleased)</span>' || why="${why:+$why; }edge is not labelled main (unreleased)"
  if [ -z "$why" ]; then ok "catalogs/switch" "4.5, 4.4, main (unreleased) in that order; same page, else the nearest parent (traits/), else the landing; newest marked latest"
  else bad "catalogs/switch" "$why"; fi

  # Indexing: only the newest minor of each major is indexed, in llms.txt
  # and in the sitemap (with the manifest's lastmod); 4.4 and edge are not.
  why=""
  for f in "$K/index.html" "$K/opm/4.5/index.html" "$K/opm/4.5/traits/backup/index.html"; do
    ! dq "$f" | grep -qF 'name=robots content=noindex' || why="${why:+$why; }${f#"$K"/} has noindex"
  done
  for f in "$K/opm/4.4/index.html" "$K/opm/4.4/traits/backup/index.html" "$K/opm/edge/index.html" "$K/opm/edge/traits/expose/index.html"; do
    dq "$f" | grep -qF 'name=robots content=noindex>' || why="${why:+$why; }${f#"$K"/} has no noindex"
  done
  grep -qF '](https://opmodel.dev/catalogs/opm/4.5/traits/backup/)' "$P/llms.txt" || why="${why:+$why; }llms.txt lacks 4.5 backup"
  ! grep -qE 'catalogs/opm/(4\.4|edge)/' "$P/llms.txt" || why="${why:+$why; }llms.txt lists 4.4 or edge"
  tr -d '\n ' < "$P/sitemap.xml" | grep -qF '<loc>https://opmodel.dev/catalogs/opm/4.5/traits/backup/</loc><lastmod>2026-09-28T08:30:00' || why="${why:+$why; }the sitemap lacks 4.5 backup with its lastmod"
  tr -d '\n ' < "$P/sitemap.xml" | grep -qF '<loc>https://opmodel.dev/catalogs/</loc><lastmod>2026-09-28T08:30:00' || why="${why:+$why; }the sitemap lacks /catalogs/ with 4.5's lastmod (not edge's)"
  [ "$(grep -n '^## ' "$P/llms.txt" | sed 's/^[0-9]*:## //' | tr '\n' '|')" = "Documentation|Catalogs|" ] || why="${why:+$why; }llms.txt does not list Documentation, then Catalogs"
  ! grep -qE 'catalogs/opm/(4\.4|edge)/' "$P/sitemap.xml" || why="${why:+$why; }the sitemap lists 4.4 or edge"
  if [ -z "$why" ]; then ok "catalogs/indexing" "/catalogs/ and 4.5 indexed, in llms.txt after the docs and in the sitemap (manifest lastmod, edge's never); 4.4 and edge noindex and in neither"
  else bad "catalogs/indexing" "$why"; fi

  # Aliases: _redirects lines and meta-refresh stubs to the newest minor;
  # none to edge.
  R=$OUT/$name/site/public
  why=""
  for l in '/catalogs/opm/ /catalogs/opm/4.5/ 302' '/catalogs/opm/4/ /catalogs/opm/4.5/ 302' '/catalogs/opm/4/* /catalogs/opm/4.5/:splat 302'; do
    grep -qxF "$l" "$R/_redirects" || why="${why:+$why; }_redirects lacks: $l"
  done
  ! grep -q edge "$R/_redirects" || why="${why:+$why; }_redirects names edge"
  [ "$(sed -n 2p "$R/_redirects")" = '/latest/* /v1.0/:splat 302' ] || why="${why:+$why; }the /latest/ line moved"
  [ "$(refresh_of "$K/opm/index.html")" = /catalogs/opm/4.5/ ] || why="${why:+$why; }/catalogs/opm/ stub"
  [ "$(refresh_of "$K/opm/4/index.html")" = /catalogs/opm/4.5/ ] || why="${why:+$why; }/catalogs/opm/4/ stub"
  [ "$(refresh_of "$K/opm/4/traits/backup/index.html")" = /catalogs/opm/4.5/traits/backup/ ] || why="${why:+$why; }/catalogs/opm/4/traits/backup/ stub"
  grep -qF 'content="noindex"' "$K/opm/4/traits/backup/index.html" || why="${why:+$why; }a stub without noindex"
  [ ! -e "$K/opm/4/policies" ] && [ ! -e "$K/opm/4/traits/backup-v1alpha1" ] || why="${why:+$why; }a stub for a page the newest minor lacks"
  if [ -z "$why" ]; then ok "catalogs/aliases" "/catalogs/opm/ and /catalogs/opm/4/... go to 4.5 as _redirects lines and noindex stubs; nothing goes to edge"
  else bad "catalogs/aliases" "$why"; fi

  # The picker: /catalogs/ shows one card per catalog in catalogs.json, its
  # title linking the newest release (edge with no release) and its main
  # link edge; the sidebar lists the same links; the body is the cards, not
  # the Markdown list, which only the page's index.md carries.
  why=""
  r=$(dq "$K/index.html")
  cards=$(printf '%s' "$r" | grep -oE 'class=opm-catpick-link href=[^ >]*' | sed 's/.*href=//' | tr '\n' ' ')
  want=$(jq -r '[.catalogs[] | "\(.root)\(if .newest != "" then .newest else "edge" end)/"] | join(" ") + " "' "$OUT/$name/site/data/opm/catalogs.json")
  [ -n "$cards" ] && [ "$cards" = "$want" ] || why="card links \"$cards\", want \"$want\""
  side=$(printf '%s' "$r" | grep -oE 'class=opm-sb-link href=/catalogs/[^ >]*' | sed 's/.*href=//' | tr '\n' ' ')
  [ "$side" = "$want" ] || why="${why:+$why; }sidebar catalog links \"$side\", want \"$want\""
  printf '%s' "$r" | grep -qF '<a class=opm-sb-link href=/catalogs/opm/4.5/><span>opm catalog</span></a>' || why="${why:+$why; }no sidebar entry titled opm catalog"
  printf '%s' "$r" | grep -qF '<a class=opm-catpick-edge href=/catalogs/opm/edge/>main (unreleased)<span class=opm-sr-only> of the opm catalog</span></a>' || why="${why:+$why; }the opm card does not link main"
  printf '%s' "$r" | grep -qF 'Newest release 4.5.0<svg' || why="${why:+$why; }the opm card does not name release 4.5.0"
  for k in '<span class=opm-catpick-count>1</span> Blueprints' '<span class=opm-catpick-count>1</span> Resources' '<span class=opm-catpick-count>2</span> Traits'; do
    printf '%s' "$r" | grep -qF "$k" || why="${why:+$why; }the opm card lacks: $k"
  done
  printf '%s' "$r" | grep -qF '<code>open-platform-model/catalog_opm</code>' || why="${why:+$why; }the opm card does not name its repository"
  printf '%s' "$r" | grep -qF 'Pick a catalog to read the reference of its newest release.' || why="${why:+$why; }no one-sentence lead"
  ! printf '%s' "$r" | grep -qE 'Each catalog documents|<li><a href=/catalogs/opm/4.5/>opm' || why="${why:+$why; }the Markdown list or the old prose renders in HTML"
  grep -qF -e '- [opm catalog](https://opmodel.dev/catalogs/opm/): newest release 4.5.0 ([main, unreleased](https://opmodel.dev/catalogs/opm/edge/))' "$K/index.md" ||
    why="${why:+$why; }index.md lacks the opm line with both links"
  if [ -z "$why" ]; then ok "catalogs/picker" "/catalogs/ shows a card per catalog linking its newest release and main, with its kinds, release and repository; the sidebar lists the same links; index.md keeps the list"
  else bad "catalogs/picker" "$why"; fi

  # Search: each segment has its own Pagefind bundle, and a catalog page's
  # adapter loads its segment's.
  why=""
  for sg in 4.4 4.5 edge; do
    [ -f "$K/opm/$sg/pagefind/pagefind.js" ] || why="${why:+$why; }no Pagefind bundle in $sg"
    a=$(find "$R" -maxdepth 1 -name "catalogs-opm-$sg.*.pagefind.*js" | head -n 1)
    grep -qF "catalogs/opm/$sg/pagefind/" "$a" 2>/dev/null || why="${why:+$why; }$sg's search adapter does not load its bundle"
  done
  if [ -z "$why" ]; then ok "catalogs/search" "4.4, 4.5 and edge each have a Pagefind bundle, and their pages' search loads it"
  else bad "catalogs/search" "$why"; fi

  # Docs pages link the tab through the bare root and the major alias; the
  # site writes the newest 4.x minor's URL, and the .md output the alias.
  why=""
  r=$(dq "$P/docs/concepts/catalog-links/index.html")
  for want in 'href=/catalogs/opm/4.5/>opm catalog' 'href=/catalogs/opm/4.5/>newest 4.x' 'href=/catalogs/opm/4.5/traits/backup/#spec>the backup trait'; do
    printf '%s' "$r" | grep -qF -- "$want" || why="${why:+$why; }missing: $want"
  done
  grep -qF '](https://opmodel.dev/catalogs/opm/4/traits/backup/#spec)' "$P/docs/concepts/catalog-links.md" || why="${why:+$why; }the .md output does not link the absolute alias"
  if [ -z "$why" ]; then ok "catalogs/docs-links" "/catalogs/opm/ and /catalogs/opm/4/... resolve to /catalogs/opm/4.5/..., fragment kept; the .md output keeps the alias, absolute"
  else bad "catalogs/docs-links" "$why"; fi

  st=$OUT/$name/site/public/build-stamp.json
  got=$(jq -r '.sections.catalogs | "\(.from) \(.frozen) \(.lock | test("^sha256:[0-9a-f]{64}$")) \([.bundles[] | "\(.project)/\(.segment)/\(.version)/\(.local)"] | join(","))"' "$st" 2>/dev/null)
  hd=sha256:$(sha256sum "$BUNDLES/catalog-opm/history.json" | cut -c1-64)
  if [ "$got" = "bundles false true catalog-opm/4.5/4.5.0/true,catalog-opm/4.4/4.4.5/true,catalog-opm/edge/edge/true" ] &&
     [ "$(jq -r '.sections.catalogs.history | map("\(.project) \(.digest)") | join(",")' "$st")" = "catalog-opm $hd" ] &&
     [ "$(jq -r '.sections.enhancements | "\(.ref) \(.sha) \(.local)"' "$st")" = "edge 590eb85c71e4e17d287c3d6ced8544ccc4bbde92 true" ]; then
    ok "catalogs/stamp" "build-stamp.json's sections.catalogs records from, not frozen, the lock digest, every bundle (local) and the history digest; sections.enhancements names the section bundle (edge, its commit, local)"
  else bad "catalogs/stamp" "sections.catalogs is \"$got\"" "$st"; fi
fi

# ---------------------------------------------------------------------------
# The Roadmap (site/roadmap/roadmap.yaml, here tests/fixtures/roadmap.yaml):
# one page at /roadmap/, outside every version, that joins the words of the
# file with the status and steps of the Enhancements section's data. Built with
# two versions, so that a page of each has the tab. A card is found by
# data-item=<its id>; everything else is read as a reader reads it. How the
# page looks is tests/browser/roadmap.py's.
name=roadmap
copy_site "$name"
add_version "$OUT/$name/site/.bundles" v0.9
printf '\n[version "v0.9"]\n\tlabel = v0.9\n\tweight = 2\n' >> "$OUT/$name/site/versions.conf"
build "$name"; rc=$?
if [ $rc -eq 0 ]; then ok "$name" "the site builds with a roadmap, in two versions"; else bad "$name" "the build with a roadmap failed (exit $rc)" "$OUT/$name/log"; fi

# tabs_of FILE: the links of the navbar's tabs, in order, on one line.
tabs_of() { dq "$1" | tr '\n' ' ' | sed 's#</nav>.*##' | grep -oE '<a title href=[^ >]+' | sed 's/.*href=//' | tr '\n' ' '; }
# main_of FILE: the page without its navbar, sidebar and footer, on one line.
main_of() { dq "$1" | tr '\n' ' ' | sed 's#.*<main#<main#; s#</main>.*##'; }
# card_of ID: the card of the main on stdin, up to the next card or details.
card_of() { sed 's/<[^<>]*data-item=/\n&/g; s/data-details=/\n&/g' | awk -v id="$1" 'match($0, /^<[^<>]*data-item=[^ >]+/) { t = substr($0, 1, RLENGTH); sub(/.*data-item=/, "", t); if (t == id) print }'; }
# details_of ID: the details of a card, up to the next details, card, cell, row or key.
details_of() { sed 's/data-details=/\n&/g; s/<[^<>]*data-item=/\n&/g; s/<div[^<>]* role=\(cell\|row\)[ >]/\n&/g; s/<ul[^<>]*opm-rm-key/\n&/g; s/<p[^<>]*opm-rm-foot/\n&/g' | awk -v id="$1" 'match($0, /^data-details=[^ >]+/) { t = substr($0, 1, RLENGTH); sub(/data-details=/, "", t); if (t == id) print "<" $0 }'; }
# card_words ID: its words, without the empty cells and the row after it.
card_words() { card_of "$1" | words_of | sed 's/ Nothing yet .*//; s/ Nothing planned .*//; s/ Trust the fixture .*//'; }
# late_cards LOG: the cards that the build warned about, sorted, on one line. A
# warning is a line that GitHub shows on the run's summary: ::warning:: must
# open it. One that names no card stands as it is.
late_cards() { grep -E '^::warning( [^:]*)?::' "$1" | sed 's/.*card "\([^"]*\)".*/\1/' | sort | tr '\n' ' '; }

if [ $rc -eq 0 ]; then
  R=$OUT/$name/site/public
  why=""
  [ -f "$R/roadmap/index.html" ] || why="no page at /roadmap/"
  for f in v1.0/roadmap v0.9/roadmap latest/roadmap; do [ ! -e "$R/$f" ] || why="${why:+$why; }a copy at /$f/"; done
  [ ! -e "$R/roadmap/index.md" ] || why="${why:+$why; }a Markdown copy, which the page does not offer"
  ! grep -q 'hextra-page-context-menu' "$R/roadmap/index.html" || why="${why:+$why; }the Copy page button"
  ! grep -qE 'opm-version-label|opm-version-toggle' "$R/roadmap/index.html" || why="${why:+$why; }the page shows a site version"
  if [ -z "$why" ]; then ok "roadmap/page" "one page at /roadmap/, none under a version or /latest/, with no version label and no Copy page"
  else bad "roadmap/page" "$why"; fi

  # Every page that has the menu, the 404 pages and the roadmap itself included.
  why=""; n=0
  for f in $(find "$R" -name '*.html' ! -path '*/pagefind/*' -exec grep -l 'hextra-nav-container' {} + | sort); do
    n=$((n + 1))
    case "$(tabs_of "$f")" in *" /enhancements/ /roadmap/ ") ;; *) [ ${#why} -gt 300 ] || why="${why:+$why; }${f#"$R"} has the tabs $(tabs_of "$f")" ;; esac
  done
  for f in v1.0/docs/index.html v0.9/docs/index.html; do
    dq "$R/$f" | grep -qF '<a class=opm-sb-link href=/roadmap/><span>Roadmap' || why="${why:+$why; }the phone menu of /$f lacks it"
  done
  dq "$R/v0.9/docs/index.html" | grep -qE '<a title href=/roadmap/ class=[^>]*>[^/]*<span[^>]*>Roadmap</span>' || why="${why:+$why; }the tab does not read Roadmap"
  [ "$n" -gt 100 ] || why="${why:+$why; }only $n pages with a menu were found"
  if [ -z "$why" ]; then ok "roadmap/tab" "all $n pages of both versions and of the sections have the tab Roadmap right after Enhancements, last of the tabs; the phone menu has it"
  else bad "roadmap/tab" "$why"; fi

  why=""
  dq "$R/roadmap/index.html" | grep -qE '<a title href=/roadmap/ class=[^>]*font-medium' || why="the tab is not current on its page"
  for t in /v1.0/docs/ /catalogs/ /enhancements/; do
    ! dq "$R/roadmap/index.html" | grep -qE "<a title href=$t class=[^>]*font-medium" || why="${why:+$why; }$t is current on the roadmap"
  done
  if [ -z "$why" ]; then ok "roadmap/tab-current" "Roadmap is the one current tab on its page"; else bad "roadmap/tab-current" "$why"; fi

  m=$(main_of "$R/roadmap/index.html"); w=$(printf '%s\n' "$m" | words_of)
  why=""
  for t in 'The fixture is stable, and 1.x is still growing.' 'Fixture 1.0 came out on 21 December 2026. The next work rounds off 1.x.' \
    'Works in the fixture 1.0 to 1.2' 'Next in fixture 1.x nothing breaks' 'Fixture 2.0 a new major' 'After fixture 2.0 ideas'; do
    printf '%s\n' "$w" | grep -qF -- "$t" || why="${why:+$why; }it does not say \"$t\""
  done
  printf '%s\n' "$w" | grep -q 'The fixture is stable.*Works in the fixture.*Next in fixture 1.x.*Fixture 2.0.*After fixture 2.0.*Describe a fixture' || why="${why:+$why; }the summary, the stages and the table are not in that order"
  if [ -z "$why" ]; then ok "roadmap/summary" "the summary, then the four stages with their second line, in the order of the file"; else bad "roadmap/summary" "$why"; fi

  # The table, row by row and stage by stage: each cell holds its cards, in
  # the order of the file, or says that there is nothing.
  got=$(printf '%s\n' "$m" | sed -E 's/<[^<>]*data-item=([^ >]+)[^<>]*>/\n[\1]\n/g' | sed 's/<[^>]*>/\n/g' |
    sed -E 's/^ +| +$//g' | grep -xE '\[[a-z0-9-]+\]|Nothing yet|Nothing planned|Describe a fixture|Run a fixture|Build a fixture platform|Trust the fixture' | tr '\n' '|')
  want='Describe a fixture|[released-plain]|[drafted]|Nothing planned|[turned-down]|Run a fixture|[released-with-design]|[drafted-legacy]|[tracked]|[undesigned-v2]|Nothing planned|Build a fixture platform|Nothing yet|[undesigned]|[agreed]|[agreed-again]|[dream]|[tracked-draft]|Trust the fixture|Nothing yet|Nothing planned|Nothing planned|Nothing planned|'
  if [ "$got" = "$want" ]; then ok "roadmap/table" "four rows of four stages: every card once in its cell, two in one cell in the order of the file, and an empty cell says so"
  else bad "roadmap/table" "the table reads: ${got:-nothing}"; fi

  why=""
  for t in 'Idea no design yet' 'Draft being designed' 'Accepted agreed, and ready to build' 'Delivered built' 'Released in a version you can install'; do
    printf '%s\n' "$w" | grep -qF -- "$t" || why="${why:+$why; }it does not say \"$t\""
  done
  if [ -z "$why" ]; then ok "roadmap/key" "the key names the five words of a card and what each means"; else bad "roadmap/key" "$why"; fi

  # Each card: its title, its word, its steps, its button to an enhancement or to
  # an issue. "-" is none.
  why=""; ISSUES=https://github.com/open-platform-model/.github/issues
  while IFS='|' read -r id title word steps enh issue; do
    c=$(printf '%s\n' "$m" | card_of "$id"); cw=$(printf '%s\n' "$m" | card_words "$id")
    [ -n "$c" ] || { why="${why:+$why; }no card $id"; continue; }
    printf '%s\n' "$cw" | sed 's/&#34;//g; s/&quot;//g' | grep -qF -- "$(printf '%s' "$title" | tr -d '"')" || why="${why:+$why; }$id lacks its title"
    printf '%s\n' "$cw" | grep -qE -- "(^| )$word( |\$)" || why="${why:+$why; }$id does not say $word"
    for o in Draft Accepted Rejected Idea 'No design yet' 'Released in'; do
      case "$word" in "$o"*) ;; *) ! printf '%s\n' "$cw" | grep -qF -- "$o" || why="${why:+$why; }$id says $o" ;; esac
    done
    if [ "$steps" = - ]; then ! printf '%s\n' "$cw" | grep -qE '[0-9]+ of [0-9]+' || why="${why:+$why; }$id counts steps"
    else printf '%s\n' "$cw" | grep -qF -- "$steps" || why="${why:+$why; }$id does not say $steps"; fi
    if [ "$enh" = - ]; then ! printf '%s\n' "$c" | grep -qE 'href=/enhancements/|Enhancement [0-9]' || why="${why:+$why; }$id has a button"
    else
      printf '%s\n' "$c" | grep -qE "<a [^>]*href=/enhancements/$enh/[ >]" && printf '%s\n' "$cw" | grep -qF "Enhancement $enh" || why="${why:+$why; }$id has no button to Enhancement $enh"
      [ "$(printf '%s\n' "$c" | grep -oE 'href=/enhancements/[^ >]*' | sort -u)" = "href=/enhancements/$enh/" ] || why="${why:+$why; }$id links another enhancement"
    fi
    if [ "$issue" = - ]; then ! printf '%s\n' "$c" | grep -qE 'href=[^ >]*/issues/|Issue [0-9]' || why="${why:+$why; }$id has a button to an issue"
    else
      printf '%s\n' "$cw" | grep -qE "(^| )Issue $issue( |\$)" || why="${why:+$why; }$id has no button Issue $issue"
      [ "$(printf '%s\n' "$c" | grep -oE '<a [^>]*href=[^ >]+' | sed 's/.*href=//')" = "$ISSUES/$issue" ] || why="${why:+$why; }the one link of $id does not lead to issue $issue"
    fi
  done <<'CARDS'
released-plain|Describe a fixture once|Released in 1.0|-|-|-
released-with-design|Deploy a fixture by hand|Released in 1.2|2 of 2 steps|0040|-
drafted|Keep <keys> & "passwords" apart|Draft|1 of 4 steps|0042|-
drafted-legacy|Move a running fixture|Draft|-|0001|-
agreed|Upgrade one app at a time|Accepted|2 of 5 steps|0026|-
agreed-again|Generate the platform|Accepted|2 of 5 steps|0026|-
turned-down|Describe a fixture by voice|Rejected|-|0041|-
undesigned|Swap a fixture provider|No design yet|-|-|-
undesigned-v2|Roll a fixture back|No design yet|-|-|-
dream|Publish a whole fixture|Idea|-|-|-
tracked|Bring a fixture back|Accepted|-|-|57
tracked-draft|Pause a whole fixture|Draft|-|-|62
CARDS
  if [ -z "$why" ]; then ok "roadmap/cards" "a card shows the status, the steps and the button of its enhancement, or the status and the button of its issue; Released in and the version under the first stage; Idea or No design yet, and no button, without either"
  else bad "roadmap/cards" "$why"; fi

  # The details of each card, which wait closed in the page: an element with
  # data-details=<id of the card>. "+" is what they say, "~" a pattern of it,
  # "-" what they do not say,
  # "=" the only pages they link to, or nothing. How they open is tests/browser/roadmap_details.py's.
  why=""; id=""
  n=$(printf '%s\n' "$m" | grep -oE 'data-details=[^ >]+' | sort -u | wc -l); all=$(printf '%s\n' "$m" | grep -oE 'data-details=[^ >]+' | wc -l)
  [ "$n" -eq 12 ] && [ "$all" -eq 12 ] || why="$all details for $n cards, want one for each of the 12"
  while IFS= read -r line; do
    case "$line" in
      '['*) id=$(printf '%s' "$line" | tr -d '[]'); c=$(printf '%s\n' "$m" | details_of "$id"); cw=$(printf '%s\n' "$c" | words_of | sed 's/&#34;//g; s/&quot;//g; s/&#39;/'"'"'/g')
        [ -n "$c" ] || why="${why:+$why; }no details of $id" ;;
      *) [ -n "$c" ] || continue
        t=$(printf '%s' "${line#??}" | tr -d '"')
        case "$line" in
          '+ '*) printf '%s\n' "$cw" | grep -qF -- "$t" || why="${why:+$why; }$id does not say \"$t\"" ;;
          '~ '*) printf '%s\n' "$cw" | grep -qE -- "$t" || why="${why:+$why; }$id says nothing like \"$t\"" ;;
          '- '*) ! printf '%s\n' "$cw" | grep -qF -- "$t" || why="${why:+$why; }$id says \"$t\"" ;;
          '= '*) got=$(printf '%s\n' "$c" | grep -oE '<a [^>]*href=[^ >]+' | sed 's/.*href=//' | sort -u | tr '\n' ' '); got=${got% }; [ "${got:-nothing}" = "$t" ] || why="${why:+$why; }$id links ${got:-nothing}, want $t" ;;
        esac ;;
    esac
  done <<'DETAILS'
[released-plain]
+ Describe a fixture once
+ Released in 1.0
+ It is part of what the fixture is.
+ 21 December 2026
+ What a fixture is
- It is done when
- Good to know
- Enhancement 0
= /v1.0/docs/concepts/fixture-concept/
[released-with-design]
+ Deploy a fixture by hand
+ Released in 1.2
+ It came out with a design.
+ 24 December 2026
+ Fixture Delivered Delivered 2 of 2 steps
= /enhancements/0040/
[drafted]
+ Keep <keys> & "passwords" apart
+ Draft
+ Mark a setting as secret once.
+ Good to know The old way goes in 2.0.
+ Fixture No Specs Draft 1 of 4 steps
- It is done when
- Released in
= /enhancements/0042/
[drafted-legacy]
+ Move a running fixture
+ Draft
+ Its enhancement counts no steps.
+ Fixture Live Entry
- 0 of 0
= /enhancements/0001/
[agreed]
+ Upgrade one app at a time
+ Accepted
+ Each app uses the version that its author tested.
+ Today A change renders every app again.
+ It is done when Two apps use two versions side by side.
+ Module-Dictated Catalog Versions and the Generated Platform
+ 2 of 5 steps
- Good to know
- Released in
= /enhancements/0026/
[agreed-again]
+ Generate the platform
+ Accepted
+ A second card of the same enhancement.
- It is done when
- A change renders every app again.
= /enhancements/0026/
[turned-down]
+ Describe a fixture by voice
+ Rejected
+ Its enhancement was rejected.
+ Fixture Rejected
- 0 of 0
= /enhancements/0041/
[undesigned]
+ Swap a fixture provider
+ No design yet
+ Nobody has designed it yet.
- Enhancement 0
= nothing
[undesigned-v2]
+ Roll a fixture back
+ No design yet
+ Nobody has designed this one either.
- Enhancement 0
= nothing
[dream]
+ Publish a whole fixture
+ Idea
+ Define it once and build others on it.
- No design yet
- It is done when
- Enhancement 0
= nothing
[tracked]
+ Bring a fixture back
+ Accepted
+ Its design is agreed in an issue.
+ Today Nobody can bring one back.
+ It is done when One command brings it back.
~ The issue [A-Z][^<>]*[a-z]\. Open issue 57( |$)
+ The issue The design is agreed.
- No design yet
- The enhancement
- There is none yet
= https://github.com/open-platform-model/.github/issues/57
[tracked-draft]
+ Pause a whole fixture
+ Draft
+ Somebody is designing it in an issue.
~ The issue [A-Z][^<>]*[a-z]\. Open issue 62( |$)
+ The issue It is being designed.
- Idea
- The enhancement
- There is none yet
- It is done when
= https://github.com/open-platform-model/.github/issues/62
DETAILS
  if [ -z "$why" ]; then ok "roadmap/details" "each card has its details: what it brings, how it is today, when it is done, the day of a release, its enhancement with title, status, steps and button, or its issue with a sentence and a button, its page to read more, and no heading over nothing"
  else bad "roadmap/details" "$why"; fi

  # What stands around the table: each stage above it leads to a cell of its
  # column, one of them is the current one, the bars are as long as the steps
  # say, the last sentence stands, and the footer names the enhancements.
  why=""
  for s in 'today:Works in the fixture' 'v1:Next in fixture 1.x' 'v2:Fixture 2.0' 'later:After fixture 2.0'; do
    printf '%s\n' "$m" | grep -qE "<a href=\"?#stage-${s%%:*}\"?[ >]" || why="${why:+$why; }no link to the stage ${s%%:*}"
    printf '%s\n' "$m" | grep -oE '<div role=cell[^>]*>' | grep "id=stage-${s%%:*}>" | grep -qF "data-stage=${s#*:} id=" || why="${why:+$why; }the link of the stage ${s%%:*} leads to no cell of it"
  done
  [ "$(printf '%s\n' "$m" | grep -oE '<a href="?#stage-[^>]*data-state=now' | grep -c 'stage-v1')" = 1 ] || why="${why:+$why; }the current stage is not the second"
  for s in drafted:25 agreed:40 released-with-design:100; do
    printf '%s\n' "$m" | card_of "${s%%:*}" | grep -qE "style=\"?width:${s#*:}%" || why="${why:+$why; }the bar of ${s%%:*} is not ${s#*:}% long"
  done
  printf '%s\n' "$w" | grep -qF 'The order is a plan and not a promise, so there are no dates ahead.' || why="${why:+$why; }the last sentence is missing"
  dq "$R/roadmap/index.html" | tr '\n' ' ' | sed 's/.*opm-build-stamp//' | words_of | grep -q 'Roadmap from enhancements' || why="${why:+$why; }the footer does not name the enhancements"
  if [ -z "$why" ]; then ok "roadmap/around" "the stages lead into the table, the bars fit the steps, the last sentence and the footer stand"; else bad "roadmap/around" "$why"; fi

  # turned-down is the one card of the fixture whose enhancement is closed
  # under a later stage. released-with-design is delivered where it belongs.
  got=$(late_cards "$OUT/$name/log")
  if [ "$got" = "turned-down " ]; then ok "roadmap/late" "the build goes on and warns once, of the one card whose enhancement was rejected"
  else bad "roadmap/late" "the build warned of: ${got:-nothing}, want turned-down"; fi
fi

# A card is late when its enhancement is delivered or closed and it still stands
# under a later stage. The build says so, once for each card, and goes on. A
# card under the first stage is never late, whatever became of its enhancement.
name=roadmap-late
copy_site "$name"
d=$OUT/$name/site/.bundles/enhancements/edge/data/enhancements.json
jq '{"0026": "delivered", "0042": "delivered", "0001": "superseded", "0041": "withdrawn", "0040": "superseded"} as $to
  | .entries |= map(.status = ($to[.id] // .status))' "$d" > "$d.tmp" && mv "$d.tmp" "$d"
build "$name"; rc=$?
got=$(late_cards "$OUT/$name/log"); want='agreed agreed-again drafted drafted-legacy turned-down '
if [ $rc -ne 0 ]; then bad "$name" "a late card stopped the build (exit $rc)" "$OUT/$name/log"
elif [ ! -f "$OUT/$name/site/public/roadmap/index.html" ]; then bad "$name" "no page at /roadmap/"
elif [ "$got" = "$want" ]; then ok "$name" "the build ends well and warns once of each card under a later stage whose enhancement is delivered, superseded or withdrawn, two cards of one enhancement included, and of none under the first"
else bad "$name" "the build warned of: ${got:-nothing}, want $want"; fi

# The status is read, never written down: with other data the same file gives
# another card.
name=roadmap-status-moves
copy_site "$name"
for d in "$OUT/$name/site/.bundles/enhancements/edge/data/enhancements.json"; do
  jq '(.entries[] | select(.id == "0042")) |= (.status = "accepted" | .progress = {done: 3, total: 4})
    | (.entries[] | select(.id == "0041")).status = "draft"' "$d" > "$d.tmp" && mv "$d.tmp" "$d"
done
build "$name"; rc=$?
if [ $rc -ne 0 ]; then bad "$name" "the build failed (exit $rc)" "$OUT/$name/log"
else
  cw=$(main_of "$OUT/$name/site/public/roadmap/index.html" | card_words drafted)
  if printf '%s\n' "$cw" | grep -q 'Accepted.*3 of 4 steps' && ! printf '%s\n' "$cw" | grep -q 'Draft'; then ok "$name" "a card follows the enhancements data to Accepted, 3 of 4 steps, with the roadmap file untouched"
  else bad "$name" "the card of 0042 reads: ${cw:-nothing}"; fi
  # Here 0041 is a draft again, so no card is late.
  got=$(late_cards "$OUT/$name/log")
  if [ -z "$got" ]; then ok "$name/not-late" "no warning while every card's enhancement is a draft, accepted, or delivered under the first stage"
  else bad "$name/not-late" "the build warned of: $got"; fi
fi

# Without the Enhancements section the statuses are missing, so there is no
# page and no tab that would lead to nothing.
name=roadmap-no-enhancements
copy_site "$name"
SITE=$OUT/$name/site BP=$BP sh "$TESTS/checks/roadmap-without-section/setup.sh"
build "$name"; rc=$?
if [ $rc -ne 0 ]; then bad "$name" "the build without the section failed (exit $rc)" "$OUT/$name/log"
elif [ -e "$OUT/$name/site/public/roadmap" ] || [ -n "$(find "$OUT/$name/site/public" -name '*.html' -exec grep -lE 'href="?/roadmap/' {} +)" ]; then bad "$name" "a roadmap page, or a link to one"
else ok "$name" "a build without the Enhancements section has no roadmap page and no tab"; fi

# ---------------------------------------------------------------------------
# The adapter's history data (params.catalog.history), read from the built
# pages through a page-end hook the case lays over its site copy (base64, so
# the minifier and HTML escaping leave the JSON alone): a member page with
# its C13 history, lineage, pages by apiVersion and the version it replaced; a
# kind index with the timeline of its kind. Then a history.json the lock does not
# record (an older pull's) is ignored: no history anywhere.
# hist_of CASE URLPATH: the page's params.catalog.history as JSON.
hist_of() { sed -n 's#.*<pre hidden id=opm-history-dump>\([^<]*\)</pre>.*#\1#p' "$OUT/$1/site/public$2index.html" | base64 -d 2>/dev/null; }
dump_hook() {
  mkdir -p "$OUT/$1/site/layouts/_partials/custom"
  printf '%s\n' '{{ with .Params.catalog }}<pre hidden id=opm-history-dump>{{ .history | base64Encode }}</pre>{{ end }}' \
    > "$OUT/$1/site/layouts/_partials/custom/page-end.html"
}
name=catalogs/history-params
copy_site "$name"; dump_hook "$name"
build "$name"; rc=$?
if [ $rc -ne 0 ]; then bad "$name" "the build with history.json failed (exit $rc)" "$OUT/$name/log"
else
  why=""
  got=$(hist_of "$name" /catalogs/opm/4.4/traits/backup-v1alpha1/ | jq -c '[.floor, .mode, .fqn, .member.first, .member.firstIsFloor, .member.in, .lineage, .pages, .older, .timeline]' 2>&1)
  want='["4.4","","opmodel.dev/catalogs/opm/traits/backup@v1alpha1","4.4",true,["4.4"],["v1alpha2","v1alpha1"],{"v1alpha1":"traits/backup-v1alpha1","v1alpha2":"traits/backup"},false,[]]'
  [ "$got" = "$want" ] || why="4.4 backup-v1alpha1: $got"
  got=$(hist_of "$name" /catalogs/opm/edge/traits/backup/ | jq -c '[.mode, (.member.changes | keys), (.member.changes.edge | map(.op + " " + .path))]' 2>&1)
  [ "$got" = '["paths",["4.5","edge"],["presence schedule","presence keep","presence target","presence volumes","added compress"]]' ] || why="${why:+$why; }edge backup: $got"
  # An older version still in this segment is linked here.
  got=$(hist_of "$name" /catalogs/opm/edge/traits/expose/ | jq -c '.older | [.apiVersion, .segment, .page]' 2>&1)
  [ "$got" = '["v1alpha1","edge","traits/expose-v1alpha1"]' ] || why="${why:+$why; }edge expose older: $got"
  # The timeline, one line per item: segment, state, name, apiVersion, notes.
  tl() { hist_of "$name" "$1" | jq -r '.timeline[] | .label as $l | if .floor then "\($l) floor" elif .entries == [] then "\($l) none" else .entries[] | .state as $s |
    (if $s == "new" then .groups[] | "\(.from)>\(.to)\(if .kept then " kept" else "" end)" as $g | .items[] | [$l, $s, $g, .name, .segment, .page] else .items[] | [$l, $s, .name, .apiVersion, .segment, .page, (.notes | join(",")), (if .details then "details" else "" end)] end) | map(select(. != "")) | join(" ") end' 2>&1; }
  got=$(tl /catalogs/opm/edge/traits/)
  want='main (unreleased) new v1alpha1>v1alpha2 kept expose edge traits/expose
main (unreleased) changed backup edge traits/backup +compress details
main (unreleased) changed expose v1alpha1 edge traits/expose-v1alpha1 +host
4.5 added expose 4.5 traits/expose
4.5 changed backup 4.5 traits/backup +volumes,−legacy details
4.5 removed backup v1alpha1 4.4 traits/backup-v1alpha1
4.4 floor'
  [ "$got" = "$want" ] || why="${why:+$why; }edge traits/ timeline: $got"
  got=$(tl /catalogs/opm/edge/)
  want='main (unreleased) removed stateless-workload 4.5 blueprints/stateless-workload
4.5 none
4.4 floor'
  [ "$got" = "$want" ] || why="${why:+$why; }edge landing timeline: $got"
  for p in 4.4/traits 4.5/blueprints 4.5; do
    got=$(hist_of "$name" /catalogs/opm/$p/ | jq -c '.timeline' 2>&1)
    [ "$got" = '[]' ] || why="${why:+$why; }$p timeline: $got"
  done
  got=$(hist_of "$name" /catalogs/opm/edge/policies/retention/ | jq -c '[.member, .lineage]' 2>&1)
  [ "$got" = '[false,[]]' ] || why="${why:+$why; }edge retention (no member): $got"
  [ "$(jq -r '.catalogs[0].history.path' "$OUT/$name/site/data/opm/catalogs.json")" = catalog-opm/history.json ] || why="${why:+$why; }catalogs.json has no history"
  if [ -z "$why" ]; then ok "$name" "a member page carries its C13 history by FQN, its lineage and pages in its segment and the version it replaced; a kind index the timeline of its kind, the landing that of a kind with no index left, none where nothing happened; the pair's mode"
  else bad "$name" "$why" "$OUT/$name/log"; fi
  # The rendered history: C13's derivations as badges under the title, the
  # page-end "Changes in" list (in the table of contents and the .md output),
  # the "What changed" timeline on a kind index; nothing inside a spec code
  # block.
  C=$OUT/$name/site/public/catalogs/opm
  has() { dq "$C/$1index.html" | grep -qF -- "$2" || why="${why:+$why; }$1 lacks: $2"; }
  hasnt() { ! dq "$C/$1index.html" | grep -qF -- "$2" || why="${why:+$why; }$1 has: $2"; }
  why=""
  has 4.4/traits/backup/ '>In 4.4 or earlier</div>'; hasnt 4.4/traits/backup/ 'Changed in'; hasnt 4.4/traits/backup/ 'Newer version'
  has 4.4/traits/backup-v1alpha1/ '<a class=opm-history-link href=/catalogs/opm/4.4/traits/backup/>'
  has 4.4/traits/backup-v1alpha1/ '>Newer version: v1alpha2</div>'
  has 4.5/traits/expose/ '>Added in 4.5</div>'; hasnt 4.5/traits/expose/ 'Changes in'
  has edge/traits/expose/ '>Unreleased</div>'
  has edge/traits/expose/ '<a class=opm-history-link href=/catalogs/opm/edge/traits/expose-v1alpha1/>'
  has edge/traits/expose/ '>Older version: v1alpha1</div>'
  hasnt edge/traits/expose-v1alpha1/ 'Older version'; hasnt 4.4/traits/backup/ 'Older version'
  has edge/traits/expose-v1alpha1/ '>Added in 4.5</div>'
  has edge/traits/expose-v1alpha1/ '<a class=opm-history-link href=#changes-in-main-unreleased>'
  has edge/traits/expose-v1alpha1/ '>Changed in main (unreleased)</div>'
  has edge/traits/expose-v1alpha1/ '<a class=opm-history-link href=/catalogs/opm/edge/traits/expose/>'
  has edge/traits/expose-v1alpha1/ '>Newer version: v1alpha2</div>'
  has 4.5/traits/backup/ '<a class=opm-history-link href=#changes-in-45>'
  has 4.5/traits/backup/ '<h2 data-hextra-search-id=changes-in-45>Changes in 4.5<span class=hx:absolute hx:-mt-20 id=changes-in-45>'
  has 4.5/traits/backup/ 'href=#changes-in-45>Changes in 4.5</a>'
  for l in '<li><code>schedule</code> now refers to <code>opmodel.dev/catalogs/opm/schemas.#CronSchema</code></li>' \
    '<li><code>keep</code> type changed from <code>*7 | int</code> to <code>*14 | int</code></li>' \
    '<li><code>keep</code> default changed from <code>7</code> to <code>14</code></li>' \
    '<li><code>target</code> made required</li>' '<li><code>window</code> made optional</li>' \
    '<li><code>label</code> no longer optional</li>' '<li><code>volumes</code> added</li>' '<li><code>legacy</code> removed</li>'; do
    has 4.5/traits/backup/ "$l"
  done
  hasnt 4.5/traits/backup/ 'Compared by field paths only'
  has edge/traits/backup/ '<h2 data-hextra-search-id=changes-in-main-unreleased>Changes in main (unreleased)<span class=hx:absolute hx:-mt-20 id=changes-in-main-unreleased>'
  has edge/traits/backup/ '<p>Compared by field paths only: these two builds were made by different docs-kit minors, so type, default and reference changes are not shown.</p>'
  for l in '<li><code>schedule</code> no longer required</li>' '<li><code>keep</code> made required</li>' \
    '<li><code>target</code> made optional</li>' '<li><code>volumes</code> made required</li>' '<li><code>compress</code> added</li>'; do
    has edge/traits/backup/ "$l"
  done
  has 4.5/resources/volumes/ '<li>The spec changed in a way the field list does not show.</li>'
  has edge/traits/ '<h2 data-hextra-search-id=what-changed>What changed<span class=hx:absolute hx:-mt-20 id=what-changed>'
  has edge/traits/ 'href=#what-changed>What changed</a>'
  has edge/traits/ '<strong class=opm-tl-version>main</strong>'
  has edge/traits/ '<div class=opm-tl-entry data-state=new>'; has edge/traits/ '<b>New version</b>'
  has edge/traits/ '<span class=opm-tl-ver>v1alpha1</span>'; has edge/traits/ 'v1alpha1 is still here too'
  has edge/traits/ '<div class=opm-tl-entry data-state=added>'; has edge/traits/ '<b>Added</b>'
  has edge/traits/ '<div class=opm-tl-entry data-state=changed>'; has edge/traits/ '<b>Changed</b>'
  has edge/traits/ '<a href=/catalogs/opm/4.5/traits/backup/#changes-in-45>backup'
  has edge/traits/ '<div class=opm-tl-entry data-state=removed>'; has edge/traits/ '<b>Removed</b>'
  has edge/traits/ '<a href=/catalogs/opm/4.4/traits/backup-v1alpha1/>backup'
  has edge/traits/ 'the history starts here'
  has edge/ '<a href=/catalogs/opm/4.5/blueprints/stateless-workload/>stateless-workload</a>'; has edge/ 'no change'
  # The button under the title that leads down to it, with this segment's news.
  hint() { dq "$C/$1index.html" | tr '\n' ' ' | sed -n 's#.*<p class=opm-tl-hint not-prose><a href=\#what-changed>\(.*\)</a></p>.*#\1#p' | sed 's#</a></p>.*##; s#<svg class=opm-tl-icon data-state=\([a-z]*\)[^>]*>#[\1]#g; s#<[^>]*>##g'; }
  got=$(hint edge/traits/); [ "$got" = 'What changed in main (unreleased): [new]1 new version, [changed]2 changed' ] || why="${why:+$why; }edge/traits/ button: $got"
  got=$(hint 4.5/traits/); [ "$got" = 'What changed in 4.5: [added]1 added, [changed]1 changed, [removed]1 removed' ] || why="${why:+$why; }4.5/traits/ button: $got"
  hasnt 4.4/traits/ 'opm-tl-hint'; hasnt 4.5/blueprints/ 'opm-tl-hint'; hasnt edge/traits/expose/ 'opm-tl-hint'
  # The list of members first, then the timeline.
  dq "$C/edge/traits/index.html" | awk '{ s = s $0 " " } END { c = index(s, "opm-cards-list"); t = index(s, "<ol class=\"opm-timeline"); if (!t) t = index(s, "<ol class=opm-timeline"); exit !(c && t && c < t) }' || why="${why:+$why; }edge/traits/ does not show the timeline after its members"
  for l in '  - New version, `v1alpha1` to `v1alpha2` (1 trait; `v1alpha1` is still here too): [expose](https://opmodel.dev/catalogs/opm/edge/traits/expose/)' \
    '  - Changed: [backup](https://opmodel.dev/catalogs/opm/4.5/traits/backup/#changes-in-45) (`+volumes`, `−legacy`, details)' \
    '  - Removed: [backup](https://opmodel.dev/catalogs/opm/4.4/traits/backup-v1alpha1/) (`v1alpha1`)' '- **4.4**: the history starts here'; do
    grep -qxF -- "$l" "$C/edge/traits/index.md" || why="${why:+$why; }edge/traits/index.md lacks: $l"
  done
  ! grep -rqF 'opm/catalog-history' "$C" || why="${why:+$why; }the timeline's shortcode is written out"
  hasnt 4.4/traits/ 'What changed'; hasnt 4.5/blueprints/ 'What changed'; hasnt 4.5/ 'What changed'
  grep -qF '## Changes in 4.5' "$C/4.5/traits/backup/index.md" || why="${why:+$why; }the .md output lacks the Changes section"
  inpre=$(find "$C" -name index.html | while IFS= read -r f; do
    dq "$f" | sed 's#<pre#\n<pre#g; s#</pre>#</pre>\n#g' |
      awk '/^<pre hidden id=opm-history-dump>/ { next } /^<pre/, /<\/pre>/' |
      grep -qE 'opm-history|Changed in|made (required|optional)|no longer (optional|required)|Changes in|What changed' && echo "$f"; done)
  [ -z "$inpre" ] || why="${why:+$why; }history inside a code block: $inpre"
  if [ -z "$why" ]; then ok "$name/rendered" "origin, Changed in, Older version and Newer version badges per C13; the Changes list in every line form, paths-mode sentence, in the TOC and .md; the timeline after the members of a kind index and, for a kind with no index left, on the landing; in the TOC and .md; nothing in a spec block"
  else bad "$name/rendered" "$why"; fi
fi
name=catalogs/history-stale
copy_site "$name"; dump_hook "$name"
jq 'del(.history)' "$OUT/$name/site/.bundles/lock.json" > "$OUT/$name/site/.bundles/lock.tmp" && mv "$OUT/$name/site/.bundles/lock.tmp" "$OUT/$name/site/.bundles/lock.json"
build "$name"; rc=$?
if [ $rc -ne 0 ]; then bad "$name" "the build with an unrecorded history.json failed (exit $rc)" "$OUT/$name/log"
elif [ "$(jq -c '.catalogs[0].history' "$OUT/$name/site/data/opm/catalogs.json")" = null ] &&
     [ -z "$(hist_of "$name" /catalogs/opm/4.4/traits/backup-v1alpha1/)" ] &&
     [ -z "$(hist_of "$name" /catalogs/opm/4.5/traits/)" ] &&
     grep -q 'id=opm-history-dump>' "$OUT/$name/site/public/catalogs/opm/4.5/traits/index.html" &&
     ! grep -rlE 'opm-history-(badge|link)|Changes in|What changed' "$OUT/$name/site/public/catalogs" >/dev/null &&
     [ "$(jq -c '.sections.catalogs | has("history")' "$OUT/$name/site/public/build-stamp.json")" = false ]; then
  ok "$name" "a history.json the lock does not record is ignored: no history in catalogs.json, the stamp or any page, no badge or list"
else bad "$name" "an unrecorded history.json reached catalogs.json or a page" "$OUT/$name/log"; fi

# ---------------------------------------------------------------------------
# A frozen pull's marker (run-in-image.sh writes <bundles>/frozen): the stamp
# says "frozen": true, and the section still comes from site/.bundles/.
name=catalogs/frozen
copy_site "$name"
echo site/bundles.frozen.json > "$OUT/$name/site/.bundles/frozen"
build "$name"; rc=$?
st=$OUT/$name/site/public/build-stamp.json
if [ $rc -eq 0 ] && grep -qF "build-all: catalogs section from $OUT/$name/site/.bundles (bundles)" "$OUT/$name/log" &&
   [ "$(jq -r '.sections.catalogs | "\(.from) \(.frozen)"' "$st")" = "bundles true" ] && [ -f "$OUT/$name/site/public/catalogs/opm/4.5/index.html" ]; then
  ok "$name" "a frozen pull's marker shows as \"frozen\": true; the section comes from site/.bundles/ (bundles)"
else bad "$name" "the build failed, did not read site/.bundles/, or lost the frozen marker (exit $rc)" "$OUT/$name/log"; fi

# ---------------------------------------------------------------------------
# The picker with two catalogs: lab, a second catalog with only an edge build
# (no release yet), laid next to opm. Cards and sidebar entries follow the
# project order (catalog-lab first); lab's card links its edge landing, says
# "No release yet" and has no main link of its own.
name=catalogs/picker-two
copy_site "$name"
B=$OUT/$name/site/.bundles
mkdir -p "$B/catalog-lab" && cp -R "$B/catalog-opm/edge" "$B/catalog-lab/edge"
sed -i 's/"project": "catalog-opm"/"project": "catalog-lab"/; s#"root": "/catalogs/opm/"#"root": "/catalogs/lab/"#' "$B/catalog-lab/edge/manifest.json"
find "$B/catalog-lab/edge/content" -name '*.md' -exec sed -i 's#/catalogs/opm/#/catalogs/lab/#g' {} +
jq '.bundles += [.bundles[] | select(.project == "catalog-opm" and .segment == "edge") | .project = "catalog-lab" | .root = "/catalogs/lab/" | .dir = "catalog-lab/edge"]' "$B/lock.json" > "$B/lock.tmp" && mv "$B/lock.tmp" "$B/lock.json"
build "$name"; rc=$?
if [ $rc -ne 0 ]; then bad "$name" "the build with a second, edge-only catalog failed (exit $rc)" "$OUT/$name/log"
else
  why=""
  r=$(dq "$OUT/$name/site/public/catalogs/index.html")
  cards=$(printf '%s' "$r" | grep -oE 'class=opm-catpick-link href=[^ >]*' | sed 's/.*href=//' | tr '\n' ' ')
  [ "$cards" = "/catalogs/lab/edge/ /catalogs/opm/4.5/ " ] || why="card links \"$cards\", want lab's edge, then opm's 4.5"
  side=$(printf '%s' "$r" | grep -oE 'class=opm-sb-link href=/catalogs/[^ >]*' | sed 's/.*href=//' | tr '\n' ' ')
  [ "$side" = "$cards" ] || why="${why:+$why; }sidebar catalog links \"$side\", want \"$cards\""
  lab=$(printf '%s' "$r" | awk 'BEGIN { RS = "<li class=opm-catpick-card>" } /href=\/catalogs\/lab\/edge\// { print }')
  opm=$(printf '%s' "$r" | awk 'BEGIN { RS = "<li class=opm-catpick-card>" } /href=\/catalogs\/opm\/4\.5\// { print }')
  printf '%s' "$lab" | grep -qF '<span>No release yet</span>' || why="${why:+$why; }lab's card does not say No release yet"
  ! printf '%s' "$lab" | grep -qF 'opm-catpick-edge' || why="${why:+$why; }lab's card has a main link of its own"
  ! printf '%s' "$lab" | grep -qF 'Newest release' || why="${why:+$why; }lab's card names a release"
  printf '%s' "$opm" | grep -qF 'class=opm-catpick-edge href=/catalogs/opm/edge/>' || why="${why:+$why; }opm's card lost its main link"
  ! printf '%s' "$opm" | grep -qF 'No release yet' || why="${why:+$why; }opm's card says No release yet"
  if [ -z "$why" ]; then ok "$name" "two catalogs: lab (edge only) then opm, as cards and sidebar entries; lab links its edge landing, says No release yet and has no main link"
  else bad "$name" "$why" "$OUT/$name/log"; fi
fi

# ---------------------------------------------------------------------------
# A lock without tab bundles: no Catalogs section and no tab. The two
# fixture pages that link the tab go too.
name=no-catalogs
copy_site "$name"
drop_tabs "$OUT/$name/site/.bundles"
drop_page "$OUT/$name/site/.bundles" core concepts/catalog-links.md
drop_page "$OUT/$name/site/.bundles" catalog-opm-docs authoring/attach-the-fixture-trait.md
build "$name"; rc=$?
P=$OUT/$name/site/public/v1.0
if [ $rc -ne 0 ]; then bad "$name" "the build without bundles failed (exit $rc)" "$OUT/$name/log"
else
  why=""
  [ ! -e "$OUT/$name/site/public/catalogs" ] || why="public/catalogs exists"
  ! dq "$P/docs/start/quickstart/index.html" | grep -qF 'href=/catalogs/' || why="${why:+$why; }a Catalogs tab"
  ! grep -q '^/catalogs/' "$OUT/$name/site/public/_redirects" || why="${why:+$why; }_redirects has catalog lines"
  if [ -z "$why" ]; then ok "$name" "no section, no tab, no catalog _redirects lines"
  else bad "$name" "$why" "$OUT/$name/log"; fi
fi

# ---------------------------------------------------------------------------
# The render hooks refuse a link scheme other than http, https or mailto, and
# a protocol-relative //host (issue #34; checks/link-scheme-* and
# checks/cat-link-scheme). opm-docs pull refuses those too (docs-kit
# internal/mdsafe), so those cases lay their page into the copy of the pulled
# tree, which the build reads unlinted: only the hook stands between them and
# an href. This case is their other half: the links a page may write still
# render as before, in a docs page and a catalog page.
name=link-schemes-safe
copy_site "$name"
printf -- '---\ntitle: Safe links\ndescription: Every link form the render hook passes.\ntype: explanation\n---\n\n%s\n' \
  'An [https link](https://example.org/a?b=1#c), an [upper-case one](HTTPS://example.org/up), [mail](mailto:team@example.org), a [relative link](fixture-concept.md#why), a [root-absolute one](/docs/concepts/fixture-concept/), a [fragment](#top) and <https://example.org/auto>.' \
  > "$OUT/$name/safe-links.md"
add_page "$OUT/$name/site/.bundles" core concepts/safe-links.md "$OUT/$name/safe-links.md"
printf '\nSee [the spec](#spec), [the site](https://example.org/cat) and [mail](mailto:team@example.org).\n' >> "$OUT/$name/site/.bundles/catalog-opm/4.4/content/resources/volumes.md"
build "$name"; rc=$?
if [ $rc -ne 0 ]; then bad "$name" "the build failed (exit $rc)" "$OUT/$name/log"
else
  why=""
  s=$(dq "$OUT/$name/site/public/v1.0/docs/concepts/safe-links/index.html")
  for h in 'href=https://example.org/a?b=1#c target=_blank' 'href=https://example.org/up>' 'href=mailto:team@example.org>' \
           'href=/v1.0/docs/concepts/fixture-concept/#why>' 'href=/v1.0/docs/concepts/fixture-concept/>' 'href=#top>' \
           'href=https://example.org/auto target=_blank'; do
    printf '%s' "$s" | grep -qF -- "$h" || why="${why:+$why; }docs page lacks $h"
  done
  s=$(dq "$OUT/$name/site/public/catalogs/opm/4.4/resources/volumes/index.html")
  for h in 'href=#spec>' 'href=https://example.org/cat target=_blank' 'href=mailto:team@example.org>'; do
    printf '%s' "$s" | grep -qF -- "$h" || why="${why:+$why; }catalog page lacks $h"
  done
  if [ -z "$why" ]; then ok "$name" "https (any case), mailto, relative, root-absolute, #fragment and autolinks still render in both hooks"
  else bad "$name" "$why" "$OUT/$name/log"; fi
fi

# ---------------------------------------------------------------------------
# Docs bundles (openspec pull-reference-bundles; docs-kit C15, C16), in the
# fixture build: v1.0 reads all six repositories from their fixture bundles;
# each page carries its manifest's data (C8): Edit to main at its edit path,
# View source at the bundle's commit, the manifest's lastmod; a generated page
# has no Edit.
name=docs-bundles
D=$OUT/fixture
P=$D/site/public/v1.0
log=$D/log
if [ ! -f "$P/index.html" ]; then bad "$name" "the fixture build failed (see fixture)" "$log"
else
  why=""
  grep -qF 'gen-docs-bundles: wrote data/opm/docs-bundles.json (v1.0: cli 1.0.0-beta.9, core 2.0.0-beta.3, library 1.0.0-beta.3, opm-controller 1.0.0-beta.7, catalog-opm-docs 4.5.1, opm 1.0.0-beta.2)' "$log" || why="gen-docs-bundles did not name the six bundles"
  for f in docs/reference/cli docs/reference/cli/opm-module docs/reference/definitions docs/reference/definitions/module \
    docs/reference/go-api docs/reference/controller-resources docs/embedding/embed-the-kernel docs/embedding/load-a-fixture \
    docs/operating/deploy-a-fixture docs/operating/the-fixture-controller docs/concepts/fixture-concept docs/reference/fixture-contract; do
    [ -f "$P/$f/index.html" ] || why="${why:+$why; }no /v1.0/$f/"
  done
  grep -qF "Fixture: generated by the cli bundle" "$P/docs/reference/cli/index.html" || why="${why:+$why; }reference/cli/ is not the cli bundle's"
  grep -qF "Fixture: generated by the core bundle" "$P/docs/reference/definitions/index.html" || why="${why:+$why; }reference/definitions/ is not the core bundle's"
  m=$D/site/config/production/module.toml
  for pr in cli core library opm-controller opm catalog-opm-docs; do
    grep -qF "$D/site/.bundles/_versions/v1.0/$pr/content" "$m" || why="${why:+$why; }module.toml does not mount the $pr bundle"
  done
  [ "$(grep -c 'target = "content/docs"' "$m")" = 6 ] || why="${why:+$why; }module.toml mounts something other than the six bundles at content/docs"
  rnav=$D/site/.check/v1.0/nav-order-reference.txt
  d=$(line_of /v1.0/docs/reference/definitions/ "$rnav"); cl=$(line_of /v1.0/docs/reference/cli/ "$rnav"); ga=$(line_of /v1.0/docs/reference/go-api/ "$rnav")
  [ "$d" -gt 0 ] && [ "$d" -lt "$cl" ] && [ "$cl" -lt "$ga" ] || why="${why:+$why; }the Reference tree is not definitions, cli, go-api in weight order"
  [ -f "$P/docs/authoring/attach-the-fixture-trait/index.html" ] && dq "$P/docs/reference/fixture-contract/index.html" | grep -qF 'href=https://github.com/open-platform-model/catalog_opm/blob/c4c4c4c4c4c4c4c4c4c4c4c4c4c4c4c4c4c4c4c4/docs/site/reference/fixture-contract.md' || why="${why:+$why; }catalog_opm's pages are not its bundle's"
  dq "$P/docs/authoring/attach-the-fixture-trait/index.html" | grep -qF 'href=/catalogs/opm/4.5/traits/backup/' || why="${why:+$why; }catalog-opm-docs' /catalogs/opm/4/ link does not resolve to the newest minor"
  for f in docs docs/start docs/start/quickstart; do
    dq "$P/$f/index.html" | grep -qF 'href=https://github.com/open-platform-model/opm/blob/0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a/docs/site/' || why="${why:+$why; }/v1.0/$f/ is not opm's bundle page (no View source at its commit)"
  done
  if [ -z "$why" ]; then ok "$name/pages" "v1.0 publishes the six bundles' pages at /docs/ (opm's landing and Start here, catalog_opm's how-to linking the catalog by its major, among them), the Reference tree in weight order (definitions, cli, go-api); module.toml mounts exactly the six bundles at content/docs"
  else bad "$name/pages" "$why" "$log"; fi

  why=""
  r=$(dq "$P/docs/concepts/fixture-concept/index.html")
  for want in 'href=https://github.com/open-platform-model/core/edit/main/docs/site/concepts/fixture-concept.md' \
    'href=https://github.com/open-platform-model/core/blob/c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0/docs/site/concepts/fixture-concept.md' \
    '<span>View source at v2.0.0-beta.3</span>' '<time datetime=2026-09-23T12:30:00Z>September 23, 2026</time>'; do
    printf '%s' "$r" | grep -qF -- "$want" || why="${why:+$why; }fixture-concept lacks: $want"
  done
  r=$(dq "$P/docs/concepts/brief-only/index.html")
  printf '%s' "$r" | grep -qF 'Edit this page' && why="${why:+$why; }brief-only (no edit in its manifest) has an edit link"
  printf '%s' "$r" | grep -qF 'href=https://github.com/open-platform-model/core/blob/c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0/docs/site/concepts/brief-only.md' || why="${why:+$why; }brief-only lacks View source"
  r=$(dq "$P/docs/reference/cli/opm-module/index.html")
  printf '%s' "$r" | grep -qE 'Edit this page|View source|Last updated' && why="${why:+$why; }the generated opm-module page has an edit, source or date"
  r=$(dq "$P/docs/reference/definitions/module/index.html")
  printf '%s' "$r" | grep -qF 'href=https://github.com/open-platform-model/core/blob/c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0/v2/module.cue' || why="${why:+$why; }the generated module page lacks View source"
  printf '%s' "$r" | grep -qF 'Edit this page' && why="${why:+$why; }the generated module page has an edit link"
  r=$(dq "$P/docs/reference/controller-resources/index.html")
  printf '%s' "$r" | grep -qF 'href=https://github.com/open-platform-model/opm-controller/edit/main/docs/site/reference/controller-resources.md' || why="${why:+$why; }the completed controller page lacks Edit"
  tr -d '\n ' < "$P/sitemap.xml" | grep -qF '<loc>https://opmodel.dev/v1.0/docs/concepts/fixture-concept/</loc><lastmod>2026-09-23T12:30:00Z</lastmod>' || why="${why:+$why; }the sitemap lacks fixture-concept's manifest lastmod"
  r=$(dq "$P/docs/start/quickstart/index.html")
  printf '%s' "$r" | grep -qF 'href=https://github.com/open-platform-model/opm/edit/main/docs/site/start/quickstart.md' || why="${why:+$why; }opm's quickstart lacks Edit to main"
  if [ -z "$why" ]; then ok "$name/page-data" "Edit to main at the manifest's edit path (completed pages too), none without one or on a generated page; View source at the bundle commit, named by its release; the manifest's lastmod on the page and in the sitemap"
  else bad "$name/page-data" "$why"; fi

  why=""
  st=$D/site/public/build-stamp.json
  got=$(jq -r '.versions["v1.0"].bundles | map("\(.project)/\(.role)/\(.version)/\(.local)") | join(",")' "$st" 2>/dev/null)
  [ "$got" = "cli/anchor/1.0.0-beta.9/true,core/pinned/2.0.0-beta.3/true,library/pinned/1.0.0-beta.3/true,opm-controller/pinned/1.0.0-beta.7/true,catalog-opm-docs/tag/4.5.1/true,opm/tag/1.0.0-beta.2/true" ] || why="the stamp's v1.0 bundles are \"$got\""
  [ "$(jq -c '.versions["v1.0"].bundles[0].pins' "$st")" = '{"core":"2.0.0-beta.3","library":"1.0.0-beta.3","opm-controller":"1.0.0-beta.7"}' ] || why="${why:+$why; }the stamp lacks cli's pins"
  r=$(dq "$P/docs/start/quickstart/index.html")
  printf '%s' "$r" | grep -qF 'docs bundles' &&
    printf '%s' "$r" | grep -qF 'href=https://github.com/open-platform-model/cli/commit/c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1 title=anchor, bundle local><code>1.0.0-beta.9</code></a>' || why="${why:+$why; }the footer does not name the cli bundle"
  printf '%s' "$r" | grep -qF '<span class=opm-build-ref>controller <a href=https://github.com/open-platform-model/opm-controller/commit/0e0e0e0e0e0e0e0e0e0e0e0e0e0e0e0e0e0e0e0e' || why="${why:+$why; }the footer does not label the opm-controller bundle controller"
  if [ -z "$why" ]; then ok "$name/stamp" "build-stamp.json records v1.0's docs bundles (roles, versions, local) and cli's pins; the footer names them"
  else bad "$name/stamp" "$why" "$st"; fi
fi

# Two site versions from bundles: v0.9 (bundle-page.sh add_version, a copy
# of v1.0's bundles with an older cli and without the library's
# embed-the-kernel page) is the default, v1.0 the other; versions.conf gives
# both their display keys. Each publishes its own bundles' pages; a bundle
# page shows Edit on a version that is not the default (it names main); the
# stamp gives each version its bundles.
name=docs-bundles/two-versions
copy_site "$name"
B=$OUT/$name/site/.bundles
add_version "$B" v0.9
drop_page "$B" library embedding/embed-the-kernel.md
# drop_page acts on every version; v1.0 gets the page back from the fixture.
cp "$BUNDLES/_versions/v1.0/library/manifest.json" "$B/_versions/v1.0/library/manifest.json"
cp "$BUNDLES/_versions/v1.0/library/content/embedding/embed-the-kernel.md" "$B/_versions/v1.0/library/content/embedding/"
jq '.version = "1.0.0-beta.8" | .source.ref = "v1.0.0-beta.8"' "$B/_versions/v0.9/cli/manifest.json" > "$B/m" && mv "$B/m" "$B/_versions/v0.9/cli/manifest.json"
jq '(.docs[] | select(.site == "v0.9" and .project == "cli") | .version) = "1.0.0-beta.8"' "$B/lock.json" > "$B/l" && mv "$B/l" "$B/lock.json"
printf '[version "v0.9"]\n\tlabel = v0.9 (test) ; an inline comment, which is no part of the label\n\tweight = 1\n\tdefault = true\n[version "v1.0"]\n\tlabel = v1.0 (bundles)\n\tweight = 2\n' > "$OUT/$name/site/versions.conf"
build "$name"; rc=$?
R=$OUT/$name/site/public
if [ $rc -ne 0 ]; then bad "$name" "the two-version build failed (exit $rc)" "$OUT/$name/log"
else
  why=""
  [ -f "$R/v1.0/docs/embedding/embed-the-kernel/index.html" ] || why="v1.0 has no embed-the-kernel page"
  [ ! -e "$R/v0.9/docs/embedding/embed-the-kernel" ] || why="${why:+$why; }v0.9 has the page its bundle dropped"
  [ -f "$R/v0.9/docs/reference/go-api/index.html" ] && [ -f "$R/v0.9/docs/start/quickstart/index.html" ] || why="${why:+$why; }v0.9 lacks a page its bundles hold"
  dq "$R/v1.0/docs/concepts/fixture-concept/index.html" | grep -qF 'href=https://github.com/open-platform-model/core/edit/main/docs/site/concepts/fixture-concept.md' || why="${why:+$why; }a bundle page of the non-default v1.0 has no Edit"
  dq "$R/v1.0/docs/start/quickstart/index.html" | grep -qF 'href=https://github.com/open-platform-model/opm/edit/main/docs/site/start/quickstart.md' || why="${why:+$why; }opm's bundle page of the non-default v1.0 has no Edit"
  ! grep -q 'Edit this page' "$R/v1.0/docs/concepts/index.html" || why="${why:+$why; }a site-owned page of the non-default v1.0 has Edit"
  grep -q 'Edit this page' "$R/v0.9/docs/concepts/index.html" || why="${why:+$why; }a site-owned page of the default v0.9 has no Edit"
  [ "$(jq -r '[.versions["v0.9", "v1.0"].bundles | length] | join(" ")' "$R/build-stamp.json")" = "6 6" ] || why="${why:+$why; }the stamp does not give each version six bundles"
  [ "$(jq -r '.versions["v0.9"].bundles[0].version' "$R/build-stamp.json")" = 1.0.0-beta.8 ] || why="${why:+$why; }the stamp does not name v0.9's older cli"
  [ "$(refresh_of "$R/latest/index.html")" = /v0.9/ ] || why="${why:+$why; }/latest/ does not go to the default v0.9"
  got=$(tr '\n' ' ' < "$R/v1.0/docs/index.html" | grep -o 'opm-version-item[^>]*><span>[^<]*' | sed 's/.*<span>//' | tr '\n' '|')
  [ "$got" = "v0.9 (test)|v1.0 (bundles)|" ] || why="${why:+$why; }the switch lists \"$got\""
  if [ -z "$why" ]; then ok "$name" "v0.9 (default) and v1.0 each publish their own bundles' pages; a bundle page of the non-default version keeps Edit, a site page does not; the stamp names each version's bundles; the switch follows versions.conf"
  else bad "$name" "$why" "$OUT/$name/log"; fi
fi

# ---------------------------------------------------------------------------
# The edge build (openspec add-edge-build): edge-config.sh derives the pull
# config from bundles.cue, run-in-image.sh pull takes another config and
# output (OPM_BUNDLES_CONFIG, OPM_BUNDLES_OUT) and never reads OPM_BUNDLES,
# and the build reads the six edge docs bundles. The case
# data is in tests/checks/edge-*/ (the build-check loop below skips them);
# "CASE" in an expect line is that case's directory.
# expect_log CASE LOG: the case's "+ text" / "- text" lines against LOG;
# prints what is missing or unexpected, nothing when it holds.
expect_log() {
  while IFS= read -r e; do
    t=$(printf '%s' "${e#? }" | sed "s#CASE#$TESTS/checks/$1#")
    case "$e" in
      "+ "*) grep -qF -- "$t" "$2" || printf 'missing: %s; ' "$t" ;;
      "- "*) ! grep -qF -- "$t" "$2" || printf 'unexpected: %s; ' "$t" ;;
      *) printf 'malformed expect line (not "+ " or "- "): %s; ' "$e" ;;
    esac
  done < "$TESTS/checks/$1/expect"
}
mkdir -p "$OUT/edge"
for c in edge-config edge-config-two-versions edge-config-newest; do
  rm -f "$OUT/edge/versions.conf"
  if sh "$SCRIPTS/edge-config.sh" "$TESTS/checks/$c/bundles.cue" "$OUT/edge/$c.cue" > "$OUT/edge/$c.log" 2>&1 &&
     cmp -s "$TESTS/checks/$c/expect.cue" "$OUT/edge/$c.cue" &&
     cmp -s "$TESTS/checks/$c/expect.conf" "$OUT/edge/versions.conf"; then
    ok "checks/$c" "derived byte-identical to expect.cue and expect.conf ($(sed -n 1p "$TESTS/checks/$c/bundles.cue" | cut -c4-))"
  else
    diff "$TESTS/checks/$c/expect.cue" "$OUT/edge/$c.cue" >> "$OUT/edge/$c.log" 2>&1
    diff "$TESTS/checks/$c/expect.conf" "$OUT/edge/versions.conf" >> "$OUT/edge/$c.log" 2>&1
    bad "checks/$c" "edge-config.sh failed or wrote something other than expect.cue" "$OUT/edge/$c.log"
  fi
done
for c in edge-config-no-cli edge-config-no-versions edge-config-unclosed edge-config-braceless edge-config-docs-unquoted edge-config-docs-inline edge-config-no-version-name; do
  rm -f "$OUT/edge/versions.conf"
  if sh "$SCRIPTS/edge-config.sh" "$TESTS/checks/$c/bundles.cue" "$OUT/edge/$c.cue" > "$OUT/edge/$c.log" 2>&1; then
    bad "checks/$c" "edge-config.sh accepted the file" "$OUT/edge/$c.log"
  elif [ -e "$OUT/edge/$c.cue" ] || [ -e "$OUT/edge/versions.conf" ]; then bad "checks/$c" "edge-config.sh refused, but wrote $c.cue or versions.conf" "$OUT/edge/$c.log"
  elif why=$(expect_log "$c" "$OUT/edge/$c.log") && [ -z "$why" ]; then
    ok "checks/$c" "refused, naming the file: $(grep -m1 '^+ ' "$TESTS/checks/$c/expect" | cut -c3- | sed 's#CASE/##')"
  else bad "checks/$c" "$why" "$OUT/edge/$c.log"; fi
done

# The pull runs docker on the host; here a stub docker on PATH logs its
# arguments and runs the container's opm-docs in place, each --volume's
# container path mapped back to its host path, so run-in-image.sh pull runs
# unchanged on a copy of the repository's skeleton and the pulls are real
# (all local, no network).
EB=$OUT/edge/bin
mkdir -p "$EB"
cat > "$EB/docker" <<'STUB'
#!/bin/sh
echo "docker: $*" >&2
case "$1" in
  image) exit 0 ;;
  run) shift ;;
  *) echo "docker stub: unexpected $1" >&2; exit 1 ;;
esac
maps=""
while [ $# -gt 0 ]; do
  case "$1" in
    --volume) v=${2%:ro}; maps="$maps ${v#*:}=${v%%:*}"; shift 2 ;;
    --entrypoint) shift 3; break ;;
    *) shift ;;
  esac
done
map() {
  a=$1
  for m in $maps; do
    c=${m%%=*}; h=${m#*=}
    case "$a" in "$c") a=$h ;; "$c"/*) a=$h${a#"$c"} ;; esac
  done
  printf '%s' "$a"
}
n=$#; i=0
while [ $i -lt $n ]; do
  a=$1; shift
  case "$a" in /*) a=$(map "$a") ;; *=/*) a="${a%%=*}=$(map "${a#*=}")" ;; esac
  set -- "$@" "$a"; i=$((i + 1))
done
XDG_CACHE_HOME=$(map /cache) exec opm-docs "$@"
STUB
chmod +x "$EB/docker"
# skeleton DIR: the files run-in-image.sh pull and edge-config.sh read, with
# the fixture config as bundles.cue and its lock as a committed
# bundles.frozen.json (a lock pulled for that bundles.cue).
skeleton() {
  mkdir -p "$1/site/scripts"
  cp "$SCRIPTS/run-in-image.sh" "$SCRIPTS/edge-config.sh" "$1/site/scripts/"
  cp "$SITE/Dockerfile" "$1/site/Dockerfile"
  cp "$TESTS/fixtures/bundles.cue" "$1/site/bundles.cue"
  cp "$TESTS/fixtures/bundles/lock.json" "$1/site/bundles.frozen.json"
}
# The fixture tabs' segments, local as fixture_pull names them.
tablocal=$(jq -r '.bundles[] | "\(.project)@\(.segment)='"$TESTS"'/fixtures/bundles/\(.dir)"' "$TESTS/fixtures/bundles/lock.json" | tr '\n' ' ')

# edge-frozen-skipped, and the edge pull: the derived config pulls the edge
# fixture bundles (manifests at version edge) offline, beside a committed
# bundles.frozen.json that it must not apply.
c=edge-frozen-skipped
ER=$OUT/edge/repo
skeleton "$ER"
# A second, newer, registry-only site version in bundles.cue: the derived
# config takes its name and drops its composition, so the pull stays offline
# only if it reads the derived config.
printf 'versions: "v1.1": {\n\tanchor: {project: "cli", tag: "1.1"}\n}\n' >> "$ER/site/bundles.cue"
cp -R "$TESTS/fixtures/bundles" "$OUT/edge/saved"
sum() { (cd "$1" && find . -type f -exec sha256sum {} + | sort); }
sum "$OUT/edge/saved" > "$OUT/edge/saved.before"
edgelocal=""
for p in cli core library opm-controller opm catalog-opm-docs; do edgelocal="$edgelocal $p@v1.1=$TESTS/fixtures/edge/$p"; done
( sh "$ER/site/scripts/edge-config.sh" &&
  PATH=$EB:$PATH OPM_BUNDLES_CONFIG=site/.edge/bundles.cue OPM_BUNDLES_OUT=site/.edge/bundles \
    OPM_BUNDLES_LOCAL="$tablocal$edgelocal" OPM_BUNDLES=$OUT/edge/saved sh "$ER/site/scripts/run-in-image.sh" pull
) > "$OUT/edge/$c.log" 2>&1; rc=$?
EL=$ER/site/.edge/bundles/lock.json
if [ $rc -ne 0 ]; then bad "checks/$c" "the edge pull failed (exit $rc)" "$OUT/edge/$c.log"
elif why=$(expect_log "$c" "$OUT/edge/$c.log") && [ -n "$why" ]; then bad "checks/$c" "$why" "$OUT/edge/$c.log"
elif [ ! -f "$EL" ] || [ -e "$ER/site/.edge/bundles/frozen" ] || [ -e "$ER/site/.bundles" ]; then
  bad "checks/$c" "no site/.edge/bundles/lock.json, a frozen marker, or a write to site/.bundles/" "$OUT/edge/$c.log"
elif ! sum "$OUT/edge/saved" | cmp -s "$OUT/edge/saved.before" -; then
  bad "checks/$c" "the tree OPM_BUNDLES names changed" "$OUT/edge/$c.log"
else ok "checks/$c" "under OPM_BUNDLES_CONFIG the committed bundles.frozen.json is not applied, with a line saying so; the pull writes site/.edge/bundles/ only"; fi

# The edge build: the build over that pull (OPM_BUNDLES and the written
# versions.conf, as task build:edge passes them) reads the six edge bundles
# into v1.1, the newest version of that bundles.cue;
# the stamp names cli as the anchor and the others as tags, each at version
# edge with its commit (a local entry records no tag).
name=edge/build
copy_site "$name"
printf 'OPM_BUNDLES=%s\nOPM_VERSIONS_CONF=%s\n' "$ER/site/.edge/bundles" "$ER/site/.edge/versions.conf" > "$OUT/$name/env"
if [ ! -f "$EL" ]; then bad "$name" "no edge pull to build from (see checks/edge-frozen-skipped)"
else
  build "$name" "$OUT/$name/env"; rc=$?
  st=$OUT/$name/site/public/build-stamp.json
  if [ $rc -ne 0 ]; then bad "$name" "the build over the edge bundles failed (exit $rc)" "$OUT/$name/log"
  else
    why=""
    grep -qF 'gen-docs-bundles: wrote data/opm/docs-bundles.json (v1.1: cli edge, catalog-opm-docs edge, core edge, library edge, opm edge, opm-controller edge)' "$OUT/$name/log" || why="gen-docs-bundles did not name the six edge bundles"
    grep -qF "build-all: catalogs section from $ER/site/.edge/bundles (OPM_BUNDLES)" "$OUT/$name/log" || why="${why:+$why; }the Catalogs section is not the edge pull's"
    got=$(jq -r '.versions["v1.1"].bundles | map("\(.project)/\(.role)/\(.version)/\(.local)/\(.commit[0:4])") | join(",")' "$st" 2>/dev/null)
    [ "$got" = "cli/anchor/edge/true/e1e1,catalog-opm-docs/tag/edge/true/e5e5,core/tag/edge/true/e0e0,library/tag/edge/true/e2e2,opm/tag/edge/true/e4e4,opm-controller/tag/edge/true/e3e3" ] || why="${why:+$why; }the stamp's v1.1 bundles are \"$got\""
    [ -f "$OUT/$name/site/public/v1.1/docs/reference/go-api/index.html" ] || why="${why:+$why; }no go-api page from the library edge bundle"
    dq "$OUT/$name/site/public/v1.1/docs/start/index.html" | grep -qF 'href=https://github.com/open-platform-model/opm/blob/e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4/docs/site/start/_index.md' || why="${why:+$why; }Start here is not the opm edge bundle's"
    grep -qF 'Install opm vedge first.' "$OUT/$name/site/public/v1.1/docs/operating/deploy-a-fixture/index.html" || why="${why:+$why; }the placeholder of the cli edge page is not filled with edge"
    grep -qF 'placeholder "{{opm:cli.version}}" is filled with edge' "$OUT/edge/edge-frozen-skipped.log" || why="${why:+$why; }the edge pull did not warn about the placeholder it filled with edge"
    if [ -z "$why" ]; then ok "$name" "v1.1 reads cli (anchor), core, library, opm-controller, opm and catalog-opm-docs (tags) from their edge bundles; the stamp records each at version edge with its commit; a placeholder reads edge, with a warning"
    else bad "$name" "$why" "$OUT/$name/log"; fi
  fi
fi

# edge-frozen-replay: with OPM_BUNDLES_CONFIG, an explicit
# OPM_BUNDLES_FROZEN still applies (replaying a CI run from its edge-lock).
# The lock here is the local edge pull's, which opm-docs refuses as a frozen
# lock (a local entry), so the case asserts what run-in-image.sh passes.
c=edge-frozen-replay
if [ -f "$EL" ]; then
  cp "$EL" "$OUT/edge/edge-lock.json"
  (PATH=$EB:$PATH OPM_BUNDLES_CONFIG=site/.edge/bundles.cue OPM_BUNDLES_OUT=site/.edge/bundles \
    OPM_BUNDLES_LOCAL="$tablocal$edgelocal" OPM_BUNDLES_FROZEN=$OUT/edge/edge-lock.json sh "$ER/site/scripts/run-in-image.sh" pull
  ) > "$OUT/edge/$c.log" 2>&1
  if why=$(expect_log "$c" "$OUT/edge/$c.log") && [ -z "$why" ]; then
    ok "checks/$c" "under OPM_BUNDLES_CONFIG an explicit OPM_BUNDLES_FROZEN is applied (--frozen)"
  else bad "checks/$c" "$why" "$OUT/edge/$c.log"; fi
else bad "checks/$c" "no edge lock to replay (see checks/edge-frozen-skipped)"; fi

# edge-out-refused: the pull sweeps its output, so OPM_BUNDLES_OUT must be a
# dot-directory under site/ holding a lock.json when not empty; each refusal
# happens before any container starts.
c=edge-out-refused
mkdir -p "$ER/site/.notapull" && echo keep > "$ER/site/.notapull/file"
: > "$OUT/edge/$c.log"
for o in site . /tmp site/.notapull site/.edge/../content; do
  (PATH=$EB:$PATH OPM_BUNDLES_CONFIG=site/.edge/bundles.cue OPM_BUNDLES_OUT=$o sh "$ER/site/scripts/run-in-image.sh" pull) >> "$OUT/edge/$c.log" 2>&1 &&
    echo "accepted OPM_BUNDLES_OUT=$o" >> "$OUT/edge/$c.log"
done
if grep -q '^accepted\|^docker: run' "$OUT/edge/$c.log"; then bad "checks/$c" "a pull ran with an unsafe OPM_BUNDLES_OUT" "$OUT/edge/$c.log"
elif [ ! -f "$ER/site/.notapull/file" ]; then bad "checks/$c" "site/.notapull/file was swept" "$OUT/edge/$c.log"
elif why=$(expect_log "$c" "$OUT/edge/$c.log") && [ -n "$why" ]; then bad "checks/$c" "$why" "$OUT/edge/$c.log"
else ok "checks/$c" "OPM_BUNDLES_OUT outside site/.*, with a .. segment, or a non-empty tree without lock.json is refused before any container"; fi

# edge-pull-ignores-bundles: a plain pull with OPM_BUNDLES exported (a saved
# tree a build reads) still writes site/.bundles/ and leaves that tree as it
# was, byte for byte.
c=edge-pull-ignores-bundles
PR=$OUT/edge/plain
skeleton "$PR"; rm "$PR/site/bundles.frozen.json"
cp -R "$TESTS/fixtures/bundles" "$PR/saved-bundles"
sum "$PR/saved-bundles" > "$OUT/edge/$c.before"
v1local=$(jq -r '.docs[] | "\(.project)@\(.site)='"$TESTS"'/fixtures/bundles/\(.dir)"' "$TESTS/fixtures/bundles/lock.json" | tr '\n' ' ')
(PATH=$EB:$PATH OPM_BUNDLES=$PR/saved-bundles OPM_BUNDLES_LOCAL="$tablocal$v1local" sh "$PR/site/scripts/run-in-image.sh" pull) > "$OUT/edge/$c.log" 2>&1; rc=$?
if [ $rc -ne 0 ]; then bad "checks/$c" "the plain pull failed (exit $rc)" "$OUT/edge/$c.log"
elif why=$(expect_log "$c" "$OUT/edge/$c.log") && [ -n "$why" ]; then bad "checks/$c" "$why" "$OUT/edge/$c.log"
elif [ ! -f "$PR/site/.bundles/lock.json" ]; then bad "checks/$c" "the pull wrote no site/.bundles/lock.json" "$OUT/edge/$c.log"
elif ! sum "$PR/saved-bundles" | cmp -s "$OUT/edge/$c.before" -; then bad "checks/$c" "the tree OPM_BUNDLES names changed" "$OUT/edge/$c.log"
else ok "checks/$c" "a plain pull with OPM_BUNDLES exported writes site/.bundles/ and leaves that tree byte-identical"; fi

# ---------------------------------------------------------------------------
# The fixture bundles under a two-segment base path (tests/subpath/env): the
# build is green with the crawl's base-path rules, and every URL a reader, a
# crawler or the search palette meets carries /opm/docs/.
name=subpath
copy_site "$name"
build "$name" "$TESTS/subpath/env"; rc=$?
log=$OUT/$name/log
R=$OUT/$name/site/public
P=$R/v1.0
B=https://pages.example/opm/docs
if [ $rc -eq 0 ]; then ok "$name" "the fixture bundles build green under $B/"; else bad "$name" "the subpath build failed (exit $rc)" "$log"; fi

if [ $rc -eq 0 ]; then
  if [ "$(refresh_of "$R/index.html")" = /opm/docs/latest/ ] && dq "$R/index.html" | grep -qF 'href=/opm/docs/latest/>' &&
     grep -qxF '/ /latest/ 302' "$R/_redirects"; then
    ok "$name/root" "the root index.html refreshes and links to /opm/docs/latest/; _redirects still sends / to /latest/"
  else bad "$name/root" "the root index.html does not lead to /opm/docs/latest/, or _redirects changed" "$R/index.html"; fi

  if [ "$(refresh_of "$R/latest/index.html")" = /opm/docs/v1.0/ ] &&
     [ "$(refresh_of "$R/latest/docs/start/quickstart/index.html")" = /opm/docs/v1.0/docs/start/quickstart/ ]; then
    ok "$name/latest" "the /latest/ stubs refresh to /opm/docs/v1.0/..."
  else bad "$name/latest" "a /latest/ stub does not refresh into /opm/docs/v1.0/"; fi

  if dq "$R/404.html" | grep -qF 'href=/opm/docs/v1.0/docs/>Go to the docs'; then
    ok "$name/404" "the root 404.html leads to /opm/docs/v1.0/docs/"
  else bad "$name/404" "the root 404.html's Go to the docs link is not /opm/docs/v1.0/docs/"; fi

  r=$(dq "$R/roadmap/index.html" 2>/dev/null)
  if printf '%s' "$r" | grep -qE '<a title href=/opm/docs/roadmap/ ' && printf '%s' "$r" | grep -qE 'href=/opm/docs/enhancements/0026/[ >]' &&
     ! printf '%s' "$r" | grep -qE 'href=/(enhancements|roadmap)/'; then
    ok "$name/roadmap" "the Roadmap tab and the buttons of its cards stay under /opm/docs/"
  else bad "$name/roadmap" "the tab or a button of the roadmap is missing, or leaves /opm/docs/"; fi
  if printf '%s' "$r" | grep -qE 'href=/opm/docs/v1.0/docs/concepts/fixture-concept/[ >]'; then ok "$name/roadmap-details" "the page to read more of a card stays under /opm/docs/"
  else bad "$name/roadmap-details" "the details of a card do not link /opm/docs/v1.0/docs/concepts/fixture-concept/"; fi

  adapter=$(find "$R" -maxdepth 1 -name 'v1.0.*.pagefind.*js' | head -n 1)
  if [ -n "$adapter" ] && grep -qF '/opm/docs/v1.0/pagefind/' "$adapter" && dq "$adapter" | grep -qF 'baseUrl:/opm/docs/v1.0/'; then
    ok "$name/search" "the Pagefind adapter loads /opm/docs/v1.0/pagefind/ and passes baseUrl /opm/docs/v1.0/"
  else bad "$name/search" "the Pagefind adapter (${adapter:-not found}) misses the bundle path or baseUrl under /opm/docs/"; fi

  cssroot=$(find "$R" -name '*.css' -exec grep -lE "url\([\"']?/" {} + 2>/dev/null)
  if [ -z "$cssroot" ] && grep -qF '"start_url": "./"' "$R/site.webmanifest" && ! grep -qE '":[[:space:]]*"/' "$R/site.webmanifest"; then
    ok "$name/assets" "no CSS url() is root-relative; site.webmanifest's start_url is ./ and no value starts with /"
  else bad "$name/assets" "a root-relative asset URL: ${cssroot:-site.webmanifest}"; fi

  jsroot=$(find "$R" -name '*.js' ! -path '*/pagefind/*' -exec grep -lE "['\"\`]/(v[0-9]|latest|docs|pagefind|css|js|fonts|images)" {} + 2>/dev/null)
  if [ -z "$jsroot" ]; then ok "$name/js" "no published script holds a root-path string literal"
  else bad "$name/js" "root-path string literal in: $jsroot"; fi

  q=$P/docs/start/quickstart/index.html
  why=""
  dq "$q" | grep -qF "rel=canonical href=$B/v1.0/docs/start/quickstart/" || why="canonical"
  dq "$q" | grep -qF "property=og:url content=$B/v1.0/docs/start/quickstart/" || why="${why:+$why, }og:url"
  dq "$q" | grep -qF "property=og:image content=$B/images/og-default.png" || why="${why:+$why, }og:image"
  dq "$q" | grep -qF "name=twitter:image content=$B/images/og-default.png" || why="${why:+$why, }twitter:image"
  dq "$q" | grep -qF "itemprop=image content=$B/images/og-default.png" || why="${why:+$why, }itemprop image"
  grep -qxF "Site: $B/" "$P/llms.txt" || why="${why:+$why, }llms.txt Site"
  if [ -z "$why" ]; then ok "$name/absolute" "canonical, og:url, og:image, twitter:image, itemprop image and llms.txt carry $B/"
  else bad "$name/absolute" "not under $B/: $why"; fi

  if grep -qF "]($B/v1.0/docs/concepts/fixture-concept/#why)" "$P/docs/start/quickstart.md"; then
    ok "$name/markdown" "quickstart.md links to $B/v1.0/docs/concepts/fixture-concept/#why"
  else bad "$name/markdown" "quickstart.md does not link under $B/v1.0/"; fi

  pages=$(find "$P" -name index.html ! -path "$P/pagefind/*" | sort)
  unmarked=$(printf '%s\n' "$pages" | while IFS= read -r f; do dq "$f" | grep -qF 'name=robots content=noindex, nofollow' || echo "$f"; done)
  if [ -n "$pages" ] && [ -z "$unmarked" ]; then
    ok "$name/noindex" "all $(printf '%s\n' "$pages" | wc -l | tr -d ' ') version pages carry the robots noindex tag"
  else bad "$name/noindex" "version pages without the robots noindex tag: $(printf '%s' "$unmarked" | head -n 3 | tr '\n' ' ')"; fi

  if cmp -s "$OUT/$name/site/.check/v1.0/nav-order.txt" "$OUT/fixture/site/.check/v1.0/nav-order.txt"; then
    ok "$name/nav" "nav-order.txt holds the same site-root paths as the fixture build"
  else bad "$name/nav" "nav-order.txt differs from the fixture build's" "$OUT/$name/site/.check/v1.0/nav-order.txt"; fi
fi

# ---------------------------------------------------------------------------
# Dialect: every alert type with a bold title line becomes a Hextra alert, and
# the line after a CUE "" is tokenised, not swallowed by a string
# (layouts/_markup/render-codeblock-cue.html).
name=dialect
copy_site "$name"; overlay "$name" "$TESTS/dialect"
build "$name"; rc=$?
f=$OUT/$name/site/public/v1.0/docs/start/dialect/index.html
if [ $rc -ne 0 ]; then bad "$name" "the dialect build failed (exit $rc)" "$OUT/$name/log"
else
  why=""
  for t in note tip important warning caution; do
    T=$(printf '%s' "$t" | awk '{ print toupper(substr($0, 1, 1)) substr($0, 2) }')
    [ "$(count "data-alert=\"?$t\"? class=\"?hextra-alert\"?" "$f")" = 1 ] || why="${why:+$why; }no $t alert"
    grep -q "hextra-alert-content\"\{0,1\}><p><strong>$T title</strong></p><p>The $t body.</p>" "$f" || why="${why:+$why; }$t alert lost its bold title"
  done
  if grep -q '\[!' "$f"; then why="${why:+$why; }a literal [! is left"; fi
  if [ -z "$why" ]; then ok "$name/alerts" "NOTE, TIP, IMPORTANT, WARNING and CAUTION render as Hextra alerts with their bold title"
  else bad "$name/alerts" "$why"; fi
  # A NOTE whose bold title line is Direction is a direction note: labelled
  # Direction, its title line not repeated, in the opm-direction box; the
  # other note on the page stays a Note. Its /enhancements/ links resolve to
  # the unversioned section, in the page and as absolute URLs in its .md.
  g=$OUT/$name/site/public/v1.0/docs/start/direction/index.html
  why=""
  r=$(dq "$g" | tr '\n' ' ')
  [ "$(printf '%s' "$r" | grep -o 'class=opm-direction' | wc -l | tr -d ' ')" = 1 ] || why="not exactly one opm-direction box"
  printf '%s' "$r" | grep -qE 'class=opm-direction> *<div data-alert=note class=hextra-alert> *<p class=hextra-alert-title>.*<span class=hextra-alert-title-text>Direction</span></p> *<div class=hextra-alert-content> *<p>Enhancement 0001' || why="${why:+$why; }the direction note is not labelled Direction with its body first"
  printf '%s' "$r" | grep -qF '<strong>Direction</strong>' && why="${why:+$why; }the Direction title line is repeated"
  printf '%s' "$r" | grep -qE 'hextra-alert-title-text>Note</span></p> *<div class=hextra-alert-content> *<p><strong>Not a direction</strong>' || why="${why:+$why; }the ordinary note changed"
  for want in 'href=/enhancements/0001/>Fixture Live Entry' 'href=/enhancements/0001/decisions/#d1>first decision' 'href=/enhancements/>all enhancements'; do
    printf '%s' "$r" | grep -qF -- "$want" || why="${why:+$why; }missing: $want"
  done
  grep -qF '](https://opmodel.dev/enhancements/0001/decisions/#d1)' "${g%/index.html}.md" || why="${why:+$why; }the .md output does not link https://opmodel.dev/enhancements/0001/decisions/#d1"
  if [ -z "$why" ]; then ok "$name/direction" "a Direction note is labelled Direction in its own box, the plain note stays Note; /enhancements/ links resolve, absolute in the .md"
  else bad "$name/direction" "$why" "$g"; fi
  # Chroma marks a Name with class n: the field after each "" must be one.
  cue=$(tr -d '\n' < "$f")
  after='&#34;&#34;</span></span></span><span class="\{0,1\}line"\{0,1\}><span class="\{0,1\}cl"\{0,1\}>	<span class="\{0,1\}n"\{0,1\}>'
  if printf '%s' "$cue" | grep -q "${after}replicas</span>" && printf '%s' "$cue" | grep -q "${after}name</span>" &&
     ! grep -q OPMEMPTYSTRING "$f"; then
    ok "$name/cue" "the line after a CUE \"\" is tokenised as a name; no placeholder is left"
  else bad "$name/cue" "the CUE \"\" swallowed the lines after it"; fi
fi

# ---------------------------------------------------------------------------
# The dialect pages in two versions: the Enhancements section lives in the
# default version's page tree only, and a source link into it resolves to the
# same unversioned URL from the other version too.
name=dialect-two-versions
copy_site "$name"; overlay "$name" "$TESTS/dialect"
add_version "$OUT/$name/site/.bundles" v0.9
printf '\n[version "v0.9"]\n\tlabel = v0.9\n\tweight = 2\n' >> "$OUT/$name/site/versions.conf"
build "$name"; rc=$?
if [ $rc -ne 0 ]; then bad "$name" "the two-version dialect build failed (exit $rc)" "$OUT/$name/log"
else
  why=""
  for v in v1.0 v0.9; do
    g=$OUT/$name/site/public/$v/docs/start/direction/index.html
    dq "$g" | grep -qF 'href=/enhancements/0001/decisions/#d1>first decision' || why="${why:+$why; }$v does not link /enhancements/0001/decisions/#d1"
  done
  [ ! -e "$OUT/$name/site/public/v0.9/enhancements" ] || why="${why:+$why; }the section published under v0.9"
  if [ -z "$why" ]; then ok "$name/enhancement-links" "a source link into the section resolves to /enhancements/... from the default and the other version"
  else bad "$name/enhancement-links" "$why"; fi
fi

# ---------------------------------------------------------------------------
# The image files of the diagrams (site/diagram-images/): each case changes one
# thing in a copy whose pictures are recorded as fresh, and the check must name
# it. Whether the committed pictures are fresh is task diagrams:check, so this
# section passes also while they are old.
DI=$OUT/diagram-images
diagram_images() { SITE_DIR=$DI/$1 sh "$SCRIPTS/check-diagram-images.sh" $2 > "$DI/$1.log" 2>&1; }
# images_case CASE MESSAGE COMMAND: the check fails after COMMAND, run in the
# copy, and prints MESSAGE; with an empty MESSAGE it still passes.
images_case() {
  mkdir -p "$DI/$1"
  mkdir -p "$DI/$1/tests/browser"; cp "$SITE/tests/browser/Dockerfile" "$DI/$1/tests/browser/"
  for e in config layouts assets static themes tools diagram-images; do
    [ ! -d "$SITE/$e" ] || cp -R "$SITE/$e" "$DI/$1/"
  done
  if ! diagram_images "$1" --record; then bad "diagram-images/$1" "recording the pictures failed" "$DI/$1.log"; return 0; fi
  if ! diagram_images "$1" ""; then bad "diagram-images/$1" "fresh pictures fail" "$DI/$1.log"; return 0; fi
  (cd "$DI/$1" && eval "$3")
  diagram_images "$1" ""; rc=$?
  if [ -z "$2" ]; then
    if [ $rc -eq 0 ]; then ok "diagram-images/$1" "passes"; else bad "diagram-images/$1" "it fails" "$DI/$1.log"; fi
  elif [ $rc -eq 0 ]; then bad "diagram-images/$1" "the check passed"
  elif ! grep -qF -- "$2" "$DI/$1.log"; then bad "diagram-images/$1" "missing: $2" "$DI/$1.log"
  else ok "diagram-images/$1" "failed as expected: $2"; fi
}
dia=layouts/_partials/opm/diagrams
images_case unchanged "" ":"
images_case body-changed "changed since the pictures were made: $dia/rule-and-value.html" "echo '<b>new</b>' >> $dia/rule-and-value.html"
images_case caption-changed "changed since the pictures were made: layouts/_shortcodes/opm/rule-and-value.html" "sed -i 's/CUE puts/CUE brings/' layouts/_shortcodes/opm/rule-and-value.html"
images_case style-changed "changed since the pictures were made: assets/css/opm/skin.css" "echo 'body { color: red; }' >> assets/css/opm/skin.css"
images_case style-added "added since the pictures were made: assets/css/opm/zz-new.css" "echo '.dia { color: red; }' > assets/css/opm/zz-new.css"
images_case theme-changed "changed since the pictures were made: themes/hextra/assets/css/styles.css" "echo 'body { color: red; }' >> themes/hextra/assets/css/styles.css"
images_case frame-changed "changed since the pictures were made: layouts/_partials/opm/diagram.html" "echo '<b>new</b>' >> layouts/_partials/opm/diagram.html"
images_case font-changed "changed since the pictures were made: static/fonts/Geist-Variable.woff2" "echo x >> static/fonts/Geist-Variable.woff2"
images_case tool-changed "changed since the pictures were made: tools/diagram-images.py" "echo '# new' >> tools/diagram-images.py"
images_case page-changed "changed since the pictures were made: layouts/_partials/opm/docs-main.html" "echo '<b>new</b>' >> layouts/_partials/opm/docs-main.html"
images_case sidebar-changed "changed since the pictures were made: layouts/_partials/sidebar.html" "echo '<b>new</b>' >> layouts/_partials/sidebar.html"
images_case config-changed "changed since the pictures were made: config/_default/hugo.toml" "echo '# new' >> config/_default/hugo.toml"
images_case browser-changed "changed since the pictures were made: tests/browser/Dockerfile" "echo '# new' >> tests/browser/Dockerfile"
images_case style-gone "gone since the pictures were made: assets/css/opm/toc.css" "rm assets/css/opm/toc.css"
images_case older-figure "" "echo '<g></g>' >> layouts/_partials/opm/figures/helm-and-opm.html"
images_case new-diagram "no picture: diagram-images/new-one-light.png" "echo '<b>new</b>' > $dia/new-one.html"
images_case picture-gone "no picture: diagram-images/rule-and-value-dark.png" "rm diagram-images/rule-and-value-dark.png"
images_case picture-edited "not as the command made it: diagram-images/rule-and-value-light.png" "echo x >> diagram-images/rule-and-value-light.png"
images_case picture-not-recorded "not in the record: diagram-images/rule-and-value-dark.png" "sed -i '/rule-and-value-dark.png/d' diagram-images/made-from.sha256"
images_case picture-left-over "belongs to no diagram: diagram-images/old-one-light.png" "cp diagram-images/rule-and-value-light.png diagram-images/old-one-light.png"
images_case no-record "no record of what the pictures were made from" "rm diagram-images/made-from.sha256"

# ---------------------------------------------------------------------------
# Checks: each case's build fails the way its expect file says.
for c in "$TESTS"/checks/*/; do
  c=${c%/}; name=checks/${c##*/}
  # The edge cases run above, in their own section.
  case ${c##*/} in edge-*) continue ;; esac
  copy_site "$name"; overlay "$name" "$c"
  build "$name" "$c/env"; rc=$?
  log=$OUT/$name/log
  why=""
  [ $rc -ne 0 ] || why="the build passed"
  while IFS= read -r e; do
    t=${e#? }
    case "$e" in
      "+ "*) grep -qF -- "$t" "$log" || why="${why:+$why; }missing: $t" ;;
      "- "*) ! grep -qF -- "$t" "$log" || why="${why:+$why; }unexpected: $t" ;;
    esac
  done < "$c/expect"
  if [ -z "$why" ]; then ok "$name" "failed as expected: $(grep -m1 '^+ ' "$c/expect" | cut -c3-)"
  else bad "$name" "$why" "$log"; fi
done

echo
echo "test-site: $pass passed, $fail failed"
[ $fail -eq 0 ]
