# Meta plan: how the build runs

The detailed plan (`docs/superpowers/plans/2026-12-18-drum-circle.md`) has 32 tasks (0–26, plus 21a–21e for the Mac app). They're grouped below
into **sessions**. Each session is one Claude Code conversation that ends at a **checkpoint**, where the owner checks
something with his own eyes, ears or iPad before the next session starts. Starting each session fresh keeps
Claude Code's context small; progress carries over through the ticked checkboxes in the plan and the git history.

| Session | Plan tasks | Who | What gets built | Checkpoint (owner) |
|---|---|---|---|---|
| 0 | Task 0 | Owner (Claude Code can help with commands) | Mac setup: Xcode 26.3 (Intel Mac), Homebrew, XcodeGen, Node, plugins, simulator bridge | Every verification command in Task 0 passes |
| 1 | 1–9 | Claude Code | Repo, project skeleton, the whole musical core: model, timing, swing/humanize, scheduler, transport, editing, 15 presets, saving | `./scripts/test-core.sh` green; simulator screenshot shows sidebar, circle and inspector (once Xcode 26.3 is installed) |
| 2 | 10–14 | Claude Code + owner | Synth kit, lock-free plumbing, sample-accurate renderer, audio engine, kit import | **Hear it:** the Rock preset plays in the simulator and on the iPad; keeps playing with the screen locked; stops when Bluetooth headphones are switched off |
| 3a | 15–17 | Claude Code | Visual system (design skills), circle geometry, the Circle editor screen | **On the iPad:** tap hits on the circle while it plays; every step reachable at 32 steps; playhead in time with the sound; compare with `docs/design/mockups/circle-editor.png` |
| 3b | 18–21 | Claude Code + owner | Boxes and chain, library, kits, settings, autosave, tap pad, window sizes, iPhone layout, accessibility | **On the iPad:** box switches land on the bar line at 60 and 180 BPM; tempo trainer; tap-pad calibration (Task 20 step 5) with the iPad's speaker, then AirPods; portrait, landscape and narrow window. iPhone layout: simulator screenshots only |
| 3c | 21a–21e | Claude Code + owner | Native Mac app: macOS target, device audio, virtual MIDI source, windows, keyboard and key pads, menus, smoke tests | **On the Mac:** Rock plays and survives switching outputs; GarageBand or Logic receives "Rythmicle"; two songs in two windows; space, 1–9 and arrows; F/J/K/D/L in time on the Mac's speakers |
| 4 | 22–24 | Claude Code + owner | Audio export, MIDI file export, live MIDI out | **On the Mac:** exported WAV/M4A/MIDI line up in GarageBand or Logic; MIDI out from the iPad plays a Mac instrument in time; ⌘E exports from the Mac app |
| 5 (skipped by the owner) | 25 | Owner decides | Ableton Link | Only after the paid Apple Developer Program and Apple's multicast-entitlement approval |
| 6 | 26 | Owner + Claude Code | Acceptance run on the iPad and the Mac, iPhone on the simulator | All Task 26 boxes ticked; tag `v1.0` |

## Prompts to paste

**Session 1** (first time in the folder):
```text
Read CLAUDE.md and follow it. This is Session 1 of docs/META_PLAN.md: execute Tasks 1–9 of
docs/superpowers/plans/2026-12-18-drum-circle.md with superpowers:subagent-driven-development.
Stop at the Session 1 checkpoint and tell me what to check.
```

**Every later session** (replace N and the task range):
```text
Read CLAUDE.md and follow it. This is Session N of docs/META_PLAN.md (Tasks X–Y). Check git log and the
plan's checkboxes to confirm where we are, then continue with superpowers:subagent-driven-development.
Stop at the Session N checkpoint.
```

**When a checkpoint fails** (something sounds wrong, looks wrong, or doesn't work on the iPad):
```text
Checkpoint problem in Session N: <what you saw or heard, on which device>. Use superpowers:systematic-debugging,
fix it test-first in the task that owns that code, and show me what changed before we continue.
```

**To change the design** (new idea, different look, another preset):
```text
I want to change: <idea>. Before building, update the spec and the plan (and say which tasks change),
show me the diff, and wait for my OK.
```

## Devices
- **iPad (iPadOS 26), connected to Xcode 26.3 on the Intel Mac:** every on-device checkpoint: hearing playback,
  screen-lock playback, tap-pad latency, how the layout feels. The iPad layout comes before iPhone polish.
- **Mac (macOS 15.7):** the native Mac app, from Session 3c.
- **iPhone (iOS 27): later.** Xcode 26 can't run apps on it, so its layout is checked on the simulator. For a real check:
  TestFlight (paid Apple Developer account, works until April 2027) or a one-off install from an Apple silicon Mac.

## What only the owner can do
- Allow UI automation on the Mac when macOS asks (first Mac UI test, Session 3c).
- Install Xcode and accept licences; sign in to Xcode with an Apple ID; turn on Developer Mode on the iPad.
- Keep the iPad on iPadOS 26: iPadOS 27 needs Xcode 27, which does not run on this Intel Mac.
- Give the Team ID for device builds (Xcode → Settings → Accounts → your team), when Claude Code asks in Session 2.
- Approve "Trust this developer" on the iPad the first time (Settings → General → VPN & Device Management).
  With a free Apple ID the app must be reinstalled from Xcode every 7 days.
- Listen, tap, and judge timing; test with headphones and the real kit.
- Pay for the Apple Developer Program and request the multicast entitlement (only for Session 5).

## If a session runs long or Claude Code loses track
Stop it, open a new conversation in the same folder and paste the "Every later session" prompt for the same
session; it resumes from the first unticked task. Never delete the plan's ticks or the git history.
