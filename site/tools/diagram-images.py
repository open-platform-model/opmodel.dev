"""Makes the image files of the diagrams (task diagrams:images).

Runs in the QA image (site/tests/browser/Dockerfile) with the repo at
/work/repo and no network, over the test site that run-in-image.sh
diagram-images has just built: only its start page draws every diagram, also
those that no page of the real site uses yet. Each diagram is shot as a
desktop reader sees it, with its caption, on the background of the page, in
light and dark and at double scale, into
site/diagram-images/<name>-<theme>.png. The landing's diagram comes from the
landing: it has one form at every width and no caption.

The pictures are committed and never hand-edited, and no page shows them.
"""

import pathlib
import re
import sys

from playwright.sync_api import sync_playwright

SITE = pathlib.Path("/work/repo/site")
sys.path.insert(0, str(SITE / "tests" / "browser"))
from figure_checks import DIAGRAMS, NOT_STACKED  # noqa: E402
from qa_common import serve  # noqa: E402

OUT = SITE / "diagram-images"
LANDING = "landing-overview"
WIDTH = 1280
SCALE = 2
MARGIN = 16

# Only the diagram and the page's background stay visible; hiding by
# visibility moves nothing.
ALONE = """(figure) => {
  document.querySelectorAll('[data-alone]').forEach(f => f.removeAttribute('data-alone'))
  figure.setAttribute('data-alone', '')
}"""
ALONE_CSS = "body * { visibility: hidden !important } [data-alone], [data-alone] * { visibility: visible !important }"


def titles():
    """{name: the title its shortcode passes to the frame}, one per body."""
    out = {}
    for body in sorted((SITE / "layouts/_partials/opm/diagrams").glob("*.html")):
        if body.stem == "arrow":
            continue
        code = SITE / "layouts/_shortcodes/opm" / body.name
        found = re.search(r'"title" "([^"]+)"', code.read_text()) if code.is_file() else None
        if not found:
            raise SystemExit(f"diagrams:images: FAILED, no shortcode with a title for {body.name}")
        out[body.stem] = found.group(1)
    return out


def main():
    base = serve(SITE / ".check" / "diagram-images" / "public")
    names = titles()
    problems, shots = [], {}
    with sync_playwright() as p:
        browser = p.chromium.launch()
        for theme in ("light", "dark"):
            ctx = browser.new_context(viewport={"width": WIDTH, "height": 900}, color_scheme=theme, device_scale_factor=SCALE)
            ctx.add_init_script(f"localStorage.setItem('color-theme', '{theme}')")
            for url, here in (("/v1.0/docs/start/", [n for n in names if n != LANDING]), ("/v1.0/", [LANDING])):
                page = ctx.new_page()
                page.goto(base + url, wait_until="networkidle")
                page.add_style_tag(content=ALONE_CSS)
                page.evaluate("document.fonts.ready.then(() => 1)")
                loaded = page.evaluate("[...document.fonts].filter(f => f.status === 'loaded').map(f => f.family.replaceAll('\"', '').toLowerCase())")
                if not {"geist", "geist mono"} <= set(loaded):
                    problems.append(f"{url} {theme}: fonts not loaded: {loaded}")
                if page.evaluate("document.documentElement.classList.contains('dark')") != (theme == "dark"):
                    problems.append(f"{url}: not in the {theme} theme")
                for name in here:
                    fig = page.locator(f'{DIAGRAMS}[data-title="{names[name]}"]')
                    if fig.count() != 1:
                        problems.append(f"{name}: {fig.count()} diagrams with its title on {url}")
                        continue
                    if name != LANDING and not fig.evaluate(NOT_STACKED):
                        problems.append(f"{name}: stacked, so this is not its desktop form")
                    fig.evaluate(ALONE)
                    box = fig.bounding_box()
                    shots[f"{name}-{theme}.png"] = page.screenshot(full_page=True, animations="disabled", clip={
                        "x": box["x"] - MARGIN, "y": box["y"] + page.evaluate("scrollY") - MARGIN,
                        "width": box["width"] + 2 * MARGIN, "height": box["height"] + 2 * MARGIN})
        browser.close()
    if problems:
        print("\n".join(f"  {x}" for x in problems))
        print("diagrams:images: FAILED, no picture written")
        return 1
    OUT.mkdir(exist_ok=True)
    changed = [n for n, png in shots.items() if not (OUT / n).is_file() or (OUT / n).read_bytes() != png]
    for old in OUT.glob("*.png"):
        if old.name not in shots:
            old.unlink()
            print(f"  removed {old.name}: no diagram has this name")
    for name in changed:
        (OUT / name).write_bytes(shots[name])
        print(f"  {name}")
    size = sum(len(png) for png in shots.values()) / 1e6
    print(f"diagrams:images: OK -> site/diagram-images/ ({len(shots)} pictures, {size:.1f} MB, {len(changed)} changed)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
