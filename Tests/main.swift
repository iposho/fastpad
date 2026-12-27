import AppKit
import SwiftUI
let args = CommandLine.arguments
let work = URL(fileURLWithPath: args[2])
func check(_ ok: Bool, _ name: String) { print(ok ? "PASS" : "FAIL", name) }
func pump(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

MainActor.assumeIsolated {
    let m = SessionManager.shared
    let file = work.appendingPathComponent("a.txt")
    @MainActor func type(_ t: TabDocument, _ s: String) { t.content = s; m.markContentChanged(for: t) }
    func disk() -> String { (try? String(contentsOf: file, encoding: .utf8)) ?? "<none>" }
    func external(_ s: String) { pump(0.05); try! s.write(to: file, atomically: true, encoding: .utf8) }

    switch args[1] {
    case "typeAndDie":
        // печатаем непрерывно чаще дебаунса и умираем без сохранения (kill -9, паника)
        let t = m.activeTab!
        for i in 1...15 { type(t, String(repeating: "x", count: i)); pump(0.1) }
        _exit(0)
    case "afterDie":
        check(m.activeTab!.content.count >= 10, "непрерывный набор пишется на диск (\(m.activeTab!.content.count)/15)")
        try! "disk v1".write(to: file, atomically: true, encoding: .utf8)
        m.openFiles(urls: [file])
        m.createNewTab(); type(m.activeTab!, "черновик")
        m.saveAllImmediately()
    case "restore":
        check(m.tabs.map(\.content) == [String(repeating: "x", count: m.tabs[0].content.count), "disk v1", "черновик"], "вкладки и черновик восстановлены")
        external("disk v2")
        m.reloadExternalChanges()
        check(m.tabs[1].content == "disk v2", "чистая вкладка подхватывает внешнее изменение")
        type(m.tabs[1], "моя правка"); external("disk v3")
        var asked = false
        m.confirmOverwrite = { _ in asked = true; return false }
        m.save(m.tabs[1])
        check(asked && disk() == "disk v3", "⌘S не затирает чужие изменения без спроса")
        m.autoSaveMode = .onFocusLost; m.autoSaveAll()
        check(disk() == "disk v3", "автосохранение не трогает конфликт")
        m.autoSaveMode = .off
        m.confirmOverwrite = { _ in true }; m.save(m.tabs[1])
        check(disk() == "моя правка" && !m.tabs[1].isDirty, "перезапись после согласия")
        m.confirmClose = { _ in .cancel }; m.closeTab(id: m.tabs[2].id)
        check(m.tabs.count == 3, "отмена закрытия сохраняет черновик")
        m.autoSaveMode = .onFocusLost
        type(m.tabs[1], "focus"); m.activeTabID = m.tabs[1].id; m.activeTabID = m.tabs[0].id
        check(disk() == "focus", "автосохранение при переключении вкладки")
        m.autoSaveMode = .afterDelay
        type(m.tabs[1], "delayed"); pump(1.6)
        check(disk() == "delayed", "автосохранение после паузы")
        m.saveAllImmediately()
    case "corrupt":
        check(m.autoSaveMode == .afterDelay, "настройка переживает перезапуск")
        m.saveAllImmediately()
    case "afterCorrupt":
        check(m.tabs.contains { $0.content == "черновик" }, "битый манифест: черновик не потерян")
        m.confirmClose = { _ in .discard }
        for t in m.tabs { m.closeTab(id: t.id) }
        m.saveAllImmediately()
    case "afterClose":
        check(m.tabs.count == 1 && m.tabs[0].content.isEmpty, "закрытые вкладки не воскресают")
        type(m.tabs[0], "важное")
        try! FileManager.default.removeItem(at: work.appendingPathComponent("s/buffers"))
        try! "file".write(to: work.appendingPathComponent("s/buffers"), atomically: true, encoding: .utf8)
        check(!m.saveAllImmediately() && m.persistenceError != nil, "ошибка записи не глотается")
        try! FileManager.default.removeItem(at: work.appendingPathComponent("s/buffers"))
        check(m.saveAllImmediately() && m.persistenceError == nil, "повторная запись после ошибки")
    case "final":
        check(m.tabs[0].content == "важное", "текст на месте после восстановления записи")
    case "closed":
        // «Не сохранять» не окончательно: вкладка остаётся в недавно закрытых и переживает перезапуск
        m.confirmClose = { _ in .discard }
        let before = m.recentlyClosed.count
        m.createNewTab(); let blank = m.activeTab!
        m.closeTab(id: blank.id)
        check(m.recentlyClosed.count == before, "пустой черновик не попадает в недавно закрытые")
        let doomed = m.tabs[0]
        check(doomed.content == "важное", "есть что закрывать")
        m.createNewTab(); type(m.activeTab!, "вторая")
        m.closeTab(id: doomed.id)
        check(m.recentlyClosed.count == before + 1 && !m.tabs.contains { $0.content == "важное" }, "закрытая вкладка ушла в недавние")
        m.saveAllImmediately()
        // порядок и переключение с клавиатуры
        m.createNewTab(); m.createNewTab()
        let ids = m.tabs.map(\.id)
        m.selectTab(number: 1); check(m.activeTabID == ids[0], "⌘1 открывает первую вкладку")
        m.selectTab(number: 9); check(m.activeTabID == ids.last, "⌘9 открывает последнюю")
        m.selectTab(number: 2); m.selectAdjacentTab(-1); m.selectAdjacentTab(-1)
        check(m.activeTabID == ids.last, "⌃⇧Tab идёт по кругу")
        m.selectAdjacentTab(1); check(m.activeTabID == ids[0], "⌃Tab идёт по кругу")
        m.moveTab(id: ids[2], before: ids[0])
        check(m.tabs.map(\.id) == [ids[2], ids[0], ids[1]], "вкладку можно переставить")
        for t in m.tabs.dropFirst() { m.closeTab(id: t.id) }
        m.saveAllImmediately()
        try! String(m.recentlyClosed.count).write(to: work.appendingPathComponent("closedCount"), atomically: true, encoding: .utf8)
    case "reopened":
        let expected = Int((try? String(contentsOf: work.appendingPathComponent("closedCount"), encoding: .utf8)) ?? "") ?? -1
        check(m.recentlyClosed.count == expected, "недавно закрытые переживают перезапуск")
        m.reopenClosedTab()
        check(m.activeTab!.content == "вторая" && m.recentlyClosed.count == expected - 1, "⇧⌘T возвращает текст")
        m.saveAllImmediately()
        // Закрытие последней пустой вкладки спрашивает подтверждение закрытия окна
        m.confirmClose = { _ in .discard }
        var windowPrompts = 0
        var windowClosed = 0
        m.closeMainWindow = { windowClosed += 1 }
        m.createNewTab()
        let extraBlank = m.activeTab!
        m.confirmCloseWindow = { windowPrompts += 1; return true }
        m.closeTab(id: extraBlank.id)
        check(windowPrompts == 0 && windowClosed == 0, "пустая вкладка при нескольких вкладках закрывается без запроса окна")
        for t in m.tabs { m.closeTab(id: t.id) }
        check(m.tabs.count == 1 && m.tabs[0].content.isEmpty, "после закрытия вкладок с текстом остаётся одна пустая вкладка")
        let lastBlank = m.tabs[0]
        m.confirmCloseWindow = { windowPrompts += 1; return false }
        m.closeTab(id: lastBlank.id)
        check(windowPrompts == 1 && windowClosed == 0 && m.tabs.count == 1, "отмена закрытия последней пустой вкладки оставляет окно")
        m.confirmCloseWindow = { windowPrompts += 1; return true }
        m.closeTab(id: lastBlank.id)
        check(windowPrompts == 2 && windowClosed == 1 && m.tabs.count == 1, "подтверждение на последней пустой вкладке закрывает окно")
        m.saveAllImmediately()
    case "legacy":
        m.confirmClose = { _ in .discard }
        m.clearRecentlyClosed()
        for i in 1...20 {
            m.createNewTab()
            type(m.activeTab!, "draft-\(i)")
            m.closeTab(id: m.activeTab!.id)
        }
        m.saveAllImmediately()
        let url = work.appendingPathComponent("s/manifest.json")
        var json = try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        for key in ["historyLimit", "language", "syntaxEnabled", "openingMode"] {
            json.removeValue(forKey: key)
        }
        try! JSONSerialization.data(withJSONObject: json).write(to: url)
    case "migrate":
        check(m.language == "system" && m.syntaxEnabled && m.openingMode == .editor && m.historyLimit == 20, "старый манифест получает прежние настройки")
        check(m.recentlyClosed.count == 20, "история не обрезана")
        m.language = "ru"
        m.syntaxEnabled = false
        m.openingMode = .split
        m.historyLimit = 50
        let md = work.appendingPathComponent("example.md")
        try! "# Title".write(to: md, atomically: true, encoding: .utf8)
        m.openFiles(urls: [md])
        check(m.activeTab?.viewMode == .split, "режим нового Markdown")
        m.activeTab?.viewMode = .preview
        m.saveAllImmediately()
    case "preferences":
        check(m.language == "ru" && !m.syntaxEnabled && m.openingMode == .split && m.historyLimit == 50, "настройки переживают запуск")
        check(m.activeTab?.viewMode == .preview && m.recentlyClosed.count == 20, "режим и история сохранены")
        m.historyLimit = 10
        check(m.recentlyClosed.count == 10, "уменьшение истории")
        m.reopenClosedTab()
        check(m.activeTab?.content == "draft-20", "новейший текст сохранён")
        m.historyLimit = 0
        m.confirmClose = { _ in .discard }
        m.closeTab(id: m.activeTab!.id)
        check(m.recentlyClosed.isEmpty, "история отключена")
    case "logs":
        Log.flush()
        let all = ((try? FileManager.default.contentsOfDirectory(atPath: Log.directory.path)) ?? [])
            .map { (try? String(contentsOf: Log.directory.appendingPathComponent($0), encoding: .utf8)) ?? "" }.joined()
        check(all.contains("launch") && all.contains("restore") && all.contains("open format=") && all.contains("session write failed"), "события попадают в лог")
        let secrets = ["черновик", "важное", "моя правка", "a.txt", "cp1251", "bom.txt", "bin.dat", "Привет", "Untitled", work.lastPathComponent, "/var/", "/Users/"]
        let leaked = secrets.filter(all.contains)
        check(leaked.isEmpty, "в логе нет текста, имён и путей \(leaked)")
        for i in 0..<30_000 { Log.info("filler \(i) " + String(repeating: "x", count: 40)) }
        Log.flush()
        let files = try! FileManager.default.contentsOfDirectory(atPath: Log.directory.path)
        let sizes = files.map { (try! FileManager.default.attributesOfItem(atPath: Log.directory.appendingPathComponent($0).path))[.size] as! Int }
        check(files.count == Log.fileCount && sizes.allSatisfy { $0 <= Log.maxBytes }, "ротация держит 3 файла по 512 КБ")
    case "yamlLine":
        for (source, line) in [("a: 1\nbad: [1, 2\n", 2), ("a: \"open\nb: 2\n\n", 1)] {
            if case .invalid(_, let found) = FormatValidator.validate(source, format: .yaml) {
                check(found == line, "YAML: ошибка на строке \(line), получено \(found ?? 0)")
            } else {
                check(false, "YAML: незакрытое замечено")
            }
        }
    case "editor":
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: ContentView().environmentObject(m))
        @MainActor func editor() -> FastPadTextView {
            pump(0.3)
            func find(_ v: NSView) -> FastPadTextView? {
                (v as? FastPadTextView) ?? v.subviews.lazy.compactMap(find).first
            }
            return find(window.contentView!)!
        }
        @MainActor func insert(_ s: String) {
            let v = editor()
            v.insertText(s, replacementRange: v.selectedRange()); v.breakUndoCoalescing(); pump(0.1)
        }
        m.createNewTab(); let first = m.activeTab!; insert("первая")
        for theme in [AppTheme.light, .dark, .system] {
            m.theme = theme
            let view = editor()
            let expected = theme.appearanceName ?? NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
            check(view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == expected &&
                  view.string == "первая", "тема редактора и текст после переключения на \(theme.rawValue)")
        }
        m.createNewTab(); let second = m.activeTab!; insert("вторая")
        m.activeTabID = first.id
        check(editor().string == "первая", "редактор переключается между вкладками")
        editor().undoManager?.undo(); pump(0.2)
        check(first.content == "" && second.content == "вторая", "отмена после переключения касается только своей вкладки")
        editor().undoManager?.redo(); pump(0.2)
        check(first.content == "первая", "повтор работает")

        m.createNewTab(format: .json); let j = m.activeTab!
        insert(#"{"b":1,"a":2}"#)
        m.formatActiveJSON(minify: false)
        check(editor().string.contains("\n"), "Pretty Print виден в редакторе")
        editor().undoManager?.undo(); pump(0.2)
        check(j.content == #"{"b":1,"a":2}"#, "Pretty Print отменяется")

        for (ext, keyword, format) in [("sh","echo",DocumentFormat.shell), ("swift","func",.swift), ("js","const",.javascript), ("sql","SeLeCt",.sql)] {
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 220, height: 60))
            let view = NSTextView(frame: scroll.bounds)
            scroll.documentView = view
            defer { scroll.documentView = nil }
            view.string = String(repeating: keyword + " ", count: 500)
            SyntaxHighlighter.highlight(textView: view, format: format)
            let lm = view.layoutManager!
            check(DocumentFormat.detect(from: work.appendingPathComponent("sample." + ext)) == format &&
                  lm.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) != nil &&
                  lm.temporaryAttribute(.foregroundColor, atCharacterIndex: (keyword.utf16.count + 1) * 400, effectiveRange: nil) == nil,
                  "Подсветка только видимой части: " + ext)
        }
        let big = work.appendingPathComponent("big.log")
        try! String(repeating: "2026-01-01 10:00:00 INFO request handled ok\n", count: 220_000).write(to: big, atomically: true, encoding: .utf8)
        let start = Date(); m.openFiles(urls: [big]); _ = editor()
        print("открытие 10 МБ, с:", String(format: "%.2f", Date().timeIntervalSince(start) - 0.3))
        let v = editor(); v.setSelectedRange(NSRange(location: 0, length: 0))
        let revisionBeforeTyping = m.activeTab!.revision
        var samples: [Double] = []
        for _ in 0..<20 {
            let t0 = Date()
            v.insertText("x", replacementRange: v.selectedRange())
            window.displayIfNeeded()
            _ = m.activeTab!.lineCount
            _ = m.activeTab!.cursorLineAndColumn
            RunLoop.main.run(until: Date())
            samples.append(Date().timeIntervalSince(t0) * 1000)
        }
        samples.sort()
        let medianPerKey = samples[samples.count / 2]
        print("набор в 10 МБ, медиана мс на символ:", String(format: "%.1f", medianPerKey))
        let syncCount = m.activeTab!.revision - revisionBeforeTyping
        check(syncCount < 20, "в большом файле текст не перекодируется на каждое нажатие (\(syncCount)/20)")
        check(m.saveAllImmediately(), "сохранение большого файла после набора")
        check(m.activeTab!.content.hasPrefix(String(repeating: "x", count: 20)), "отложенная синхронизация большого файла сохраняет ввод")

        // Быстрый переход (⌘P), поиск по всем вкладкам и недавние файлы
        let q1 = TabSearch.quickOpen(tabs: m.tabs, recentFiles: m.recentFiles, query: "перв")
        check(q1.contains { $0.title == first.title }, "быстрый переход находит вкладку по тексту")
        let sAll = TabSearch.searchAll(tabs: m.tabs, query: "вторая")
        check(sAll.contains { $0.tab.id == second.id && $0.matches.first?.line == 1 }, "поиск по всем вкладкам находит совпадение и номер строки")
        check(m.recentFiles.contains(big.standardizedFileURL), "недавние файлы запоминают открытый файл")
        m.clearRecentFiles()
        check(m.recentFiles.isEmpty, "очистка недавних файлов работает")

        // UI-проверки переключения вкладок и выбора шрифта
        m.activeTabID = second.id
        check(editor().string == "вторая", "клик/переключение на вкладку обновляет редактор")
        let targetFont = EditorFont.availableMonospacedFonts.first ?? "Menlo"
        m.fontName = targetFont
        m.fontSize = 16
        let updatedEditor = editor()
        check(updatedEditor.font?.pointSize == 16 && EditorFont.resolve(name: targetFont, size: 16).familyName == EditorFont.resolve(name: m.fontName, size: 16).familyName, "выбор шрифта применяется к редактору")
    case "features":
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: ContentView().environmentObject(m))
        @MainActor func editor() -> FastPadTextView {
            pump(0.3)
            func find(_ v: NSView) -> FastPadTextView? {
                (v as? FastPadTextView) ?? v.subviews.lazy.compactMap(find).first
            }
            return find(window.contentView!)!
        }

        let crlfFile = work.appendingPathComponent("crlf.txt")
        try! Data("a\r\nb\r\n".utf8).write(to: crlfFile)
        m.openFiles(urls: [crlfFile])
        let crlf = m.activeTab!
        check(crlf.content == "a\nb\n" && crlf.lineEnding == .crlf, "CRLF распознаётся и показывается")
        type(crlf, crlf.content + "c")
        m.save(crlf)
        check((try! Data(contentsOf: crlfFile)) == Data("a\r\nb\r\nc".utf8), "CRLF сохраняется")
        m.setLineEnding(.lf, for: crlf)
        m.save(crlf)
        check((try! Data(contentsOf: crlfFile)) == Data("a\nb\nc".utf8), "концы строк переключаются на LF")

        let reopenFile = work.appendingPathComponent("reopen-crlf.txt")
        try! Data("a\r\nb\r\n".utf8).write(to: reopenFile)
        m.openFiles(urls: [reopenFile])
        let reopenedSource = m.activeTab!
        m.closeTab(id: reopenedSource.id)
        m.reopenClosedTab(id: reopenedSource.id)
        let reopened = m.activeTab!
        check(reopened.id != reopenedSource.id && reopened.content == "a\nb\n" && reopened.lineEnding == .crlf, "закрытая вкладка CRLF сохраняет концы строк")
        type(reopened, reopened.content + "c")
        m.save(reopened)
        check((try! Data(contentsOf: reopenFile)) == Data("a\r\nb\r\nc".utf8), "возвращённая вкладка CRLF сохраняется как CRLF")

        let trimFile = work.appendingPathComponent("trim.txt")
        try! Data("x  \n y\t\n".utf8).write(to: trimFile)
        m.openFiles(urls: [trimFile])
        let trim = m.activeTab!
        m.trimTrailingWhitespaceOnSave = true
        m.save(trim)
        check((try! Data(contentsOf: trimFile)) == Data("x\n y\n".utf8) && trim.content == "x\n y\n", "пробелы в конце строк обрезаются при сохранении")
        m.trimTrailingWhitespaceOnSave = false

        m.createNewTab()
        let multiTab = m.activeTab!
        let v = editor()
        v.insertText("foo bar foo baz foo", replacementRange: v.selectedRange())
        v.setSelectedRange(NSRange(location: 0, length: 3))
        v.selectNextOccurrence(nil)
        v.selectNextOccurrence(nil)
        check(v.selectedRange() == NSRange(location: 16, length: 3) && v.extraSelections.count == 2, "⌘D добавляет следующее вхождение")
        v.insertText("X", replacementRange: v.selectedRange())
        pump(0.2)
        check(multiTab.content == "X bar X baz X", "мультикурсор заменяет все вхождения")
        check(v.selectedRange().location == 13 && v.extraSelections.map(\.location) == [1, 7], "курсоры остаются после замены всех вхождений")
        v.deleteBackward(nil)
        pump(0.2)
        check(multiTab.content == " bar  baz ", "Backspace удаляет у всех курсоров")

        m.createNewTab()
        let lineTab = m.activeTab!
        let lv = editor()
        lv.insertText("one\ntwo\nthree", replacementRange: lv.selectedRange())
        pump(0.1)
        check(lv.totalLineCount == 3 && lv.lineIndex(for: 4) == 1 && lv.lineIndex(for: 9) == 2, "номера строк: индекс строк совпадает")
        lv.insertText("\n", replacementRange: NSRange(location: 7, length: 0))
        pump(0.1)
        check(lv.totalLineCount == 4 && lv.lineIndex(for: 9) == 3 && lineTab.content == "one\ntwo\n\nthree", "номера строк: индекс обновляется после правки")

    case "dotfiles":
        m.autoSaveMode = .off
        let samples = [(".env", "FASTPAD_TEST_VALUE=sample\n"), (".gitignore", "build/\n"), (".env.local", "MODE=local\n"), ("Dockerfile", "FROM scratch\n")]
        let urls = samples.map { work.appendingPathComponent($0.0) }
        for ((_, content), url) in zip(samples, urls) {
            try! content.write(to: url, atomically: true, encoding: .utf8)
        }
        m.openFiles(urls: urls)
        for ((name, content), url) in zip(samples, urls) {
            guard let tab = m.tabs.first(where: { $0.fileURL == url }) else {
                check(false, "файл открыт: \(name)")
                continue
            }
            check(tab.title == name && tab.content == content && tab.format == .plainText && !tab.isDirty,
                  "файл открыт как текст: \(name)")
            type(tab, content + "# test edit\n")
            check(m.save(tab) && tab.fileURL == url && (try! String(contentsOf: url, encoding: .utf8)) == tab.content,
                  "изменения сохранены без переименования: \(name)")
        }
        let binary = work.appendingPathComponent(".binary")
        try! Data([0, 1, 2, 0]).write(to: binary)
        var refused = false
        m.reportUnreadable = { refused = $0 == binary }
        m.openFiles(urls: [binary])
        check(refused && !m.tabs.contains { $0.fileURL == binary }, "скрытый бинарный файл не открывается как текст")
        if let tab = m.tabs.first(where: { $0.fileURL == urls[0] }) {
            type(tab, "FASTPAD_TEST_VALUE=unsaved\n")
        }
        check(m.saveAllImmediately(), "сессия со скрытыми файлами сохранена")
    case "dotfilesRestored":
        let url = work.appendingPathComponent(".env")
        let tab = m.tabs.first { $0.fileURL == url }
        check(tab?.title == ".env" && tab?.content == "FASTPAD_TEST_VALUE=unsaved\n" && tab?.isDirty == true,
              "несохранённая правка в скрытом файле переживает перезапуск")
        check(m.tabs.contains { $0.fileURL == work.appendingPathComponent(".gitignore") && $0.content == "build/\n# test edit\n" },
              "вкладка .gitignore восстанавливается")
        Log.flush()
        let logs = ((try? FileManager.default.contentsOfDirectory(at: Log.directory, includingPropertiesForKeys: nil)) ?? [])
            .map { (try? String(contentsOf: $0, encoding: .utf8)) ?? "" }.joined()
        check(!logs.contains(".env") && !logs.contains(".gitignore") && !logs.contains("FASTPAD_TEST_VALUE"),
              "имена и содержимое скрытых файлов не попадают в лог")

    default:
        let yaml = """
        items:
          - name: 'it''s ok'
            tags: [one, {two: true}]
            body: |
              "unclosed in a literal
        defaults: &settings {level: 2}
        copy: *settings
        ---
        more: [
          1, 2]
        """
        check(YAMLParser.validate(yaml) == .valid(L10n.tr("YAML OK", "YAML в порядке")), "YAML: вложенные коллекции, блоки, ссылки и документы")
        for bad in ["a: [1, 2}", "a: b: c", "a: [1,,2]", "a: *missing", "a: {x: 1", "a: \"bad\\q\"", "a: 1\na: 2", "a: 1\r\na: 2", "a:\n\tb: c"] {
            if case .invalid(_, let line) = YAMLParser.validate(bad) {
                check(line == (bad.contains(where: \.isNewline) ? 2 : 1), "YAML: строка ошибки")
            } else { check(false, "YAML: пропущена ошибка") }
        }
        let csv = CSVParser.parse("name;id\r\n\"a;b\";10\r\nA;2\r\nother")
        check(csv.data(filter: "a", column: 1, ascending: true) == [["A","2"],["a;b","10"]], "CSV: фильтр и сортировка")
        check(csv.data(filter: "", column: 1, ascending: false).last == ["other"] && csv.rows.first == ["name","id"], "CSV: неполная строка и заголовок")
        let blocks = MarkdownBlockParser.parse("| A | B |\n| --- | :---: |\n| x\\|y | z |\n- [X] yes\n- [ ] no\n![alt](pic.png)\n" + "\u{60}\u{60}\u{60}\n- [x] code\n\u{60}\u{60}\u{60}")
        if blocks.count == 5, case .table(let rows) = blocks[0].kind,
           case .task(true, _) = blocks[1].kind, case .task(false, _) = blocks[2].kind,
           case .image("alt", "pic.png") = blocks[3].kind, case .codeBlock = blocks[4].kind {
            check(rows == [["A","B"],["x|y","z"]], "Markdown: таблица, задачи, картинка и код")
        } else { check(false, "Markdown: неверные блоки") }

        let json = #"{"b":1.50,"a":[],"c":{"z":"x, {y}: \"q\"","d":12345678901234567890}}"#
        let pretty = try! JSONFormatter.prettyPrint(json)
        check(pretty.range(of: "\"b\"")!.lowerBound < pretty.range(of: "\"a\"")!.lowerBound, "JSON: порядок ключей сохранён")
        check(try! JSONFormatter.minify(pretty) == json, "JSON: значения не меняются")

        let legacy = work.appendingPathComponent("cp1251.txt")
        let russian = "Привет, это обычный русский текст в старой кодировке.\nВторая строка."
        try! russian.data(using: .windowsCP1251)!.write(to: legacy)
        m.openFiles(urls: [legacy])
        let t = m.activeTab!
        check(t.content == russian && t.encoding.encoding == .windowsCP1251, "CP1251 открывается")
        type(t, russian + " Ещё"); m.save(t)
        check((try! Data(contentsOf: legacy)) == (russian + " Ещё").data(using: .windowsCP1251)!, "CP1251 сохраняется в той же кодировке")
        type(t, "emoji 🙂"); m.confirmConvertToUTF8 = { _ in false }
        check(!m.save(t), "без согласия в UTF-8 не переводит")

        let saved = work.appendingPathComponent("saveas")
        try! FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
        check(DocumentFormat.saveChoices(current: .plainText) == [.markdown, .plainText, .log]
              && DocumentFormat.saveChoices(current: .csv).contains(.csv), "Сохранить как: список форматов")
        check(DocumentFormat.markdown.applyingExtension(to: "a.txt") == "a.md"
              && DocumentFormat.log.applyingExtension(to: "a.md") == "a.log"
              && DocumentFormat.log.applyingExtension(to: "a.log") == "a.log"
              && DocumentFormat.markdown.applyingExtension(to: "Untitled") == "Untitled.md"
              && DocumentFormat.markdown.applyingExtension(to: "v1.2") == "v1.2.md", "выбор формата меняет расширение в имени")
        check(!m.saveAs(t, to: saved.appendingPathComponent("emoji.txt"), selected: .plainText)
              && t.isDirty && t.content == "emoji 🙂", "отмена смены кодировки сохраняет правки")
        for ext in ["swift", "jsx", "sql", "bash"] {
            let url = saved.appendingPathComponent("code." + ext)
            check(DocumentFormat.resolveSave(url: url, selected: .log).format == DocumentFormat.detect(from: url)
                  && DocumentFormat.markdown.applyingExtension(to: url.lastPathComponent) == "code.md",
                  "Сохранить как учитывает ." + ext)
        }
        type(t, russian)
        m.saveAs(t, to: saved.appendingPathComponent("n.txt"), selected: .markdown)
        check(t.format == .plainText && t.title == "n.txt", "набранное вручную расширение не затирается")
        m.saveAs(t, to: saved.appendingPathComponent("n2"), selected: .markdown)
        check(t.format == .markdown && t.title == "n2.md" && t.fileURL?.lastPathComponent == "n2.md", "без расширения берётся выбранный формат, без удвоения")
        check((try! Data(contentsOf: saved.appendingPathComponent("n2.md"))) == russian.data(using: .windowsCP1251)!, "Сохранить как: кодировка сохраняется")
        t.viewMode = .preview
        let other = saved.appendingPathComponent("other.md")
        try! Data("original".utf8).write(to: other)
        m.confirmSaveAsReplacement = { _ in false }
        check(!m.saveAs(t, to: saved.appendingPathComponent("other"), selected: .markdown)
              && t.title == "n2.md" && (try! Data(contentsOf: other)) == Data("original".utf8),
              "добавление расширения не перезаписывает файл без согласия")
        m.saveAs(t, to: saved.appendingPathComponent("l.log"), selected: .log)
        check(t.format == .log && t.viewMode == .editor && t.title == "l.log", "после сохранения формат вкладки по расширению")

        let bom = work.appendingPathComponent("bom.txt")
        let bytes = Data([0xEF, 0xBB, 0xBF]) + Data("a".utf8)
        try! bytes.write(to: bom)
        m.openFiles(urls: [bom]); m.save(m.activeTab!)
        check(m.activeTab!.content == "a" && (try! Data(contentsOf: bom)) == bytes, "BOM сохраняется")
        if case .saved = m.activeTab!.saveStatus { check(true, "статус сохранения обновляется") } else { check(false, "статус сохранения обновляется") }
        check(m.showSaveStatus, "настройка показа статуса включена по умолчанию")
        let oldManifest = Data(#"{"tabs":[],"fontSize":13,"theme":"system"}"#.utf8)
        let decodedOld = try! JSONDecoder().decode(SessionManifest.self, from: oldManifest)
        check(decodedOld.showSaveStatus, "старый манифест включает показ статуса сохранения")
        let savedTab = m.activeTab!
        type(savedTab, "changed in app")
        try! Data("changed on disk".utf8).write(to: bom)
        savedTab.fileModifiedAt = Date(timeIntervalSinceNow: -60)
        m.autoSaveMode = .onFocusLost
        m.autoSaveAll()
        if case .failed = savedTab.saveStatus { check(true, "конфликт автосохранения виден в статусе") } else { check(false, "конфликт автосохранения виден в статусе") }
        m.autoSaveMode = .off

        let binary = work.appendingPathComponent("bin.dat")
        try! Data([0, 1, 2, 0]).write(to: binary)
        var refused = false; m.reportUnreadable = { _ in refused = true }
        m.openFiles(urls: [binary])
        check(refused, "о нечитаемом файле сообщается")

        check(!decodedOld.showInvisibles, "старый манифест держит невидимые символы выключенными")
        check(!m.showInvisibles, "показ невидимых символов выключен по умолчанию")
        m.showInvisibles = true
        m.saveAllImmediately()
        let savedManifest = try! JSONDecoder().decode(SessionManifest.self, from: Data(contentsOf: work.appendingPathComponent("s/manifest.json")))
        check(savedManifest.showInvisibles, "настройка невидимых символов сохраняется в манифесте")
        m.showInvisibles = false

        let sameDiff = TextDiff.compare(left: "a\nb\nc", right: "a\nb\nc")
        check(sameDiff.isIdentical && sameDiff.rows.count == 3, "diff одинаковых текстов")
        let addDiff = TextDiff.compare(left: "a\nc", right: "a\nb\nc")
        check(addDiff.addedCount == 1 && addDiff.removedCount == 0 && addDiff.changedCount == 0, "diff добавления строки")
        let remDiff = TextDiff.compare(left: "a\nb\nc", right: "a\nc")
        check(remDiff.removedCount == 1 && remDiff.addedCount == 0 && remDiff.changedCount == 0, "diff удаления строки")
        let chgDiff = TextDiff.compare(left: "a\nb\nc", right: "a\nB\nc")
        check(chgDiff.changedCount == 1 && chgDiff.addedCount == 0 && chgDiff.removedCount == 0, "diff изменения строки")
        let crlfDiff = TextDiff.compare(left: "a\r\nb", right: "a\nb")
        check(crlfDiff.addedCount == 0 && crlfDiff.removedCount == 0 && crlfDiff.changedCount == 0, "diff игнорирует CRLF vs LF")
        let emptyDiff = TextDiff.compare(left: "", right: "one")
        check(emptyDiff.addedCount == 1 && emptyDiff.removedCount == 0, "diff из пустого текста")
        let longUnchanged = (1...20).map { "line \($0)" }.joined(separator: "\n")
        let longChanged = (1...20).map { $0 == 10 ? "LINE 10" : "line \($0)" }.joined(separator: "\n")
        let filtered = TextDiff.filterChangesOnly(TextDiff.compare(left: longUnchanged, right: longChanged).rows, context: 2)
        check(filtered.count == 5, "фильтр 'только изменения' оставляет контекст")

        let outlines = HelpLanguage.allCases.map { language -> [String] in
            let text = (try? String(contentsOfFile: "docs/help.\(language.rawValue).md", encoding: .utf8)) ?? ""
            return text.components(separatedBy: "\n").filter { $0.hasPrefix("#") }.map { String($0.prefix { $0 == "#" }) }
        }
        check(outlines.allSatisfy { !$0.isEmpty && $0 == outlines[0] }, "разделы справки на всех языках совпадают")
    }
}
