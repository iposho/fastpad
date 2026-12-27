<p align="center">
  <img src="Resources/hero.png" alt="FastPad — a tiny native text editor for macOS" width="800" />
</p>

# FastPad

A small native text editor for macOS. Quit it or reboot without saving, and your tabs, drafts and unsaved edits are there next time. Quitting never asks "Save changes?".

Written in Swift with SwiftUI and AppKit, no external dependencies. The interface is in English and Russian.

<p align="center">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="Resources/window.png" />
    <img src="Resources/demo.gif" alt="Typing JSON in FastPad: the status bar shows an error on line 4, a missing comma is added, Pretty Print formats the text" width="800" />
  </picture>
</p>

<p align="center">FastPad checks JSON as you type and formats it with Pretty Print.</p>

## What it does

- **Keeps everything open.** Tabs, drafts that were never saved to a file and unsaved edits survive quitting and rebooting. ⇧⌘T reopens a closed tab, even a discarded draft.
- **Finds things.** ⌘P jumps to a tab or a recent file, ⇧⌘F searches the text of all open tabs.
- **Edits text.** Multiple cursors (⌘D), line numbers, word wrap, find and replace, go to line.
- **Checks JSON and YAML.** Shows the line with the error; formats and minifies JSON.
- **Previews Markdown and CSV.** Side by side with the text or on its own. CSV tables can be sorted and filtered without changing the file.
- **Opens older encodings.** UTF-8, UTF-16, Windows-1251, KOI8-R, CP866 and Windows-1252, LF and CRLF line endings.

## Good to know

- After a sudden power loss, the very last changes may be missing.
- Undo history does not survive a restart.
- Drafts are stored on your Mac as plain text files.

## Install

Runs on macOS 13 or later.

[Download the latest DMG](https://github.com/iposho/fastpad/releases/latest) or install with [Homebrew](https://github.com/iposho/homebrew-tap):

```sh
brew install --cask iposho/tap/fastpad
```

If you installed FastPad manually, quit it and move the existing app out of Applications before switching to Homebrew. Leave your session folder in place. To update, run `brew upgrade --cask iposho/tap/fastpad`.

FastPad is not notarized by Apple. See the [installation FAQ](https://iposho.github.io/fastpad/en/#install) if macOS blocks the first launch.

### Build from source

You need Xcode or the Swift Command Line Tools with the macOS 26 SDK.

```bash
git clone https://github.com/iposho/fastpad.git
cd fastpad
scripts/build.sh
open build/FastPad.app
```

To keep it, quit FastPad and copy `build/FastPad.app` to `/Applications`.

## Documentation

- User guide: [English](docs/help.en.md), [Russian](docs/help.ru.md). Also in the app under Help (`⌘?`).
- [Development notes](docs/development.md): architecture, build, tests and CI, where data lives, how saving works.
- [Release guide](docs/release.md): branching flow, release checklist, current signing status.
- [TODO](docs/TODO.md): what is done and what is next.
- [AGENTS.md](AGENTS.md): working rules for coding agents.

## License

[MIT License](LICENSE.md): free to use, modify and share for any purpose, including work and commercial use.
