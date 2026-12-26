import Foundation
import SwiftUI
import AppKit

enum DocumentFormat: String, Codable, CaseIterable, Identifiable {
    case plainText = "txt"
    case markdown = "md"
    case json = "json"
    case yaml = "yaml"
    case log = "log"
    case csv = "csv"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .plainText: return "Plain Text"
        case .markdown:  return "Markdown"
        case .json:      return "JSON"
        case .yaml:      return "YAML"
        case .log:       return "Log"
        case .csv:       return "CSV"
        }
    }

    var fileExtension: String { rawValue }

    var supportsPreview: Bool {
        self == .markdown || self == .csv
    }

    static func detect(from url: URL) -> DocumentFormat {
        switch url.pathExtension.lowercased() {
        case "md", "markdown", "mdown": return .markdown
        case "json", "geojson":         return .json
        case "yml", "yaml":             return .yaml
        case "log":                     return .log
        case "csv", "tsv":              return .csv
        default:                        return .plainText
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
        case .editor:  return "Editor"
        case .split:   return "Split"
        case .preview: return "Preview"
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
        case .system: return "System"
        case .light:  return "Light"
        case .dark:   return "Dark"
        }
    }

    var iconName: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light:  return "sun.max"
        case .dark:   return "moon"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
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

enum ValidationStatus: Equatable {
    case none
    case valid(String)
    case invalid(message: String, line: Int?)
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
        theme: AppTheme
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
        if fontName.isEmpty { return "System Mono (SF Mono)" }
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
    @Published var content: String
    @Published var cursorLocation: Int
    @Published var cursorLength: Int
    @Published var isDirty: Bool
    @Published var validationStatus: ValidationStatus = .none
    @Published var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String = "Untitled",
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

    var lineCount: Int {
        guard !content.isEmpty else { return 1 }
        var count = 1
        for scalar in content.unicodeScalars where scalar == "\n" {
            count += 1
        }
        return count
    }

    var characterCount: Int {
        content.count
    }

    var cursorLineAndColumn: (line: Int, column: Int) {
        let utf16 = content.utf16
        let clampedOffset = min(max(0, cursorLocation), utf16.count)
        let targetIndex = utf16.index(utf16.startIndex, offsetBy: clampedOffset)
        let prefix = String(content[..<targetIndex])
        let lines = prefix.split(separator: "\n", omittingEmptySubsequences: false)
        let line = max(1, lines.count)
        let col = (lines.last?.count ?? 0) + 1
        return (line, col)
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
            updatedAt: updatedAt
        )
    }
}
