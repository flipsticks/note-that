# Note That

A self-contained, completely offline macOS classroom note-taking app for Apple Silicon (macOS 26+), designed to run smoothly on an 8 GB MacBook Neo–spec machine with optional higher-quality tiers on 16 GB+ Macs.

Speak naturally with your class. Whenever you or a student makes a point worth keeping, say **"note that"**—a small processing light illuminates briefly and the point appears cleanly on the classroom projector screen using your own phrasing.

## Features

- **Two Independent Movable Windows**:
  - **Note That — Board** (`⌘2`): Distraction-free classroom projection screen showing only the lesson title, captured notes, and a small processing indicator light.
  - **Note That — Control Centre** (`⌘1`): Teacher's laptop workspace with live word-by-word transcription, listening controls, inline note editor, quick appearance controls, and export menu.
- **Synced Board & PDF Layouts**: One **Layout** setting switches both the live Projector Board and exported PDFs between **Cornell** (Cues & Headings + Notes + bottom Summary box) and **Standard** (single-column headings + takeaways).
- **Display Customisation**: 4 display fonts (**Serif**, **Sans-Serif**, **Humanist**, **Monospace**), 5 classroom colour schemes (**Whiteboard**, **Ivory Paper**, **Dark Board**, **Chalkboard**, **High Contrast**), zoomable text scale (`⌘+`/`⌘-`), toggleable takeaways & numbering, and optional capture chime.
- **100% Offline & Student-Private**:
  - **Speech**: Native macOS on-device `SpeechAnalyzer` / `SpeechTranscriber` streaming live on the Apple Neural Engine (matches your Mac's English locale automatically).
  - **Idea Cleanup**: Crash-isolated Metal `llama.cpp` helper (`Contents/Helpers/notethat-llm`) running the bundled **Qwen 3 4B Instruct (2507)** model with a persistent KV-cached system prompt (~0.8s/note). Tuned for 8 GB MacBook Neo–spec machines out of the box, with a 16 GB+ High Quality tier (plus custom `.gguf` support) and a zero-RAM Apple Foundation Models light tier.
  - **Saving & Transcript**: Optional auto-save for notes (PDF + Markdown to `~/Documents/Note That/`). Full session transcript stays strictly in RAM while the app is open, with a save-or-discard prompt on quit.
- **Dedicated Settings Window (`⌘,`)**: Native macOS grouped Settings window with persisted preferences.

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌘⇧L` | Start / Stop listening |
| `⌘⇧N` | Capture the latest point manually |
| `⌘,` | Open Settings |
| `⌘Z` | Undo last board change |
| `⌘1` / `⌘2` | Show Control Centre / Show Projector Board |
| `⌘⇧T` | Toggle Headings Only vs. Headings + Takeaways |
| `⌘+` / `⌘-` / `⌘0` | Increase / decrease / reset board text size |
| `⌘E` | Export PDF (Cornell or Standard) |
| `⌘⇧E` | Export Markdown (`.md`) |
| `⌘⇧C` | Copy Notes as Markdown |

## Building the Self-Contained `.app` Bundle

Requires Apple Silicon macOS 26+, Xcode, and `cmake` (`brew install cmake`).

```bash
# 1. Build the crash-isolated Metal llama.cpp helper and fetch Qwen3-4B-Instruct-2507
./scripts/setup_deps.sh

# 2. Build the Release binary, generate AppIcon.icns, assemble & sign dist/Note That.app
./scripts/bundle_app.sh
```

The resulting `dist/Note That.app` links macOS system frameworks only (no Homebrew or external runtime dependencies) and can be copied directly to `/Applications` or other Apple Silicon macOS 26+ Macs.

## License

MIT — see [LICENSE](LICENSE).
