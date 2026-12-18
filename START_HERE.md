# Start here (for you, not for Claude Code)

## 1. Put the folder on your Mac
Unzip `drum-circle.zip` and move the `drum-circle` folder somewhere permanent, e.g. `~/Developer/drum-circle`.
Everything Claude Code needs is inside:

```
drum-circle/
├── START_HERE.md                 ← this file (you)
├── CLAUDE.md                     ← standing instructions Claude Code reads automatically
└── docs/
    ├── META_PLAN.md              ← sessions, checkpoints, prompts to paste
    ├── superpowers/specs/2026-12-18-drum-circle-design.md   ← the design
    ├── superpowers/plans/2026-12-18-drum-circle.md          ← the 27-task build plan
    └── design/
        ├── mockups/              ← circle-editor.png, boxes-and-chain.png, tap-pad.png
        └── reference/            ← your 8 screenshots from the videos + README
```

## 2. Session 0: set up the Mac (about 1–2 hours, mostly downloads)
Follow **Task 0** in the plan (`docs/superpowers/plans/2026-12-18-drum-circle.md`). In short:

1. Keep macOS as it is. Download the **Universal** build of **Xcode 26.3** from developer.apple.com/download/all (not the
   App Store: Xcode 27 does not run on an Intel Mac), move it to `/Applications/Xcode.app`, open it once.
2. In Terminal:
   ```bash
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   xcodebuild -runFirstLaunch
   xcodebuild -downloadPlatform iOS -architectureVariant universal
   ```
3. Install Homebrew (brew.sh), then `brew install xcodegen node git`.
4. Install Claude Code if you haven't (claude.com/claude-code), then in Terminal: `cd ~/Developer/drum-circle && claude`.
5. Inside Claude Code, install the plugins:
   ```text
   /plugin install superpowers@claude-plugins-official
   /plugin install frontend-design@claude-plugins-official
   /plugin marketplace add nextlevelbuilder/ui-ux-pro-max-skill
   /plugin install ui-ux-pro-max@ui-ux-pro-max-skill
   ```
   If a name isn't found, use `/plugin` → Discover and search for it.
6. Quit Claude Code and in Terminal (inside the folder):
   ```bash
   npx skills add https://github.com/ceorkm/mobile-app-ui-design --skill mobile-app-ui-design
   claude mcp add XcodeBuildMCP -- npx -y xcodebuildmcp@latest mcp
   ```
7. Xcode → Settings → Accounts → add your Apple ID. On the iPad: Settings → Privacy & Security → Developer Mode → On.
   Keep the iPad on iPadOS 26 and turn off automatic updates: iPadOS 27 needs an Xcode this Mac can't run.
8. Check: `xcodebuild -version`, `xcodegen --version`, `node --version`, and `claude mcp list` (XcodeBuildMCP connected).

## 3. Start building
`cd ~/Developer/drum-circle && claude`, then paste the **Session 1** prompt from `docs/META_PLAN.md`.
After each session, do the checkpoint in the META_PLAN table, then start a **new** Claude Code conversation for the
next session with the "Every later session" prompt.

## Still open
- The video's 7th beat (UK garage) isn't in the presets yet. Send a screenshot of it whenever you have one.
- "Drum Circle" and the bundle ID `com.yourname.drumcircle` are placeholders. Tell Claude Code your choices any time.
