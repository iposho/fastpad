import Foundation
import SwiftUI
import AppKit

enum DocumentFormat: String, Codable, CaseIterable, Identifiable {
    case plainText = "txt"
    case markdown = "md"
    case json = "json"
    case yaml = "yaml"
    case log = "log"
    case shell = "sh"
    case swift = "swift"
    case javascript = "js"
    case sql = "sql"
    case csv = "csv"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .plainText: return L10n.tr("Plain Text", "Простой текст")
        case .markdown:  return "Markdown"
        case .json:      return "JSON"
        case .yaml:      return "YAML"
        case .log:       return "Log"
        case .shell: return "Shell"
        case .swift: return "Swift"
        case .javascript: return "JavaScript"
        case .sql: return "SQL"
        case .csv:       return "CSV"
        }
    }

    var fileExtension: String { rawValue }

    var supportsPreview: Bool {
        self == .markdown || self == .csv
    }

    /// Форматы в списке «Сохранить как»: Markdown, Plain Text, Log, плюс формат вкладки, если он отличается.
    static func saveChoices(current: DocumentFormat) -> [DocumentFormat] {
        var list: [DocumentFormat] = [.markdown, .plainText, .log]
        if !list.contains(current) { list.append(current) }
        return list
    }

    /// Меняет известное расширение на расширение формата. Чужое расширение не трогает, а дописывает.
    func applyingExtension(to name: String) -> String {
        let ext = (name as NSString).pathExtension
        if ext.isEmpty { return name.hasSuffix(".") ? name + fileExtension : "\(name).\(fileExtension)" }
        guard Self.format(forExtension: ext) != nil else { return "\(name).\(fileExtension)" }
        return ((name as NSString).deletingPathExtension) + "." + fileExtension
    }

    /// Итог диалога: расширение, набранное вручную, главнее списка; без расширения берётся выбранный формат.
    static func resolveSave(url: URL, selected: DocumentFormat) -> (url: URL, format: DocumentFormat) {
        let ext = url.pathExtension.lowercased()
        if ext.isEmpty {
            let name = selected.applyingExtension(to: url.lastPathComponent)
            return (url.deletingLastPathComponent().appendingPathComponent(name), selected)
        }
        return (url, format(forExtension: ext) ?? selected)
    }

    static func detect(from url: URL) -> DocumentFormat {
        format(forExtension: url.pathExtension) ?? .plainText
    }

    private static func format(forExtension ext: String) -> DocumentFormat? {
        switch ext.lowercased() {
        case "txt", "text": return .plainText
        case "md", "markdown", "mdown": return .markdown
        case "json", "geojson":         return .json
        case "yml", "yaml":             return .yaml
        case "log":                     return .log
        case "sh", "bash", "zsh", "ksh": return .shell
        case "swift": return .swift
        case "js", "mjs", "cjs", "jsx": return .javascript
        case "sql": return .sql
        case "csv", "tsv":              return .csv
        default:                        return nil
        }
    }
}

enum ViewMode: String, Codable, CaseIterable, Identifiable {
    case editor
    case split
    case preview

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .editor:  return L10n.tr("Editor", "Редактор")
        case .split:   return L10n.tr("Split", "Рядом")
        case .preview: return L10n.tr("Preview", "Просмотр")
        }
    }

    var iconName: String {
        switch self {
        case .editor:  return "doc.plaintext"
        case .split:   return "rectangle.split.2x1"
        case .preview: return "eye"
        }
    }
}

enum AppTheme: String, Codable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return L10n.tr("System", "Системная")
        case .light:  return L10n.tr("Light", "Светлая")
        case .dark:   return L10n.tr("Dark", "Тёмная")
        }
    }

    var iconName: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light:  return "sun.max"
        case .dark:   return "moon"
        }
    }

    var appearanceName: NSAppearance.Name? {
        switch self {
        case .system: return nil
        case .light:  return .aqua
        case .dark:   return .darkAqua
        }
    }

    func next() -> AppTheme {
        switch self {
        case .system: return .light
        case .light:  return .dark
        case .dark:   return .system
        }
    }
}

enum LineEnding: String, Codable, CaseIterable, Identifiable {
    case lf = "LF"
    case crlf = "CRLF"

    var id: String { rawValue }
    var displayName: String { rawValue }

    /// Разбивает текст файла на строки и запоминает, какие в нём были концы строк.
    static func detect(in text: String) -> (normalized: String, ending: LineEnding) {
        let hasCR = text.utf8.withContiguousStorageIfAvailable { buffer -> Bool in
            var index = 0
            while index < buffer.count {
                if buffer[index] == 0x0D { return true }
                index += 1
            }
            return false
        } ?? text.utf8.contains(0x0D)
        guard hasCR, text.contains("\r\n") else { return (text, .lf) }
        return (text.replacingOccurrences(of: "\r\n", with: "\n"), .crlf)
    }

    func apply(to text: String) -> String {
        let normalized = text.contains("\r\n") ? text.replacingOccurrences(of: "\r\n", with: "\n") : text
        return self == .crlf ? normalized.replacingOccurrences(of: "\n", with: "\r\n") : normalized
    }
}

enum SaveStatus: Equatable {
    case none
    case saving
    case saved(Date)
    case failed(String)
}

enum ValidationStatus: Equatable {
    case none
    case valid(String)
    case invalid(message: String, line: Int?)
}

enum AutoSaveMode: String, Codable, CaseIterable, Identifiable {
    case off
    case onFocusLost
    case afterDelay

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .off:         return L10n.tr("Off", "Выключено")
        case .onFocusLost: return L10n.tr("On tab or app switch", "При переключении вкладки или программы")
        case .afterDelay:  return L10n.tr("One second after typing", "Через секунду после ввода")
        }
    }
}

struct TabMetadata: Codable, Identifiable {
    let id: UUID
    var title: String
    var fileURL: URL?
    var format: DocumentFormat
    var viewMode: ViewMode
    var cursorLocation: Int
    var cursorLength: Int
    var isDirty: Bool
    var updatedAt: Date
    var fileModifiedAt: Date?
    var encoding: TextEncodingInfo?
    var lineEnding: LineEnding?
}

struct SessionManifest: Codable {
    var version: Int = 1
    var activeTabID: UUID?
    var tabs: [TabMetadata]
    var fontSize: CGFloat
    var fontName: String = ""
    var lineHeightMultiple: CGFloat = 1.2
    var tabWidth: Int = 4
    var useSpacesForTab: Bool = true
    var showInMenuBar: Bool = false
    var theme: AppTheme
    var autoSave: AutoSaveMode = .off
    var language: String = "system"
    var syntaxEnabled: Bool = true
    var openingMode: ViewMode = .editor
    var historyLimit: Int = 20
    var recentlyClosed: [TabMetadata] = []
    var recentFiles: [URL] = []
    var wordWrap: Bool = true
    var lineNumbers: Bool = true
    var showInvisibles: Bool = false
    var trimTrailingWhitespaceOnSave: Bool = false
    var showSaveStatus: Bool = true

    init(
        version: Int = 1,
        activeTabID: UUID? = nil,
        tabs: [TabMetadata],
        fontSize: CGFloat,
        fontName: String = "",
        lineHeightMultiple: CGFloat = 1.2,
        tabWidth: Int = 4,
        useSpacesForTab: Bool = true,
        showInMenuBar: Bool = false,
        theme: AppTheme,
        autoSave: AutoSaveMode = .off,
        recentlyClosed: [TabMetadata] = [],
        recentFiles: [URL] = [],
        wordWrap: Bool = true,
        lineNumbers: Bool = true,
        showInvisibles: Bool = false,
        trimTrailingWhitespaceOnSave: Bool = false,
        showSaveStatus: Bool = true
    ) {
        self.version = version
        self.activeTabID = activeTabID
        self.tabs = tabs
        self.fontSize = fontSize
        self.fontName = fontName
        self.lineHeightMultiple = lineHeightMultiple
        self.tabWidth = tabWidth
        self.useSpacesForTab = useSpacesForTab
        self.showInMenuBar = showInMenuBar
        self.theme = theme
        self.autoSave = autoSave
        self.recentlyClosed = recentlyClosed
        self.recentFiles = recentFiles
        self.wordWrap = wordWrap
        self.lineNumbers = lineNumbers
        self.showInvisibles = showInvisibles
        self.trimTrailingWhitespaceOnSave = trimTrailingWhitespaceOnSave
        self.showSaveStatus = showSaveStatus
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        activeTabID = try container.decodeIfPresent(UUID.self, forKey: .activeTabID)
        tabs = try container.decodeIfPresent([TabMetadata].self, forKey: .tabs) ?? []
        fontSize = try container.decodeIfPresent(CGFloat.self, forKey: .fontSize) ?? 13
        fontName = try container.decodeIfPresent(String.self, forKey: .fontName) ?? ""
        lineHeightMultiple = try container.decodeIfPresent(CGFloat.self, forKey: .lineHeightMultiple) ?? 1.2
        tabWidth = try container.decodeIfPresent(Int.self, forKey: .tabWidth) ?? 4
        useSpacesForTab = try container.decodeIfPresent(Bool.self, forKey: .useSpacesForTab) ?? true
        showInMenuBar = try container.decodeIfPresent(Bool.self, forKey: .showInMenuBar) ?? false
        theme = try container.decodeIfPresent(AppTheme.self, forKey: .theme) ?? .system
        autoSave = try container.decodeIfPresent(AutoSaveMode.self, forKey: .autoSave) ?? .off
        language = try container.decodeIfPresent(String.self, forKey: .language) ?? "system"
        syntaxEnabled = try container.decodeIfPresent(Bool.self, forKey: .syntaxEnabled) ?? true
        openingMode = try container.decodeIfPresent(ViewMode.self, forKey: .openingMode) ?? .editor
        historyLimit = try container.decodeIfPresent(Int.self, forKey: .historyLimit) ?? 20
        recentlyClosed = try container.decodeIfPresent([TabMetadata].self, forKey: .recentlyClosed) ?? []
        recentFiles = try container.decodeIfPresent([URL].self, forKey: .recentFiles) ?? []
        wordWrap = try container.decodeIfPresent(Bool.self, forKey: .wordWrap) ?? true
        lineNumbers = try container.decodeIfPresent(Bool.self, forKey: .lineNumbers) ?? true
        showInvisibles = try container.decodeIfPresent(Bool.self, forKey: .showInvisibles) ?? false
        trimTrailingWhitespaceOnSave = try container.decodeIfPresent(Bool.self, forKey: .trimTrailingWhitespaceOnSave) ?? false
        showSaveStatus = try container.decodeIfPresent(Bool.self, forKey: .showSaveStatus) ?? true
    }
}

enum EditorFont {
    static func resolve(name: String, size: CGFloat) -> NSFont {
        if !name.isEmpty, let custom = NSFont(name: name, size: size) {
            return custom
        }
        return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    static func displayName(for fontName: String) -> String {
        if fontName.isEmpty { return L10n.tr("System Mono (SF Mono)", "Системный моно (SF Mono)") }
        return fontName
    }

    static let availableMonospacedFonts: [String] = {
        let preferred = ["Menlo", "Monaco", "SF Mono", "Courier New", "PT Mono", "JetBrains Mono", "Fira Code", "Source Code Pro"]
        let manager = NSFontManager.shared
        let families = manager.availableFontFamilies
        var result: [String] = []
        for name in preferred where families.contains(name) {
            result.append(name)
        }
        for family in families.sorted() {
            guard !result.contains(family),
                  let font = manager.font(withFamily: family, traits: .fixedPitchFontMask, weight: 5, size: 13),
                  font.familyName == family else { continue }
            result.append(family)
        }
        return result
    }()
}

@MainActor
final class TabDocument: ObservableObject, Identifiable {
    let id: UUID
    @Published var title: String
    @Published var fileURL: URL?
    @Published var format: DocumentFormat
    @Published var viewMode: ViewMode
    @Published var content: String {
        didSet { cachedCounts = nil; cachedCursorPosition = nil; revision += 1 }
    }
    @Published var cursorLocation: Int
    @Published var cursorLength: Int
    @Published var isDirty: Bool
    @Published var validationStatus: ValidationStatus = .none
    @Published var saveStatus: SaveStatus = .none
    @Published var updatedAt: Date
    /// Дата изменения файла на диске на момент последнего чтения или записи.
    var fileModifiedAt: Date?
    var encoding: TextEncodingInfo = .utf8
    var lineEnding: LineEnding = .lf
    /// Растёт при каждом изменении текста: так редактор узнаёт о переменах, не сравнивая мегабайты.
    private(set) var revision = 0
    /// У каждой вкладки свои редактор и история отмены.
    let undoManager = UndoManager()
    var editorView: NSScrollView?
    /// Сбрасывает отложенную синхронизацию из NSTextView (для больших файлов).
    var syncContentFromEditor: (() -> Void)?
    private var cachedCounts: (lines: Int, characters: Int)?
    private var cachedCursorPosition: (revision: Int, location: Int, line: Int, column: Int)?

    init(
        id: UUID = UUID(),
        title: String = TabDocument.untitledBase,
        fileURL: URL? = nil,
        format: DocumentFormat = .plainText,
        viewMode: ViewMode = .editor,
        content: String = "",
        cursorLocation: Int = 0,
        cursorLength: Int = 0,
        isDirty: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.fileURL = fileURL
        self.format = format
        self.viewMode = viewMode
        self.content = content
        self.cursorLocation = cursorLocation
        self.cursorLength = cursorLength
        self.isDirty = isDirty
        self.updatedAt = updatedAt
    }

    /// Название нового черновика. Сохранённые сессии могут хранить «Untitled», поэтому узнаём оба.
    nonisolated static var untitledBase: String { L10n.tr("Untitled", "Без имени") }
    nonisolated static func isUntitled(_ title: String) -> Bool {
        title.hasPrefix("Untitled") || title.hasPrefix("Без имени")
    }

    private var counts: (lines: Int, characters: Int) {
        if let cachedCounts { return cachedCounts }
        var lines = 1
        var scalars = 0
        content.utf8.withContiguousStorageIfAvailable { buffer in
            var index = 0
            while index < buffer.count {
                let byte = buffer[index]
                if byte == 0x0A { lines += 1 }
                if byte & 0xC0 != 0x80 { scalars += 1 }
                index += 1
            }
        }
        if lines == 1 && scalars == 0 && !content.utf8.isEmpty {
            for byte in content.utf8 {
                if byte == 0x0A { lines += 1 }
                if byte & 0xC0 != 0x80 { scalars += 1 }
            }
        }
        // Точный подсчёт графем на мегабайтах слишком дорог.
        let characters = content.utf8.count > 500_000 ? scalars : content.count
        cachedCounts = (lines, characters)
        return (lines, characters)
    }

    var lineCount: Int { counts.lines }

    var characterCount: Int { counts.characters }

    var cursorLineAndColumn: (line: Int, column: Int) {
        let location = max(0, cursorLocation)
        if let cached = cachedCursorPosition,
           cached.revision == revision,
           cached.location == location {
            return (cached.line, cached.column)
        }
        let result: (line: Int, column: Int)
        if let textView = editorView?.documentView as? FastPadTextView,
           textView.syncedRevision == revision {
            result = textView.lineAndColumn(for: location)
        } else {
            let utf16 = content.utf16
            var line = 1
            var column = 1
            for unit in utf16.prefix(location) {
                if unit == 0x0A {
                    line += 1
                    column = 1
                } else if !(0xDC00...0xDFFF).contains(unit) {
                    column += 1
                }
            }
            result = (line, column)
        }
        cachedCursorPosition = (revision: revision, location: location, line: result.line, column: result.column)
        return result
    }

    func toMetadata() -> TabMetadata {
        TabMetadata(
            id: id,
            title: title,
            fileURL: fileURL,
            format: format,
            viewMode: viewMode,
            cursorLocation: cursorLocation,
            cursorLength: cursorLength,
            isDirty: isDirty,
            updatedAt: updatedAt,
            fileModifiedAt: fileModifiedAt,
            encoding: encoding,
            lineEnding: lineEnding
        )
    }
}
