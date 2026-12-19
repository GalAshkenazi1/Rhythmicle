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
| yellow | #F7D354 | 12.4 | 11.0 | 9.4 | snare, rim · "next" box (dashed border) |
| magenta | #E879F9 | 7.3 | 6.5 | 5.6 | clap |
| cyan | #6FD3F0 | 10.5 | 9.4 | 8.0 | hats, cymbals, shaker · switches and progress |
| lilac | #A99BFF | 7.6 | 6.7 | 5.7 | cowbell, clave, click |

Contrast is WCAG 2.x; text needs 4.5, drawn shapes 3. **No value was changed from the spec:** none failed.

- `line` is too faint to carry meaning. A state needs a `text` or family-coloured border, or a `panel` fill, plus a word
  or an icon. With Increase Contrast on, draw borders in `muted`.
- The app's tint is `text`. Buttons filled with it need `.foregroundStyle(Theme.ground)`; give every `Toggle` the cyan tint,
  because its white knob disappears on `text`.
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
| `title()` | 34 extra bold | song name, screen title. One line, `minimumScaleFactor(0.7)` |
| `body()` | 17 regular | everything; `.bold()` for lane names, section headings |
| `caption()` | 13 regular | genre line, tile labels, usually `muted` |
| `numeralStyle(size:)` | condensed bold, equal-width digits | BPM and meter 34, step counts and box names 22 |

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

`R` = radius of the outermost ring. `g` = ring gap, at most 0.24 R (so few rings don't get huge dots).
Sizes are radii unless they say otherwise. `arc` = distance between two steps on that ring.

| Part | Size | Opacity (of the family colour, or `text`) |
|---|---|---|
| Ring track | line 1; selected 2 | 0.30; selected 0.70 |
| Empty step | 0.03 g, at least 1.5 | 0.45; while playing 0.25 |
| Polygon | line 0.03 g, at least 1.5, round joins | line 0.90, fill 0.12 |
| Hit, shape ring | 0.15 g, at most 0.3 arc | 0.35 + 0.65 v |
| Hit, dots ring | 0.10 g, at most 0.3 arc | 0.35 + 0.65 v |
| Hit glow | 2.4 × the dot, radial fade to 0 | 0.45 × the dot's opacity |
| Bezel | starts 0.06 g + 3 outside R, line 1 | |
| – beat tick / other tick | length 0.14 g / 0.07 g | `text` 0.60 / 0.30 |
| Playhead line | centre to bezel, width 0.02 g, at least 1.5 | `text` 0.50 |
| Comet head | 0.025 R, glow 0.10 R | `text` 1.0, glow 0.70 → 0 |
| Comet tail | 36° of arc behind the head, width 0.05 g, at least 2 | `text` 0.70 → 0 |
| Centre glow | 0.28 R, coral, radial fade to 0 | 0.25; on a kick 0.50 |
| Muted ring | | everything × 0.35 |

- Draw order: background, centre glow, bezel, then per ring from the outside in (track, empty steps, polygon, hits),
  ripples, playhead.
- Everything but the comet's glow fits the 24 pt inset. The glow needs a canvas that reaches 0.10 R beyond the layout.
- Glows are radial gradients, not blurs: a blur per dot is too slow at 8 rings × 32 steps.
- Thumbnails (52 pt): tracks, polygons and dots only, dots at least 2. No ticks, glows or fill.
- A hit under about velocity 0.5 falls below 3:1 (coral at v 0.4: 2.6). Its size, several times an empty step's, shows
  that it is a hit.

## Motion

| What | Timing | Reduce Motion |
|---|---|---|
| Playhead | follows the sound, no easing | line and head only, no tail |
| Hit flare | dot to `text` colour, back over 250 ms | same, without growing |
| Ripple | dot edge +0 → 18 pt, opacity 0.6 → 0, 250 ms, ease out | none |
| Kick glow | 0.50 → 0.25 over 250 ms | stays at 0.25 |
| Press | opacity 0.7 within 100 ms | same |
| Selection, box change | 150 ms ease out; tint fades 250 ms | instant |

The spec says that *all* motion stops under Reduce Motion; the plan (Task 17) keeps the playhead moving without its tail.
This table follows the plan, because without a moving playhead the screen no longer shows where the loop is.

Flares, ripples and the glow are computed from the play position, never stored animations.

## Sizes at 32 steps

Distance between steps on the ring, in points, with the radii of the plan's Task 16 (inset 24, inner ring at 0.28 R).
iPad 11-inch portrait is 820 × 1180, sidebar closed.

| | R | Outermost | 4 rings: 2nd, 3rd, 4th | 8 rings: gap, innermost |
|---|---|---|---|---|
| Rings inspector closed | 386 | 76 | 58, 39, 21 | 40, 21 |
| Rings inspector open (280) | 246 | 48 | 37, 25, 14 | 25, 14 |
| iPad mini (744), inspector closed | 348 | 68 | 52, 36, 19 | 36, 19 |

- 44 pt needs a ring radius of 224 or more at 32 steps, 112 at 16.
- Advice for Task 17: start with the inspector closed in portrait (today it starts open), so that the circle takes the full
  width. The height should allow it: an estimated 800 pt remain after toolbar, title, box strip and transport.
- Inner rings can't reach 44 pt at 32 steps. Until the owner picks a way (see Ideas), the selected ring wins a tap between
  two rings, and VoiceOver's adjustable step cursor reaches every step.

## Navigation

- iPad and Mac: split view, as in the spec. iPhone: 4 tabs, within the limit of 5.
- Transport row at the bottom of the circle column, play on the left as in the mock-ups: within reach of the left thumb
  on a held iPad. Box strip directly above it, since both are used while playing.
- Icon-only buttons need an accessibility label. Drags (velocity, BPM, chain order) need a button or adjustable action too.

## Ideas for the owner

Nothing here is done; each needs a yes.

1. **Tap the rim:** tapping outside the outermost ring toggles that step on the *selected* ring. Every step of every ring then
   has a 76 pt target, without changing the look.
2. **Ring spacing:** with 2–3 rings, the plan's even spacing puts the hats far inside (0.28 R). The mock-up has them at
   0.5 R. Limiting the gap to 0.24 R would match it and enlarge the targets.
3. **Soft hits:** a thin full-strength rim around quiet hits would keep them readable on every tint.
4. **Title in capitals,** as in the videos ("AMEN BREAK")? The mock-ups write "Amen break", which is what we follow.
5. **Clap and cowbell** for red-green colour-blind viewers: a darker lilac would separate them. Only worth it if someone needs it.

## What the design skills said

- `frontend-design`: one family, one bold element, no decorative capitals or cards. Kept; its web layout advice doesn't apply.
- `mobile-app-ui-design`: 44 pt targets, 4/8 spacing, actions low on the screen. Kept. Not taken: celebration effects, gloss on
  buttons, monospaced digits from a second font (Archivo's own equal-width digits do it).
- `ui-ux-pro-max`: contrast 4.5 and 3, never colour alone, Reduce Motion, Dynamic Type, buttons as an alternative to drags.
  No fix to a colour was needed.
