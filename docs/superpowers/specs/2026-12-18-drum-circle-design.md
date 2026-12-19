# Rhythmicle — Design

Date: 2026-12-18 · Status: approach A approved; this doc awaits review together with the plan.
App name **Rhythmicle** (the owner's spelling), shown everywhere the user sees a name. The code name stays `DrumCircle` and
the bundle ID `com.GalAshk.DrumCircle`.

## 1. Intent

A personal iPad, Mac and iPhone app for designing drum loops on a **circular display**: every drum voice is a ring around a
shared centre, its hits are points on the ring, joined into a polygon for kick/snare-type voices and drawn as dots
for hi-hats (as in the @chaostheory.mp4 videos: "Rumba clave", "Breakbeat", "Seven drum beats, seven shapes"). A playhead sweeps clockwise from 12 o'clock.

Uses, all for the owner himself:
- **Drum practice** — play along on a real kit, with a tempo trainer and count-in.
- **Making beats** — sketch loops, export them as audio or MIDI.
- **Live jamming** — switch between patterns on the fly without a gap.

Not an App Store product (no onboarding, accounts, monetisation, analytics).

## 2. Goals, non-goals, anti-goals

Goals
- Sample-accurate timing, including polyrhythms (e.g. 5 against 16), swing and humanize.
- Editing by tapping the circle; changes are heard on the next pass of the playhead without stopping.
- Multi-bar songs ("boxes") with live switching at the bar line.
- Audio export. **MIDI is postponed** (owner, 19 December 2026): MIDI-file export and live MIDI out are described below for later,
  not built now. Ableton Link is skipped.

Non-goals (v1)
- Rings with different loop lengths that drift (polymeter) — every ring in a box spans the same bar.
- Mic / e-kit accuracy scoring, MIDI *input* from an e-kit.
- Android, Apple Watch, cloud sync, sharing between users.
- Effects (reverb, EQ), per-ring panning, sample editing.

Anti-goals (would be a failure even if it "works")
- Audible jitter or flams that are not in the pattern; any dropout when editing or switching boxes.
- A box switch that cuts a bar short or lands late.
- Losing a saved pattern because of a crash or a bad file.

## 3. Constraints

- Platform: iOS / iPadOS **18.0+** (gives `@Observable`, Swift 6 `Synchronization.Atomic`) and **macOS 15.0+**.
  - **iPad is the primary target** and the device for every on-device check: the owner's iPad runs iPadOS 26, which
    Xcode 26.3 (the newest for his Intel Mac) supports.
  - **iPhone** layout is in scope but checked on the simulator only: his iPhone runs iOS 27, which Xcode 26 can't run
    apps on. Real-iPhone checks come later, through TestFlight (paid developer account; by the owner's information this
    works until April 2027) or a one-off install from an Apple silicon Mac.
  - **Mac** is a native macOS target in the same project, sharing the screens and the package. Not Catalyst, not
    "Designed for iPad".
- Language: **Swift 6** language mode, strict concurrency. UI in **SwiftUI**. Audio on **AVAudioEngine** with an
  `AVAudioSourceNode` render callback; MIDI via **CoreMIDI** (`MIDISendEventList`).
- No third-party runtime dependencies, except Ableton **LinkKit** in the optional last phase.
- Build tooling: **XcodeGen** (`project.yml`) so Claude Code never hand-edits `project.pbxproj`; all pure logic in a
  local Swift package `DrumCore` (targets `DrumCore` = model/timing, `DrumAudio` = renderer/kits/export) that runs
  `swift test` on macOS without a simulator.
- Owner has a Mac without Xcode yet → setup is part of the plan. Free Apple ID works for everything **except** Link,
  which needs Apple's multicast entitlement (paid Developer Program + approval request).
- Real-time rule: the audio render callback never allocates, locks, logs, or touches Swift actors/`@MainActor` state.

## 4. Approaches considered

| | Approach | Trade-off | Verdict |
|---|---|---|---|
| A | Own beat-timeline scheduler inside an `AVAudioSourceNode` render callback; same renderer used for offline export and MIDI timestamps | More code up front; the core needs careful tests | **Chosen** — exact polyrhythms, bar-line switching, tempo ramps and Link all fall out of one model |
| B | AudioKit sequencer (`AppleSequencer`/`MIDISampler`) | Quick first sound; tick grid rounds polyrhythms, live switching and ramps fight the library, external dependency | Rejected |
| C | Flutter / React Native | Cross-platform not needed; weaker audio timing | Rejected |
| D | Web app (Web Audio) | No CoreMIDI, no Link, iOS Safari audio limits | Rejected |

## 5. Musical model

- **Beat** = quarter note. All timing is expressed in beats on one timeline; seconds only at the audio edge.
- **Meter** `beats/unit`, beats 1–32, unit ∈ {2, 4, 8, 16}. Bar length in beats = `beats × 4 / unit`
  (4/4 → 4, 7/8 → 3.5, 12/8 → 6).
- **Ring**: one voice (`VoiceRole`), `stepCount` 2–32, hits on steps. A box holds 1–8 rings. Every ring spans the whole
  bar, so step *i* of *N* sits at `i/N` of the bar → polyrhythm comes free.
- **Hit**: `step`, `velocity` 0.05–1.0 (default 1.0 = "on"), `offset` −0.5…<0.5 of a step (micro-timing, only set by
  the tap pad with snapping off).
- **Velocity → loudness**: gain = velocity². On screen, velocity is the dot's **brightness** (opacity 0.35 + 0.65·v, never under 0.45, so that the
  quietest hit still stands out from an empty step).
- **Swing** 50–75 % (50 = straight, 66.7 ≈ triplet shuffle). Applies only to rings with an even step count: odd steps
  move later by `(2·swing − 1) × stepLength`.
- **Humanize** — two sliders 0–100 %: timing jitter up to ±20 ms, velocity jitter up to ±0.30 (clamped 0.05–1.0).
  Deterministic: seeded from (bar index, ring index, step), so a bar sounds the same when re-rendered (export = playback).
- **Ring style**: *shape* (hits joined into a polygon; 2 hits → a line, 1 hit → a dot) or *dots* (hits drawn as
  separate glowing dots, no lines). Default by voice: dots for closedHat, openHat, pedalHat, ride, crash, shaker,
  click; shape for everything else. Changeable per ring. (From the reference video: kick and snare are shapes,
  hats are dots.)
- **Mute / solo** per ring: if any ring is soloed, only soloed rings sound; muted rings never sound.
- **Changing a ring's step count** remaps hits: each hit's position `step/N_old` goes to the nearest step of the new
  count; collisions keep the louder hit.

## 6. Boxes, chain and transport

- **Box** = one bar: name ("A"…), meter, optional BPM override, rings, feel (swing + humanize), optional background
  tint (RGB). 1–16 boxes per song. Presets set the tint; the user can pick one per box.
- **Song** = BPM (30–300), boxes, **chain** (list of box + repeats 1–16), kit, count-in bars (0/1/2), tempo trainer.
- **Play modes**
  - *Jam* (default): loop the current box. Tapping another box **queues** it; the switch happens exactly at the end
    of the current bar. Tapping the queued box again cancels.
  - *Chain*: play the chain in order, then loop the chain. Tapping a box while it plays in Chain mode switches to Jam
    with that box queued. While stopped it only selects the box, and play begins at its first entry in the chain
    (a box that is not in the chain: at the top of the chain).
- **Tempo**: effective BPM of a bar = `(box.bpmOverride ?? song.bpm) + trainerIncrease`. Tempo changes only at bar lines.
  `BarPlan.bpm` is the exact played tempo: everything that needs the tempo uses it and never recomputes it from
  `song.bpm + trainerIncrease`, which skips the limits and can round to just beside the trainer's target.
- **Tempo trainer**: adds `stepBPM` (1–10) every `everyLoops` (1–32) loops until `song.bpm + increase` reaches
  `targetBPM`. A *loop* is one bar in Jam mode, one full chain pass in Chain mode. Stopping playback resets the increase.
- **Count-in**: 0–2 bars of click in the first box's meter before bar 1; click on every beat, beat 1 louder (v 1.0 vs 0.6).
- Deleting the box that is playing or queued: playback moves to the first remaining box at the next bar line; chain
  entries pointing at a deleted box are removed. In Chain mode the chain carries on with its next entry instead; the
  first remaining box applies in Jam mode, or when the chain has nothing left to play. The bar already playing is heard
  to its end.

## 7. Sound

- **Built-in "Synth" kit**, generated in code at launch (no sample licences, deterministic): kick, snare, rim, clap,
  closed hat, open hat, pedal hat, low/mid/high tom, ride, crash, cowbell, clave, shaker, click.
- **Import kit from Files**: pick a folder of WAV/AIFF/CAF/M4A/MP3 one-shots; filenames are matched to roles by keyword;
  files are converted to mono at 48 kHz, and to the engine's rate when the kit is loaded. Silence before the sound is cut, so that it starts on its hit
  (owner question 17), and the sound is trimmed to 4 s. Folder names help where filenames say too little ("Open Hats/Hat
  01", "Toms/Low 1"). Loops, and files whose drum is in doubt, are left out. Missing roles fall back to the Synth kit.
  Suggested source for real kits: any CC0 pack (owner's choice).
- Engine: 48 kHz (or hardware rate), mono mix (the same on both channels), 64-voice pool (oldest voice stolen, with a 5 ms fade), open hat choked by closed/pedal hat.
- **Level**: the voices are added up freely, then halved. Above three quarters of full scale a soft knee bends the curve, so
  the output never passes full scale; quieter material stays unchanged in shape. Playback and export use the same stage.
- Audio session: `.playback`, background audio enabled (keeps playing with screen locked), preferred IO buffer 5 ms,
  option "Mix with other apps" in Settings (off by default). About 5 s after a stop, once every sound has ended, the engine
  is switched off to save battery, and an app that Rhythmicle had interrupted may go on; play starts it again at once.
- **Output changes**: when the output in use disappears (headphones unplugged, Bluetooth disconnected), the sound
  stops at once, ringing voices included, so that nothing comes out of the speaker. It stays stopped until the user
  presses play, which starts the current box from its beginning. Any other change (a new
  output connected, another one chosen, a new sample rate) keeps playing from the start of the current box, without a
  count-in; this takes a moment, until it is clear that the old output was not lost. The tempo trainer then starts again
  from the song's tempo, and chain mode goes on from the box's first entry in the chain. The same on the Mac.
- **Interruptions** (a call, another app): playback stops. It goes on afterwards only if it was playing, the system allows
  it, and the interruption was shorter than 5 minutes or the app stayed in front.
- **Latency**: the playhead drawing and tap-pad timing subtract `outputLatency + ioBufferDuration` plus a manual
  offset slider (−50…+50 ms) in Settings. Just after a bar line the previous bar is still heard, with its own box, length
  and tempo; the playhead, the box strip and the tap pad go by what is heard.

## 8. Screens (see the three mock-ups on the canvas)

Visual direction from the mock-ups and the reference video: dark ground (#16132B, tinted per box — §6), panels
#211D3D, lines #3A3460, text #F1EEFA / muted #A9A3C7. One colour per voice family, as in the video:
kick & toms coral #FF6B4A · snare & rim yellow #F7D354 · clap magenta #E879F9 · hats, cymbals & shaker cyan
#6FD3F0 · cowbell, clave & click lilac #A99BFF. Typeface Archivo (variable width: condensed numerals for
BPM/meter); preset names in heavy caps-height display with the genre as a muted subtitle.

Circle drawing rules (from the video):
- Ring order outside → in = order in the lane list; new songs and presets put kick outermost, snare/clap next,
  hats innermost.
- Shape rings: translucent polygon fill (~12 %) + bright stroke; hit dots glow. Dots rings: hit dots only.
- Empty step positions are faint ticks (needed for editing), fading further while playing; a 16-tick bezel sits
  outside the outermost ring with longer ticks on beats.
- Playhead: a line from the centre plus a bright comet head on the outer bezel with a short trailing arc.
- When the playhead passes a hit, the dot flares and a thin ripple ring expands and fades (~250 ms); a soft radial
  glow in the centre pulses on kicks. Under Reduce Motion the playhead still moves, because it shows where the loop is, but
  without its tail, and there are no ripples or pulse (default, question 18e; the owner may change it).
- The gap between two rings is at most 0.24 of the outermost ring's radius, so that two or three rings stay close together
  (default, question 18b).
- A tap just outside the outermost ring toggles that step on the selected ring (default, question 18a).
- Background: radial gradient from the box tint at the centre to the ground colour at the edges.

**iPad** (primary): `NavigationSplitView` — sidebar with a **Boxes / Library** switch at the top, the circle large in the
centre with the title above it and the box strip and transport row below it, and a trailing column with the ring
lanes (a sheet, when the window and the sidebar leave under 360 pt for the circle). The Tap pad opens from the toolbar as a large sheet. All orientations.
**iPhone, and narrow iPad windows** (compact width): `TabView` with four tabs (Circle, Boxes, Tap pad, Library) and
the ring lanes under the circle, as in the mock-ups. iPhone is portrait only.
**Mac**: the iPad split view in resizable windows; see §8a.
Touch targets ≥ 44 pt on iPad and iPhone. The mock-ups are drawn phone-sized: on iPad and Mac follow their look and
components, not their tab bar or single-column layout.

1. **Circle** (editor): song/box title (big display name + genre subtitle), kit + save buttons; concentric rings (outermost = first ring) with step dots,
   hit dots, polygons and the playhead; ring lanes in the trailing column, or below the circle on iPhone (colour, name, hit count, − steps +, mute; tap = select,
   long-press = voice picker / solo / delete; "Add ring"); transport row (play/stop, BPM, meter, Feel sheet with
   swing + humanize), and a **box strip**: a row of mini-circle thumbnails of the song's boxes (as along the bottom
   of the video) — tap one to queue it while playing, or select it while stopped (that keeps Jam or Chain mode). Tap a step on a ring = toggle hit. **Velocity mode** toggle: drag up/down on a hit to change
   velocity.
2. **Boxes** (sidebar; a tab on iPhone): 2-column grid of box cards (mini circle, name, meter, BPM; borders show *playing* / *next*), add /
   duplicate / delete box, chain strip (pills "A×4", reorder by drag, + to add), Jam/Chain mode switch, tempo
   trainer card, count-in setting.
3. **Tap pad** (sheet; a tab on iPhone): voice chips to pick the ring, the selected ring large with snapped dots and dashed marks for raw
   taps, **Snap: Off / Ring grid** control, large pad — tap height sets velocity (top loud, bottom soft), Record
   toggle (recording overdubs pass by pass while the loop plays), Undo last pass.
4. **Library** (sidebar; a tab on iPhone): Presets (read-only; opening one creates a new editable song), My songs (rename, duplicate, delete),
   Kits (Synth + imported), Settings (latency offset, mix with others, MIDI out, Link when available).

Saving: autosave 1 s after the last edit, plus explicit "Save as…". Files are JSON (one per song).

## 8a. Mac app

- **Windows**: one song per window, several windows at once. Opening a song that is already open brings its window
  forward. Only one window plays at a time: starting one stops the other.
- **Keyboard** (physical key positions, so it works with any keyboard language; ignored while typing in a text field):
  space = play/stop · 1–9 = tap that box (queue while playing, select while stopped) · ←/→ = BPM −1/+1 ·
  ⇧←/⇧→ = BPM −10/+10.
- **Tap pad keys**, while the tap pad is open: F = kick, J = snare, K = closed hat; D and L can be set to any voice
  (defaults: D = clap, L = open hat). A key records onto the first ring with that voice and does nothing if the box has
  none. Velocity is 1.0, because keys have no height. Key times go through the same latency model as touches.
- **Menus**: New (⌘N, a blank song in a new window), Open… (⌘O), Save (⌘S, saves now; autosave stays on),
  Save As… (⇧⌘S), Export… (⌘E), New Window (⌥⌘N, opens on the library), Settings (⌘,).
- **Audio**: `AVAudioEngine` on the current output device, without `AVAudioSession`; latency is read from the device
  and follows device changes.
- **MIDI**: the virtual source "Rhythmicle" is visible to other apps on the same Mac.
- **Not on Mac**: Ableton Link, background-audio handling.

## 9. Output

- **Audio export**: current box × N repeats, or the whole chain × N passes; WAV 16-bit 48 kHz or M4A (AAC 256 kbps);
  rendered offline by the same renderer as playback (bit-identical timing); the last sounds ring out, at least 2 s; shared via share sheet.
- **MIDI file**: SMF type 1, 960 PPQ, one track per ring + a conductor track (tempo + time-signature per bar),
  channel 10, General MIDI drum notes; ring hits keep swing/offset (rounded to ticks), humanize included.
- **Live MIDI out** (CoreMIDI): virtual source "Rhythmicle", plus sending to chosen destinations (USB, network
  session, Bluetooth); note-off 50 ms after note-on; events time-stamped from the render clock. Count-in clicks are
  not sent.
- **Ableton Link** (optional, last; iPad and iPhone only): tempo and bar phase follow the Link session (quantum = beats in the current
  bar); needs the multicast entitlement.

GM note map: kick 36, rim 37, snare 38, clap 39, closed hat 42, pedal hat 44, open hat 46, low tom 45, mid tom 47,
high tom 50, crash 49, ride 51, cowbell 56, clave 75, shaker 70 (maracas), click 76 (hi wood block).

## 10. Design skills and how they are used

Installed in Claude Code before UI work (plan Task 0):
- **frontend-design** (Anthropic, `claude-plugins-official`): sets the visual direction and token system in the
  "Visual system" task (rings-inside-rings, shape/dots styles, per-voice colour and the drawing rules above stay); web-oriented, so it's asked for tokens and principles, not code.
- **UI/UX Pro Max** (nextlevelbuilder): SwiftUI-aware rules — palettes, type pairing, accessibility and contrast
  checks; run at the end of each screen task as a review checklist.
- **mobile-app-ui-design** (ceorkm): mobile navigation, touch targets, iPhone ↔ iPad patterns; consulted at the start
  of each screen task.

## 11. Presets (v1)

Positions are 0-based steps. "8ths" = every even step of 16, "16ths" = all 16. Rings are listed outermost first
(shape rings, then dot rings). ◆ = read off the reference video "Seven drum beats, seven shapes" (@chaostheory.mp4)
or the owner's earlier screenshots of the same channel — the step positions come from the angles of the points;
BPMs are typical genre tempos (not readable from a still). Tint = the box background colour at the centre.
Our choice, not read from the picture: the sounds (rim, low tom) of the two extra shapes in Rumba clave, and the
tempo and tint of UK garage, which the pictures show only as a thumbnail. UK garage's hats sit on 8 steps because swing
delays odd steps: at 60 % that puts them at 0.6 of each beat, as measured in the picture.

| # | Preset (id) | Genre line | Meter, BPM | Tint | Rings (voice: N → hits) |
|---|---|---|---|---|---|
| 1 | ◆ House (`house`) | house | 4/4, 124 | navy #12264A | kick 16 → 0, 4, 8, 12 · clap 16 → 4, 12 · closedHat 16 → 0, 1, 3, 4, 5, 7, 8, 9, 11, 12, 13, 15 (v 0.6) · openHat 16 → 2, 6, 10, 14 |
| 2 | ◆ Reggaeton (`reggaeton`) | dembow | 4/4, 95 | amber #3D2A0C | kick 16 → 0, 4, 8, 12 · snare 16 → 3, 6, 11, 14 · closedHat 16 → 8ths |
| 3 | ◆ Boom bap (`boom-bap`) | hip-hop | 4/4, 90, swing 58 % | rust #3E1C10 | kick 16 → 0, 7, 10 · snare 16 → 4, 12 · closedHat 16 → 8ths |
| 4 | ◆ Trap (`trap`) | trap | 4/4, 70 (= 140 half-time) | purple #2A1640 | kick 16 → 0, 3, 10 · clap 16 → 4, 12 · closedHat 16 → 0–14 (v 0.7) · closedHat 24 → 22, 23 (v 0.6, the triplet roll) |
| 5 | ◆ UK garage (`uk-garage`) | 2-step | 4/4, 130, swing 60 % | dark green #10301F | kick 16 → 0, 10 · snare 16 → 4, 12 · closedHat 8 → 1, 3, 5, 7 |
| 6 | ◆ Drum and bass (`dnb`) | drum and bass | 4/4, 174 | teal #0E2C38 | kick 16 → 0, 10 · snare 16 → 4, 12 · closedHat 16 → 8ths |
| 7 | ◆ Amen break (`amen`) | jungle | 4/4, 165 | maroon #3A1020 | kick 16 → 0, 2, 10, 11 · snare 16 → 4, 7, 9, 12, 15 · ride 16 → 8ths |
| 8 | ◆ Funk (`funk`) | breakbeat | 4/4, 100 | deep blue #0F2038 | kick 16 → 0, 2, 10, 13 · snare 16 → 4, 7, 9, 12, 15 (7, 9, 15 v 0.4) · closedHat 16 → 16ths except 7 (odd steps v 0.5) · openHat 16 → 7 |
| 9 | ◆ Rumba clave 3-2 (`rumba-clave`) | clave | 4/4, 100 | wine #3A1030 | clave 16 → 0, 3, 7, 10, 12 · rim 16 → 3, 6, 11, 14 (v 0.7) · tomLow 16 → 3, 4, 8, 10 (v 0.7) |
| 10 | Rock (`rock`) | rock | 4/4, 110 | slate #1C2230 | kick 16 → 0, 8, 10 · snare 16 → 4, 12 · closedHat 16 → 8ths |
| 11 | Reggae one drop (`one-drop`) | reggae | 4/4, 76, swing 62 % | green #12301E | kick 16 → 8 · rim 16 → 8 · closedHat 16 → 8ths |
| 12 | Son clave 3-2 (`son-clave`) | clave | 4/4, 100 | wine #3A1030 | kick 16 → 3, 8, 11 · clave 16 → 0, 3, 6, 10, 12 |
| 13 | Bossa nova (`bossa`) | bossa nova | 4/4, 130 | olive #2A2E12 | kick 16 → 0, 3, 4, 7, 8, 11, 12, 15 · rim 16 → 0, 3, 6, 10, 13 · closedHat 16 → 8ths |
| 14 | 6/8 bell (`bembe`) | bembé | 12/8, 110 | ochre #3A2A10 | kick 12 → 0, 3, 6, 9 · cowbell 12 → 0, 2, 4, 5, 7, 9, 11 · shaker 12 → all (v 0.5) |
| 15 | Polyrhythm 3:4:5 (`poly-345`) | polyrhythm | 4/4, 90 | indigo #1E1A44 | cowbell 3 → all · clave 4 → all · rim 5 → all |

## 12. Left to the builder

Exact SwiftUI view decomposition, animation details, synth-voice DSP recipes (within §7), icon set (SF Symbols),
file and type names beyond those the plan pins, and wording of secondary UI text.
