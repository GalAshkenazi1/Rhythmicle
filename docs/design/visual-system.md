# Visual system

For the people building screens. Behaviour is in the spec (§8); this file holds the numbers. Colours and type are in
`App/Design/Theme.swift`: use those, never a hex value in a view.

**Must not change without the owner:** rings inside rings with the kick outermost · shapes for kick and snare, dots for
hats · one colour per voice family · dark ground, tinted per box · the comet playhead. The circle is the one bold thing on
a screen; everything around it stays flat and quiet (no shadows, no gradients on cards, no decorative motion).

## Colours

| Token | Value | On ground | On panel | Lowest on a preset tint | Use |
|---|---|---|---|---|---|
| `ground` | #16132B | | | | window, text on light buttons |
| `panel` | #211D3D | 1.1 | | | cards, tiles, selected lane |
| `line` | #3A3460 | 1.6 | 1.4 | 1.2 | borders and dividers, decoration only |
| `text` | #F1EEFA | 15.8 | 14.0 | 12.0 | text, icons, the play button's fill, the playing box |
| `muted` | #A9A3C7 | 7.5 | 6.7 | 5.7 | secondary text, inactive icons |
| coral | #FF6B4A | 6.4 | 5.7 | 4.9 | kick, toms · Record |
| yellow | #F7D354 | 12.4 | 11.0 | 9.4 | snare, rim · "next" box: dashed border, in the strip and on the Boxes screen |
| magenta | #E879F9 | 7.3 | 6.5 | 5.6 | clap |
| cyan | #6FD3F0 | 10.5 | 9.4 | 8.0 | hats, cymbals, shaker · switches and progress |
| lilac | #A99BFF | 7.6 | 6.7 | 5.7 | cowbell, clave, click |

Contrast is WCAG 2.x; text needs 4.5, drawn shapes 3. **No value was changed from the spec:** none failed.

- `line` is too faint to carry meaning. A state needs a `text` or family-coloured border, or a `panel` fill, plus a word
  or an icon. With Increase Contrast on, draw borders in `muted`.
- The app's tint is `text`. Buttons filled with it need `.foregroundStyle(Theme.ground)`; give every `Toggle` the
  `CheckToggleStyle`: cyan, as in the mock-ups. (The system's switch misses quick taps inside a scroll view on iPadOS 26.3.)
- A disabled button is drawn at 0.35 (`PressStyle`).
- Chain: the entry that is heard is filled with `text`; the one that plays first has a play sign and a `text` border.
- Background: `Theme.background(tint:)`, centred on the circle. Pass `radius:` = ¾ of the width on iPhone.
- A tint the user picks must keep `Contrast.ratio(muted, tint) ≥ 4.5`. All preset tints do (tested).

**Colour blindness** (Machado 2009, full deficiency; CIEDE2000, under about 10 is hard to tell apart in small dots):

| Pair | Normal | Protan | Deutan | Tritan |
|---|---|---|---|---|
| coral / yellow | 40 | 24 | 14 | 25 |
| coral / cyan | 60 | 42 | 45 | 68 |
| yellow / cyan | 45 | 44 | 48 | 45 |
| magenta / cyan | 40 | 18 | **8** | 65 |
| cyan / lilac | 27 | 15 | 10 | 21 |
| magenta / lilac | 16 | **4** | **2** | 32 |

Kick, snare and hat stay apart for everyone. Clap and cowbell or clave look the same to a red-green colour-blind person, so
ring position and the lane's name must tell them apart. Never name a voice by colour alone.

## Type

Archivo, one family. All sizes are in points at the default text size.

| Token | Font | Use |
|---|---|---|
| `title()` | 34 extra bold | song name, screen title. One line, `minimumScaleFactor(0.7)`; two lines at the accessibility sizes. Also the letter on a box card |
| `body()` | 17 regular | everything; `.bold()` for lane names, section headings, step counts (add `.monospacedDigit()`) and a card's meter and BPM line |
| `caption()` | 13 regular | genre line, tile labels, usually `muted`; `.bold()` for the letter in the box strip |
| `numeralStyle(size:)` | condensed bold, equal-width digits | only the BPM and meter tiles, 34 |

- Text follows Dynamic Type by itself. For numerals use the view modifier `.numeralStyle(size:)`, which scales like `.title`.
  `Typography.numeral(size:)` is fixed: use it only in a `Canvas` or a thumbnail.
- `.width(.condensed)` does nothing to Archivo, without a warning. Only the numeral functions are condensed.
- At the accessibility sizes the transport tiles wrap to two rows; no text is cut.
- macOS has no Dynamic Type; the sizes stay as they are. The font needs `ATSApplicationFontsPath` there (Task 21a).

## Spacing and shape

| What | Points |
|---|---|
| Steps | 4, 8, 12, 16, 24, 32 |
| Screen margin | 24 iPad and Mac, 16 iPhone and sidebar |
| Gap between cards / inside a card | 8–12 / 16 |
| Corner radius | 12 buttons and pills, 16 cards and tiles, 20 the pad; chips and Record are capsules |
| Border | 1; 2 for selected, playing, next |
| Touch target | `Theme.hitSize` 44, with 8 between neighbours |
| Play button | 60 round |

## The circle

`R` = radius of the outermost ring. `g` = ring gap: 0.24 R up to 4 rings, 0.72 R ÷ (rings − 1) from 5.
Sizes are radii unless they say otherwise. `arc` = distance between two steps on that ring.

| Part | Size | Opacity (of the family colour, or `text`) |
|---|---|---|
| Ring track | line 1; selected 1.5 | 0.30; selected 0.50 |
| Empty step | 0.03 g, at least 1.5 | 0.25; while playing 0.15 |
| – on the selected ring | 0.03 g, at least 2 | 0.40; while playing 0.30 |
| Polygon | line 0.03 g, at least 1.5, round joins | line 0.90, fill 0.12 |
| Hit, shape ring | 0.15 g, at most 0.3 arc, never under 3 pt | 0.35 + 0.65 v, never under 0.45 |
| Hit, dots ring | 0.10 g, same limits | same |
| Hit glow | 2.4 × the dot, radial fade to 0 | 0.45 × the dot's opacity |
| Bezel | starts 1.09 R from the centre, line 1 | |
| – beat tick / other tick | length 0.05 R / 0.025 R | `text` 0.60 / 0.30 |
| Playhead line | centre to comet head, width 0.02 g, at least 1.5 | `text` 0.50 |
| Comet head | 0.035 R, centred 1.09 R from the centre; glow 0.11 R | `text` 1.0, glow 0.70 → 0 |
| Comet tail | 36° of arc behind the head, width 0.05 g, at least 2 | `text` 0.70 → 0 |
| Centre glow | 0.28 R, coral, radial fade to 0 | 0.25; on a kick 0.50 |
| Step cursor | upright square frame round the step, half its side = a hit's radius on that ring + 5; line 1.5, corners 3 | `text` 1.0, on a line of 4 in `ground` 0.80 |
| Muted ring | | everything × 0.35, but not the step cursor |

- Hits are drawn where they sound, with their swing and micro-timing, so the playhead, the flare and the sound meet. Empty steps
  stay on the even grid.
- Draw order: background, centre glow, bezel, then per ring from the outside in (track, empty steps, polygon, hits),
  ripples, step cursor, playhead.
- The step cursor is the only square on the circle, so its form alone tells it from hits, ripples, the comet and the track. It
  stays still while playing and jumps from step to step without an animation.
- **Inset:** `CircleLayout`'s default, 1/6 of half the view's shorter side, so R = 5/6 of that half. Only thumbnails pass their own.
  The comet with its glow (0.20 R beyond R), beat ticks (0.14 R), a kick's glow (0.09 R) and its ripple (0.04 R + 18 pt) all fit.
- Glows are radial gradients, not blurs: a blur per dot is too slow at 8 rings × 32 steps.
- Thumbnails (52 pt, inset 4; larger on a box card): tracks, polygons with the 0.12 fill (line 0.05 R) and dots of 0.075 R, at
  most 0.35 of the gap or the arc, at least 0.75. Flat halo of twice the dot at 0.18. No ticks, empty steps, centre glow or playhead.
- The limits keep the quietest hit larger and brighter than an empty step, even with 8 rings of 32 steps and the inspector
  open. Below about velocity 0.5 a hit falls under 3:1 (coral at v 0.4: 2.6); it gets no rim (question 18c).

## Motion

| What | Timing | Reduce Motion |
|---|---|---|
| Playhead | follows the sound, no easing | line and head only, no tail |
| Hit flare | dot to `text` colour, back over 250 ms | same, without growing |
| Ripple | dot edge +0 → 18 pt, opacity 0.6 → 0, 250 ms, ease out | none |
| Kick glow | 0.50 → 0.25 over 250 ms | stays at 0.25 |
| Press | opacity 0.7 within 100 ms | same |
| Selection, box change | 150 ms ease out; tint fades 250 ms | instant |

Flares, ripples and the glow are computed from the play position, never stored animations.

## Sizes at 32 steps

Distance between steps along the ring, in points, sidebar closed unless noted, with `CircleLayout`'s default inset. "Rim" is the
depth of the rim-tap area at 3 and 9 o'clock (above and below in landscape); it begins 22 pt outside R.

| | R | Outermost | 4 rings: 2nd, 3rd, 4th | 8 rings: gap, innermost | Rim |
|---|---|---|---|---|---|
| 13-inch portrait (1032), inspector closed | 430 | 84 | 64, 44, 24 | 44, 24 | 64 |
| 13-inch portrait, inspector open | 305 | 60 | 46, 31, 17 | 31, 17 | 39 |
| 13-inch landscape, sidebar and inspector open | 291 | 57 | 43, 30, 16 | 30, 16 | 36 |
| 11-inch portrait (820), inspector closed | 342 | 67 | 51, 35, 19 | 35, 19 | 46 |
| 11-inch portrait, inspector open | 217 | 43 | 32, 22, 12 | 22, 12 | 21 |
| 11-inch landscape, sidebar and inspector open | 203 | 40 | 30, 21, 11 | 21, 11 | 19 |
| iPad mini portrait (744), inspector closed | 310 | 61 | 46, 32, 17 | 32, 17 | 40 |
| iPad mini portrait, inspector open | 185 | 36 | 28, 19, 10 | 19, 10 | 15 |
| iPad mini landscape, sidebar and inspector open | 171 | 34 | 26, 17, 9 | 18, 9 | 12 |
| iPhone portrait (390), estimated | 162 | 32 | 24, 17, 9 | 17, 9 | 10 |

- Measured in Task 17 (11-inch landscape worked out from the other two). Toolbar, title, box strip and transport take 334 pt, which
  decides R in landscape; in portrait the width does. The inspector is 300 wide, because "Closed hat" does not fit in 280.
- The step buttons are at the trailing end of the box strip, so they cost no height.
- 44 pt needs a ring radius of 224 at 32 steps, 112 at 16.
- A tap outside the outermost ring toggles the nearest step *by angle* on the selected ring. Every ring then has the outermost ring's
  distance or a little more: over 44 pt in portrait with the inspector closed, less wherever R is under 224.
- Below a radius of 224 a tap can therefore still land on the neighbouring step. The precise route is the step cursor
  (previous, next, toggle) for the selected ring. It has to work without VoiceOver too, so it needs visible buttons.
- In portrait the inspector starts closed, so that the circle takes the full width.

## Navigation

- iPad and Mac: split view, as in the spec. iPhone: 4 tabs, within the limit of 5.
- Transport row at the bottom of the circle column, play on the left as in the mock-ups: within reach of the left thumb
  on a held iPad. Box strip directly above it, since both are used while playing.
- Icon-only buttons need an accessibility label. Drags (velocity, BPM, chain order) need a button or adjustable action too.
  What can be dragged gets no context menu: both want the long press.

## Ideas for the owner

Asked as question 18 in `docs/QUESTIONS.md`. A default is chosen for each; the owner may change it.

| | Idea | Default |
|---|---|---|
| 18a | Tap just outside the circle to toggle a step on the selected ring | yes |
| 18b | Ring gap at most 0.24 R, as in the mock-up | yes |
| 18c | A thin full-strength rim around quiet hits | no |
| 18d | Titles in capitals, as in the videos | no, "Amen break" |
| 18e | The playhead keeps moving under Reduce Motion | yes, without its tail |

Not asked: a darker lilac would separate cowbell and clap for red-green colour-blind viewers. Only worth it if someone needs it.

## What the design skills said

- `frontend-design`: one family, one bold element, no decorative capitals or cards. Kept; its web layout advice doesn't apply.
- `mobile-app-ui-design`: 44 pt targets, 4/8 spacing, actions low on the screen. Kept. Not taken: celebration effects, gloss on
  buttons, monospaced digits from a second font (Archivo's own equal-width digits do it).
- `ui-ux-pro-max`: contrast 4.5 and 3, never colour alone, Reduce Motion, Dynamic Type, buttons as an alternative to drags.
  No fix to a colour was needed.
