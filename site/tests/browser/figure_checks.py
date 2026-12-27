"""What a reader must be able to see in a figure, measured in the browser.

shots.py and a11y.py use this file. A figure is one of two kinds: a diagram,
<figure class="opm-fig opm-dia">, built from page elements by
layouts/_partials/opm/diagram.html, or an older drawing, <figure
class="opm-fig"> around one <svg role="img">.

The rules here are about diagrams, because a diagram rearranges itself:
measure() for one figure at one width, turned() for the same figure at two
widths. canary() draws a diagram broken for each rule, and a healthy one, on a
live page, and fails unless every rule finds its own case and nothing else.
"""

from qa_common import AXE, new_page

FIGURES = 'figure.opm-fig:has([role="img"])'
DIAGRAMS = "figure.opm-dia"
MIN_TEXT_PX = 9
PHONE_PX = 390
# A diagram must also hold on the narrowest phones and for a reader who has
# made the text larger: (width, root font size).
TIGHT = [(320, "100%"), (360, "100%"), (390, "150%")]

# The three older figures that have no diagram in their place. They stay as they were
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
    if (!rects.some(r => r.width && r.height) || !el.checkVisibility({opacityProperty: true, visibilityProperty: true})) {
      problems.add(`"${short(n.data)}" is not shown`)
      continue
    }
    let host = el
    while (host && !host.offsetWidth) host = host.parentElement
    const style = getComputedStyle(el)
    const px = parseFloat(style.fontSize) * (host.getBoundingClientRect().width / host.offsetWidth)
    min = Math.min(min, px)
    if (px < MIN_TEXT) problems.add(`"${short(n.data)}" is ${px.toFixed(1)} px, under ${MIN_TEXT} px`)
    if (style.fontFamily.includes('Mono') && style.fontVariantLigatures !== 'none')
      problems.add(`"${short(n.data)}" is drawn with ligatures, which turn >= into one sign`)
    check(rects, el, `"${short(n.data)}"`)
    // A word may wrap only where it says so: at a space, a hyphen, a sign or
    // a soft hyphen.
    for (const w of n.data.matchAll(/[\\p{L}\\p{N}]{2,}/gu)) {
      // From the second letter: the hyphen that a soft hyphen draws at the end
      // of a line counts to the letter after it.
      range.setStart(n, w.index + 1)
      range.setEnd(n, w.index + w[0].length)
      const lines = [...range.getClientRects()].filter(r => r.width)
      if (lines.some(r => r.top > lines[0].bottom - TOL)) problems.add(`"${short(n.data)}" breaks the word "${w[0]}"`)
    }
  }
  for (const el of drawing.querySelectorAll('*')) {
    if (el instanceof SVGElement && !el.matches('svg')) continue
    if (el.matches('svg')) {
      if (!el.getBoundingClientRect().width || !el.checkVisibility({opacityProperty: true, visibilityProperty: true})) problems.add('an arrow is not shown')
      check([el.getBoundingClientRect()], el.parentElement, 'an arrow')
      if (!el.closest('[aria-hidden="true"]')) problems.add('an arrow is not hidden from screen readers')
    } else if (isBox(el)) {
      check([el.getBoundingClientRect()], el.parentElement, `the box "${short(el.textContent)}"`)
    }
  }
  return {min, problems: [...problems]}
}""".replace("PHONE_OR_WINDOW", "document.documentElement.clientWidth").replace("MIN_TEXT", str(MIN_TEXT_PX))

# What a diagram's commands move, by its title: command -> the place that it
# takes from, the place that it goes into (the first words of each).
MOVES = {
    "Where things live": {
        "opm module init": ("Registry", "Your machine"),
        "opm module publish": ("Your machine", "Registry"),
        "opm instance init": ("Registry", "Your machine"),
        "opm instance apply": ("Your machine", "Cluster"),
    },
}

# What an arrow joins, by the title of its diagram: (words of the box that it
# comes from, words of the box that it goes into). Held in both layouts, so two
# boxes that change places are noticed also where the words stay the same. A box
# is the outermost one: which cell in it an arrow starts beside is not seen, so
# test-site.sh holds the order of the cells.
_STEPS = [("Module web_app", ["Instance shop"]), ("Instance shop", ["Platform", "the catalogs that a cluster uses"]),
          ("the catalogs that a cluster uses", ["Your cluster"])]
INTO = {
    "From a file to the cluster": _STEPS,
    "How a component becomes objects": [("Component web", ["Transformers"])],
    "Who brings what": [
        ("Building blocks", ["Module web_app"]),
        ("Rules", ["The platform team"]),
        ("Module web_app", ["Instance shop"]),
        ("Instance shop", ["Kubernetes objects"]),
        ("The platform team", ["Kubernetes objects"]),
    ],
    "Three ways to deploy": [
        ("Instance files", ["opm CLI"]),
        ("from kubectl or Git", ["OPM controller"]),
        ("points at instance files", ["OPM controller"]),
        ("opm CLI", ["owner: cli"]),
        ("OPM controller", ["owner: controller"]),
        ("OPM controller", ["in its own status"]),
    ],
    "One need, any provider": [
        ("PersistentVolumeClaim", ["StorageClass"]),
        ("StorageClass", ["A volume"]),
        ("keepDaily", ["Provider"]),
        ("Provider", ["Backups"]),
    ],
    "One module, many objects": [
        ("seafile", ["files-seafile", "HTTPRoute"]),
        ("mariadb", ["files-mariadb"]),
        ("memcached", ["files-memcached"]),
    ],
}

# How often the yellow 3 stands in a diagram, by its title; in any other
# diagram never.
THREES = {
    "From a file to the cluster": 2,
    "A rule and a value": 2,
    "Inside a component": 1,
    "How a component becomes objects": 1,
    "Where things live": 1,
}

# An arrow always means "goes into": seen from its middle, a box stands behind
# it and one ahead, whichever way the layout turned it. Returns the arrows that
# point at nothing, for each command the outermost boxes behind and ahead of the
# arrow nearest to it (moves), and the same two boxes of every arrow (goes).
ARROWS = """(figure, commands) => {
  const drawing = figure.querySelector('[role="img"]')
  const text = el => el.textContent.replace(/\\u00ad/g, '').replace(/\\s+/g, ' ').trim()
  const bordered = el => {
    const s = getComputedStyle(el)
    return ['Top', 'Right', 'Bottom', 'Left'].every(d => s[`border${d}Style`] !== 'none' && parseFloat(s[`border${d}Width`]) > 0)
  }
  const all = [...drawing.querySelectorAll('*')]
  const boxes = all.filter(el => !(el instanceof SVGElement) && el.offsetWidth && bordered(el))
  const outermost = el => {
    for (let a = el.parentElement; a && a !== drawing; a = a.parentElement) if (boxes.includes(a)) el = a
    return el
  }
  // The nearest box from x, y in the direction dx, dy, as its outermost box.
  const next = (x, y, dx, dy) => {
    let best = null, near = Infinity
    for (const el of boxes) {
      const r = el.getBoundingClientRect()
      const beside = dx ? y >= r.top && y <= r.bottom : x >= r.left && x <= r.right
      const far = dx > 0 ? r.left - x : dx < 0 ? x - r.right : dy > 0 ? r.top - y : y - r.bottom
      if (beside && far >= 0 && far < near) { near = far; best = el }
    }
    return best && text(outermost(best))
  }
  const problems = []
  const arrows = []
  for (const svg of all.filter(el => el.matches('svg'))) {
    const r = svg.getBoundingClientRect()
    if (!r.width || !r.height) continue
    const m = svg.getScreenCTM(), long = Math.hypot(m.a, m.b)
    const dx = Math.round(m.a / long * 100) / 100, dy = Math.round(m.b / long * 100) / 100
    const x = (r.left + r.right) / 2, y = (r.top + r.bottom) / 2
    if (dx && dy) { problems.push('an arrow points askew'); continue }
    const from = next(x, y, -dx, -dy), to = next(x, y, dx, dy)
    const way = dx ? (dx > 0 ? 'right' : 'left') : (dy > 0 ? 'down' : 'up')
    if (!from || !to) problems.push(`an arrow points ${way} ${to ? 'and comes from nothing' : 'at nothing'}, near "${(from || to || '').slice(0, 30)}"`)
    arrows.push({r, from, to})
  }
  const moves = {}
  for (const c of commands) {
    const says = all.filter(el => text(el).includes(c))
    const el = says.find(e => ![...e.children].some(k => says.includes(k)))
    if (!el || !arrows.length) continue
    const b = el.getBoundingClientRect()
    const gap = r => Math.hypot(Math.max(r.left - b.right, b.left - r.right, 0), Math.max(r.top - b.bottom, b.top - r.bottom, 0))
    const a = arrows.reduce((p, q) => gap(q.r) < gap(p.r) ? q : p)
    moves[c] = [a.from, a.to]
  }
  return {problems, moves, goes: arrows.map(a => [a.from || '', a.to || ''])}
}"""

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

# A text that is the 3 alone, on a ground of its own that is yellow.
_YELLOW = """
  const ctx = document.createElement('canvas').getContext('2d', {willReadFrequently: true})
  const yellow = c => {
    ctx.clearRect(0, 0, 1, 1); ctx.fillStyle = c; ctx.fillRect(0, 0, 1, 1)
    const [r, g, b, a] = ctx.getImageData(0, 0, 1, 1).data
    return a > 200 && Math.min(r, g) > b + 60 && Math.abs(r - g) < 90
  }
  const marked = el => el.children.length === 0 && el.textContent.trim() === '3' && yellow(getComputedStyle(el).backgroundColor)
"""

# How often a yellow 3 stands in a figure.
YELLOW_THREES = "(figure) => {" + _YELLOW + """
  return [...figure.querySelectorAll('[role="img"] *')].filter(marked).length
}"""

# Where a figure says that there are 3 replicas, or "your 3", and does not mark
# the 3.
PLAIN_THREES = "(figure) => {" + _YELLOW + """
  const says = el => /replicas:?\\s*3(?!\\d)|(^|\\D)3\\s+replicas|\\byour\\s+3(?!\\d)/i.test(el.textContent)
  return [...figure.querySelectorAll('[role="img"] *')]
    .filter(el => says(el) && ![...el.children].some(says) && ![el, ...el.querySelectorAll('*')].some(marked))
    .map(el => el.textContent.replace(/\\s+/g, ' ').trim().slice(0, 40))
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


def measure(fig, moves=None, into=None, threes=None):
    """MEASURE of one figure; for a diagram also what is wrong with its arrows
    (ARROWS), with where its commands lead (moves, default MOVES by its title),
    with what its arrows join (into, default INTO by its title) and with your 3
    (PLAIN_THREES, and threes, how often it stands, default THREES by its
    title)."""
    m = fig.evaluate(MEASURE)
    if not fig.evaluate(f"f => f.matches('{DIAGRAMS}')"):
        return m
    title = fig.get_attribute("data-title")
    if moves is None:
        moves = MOVES.get(title, {})
    if into is None:
        into = INTO.get(title, [])
    if threes is None and title:
        threes = THREES.get(title, 0)
    seen = fig.evaluate(ARROWS, list(moves))
    m["problems"] += seen["problems"]
    for command, want in moves.items():
        got = seen["moves"].get(command)
        if not got:
            m["problems"].append(f"it shows no arrow for {command!r}")
        elif not all((g or "").lower().startswith(w.lower()) for g, w in zip(got, want)):
            names = [(g or "nothing")[:20] for g in got]
            m["problems"].append(f"the arrow of {command!r} goes from {names[0]!r} into {names[1]!r}, not from {want[0]!r} into {want[1]!r}")
    for part, objects in into:
        if not any(part in a and all(o in b for o in objects) for a, b in seen["goes"]):
            m["problems"].append(f"no arrow goes from {part!r} into {', '.join(objects)}")
    m["problems"] += [f"the 3 in {t!r} is not marked yellow" for t in fig.evaluate(PLAIN_THREES)]
    marked = fig.evaluate(YELLOW_THREES)
    if threes is not None and marked != threes:
        m["problems"].append(f"a yellow 3 stands in it {marked} time(s), not {threes}")
    return m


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
_DOWN, _UP, _RIGHT = ('<svg viewBox="0 0 18 12" aria-hidden="true" style="width:18px;height:12px;margin:6px auto;transform:rotate(%ddeg)">'
                      '<path d="M0 6H18" stroke="currentColor"/></svg>' % turn for turn in (90, -90, 0))
_HEALTHY = f'{_ROW}<div class="opm-canary-room"><div class="opm-canary-row">{_TWO}</div></div>'

# name: (body, the words the rule must use at phone width; None is healthy).
BROKEN = {
    "healthy": (_HEALTHY, None),
    "small": (f'<div style="{_BOX}font-size:8px">Tiny words</div>', "is 8.0 px"),
    "scaled": (f'<div style="{_BOX}font-size:14px;transform:scale(.5)">Shrunk words</div>', "is 7.0 px"),
    "broken-word": (f'<div style="{_BOX}width:60px;overflow-wrap:anywhere">Deployment</div>', 'breaks the word "Deployment"'),
    "clipped": ('<div style="width:80px;overflow:hidden;white-space:nowrap">Words that go on and on</div>', "is cut off by its box"),
    "outside-box": (f'<div style="{_BOX}width:80px;white-space:nowrap">Words that go on and on</div>', "sticks out of its box"),
    "box-in-box": (f'<div style="{_BOX}width:120px"><div style="{_BOX}width:200px">Wide</div></div>', "sticks out of its box"),
    "outside-window": ('<div style="width:600px;text-align:right">Far away</div>', "is cut off at the edge of the window"),
    "gone": (f'<div style="{_BOX}">One</div><div style="{_BOX}display:none">Two</div>', '"Two" is not shown'),
    "see-through": (f'<div style="{_BOX}">One</div><div style="{_BOX}opacity:0">Two</div>', '"Two" is not shown'),
    "hidden-arrow": (f'<div style="{_BOX}">One</div>{_DOWN.replace("width:18px", "display:none;width:18px")}<div style="{_BOX}">Two</div>', "an arrow is not shown"),
    "loud-arrow": ('<svg width="18" height="12"><path d="M0 6H18" stroke="currentColor"/></svg>', "an arrow is not hidden"),
    "arrow": (f'<div style="{_BOX}">One</div>{_DOWN}<div style="{_BOX}">Two</div>', None),
    "lost-arrow": (f'<div style="{_BOX}">One</div>{_RIGHT}<div style="{_BOX}">Two</div>', "an arrow points right at nothing"),
    "last-arrow": (f'<div style="{_BOX}">One</div>{_DOWN}', "an arrow points down at nothing"),
    "marked-three": (f'<div style="{_BOX}">replicas: <mark style="background:#fd0;color:#111">3</mark></div>', None),
    "plain-three": (f'<div style="{_BOX}">shop-web, 3 replicas</div>', "is not marked yellow"),
    "your-three": (f'<div style="{_BOX}">so your 3 arrives here</div>', "is not marked yellow"),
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
        found = measure(fig)["problems"]
        if want is None and found:
            failures.append(f"the healthy diagram {name!r} was refused: {found}")
        if want is not None and not any(want in f for f in found):
            failures.append(f"the diagram broken as {name!r} was not reported as {want!r} but as {found}")
        if name == "outside-window" and page.evaluate(SIDEWAYS) <= max(before, 1):
            failures.append("a diagram wider than the phone did not make the page scroll sideways")
        if name == "healthy":
            narrow = fig.evaluate(BESIDE)
            if fig.evaluate(NOT_STACKED):
                failures.append(f"a stacked diagram was refused as side by side: {fig.evaluate(NOT_STACKED)}")
    upload = {"opm module publish": ("Your machine", "Registry")}
    for name, arrow, bad in (("against its command", _DOWN, True), ("with its command", _UP, False)):
        page.evaluate(_INJECT, f'<div style="{_BOX}">Registry</div><div>{arrow}<code style="font-variant-ligatures:none">opm module publish</code></div>'
                               f'<div style="{_BOX}">Your machine</div>')
        found = measure(fig, upload)["problems"]
        if any("the arrow of 'opm module publish' goes from" in f for f in found) != bad or (found and not bad):
            failures.append(f"an arrow that goes {name} was {'not reported' if bad else 'refused'}: {found}")
    parts = [("web", ["shop-web"]), ("db", ["shop-db"])]
    for name, objects, bad in (("into the objects of another component", ("shop-db", "shop-web"), True), ("into its own objects", ("shop-web", "shop-db"), False)):
        page.evaluate(_INJECT, "".join(f'<div style="{_BOX}">Component {c}</div>{_DOWN}<div style="{_BOX}">Service {o}</div>' for (c, _), o in zip(parts, objects)))
        found = measure(fig, into=parts)["problems"]
        if any("no arrow goes from 'web' into shop-web" in f for f in found) != bad or (found and not bad):
            failures.append(f"an arrow that goes {name} was {'not reported' if bad else 'refused'}: {found}")
    page.evaluate(_INJECT, BROKEN["marked-three"][0])
    for threes, bad in ((2, True), (1, False)):
        found = measure(fig, threes=threes)["problems"]
        if bool(found) != bad or (bad and f"a yellow 3 stands in it 1 time(s), not {threes}" not in found):
            failures.append(f"one yellow 3 where {threes} must stand was {'not reported' if bad else 'refused'}: {found}")
    page.evaluate(_INJECT, f'<div style="{_BOX}">Registry</div>')
    if not any("no arrow for" in f for f in measure(fig, upload)["problems"]):
        failures.append("a command that the diagram does not show was not reported")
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
        print(f"ok   canary {url}: {sum(want is not None for _, want in BROKEN.values())} broken diagrams, an arrow against its command, one into the wrong objects, a missing yellow 3, a stacked one, one side by side, a fixed and a system colour reported; the healthy ones pass")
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
