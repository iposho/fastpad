# FastPad Help

FastPad does not lose text. Type anything, quit or reboot without saving, and it will all be there next time.

The app's interface is partly in Russian. Russian labels are quoted below as they appear on screen.

## What survives a restart

- Open tabs and their order.
- Drafts that were never saved to a file.
- Unsaved edits in files.
- Cursor position and view mode.

Undo history is not restored after a restart.

The session is written within half a second of a change. After a sudden power loss the very last changes may still be lost.

## Quitting and closing a tab

Quitting asks nothing: everything is kept in the session.

Closing a tab (⌘W) removes it from the session. If it holds unsaved text, FastPad asks whether to save, discard or cancel.

## Saving to files

⌘S writes the tab to its file, ⇧⌘S writes to a new file. A dot on a tab means the edits are in the session but not yet in the file.

Auto save to files is set in Settings, on the «Основные» (General) tab:

- «Выключено» (Off). This is the default.
- «При переключении вкладки или программы» (On tab or app switch).
- «Через секунду после ввода» (One second after typing).

Auto save does not touch drafts that have no file.

## When another program changes a file

A tab without unsaved edits updates itself. If there are edits, FastPad does not overwrite the file silently; it asks when you save. Auto save skips such a file.

## Tabs

- ⌘T opens a new tab.
- Double-click a title to rename a draft.
- Drag a file from Finder onto the window to open it.

## Encodings

FastPad opens UTF-8, UTF-16, Windows-1251, KOI8-R, CP866 and Windows-1252, and saves a file back in the same encoding.

If you see garbage instead of letters, pick another encoding in the status bar. This is available while the file has no unsaved edits.

## JSON, Markdown and CSV

Change the format in the bottom left corner.

- JSON: validation with the error line, ⇧⌘J formats, ⌥⌘J minifies. Key order is kept and ⌘Z undoes it.
- YAML: a basic check of indentation and quotes.
- Markdown and CSV: the switch at the top right shows the editor, both side by side, or the preview only.

## Shortcuts

- ⌘T: new tab
- ⌘O: open file
- ⌘S and ⇧⌘S: save and save as
- ⌘W: close tab
- ⌘F: find
- ⌘+, ⌘-, ⌘0: font size
- ⌘,: settings
- ⌘?: this help
- Tab and ⇧Tab: indent and outdent

## If something goes wrong

A red «Сессия не сохраняется» (Session is not being saved) label at the bottom of the window means writing to disk failed. Hover over it to see why, and check free space.

The debug log opens from Settings with «Показать логи в Finder» (Show logs in Finder). It contains none of your texts, file names or paths.

The session lives in ~/Library/Application Support/com.local.FastPad/Session. Your texts are stored there as plain text; drafts are in the buffers subfolder.
