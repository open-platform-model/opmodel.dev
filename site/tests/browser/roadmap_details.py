"""The cards of the Roadmap page (/roadmap/) opened, as a reader opens them.

It runs on the built site, so on the real roadmap, and it knows no text of the
roadmap file. test-site.sh holds what the details say on a fixture. Each check
but the phone's runs twice: with scripts, and with scripts switched off, there
with fewer clicks.

- check_mouse: a click anywhere on a card (its corners, its edges, its middle,
  its words) opens its details at the right side, and nothing else opens. A
  click on its button opens the enhancement or the issue instead. No card
  carries the word Details.
- check_keyboard: Tab reaches every card, Enter opens it, the next Tab goes
  into the details, Escape closes them and leaves the focus on the card.
- check_stay: clicks all over the details, their edges and their empty part
  included, and a selection, also one that ends beside them, leave them open.
  Without scripts the selection is a double click: Playwright cannot drag there.
- check_close: a click beside the details, the button Close (clicked, or
  reached by Tab and pressed with Enter) and Escape close them, and they open
  again. Never are two open at once.
- check_phone: at 390 and 320 px a tap opens every card; the details fit the
  window, Close is in view, and on a low window their end can be scrolled to.

The details of a card are an element with the role dialog and the card's title
in its name; closed ones do not show."""

import re
import sys

from playwright.sync_api import TimeoutError, sync_playwright

from figure_checks import SIDEWAYS
from qa_common import new_page, roadmap_pages, serve
from roadmap import CARDS, ISSUES, URL, WORDS, cards_of, plain, report, word_of

WAIT = 800  # ms for details to open or close
OPENED = 500  # ms after which a click beside them closes them: not the second of a double click
BETWEEN = 150  # ms between the two halves of a double click
STILL = 150  # ms after which details that stay open are still there

# Points of a card or of the details, in the window: a grid from edge to edge,
# without those on a link, on a button that is not the whole card, or covered.
POINTS = """(e, [columns, rows, skip]) => {
  const r = e.getBoundingClientRect(), points = []
  for (let i = 0; i < columns; i++) for (let j = 0; j < rows; j++) {
    const x = r.left + 3 + (r.width - 6) * i / (columns - 1), y = r.top + 3 + (r.height - 6) * j / (rows - 1)
    const hit = document.elementFromPoint(x, y)
    if (hit && !hit.closest(skip)) points.push([x, y])
  }
  return points
}"""


# The height, nearest to the middle of the window, at which a click at x hits no card, link or button.
EMPTY = """(x) => {
  const free = [...Array(innerHeight - 100).keys()].map(i => i + 90).filter(y => {
    const hit = document.elementFromPoint(x, y)
    return hit && !hit.closest('[data-item], a, button, [role=dialog], .hextra-nav-container')
  })
  return free.sort((a, b) => Math.abs(a - innerHeight / 2) - Math.abs(b - innerHeight / 2))[0]
}"""


def opened(browser, base, scripts, width=1280, height=900):
    if scripts:
        page = new_page(browser, width, "light", "light")
        page.set_viewport_size({"width": width, "height": height})
    else:
        page = browser.new_context(viewport={"width": width, "height": height}, java_script_enabled=False).new_page()
    page.goto(base + URL, wait_until="networkidle")
    return page


def title_of(card):
    """The title of a card: the words before the one that says where it stands."""
    return plain(card.evaluate(WORDS).split(word_of(card) or "\0")[0])


def shown(page):
    """The details that show."""
    return page.get_by_role("dialog").all()


def wait_shown(page, count):
    """Waits until that many details show; whether they do."""
    for _ in range(WAIT // 50):
        if len(shown(page)) == count:
            return True
        page.wait_for_timeout(50)
    return len(shown(page)) == count


def open_fault(page, title):
    """What is wrong when the details of that title, and no others, should show."""
    if not wait_shown(page, 1):
        return f"{len(shown(page))} details show, want 1"
    if not page.get_by_role("dialog", name=title).count():
        return f"the details that show are not named {title!r}"
    if title not in plain(shown(page)[0].inner_text()):
        return f"the details do not say {title!r}"
    return None


def open_card(page, card):
    """Opens a card by its title; the details, or None."""
    card.scroll_into_view_if_needed()
    try:
        card.get_by_text(title_of(card), exact=True).first.click(timeout=2000)
    except TimeoutError:  # something lies over the card
        return None
    return shown(page)[0] if wait_shown(page, 1) else None


def nothing(cards):
    return [] if cards else ["the page shows no card"]


def check_mouse(browser, base, scripts, how):
    page = opened(browser, base, scripts)
    cards = cards_of(page)
    problems, clicks, buttons, issues = nothing(cards), 0, [], []
    grid = (5, 5) if scripts else (3, 3)
    for name, card in cards:
        title = title_of(card)
        if re.search(r"\bdetails\b", card.inner_text(), re.I):
            problems.append(f"{name} carries the word Details")
        card.scroll_into_view_if_needed()
        points = card.evaluate(POINTS, [*grid, f"a[href*='/enhancements/'], a[href^='{ISSUES}']"])
        if len(points) * 2 < grid[0] * grid[1]:
            problems.append(f"only {len(points)} of {grid[0] * grid[1]} points of {name} can be clicked")
        for x, y in points:
            page.mouse.click(x, y)
            clicks += 1
            fault = open_fault(page, title)
            if not fault:
                box = shown(page)[0].bounding_box()
                if abs(box["x"] + box["width"] - page.evaluate("document.documentElement.clientWidth")) > 1 or box["x"] < 500:
                    fault = f"the details lie from {box['x']:.0f} to {box['x'] + box['width']:.0f} px, not at the right side"
                page.keyboard.press("Escape")
                if not fault and not wait_shown(page, 0):
                    fault = "Escape does not close the details"
            if fault:
                r = card.bounding_box()
                problems.append(f"{name}, clicked {x - r['x']:.0f},{y - r['y']:.0f} px into its {r['width']:.0f}x{r['height']:.0f}: {fault}")
                break
        buttons += [(name, b.inner_text().strip()[-4:]) for b in card.get_by_role("link").all() if "Enhancement" in b.inner_text()]
        issues += [(name, b.inner_text().strip()) for b in card.get_by_role("link").all() if re.fullmatch(r"Issue [0-9]+", b.inner_text().strip())]
    if cards and not buttons:
        problems.append("no card has a button to its enhancement")
    page.context.close()
    # A double click opens too, and its second half does not close again, also
    # for who asks for less motion: the theme cuts every animation there.
    for motion in ("no-preference", "reduce"):
        page = opened(browser, base, scripts)
        page.emulate_media(reduced_motion=motion)
        for name, card in cards_of(page):
            card.scroll_into_view_if_needed()
            box = card.bounding_box()
            x, y = box["x"] + 20, box["y"] + 20
            page.mouse.click(x, y)
            page.wait_for_timeout(BETWEEN)
            page.mouse.click(x, y)  # not click_count=2, which clicks two times more
            page.wait_for_timeout(STILL)
            if len(shown(page)) != 1:
                problems.append(f"{name}: after a double click {len(shown(page))} details show (motion: {motion})")
            page.keyboard.press("Escape")
            wait_shown(page, 0)
        page.context.close()
    # The buttons on a page of their own, because a click leaves it.
    page = opened(browser, base, scripts)
    for name, number in buttons:
        page.goto(base + URL, wait_until="networkidle")
        page.locator(f'main [data-item="{name}"]').get_by_role("link", name=f"Enhancement {number}").click()
        page.wait_for_load_state("networkidle")
        if not page.url.endswith(f"/enhancements/{number}/"):
            problems.append(f"a click on the button of {name} leads to {page.url}")
    # There is no network, so the check answers for GitHub and notes who asked.
    asked = []
    page.context.route(ISSUES + "*", lambda route: (asked.append(route.request.url), route.fulfill(body="an issue")))
    for name, button in issues:
        page.goto(base + URL, wait_until="networkidle")
        asked.clear()
        page.locator(f'main [data-item="{name}"]').get_by_role("link", name=button, exact=True).click()
        page.wait_for_timeout(WAIT)
        if asked != [ISSUES + button.split()[-1]]:
            problems.append(f"a click on {button} of {name} opens {asked or 'no issue'}")
    page.context.close()
    return report(f"mouse {how}", problems, f"{clicks} clicks all over {len(cards)} cards open their details, {len(buttons)} buttons lead to the enhancement, {len(issues)} to the issue")


# The card that has the focus: its name, and whether the focus is on a link of it.
FOCUS = """() => {
  const e = document.activeElement, card = e && e.closest('main [data-item]')
  return card ? [card.dataset.item, e.matches('a[href]')] : null
}"""


def check_keyboard(browser, base, scripts, how):
    page = opened(browser, base, scripts)
    cards = dict(cards_of(page))
    titles = {name: title_of(card) for name, card in cards.items()}
    problems, reached = nothing(cards), []
    for _ in range(200):
        page.keyboard.press("Tab")
        at = page.evaluate(FOCUS)
        if not at or at[1]:
            if len(reached) == len(cards):
                break
            continue
        name = at[0]
        if name in reached:
            problems.append(f"Tab stops twice on {name}, its button aside")
            break
        reached.append(name)
        page.keyboard.press("Enter")
        fault = open_fault(page, titles[name])
        if fault:
            problems.append(f"{name}, Enter: {fault}")
            continue
        page.keyboard.press("Tab")
        if not shown(page) or not shown(page)[0].evaluate("e => e.contains(document.activeElement)"):
            problems.append(f"{name}: Tab does not go into the open details")
        page.keyboard.press("Escape")
        if not wait_shown(page, 0):
            problems.append(f"{name}: Escape does not close the details")
            break
        if page.evaluate(FOCUS) != [name, False]:
            problems.append(f"{name}: the focus is not back on the card after Escape")
            break
    problems += [f"Tab does not reach {name}" for name in cards if name not in reached]
    page.context.close()
    return report(f"keyboard {how}", problems, f"Tab reaches {len(reached)} cards, Enter opens them, Escape leads back")


def check_stay(browser, base, scripts, how):
    page = opened(browser, base, scripts)
    cards = cards_of(page)
    problems, clicks = nothing(cards), 0
    grid = (5, 9) if scripts else (3, 5)
    for name, card in cards:
        details = open_card(page, card)
        if not details:
            problems.append(f"{name} does not open")
            continue
        points = details.evaluate(POINTS, [*grid, "a[href], button"])
        if len(points) * 2 < grid[0] * grid[1]:
            problems.append(f"only {len(points)} of {grid[0] * grid[1]} points of the details of {name} can be clicked")
        # A click on their words, whatever the grid hits.
        for text in details.get_by_role("heading").all() + details.locator("p").all():
            b = text.bounding_box()
            if b and not text.locator("a, button").count():
                points.append([b["x"] + 4, b["y"] + b["height"] / 2])
        r = details.bounding_box()
        for x, y in points:
            page.mouse.click(x, y)
            clicks += 1
            page.wait_for_timeout(20)
            if not shown(page):
                problems.append(f"{name}: a click {x - r['x']:.0f},{y - r['y']:.0f} px into the {r['width']:.0f}x{r['height']:.0f} details closes them")
                break
        page.wait_for_timeout(STILL)
        if len(shown(page)) != 1:
            problems.append(f"{name}: after the clicks {len(shown(page))} details show")
        page.keyboard.press("Escape")
        wait_shown(page, 0)
    # The selection, inside the details and out of them, on the longest text.
    for where in ("inside", "beside") if scripts else ("inside",):
        details = open_card(page, cards[0][1]) if cards else None
        if not details:
            problems.append(f"no details to select text in, ending {where} them")
            continue
        r = details.bounding_box()
        b = max((p.bounding_box() for p in details.locator("p").all()), key=lambda b: b["width"] * b["height"])
        if scripts:
            page.mouse.move(b["x"] + b["width"] * 0.6, b["y"] + b["height"] - 6)
            page.mouse.down()
            page.mouse.move(b["x"] + 2 if where == "inside" else r["x"] - 60, b["y"] + 6, steps=8)
            page.mouse.up()
        else:
            page.mouse.dblclick(b["x"] + 12, b["y"] + 12)
        page.wait_for_timeout(STILL)
        if not page.evaluate("getSelection().toString().trim()"):
            problems.append(f"no text of the details can be selected, ending {where} them")
        if len(shown(page)) != 1:
            problems.append(f"a selection that ends {where} the details closes them")
        page.keyboard.press("Escape")
        wait_shown(page, 0)
    page.context.close()
    return report(f"stay open {how}", problems, f"{clicks} clicks all over the details of {len(cards)} cards and a selection leave them open")


def check_close(browser, base, scripts, how):
    page = opened(browser, base, scripts)
    cards = cards_of(page)
    problems = nothing(cards)
    for name, card in cards:
        title = title_of(card)

        def beside(x):
            # At a height where nothing lies that a click does something to.
            at = x(shown(page)[0].bounding_box())
            page.mouse.click(at, page.evaluate(EMPTY, at))

        def press_close():
            for _ in range(20):
                page.keyboard.press("Tab")
                if shown(page) and shown(page)[0].evaluate("e => e.contains(document.activeElement) && document.activeElement.innerText.trim() === 'Close'"):
                    page.keyboard.press("Enter")
                    return

        for what, close in (
            ("a click at the far left", lambda: beside(lambda b: 3)),
            ("a click just beside them", lambda: beside(lambda b: b["x"] - 4)),
            ("Close", lambda: shown(page)[0].get_by_role("button", name="Close", exact=True).click(timeout=WAIT)),
            ("Close by keyboard", press_close),
            ("Escape", lambda: page.keyboard.press("Escape")),
        ):
            if not open_card(page, card):
                problems.append(f"{name} does not open, to be closed by {what}")
                break
            fault = open_fault(page, title)
            if fault:
                problems.append(f"{name}, before {what}: {fault}")
            if what.startswith("a click"):
                page.wait_for_timeout(OPENED)
            try:
                close()
            except (TimeoutError, IndexError) as e:  # the button is not there, or covered
                problems.append(f"{name}: {what} cannot be used ({str(e).splitlines()[0]})")
            if not wait_shown(page, 0):
                problems.append(f"{name}: {what} does not close the details")
                page.reload(wait_until="networkidle")
                break
            page.wait_for_timeout(20)
    # A click on another card is a click beside the details too: it closes
    # them, and presses nothing that lies under it.
    if len(cards) > 1:
        a, b = cards[0][1], cards[1][1]
        if not open_card(page, a):
            problems.append("no details are open, to click another card beside them")
        else:
            page.wait_for_timeout(OPENED)
            p = b.evaluate(POINTS, [5, 5, "a[href], [role=dialog]"])
            if p:
                page.mouse.click(*p[0])
            page.wait_for_timeout(STILL)
            if not p or shown(page):
                problems.append("a click on another card does not just close the details")
    page.context.close()
    return report(f"close {how}", problems, f"{len(cards)} cards closed beside, by Close and by Escape, and opened again")


def check_phone(browser, base):
    failures = 0
    for width in (390, 320):
        for theme in ("light", "dark"):
            page = new_page(browser, width, theme, theme, True)
            page.goto(base + URL, wait_until="networkidle")
            cards = cards_of(page)
            problems = nothing(cards)
            for name, card in cards:
                title = title_of(card)
                page.set_viewport_size({"width": width, "height": 844})
                card.scroll_into_view_if_needed()
                card.get_by_text(title, exact=True).first.tap()
                fault = open_fault(page, title)
                if fault:
                    problems.append(f"{name}, tapped: {fault}")
                    continue
                for height in (844, 420):
                    page.set_viewport_size({"width": width, "height": height})
                    page.wait_for_timeout(50)
                    details = shown(page)[0]
                    b = details.bounding_box()
                    if b["x"] < -1 or b["x"] + b["width"] > width + 1 or b["y"] < -1 or b["y"] + b["height"] > height + 1:
                        problems.append(f"{name}: the details leave the {width}x{height} window")
                    if details.evaluate("e => e.scrollWidth > e.clientWidth + 1") or page.evaluate(SIDEWAYS) > 1:
                        problems.append(f"{name}: something scrolls sideways at {width}x{height}")
                    close = details.get_by_role("button", name="Close", exact=True)
                    c = close.bounding_box() if close.count() == 1 else None
                    if not c or c["y"] < 0 or c["y"] + c["height"] > height or c["x"] + c["width"] > width:
                        problems.append(f"{name}: Close is not in view when the details open at {width}x{height}")
                # On the low window: a finger scrolls the details to their last words.
                last = details.locator("p, a").last
                page.mouse.move(b["x"] + b["width"] / 2, height / 2)
                page.mouse.wheel(0, 5000)
                page.wait_for_timeout(100)
                e = last.bounding_box()
                if not e or e["y"] < 0 or e["y"] + e["height"] > height + 1:
                    problems.append(f"{name}: the end of the details cannot be scrolled into the {width}x{height} window")
                page.keyboard.press("Escape")
                if not wait_shown(page, 0):
                    problems.append(f"{name}: the details do not close")
                    break
            page.context.close()
            failures += report(f"details {width}px {theme}", problems, f"a tap opens {len(cards)} cards, their details fit and scroll to the end")
    return failures


def main():
    if not roadmap_pages():
        print("roadmap details: this build has no Enhancements section, so no roadmap")
        return 0
    base = serve()
    failures = 0
    with sync_playwright() as p:
        browser = p.chromium.launch()
        for scripts, how in ((True, "with scripts"), (False, "without scripts")):
            for check in (check_mouse, check_keyboard, check_stay, check_close):
                failures += check(browser, base, scripts, how)
        failures += check_phone(browser, base)
        browser.close()
    print(f"roadmap details: FAILED, {failures} problem(s)" if failures else "roadmap details: OK")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
