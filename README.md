<p align="center">
  <img src="Resources/AppIcon.png" alt="FastPad icon" width="128" height="128" />
</p>

# FastPad

A minimal native macOS text editor built with Swift, SwiftUI, and AppKit (TextKit 1). Zero external dependencies.

## Features

- **Hot Exit** — automatically saves all open tabs, unsaved drafts, cursor positions, and preferences to `~/Library/Application Support/com.local.FastPad/Session/` with debounced atomic writes and synchronous flush on quit. Quitting never asks "Save changes?"; closing a tab with unsaved text does. Survives a damaged manifest (falls back to the previous one and recovers orphaned drafts).
- **Auto Save** — optional writing of changes to the files themselves: off (default), on tab or app switch, or one second after typing. Files changed by other programs are never overwritten silently.
- **Tabs** — create (`⌘T`), close (`⌘W`), and double-click to rename untitled tabs.
- **Drag & Drop** — drop files from Finder directly onto the window (including over existing text) to open them in tabs.
- **Syntax Highlighting** — lightweight regex-based highlighting for JSON, YAML, Log, and Markdown using `NSLayoutManager` temporary attributes (preserves the undo stack).
- **JSON & YAML Validation** — live status bar indicator with line numbers for syntax errors; Pretty Print (`⇧⌘J`) and Minify (`⌥⌘J`) for JSON.
- **Markdown & CSV Preview** — Editor, Split, and Preview/Table modes with RFC-4180 CSV parsing and native Markdown rendering.
- **File Path Copy** — click the file path in the contextual bar to copy it to the clipboard.
- **Encodings** — UTF-8 (with or without BOM), UTF-16, Windows-1251, KOI8-R, CP866, Windows-1252; files are saved back in their own encoding.
- **Debug Log** — `~/Library/Logs/FastPad/`, rotated (3 × 512 KB). No document text, file names, paths or tab titles.
- **Open at Login** — optional, in Settings.
- **Find Bar** — native macOS incremental search (`⌘F`).
- **Settings (`⌘,`)** — System / Light / Dark theme, monospaced font family, font size (`10–32 pt`), line height, and indentation (`Spaces` vs `Tabs`, width `2 / 4 / 8`).

## Requirements

- macOS 13.0 or later
- Xcode or Swift Command Line Tools (macOS SDK)

## Build & Run

```bash
scripts/build.sh
open build/FastPad.app
```

Tests (restart, crash, conflict, encoding and formatting scenarios):

```bash
scripts/test.sh
```

Both scripts use the macOS 26.5 SDK when present, because Command Line Tools without full Xcode may lack the `SwiftUIMacros` plugin in the default SDK. Override with `SDK=/path/to.sdk`.

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘T` | New Tab |
| `⌘O` | Open File |
| `⌘S` / `⇧⌘S` | Save / Save As |
| `⌘W` | Close Tab |
| `⌘F` | Find |
| `⌘+` / `⌘-` / `⌘0` | Increase / Decrease / Reset Font Size |
| `⌘,` | Settings |
| `⇧⌘J` | Pretty Print JSON |
| `⌥⌘J` | Minify JSON |
| `Tab` / `⇧Tab` | Indent / Outdent |

## Project Structure

```text
Sources/FastPad/
├── FastPadApp.swift                 # App entry point, menus, SettingsWindowController
├── Models/
│   └── TabModel.swift               # Document formats, themes, font helpers, session manifest
├── Services/
│   ├── SessionManager.swift         # Hot Exit persistence, open/save, preferences
│   ├── JSONFormatter.swift          # JSON Pretty Print / Minify & JSON/YAML validation
│   └── SyntaxHighlighter.swift      # NSLayoutManager temporary-attribute highlighter
└── Views/
    ├── ContentView.swift            # Main window, toolbar, split view, copyable path bar
    ├── TabBarView.swift             # Tabs strip with rename & close
    ├── EditorView.swift             # TextKit 1 NSTextView with drop & smart tab handling
    ├── MarkdownPreviewView.swift    # Native Markdown block & inline renderer
    ├── CSVPreviewView.swift         # RFC-4180 parser and table view
    ├── SettingsView.swift           # Theme, font, size, line height, indentation
    └── StatusBarView.swift          # Format picker, validation status, cursor, tab mode
```

## License

MIT
