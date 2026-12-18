# Drum Circle: instructions for Claude Code

A personal iPad, Mac and iPhone drum-loop app that draws every drum voice as a ring (shapes for kick and snare, dots for
hi-hats), with polyrhythms, multi-bar "boxes" switched live at the bar line, a tap pad, presets, export and MIDI out.
The owner is a drummer building this for himself, not for the App Store.

## Read first, in this order
1. `docs/META_PLAN.md`: the sessions, what to do in each, and where to stop and hand back to the owner.
2. `docs/superpowers/specs/2026-12-18-drum-circle-design.md`: the design (the source of truth for behaviour).
3. `docs/superpowers/plans/2026-12-18-drum-circle.md`: the task-by-task build plan (Tasks 0–26, with 21a–21e).
4. Look at `docs/design/mockups/*.png` (three target screens) and `docs/design/reference/*` (the reference video
   stills each ◆ preset was read from; `docs/design/reference/README.md` says which is which).

## How to work
- Execute the plan with **superpowers:subagent-driven-development** (a fresh implementer per task, a fresh reviewer
  per task, a whole-branch review at the end of each session). Do the tasks in plan order. Don't skip, merge or
  reorder them unless the owner agrees.
- Test-first exactly as each task says; commit at every "Commit" step. Tick the task's checkboxes in the plan file
  as you finish them, and commit that too. The ticked plan and `git log` are how the next session knows where it is.
- Start of every session: run `git log --oneline | head -20`, find the first unticked task in the plan and confirm
  it with the owner in one line before starting.
- Stay inside the session the owner asked for (META_PLAN). At its checkpoint: stop, summarise what was built, list
  anything the owner must check on his iPad, and wait.

## Rules that matter here
- iPad (iPadOS 26) is the primary target and the only test device. iPhone: simulator only. Native Mac app: Tasks 21a–21e.
  Xcode 26.3 is the newest this Intel Mac runs.
- Never hand-edit `*.xcodeproj`: change `project.yml` and run `xcodegen generate`.
- Pure logic goes in `Packages/DrumCore` and is tested with `./scripts/test-core.sh` (macOS, no simulator).
- The audio render path never allocates, locks, logs, awaits or touches `@MainActor` state (plan "Global Constraints").
- Swift 6, strict concurrency, zero warnings, iOS 18.0 deployment target, no third-party runtime dependencies.
- Use the XcodeBuildMCP tools to build, run, test and screenshot in the simulator; compare screenshots with the
  mockups. Fall back to `./scripts/test-app.sh`.
- Design skills: run `frontend-design`, `mobile-app-ui-design` and `ui-ux-pro-max` where the plan says (Task 15, and
  the start and end of every screen task). Keep the spec's look (rings inside rings, kick outermost, shape vs dots,
  per-voice colours, dark tinted background) unless the owner approves a change.
- Anything that needs a real device, real ears, a DAW on the Mac, an Apple account, signing or money: ask the owner,
  don't guess. Device signing needs his Team ID in `project.yml` (`DEVELOPMENT_TEAM`); ask for it the first time a
  device run is needed (Task 13).
- If the plan and the spec disagree, or a task can't be done as written, stop and ask; don't silently redesign.
  If you change the design with the owner's OK, update the spec and plan in the same commit.
- Third-party skills: read their files (especially scripts) before first use, as Task 0 says.
