# TODO

Checked items are done and in `main`. Unchecked items are the open backlog, most valuable first.

## Done

### Core

- [x] **Open files from Finder**: "Open With", double-click and dropping on the Dock icon.
- [x] **Reopen closed tab** (`⇧⌘T`), with a short history of closed drafts so a wrong "Don't save" is not final.
- [x] **Many tabs**: scrolling strip, overflow menu, drag to reorder.
- [x] **Keyboard tab switching**: `⌃Tab`, `⌘1`…`⌘9`.
- [x] **Localize the whole interface** (English and Russian).

### Editing

- [x] Line numbers and current line highlight.
- [x] Word wrap toggle.
- [x] Go to line (`⌘L`).
- [x] Replace from the menu (`⌥⌘F`).
- [x] Multiple cursors and "select next occurrence" (`⌘D`).
- [x] Line ending indicator and conversion (LF / CRLF).
- [x] Trim trailing whitespace on save (optional).
- [x] Show invisible characters (spaces, tabs, line endings; optional).
- [x] Compare two tabs side by side (diff).

### Finding things

- [x] Quick tab switcher (`⌘P`) by title and content.
- [x] Search across all tabs.
- [x] Recent files.

### Formats

- [x] Tables, task lists and images in the Markdown preview.
- [x] Real YAML parsing instead of the indentation and quote check.
- [x] Sort and filter in the CSV table.
- [x] Syntax highlighting for shell, Swift, JavaScript and SQL.

### Reliability

- [x] Flush to disk with `F_FULLFSYNC` so a power cut cannot lose a completed write.
- [x] Do not convert the whole buffer on every keystroke in very large files.
- [x] Make the 10 MB typing test independent of machine load.
- [x] Fixed line height and line numbers aligned to the text baseline.
- [x] Save status in the status bar, with a setting to hide it.
- [x] CI: tests and build on every pull request (`.github/workflows/ci.yml`), required on `main`.

## Backlog

### Reliability

- [ ] UI tests with real mouse clicks on tabs and in the font picker (switching and applying a font are covered, clicks are not).

### Distribution

- [ ] Signed and notarized releases (pending Apple Developer Program secrets; releases are currently ad-hoc signed).
- [x] GitHub Actions: tests on pull requests and push to `development`/`main`, build attached to each release.
- [ ] Update check.

### Writing

1. [ ] Auto-indent and automatic list continuation in Markdown.
2. [ ] Auto-closing brackets and quotes (optional).
3. [ ] Move, duplicate and delete lines from the keyboard.
4. [ ] Sort lines, remove duplicates, reverse order.
5. [ ] Change case: upper, lower, title, camelCase, snake_case.
6. [ ] Column (rectangular) selection with `⌥`-drag.
7. [ ] Spell check toggle for prose.
9. [ ] Focus mode: centered column, no chrome.
10. [ ] Code folding for JSON and YAML.

### Text tools

11. [ ] Base64, URL and HTML entity encode/decode of the selection.
12. [ ] Regex find and replace with a preview of matches.
13. [ ] Convert between JSON, YAML and CSV.
15. [ ] Show changes against the file on disk before saving.
16. [ ] Decode a JWT and convert Unix timestamps in place.
17. [ ] Statistics for the selection: words, characters, reading time.

### Workflow

18. [ ] Command palette (`⇧⌘P`) for every action.
19. [ ] Global hotkey that opens a new scratch note from any app.
20. [ ] New tab from clipboard.
21. [ ] **Planned:** Command line tool `fastpad`:
    - Open one or more files in FastPad (`fastpad file.txt`, `fastpad a.json b.json`).
    - Read stdin into a new draft tab (`echo "hello" | fastpad` or `pbpaste | fastpad -`).
    - Optional flags: `--new` (open an empty tab), `--help` / `--version`.
    - Install/uninstall helper command or Settings button to symlink into `/usr/local/bin/fastpad`.
    - Launch via `open -a` / distributed notification or temp file handoff without touching the real session dir directly (respect `FASTPAD_SESSION_DIR`).
22. [ ] macOS Services and Share menu: send selected text to FastPad.
23. [ ] Version history of drafts with restore.
24. [ ] Pin tabs and color-code them.
25. [ ] Multiple windows and split editor with two tabs.

### Files and output

26. [ ] Follow mode for growing log files (like `tail -f`).
27. [ ] Filter a log by level or pattern without changing the file.
28. [ ] Export Markdown to HTML and PDF.
29. [ ] Print.
30. [ ] Quick Look style read-only view for files too large to edit.
