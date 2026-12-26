# Development

## Build and test

```bash
scripts/build.sh
```

```bash
scripts/test.sh
```

`swift build` may not work with Command Line Tools without Xcode, so the scripts call `swiftc` directly. The SDK is chosen in `scripts/sdk.sh`.

Tests are scenarios in `Tests/main.swift`. Each step runs as a separate process, which is how restarts are exercised. XCTest is not needed.

Set `FASTPAD_SESSION_DIR` to leave your real session alone. Logs go there too.

## How saving works

- `SessionManager` owns the tabs. Each one has a buffer `buffers/<UUID>.txt`; all of them share `manifest.json`.
- Write order: buffers, a copy of the previous manifest to `manifest.backup.json`, the new manifest, then removal of closed tabs' buffers. Each file is written atomically.
- A scheduled write is not postponed by further typing, so it happens even during continuous input.
- An unreadable manifest is renamed to `manifest.corrupt-<time>.json`. Buffers missing from the manifest are recovered as drafts.
- Closed tabs go to `recentlyClosed` in the manifest (at most 20) and their texts to `closed/<UUID>.txt`. Reopening gives the tab a new id. Empty drafts are not remembered.
- `fileModifiedAt` stores the file's date as of the last read or write; external changes are detected with it.

## Rules

- Never log document text, file names, paths or tab titles. The `logs` test enforces this.
- The editor must not walk the whole text on a keystroke more than necessary. The `editor` test checks this with a 10 MB file.
- A string from `NSTextView` is a bridged `NSString`; make it a native UTF-8 string before storing it in the model.

## Interface language

All UI strings go through `L10n.tr("English", "Русский")`; the language is the first of the system's preferred languages that is English or Russian, else English. Set `FASTPAD_LANG=en` or `ru` to force one. Do not use bare string literals in `Text`, `Button` and similar: they would stay untranslated. Technical names (encodings, Markdown, JSON) stay as they are.

## Opening files

`Resources/Info.plist` declares the document types (rank Alternate, so FastPad does not take over default apps). `AppDelegate.application(_:open:)` receives files from Open With, double click and Dock drops, and passes them to `SessionManager.openFiles`.

## Help

The help text lives in `docs/help.en.md` and `docs/help.ru.md`; keep their sections in step. The build copies both into the app, and the help window renders them with the Markdown preview. The preview does not support tables.

To add a language, add `docs/help.<code>.md` and a case in `HelpLanguage`.
