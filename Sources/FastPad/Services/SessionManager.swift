import Foundation
import AppKit
import UniformTypeIdentifiers

@MainActor
final class SessionManager: ObservableObject {
    static let shared = SessionManager()

    @Published var tabs: [TabDocument] = []
    @Published var activeTabID: UUID? {
        didSet { scheduleSave() }
    }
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

    var activeTab: TabDocument? {
        tabs.first(where: { $0.id == activeTabID })
    }

    private let ioQueue = DispatchQueue(label: "com.fastpad.session.io", qos: .utility)
    private let debounceInterval: TimeInterval = 0.4
    private var saveWorkItem: DispatchWorkItem?
    private var dirtyBufferIDs = Set<UUID>()
    private var isRestoring = false

    private let sessionDirectory: URL
    private let buffersDirectory: URL
    private let manifestURL: URL

    private init() {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let bundleID = Bundle.main.bundleIdentifier ?? "com.local.FastPad"
        self.sessionDirectory = appSupport.appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent("Session", isDirectory: true)
        self.buffersDirectory = sessionDirectory.appendingPathComponent("buffers", isDirectory: true)
        self.manifestURL = sessionDirectory.appendingPathComponent("manifest.json")

        try? fm.createDirectory(at: buffersDirectory, withIntermediateDirectories: true)
        restoreSession()
    }

    // MARK: - Hot Exit Restoration

    private func restoreSession() {
        isRestoring = true
        defer { isRestoring = false }

        guard
            let data = try? Data(contentsOf: manifestURL),
            let manifest = try? JSONDecoder().decode(SessionManifest.self, from: data),
            !manifest.tabs.isEmpty
        else {
            createInitialTab()
            return
        }

        self.fontSize = min(max(manifest.fontSize, 10), 32)
        self.fontName = manifest.fontName
        self.lineHeightMultiple = min(max(manifest.lineHeightMultiple, 1.0), 2.0)
        self.tabWidth = [2, 4, 8].contains(manifest.tabWidth) ? manifest.tabWidth : 4
        self.useSpacesForTab = manifest.useSpacesForTab
        self.showInMenuBar = manifest.showInMenuBar
        self.theme = manifest.theme
        applyThemeAppearance()

        var restoredTabs: [TabDocument] = []
        for meta in manifest.tabs {
            let bufferURL = bufferFileURL(for: meta.id)
            let savedContent = (try? String(contentsOf: bufferURL, encoding: .utf8)) ?? ""
            let doc = TabDocument(
                id: meta.id,
                title: meta.title,
                fileURL: meta.fileURL,
                format: meta.format,
                viewMode: meta.format.supportsPreview ? meta.viewMode : .editor,
                content: savedContent,
                cursorLocation: meta.cursorLocation,
                cursorLength: meta.cursorLength,
                isDirty: meta.isDirty,
                updatedAt: meta.updatedAt
            )
            doc.validationStatus = FormatValidator.validate(doc.content, format: doc.format)
            restoredTabs.append(doc)
        }

        self.tabs = restoredTabs
        if let activeID = manifest.activeTabID, restoredTabs.contains(where: { $0.id == activeID }) {
            self.activeTabID = activeID
        } else {
            self.activeTabID = restoredTabs.first?.id
        }
    }

    private func createInitialTab() {
        let doc = TabDocument(title: "Untitled")
        tabs = [doc]
        activeTabID = doc.id
        dirtyBufferIDs.insert(doc.id)
        saveAllImmediately()
    }

    // MARK: - Debounced & Immediate Hot Exit Persistence

    func markContentChanged(for tab: TabDocument) {
        tab.updatedAt = Date()
        if tab.fileURL != nil {
            tab.isDirty = true
        }
        tab.validationStatus = FormatValidator.validate(tab.content, format: tab.format)
        dirtyBufferIDs.insert(tab.id)
        scheduleSave()
    }

    func markCursorChanged(for tab: TabDocument, range: NSRange) {
        guard tab.cursorLocation != range.location || tab.cursorLength != range.length else { return }
        tab.cursorLocation = range.location
        tab.cursorLength = range.length
        scheduleSave()
    }

    func scheduleSave() {
        guard !isRestoring else { return }
        saveWorkItem?.cancel()

        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.flushToDisk(sync: false)
            }
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + debounceInterval, execute: work)
    }

    func saveAllImmediately() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        flushToDisk(sync: true)
    }

    private func flushToDisk(sync: Bool) {
        let manifest = SessionManifest(
            activeTabID: activeTabID,
            tabs: tabs.map { $0.toMetadata() },
            fontSize: fontSize,
            fontName: fontName,
            lineHeightMultiple: lineHeightMultiple,
            tabWidth: tabWidth,
            useSpacesForTab: useSpacesForTab,
            showInMenuBar: showInMenuBar,
            theme: theme
        )

        var buffersToWrite: [(URL, String)] = []
        for id in dirtyBufferIDs {
            if let tab = tabs.first(where: { $0.id == id }) {
                buffersToWrite.append((bufferFileURL(for: id), tab.content))
            }
        }
        dirtyBufferIDs.removeAll()

        let manifestURL = self.manifestURL
        let buffersDir = self.buffersDirectory

        let writeBlock: @Sendable () -> Void = {
            let fm = FileManager.default
            try? fm.createDirectory(at: buffersDir, withIntermediateDirectories: true)

            for (url, content) in buffersToWrite {
                try? content.write(to: url, atomically: true, encoding: .utf8)
            }

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let encoded = try? encoder.encode(manifest) {
                try? encoded.write(to: manifestURL, options: .atomic)
            }
        }

        if sync {
            ioQueue.sync(execute: writeBlock)
        } else {
            ioQueue.async(execute: writeBlock)
        }
    }

    private func bufferFileURL(for id: UUID) -> URL {
        buffersDirectory.appendingPathComponent("\(id.uuidString).txt")
    }

    // MARK: - Tab Management

    func createNewTab(format: DocumentFormat = .plainText) {
        let untitledCount = tabs.filter { $0.fileURL == nil && $0.title.hasPrefix("Untitled") }.count
        let title = untitledCount == 0 ? "Untitled" : "Untitled \(untitledCount + 1)"
        let tab = TabDocument(title: title, format: format)
        tabs.append(tab)
        activeTabID = tab.id
        dirtyBufferIDs.insert(tab.id)
        scheduleSave()
    }

    func closeTab(id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }

        if tabs.count == 1 {
            let tab = tabs[0]
            tab.title = "Untitled"
            tab.fileURL = nil
            tab.format = .plainText
            tab.viewMode = .editor
            tab.content = ""
            tab.cursorLocation = 0
            tab.cursorLength = 0
            tab.isDirty = false
            tab.validationStatus = .none
            dirtyBufferIDs.insert(tab.id)
            scheduleSave()
            return
        }

        let removed = tabs.remove(at: index)
        dirtyBufferIDs.remove(removed.id)
        let bufferURL = bufferFileURL(for: removed.id)
        ioQueue.async {
            try? FileManager.default.removeItem(at: bufferURL)
        }

        if activeTabID == id {
            let nextIndex = min(index, tabs.count - 1)
            activeTabID = tabs[nextIndex].id
        }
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
        tab.validationStatus = FormatValidator.validate(tab.content, format: format)
        objectWillChange.send()
        scheduleSave()
    }

    func setViewMode(_ mode: ViewMode, for tab: TabDocument) {
        tab.viewMode = mode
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

    // MARK: - Open / Save / Drag & Drop

    func openFilePanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.plainText, .json, .yaml, .commaSeparatedText, .log, .data]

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

            guard let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let format = DocumentFormat.detect(from: url)

            if tabs.count == 1,
               let only = tabs.first,
               only.fileURL == nil,
               only.content.isEmpty,
               only.title.hasPrefix("Untitled") {
                only.title = url.lastPathComponent
                only.fileURL = url
                only.format = format
                only.viewMode = .editor
                only.content = content
                only.cursorLocation = 0
                only.cursorLength = 0
                only.isDirty = false
                only.validationStatus = FormatValidator.validate(content, format: format)
                dirtyBufferIDs.insert(only.id)
                activeTabID = only.id
            } else {
                let doc = TabDocument(
                    title: url.lastPathComponent,
                    fileURL: url,
                    format: format,
                    content: content
                )
                doc.validationStatus = FormatValidator.validate(content, format: format)
                tabs.append(doc)
                dirtyBufferIDs.insert(doc.id)
                activeTabID = doc.id
            }
        }
        scheduleSave()
    }

    func saveActiveTab() {
        guard let tab = activeTab else { return }
        if let url = tab.fileURL {
            do {
                try tab.content.write(to: url, atomically: true, encoding: .utf8)
                tab.isDirty = false
                scheduleSave()
            } catch {
                saveActiveTabAs()
            }
        } else {
            saveActiveTabAs()
        }
    }

    func saveActiveTabAs() {
        guard let tab = activeTab else { return }
        let panel = NSSavePanel()
        let baseName = tab.title.contains(".") ? tab.title : "\(tab.title).\(tab.format.fileExtension)"
        panel.nameFieldStringValue = baseName
        panel.canCreateDirectories = true

        if panel.runModal() == .OK, let url = panel.url {
            do {
                try tab.content.write(to: url, atomically: true, encoding: .utf8)
                tab.fileURL = url
                tab.title = url.lastPathComponent
                tab.format = DocumentFormat.detect(from: url)
                tab.isDirty = false
                tab.validationStatus = FormatValidator.validate(tab.content, format: tab.format)
                dirtyBufferIDs.insert(tab.id)
                scheduleSave()
            } catch {
                NSSound.beep()
            }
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
            tab.validationStatus = JSONFormatter.validate(tab.content)
            NSSound.beep()
        }
    }
}
