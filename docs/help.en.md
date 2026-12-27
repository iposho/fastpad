# FastPad Help

FastPad does not lose text. Type anything, quit or reboot without saving, and it will all be there next time.

The interface is in English or Russian, following the system language.

## What survives a restart

- Open tabs and their order.
- Drafts that were never saved to a file.
- Unsaved edits in files.
- Cursor position and view mode.

Undo history is not restored after a restart.

The session is written within half a second of a change. After a sudden power loss the very last changes may still be lost.

## Quitting and closing a tab

Quitting asks nothing: everything is kept in the session.

Closing a tab (⌘W) removes it from the session. If it holds unsaved text, FastPad asks whether to save, discard or cancel. On the last empty draft, FastPad asks whether to close the window.

With history enabled, ⇧⌘T brings back the last one, and Tabs > Recently Closed lists up to 10. This includes drafts you chose not to save, and it survives a restart. The texts are kept in the session folder like any draft.

## Saving to files

⌘S writes the tab to its file, ⇧⌘S writes to a new file. A dot on a tab means the edits are in the session but not yet in the file.

The Save As panel has a Format list: Markdown (.md), Plain Text (.txt) and Log (.log); a JSON, YAML or CSV tab keeps its own format in the list too. The tab's format is selected first. Picking another one changes the extension in the file name at once. An extension you type yourself is kept and never doubled: the tab's format, highlighting and preview then follow that extension. The file's encoding stays as it was.

Auto save to files is set in Settings, on the Files tab:

- Off. This is the default.
- On tab or app switch.
- One second after typing.

Auto save does not touch drafts that have no file.

The status bar shows "Saved at HH:MM" for the current tab after a save to its file. If a write fails, a red "Not saved" label with the reason appears and stays: this one cannot be hidden. The same label appears when auto save skips a file that changed on disk. To hide the quiet "Saved at" time, turn off "Show save status in status bar" in Settings, on the Files tab.

## When another program changes a file

A tab without unsaved edits updates itself. If there are edits, FastPad does not overwrite the file silently; it asks when you save. Auto save skips such a file.

## Tabs

- ⌘T opens a new tab.
- ⌃Tab and ⌃⇧Tab move to the next and previous tab. ⌘1 to ⌘8 open the tab with that number, ⌘9 the last one.
- With many tabs the strip scrolls; the arrow at its right end lists all tabs. Drag a tab to reorder.
- Double-click a title to rename a draft.
- Tabs > Compare Tabs… opens a side-by-side diff of any two open tabs, with a "Changes only" filter.
- Drag a file from Finder onto the window or onto the Dock icon to open it. FastPad also appears under Open With in Finder.
- ⌘O shows hidden files such as `.env` and `.gitignore`. Text files without a known extension open as plain text.

## Finding text and tabs

- ⌘F searches the current tab, ⌥⌘F also replaces.
- ⇧⌘F searches the text of all open tabs. Choose a result to jump to that line.
- ⌘P is the quick switcher: type part of a title or of the text to jump to a tab, or pick a recent file.

## Encodings

FastPad opens UTF-8, UTF-16, Windows-1251, KOI8-R, CP866 and Windows-1252, and saves a file back in the same encoding.

If you see garbage instead of letters, pick another encoding in the status bar. This is available while the file has no unsaved edits.

## Editor

Line numbers are shown in the left gutter and the current line is highlighted. The gutter widens as the file grows. Line numbers, word wrap and invisible characters (spaces, tabs, line endings) can be switched in the View menu and in Settings, on the Editor tab.

Line endings are shown in the status bar and can be switched between LF and CRLF there. Saving can trim trailing spaces and tabs when "Trim trailing whitespace on save" is enabled in Settings.

⌘D selects the next occurrence of the selection (or the word under the cursor) and adds a cursor, as in Sublime Text. Typing, Backspace and Delete apply to all cursors; Esc returns to a single cursor.

## Formats

Change the format in the bottom left corner.

- JSON: validation with the error line, ⇧⌘J formats, ⌥⌘J minifies. Key order is kept and ⌘Z undoes it.
- YAML: reports the line of the first error. Checks nested mappings, sequences, flow collections, anchors and block scalars. The parser supports a subset of YAML. Directives and explicit complex keys are unsupported.
- Markdown and CSV: the switch at the top right shows the editor, both side by side, or the preview only.
- Markdown shows pipe tables and read-only checklists. Relative images use the document folder. Click to load a remote image.
- CSV uses the first row as headers. Click a header to sort, click again to reverse. Filter searches all columns. Reset restores the original view. These controls leave the file unchanged.
- Shell, Swift, JavaScript and SQL highlighting covers visible text only.

## Shortcuts

- ⌘T: new tab
- ⌘O: open file
- ⌘S and ⇧⌘S: save and save as
- ⌘W: close tab
- ⇧⌘T: reopen closed tab
- ⌃Tab and ⌃⇧Tab: next and previous tab
- ⌘1 to ⌘9: go to tab
- ⌘F: find
- ⇧⌘F: find in all tabs
- ⌘P: quick switcher
- ⌥⌘F: find and replace
- ⌘L: go to line
- ⌘D: select the next occurrence and add a cursor
- Esc: leave multi-cursor mode
- ⇧⌘J / ⌥⌘J: format / minify JSON
- ⌘+, ⌘-, ⌘0: font size
- ⌘,: settings
- ⌘?: this help
- Tab and ⇧Tab: indent and outdent

## If something goes wrong

A red "Session is not being saved" label at the bottom of the window means writing the session to disk failed. Hover over it to see why, and check free space. A red "Not saved" label means saving a file failed; the reason is shown next to it, and your text stays in the session.

The debug log opens from Settings with "Show Logs in Finder". It contains none of your texts, file names or paths.

The session lives in ~/Library/Application Support/com.local.FastPad/Session. Your texts are stored there as plain text; drafts are in the buffers subfolder.

## Settings (⌘,)

General lets you choose English, Russian or the system language. Restart FastPad to apply.

Files controls auto save and closed tabs. By default FastPad keeps 20 closed tabs on disk, including discarded text. Choose 10, 20 or 50. Choose None to clear history and disable ⇧⌘T. Clear History keeps your limit. Open drafts are unaffected.

The theme applies to the entire window, including tabs and toolbar buttons. System follows the macOS appearance.

Appearance controls theme, font and line height. Editor controls indentation, line numbers, word wrap and trimming of trailing whitespace. In YAML, Tab always inserts spaces at the selected width.

Formats controls syntax highlighting (on by default) and how Markdown and CSV open. Choose Editor (default), Split or Preview. Restored tabs keep their last mode. It also lets you set FastPad as the default app for main file types (.txt, .md, .json, .yaml, .csv, .log).
