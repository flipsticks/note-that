# Note That

A lightweight, offline macOS classroom note-taking app for Apple Silicon (macOS 26+). Ships without an embedded AI model (~15 MB app, ~6–7 MB download) using **Apple On-Device Foundation Models** out of the box, with a one-click optional **Qwen 3 4B (~2.5 GB)** download inside **Settings** for sharper grouping, edits, and up to 32K context.

Speak naturally with your class. Whenever you or a student makes a point worth keeping, say **"note that"**—the point is placed cleanly under a matching existing heading (or creates a new heading when you move on via **"new topic"**). Say **"vocab"** / **"vocabulary word"** to add a bold highlighted term and definition, **"draw that"** to reserve a large 7-row blank shape with spoken instructions for students to sketch themselves, **"scrub that"** to undo the last point or heading, or **"let's change that"** for either a **trailing** or **leading** edit (including **multi-action** edits like moving, deleting, and renaming in a single command).

## Features (v2.3)

- **Lightweight Model-Free App & Optional Qwen 3 4B Download**: Ships using macOS 26 **Apple On-Device** (`~0 GB extra RAM`) with no embedded model. Download or delete the optional **Qwen 3 4B (~2.5 GB)** model anytime inside **Settings → Note Generation & Capacity** (stored in `~/Library/Application Support/Note That/Models`). Model Quality tiers are ordered smallest to largest with RAM estimates (**Light**, **Standard**, **Large**).
- **Multi-Action `"Let's Change That"` Edits**: Combine multiple board edits in one spoken instruction (e.g., move a point, delete another note, and rename a heading at once). Executes safely via original section/point UUID snapshots inside a single Undo step.
- **Revised Concise Summary Wording Style (Default)**: Preserves your core words, names, and exact meaning while stripping conversational fluff, attention-getters, filler, and speech stutters into one crisp, presentation-ready sentence.
- **Vocabulary Word Capture (`"vocab"` / `"vocabulary word"` / `W`)**: Adds a standalone vocabulary entry with the word **bold and softly highlighted** (amber wash + left accent bar) in the **Headings** column and its clean definition in the **Notes** column. Protected from accidental appends, toggleable on hover, styled consistently in Review Mode, Markdown, and PDF exports.
- **Clean `"Headings"` Column**: Renamed from `"Cues & Headings"` to `"Headings"` across the Projector Board, Presenter Preview, and Cornell PDF exports.
- **Native macOS Full Screen & Pinned Class Title**: Both **Control Centre** and **Projector Board** enter true macOS Full Screen (covering the menu bar and Dock). The **Lesson / Class Title** and Cornell column headers stay pinned at the top while notes scroll smoothly beneath.
- **Exact Ruled-Row Alignment**: Headings, vocabulary terms, bullet notes, and differentiated green-star lines align strictly onto font-adaptive ruled rows across all 10 fonts and text scales with zero drift. Blank student drawing shapes reserve an exact **7 ruled rows** on the projector (6 rows on preview).
- **Streamlined Presenter Deck & Consolidated Display Menu**:
  - Top bar focuses purely on active teaching controls: **Start / Stop (`R`)**, **Pause / Resume Mic (`Space`)**, **Note (`↩`)**, **Scrub (`⇥`)**, **Change (`C`)**, **Draw (`D`)**, **Vocab (`W`)**, **New Topic (`N`)**, **Review (`V`)**, and **Undo (`Z`)**.
  - Font size, Colour Scheme, Display Font, Layout, Heading Mode (`Auto` / `Stay Until New Topic`), Wording Style (`Concise Summary` / `Close to My Words`), toggles, and Full Screen live neatly inside the single **Display** menu on the right.
- **Explicit Capture & Prior-Two-Heading Continuity**: Splits earlier background speech from newest speech after the last note so explicit `"note that"` remarks are always captured (even if casual or off-topic) without re-capturing older lines, and prioritizes grouping under the prior two topical headings (with an optional **Stay Until New Topic** lock).
- **Contextual Differentiated Note (Green Star)**: Displays a concise simplified summary beneath *only the latest* point or drawing box when genuinely shorter/simpler than the original—automatically omitted when redundant.
- **Vocal Student Drawing Spaces (`"draw that"`)**: Extracts **Square**, **Rectangle**, or **Circle** shape and student-facing caption straight from speech (or via the **Draw** modal / `D`).
- **Live AI Context Window Meter & Up to 32K Capacity**: Toggle **Context** at the top of the Live Transcript pane to inspect exact `used / max` tokens, remaining headroom, breakdown (`Sys · Board · Speech`), and switch capacity live (`Auto / 8K / 16K / 32K`) when using a local GGUF model.
- **In-App GitHub Auto-Updater**: Automatically checks `flipsticks/note-that` GitHub Releases on launch and shows an **Update vX.Y.Z** pill when a newer release exists. Release zips (`scripts/publish_release.sh`) ship model-free and automatically migrate any legacy bundled GGUF model into Application Support.
- **Ruled Paper Theme & 10 Bundled Offline Fonts**: Warm loose-leaf **Ruled Paper** (pale-blue rows, crisp red border/margin lines, deep navy pen ink—no punch holes; soft highlight reserved strictly for vocabulary terms) plus Whiteboard, Ivory Paper, Dark Board, Chalkboard, High Contrast, and bundled SIL OFL fonts (**Kalam**, **Patrick Hand**, **DM Serif Display + Lato**, **Poppins**, **Spectral**).

## Voice Commands

| Phrase (customizable) | Action |
|---|---|
| `"note that"` | Capture explicit point under matching recent topical heading or new heading |
| `"vocab"` / `"vocab word"` / `"vocabulary word"` | Capture a bold highlighted vocabulary term and definition |
| `"new topic"` / `"new heading"` / `"next topic"` | Start a fresh heading (or flag the next capture as a new heading) |
| `"draw that"` | Reserve a 7-row Square / Rectangle / Circle drawing placeholder from speech |
| `"scrub that"` | Remove the last captured point (or its heading if newly created) |
| `"let's change that"` | Single or multi-action edit — trailing (close with cue) OR leading (cue first, then speak change) |

## Direct Keyboard Shortcuts (Presenter View)

Single-key shortcuts cover active teaching controls when your cursor is outside the Board Preview and you aren't typing in a field or Settings. Click **Controls (`?`)** on the top deck anytime for the overview popup.

| Key | Action |
|---|---|
| `↩ Return` | **Note That** (capture latest point) / apply active edit |
| `⇥ Tab` | **Scrub That** (remove last point or heading) |
| `Space` | **Pause / Resume Mic** (keeps conversation context) |
| `R` | **Start / Stop Session** |
| `C` | **Let's Change That** (single or multi-action voice edit) |
| `D` | Add **Drawing Space** |
| `W` | **Vocab** (capture or add vocabulary word) |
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

To publish a lightweight model-free GitHub Release zip (~6–7 MB) that uses Apple Foundation Models by default and lets users optionally download Qwen 3 4B in Settings:

```bash
./scripts/publish_release.sh
```

*(Pass `--with-model` to `./scripts/setup_deps.sh` or `--bundle-model` to `./scripts/bundle_app.sh` only if you specifically want an embedded offline GGUF copy.)*

## License

MIT — see [LICENSE](LICENSE). Bundled display fonts under `Sources/NoteThatCore/Resources/Fonts/` are licensed under SIL OFL 1.1.
