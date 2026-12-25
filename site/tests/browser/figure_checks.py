"""What a reader must be able to see in a figure, measured in the browser.

shots.py and a11y.py use this file. A figure is one of two kinds: a diagram,
<figure class="opm-fig opm-dia">, built from page elements by
layouts/_partials/opm/diagram.html, or an older drawing, <figure
class="opm-fig"> around one <svg role="img">.

The rules here are about diagrams, because a diagram rearranges itself:
problems() for one figure at one width, turned() for the same figure at two
widths. canary() draws a diagram broken for each rule, and a healthy one, on a
live page, and fails unless every rule finds its own case and nothing else.
"""

from qa_common import AXE, new_page

FIGURES = 'figure.opm-fig:has([role="img"])'
DIAGRAMS = "figure.opm-dia"
MIN_TEXT_PX = 9
PHONE_PX = 390

# The three figures no page of the story uses any more. They stay as they were
# before the diagrams came: each digest covers the markup and the computed
# look, light and dark (OLD_LOOK). A digest that differs names a change to
# them; it is never updated to make a run pass.
OLD_FIGURES = {
    "Helm and OPM": "95a57f1f5bd1c9c7",
    "What OPM models today": "fd8b0be557fa3cf8",
    "Two models, one boundary": "dd3da1a3b4e7b32a",
}

# Smallest rendered text of a figure, in CSS pixels, and what is wrong in it.
# Rendered means what the reader sees: the font size times the scale of the
# SVG or of a CSS transform. For an older drawing only the text size counts.
MEASURE = """(figure) => {
  const TOL = 1.5
  const drawing = figure.querySelector('[role="img"]')
  const problems = new Set()
  let min = Infinity
  const short = t => { const s = t.replace(/\\s+/g, ' ').trim(); return s.length > 40 ? s.slice(0, 40) + '...' : s }
  if (drawing.matches('svg')) {
    for (const t of drawing.querySelectorAll('text')) {
      const m = t.getScreenCTM()
      if (m) min = Math.min(min, parseFloat(getComputedStyle(t).fontSize) * Math.hypot(m.a, m.b))
    }
    return {min, problems: []}
  }
  // The same tolerance everywhere: a line's glyph area may be a pixel taller
  // than its line.
  const outside = (r, b) => r.left < b.left - TOL || r.right > b.right + TOL || r.top < b.top - TOL || r.bottom > b.bottom + TOL
  const clear = c => c === 'transparent' || /(,|\\/) ?0\\)$/.test(c)
  // A box is an element the reader sees as one: it has a border or a colour.
  const isBox = el => {
    const s = getComputedStyle(el)
    return ['Top', 'Right', 'Bottom', 'Left'].every(d => s[`border${d}Style`] !== 'none' && parseFloat(s[`border${d}Width`]) > 0) ||
      (!clear(s.backgroundColor) && s.display !== 'inline')
  }
  const frame = figure.getBoundingClientRect()
  const check = (rects, el, what) => {
    for (const r of rects) {
      if (!r.width || !r.height) continue
      if (r.left < -TOL || r.right > PHONE_OR_WINDOW + TOL) problems.add(`${what} is cut off at the edge of the window`)
      if (r.left < frame.left - TOL || r.right > frame.right + TOL) problems.add(`${what} sticks out of the diagram`)
      let boxed = false
      for (let a = el; a && a !== figure.parentElement; a = a.parentElement) {
        const s = getComputedStyle(a)
        const b = a.getBoundingClientRect()
        const x = s.overflowX !== 'visible', y = s.overflowY !== 'visible'
        if ((x && (r.left < b.left - TOL || r.right > b.right + TOL)) || (y && (r.top < b.top - TOL || r.bottom > b.bottom + TOL)))
          problems.add(`${what} is cut off by its box`)
        if (!boxed && drawing.contains(a) && isBox(a)) {
          boxed = true
          if (outside(r, b)) problems.add(`${what} sticks out of its box`)
        }
      }
    }
  }
  const walk = document.createTreeWalker(drawing, NodeFilter.SHOW_TEXT)
  for (let n = walk.nextNode(); n; n = walk.nextNode()) {
    const el = n.parentElement
    if (!n.data.trim() || el.closest('style, script, svg')) continue
    const range = document.createRange()
    range.selectNodeContents(n)
    const rects = [...range.getClientRects()]
    if (!rects.some(r => r.width && r.height)) continue
    let host = el
    while (host && !host.offsetWidth) host = host.parentElement
    const style = getComputedStyle(el)
    const px = parseFloat(style.fontSize) * (host.getBoundingClientRect().width / host.offsetWidth)
    min = Math.min(min, px)
    if (px < MIN_TEXT) problems.add(`"${short(n.data)}" is ${px.toFixed(1)} px, under ${MIN_TEXT} px`)
    if (style.fontFamily.includes('Mono') && style.fontVariantLigatures !== 'none')
      problems.add(`"${short(n.data)}" is drawn with ligatures, which turn >= into one sign`)
    check(rects, el, `"${short(n.data)}"`)
  }
  for (const el of drawing.querySelectorAll('*')) {
    if (el instanceof SVGElement && !el.matches('svg')) continue
    if (el.matches('svg')) {
      check([el.getBoundingClientRect()], el.parentElement, 'an arrow')
      if (!el.closest('[aria-hidden="true"]')) problems.add('an arrow is not hidden from screen readers')
    } else if (isBox(el)) {
      check([el.getBoundingClientRect()], el.parentElement, `the box "${short(el.textContent)}"`)
    }
  }
  return {min, problems: [...problems]}
}""".replace("PHONE_OR_WINDOW", "document.documentElement.clientWidth").replace("MIN_TEXT", str(MIN_TEXT_PX))

# How far the page can be scrolled sideways.
SIDEWAYS = "() => Math.max(document.documentElement.scrollWidth, document.body.scrollWidth) - document.documentElement.clientWidth"

# Which neighbours stand side by side in a figure: for each element of the
# drawing, in document order, the pairs of consecutive children where the
# second stands beside the first. A row that wraps by itself (chips) and text
# do not count: they move with every width, not with the layout.
BESIDE = """(figure) => {
  const drawing = figure.querySelector('[role="img"]')
  const pairs = []
  ;[drawing, ...drawing.querySelectorAll('*')].forEach((el, i) => {
    if (el instanceof SVGElement) return
    const s = getComputedStyle(el)
    if (s.display.includes('flex') && s.flexWrap !== 'nowrap') return
    const kids = [...el.children].filter(k => {
      const r = k.getBoundingClientRect()
      return r.width && r.height && !getComputedStyle(k).display.startsWith('inline')
    })
    for (let k = 1; k < kids.length; k++) {
      const a = kids[k - 1].getBoundingClientRect(), b = kids[k].getBoundingClientRect()
      if (b.left >= a.right - 1 || a.left >= b.right - 1) pairs.push(`${i}:${k}`)
    }
  })
  return pairs
}"""

# Which outermost boxes of a diagram do not stand under each other: the boxes
# with a border that no other box holds.
NOT_STACKED = """(figure) => {
  const boxes = []
  const walk = el => {
    const s = getComputedStyle(el)
    if (parseFloat(s.borderTopWidth) > 0 && s.borderTopStyle !== 'none') { boxes.push(el); return }
    for (const k of el.children) if (!(k instanceof SVGElement)) walk(k)
  }
  walk(figure.querySelector('[role="img"]'))
  const name = el => el.textContent.replace(/\\s+/g, ' ').trim().slice(0, 30)
  if (boxes.length < 2) return [`only ${boxes.length} box(es)`]
  const out = []
  for (let i = 1; i < boxes.length; i++)
    if (boxes[i].getBoundingClientRect().top < boxes[i - 1].getBoundingClientRect().bottom - 1)
      out.push(`"${name(boxes[i])}" does not stand under "${name(boxes[i - 1])}"`)
  return out
}"""

# Every colour of a figure, in document order.
COLOURS = """(figure) => [figure, ...figure.querySelectorAll('*')].map(el => {
  const s = getComputedStyle(el)
  return [s.color, s.backgroundColor, s.borderTopColor, s.fill, s.stroke].join(' ')
}).join('|')"""

# How often a yellow 3 stands in a figure: a text that is the 3 alone, on a
# ground of its own that is yellow.
YELLOW_THREES = """(figure) => {
  const ctx = document.createElement('canvas').getContext('2d', {willReadFrequently: true})
  const yellow = c => {
    ctx.clearRect(0, 0, 1, 1); ctx.fillStyle = c; ctx.fillRect(0, 0, 1, 1)
    const [r, g, b, a] = ctx.getImageData(0, 0, 1, 1).data
    return a > 200 && Math.min(r, g) > b + 60 && Math.abs(r - g) < 90
  }
  return [...figure.querySelectorAll('[role="img"] *')].filter(el =>
    el.children.length === 0 && el.textContent.trim() === '3' && yellow(getComputedStyle(el).backgroundColor)).length
}"""

# The markup and the computed look of a figure.
LOOK = """(figure) => [figure, ...figure.querySelectorAll('*')].map(el => {
  const s = getComputedStyle(el)
  return [el.tagName, s.color, s.fill, s.stroke, s.strokeWidth, s.strokeDasharray, s.opacity, s.fontFamily, s.fontSize,
    s.fontWeight, s.letterSpacing, s.lineHeight, s.fontVariantLigatures, s.maxWidth, s.marginTop, s.backgroundColor, s.display].join(' ')
}).join('|') + figure.outerHTML"""

# axe's colour-contrast rule (WCAG 2.1 AA) on the diagrams alone; per text
# that fails, or that axe cannot judge, its colours and ratio.
CONTRAST = """async (selector) => {
  const r = await axe.run({include: [[selector]]}, {runOnly: {type: 'rule', values: ['color-contrast']}, resultTypes: ['violations', 'incomplete']})
  return [...r.violations, ...r.incomplete].flatMap(v => v.nodes.map(n => {
    const d = (n.any[0] || {}).data || {}
    return `${n.target.join(' ')}: ${d.fgColor} on ${d.bgColor}, ${d.contrastRatio}:1${d.messageKey ? ' (' + d.messageKey + ')' : ''}`
  }))
}"""


def turned(narrow, wide):
    """Whether the layout of a figure turned between two widths: some
    neighbours that stand under each other in narrow (BESIDE) stand side by
    side in wide."""
    return bool(set(wide) - set(narrow))


def colour_problems(seen):
    """seen maps the four desktop variants of shots.py to COLOURS: the colours
    must follow the switch of the site, whatever the system asks for."""
    out = []
    if seen["dark"] != seen["switch-dark-os-light"]:
        out.append("with the site switched to dark, its colours follow the system and not the switch")
    if seen["light"] != seen["switch-light-os-dark"]:
        out.append("with the site switched to light, its colours follow the system and not the switch")
    if seen["light"] == seen["dark"]:
        out.append("it has the same colours in light and in dark")
    return out


# --- The rules' own failing cases ------------------------------------------

_BOX = "border:1px solid currentColor;padding:8px;"
_ROW = ("<style>.opm-canary-room{container-type:inline-size}.opm-canary-row{display:grid;gap:8px}"
        "@container (min-width:40rem){.opm-canary-row{grid-template-columns:1fr 1fr}}</style>")
_TWO = f'<div style="{_BOX}">One</div><div style="{_BOX}">Two</div>'
_HEALTHY = f'{_ROW}<div class="opm-canary-room"><div class="opm-canary-row">{_TWO}</div></div>'

# name: (body, the words the rule must use at phone width; None is healthy).
BROKEN = {
    "healthy": (_HEALTHY, None),
    "small": (f'<div style="{_BOX}font-size:8px">Tiny words</div>', "is 8.0 px"),
    "scaled": (f'<div style="{_BOX}font-size:14px;transform:scale(.5)">Shrunk words</div>', "is 7.0 px"),
    "clipped": ('<div style="width:80px;overflow:hidden;white-space:nowrap">Words that go on and on</div>', "is cut off by its box"),
    "outside-box": (f'<div style="{_BOX}width:80px;white-space:nowrap">Words that go on and on</div>', "sticks out of its box"),
    "box-in-box": (f'<div style="{_BOX}width:120px"><div style="{_BOX}width:200px">Wide</div></div>', "sticks out of its box"),
    "outside-window": ('<div style="width:600px;text-align:right">Far away</div>', "is cut off at the edge of the window"),
    "loud-arrow": ('<svg width="18" height="12"><path d="M0 6H18" stroke="currentColor"/></svg>', "an arrow is not hidden"),
    "ligatures": ('<code style="font-family:Geist Mono;font-variant-ligatures:normal">&gt;=1</code>', "is drawn with ligatures"),
}

_INJECT = """(body) => {
  document.querySelectorAll('.opm-canary').forEach(e => e.remove())
  const box = document.createElement('div')
  box.className = 'opm-canary'
  box.innerHTML = '<figure class="opm-fig opm-dia"><div role="img" aria-label="A broken diagram">' + body + '</div></figure>'
  ;(document.querySelector('#content .content') || document.querySelector('#content')).prepend(box)
}"""


def canary(browser, base, url):
    """Every rule on a diagram broken for it, and all of them on a healthy
    one, on the live page url; returns the rules that missed as strings."""
    failures = []
    page = new_page(browser, PHONE_PX, "light", "light", True)
    page.goto(base + url, wait_until="networkidle")
    fig = page.locator(".opm-canary figure")
    before = page.evaluate(SIDEWAYS)
    for name, (body, want) in BROKEN.items():
        page.evaluate(_INJECT, body)
        found = fig.evaluate(MEASURE)["problems"]
        if want is None and found:
            failures.append(f"the healthy diagram was refused: {found}")
        if want is not None and not any(want in f for f in found):
            failures.append(f"the diagram broken as {name!r} was not reported as {want!r} but as {found}")
        if name == "outside-window" and page.evaluate(SIDEWAYS) <= max(before, 1):
            failures.append("a diagram wider than the phone did not make the page scroll sideways")
        if name == "healthy":
            narrow = fig.evaluate(BESIDE)
            if fig.evaluate(NOT_STACKED):
                failures.append(f"a stacked diagram was refused as side by side: {fig.evaluate(NOT_STACKED)}")
    page.evaluate(_INJECT, f'<div style="display:grid;gap:8px">{_TWO}</div>')
    never = fig.evaluate(BESIDE)
    page.context.close()

    page = new_page(browser, 1280, "light", "light")
    page.goto(base + url, wait_until="networkidle")
    fig = page.locator(".opm-canary figure")
    page.add_style_tag(content=".opm-canary figure { max-width: none !important }")
    page.evaluate(_INJECT, _HEALTHY)
    if not turned(narrow, fig.evaluate(BESIDE)):
        failures.append("a diagram that stands side by side at 1280 was reported as stacked")
    if not fig.evaluate(NOT_STACKED):
        failures.append("a landing diagram whose boxes stand side by side was not reported")
    page.evaluate(_INJECT, f'<div style="display:grid;gap:8px">{_TWO}</div>')
    if turned(never, fig.evaluate(BESIDE)):
        failures.append("a diagram that is still stacked at 1280 was not reported")
    page.context.close()

    fixed = '<p style="color:#777;background:#fff">Fixed</p>'
    follows = '<p style="color:var(--opm-fig-text)">Follows</p>'
    system = '<style>.opm-canary p{color:#111}@media (prefers-color-scheme:dark){.opm-canary p{color:#eee}}</style><p>System</p>'
    seen = {"fixed": {}, "follows": {}, "system": {}}
    for variant, theme, scheme in (("light", "light", "light"), ("dark", "dark", "dark"),
                                   ("switch-dark-os-light", "dark", "light"), ("switch-light-os-dark", "light", "dark")):
        page = new_page(browser, 1280, theme, scheme)
        page.goto(base + url, wait_until="networkidle")
        for name, body in (("fixed", fixed), ("follows", follows), ("system", system)):
            page.evaluate(_INJECT, body)
            seen[name][variant] = page.locator(".opm-canary p").evaluate(COLOURS)
        page.context.close()
    if not any("same colours" in p for p in colour_problems(seen["fixed"])):
        failures.append("a diagram with one fixed colour was not reported")
    if not any("follow the system" in p for p in colour_problems(seen["system"])):
        failures.append("a diagram that follows the system and not the switch was not reported")
    if colour_problems(seen["follows"]):
        failures.append(f"a diagram that follows the switch was refused: {colour_problems(seen['follows'])}")

    for f in failures:
        print(f"FAIL canary {url}: {f}")
    if not failures:
        print(f"ok   canary {url}: {len(BROKEN) - 1} broken diagrams, a stacked one, one side by side, a fixed and a system colour reported; the healthy one passes")
    return failures


def contrast(page, selector=DIAGRAMS):
    """The texts of the diagrams on page that miss WCAG AA contrast."""
    page.add_script_tag(path=AXE)
    return page.evaluate(CONTRAST, selector)


def contrast_canary(browser, base, url):
    """Pale words in a diagram must fail contrast(), dark ones pass."""
    page = new_page(browser, 1280, "light", "light")
    page.goto(base + url, wait_until="networkidle")
    failures = []
    for colour, bad in (("#bbb", True), ("#111", False)):
        page.evaluate(_INJECT, f'<p style="color:{colour};background:#fff">Words in a diagram</p>')
        low = contrast(page, ".opm-canary")
        if bool(low) != bad:
            failures.append(f"words in {colour} on white were {'not reported' if bad else f'refused: {low}'}")
    page.context.close()
    for f in failures:
        print(f"FAIL contrast canary {url}: {f}")
    if not failures:
        print(f"ok   contrast canary {url}: pale words in a diagram reported, dark ones pass")
    return failures
