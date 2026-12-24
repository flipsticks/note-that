# Note That

A self-contained, completely offline macOS classroom note-taking app for Apple Silicon (macOS 26+), designed to run smoothly on an 8 GB MacBook Neo–spec machine and scale up to 32K context on higher-RAM Macs.

Speak naturally with your class. Whenever you or a student makes a point worth keeping, say **"note that"**—the point is placed cleanly under a matching existing Cornell heading (or creates a new heading when you move on via **"new topic"**). Say **"draw that"** to reserve a large 7-row blank shape with spoken instructions for students to sketch themselves, **"scrub that"** to undo the last point or heading, or **"let's change that"** for either a **trailing** edit (describe change first, close with cue) or a **leading** edit (say cue first, pause, describe change).

## Features (v2.1)

- **Native macOS Full Screen & Pinned Class Title**: Both **Control Centre** and **Projector Board** enter true macOS Full Screen (covering the menu bar and Dock). The **Lesson / Class Title** and Cornell column headers stay pinned at the top while notes scroll smoothly beneath.
- **Exact Ruled-Row Alignment**: Headings, bullet notes, and differentiated green-star lines align strictly onto font-adaptive ruled rows across all 10 fonts and text scales with zero drift. Blank student drawing shapes reserve an exact **7 ruled rows** on the projector (6 rows on preview).
- **Streamlined Presenter Deck & Consolidated Display Menu**:
  - Top bar focuses purely on active teaching controls: **Start / Stop (`R`)**, **Pause / Resume Mic (`Space`)**, **Note (`↩`)**, **Scrub (`⇥`)**, **Change (`C`)**, **Draw (`D`)**, **New Topic (`N`)**, **Review (`V`)**, and **Undo (`Z`)**.
  - Font size, Colour Scheme, Display Font, Layout, Heading Mode (`Auto` / `Stay Until New Topic`), toggles, and Full Screen live neatly inside the single **Display** menu on the right.
- **Explicit Capture & Prior-Two-Heading Continuity**: Splits earlier background speech from newest speech after the last note so explicit `"note that"` remarks are always captured (even if casual or off-topic) without re-capturing older lines, and prioritizes grouping under the prior two headings (with an optional **Stay Until New Topic** lock).
- **Trailing & Leading `"Let's Change That"` Edits**: Supports renaming headings, rewriting points, adding points/drawings, deleting points/headings, moving points, and **combining/merging sections** (`MERGE_SECTIONS`).
- **Contextual Differentiated Note (Green Star)**: Displays a concise simplified summary beneath *only the latest* point or drawing box when genuinely shorter/simpler than the original—automatically omitted when redundant.
- **Vocal Student Drawing Spaces (`"draw that"`)**: Extracts **Square**, **Rectangle**, or **Circle** shape and student-facing caption straight from speech (or via the **Draw** modal / `D`).
- **Live AI Context Window Meter & Up to 32K Capacity**: Toggle **Context** at the top of the Live Transcript pane to inspect exact `used / max` tokens, remaining headroom, breakdown (`Sys · Board · Speech`), and switch capacity live (`Auto / 8K / 16K / 32K`).
- **In-App GitHub Auto-Updater**: Automatically checks `flipsticks/note-that` GitHub Releases on launch and shows an **Update vX.Y.Z** pill when a newer release exists. Lightweight update zips (`scripts/publish_release.sh`) preserve your existing Mac's bundled 2.3 GB offline GGUF model automatically.
- **Ruled Paper Theme & 10 Bundled Offline Fonts**: Warm loose-leaf **Ruled Paper** (pale-blue rows, crisp red border/margin lines, deep navy pen ink—no highlighting or punch holes) plus Whiteboard, Ivory Paper, Dark Board, Chalkboard, High Contrast, and bundled SIL OFL fonts (**Kalam**, **Patrick Hand**, **DM Serif Display + Lato**, **Poppins**, **Spectral**).

## Voice Commands

| Phrase (customizable) | Action |
|---|---|
| `"note that"` | Capture explicit point under matching recent heading or new heading |
| `"new topic"` / `"new heading"` / `"next topic"` | Start a fresh heading (or flag the next capture as a new heading) |
| `"draw that"` | Reserve a 7-row Square / Rectangle / Circle drawing placeholder from speech |
| `"scrub that"` | Remove the last captured point (or its heading if newly created) |
| `"let's change that"` | Trailing edit (close with cue) OR leading edit (cue first, then speak change) |

## Direct Keyboard Shortcuts (Presenter View)

Single-key shortcuts cover active teaching controls when your cursor is outside the Board Preview and you aren't typing in a field or Settings. Click **Controls (`?`)** on the top deck anytime for the overview popup.

| Key | Action |
|---|---|
| `↩ Return` | **Note That** (capture latest point) / apply active edit |
| `⇥ Tab` | **Scrub That** (remove last point or heading) |
| `Space` | **Pause / Resume Mic** (keeps conversation context) |
| `R` | **Start / Stop Session** |
| `C` | **Let's Change That** (voice edit) |
| `D` | Add **Drawing Space** |
| `N` | **New Topic / Heading** |
| `V` | Enter / Exit **Lesson Review Mode** |
| `Z` | Undo last board change |
| `B` | Show / Focus Projector Board window |
| `?` | Open Controls Overview popup |
| `Esc` | Cancel edit / exit text field / exit Review Mode |

**Review Mode Keys**: `Space` Reveal / Hide points · `↩` Reveal or Next · `←` / `→` Switch topic · `V` / `Esc` Exit.

*(Display controls live in the **Display** menu and standard `⌘` menu shortcuts: `⌘+` / `⌘-` / `⌘0`, `⌘⇧T`, `⌘E`, `⌘⇧E`, `⌘⇧C`, `⌘1`, `⌘2`, `⌘,`.)*

## Updating, Building & Releasing on macOS

Requires Apple Silicon macOS 26+, Xcode, and `cmake` (`brew install cmake`).

```bash
chmod +x scripts/update_and_build.sh scripts/publish_release.sh
./scripts/update_and_build.sh
```

To publish a lightweight (~10 MB) GitHub Release zip that existing installations can install via one-click auto-update (preserving their bundled 2.3 GB GGUF model):

```bash
./scripts/publish_release.sh
```

## License

MIT — see [LICENSE](LICENSE). Bundled display fonts under `Sources/NoteThatCore/Resources/Fonts/` are licensed under SIL OFL 1.1.
