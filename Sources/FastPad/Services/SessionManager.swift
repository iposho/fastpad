import Foundation
import AppKit
import UniformTypeIdentifiers

@MainActor
final class SessionManager: ObservableObject {
    static let shared = SessionManager()

    @Published var tabs: [TabDocument] = []
    @Published var activeTabID: UUID? {
        didSet {
            if autoSaveMode != .off, oldValue != activeTabID,
               let previous = tabs.first(where: { $0.id == oldValue }) {
                autoSave(previous)
            }
            scheduleSave()
        }
    }
    @Published var autoSaveMode: AutoSaveMode = .off {
        didSet {
            if !isRestoring { autoSaveAll() }
            scheduleSave()
        }
    }
    /// Текст последней ошибки записи сессии; nil, если всё сохранено.
    @Published var persistenceError: String?
    @Published var fontSize: CGFloat = 13 {
        didSet { scheduleSave() }
    }
    @Published var fontName: String = "" {
        didSet { scheduleSave() }
    }
    @Published var lineHeightMultiple: CGFloat = 1.2 {
        didSet { scheduleSave() }
    }
    @Published var tabWidth: Int = 4 {
        didSet { scheduleSave() }
    }
    @Published var useSpacesForTab: Bool = true {
        didSet { scheduleSave() }
    }
    @Published var showInMenuBar: Bool = false {
        didSet {
            StatusBarController.shared.update(visible: showInMenuBar)
            scheduleSave()
        }
    }
    @Published var theme: AppTheme = .system {
        didSet {
            applyThemeAppearance()
            scheduleSave()
        }
    }
    @Published var recentFiles: [URL] = []
    @Published var showQuickOpen: Bool = false
    @Published var showSearchAll: Bool = false
    @Published var wordWrap: Bool = true {
        didSet { scheduleSave() }
    }
    @Published var lineNumbers: Bool = true {
        didSet { scheduleSave() }
    }
    @Published var showInvisibles: Bool = false {
        didSet { scheduleSave() }
    }
    @Published var trimTrailingWhitespaceOnSave: Bool = false {
        didSet { scheduleSave() }
    }
    @Published var showSaveStatus: Bool = true {
        didSet { scheduleSave() }
    }

    private let maxRecentFiles = 15

    var activeTab: TabDocument? {
        tabs.first(where: { $0.id == activeTabID })
    }

    private let ioQueue = DispatchQueue(label: "com.fastpad.session.io", qos: .utility)
    private let saveInterval: TimeInterval = 0.4
    private var saveWorkItem: DispatchWorkItem?
    private var autoSaveWorkItem: DispatchWorkItem?
    private var dirtyBufferIDs = Set<UUID>()
    private var removedBufferIDs = Set<UUID>()
    private var isRestoring = false

    /// Недавно закрытые вкладки, новые в конце. Тексты лежат в closed/<UUID>.txt и переживают перезапуск.
    @Published private(set) var recentlyClosed: [TabMetadata] = []
    @Published var language: String = "system" {
        didSet {
            L10n.applyToSystemUI(language)
            scheduleSave()
        }
    }
    @Published var syntaxEnabled: Bool = true {
        didSet { scheduleSave() }
    }
    @Published var openingMode: ViewMode = .editor {
        didSet { scheduleSave() }
    }
    @Published var historyLimit: Int = 20 {
        didSet { trimHistory(); scheduleSave() }
    }
    static let historyLimits = [0, 10, 20, 50]
    private var pendingClosedContent: [UUID: String] = [:]
    private var removedClosedIDs = Set<UUID>()
    private let closedDirectory: URL

    private let sessionDirectory: URL
    private let buffersDirectory: URL
    private let manifestURL: URL
    private let backupURL: URL

    private init() {
        let fm = FileManager.default
        if let override = ProcessInfo.processInfo.environment["FASTPAD_SESSION_DIR"] {
            self.sessionDirectory = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let bundleID = Bundle.main.bundleIdentifier ?? "com.local.FastPad"
            self.sessionDirectory = appSupport.appendingPathComponent(bundleID, isDirectory: true)
                .appendingPathComponent("Session", isDirectory: true)
        }
        self.buffersDirectory = sessionDirectory.appendingPathComponent("buffers", isDirectory: true)
        self.closedDirectory = sessionDirectory.appendingPathComponent("closed", isDirectory: true)
        self.manifestURL = sessionDirectory.appendingPathComponent("manifest.json")
        self.backupURL = sessionDirectory.appendingPathComponent("manifest.backup.json")

        try? fm.createDirectory(at: buffersDirectory, withIntermediateDirectories: true)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        Log.info("launch version=\(version) os=\(ProcessInfo.processInfo.operatingSystemVersionString)")
        restoreSession()
    }

    // MARK: - Hot Exit Restoration

    private func readManifest(at url: URL) -> SessionManifest? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SessionManifest.self, from: data)
    }

    /// Основной манифест, а если он битый, то предыдущий. Битый файл откладывается в сторону, а не затирается.
    private func loadManifest() -> SessionManifest? {
        if let manifest = readManifest(at: manifestURL) { return manifest }
        let fm = FileManager.default
        if fm.fileExists(atPath: manifestURL.path) {
            let stamp = Int(Date().timeIntervalSince1970)
            let aside = sessionDirectory.appendingPathComponent("manifest.corrupt-\(stamp).json")
            try? fm.moveItem(at: manifestURL, to: aside)
            Log.error("restore manifest unreadable, moved aside")
        }
        let backup = readManifest(at: backupURL)
        if backup != nil { Log.warn("restore using backup manifest") }
        return backup
    }

    private func restoreSession() {
        isRestoring = true
        let manifest = loadManifest()

        if let manifest {
            fontSize = min(max(manifest.fontSize, 10), 32)
            fontName = manifest.fontName
            lineHeightMultiple = min(max(manifest.lineHeightMultiple, 1.0), 2.0)
            tabWidth = [2, 4, 8].contains(manifest.tabWidth) ? manifest.tabWidth : 4
            useSpacesForTab = manifest.useSpacesForTab
            showInMenuBar = manifest.showInMenuBar
            theme = manifest.theme
            autoSaveMode = manifest.autoSave
            language = L10n.supported.contains(manifest.language) ? manifest.language : "system"
            syntaxEnabled = manifest.syntaxEnabled
            openingMode = manifest.openingMode
            historyLimit = Self.historyLimits.contains(manifest.historyLimit) ? manifest.historyLimit : 20
            L10n.preference = language
            recentlyClosed = manifest.recentlyClosed.filter {
                $0.fileURL != nil || FileManager.default.fileExists(atPath: closedFileURL(for: $0.id).path)
            }
            recentFiles = manifest.recentFiles
            wordWrap = manifest.wordWrap
            lineNumbers = manifest.lineNumbers
            showInvisibles = manifest.showInvisibles
            trimTrailingWhitespaceOnSave = manifest.trimTrailingWhitespaceOnSave
            showSaveStatus = manifest.showSaveStatus
        }

        trimHistory()
        var restoredTabs: [TabDocument] = []
        var knownIDs = Set<UUID>()
        for meta in manifest?.tabs ?? [] {
            knownIDs.insert(meta.id)
            let buffer = try? String(contentsOf: bufferFileURL(for: meta.id), encoding: .utf8)
            let bufferDetection = buffer.map { LineEnding.detect(in: $0) }
            var fallbackContent: String?
            var fallbackEnding: LineEnding?
            if buffer == nil, let url = meta.fileURL, let (raw, _) = TextFile.read(url) {
                let detected = LineEnding.detect(in: raw)
                fallbackContent = detected.normalized
                fallbackEnding = detected.ending
            }
            // Вкладка из резервного манифеста, чей буфер уже удалён, была закрыта пользователем.
            if buffer == nil, fallbackContent == nil, meta.fileURL == nil, readManifest(at: manifestURL) == nil {
                continue
            }
            let doc = TabDocument(
                id: meta.id,
                title: meta.title,
                fileURL: meta.fileURL,
                format: meta.format,
                viewMode: meta.format.supportsPreview ? meta.viewMode : .editor,
                content: bufferDetection?.normalized ?? fallbackContent ?? "",
                cursorLocation: meta.cursorLocation,
                cursorLength: meta.cursorLength,
                isDirty: meta.isDirty,
                updatedAt: meta.updatedAt
            )
            doc.fileModifiedAt = meta.fileModifiedAt
            doc.encoding = meta.encoding ?? .utf8
            doc.lineEnding = meta.lineEnding ?? bufferDetection?.ending ?? fallbackEnding ?? .lf
            revalidate(doc)
            restoredTabs.append(doc)
        }

        let recovered = recoverOrphanBuffers(excluding: knownIDs)
        restoredTabs.append(contentsOf: recovered)
        Log.info("restore tabs=\(restoredTabs.count) recovered=\(recovered.count) manifest=\(manifest != nil) autosave=\(autoSaveMode.rawValue)")

        if restoredTabs.isEmpty {
            let doc = TabDocument(title: TabDocument.untitledBase)
            restoredTabs = [doc]
            dirtyBufferIDs.insert(doc.id)
        }

        tabs = restoredTabs
        if let activeID = manifest?.activeTabID, restoredTabs.contains(where: { $0.id == activeID }) {
            activeTabID = activeID
        } else {
            activeTabID = restoredTabs.first?.id
        }
        isRestoring = false

        reloadExternalChanges()
        saveAllImmediately()
    }

    /// Буферы, о которых не знает манифест: например, выключили питание между записью буфера и манифеста.
    private func recoverOrphanBuffers(excluding knownIDs: Set<UUID>) -> [TabDocument] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: buffersDirectory, includingPropertiesForKeys: nil)) ?? []
        var result: [TabDocument] = []
        for url in urls.sorted(by: { $0.path < $1.path }) {
            guard url.pathExtension == "txt",
                  let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
                  !knownIDs.contains(id),
                  let content = try? String(contentsOf: url, encoding: .utf8),
                  !content.isEmpty
            else { continue }
            let detected = LineEnding.detect(in: content)
            let doc = TabDocument(id: id, title: "\(L10n.tr("Recovered", "Восстановлено")) \(result.count + 1)", content: detected.normalized)
            doc.lineEnding = detected.ending
            result.append(doc)
        }
        return result
    }

    // MARK: - External Changes

    private func modificationDate(of url: URL) -> Date? {
        let path = url.resolvingSymlinksInPath().path
        return (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    private func changedOnDisk(_ tab: TabDocument) -> Bool {
        guard let url = tab.fileURL, let known = tab.fileModifiedAt else { return false }
        guard let current = modificationDate(of: url) else { return true }
        return abs(current.timeIntervalSince(known)) > 0.001
    }

    /// Вкладки без несохранённых правок следуют за файлом на диске.
    func reloadExternalChanges() {
        for tab in tabs where !tab.isDirty {
            guard let url = tab.fileURL else { continue }
            guard let current = modificationDate(of: url) else {
                // Файл удалён или диск отключён: текст остаётся только у нас.
                tab.isDirty = true
                Log.warn("external file missing, tab=\(tag(tab))")
                scheduleSave()
                continue
            }
            if let known = tab.fileModifiedAt, abs(current.timeIntervalSince(known)) <= 0.001 { continue }
            guard let (rawContent, info) = TextFile.read(url) else { continue }
            let (content, ending) = LineEnding.detect(in: rawContent)
            tab.fileModifiedAt = current
            tab.encoding = info
            tab.lineEnding = ending
            if content != tab.content {
                Log.info("external reload tab=\(tag(tab)) bytes=\(content.utf8.count)")
                tab.content = content
                revalidate(tab)
                dirtyBufferIDs.insert(tab.id)
            }
            scheduleSave()
        }
    }

    // MARK: - Auto Save

    /// Тихо пишет правки в файл. Черновики без файла и конфликтующие файлы не трогает.
    private func autoSave(_ tab: TabDocument) {
        guard !isRestoring, tab.isDirty, let url = tab.fileURL else { return }
        guard !changedOnDisk(tab) else {
            tab.saveStatus = .failed(L10n.tr("File changed on disk", "Файл изменён на диске"))
            Log.warn("autosave skipped, conflict tab=\(tag(tab))")
            return
        }
        do {
            try write(tab, to: url)
        } catch {
            tab.saveStatus = .failed(error.localizedDescription)
            Log.error("autosave failed tab=\(tag(tab)) error=\(Log.code(error))")
        }
    }

    func autoSaveAll() {
        guard autoSaveMode != .off else { return }
        tabs.forEach(autoSave)
    }

    private func scheduleAutoSave() {
        guard autoSaveMode == .afterDelay else { return }
        autoSaveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in self?.autoSaveAll() }
        }
        autoSaveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    // MARK: - Hot Exit Persistence

    func markContentChanged(for tab: TabDocument) {
        tab.updatedAt = Date()
        if tab.fileURL != nil {
            tab.isDirty = true
        }
        revalidate(tab, delay: 0.3)
        dirtyBufferIDs.insert(tab.id)
        scheduleSave()
        scheduleAutoSave()
    }

    private var validationWork: [UUID: Task<Void, Never>] = [:]

    /// Проверка синтаксиса идёт в фоне, чтобы большие файлы не тормозили набор.
    func revalidate(_ tab: TabDocument, delay: TimeInterval = 0) {
        validationWork[tab.id]?.cancel()
        validationWork[tab.id] = Task { @MainActor [weak tab] in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            guard !Task.isCancelled, let tab else { return }
            let text = tab.content, format = tab.format
            let status = await Task.detached { FormatValidator.validate(text, format: format) }.value
            guard !Task.isCancelled, tab.validationStatus != status else { return }
            tab.validationStatus = status
        }
    }

    func markCursorChanged(for tab: TabDocument, range: NSRange) {
        guard tab.cursorLocation != range.location || tab.cursorLength != range.length else { return }
        tab.cursorLocation = range.location
        tab.cursorLength = range.length
        scheduleSave()
    }

    /// Уже запланированную запись не откладываем: при непрерывном наборе она всё равно случится.
    func scheduleSave() {
        guard !isRestoring, saveWorkItem == nil else { return }

        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.flushToDisk(sync: false)
            }
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + saveInterval, execute: work)
    }

    @discardableResult
    func saveAllImmediately() -> Bool {
        flushToDisk(sync: true)
    }

    /// Атомарная запись с принудительным сбросом на диск (F_FULLFSYNC), чтобы отключение питания не теряло данные.
    nonisolated static func atomicWriteWithFullSync(_ data: Data, to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        let tmp = dir.appendingPathComponent(".tmp-\(UUID().uuidString)")
        let tmpPath = tmp.path
        let fd = open(tmpPath, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        let writeError: NSError? = data.withUnsafeBytes { raw -> NSError? in
            guard let base = raw.baseAddress else { return nil }
            var offset = 0
            while offset < raw.count {
                let written = Darwin.write(fd, base.advanced(by: offset), raw.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    return NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
                offset += written
            }
            return nil
        }
        if let writeError {
            close(fd)
            unlink(tmpPath)
            throw writeError
        }
        if fcntl(fd, F_FULLFSYNC) != 0 {
            if fsync(fd) != 0 {
                let err = NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                close(fd)
                unlink(tmpPath)
                throw err
            }
        }
        if close(fd) != 0 {
            let err = NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            unlink(tmpPath)
            throw err
        }
        if rename(tmpPath, url.path) != 0 {
            let err = NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            unlink(tmpPath)
            throw err
        }
        let dirFD = open(dir.path, O_RDONLY)
        if dirFD >= 0 {
            fsync(dirFD)
            close(dirFD)
        }
    }

    @discardableResult
    private func flushToDisk(sync: Bool) -> Bool {
        saveWorkItem?.cancel()
        saveWorkItem = nil

        for tab in tabs where tab.syncContentFromEditor != nil {
            tab.syncContentFromEditor?()
            dirtyBufferIDs.insert(tab.id)
        }

        var manifest = SessionManifest(
            activeTabID: activeTabID,
            tabs: tabs.map { $0.toMetadata() },
            fontSize: fontSize,
            fontName: fontName,
            lineHeightMultiple: lineHeightMultiple,
            tabWidth: tabWidth,
            useSpacesForTab: useSpacesForTab,
            showInMenuBar: showInMenuBar,
            theme: theme,
            autoSave: autoSaveMode,
            recentlyClosed: recentlyClosed,
            recentFiles: recentFiles,
            wordWrap: wordWrap,
            lineNumbers: lineNumbers,
            showInvisibles: showInvisibles,
            trimTrailingWhitespaceOnSave: trimTrailingWhitespaceOnSave,
            showSaveStatus: showSaveStatus
        )

        manifest.language = language
        manifest.syntaxEnabled = syntaxEnabled
        manifest.openingMode = openingMode
        manifest.historyLimit = historyLimit
        let closedWrites = pendingClosedContent
        let closedRemoved = removedClosedIDs
        pendingClosedContent.removeAll()
        removedClosedIDs.removeAll()
        let closedDir = self.closedDirectory

        let ids = dirtyBufferIDs
        let removed = removedBufferIDs
        dirtyBufferIDs.removeAll()
        removedBufferIDs.removeAll()

        let buffers = tabs.filter { ids.contains($0.id) }.map { (bufferFileURL(for: $0.id), $0.content) }
        let obsolete = removed.map { bufferFileURL(for: $0) }
        let obsoleteClosed = closedRemoved.map { closedFileURL(for: $0) }
        let manifestURL = self.manifestURL
        let backupURL = self.backupURL
        let buffersDir = self.buffersDirectory

        let writeBlock: @Sendable () -> String? = { [manifest] in
            do {
                try FileManager.default.createDirectory(at: buffersDir, withIntermediateDirectories: true)
                for (url, content) in buffers {
                    try SessionManager.atomicWriteWithFullSync(Data(content.utf8), to: url)
                }
                if !closedWrites.isEmpty {
                    try FileManager.default.createDirectory(at: closedDir, withIntermediateDirectories: true)
                    for (id, content) in closedWrites {
                        try content.write(to: closedDir.appendingPathComponent("\(id.uuidString).txt"), atomically: true, encoding: .utf8)
                    }
                }
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let encoded = try encoder.encode(manifest)
                if let previous = try? Data(contentsOf: manifestURL) {
                    try SessionManager.atomicWriteWithFullSync(previous, to: backupURL)
                }
                try SessionManager.atomicWriteWithFullSync(encoded, to: manifestURL)
                // Буферы закрытых вкладок удаляем только после того, как манифест о них забыл.
                for url in obsolete + obsoleteClosed {
                    try? FileManager.default.removeItem(at: url)
                }
                return nil
            } catch {
                Log.error("session write failed error=\(Log.code(error))")
                return error.localizedDescription
            }
        }

        let finish: @MainActor (String?) -> Void = { [weak self] message in
            guard let self else { return }
            if message != nil {
                self.dirtyBufferIDs.formUnion(ids)
                self.removedBufferIDs.formUnion(removed)
                self.removedClosedIDs.formUnion(closedRemoved)
                for (id, content) in closedWrites where self.recentlyClosed.contains(where: { $0.id == id }) {
                    self.pendingClosedContent[id] = self.pendingClosedContent[id] ?? content
                }
            }
            if self.persistenceError != message {
                if message == nil { Log.info("session write recovered") }
                self.persistenceError = message
            }
        }

        if sync {
            let message = ioQueue.sync(execute: writeBlock)
            finish(message)
            return message == nil
        }
        ioQueue.async {
            let message = writeBlock()
            Task { @MainActor in finish(message) }
        }
        return true
    }

    /// Короткий случайный номер вкладки для журнала вместо названия.
    private func tag(_ tab: TabDocument) -> String { String(tab.id.uuidString.prefix(8)) }

    private func closedFileURL(for id: UUID) -> URL {
        closedDirectory.appendingPathComponent("\(id.uuidString).txt")
    }

    private func bufferFileURL(for id: UUID) -> URL {
        buffersDirectory.appendingPathComponent("\(id.uuidString).txt")
    }

    // MARK: - Tab Management

    func createNewTab(format: DocumentFormat = .plainText) {
        let untitledCount = tabs.filter { $0.fileURL == nil && TabDocument.isUntitled($0.title) }.count
        let base = TabDocument.untitledBase
        let title = untitledCount == 0 ? base : "\(base) \(untitledCount + 1)"
        let tab = TabDocument(title: title, format: format)
        tabs.append(tab)
        activeTabID = tab.id
        dirtyBufferIDs.insert(tab.id)
        scheduleSave()
    }

    enum CloseChoice { case save, discard, cancel }

    var confirmClose: (TabDocument) -> CloseChoice = { tab in
        let alert = NSAlert()
        alert.messageText = L10n.tr("Save “\(tab.title)” before closing?", "Сохранить «\(tab.title)» перед закрытием?")
        alert.informativeText = L10n.tr(
            "If you don’t save, the closed tab stays in Recently Closed (⇧⌘T) for a while.",
            "Если не сохранять, закрытая вкладка какое-то время останется в «Недавно закрытых» (⇧⌘T).")
        alert.addButton(withTitle: L10n.tr("Save", "Сохранить"))
        alert.addButton(withTitle: L10n.tr("Don’t Save", "Не сохранять"))
        alert.addButton(withTitle: L10n.tr("Cancel", "Отмена"))
        switch alert.runModal() {
        case .alertFirstButtonReturn:  return .save
        case .alertSecondButtonReturn: return .discard
        default:                       return .cancel
        }
    }

    var confirmOverwrite: (TabDocument) -> Bool = { tab in
        let alert = NSAlert()
        alert.messageText = L10n.tr("“\(tab.title)” changed on disk", "«\(tab.title)» изменён на диске")
        alert.informativeText = L10n.tr(
            "Another app changed or deleted the file. Overwrite it with your version?",
            "Другая программа изменила или удалила файл. Записать поверх вашу версию?")
        alert.addButton(withTitle: L10n.tr("Cancel", "Отмена"))
        alert.addButton(withTitle: L10n.tr("Overwrite", "Перезаписать"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    var confirmCloseWindow: () -> Bool = {
        let alert = NSAlert()
        alert.messageText = L10n.tr("Close the window?", "Закрыть окно?")
        alert.informativeText = L10n.tr(
            "You can reopen FastPad from the Dock or press ⌘T.",
            "Окно можно снова открыть из Dock или клавишами ⌘T.")
        alert.addButton(withTitle: L10n.tr("Close Window", "Закрыть окно"))
        alert.addButton(withTitle: L10n.tr("Cancel", "Отмена"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    var closeMainWindow: () -> Void = {
        (NSApp.keyWindow ?? NSApp.mainWindow)?.performClose(nil)
    }

    func closeTab(id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        if autoSaveMode != .off { autoSave(tab) }

        let isBlank = tab.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isLastEmptyDraft = tabs.count == 1 && tab.fileURL == nil && !tab.isDirty && isBlank
        if isLastEmptyDraft {
            let shouldClose = confirmCloseWindow()
            Log.info("close last empty tab=\(tag(tab)) closeWindow=\(shouldClose)")
            if shouldClose { closeMainWindow() }
            return
        }

        let isDraftWithText = tab.fileURL == nil && !isBlank
        if tab.isDirty || isDraftWithText {
            let choice = confirmClose(tab)
            Log.info("close confirm tab=\(tag(tab)) choice=\(choice)")
            switch choice {
            case .save:    guard save(tab) else { return }
            case .discard: break
            case .cancel:  return
            }
        }

        // Пока открыт диалог, список вкладок мог измениться.
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let removed = tabs.remove(at: index)
        Log.info("close tab=\(tag(removed)) left=\(tabs.count)")
        removed.undoManager.removeAllActions()
        removed.editorView = nil
        validationWork[id] = nil
        dirtyBufferIDs.remove(id)
        removedBufferIDs.insert(id)
        rememberClosed(removed)

        if tabs.isEmpty {
            let fresh = TabDocument(title: TabDocument.untitledBase)
            tabs = [fresh]
            dirtyBufferIDs.insert(fresh.id)
            activeTabID = fresh.id
        } else if activeTabID == id {
            activeTabID = tabs[min(index, tabs.count - 1)].id
        }
        scheduleSave()
    }

    /// Запоминает закрытую вкладку. Пустые черновики не запоминаем: возвращать нечего.
    private func rememberClosed(_ tab: TabDocument) {
        tab.syncContentFromEditor?()
        let isBlankDraft = tab.fileURL == nil && tab.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard !isBlankDraft else { return }
        recentlyClosed.append(tab.toMetadata())
        pendingClosedContent[tab.id] = tab.content
        removedClosedIDs.remove(tab.id)
        trimHistory()
    }

    private func trimHistory() {
        while recentlyClosed.count > historyLimit {
            let old = recentlyClosed.removeFirst()
            pendingClosedContent[old.id] = nil
            removedClosedIDs.insert(old.id)
        }
    }

    /// Возвращает закрытую вкладку; без аргумента последнюю.
    func reopenClosedTab(id: UUID? = nil) {
        guard let index = id.flatMap({ id in recentlyClosed.firstIndex { $0.id == id } }) ?? recentlyClosed.indices.last else { return }
        let meta = recentlyClosed.remove(at: index)
        let stored = pendingClosedContent.removeValue(forKey: meta.id)
            ?? (try? String(contentsOf: closedFileURL(for: meta.id), encoding: .utf8))
        removedClosedIDs.insert(meta.id)

        let storedDetection = stored.map { LineEnding.detect(in: $0) }
        var content = storedDetection?.normalized ?? ""
        var lineEnding = meta.lineEnding ?? storedDetection?.ending ?? .lf
        var isDirty = meta.isDirty
        var fileModifiedAt = meta.fileModifiedAt
        var encoding = meta.encoding ?? .utf8
        if let url = meta.fileURL, !isDirty {
            if let existing = tabs.first(where: { $0.fileURL == url }) {
                activeTabID = existing.id
                scheduleSave()
                return
            }
            if let (fresh, info) = TextFile.read(url) {
                let detected = LineEnding.detect(in: fresh)
                content = detected.normalized
                lineEnding = detected.ending
                encoding = info
                fileModifiedAt = modificationDate(of: url)
            } else {
                // Файл пропал: текст остался только у нас.
                isDirty = true
            }
        }
        let doc = TabDocument(
            title: meta.title,
            fileURL: meta.fileURL,
            format: meta.format,
            viewMode: meta.format.supportsPreview ? meta.viewMode : .editor,
            content: content,
            cursorLocation: min(meta.cursorLocation, content.utf16.count),
            cursorLength: 0,
            isDirty: isDirty
        )
        doc.fileModifiedAt = fileModifiedAt
        doc.encoding = encoding
        doc.lineEnding = lineEnding
        revalidate(doc)
        tabs.append(doc)
        dirtyBufferIDs.insert(doc.id)
        activeTabID = doc.id
        Log.info("reopen closed tab=\(tag(doc)) left=\(recentlyClosed.count)")
        scheduleSave()
    }

    func clearRecentlyClosed() {
        for meta in recentlyClosed { removedClosedIDs.insert(meta.id) }
        recentlyClosed.removeAll()
        pendingClosedContent.removeAll()
        scheduleSave()
    }

    /// Переключение по кругу: +1 вправо, -1 влево.
    func selectAdjacentTab(_ step: Int) {
        guard tabs.count > 1, let current = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        activeTabID = tabs[(current + step + tabs.count) % tabs.count].id
    }

    /// ⌘1…⌘8 открывают вкладку с этим номером, ⌘9 последнюю, как в браузерах.
    func selectTab(number: Int) {
        guard number >= 1, !tabs.isEmpty else { return }
        activeTabID = (number == 9 ? tabs.last! : tabs[min(number, tabs.count) - 1]).id
    }

    func moveTab(id: UUID, before targetID: UUID) {
        guard id != targetID,
              let from = tabs.firstIndex(where: { $0.id == id }),
              let to = tabs.firstIndex(where: { $0.id == targetID }) else { return }
        let tab = tabs.remove(at: from)
        tabs.insert(tab, at: to)
        scheduleSave()
    }

    func closeActiveTab() {
        guard let id = activeTabID else { return }
        closeTab(id: id)
    }

    func renameTab(id: UUID, newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let tab = tabs.first(where: { $0.id == id }) else { return }
        tab.title = trimmed
        scheduleSave()
    }

    func setFormat(_ format: DocumentFormat, for tab: TabDocument) {
        tab.format = format
        if !format.supportsPreview {
            tab.viewMode = .editor
        }
        revalidate(tab)
        objectWillChange.send()
        scheduleSave()
    }

    func setViewMode(_ mode: ViewMode, for tab: TabDocument) {
        tab.viewMode = mode
        objectWillChange.send()
        scheduleSave()
    }

    func setLineEnding(_ ending: LineEnding, for tab: TabDocument) {
        guard tab.lineEnding != ending else { return }
        tab.lineEnding = ending
        if tab.fileURL != nil { tab.isDirty = true }
        dirtyBufferIDs.insert(tab.id)
        objectWillChange.send()
        scheduleSave()
    }

    // MARK: - Font & Theme

    func increaseFontSize() { fontSize = min(fontSize + 1, 32) }
    func decreaseFontSize() { fontSize = max(fontSize - 1, 10) }
    func resetFontSize()    { fontSize = 13 }
    func cycleTheme()       { theme = theme.next() }

    func applyThemeAppearance() {
        NSApp?.appearance = theme.appearanceName.flatMap { NSAppearance(named: $0) }
    }

    // MARK: - Recent Files

    func recordRecentFile(_ url: URL) {
        let normalized = url.standardizedFileURL
        recentFiles.removeAll { $0.standardizedFileURL == normalized }
        recentFiles.insert(normalized, at: 0)
        if recentFiles.count > maxRecentFiles {
            recentFiles = Array(recentFiles.prefix(maxRecentFiles))
        }
        scheduleSave()
    }

    func clearRecentFiles() {
        recentFiles.removeAll()
        scheduleSave()
    }

    // MARK: - Open / Save / Drag & Drop

    func openFilePanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.showsHiddenFiles = true
        // TextFile.read validates the actual content, including extensionless files.
        panel.allowedContentTypes = []

        if panel.runModal() == .OK {
            openFiles(urls: panel.urls)
        }
    }

    func openFiles(urls: [URL]) {
        for url in urls {
            if let existing = tabs.first(where: { $0.fileURL == url }) {
                activeTabID = existing.id
                continue
            }

            guard let (rawContent, info) = TextFile.read(url) else {
                Log.warn("open failed, unreadable or binary")
                reportUnreadable(url)
                continue
            }
            let (content, lineEnding) = LineEnding.detect(in: rawContent)
            let format = DocumentFormat.detect(from: url)
            Log.info("open format=\(format.rawValue) encoding=\(info.displayName) bytes=\(content.utf8.count)")
            recordRecentFile(url)

            if tabs.count == 1,
               let only = tabs.first,
               only.fileURL == nil,
               only.content.isEmpty,
               TabDocument.isUntitled(only.title) {
                only.title = url.lastPathComponent
                only.fileURL = url
                only.format = format
                only.viewMode = format.supportsPreview ? openingMode : .editor
                only.content = content
                only.cursorLocation = 0
                only.cursorLength = 0
                only.isDirty = false
                only.fileModifiedAt = modificationDate(of: url)
                only.encoding = info
                only.lineEnding = lineEnding
                only.undoManager.removeAllActions()
                only.editorView = nil
                revalidate(only)
                dirtyBufferIDs.insert(only.id)
                activeTabID = only.id
            } else {
                let doc = TabDocument(
                    title: url.lastPathComponent,
                    fileURL: url,
                    format: format,
                    viewMode: format.supportsPreview ? openingMode : .editor,
                    content: content
                )
                doc.fileModifiedAt = modificationDate(of: url)
                doc.encoding = info
                doc.lineEnding = lineEnding
                revalidate(doc)
                tabs.append(doc)
                dirtyBufferIDs.insert(doc.id)
                activeTabID = doc.id
            }
        }
        scheduleSave()
    }

    var reportUnreadable: (URL) -> Void = { url in
        let alert = NSAlert()
        alert.messageText = L10n.tr("Can’t open “\(url.lastPathComponent)”", "Не удалось открыть «\(url.lastPathComponent)»")
        alert.informativeText = L10n.tr("The file can’t be read or isn’t text.", "Файл не читается или это не текст.")
        alert.runModal()
    }

    func reopen(_ tab: TabDocument, as encoding: String.Encoding) {
        guard let url = tab.fileURL, !tab.isDirty else { return }
        guard let (rawContent, info) = TextFile.read(url, as: encoding) else {
            NSSound.beep()
            return
        }
        let (content, ending) = LineEnding.detect(in: rawContent)
        tab.encoding = info
        tab.lineEnding = ending
        tab.content = content
        tab.fileModifiedAt = modificationDate(of: url)
        revalidate(tab)
        dirtyBufferIDs.insert(tab.id)
        objectWillChange.send()
        scheduleSave()
    }

    var confirmConvertToUTF8: (TabDocument) -> Bool = { tab in
        let alert = NSAlert()
        alert.messageText = L10n.tr("Some characters don’t fit in \(tab.encoding.displayName)", "Часть символов не влезает в \(tab.encoding.displayName)")
        alert.informativeText = L10n.tr("Save “\(tab.title)” as UTF-8?", "Сохранить «\(tab.title)» в UTF-8?")
        alert.addButton(withTitle: L10n.tr("Save as UTF-8", "Сохранить в UTF-8"))
        alert.addButton(withTitle: L10n.tr("Cancel", "Отмена"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    func saveActiveTab() {
        guard let tab = activeTab else { return }
        save(tab)
    }

    func saveActiveTabAs() {
        guard let tab = activeTab else { return }
        saveAs(tab)
    }

    private struct UnrepresentableText: Error {}

    /// Обрезает пробелы и табуляции в конце каждой строки.
    static func trimTrailingWhitespace(_ text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        var out: [Substring] = []
        out.reserveCapacity(lines.count)
        for var line in lines {
            while let last = line.last, last == " " || last == "\t" {
                line = line.dropLast()
            }
            out.append(line)
        }
        return out.joined(separator: "\n")
    }

    private func write(_ tab: TabDocument, to url: URL) throws {
        tab.syncContentFromEditor?()
        let trimmed = trimTrailingWhitespaceOnSave
            ? Self.trimTrailingWhitespace(tab.content)
            : tab.content
        let text = tab.lineEnding.apply(to: trimmed)
        guard let data = TextFile.encode(text, as: tab.encoding) else { throw UnrepresentableText() }
        // Пишем по цели симлинка, иначе атомарная запись заменит ссылку обычным файлом.
        try SessionManager.atomicWriteWithFullSync(data, to: url.resolvingSymlinksInPath())
        if trimmed != tab.content {
            tab.content = trimmed
            tab.cursorLocation = min(tab.cursorLocation, (trimmed as NSString).length)
            tab.cursorLength = 0
            dirtyBufferIDs.insert(tab.id)
        }
        tab.fileModifiedAt = modificationDate(of: url)
        tab.isDirty = false
        tab.saveStatus = .saved(Date())
        scheduleSave()
    }

    @discardableResult
    func save(_ tab: TabDocument) -> Bool {
        guard let url = tab.fileURL else { return saveAs(tab) }
        if changedOnDisk(tab) {
            let overwrite = confirmOverwrite(tab)
            Log.warn("save conflict tab=\(tag(tab)) overwrite=\(overwrite)")
            if !overwrite { return false }
        }
        do {
            try write(tab, to: url)
            Log.info("save tab=\(tag(tab))")
            return true
        } catch is UnrepresentableText {
            guard confirmConvertToUTF8(tab) else { return false }
            tab.encoding = .utf8
            return save(tab)
        } catch {
            tab.saveStatus = .failed(error.localizedDescription)
            Log.error("save failed tab=\(tag(tab)) error=\(Log.code(error))")
            return saveAs(tab)
        }
    }

    @discardableResult
    private func saveAs(_ tab: TabDocument) -> Bool {
        let panel = NSSavePanel()
        let choices = DocumentFormat.saveChoices(current: tab.format)
        panel.nameFieldStringValue = tab.title.contains(".") ? tab.title : "\(tab.title).\(tab.format.fileExtension)"
        panel.canCreateDirectories = true

        let picker = SaveFormatPicker(panel: panel, choices: choices, selected: tab.format)
        panel.accessoryView = picker.view

        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return saveAs(tab, to: url, selected: picker.selected)
    }

    var confirmSaveAsReplacement: (URL) -> Bool = { url in
        let alert = NSAlert()
        alert.messageText = L10n.tr("Replace “\(url.lastPathComponent)”?", "Заменить «\(url.lastPathComponent)»?")
        alert.addButton(withTitle: L10n.tr("Cancel", "Отмена"))
        alert.addButton(withTitle: L10n.tr("Replace", "Заменить"))
        return alert.runModal() == .alertSecondButtonReturn
    }

    @discardableResult
    func saveAs(_ tab: TabDocument, to chosen: URL, selected: DocumentFormat) -> Bool {
        let (url, format) = DocumentFormat.resolveSave(url: chosen, selected: selected)
        // The panel only confirmed replacement at the exact path it returned.
        if url != chosen, FileManager.default.fileExists(atPath: url.path),
           !confirmSaveAsReplacement(url) { return false }
        tab.syncContentFromEditor?()
        let originalEncoding = tab.encoding
        if TextFile.encode(tab.content, as: tab.encoding) == nil {
            guard confirmConvertToUTF8(tab) else { return false }
            tab.encoding = .utf8
        }
        do {
            try write(tab, to: url)
            tab.fileURL = url
            tab.fileModifiedAt = modificationDate(of: url)
            tab.title = url.lastPathComponent
            recordRecentFile(url)
            dirtyBufferIDs.insert(tab.id)
            setFormat(format, for: tab)
            return true
        } catch {
            tab.encoding = originalEncoding
            Log.error("save as failed tab=\(tag(tab)) error=\(Log.code(error))")
            NSSound.beep()
            return false
        }
    }

    // MARK: - JSON Actions

    func formatActiveJSON(minify: Bool) {
        guard let tab = activeTab, tab.format == .json else { return }
        do {
            let formatted = minify
                ? try JSONFormatter.minify(tab.content)
                : try JSONFormatter.prettyPrint(tab.content)
            tab.content = formatted
            tab.cursorLocation = min(tab.cursorLocation, formatted.utf16.count)
            tab.cursorLength = 0
            markContentChanged(for: tab)
        } catch {
            revalidate(tab)
            NSSound.beep()
        }
    }
}

/// Выпадающий список форматов в панели сохранения; выбор сразу меняет расширение в имени.
@MainActor
final class SaveFormatPicker: NSObject {
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 36))
    private let popup = NSPopUpButton(frame: NSRect(x: 90, y: 6, width: 200, height: 24), pullsDown: false)
    private let choices: [DocumentFormat]
    private weak var panel: NSSavePanel?

    var selected: DocumentFormat { choices[max(0, popup.indexOfSelectedItem)] }

    init(panel: NSSavePanel, choices: [DocumentFormat], selected: DocumentFormat) {
        self.panel = panel
        self.choices = choices
        super.init()
        let label = NSTextField(labelWithString: L10n.tr("Format:", "Формат:"))
        label.frame = NSRect(x: 10, y: 9, width: 76, height: 18)
        label.alignment = .right
        popup.addItems(withTitles: choices.map { "\($0.displayName) (.\($0.fileExtension))" })
        popup.selectItem(at: choices.firstIndex(of: selected) ?? 0)
        popup.target = self
        popup.action = #selector(changed)
        view.addSubview(label)
        view.addSubview(popup)
    }

    @objc private func changed() {
        guard let panel else { return }
        panel.nameFieldStringValue = selected.applyingExtension(to: panel.nameFieldStringValue)
    }
}
