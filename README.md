<p align="center">
  <img src="Resources/AppIcon.png" alt="FastPad icon" width="128" height="128" />
</p>

# FastPad

A minimal native macOS text editor built with Swift, SwiftUI, and AppKit (TextKit 1). Zero external dependencies.

## Features

- **Hot Exit** — automatically saves all open tabs, unsaved drafts, cursor positions, and preferences to `~/Library/Application Support/com.local.FastPad/Session/` with debounced atomic writes and synchronous flush on quit. Never shows a "Save changes?" dialog.
- **Tabs** — create (`⌘T`), close (`⌘W`), and double-click to rename untitled tabs.
- **Drag & Drop** — drop files from Finder directly onto the window (including over existing text) to open them in tabs.
- **Syntax Highlighting** — lightweight regex-based highlighting for JSON, YAML, Log, and Markdown using `NSLayoutManager` temporary attributes (preserves the undo stack).
- **JSON & YAML Validation** — live status bar indicator with line numbers for syntax errors; Pretty Print (`⇧⌘J`) and Minify (`⌥⌘J`) for JSON.
- **Markdown & CSV Preview** — Editor, Split, and Preview/Table modes with RFC-4180 CSV parsing and native Markdown rendering.
- **File Path Copy** — click the file path in the contextual bar to copy it to the clipboard.
- **Find Bar** — native macOS incremental search (`⌘F`).
- **Settings (`⌘,`)** — System / Light / Dark theme, monospaced font family, font size (`10–32 pt`), line height, and indentation (`Spaces` vs `Tabs`, width `2 / 4 / 8`).

## Requirements

- macOS 13.0 or later
- Xcode or Swift Command Line Tools (macOS SDK)

## Build & Run

Compile directly with `swiftc` and package as a local `.app` bundle:

```bash
mkdir -p build/FastPad.app/Contents/MacOS build/FastPad.app/Contents/Resources
cp Resources/AppIcon.icns build/FastPad.app/Contents/Resources/AppIcon.icns

find Sources/FastPad -name '*.swift' | xargs swiftc \
  -swift-version 5 \
  -target arm64-apple-macosx13.0 \
  -sdk "$(xcrun --show-sdk-path)" \
  -framework SwiftUI \
  -framework AppKit \
  -framework UniformTypeIdentifiers \
  -o build/FastPad.app/Contents/MacOS/FastPad
```

> **Note:** On macOS 26/27 Command Line Tools without full Xcode, pass `-sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk` if the default SDK requires the `SwiftUIMacros` plugin.

Create `build/FastPad.app/Contents/Info.plist`, sign ad-hoc, and launch:

```bash
cat > build/FastPad.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>FastPad</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.FastPad</string>
    <key>CFBundleName</key>
    <string>FastPad</string>
    <key>CFBundleDisplayName</key>
    <string>FastPad</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

codesign --force --sign - build/FastPad.app
open build/FastPad.app
```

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
