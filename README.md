<p align="center">
  <img src="Resources/hero.png" alt="FastPad — a tiny native text editor for macOS" width="800" />
</p>

# FastPad

A small native text editor for macOS, written in Swift with SwiftUI and AppKit. No external dependencies.

Its one promise is that nothing gets lost. Open tabs, drafts and unsaved edits survive quitting and rebooting, and quitting never asks "Save changes?".

Open files from Finder, search across tabs, or reopen a closed tab with ⇧⌘T. FastPad keeps closed tabs across restarts, including discarded drafts: 20 by default, configurable in Settings. The interface follows your system language (English or Russian).

FastPad also has line numbers, word wrap, multiple cursors, LF/CRLF line endings, several text encodings, JSON and YAML validation, JSON formatting, Markdown and CSV preview, and light syntax highlighting.

## Install and build

Runs on macOS 13.0 or later. To build you need Xcode or the Swift Command Line Tools with the macOS 26 SDK.

```bash
scripts/build.sh
open build/FastPad.app
```

To install, quit FastPad and copy `build/FastPad.app` to `/Applications`. The app is signed ad-hoc.

## Documentation

- User guide: [English](docs/help.en.md), [Russian](docs/help.ru.md). Also in the app under Help (`⌘?`).
- [Development notes](docs/development.md): architecture, build, tests and CI, where data lives, how saving works.
- [Release guide](docs/release.md): branching flow, release checklist, current signing status.
- [TODO](docs/TODO.md): what is done and what is next.
- [AGENTS.md](AGENTS.md): working rules for coding agents.

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md): free to use, modify and share for any noncommercial purpose. Commercial use and commercial distribution are not allowed.
