import Foundation

struct TextEncodingInfo: Codable, Equatable {
    var rawValue: UInt
    var hasBOM: Bool = false

    var encoding: String.Encoding { String.Encoding(rawValue: rawValue) }

    static let utf8 = TextEncodingInfo(rawValue: String.Encoding.utf8.rawValue)

    private static func legacy(_ encoding: CFStringEncodings) -> String.Encoding {
        String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue)))
    }

    /// Кодировки, в которых можно переоткрыть файл вручную.
    static let choices: [(name: String, encoding: String.Encoding)] = [
        ("UTF-8", .utf8),
        ("UTF-16", .utf16),
        ("Windows-1251", .windowsCP1251),
        ("KOI8-R", legacy(.KOI8_R)),
        ("CP866", legacy(.dosRussian)),
        ("Windows-1252", .windowsCP1252),
    ]

    var displayName: String {
        let name = Self.choices.first { $0.encoding == encoding }?.name
            ?? String.localizedName(of: encoding)
        return hasBOM ? "\(name) BOM" : name
    }
}

enum TextFile {
    private static let utf8BOM = Data([0xEF, 0xBB, 0xBF])

    /// nil, если это не текст.
    static func read(_ url: URL, as forced: String.Encoding? = nil) -> (text: String, info: TextEncodingInfo)? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let forced {
            return String(data: data, encoding: forced).map { ($0, TextEncodingInfo(rawValue: forced.rawValue)) }
        }
        if data.starts(with: utf8BOM), let text = String(data: data.dropFirst(3), encoding: .utf8) {
            return (text, TextEncodingInfo(rawValue: String.Encoding.utf8.rawValue, hasBOM: true))
        }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
                .map { ($0, TextEncodingInfo(rawValue: String.Encoding.utf16.rawValue)) }
        }
        if data.contains(0) { return nil }
        if let text = String(data: data, encoding: .utf8) { return (text, .utf8) }

        let suggested = TextEncodingInfo.choices.dropFirst(2).map { NSNumber(value: $0.encoding.rawValue) }
        var converted: NSString?
        var lossy = ObjCBool(false)
        let raw = NSString.stringEncoding(
            for: data,
            encodingOptions: [
                .suggestedEncodingsKey: suggested,
                .useOnlySuggestedEncodingsKey: true,
                .likelyLanguageKey: "ru",
                .allowLossyKey: false,
            ],
            convertedString: &converted,
            usedLossyConversion: &lossy
        )
        guard raw != 0, let converted else { return nil }
        return (converted as String, TextEncodingInfo(rawValue: raw))
    }

    /// nil, если в этой кодировке нельзя записать какие-то символы.
    static func encode(_ text: String, as info: TextEncodingInfo) -> Data? {
        guard let data = text.data(using: info.encoding, allowLossyConversion: false) else { return nil }
        return info.hasBOM && info.encoding == .utf8 ? utf8BOM + data : data
    }
}
