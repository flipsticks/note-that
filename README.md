# Note That

A self-contained, completely offline macOS classroom note-taking app for Apple Silicon (macOS 26+), designed to run smoothly on an 8 GB MacBook Neo–spec machine with optional higher-quality tiers on 16 GB+ Macs.

Speak naturally with your class. Whenever you or a student makes a point worth keeping, say **"note that"**—the point is grouped under a matching existing Cornell heading (or creates a new heading when needed) and appears cleanly on the classroom projector screen. Say **"scrub that"** to undo the last point or heading, or **"let's change that"** to speak an instant live edit.

## Features (v2)

- **Fullscreen Presenter Deck & Three-Column Layout**:
  - **Left two columns**: Live interactive mirror of the **Projector Board** (`Cues & Headings` | `Notes`, matching active theme and font). Move your cursor into the preview to click and edit any heading, point, or drawing placeholder directly; move out to arm single-key presenter shortcuts.
  - **Right column**: Live scrolling word-by-word transcript with command markers (`NOTE`, `SCRUB`, `EDIT`, `DRAW`).
  - **Separate Session & Mic Controls**: **Start / Stop Session** (`R`) and **Pause / Resume Mic** (`Space`), where pausing keeps the rolling conversation context alive.
- **True Multi-Point Cornell Notes**: Automatically decides whether to append a new bullet under an existing heading or start a new heading (or skip exact duplicates). No bottom summary box on the live board or PDFs.
- **Differentiated Note (Green Star)**: Shows a concise, simplified version beneath *only the most recent* point/heading with a green star for slower writers or developing English speakers—automatically disappearing when the next point arrives. Toggleable in Settings.
- **Student Drawing Spaces**: Reserve clean blank **Square**, **Rectangle**, or **Circle** dashed placeholders with text inside telling students what to draw/chart themselves (via voice or the **Draw** modal / `D`).
- **End-of-Lesson Review Slides**: PowerPoint-style recall mode (`V`) showing one heading/question at a time with private teacher preview; reveal the captured points on cue (`Space` / `↩`) and move between topics (`←` / `→`).
- **Anti-Doubling Voice Pipeline**: Per-utterance trigger occurrence tracking with smart pause settling prevents a single `"note that"` from firing twice mid-sentence, plus automatic context-window expansion when speech after the last capture is brief.
- **Ruled Paper Theme & 10 Bundled Offline Fonts**: Includes **Ruled Paper** (warm loose-leaf paper, pale-blue horizontal rows, crisp red border & Cornell margin lines, deep navy pen ink—no highlighting or punch holes) alongside Whiteboard, Ivory Paper, Dark Board, Chalkboard, and High Contrast. Bundles SIL OFL fonts (**Kalam** handwritten, **Patrick Hand** notebook print, **DM Serif Display + Lato** editorial, **Poppins** modern, **Spectral** literary serif) plus macOS Classic Serif, Clean Sans, Rounded, Humanist, and Monospace.
- **100% Offline & Student-Private**: Native on-device `SpeechAnalyzer` / `SpeechTranscriber` + crash-isolated Metal `llama.cpp` helper (`Contents/Helpers/notethat-llm`) running **Qwen 3 4B Instruct (2507)** (`CUSTOM` + KV-cached `DISTILL` commands) with Apple Foundation Models fallback.

## Voice Commands

| Phrase (customizable) | Action |
|---|---|
| `"note that"` | Capture the latest point under an existing heading or create a new one |
| `"scrub that"` | Remove the last captured point (or its heading if newly created) |
| `"let's change that"` | Enter edit mode and speak an instant update, addition, move, or deletion |

## Direct Keyboard Shortcuts (Presenter View)

Single-key shortcuts work directly whenever your cursor is outside the Board Preview and you aren't typing in a field or Settings. Click **Controls (`?`)** on the top deck anytime for the popup overview.

| Key | Action |
|---|---|
| `↩ Return` | **Note That** (capture latest point) / commit spoken edit |
| `⇥ Tab` | **Scrub That** (remove last point or heading) |
| `Space` | **Pause / Resume Mic** (keeps conversation context) |
| `R` | **Start / Stop Session** |
| `C` | **Let's Change That** (voice edit) |
| `D` | Add **Drawing Space** (Square / Rectangle / Circle) |
| `V` | Enter / Exit **Lesson Review Mode** |
| `Z` | Undo last board change |
| `H` | Toggle Notes vs. Headings Only |
| `-` / `=` / `0` | Smaller / larger / reset board text size |
| `T` / `F` | Cycle Colour Theme / Display Font |
| `B` | Show / Focus Projector Board window |
| `?` | Open Controls Overview popup |
| `Esc` | Cancel edit / exit text field / exit Review Mode |

**Review Mode Keys**: `Space` Reveal / Hide points · `↩` Reveal or Next · `←` / `→` Switch topic · `V` / `Esc` Exit.

*(Standard `⌘` menu shortcuts like `⌘,` Settings, `⌘Z` Undo, `⌘E` Export PDF, `⌘⇧E` Export Markdown, `⌘⇧C` Copy Markdown, `⌘1` / `⌘2` Window switching are also available.)*

## Updating & Building on macOS

Requires Apple Silicon macOS 26+, Xcode, and `cmake` (`brew install cmake`).

```bash
chmod +x scripts/update_and_build.sh
./scripts/update_and_build.sh
```

The script safely backs up any previously ignored untracked files under `Sources/NoteThatCore/Models/`, pulls `origin/main`, rebuilds `Helpers/notethat-llm`, runs `swift test`, and builds & signs `dist/Note That.app` (including bundled fonts in `Contents/Resources/Fonts/`).

## License

MIT — see [LICENSE](LICENSE). Bundled display fonts under `Sources/NoteThatCore/Resources/Fonts/` are licensed under SIL OFL 1.1.
