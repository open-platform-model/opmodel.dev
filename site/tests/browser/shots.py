"""Screenshots of the built site (task shots).

Every page of the default version that draws a figure (a <figure
class="opm-fig"> holding one role="img": a diagram of page elements or an
older SVG drawing) gets each drawn figure shot in six variants, into
site/.shots/<page>/<n>-<variant>.png, where <n> counts only drawn figures in
page order (a figure that is not drawn yet takes no number). The extras (the
landing, a docs page, the 404 page, the open search palette and two section
pages with their child cards, the generated Reference pages the version has
(cli, a cli command, definitions, the controller reference and a kind page, the library), the Enhancements section's page, graph, a
draft entry, its decisions and an archived entry, the Roadmap, and the Catalogs section's
page, newest landing, a member with a spec block, a kind index, the edge
landing and, with a version history, the members with the most badges and the
longest change list, and the open segment switch on the member, into site/.shots/catalog-switch/)
get a viewport shot per variant, into site/.shots/<page>/page-<variant>.png
(a catalog page with a "Changes in" or "What changed" section, with a version
history, also one scrolled to it, changes-<variant>.png or
history-<variant>.png). The
sized extras (SIZED_EXTRAS: a tablet width, for example) get one viewport
shot per theme at their own size, into site/.shots/<page>/<name>-<theme>.png.
On every page of the default version that holds a direction note, the
first one is shot as an element, into
site/.shots/direction/<page>/note-<variant>.png. Each version's footer stamp
(build-stamp.json lists the versions) is shot as
an element, into site/.shots/<version>_docs/stamp-<variant>.png. With two or
more versions, two more extras: the open version switch (site/.shots/switch/)
and a page of a version that is not the default, which carries the outdated
bar.
site/.shots/ is replaced on every run.

The variants: light and dark at desktop width, the two cases where the site's
theme switch and the OS setting disagree, and light and dark at phone width.

It also measures the figures (figure_checks.py), and the run fails when
- at phone width, a page with a figure scrolls sideways, or a figure has text
  under 9 px;
- at either width, something in a diagram is cut off, not shown or sticks out of its
  box, an arrow does not lead from one box into another, a command moves
  something the wrong way (MOVES), an arrow joins the wrong boxes (INTO), or
  your 3 is not marked yellow as often as it must be (THREES);
- a page draws an older figure that is not one of the three kept ones;
- a diagram at 1280 is still stacked as on the phone, or the landing's is not
  stacked, or breaks a rule above, at some width (LANDING_WIDTHS);
- the landing or Start here draws no diagram, or its first one does not show
  the yellow 3 twice, where you write it and where it arrives;
- a figure's colours do not follow the theme switch;
- one of the three figures that no page of the story uses looks different from
  before (OLD_FIGURES), on a page of an older version when the default one does
  not draw it.
The rules about diagrams, their layout and their colours first prove, on a
diagram broken for each, that they can fail (canary). The page rules do not:
the older drawings, the diagram that opens a page, the feature cards.
"""

import hashlib
import shutil
import sys

from playwright.sync_api import sync_playwright

from figure_checks import (BESIDE, COLOURS, DIAGRAMS, FIGURES, LOOK, MEASURE, MIN_TEXT_PX, NOT_STACKED, OLD_FIGURES,
                           SIDEWAYS, TIGHT, YELLOW_THREES, canary, colour_problems, measure, turned)
from qa_common import PUBLIC, SITE, catalog_pages, default_version, direction_pages, enhancement_pages, new_page, roadmap_pages, serve, slug, versions, wait_for_diagrams

OUT = SITE / ".shots"

VARIANTS = [
    # name, viewport width, site theme switch, OS colour scheme, phone
    ("light", 1280, "light", "light", False),
    ("dark", 1280, "dark", "dark", False),
    ("switch-dark-os-light", 1280, "dark", "light", False),
    ("switch-light-os-dark", 1280, "light", "dark", False),
    ("phone-light", 390, "light", "light", True),
    ("phone-dark", 390, "dark", "dark", True),
]

# Viewport shots at a size of their own, one entry each, in light and dark,
# into site/.shots/<page>/<name>-<theme>.png:
#   (url under the version, name, width, height, phone, action before the shot)
SIZED_EXTRAS = [
    # Between 48rem and 80rem the rail is hidden and the current page's h2
    # list sits under its sidebar entry.
    ("/docs/start/quickstart/", "tablet", 1024, 768, False, None),
    # The phone menu, opened: it starts at the section root.
    ("/docs/start/quickstart/", "drawer", 390, 844, True, "drawer"),
    # The landing on a wide desktop.
    ("/", "wide", 1440, 900, False, None),
]

# The landing's first screen: at these desktop sizes the first feature card
# starts inside the window, and the hero figure's smallest text stays at
# MIN_TEXT_PX or more at its rendered size.
LANDING_FOLD = [(1280, 900), (1440, 900)]

# The landing's diagram is stacked at every width: beside the headline, and
# below it on a window that has room for more.
LANDING_WIDTHS = [390, 700, 900, 1280, 1440]

# The pages whose first figure is a diagram that follows the 3.
START = "/docs/start/"

# Sticky and fixed elements (the navbar) would cover the top of a tall figure
# in an element screenshot. They are hidden, not made static: a static copy
# of the off-canvas mobile sidebar would take the phone's width from the page.
UNSTICK = """() => {
  for (const el of document.querySelectorAll('*')) {
    const p = getComputedStyle(el).position
    if (p === 'fixed' || p === 'sticky') el.style.visibility = 'hidden'
  }
}"""

def figure_pages(version):
    pages = []
    for html in sorted((PUBLIC / version).rglob("index.html")):
        if "pagefind" in html.parts:
            continue
        text = html.read_text(errors="ignore")
        if "<figure" in text and "role=img" in text.replace('"', ""):
            pages.append("/" + html.parent.relative_to(PUBLIC).as_posix() + "/")
    return pages


def shoot_sized_extras(browser, base, version, errors):
    """The SIZED_EXTRAS entries, each in light and dark."""
    for path, name, width, height, phone, action in SIZED_EXTRAS:
        url = f"/{version}{path}"
        folder = OUT / slug(url)
        folder.mkdir(parents=True, exist_ok=True)
        for theme in ("light", "dark"):
            page = new_page(browser, width, theme, theme, phone)
            page.set_viewport_size({"width": width, "height": height})
            page.on("pageerror", lambda e, u=url: errors.append(f"{u}: {e}"))
            page.goto(base + url, wait_until="networkidle")
            if action == "drawer":
                page.locator(".hextra-hamburger-menu").click()
                page.wait_for_timeout(400)
            page.screenshot(path=str(folder / f"{name}-{theme}.png"))
            page.context.close()
        print(f"{url}: {name} {width}x{height} x 2 themes -> .shots/{slug(url)}/")


def shoot_direction(browser, base, version, errors):
    """Each page's first direction note in six variants, as an element, into
    site/.shots/direction/<page>/note-<variant>.png."""
    urls = direction_pages(version)
    if not urls:
        print("no direction note in this build")
    for url in urls:
        folder = OUT / "direction" / slug(url)
        folder.mkdir(parents=True, exist_ok=True)
        for variant, width, theme, scheme, phone in VARIANTS:
            page = new_page(browser, width, theme, scheme, phone)
            page.on("pageerror", lambda e, u=url: errors.append(f"{u}: {e}"))
            page.goto(base + url, wait_until="networkidle")
            page.evaluate(UNSTICK)
            page.locator(".opm-direction").first.screenshot(path=str(folder / f"note-{variant}.png"))
            page.context.close()
        print(f"{url}: direction note x {len(VARIANTS)} variants -> .shots/direction/{slug(url)}/")


def old_problems(url, title, seen):
    """What is wrong with an older figure: seen is its LOOK in light and dark."""
    digest = hashlib.sha256("".join(seen).encode()).hexdigest()[:16]
    if digest == OLD_FIGURES[title]:
        return []
    return [f"{url}: the figure {title!r} does not look as before (digest {digest}, not {OLD_FIGURES[title]})"]


def check_old_figures(browser, base, others, titles):
    """The OLD_FIGURES that no page of the default version draws, on the first
    page of another version that does; one that no version draws is named, and
    is not compared. Returns the failures as strings."""
    failures = []
    for title in sorted(titles):
        url = next((u for v in others for u in figure_pages(v)
                    if f"<title>{title}</title>" in (PUBLIC / u.strip("/") / "index.html").read_text(errors="ignore")), None)
        if not url:
            print(f"the older figure {title!r} is on no page of any version: not compared")
            continue
        seen = []
        for theme in ("light", "dark"):
            page = new_page(browser, 1280, theme, theme)
            page.goto(base + url, wait_until="networkidle")
            seen.append(page.locator(FIGURES).filter(has=page.locator("svg > title", has_text=title)).first.evaluate(LOOK))
            page.context.close()
        print(f"{url}: the older figure {title!r}, which the default version does not draw")
        failures += old_problems(url, title, seen)
    return failures


def check_landing(browser, base, version):
    """LANDING_FOLD on the landing; returns the failures as strings."""
    failures = []
    url = f"/{version}/"
    for width, height in LANDING_FOLD:
        page = new_page(browser, width, "light", "light")
        page.set_viewport_size({"width": width, "height": height})
        page.goto(base + url, wait_until="networkidle")
        top = page.evaluate("() => document.querySelector('.hextra-feature-card').getBoundingClientRect().top")
        figure = page.locator(FIGURES).first
        px = figure.evaluate(MEASURE)["min"] if figure.count() else None
        page.context.close()
        text = "no figure" if px is None else f"smallest figure text {px:.1f} px"
        print(f"{url} at {width}x{height}: first feature card at y={top:.0f}, {text}")
        if top >= height:
            failures.append(f"{url} at {width}x{height}: the first feature card starts at y={top:.0f}, below the fold")
        if px is not None and px < MIN_TEXT_PX:
            failures.append(f"{url} at {width}x{height}: figure text {px:.1f} px, under {MIN_TEXT_PX} px")
    return failures


def check_story(browser, base, version):
    """The landing and Start here open with a diagram that shows the yellow 3
    twice; the landing's is stacked and whole at LANDING_WIDTHS. Returns the failures as
    strings."""
    failures = []
    for path in ("/", START):
        url = f"/{version}{path}"
        page = new_page(browser, 1280, "light", "light")
        page.goto(base + url, wait_until="networkidle")
        drawn = page.locator(DIAGRAMS).count()
        page.context.close()
        if not drawn:
            failures.append(f"{url}: draws no diagram ({DIAGRAMS})")
            continue
        for theme in ("light", "dark"):
            page = new_page(browser, 1280, theme, theme)
            page.goto(base + url, wait_until="networkidle")
            threes = page.locator(DIAGRAMS).first.evaluate(YELLOW_THREES)
            page.context.close()
            if threes != 2:
                failures.append(f"{url} in {theme}: a yellow 3 stands {threes} time(s) in the first diagram, not twice")
        if path == "/":
            for width in LANDING_WIDTHS:
                page = new_page(browser, width, "light", "light", width < 640)
                page.goto(base + url, wait_until="networkidle")
                diagram = page.locator(DIAGRAMS).first
                for x in diagram.evaluate(NOT_STACKED):
                    failures.append(f"{url} at {width}: the landing's diagram is not stacked, {x}")
                failures += [f"{url} at {width}: {x}" for x in measure(diagram)["problems"]]
                page.context.close()
    return failures


def main():
    version = default_version()
    base = serve()
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True)
    pages = figure_pages(version)
    extras = [
        (f"/{version}/", "landing", None),
        (f"/{version}/docs/start/quickstart/", "docs page", None),
        (f"/{version}/404.html", "404 page", None),
        (f"/{version}/docs/", "search", "search"),
        (f"/{version}/docs/", "section cards", None),
        (f"/{version}/docs/operating/", "section cards", None),
        (f"/{version}/docs/reference/", "reference tab", None),
    ]
    # The generated Reference, one page per producing repository, where the
    # version has it (its docs bundle).
    for ref in ("cli/", "cli/opm-module/", "definitions/", "controller/", "controller/moduleinstance/", "library/"):
        if (PUBLIC / version / "docs" / "reference" / ref / "index.html").is_file():
            extras.append((f"/{version}/docs/reference/{ref}", "reference page", None))
    # The Enhancements section, outside every version: its page, the graph, a
    # draft entry with its decisions and an archived entry.
    extras += [(url, "enhancements page", None) for url in enhancement_pages()]
    # The Roadmap, outside every version.
    extras += [(url, "roadmap", None) for url in roadmap_pages()]
    # The Catalogs section, outside every version: its page, the newest
    # minor's landing, a member page with a spec block, a kind index and the
    # edge landing (none without the section).
    cat_pages = catalog_pages()
    extras += [(url, "catalog page", None) for url in cat_pages]
    # The segment switch, open, on the member page (the third catalog page).
    if len(cat_pages) > 2:
        extras.append((cat_pages[2], "catalog switch, open", "catalog-switch"))
    listed = versions()
    others = [name for name, is_default in listed if not is_default]
    if others:
        extras += [
            (f"/{version}/docs/", "version switch, open", "switch"),
            (f"/{others[0]}/docs/start/quickstart/", "outdated bar", None),
        ]
    failures = []
    errors = []
    compared = set()
    with sync_playwright() as p:
        browser = p.chromium.launch()
        failures += canary(browser, base, f"/{version}{START}")
        for url in pages:
            name = slug(url)
            (OUT / name).mkdir(parents=True, exist_ok=True)
            count = 0
            beside, colours, looks = {}, {}, {}
            for variant, width, theme, scheme, phone in VARIANTS:
                page = new_page(browser, width, theme, scheme, phone)
                page.on("pageerror", lambda e, u=url: errors.append(f"{u}: {e}"))
                page.goto(base + url, wait_until="networkidle")
                page.evaluate(UNSTICK)
                figures = page.locator(FIGURES)
                count = figures.count()
                for i in range(count):
                    fig = figures.nth(i)
                    fig.screenshot(path=str(OUT / name / f"{i + 1}-{variant}.png"))
                    where = f"{url} figure {i + 1} at {width}"
                    if not phone:
                        colours.setdefault(i, {})[variant] = fig.evaluate(COLOURS)
                    if variant in ("light", "phone-light"):
                        m = measure(fig)
                        print(f"{where}: smallest text {m['min']:.1f} px")
                        if phone and m["min"] < MIN_TEXT_PX and not m["problems"]:
                            failures.append(f"{where}: text {m['min']:.1f} px, under {MIN_TEXT_PX} px")
                        failures += [f"{where}: {x}" for x in m["problems"]]
                        beside.setdefault(i, {})[phone] = fig.evaluate(BESIDE)
                    if variant in ("light", "dark"):
                        title = fig.locator("svg > title")
                        if variant == "light" and title.count() and title.first.text_content() not in OLD_FIGURES:
                            failures.append(f"{url} figure {i + 1}: {title.first.text_content()!r} is still an older drawing, not a diagram")
                        if title.count() and title.first.text_content() in OLD_FIGURES:
                            looks.setdefault(title.first.text_content(), []).append(fig.evaluate(LOOK))
                if variant == "phone-light" and page.evaluate(SIDEWAYS) > 1:
                    failures.append(f"{url} at {width}: the page scrolls sideways by {page.evaluate(SIDEWAYS)} px")
                diagrams = [i for i in range(count) if figures.nth(i).evaluate(f"f => f.matches('{DIAGRAMS}')")]
                page.context.close()
            for width, size in TIGHT:
                page = new_page(browser, width, "light", "light", True)
                page.goto(base + url, wait_until="networkidle")
                page.add_style_tag(content=f"html {{ font-size: {size} }}")
                page.evaluate(UNSTICK)
                diagram = page.locator(DIAGRAMS)
                for i in range(diagram.count()):
                    failures += [f"{url} {diagram.nth(i).get_attribute('data-title')!r} at {width}, text {size}: {x}"
                                 for x in measure(diagram.nth(i))["problems"]]
                # A page's own text or code can be too wide at large text;
                # only what the diagrams add to that is a fault here.
                if diagram.count():
                    wide = page.evaluate(SIDEWAYS)
                    page.add_style_tag(content=f"{DIAGRAMS} {{ display: none }}")
                    if wide - page.evaluate(SIDEWAYS) > 1:
                        failures.append(f"{url} at {width}, text {size}: a diagram makes the page scroll sideways by {wide} px")
                page.context.close()
            for i in range(count):
                failures += [f"{url} figure {i + 1}: {x}" for x in colour_problems(colours[i])]
                if i in diagrams and url != f"/{version}/" and not turned(beside[i][True], beside[i][False]):
                    failures.append(f"{url} figure {i + 1} at 1280: the diagram is still stacked")
            for title, seen in looks.items():
                failures += old_problems(url, title, seen)
                compared.add(title)
            print(f"{url}: {count} figure(s) x {len(VARIANTS)} variants -> .shots/{name}/")
        failures += check_old_figures(browser, base, others, set(OLD_FIGURES) - compared)
        for url, what, kind in extras:
            name = kind if kind in ("search", "switch", "catalog-switch") else slug(url.replace("404.html", "404"))
            (OUT / name).mkdir(parents=True, exist_ok=True)
            for variant, width, theme, scheme, phone in VARIANTS:
                page = new_page(browser, width, theme, scheme, phone)
                page.on("pageerror", lambda e, u=url: errors.append(f"{u}: {e}"))
                page.goto(base + url, wait_until="networkidle")
                wait_for_diagrams(page)
                if kind == "search":
                    page.locator("[data-search-open]:visible").first.click()
                    page.locator("input.hextra-search-input").fill("module")
                    page.wait_for_selector('#hextra-search-results a[role="option"]', timeout=10000)
                    page.wait_for_timeout(300)
                if kind in ("switch", "catalog-switch"):
                    page.locator(".opm-version-toggle:visible").first.click()
                    page.wait_for_selector(".opm-version .hextra-nav-menu-items:visible", timeout=5000)
                    page.wait_for_timeout(300)
                page.screenshot(path=str(OUT / name / f"page-{variant}.png"))
                # A catalog page's "Changes in" or "What changed" section sits
                # at the page end: one more viewport shot with its heading at
                # the top.
                for part, anchor in (("changes", "changes-in-"), ("history", "what-changed")):
                    heading = page.locator(f".content h2:has([id^='{anchor}'])")
                    if heading.count():
                        heading.first.evaluate("e => window.scrollTo(0, e.getBoundingClientRect().top + window.scrollY - 80)")
                        page.wait_for_timeout(100)
                        page.screenshot(path=str(OUT / name / f"{part}-{variant}.png"))
                page.context.close()
            print(f"{url}: {what} x {len(VARIANTS)} variants -> .shots/{name}/")
        for v, _ in listed:
            url = f"/{v}/docs/"
            name = slug(url)
            (OUT / name).mkdir(parents=True, exist_ok=True)
            for variant, width, theme, scheme, phone in VARIANTS:
                page = new_page(browser, width, theme, scheme, phone)
                page.on("pageerror", lambda e, u=url: errors.append(f"{u}: {e}"))
                page.goto(base + url, wait_until="networkidle")
                page.locator(".opm-build-stamp").first.screenshot(path=str(OUT / name / f"stamp-{variant}.png"))
                page.context.close()
            print(f"{url}: footer stamp x {len(VARIANTS)} variants -> .shots/{name}/")
        shoot_sized_extras(browser, base, version, errors)
        shoot_direction(browser, base, version, errors)
        failures += check_landing(browser, base, version)
        failures += check_story(browser, base, version)
        browser.close()
    for e in errors:
        print(f"page error: {e}")
    for f in failures:
        print(f"FAIL {f}")
    if failures:
        print(f"shots: FAILED, {len(failures)} problem(s)")
        return 1
    if errors:
        print(f"shots: FAILED, {len(errors)} JavaScript error(s)")
        return 1
    print(f"shots: OK, {len(pages)} figure page(s), {len(extras)} extras in {version} and {len(listed)} footer stamp(s) -> site/.shots/")
    return 0


if __name__ == "__main__":
    sys.exit(main())
