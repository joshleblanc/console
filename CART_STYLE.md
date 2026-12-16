# Cart style guide

This is the console's visual floor, in rules you can check. It exists because a
cart that is mechanically finished still looks unfinished if its type is
DragonRuby's default face at hand-picked pixel sizes and its panels are 1px
outlines -- and because "make it look good" is not something a cart author, or
an AI author, can act on. Every rule below is a number, a token or a yes/no
question about one PNG.

A cart is **not done** until `./bin/look` has been run and every capture passes
every rule here. See [AGENTS.md](AGENTS.md) for that rule in the project's own
terms.

---

## The loop

```sh
./bin/look arcade                  # every scene -> shots/look/arcade/*.png
./bin/look arcade --dwell 90       # give each scene longer to settle
```

`bin/look` boots the cart once, captures each scene after a settling period,
and prints this file's checklist. A cart with a `look.script` (see
`samples/starter/look.script`) runs that sequence instead: scripted pointer
and action commands capture resting, hover, focus and held-pressed states,
scene transitions and effects as named PNGs. Then read the PNGs and score them:

1. Open every PNG in `shots/look/<cart>/`.
2. Walk the checklist at the bottom of this file, on every image.
3. Fix the cart, not the checklist. Then run `bin/look` again.

An item is not "mostly fine". Either the text is inside its container or it is
not; either the accent marks the interactive thing or it does not.

---

## 1. Art direction

**1.1** The cart's entry file starts with one sentence, in this form, before any
code:

```ruby
# ART: a rusted orbital dock at dawn -- cold blue steel, warm amber lamps,
#      quiet and industrial
```

That sentence has to name four things: **the subject**, **one light source**,
**two or three colours**, and **the mood**. One light source is the rule that
does the most work: it decides where the highlights go, which is what stops a
screen reading as a pile of unrelated rectangles.

**1.2** Every colour on every screen comes from that sentence or from the
palette. Do not introduce a fourth hue for one element.

**1.3** Backgrounds are never a single flat colour: a `draw.vgradient`,
`draw.hgradient`, a `draw.radial_gradient` glow, a texture, or a sky/shape
layer (`draw.triangle`, `draw.circle`, `draw.ellipse`). Two stops are enough.
The console already paints a gradient, two glows and a scatter of specks behind
a cart that draws none, so a cart with no backdrop code passes this rule by
default. A cart that calls `background` takes the backdrop over, and then owes
this rule itself.

---

## 2. Type

Text picks a **role**, never a pixel size. The scale is `Console::Style::TYPE`
and is sized for 1280x720 at 1.0x:

| role | px | tracking | weight | use |
|---|---|---|---|---|
| `:display` | 104 | 3 | bold | title screens, win/lose, a score that *is* the screen |
| `:title` | 64 | 1 | bold | screen and dialog headings |
| `:heading` | 42 | 1 | bold | panel titles, section breaks |
| `:body` | 26 | 0 | regular | the default: anything a player reads |
| `:small` | 21 | 0 | regular | secondary readouts, table cells |
| `:caption` | 17 | 2 | regular | tracked caps furniture, above a value |

At 1280x720 that is body text at **2.03%** of the screen width and a wordmark
at **8.13%**.

```ruby
draw.text 'PAUSED',  x: 640, y: 400, role: :display, align: :center
draw.text 'hull',    x: 40,  top: 28, role: :caption, color: :muted
draw.text '84%',     x: 40,  top: 48, role: :heading
ui.label   text: 'Wave 3', x: 40, top: 28, role: :title
```

**2.1** `role:` only. A `size_px:` below **16** is a bug, with no exceptions:
the smallest role, `:caption`, is 17 and is always tracked capitals.
**2.2** At most **three** roles on one screen. More than three sizes is a
hierarchy nobody can read.
**2.3** Body text is `:body` or larger. `:small` is for secondary data, never
for sentences the player has to follow.
**2.4** Exactly one `:display` **or** one `:title` per screen, and it is the
thing the screen is about.
**2.5** `:caption` is written in capitals and labels something: `HULL`, `WAVE`,
`CREDITS`. A lowercase caption is a small body line with the tracking of a
label.
**2.6** Numbers compared down a column (scores, timers, damage) use the mono
face: `mono: true`, or `font: :mono`. Proportional digits do not line up. Keep
that face at `:small` or `:caption` -- `tiny.ttf` renders at its own bitmap
size and does not scale up the way the proportional face does, so a 64px timer
in it comes out small.
**2.7** The console ships a proportional pair, Roboto Regular (`font.ttf`) and
Roboto Bold (`font-bold.ttf`), and the role picks the weight: `:display`,
`:title` and `:heading` are bold, everything else is regular. Text that renders
in DragonRuby's built-in face means the cart passed a font that is not one of
the console's, or drew a raw label -- that is banned body text (7.1).

**2.8** Alignment is `align: :left` / `:center` / `:right` (never manual x
offsets), which moves only the horizontal anchor and works for `draw.tracked`
too. Size changes go through `scale:`; use `draw.measure_text` for containment
checks rather than estimating widths.
**2.9** A cart that draws CJK text names the CJK face -- `font: :cjk`, or
`Style.set(:font_cjk, ...)` for a face the cart ships. DragonRuby has no font
fallback, so glyphs missing from the face are simply missing.

---

## 3. Layout and hierarchy

The canvas is **1280x720**. Design at 1.0x; do not rely on scaling.

**3.1** Margins: **32px** from every screen edge to content. A full-bleed
header or footer is the exception, and its inner content still respects 32px.
**3.2** Spacing scale: **8, 16, 24, 32, 48**. Gaps between groups are 24 or 32;
gaps inside a group are 8 or 16. A 13px gap is a typo.
**3.3** Panels are on a grid: two columns of 592 + 32 gutter inside the 1216px
content width, or one 1216px column, or 384/400/384 with 32 gutters.
**3.4** One element per screen is obviously the most important, and that element
is either the largest text or the largest image -- not both.
**3.5** Text is not centred unless it is a single line with nothing beside it.
Left-align reading text.
**3.6** Interactive rows are full-width within their panel, so the target is the
row and not the word.

**3.7** Flow layout is `ui.stack`: direction, `gap:` and `padding:` in the
8/16/24/32 scale, no hand-added row offsets. Omit `h:` and anchor with `top:` so the stack
sizes to its content.

---

## 4. Surfaces

**4.1** Never draw a border-only rectangle as a card. A card is **filled**, has
**rounded corners** and sits **above** what is behind it. An outline
(`draw.panel outline: true`) is for focus rings and ghosted slots, not a card:

```ruby
draw.panel x: 32, y: 32, w: 384, h: 240,
           color: Style.get(:surface_raised),
           radius: Style.get(:radius),        # 6
           elevation: :mid                    # 6px shadow
```

**4.2** Radius is **4 to 8** (`Style.get(:radius)` is 6). A 1px radius reads as
a rendering bug; a 20px one on a 40px-tall row reads as a pill by accident.
**4.3** Elevation is one of `:low` (2), `:mid` (6), `:high` (12). Use one level
per layer: content surface `:low`, floating panel `:mid`, modal `:high`.
**4.4** Panel padding is at least **16px** on every side; the gap between a
panel's title bar and its content is **16px**.
**4.5** No panel is more than **40% empty**: the content's bounding box fills at
least **60%** of the panel's inner area. If it does not, the panel is too big.
**4.6** Rows are `Style.get(:row_h)` (34px), with `Style.get(:row_gap)` (6px)
between them, unless the row is an interactive target (6.1).
**4.7** Surfaces stack on a ladder, never on one grey: `:dark` -> `:panel` ->
`:panel_hi` -> `:border` steps at least **1.6:1** apart (1.69 / 1.76 / 1.78,
measured with `Console::Palette.contrast`). `:panel_d` is the inset tint used
inside a surface -- a chip, a bar track, a title plate -- not a step on the
ladder.

---

## 5. Colour

**5.1** One **accent** (`Style.get(:accent)`) and at most one **highlight**
(`Style.get(:accent2)`) on a screen. The highlight is for the one value the
screen is about -- a score, a timer, a cost.
**5.2** The accent means *interactive*. If a non-interactive label is accented,
the accent stops meaning anything.
**5.3** `good` / `warn` / `bad` are for status only, and are never a cart's
art-direction palette.
**5.4** Body text is `Style.get(:on_surface)` on a surface; `:muted` is for
secondary text and disabled controls only, and never below `:small`.
**5.5** Colour is never the only state signal. A selected row also moves, gains
a marker, changes weight or grows a bar -- colour alone fails for one in twelve
players.

---

## 6. Interaction

**6.1** Interactive elements are at least **40px** tall (`Style.get(:target)[:pointer]`).
A primary action -- start, confirm, buy, continue -- is at least **52px** tall
(`Style.get(:target)[:primary]`).
**6.2** Two primary actions are never adjacent. Put secondary actions between
them, or move one to another screen.
**6.3** Every control has four states: **resting**, **hover**, **focus**,
**pressed**. Focus is visible without hover (keyboard/controller), and pressed
is a held state while the pointer is down (or `:accept` is held on a focused
control), not just the click frame. The console's `ui.button` does all four at
runtime: state colour, a 2px plate lift on hover, a 2px press push, a growing
accent bar and a 2px focus ring.
**6.4** Every state change is accompanied by motion or a flash: a 120-200ms
`tween` (about 8 ticks; `ui.button` eases its state over 8 ticks), a scale
step, or an alpha flash. An instant jump is a bug.
**6.5** Nothing overlaps: text rects do not intersect each other or a sprite,
and no text leaves its container. `draw.text` and `ui.label` return the rect
they drew -- assert against it while building, do not eyeball it.
**6.6** A clickable region is the visible region. A row that highlights 384px
wide is clickable across 384px.
**6.7** The screen's one main action is `ui.button primary: true`: accent fill,
dark ink in every state, a breathing glow behind the plate, no accent bar.
Every other button stays on the surface fill, so the main action cannot be
mistaken for them.
**6.8** Buttons already play hover, press and confirm sounds on state edges.
Do not stack a cart's own click sound on top; pass `sound: false` on a button
that should be silent.

---

## Rendering quality

The console's `metadata/game_metadata.txt` sets `scale_quality=1` (linear
filtering), so scaled sprites and label glyphs stay smooth instead of
nearest-neighbour shimmer. **Pixel-art carts override this per sprite** with
`scale_quality_enum: 0` (nearest) or `scale_quality_enum: 3` (pixel-art
scaling) on `draw.sprite` / `draw.raw`; never revert the shared metadata. Use
`draw.polygon` for stars and other non-axis-aligned fills so their edges are
anti-aliased like `draw.circle` and `draw.ring`, rather than a fan of
hard-edged `draw.triangle` calls.

## Pixel-mode carts

A cart that calls `pixel_mode` is deliberately low-resolution, so the desktop
rules above are measured against the wrong screen: type is 8 logical pixels,
surfaces are flat, pointer targets are 12-14 logical pixels and the palette is
fixed. `bin/look` still prints the desktop checklist; score a pixel cart on
these instead (see [Pixel mode](README.md#pixel-mode-art-and-music-from-code)):

- the art-direction sentence at the top of the cart file, as rule 1;
- text in the pixel face at whole font scales, at most three sizes on a screen;
- every colour from the sixteen-colour palette (alpha only for scrims and fades);
- sprites from grids, drawn at whole multiples, never rotated;
- whole-pixel positions everywhere: nothing drawn between two pixels;
- the four control states, each with a different swatch or a motion step.

---

## 7. Banned

**7.1** Body text in DragonRuby's built-in face. Name a face only to change it:
`mono: true`, `font: :cjk`, or a font the cart ships.
**7.2** More than three type sizes on one screen.
**7.3** A flat single-colour background.
**7.4** Colour as the only state signal.
**7.5** Empty rectangles used as cards (border-only, flat, sharp-cornered).
**7.6** `size_px:` under 16 anywhere, and `size_enum:` anywhere in a cart -- the
ramp replaces it.
**7.7** Text that touches or crosses a panel edge.

---

## 8. Checklist

`./bin/look` prints this after every capture. Score it on every PNG.

```
[ ] 1  art direction: one sentence at the top of the cart file, naming subject,
       light, palette and mood
[ ] 2  type: role: only; nothing under 16px
[ ] 3  type: at most three roles on one screen; body is :body or larger
[ ] 4  type: exactly one :display or :title, and it is the subject
[ ] 5  surfaces: filled, rounded (4-8px), elevated -- never a border-only panel
[ ] 6  empty space: no panel more than 40% empty
[ ] 7  colour: one accent plus one highlight; the accent means interactive
[ ] 8  colour is never the only state signal
[ ] 9  targets: controls >= 40px tall, primary actions >= 52px
[ ] 10 two primary actions are never adjacent
[ ] 11 containment: nothing overlaps, no text leaves its container
[ ] 12 states: resting/hover/focus/pressed for every control (pressed while held)
[ ] 13 every state change has motion or a flash (eased, not an instant jump)
[ ] 14 banned: default-face body text, more than three type sizes, a flat
       single-colour background, colour-only state, empty rectangles as cards
```

---

## Tokens, in one place

Everything a rule above refers to is a `Console::Style` token, so a cart states
its look once and themes can move it:

```ruby
Style.get(:font)          # 'font.ttf', Roboto Regular: the default face
Style.get(:font_bold)     # 'font-bold.ttf', Roboto Bold: display/title/heading
Style.get(:font_mono)     # 'tiny.ttf', for columns of numbers
Style.get(:font_cjk)      # 'font-migu.ttf', opt-in for CJK carts
Style.get(:ui_sounds)     # true: buttons play hover, press and confirm
Style.type(:title)        # { px: 64, track: 1, weight: :bold }
Style.get(:radius)        # 6
Style.get(:elevation)     # { low: 2, mid: 6, high: 12 }
Style.get(:surface)       # the panel colour
Style.get(:surface_raised)# the panel colour one step up
Style.get(:on_surface)    # body text on a surface
Style.get(:target)        # { pointer: 40, primary: 52 }
Style.get(:pad)           # 6 -- inner pad for widgets
Style.get(:row_h)         # 34
Style.get(:row_gap)       # 6
```

`Style.theme :paper` flips the same geometry onto a light surface;
`Style.with(...) { }` overrides tokens for one widget. See "Theming" in
[README.md](README.md).
