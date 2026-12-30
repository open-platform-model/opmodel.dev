"""The Roadmap page (/roadmap/) as a reader sees it, and the menu with its tab.

It runs on the built site, so on the real roadmap and the real enhancements,
and it knows no text of the roadmap file: the words can change without this
check. test-site.sh holds the page's content on a fixture, and
roadmap_details.py opens the cards.

- check_places: at 1280 px every card lies in the row and under the stage that
  fit what it says (Released in under the first stage and nowhere else, Idea
  only under the last, No design yet only between), and no card is cut off.
- check_status: each card with a button says the status that the page behind
  the button has, and the steps of the enhancements data (site/.bundles/). A
  card with an issue in place of an enhancement says Draft or Accepted, counts
  no steps, and its button and the one in its details name and open one issue.
- check_key: the key gives each word one look, a card's word has the look of
  the key, and the looks are amber, blue, green and dashed without a fill.
- check_banner: the status banner on the Enhancements pages has the fill, the
  line and the text colour of the roadmap's label, for each status in both
  themes, and its words are readable on it. It opens a page of each status
  that an entry has; a status that no entry has is set on a banner by hand.
- check_grey: nothing on the roadmap but the status labels has a colour, the
  details of the closed cards included.
- check_dates: no day, month, quarter or year ahead stands on the page.
- check_phone: at 390 and 320 px nothing scrolls sideways or is cut off.
- check_widths: between a phone and a wide window no card is too narrow for
  what it holds.
- check_menu: on a page of each kind, from the width at which the menu shows
  its tabs, the tabs stand on one line, inside the window and off each other.

A card is an element with data-item=<its id>. The table, its rows and its
headers are found by their roles. check_grey, check_phone and check_menu also
prove, on a page broken for it, that they can fail."""

import datetime
import json
import re
import sys

from playwright.sync_api import sync_playwright

from figure_checks import SIDEWAYS, contrast
from qa_common import SITE, catalog_pages, default_version, enhancement_pages, new_page, roadmap_pages, serve

URL = "/roadmap/"
CARDS = "main [data-item]"
NO_DESIGN = ("Idea", "No design yet")
ISSUES = "https://github.com/open-platform-model/.github/issues/"
KEY = {  # the word: what the key says beside it, the look it has
    "Idea": ("no design yet", "dashed"),
    "Draft": ("being designed", "amber"),
    "Accepted": ("agreed, and ready to build", "blue"),
    "Delivered": ("built", "green"),
    "Released": ("in a version you can install", "green"),
}
# Every status an enhancement can have, and its colour everywhere on the site.
STATUS = {"draft": "amber", "accepted": "blue", "delivered": "green", "rejected": "grey", "superseded": "grey", "withdrawn": "grey"}
BANNER = ".opm-enh-status"
# From md (48rem = 768 px) the navbar shows the tabs; below it the phone menu does.
MENU_WIDTHS = [768, 780, 800, 820, 850, 880, 912, 960, 1000, 1024, 1060, 1100, 1280, 1536]
MONTHS = "January February March April May June July August September October November December".split()

# The fill of an element as red, green, blue and alpha (0 to 255), whatever
# colour space the stylesheet names, with its border style and its colours as
# written, to compare two elements.
LOOK = """(e) => {
  const s = getComputedStyle(e)
  const c = document.createElement('canvas').getContext('2d', { willReadFrequently: true })
  c.fillStyle = s.backgroundColor
  c.fillRect(0, 0, 1, 1)
  return { fill: [...c.getImageData(0, 0, 1, 1).data], dashed: s.borderTopStyle === 'dashed',
           all: [s.backgroundColor, s.borderTopColor, s.borderTopStyle, s.color].join(' | ') }
}"""

# The three colours of a status on an element, whose line is at its left side:
# red, green, blue and alpha, so that two ways to write a colour compare equal.
# seen is the fill as it shows on the page, because some greys of the dark theme
# are a thin white, too thin to tell its hue by itself.
COLOURS = """(e) => {
  const s = getComputedStyle(e)
  const c = document.createElement('canvas').getContext('2d', { willReadFrequently: true })
  const rgba = (...colours) => {
    c.clearRect(0, 0, 1, 1)
    for (const colour of colours) { c.fillStyle = colour; c.fillRect(0, 0, 1, 1) }
    return [...c.getImageData(0, 0, 1, 1).data]
  }
  const page = document.documentElement.classList.contains('dark') ? '#000' : '#fff'
  return { fill: rgba(s.backgroundColor), line: rgba(s.borderLeftColor), text: rgba(s.color), seen: rgba(page, s.backgroundColor) }
}"""

# What has a colour in main, outside the status labels: each element with its
# ::before and ::after, and the ones that do not show, because they may open.
COLOURED = """(main) => {
  const c = document.createElement('canvas').getContext('2d', { willReadFrequently: true })
  const coloured = (colour) => {
    for (const layer of ['#808080', colour]) { c.fillStyle = layer; c.fillRect(0, 0, 1, 1) }
    const [r, g, b] = c.getImageData(0, 0, 1, 1).data
    return Math.max(r, g, b) - Math.min(r, g, b) > 8
  }
  const found = new Set()
  for (const e of [main, ...main.querySelectorAll('*')]) {
    if (e.closest('.opm-status')) continue
    for (const part of ['', '::before', '::after']) {
      const s = getComputedStyle(e, part || null)
      if (part && s.content === 'none') continue
      const seen = { text: s.color, fill: s.backgroundColor, picture: s.backgroundImage, shadow: s.boxShadow }
      for (const side of ['Top', 'Right', 'Bottom', 'Left']) if (parseFloat(s[`border${side}Width`])) seen[`${side.toLowerCase()} line`] = s[`border${side}Color`]
      if (e instanceof SVGElement) Object.assign(seen, { 'svg fill': s.fill, 'svg line': s.stroke })
      for (const [what, value] of Object.entries(seen))
        for (const colour of value.match(/[a-z]+\\([^()]*\\)|#[0-9a-f]+/gi) || [])
          if (CSS.supports('color', colour) && coloured(colour)) found.add(`the ${what} of ${e.localName}${e.classList.length ? '.' + e.classList[0] : ''}${part} is ${colour}`)
    }
  }
  return [...found]
}"""

# The words of an element that show, with a space between two pieces that
# stand apart only by their style.
WORDS = """(e) => {
  const walk = document.createTreeWalker(e, NodeFilter.SHOW_TEXT), words = []
  while (walk.nextNode()) if (walk.currentNode.parentElement.checkVisibility()) words.push(walk.currentNode.data)
  return words.join(' ').replace(/\\s+/g, ' ').trim()
}"""

# The cards that are wider than the window or whose content is wider than they are.
CUT = """(cards) => cards.filter(c => {
  const r = c.getBoundingClientRect()
  return r.width === 0 || r.left < 0 || r.right > document.documentElement.clientWidth + 1 || c.scrollWidth > c.clientWidth + 1
}).map(c => c.dataset.item)"""

# What is wrong with the navbar: its links and buttons that show, from left to right.
MENU = """() => {
  const nav = document.querySelector('.hextra-nav-container nav')
  const items = [...nav.querySelectorAll('a, button')].map(e => ({ e, r: e.getBoundingClientRect(), name: (e.innerText.replace(/\\s+/g, ' ') || e.title || e.getAttribute('aria-label') || '').trim() }))
    .filter(x => x.r.width > 1 && x.r.height > 1 && getComputedStyle(x.e).visibility !== 'hidden')
    .sort((a, b) => a.r.left - b.r.left)
  const wrong = []
  const box = nav.getBoundingClientRect()
  // The title and the switch beside it, squeezed into each other.
  const brand = nav.querySelector('.opm-brand')
  if ([brand, ...brand.children].some(e => e.scrollWidth > e.clientWidth + 1)) wrong.push('the title and the version do not fit')
  for (const [i, x] of items.entries()) {
    if (x.r.left < -0.5 || x.r.right > document.documentElement.clientWidth + 0.5) wrong.push(`"${x.name}" leaves the window`)
    if (x.r.top < box.top - 1 || x.r.bottom > box.bottom + 1) wrong.push(`"${x.name}" leaves the bar`)
    const next = items[i + 1]
    if (next && next.r.left < x.r.right - 9 && !x.e.contains(next.e) && !next.e.contains(x.e)) wrong.push(`"${x.name}" and "${next.name}" overlap`)
    // The title, the version and the tabs: not the hint in the search box, not the words for a screen reader.
    if (x.e.matches('[data-search-open]')) continue
    const lines = [], walk = document.createTreeWalker(x.e, NodeFilter.SHOW_TEXT)
    while (walk.nextNode()) {
      const range = document.createRange()
      range.selectNodeContents(walk.currentNode)
      lines.push(...[...range.getClientRects()].filter(r => r.width > 1 && r.height > 1 && walk.currentNode.parentElement.getBoundingClientRect().width > 1))
    }
    if (lines.some(a => lines.some(b => b.top >= a.bottom - 1))) wrong.push(`"${x.name}" wraps`)
  }
  return { wrong, tabs: items.map(x => x.name) }
}"""


def report(name, problems, good):
    for m in problems:
        print(f"FAIL roadmap {name}: {m}")
    if not problems:
        print(f"ok   roadmap {name}: {good}")
    return len(problems)


def opened(browser, base, url, width, theme="light", phone=False):
    page = new_page(browser, width, theme, theme, phone)
    page.goto(base + url, wait_until="networkidle")
    return page


def plain(text):
    return re.sub(r"\s+", " ", text).strip()


def word_of(card):
    """The word that a card says about where it stands, or None."""
    found = re.search(r"\b(Released in [0-9]+\.[0-9]+|Idea|No design yet|Draft|Accepted|Delivered|Rejected|Superseded|Withdrawn)\b", card.evaluate(WORDS))
    return found.group(1) if found else None


def cards_of(page):
    return [(c.get_attribute("data-item"), c) for c in page.locator(CARDS).all()]


def check_places(browser, base):
    page = opened(browser, base, URL, 1280)
    problems = []
    cards = cards_of(page)
    heads = [h.bounding_box() for h in page.get_by_role("columnheader").all()]
    rows = [h.bounding_box() for h in page.get_by_role("rowheader").all()]
    if not cards:
        problems.append("the page shows no card")
    if len(heads) != 5 or len(rows) != 4:
        problems.append(f"the table has {len(heads)} column and {len(rows)} row headers, want the rows' own and four stages, and four rows")
    else:
        for name, card in cards:
            b = card.bounding_box()
            x, y = b["x"] + b["width"] / 2, b["y"] + b["height"] / 2
            column = [i for i, h in enumerate(heads) if h["x"] <= x <= h["x"] + h["width"]]
            row = [i for i, h in enumerate(rows) if h["y"] <= y <= h["y"] + h["height"]]
            if len(row) != 1 or len(column) != 1 or column == [0]:
                problems.append(f"{name} lies in no cell of the table")
                continue
            word = word_of(card)
            fits = {"Released": [1], "Idea": [4], "No": [2, 3]}.get((word or "").split(" ")[0], [2, 3, 4])
            if not word or column[0] not in fits:
                problems.append(f"{name} says {word!r} under stage {column[0]} of 4")
    names = [n for n, _ in cards]
    problems += [f"{n} stands on the page twice" for n in sorted({n for n in names if names.count(n) > 1})]
    problems += [f"{n} is cut off" for n in page.locator(CARDS).evaluate_all(CUT)]
    page.context.close()
    return report("places", problems, f"{len(cards)} cards, each in its row and under a stage that fits its word")


def check_status(browser, base):
    entries = {e["id"]: e for e in json.loads((SITE / ".bundles/enhancements/edge/data/enhancements.json").read_text())["entries"]}
    page = opened(browser, base, URL, 1280)
    problems, behind, issues = [], {}, 0
    for name, card in cards_of(page):
        word = word_of(card)
        text = card.evaluate(WORDS)
        buttons = [b for b in card.get_by_role("link").all() if re.fullmatch(r"Enhancement [0-9]{4}", b.inner_text().strip())]
        issue = [b for b in card.get_by_role("link").all() if re.fullmatch(r"Issue [0-9]+", b.inner_text().strip())]
        if issue:
            issues += 1
            number = issue[0].inner_text().strip().split()[-1]
            inside = page.locator(f'[data-details="{name}"] a[href*="/issues/"]')
            if len(issue) > 1 or buttons:
                problems.append(f"{name} has more than one button")
            if word not in ("Draft", "Accepted") and not (word or "").startswith("Released"):
                problems.append(f"{name} says {word!r}, and has a button to issue {number}")
            if re.search(r"[0-9]+ of [0-9]+ steps", text):
                problems.append(f"{name} counts steps, and an issue has none")
            if issue[0].get_attribute("href") != ISSUES + number:
                problems.append(f"the button Issue {number} of {name} leads to {issue[0].get_attribute('href')}")
            if inside.count() != 1 or inside.get_attribute("href") != ISSUES + number or plain(inside.text_content()) != f"Open issue {number}":
                problems.append(f"the details of {name} have no one button Open issue {number} that leads there")
            continue
        if not buttons:
            if word not in NO_DESIGN and not (word or "").startswith("Released"):
                problems.append(f"{name} says {word!r}, and has no button")
            continue
        number = buttons[0].inner_text().strip()[-4:]
        behind[name] = (word, number, buttons[0].get_attribute("href"))
        progress = entries.get(number, {}).get("progress") or {}
        steps = f'{progress["done"]} of {progress["total"]} steps' if progress.get("total") else None
        if word in NO_DESIGN:
            problems.append(f"{name} says {word!r}, and has a button to {number}")
        if steps and steps not in text:
            problems.append(f"{name} does not say {steps}")
        if not steps and re.search(r"[0-9]+ of [0-9]+", text):
            problems.append(f"{name} counts steps, and {number} has none")
    if not behind:
        problems.append("no card has a button to its enhancement")
    for name, (word, number, href) in behind.items():
        page.goto(base + href, wait_until="networkidle")
        banner = page.locator(".opm-enh-status")
        status = banner.get_attribute("data-status") if banner.count() else None
        if not page.url.endswith(f"/enhancements/{number}/") or not status:
            problems.append(f"the button of {name} leads to {page.url}, not to enhancement {number}")
        elif not (word or "").startswith("Released") and word != status.capitalize():
            problems.append(f"{name} says {word!r}, and enhancement {number} is {status}")
    page.context.close()
    return report("status", problems, f"{len(behind)} cards say the status and the steps of the enhancement behind their button, {issues} lead to their issue")


def hue(look):
    r, g, b, alpha = look["fill"]
    if alpha == 0:
        return "dashed" if look["dashed"] else "nothing"
    if max(r, g, b) - min(r, g, b) < 4:
        return "grey"
    return "blue" if b == max(r, g, b) else "green" if g == max(r, g, b) else "amber" if g > b else "red"


def check_key(browser, base):
    failures = 0
    for theme in ("light", "dark"):
        page = opened(browser, base, URL, 1280, theme)
        problems, looks = [], {}
        for word, (meaning, want) in KEY.items():
            entry = page.get_by_role("listitem").filter(has_text=re.compile(rf"^\s*{word}\s+{re.escape(meaning)}\s*$"))
            pill = entry.get_by_text(word, exact=True)
            if entry.count() != 1 or pill.count() != 1:
                problems.append(f"the key does not explain {word!r} as {meaning!r}")
                continue
            looks[word] = pill.evaluate(LOOK)
            if hue(looks[word]) != want:
                problems.append(f"{word!r} in the key is {hue(looks[word])}, not {want}")
        for name, card in cards_of(page):
            word = word_of(card) or ""
            known = looks.get("Released" if word.startswith("Released") else "Idea" if word in NO_DESIGN else word)
            if known and card.get_by_text(word, exact=True).first.evaluate(LOOK)["all"] != known["all"]:
                problems.append(f"{word!r} on {name} does not look as in the key")
        page.context.close()
        failures += report(f"key {theme}", problems, "amber, blue, green and dashed, the same on the cards")
    return failures


def same(a, b):
    """Whether two colours of COLOURS are one, rounding aside."""
    return all(abs(x - y) <= 1 for x, y in zip(a, b))


def check_banner(browser, base):
    data = json.loads((SITE / ".bundles/enhancements/edge/data/enhancements.json").read_text())
    entry = {}
    for e in data["entries"]:
        entry.setdefault(e["status"], e["id"])
    failures = 0
    for theme in ("light", "dark"):
        page = opened(browser, base, URL, 1280, theme)
        label = page.locator("main .opm-status[data-status=draft]").first
        want = {}
        for status in STATUS if label.count() else ():
            # A copy, because the cards of today do not show every status.
            label.evaluate("(e, status) => { const c = e.cloneNode(true); c.id = `label-${status}`; c.dataset.status = status; e.after(c) }", status)
            want[status] = page.locator(f"#label-{status}").evaluate(COLOURS)
        for status, colour in STATUS.items():
            problems = []
            number = entry.get(status)
            # Any entry carries the banner; its words do not matter here.
            page.goto(f"{base}/enhancements/{number or data['entries'][0]['id']}/", wait_until="networkidle")
            banner = page.locator(BANNER)
            if banner.count() != 1:
                problems.append(f"{page.url} has {banner.count()} status banners")
            elif number and banner.get_attribute("data-status") != status:
                problems.append(f"{page.url} says {banner.get_attribute('data-status')}")
            elif status not in want:
                problems.append("the roadmap has no label to compare with")
            else:
                if not number:
                    banner.evaluate("(e, status) => e.dataset.status = status", status)
                look = banner.evaluate(COLOURS)
                shows = hue({"fill": look["seen"]})
                if shows != colour:
                    problems.append(f"it is {shows}, not {colour}")
                problems += [f"its {part} is {look[part]}, on the roadmap {want[status][part]}" for part in ("fill", "line", "text") if not same(look[part], want[status][part])]
                problems += [f"its words are hard to read: {low}" for low in contrast(page, BANNER)]
            failures += report(f"banner {status} {theme}", problems, f"{colour}, the colours of the roadmap ({'entry ' + number if number else 'set by hand'})")
        # A page of the section that is no entry has no status, so no colour of one.
        page.goto(base + "/enhancements/", wait_until="networkidle")
        banner = page.locator(BANNER)
        found = hue({"fill": banner.evaluate(COLOURS)["seen"]}) if banner.count() == 1 else "not there"
        failures += report(f"banner of the section page {theme}", [f"it is {found}, not grey"] if found != "grey" else [], "grey, for it has no status")
        page.context.close()
    return failures


def check_grey(browser, base):
    failures = 0
    for theme in ("light", "dark"):
        page = opened(browser, base, URL, 1280, theme)
        main = page.locator("main")
        problems = [] if page.locator(CARDS).count() else ["the page shows no card"]
        problems += main.evaluate(COLOURED)
        for broken in ("color: #1d4ed8", "background: linear-gradient(90deg, #15803d 25%, #fff 25%)", "border-left: 1px solid oklch(75% 0.12 254)"):
            main.evaluate("(e, style) => e.insertAdjacentHTML('beforeend', `<p class=canary style='${style}'>coloured</p>`)", broken)
            if not any("canary" in x for x in main.evaluate(COLOURED)):
                problems.append(f"an element with {broken} was not noticed")
            main.evaluate("e => e.querySelector('.canary').remove()")
        page.context.close()
        failures += report(f"grey {theme}", problems, "only the status labels have a colour")
    return failures


def ahead(text, today):
    """The dates in the text that lie after today."""
    found = []
    month = {m[:3].lower(): i for i, m in enumerate(MONTHS, 1)}
    named = "|".join(f"{m}|{m[:3]}" for m in MONTHS)
    for m in re.finditer(rf"\b(?:([0-9]{{1,2}})\.? )?({named})\.?(?: ([0-9]{{1,2}}),)? (20[0-9]{{2}})\b", text):
        day = int(m.group(1) or m.group(3) or 1)
        if (int(m.group(4)), month[m.group(2)[:3].lower()], day) > (today.year, today.month, today.day):
            found.append(m.group(0))
    for m in re.finditer(r"\b(20[0-9]{2})-([0-9]{2})(?:-([0-9]{2}))?\b", text):
        if (int(m.group(1)), int(m.group(2)), int(m.group(3) or 1)) > (today.year, today.month, today.day):
            found.append(m.group(0))
    found += [m.group(0) for m in re.finditer(r"\b(?:Q[1-4]|H[12])\b(?: 20[0-9]{2})?", text)]
    return found + [y for y in re.findall(r"\b20[0-9]{2}\b", text) if int(y) > today.year]


def check_dates(browser, base):
    today = datetime.date.today()
    problems = []
    for text, want in (("since 21 December 2026 and 2026-12-21", False), (f"in March {today.year + 1}", True), ("in Q3", True), (f"by {today.year + 1}-01-31", True)):
        if bool(ahead(text, datetime.date(today.year, 12, 31))) != want:
            problems.append(f"the check itself is wrong about {text!r}")
    page = opened(browser, base, URL, 1280)
    # Every text, so that what a closed card holds counts too, with a space
    # between two: a date at the end of one must not run into the next.
    text = page.locator("main").evaluate("""(e) => {
      const walk = document.createTreeWalker(e, NodeFilter.SHOW_TEXT), texts = []
      while (walk.nextNode()) texts.push(walk.currentNode.data)
      return texts.join(' ')
    }""")
    page.context.close()
    problems += [f"a date ahead: {d}" for d in ahead(text, today)]
    return report("dates", problems, f"no date after {today}")


def check_widths(browser, base):
    """No card holds something wider than itself at any width of the table."""
    page = opened(browser, base, URL, 1280)
    problems = []
    for width in range(700, 1301, 12):
        page.set_viewport_size({"width": width, "height": 900})
        page.wait_for_timeout(30)
        cut = page.locator(CARDS).evaluate_all(CUT)
        if cut or not page.locator(CARDS).count():
            problems.append(f"at {width}px {len(cut)} cards are too narrow: {', '.join(cut[:3])}")
    page.context.close()
    return report("widths", problems, "every card holds its content from 700 to 1300px")


def check_phone(browser, base):
    failures = 0
    for width in (390, 320):
        for theme in ("light", "dark"):
            page = opened(browser, base, URL, width, theme, True)
            problems = []
            if not page.locator(CARDS).count():
                problems.append("the page shows no card")
            # The headers of the stages are gone here, so each cell names its own.
            unnamed = page.locator("main [role=cell]").evaluate_all("cs => cs.filter(c => !c.dataset.stage || getComputedStyle(c, '::before').content !== JSON.stringify(c.dataset.stage)).length")
            if unnamed:
                problems.append(f"{unnamed} cells do not name their stage")
            if page.evaluate(SIDEWAYS) > 1:
                problems.append(f"the page scrolls sideways by {page.evaluate(SIDEWAYS)} px")
            problems += [f"{n} is cut off" for n in page.locator(CARDS).evaluate_all(CUT)]
            page.evaluate("document.querySelector('main').insertAdjacentHTML('beforeend', '<div data-item=\"canary\" style=\"width: 2000px\">wide</div>')")
            if page.evaluate(SIDEWAYS) <= 1 or "canary" not in page.locator(CARDS).evaluate_all(CUT):
                problems.append("a card of 2000 px was not noticed")
            page.context.close()
            failures += report(f"{width}px {theme}", problems, "nothing scrolls sideways, no card is cut off")
    return failures


def check_menu(browser, base, version):
    failures = 0
    urls = [URL, f"/{version}/docs/"] + enhancement_pages()[:1] + catalog_pages()[1:2]
    for url in urls:
        problems = []
        page = opened(browser, base, url, MENU_WIDTHS[0])
        for width in MENU_WIDTHS:
            page.set_viewport_size({"width": width, "height": 900})
            page.wait_for_timeout(50)
            r = page.evaluate(MENU)
            tabs = [t for t in r["tabs"] if t in ("Docs", "Reference", "Catalogs", "Enhancements", "Roadmap")]
            if tabs != ["Docs", "Reference", "Catalogs", "Enhancements", "Roadmap"]:
                problems.append(f"at {width}px the tabs are {', '.join(tabs)}")
            problems += [f"at {width}px {x}" for x in r["wrong"]]
            if page.evaluate(SIDEWAYS) > 1:
                problems.append(f"at {width}px the page scrolls sideways by {page.evaluate(SIDEWAYS)} px")
        page.set_viewport_size({"width": 768, "height": 900})
        page.evaluate("""() => { const a = [...document.querySelectorAll('.hextra-nav-container nav a')].find(a => a.innerText.trim() === 'Enhancements')
          for (let i = 0; i < 4; i++) a.after(a.cloneNode(true)) }""")
        if not page.evaluate(MENU)["wrong"]:
            problems.append("four more tabs at 768px were not noticed")
        page.context.close()
        failures += report(f"menu {url}", problems, f"five tabs on one line at {len(MENU_WIDTHS)} widths from {MENU_WIDTHS[0]} to {MENU_WIDTHS[-1]}px")
    return failures


def main():
    if not roadmap_pages():
        print("roadmap: this build has no Enhancements section, so no roadmap")
        return 0
    base = serve()
    with sync_playwright() as p:
        browser = p.chromium.launch()
        failures = check_places(browser, base) + check_status(browser, base) + check_key(browser, base)
        failures += check_banner(browser, base) + check_grey(browser, base)
        failures += check_dates(browser, base) + check_phone(browser, base) + check_widths(browser, base) + check_menu(browser, base, default_version())
        browser.close()
    print(f"roadmap: FAILED, {failures} problem(s)" if failures else "roadmap: OK")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
