import AppKit
import UniformTypeIdentifiers

struct FileAssociationType: Identifiable {
    let id: String
    let ext: String
    let utType: UTType
    private let name: () -> String

    var displayName: String { name() }

    static let main: [FileAssociationType] = [
        FileAssociationType(
            id: "txt",
            ext: ".txt",
            utType: .plainText,
            name: { L10n.tr("Plain Text", "Обычный текст") }
        ),
        FileAssociationType(
            id: "md",
            ext: ".md",
            utType: UTType("net.daringfireball.markdown")
                ?? UTType(filenameExtension: "md")
                ?? .plainText,
            name: { "Markdown" }
        ),
        FileAssociationType(
            id: "json",
            ext: ".json",
            utType: .json,
            name: { "JSON" }
        ),
        FileAssociationType(
            id: "yaml",
            ext: ".yaml",
            utType: .yaml,
            name: { "YAML" }
        ),
        FileAssociationType(
            id: "csv",
            ext: ".csv",
            utType: .commaSeparatedText,
            name: { "CSV" }
        ),
        FileAssociationType(
            id: "log",
            ext: ".log",
            utType: .log,
            name: { L10n.tr("Log", "Журнал") }
        ),
    ]
}

enum FileAssociations {
    static var appURL: URL { Bundle.main.bundleURL }

    static var isAppBundle: Bool {
        appURL.pathExtension.lowercased() == "app"
    }

    static func defaultAppURL(for type: UTType, workspace: NSWorkspace = .shared) -> URL? {
        workspace.urlForApplication(toOpen: type)
    }

    static func defaultAppName(for type: UTType, workspace: NSWorkspace = .shared) -> String? {
        guard let url = defaultAppURL(for: type, workspace: workspace) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path)
        if name.lowercased().hasSuffix(".app") {
            return String(name.dropLast(4))
        }
        return name
    }

    static func isDefault(
        for type: UTType,
        appURL: URL = FileAssociations.appURL,
        workspace: NSWorkspace = .shared
    ) -> Bool {
        guard let current = defaultAppURL(for: type, workspace: workspace) else { return false }
        return current.standardizedFileURL == appURL.standardizedFileURL
    }

    static func setDefault(
        for type: UTType,
        appURL: URL = FileAssociations.appURL,
        workspace: NSWorkspace = .shared,
        completion: @escaping (Error?) -> Void
    ) {
        workspace.setDefaultApplication(at: appURL, toOpen: type) { error in
            DispatchQueue.main.async {
                completion(error)
            }
        }
    }

    static func setDefault(
        for types: [FileAssociationType],
        appURL: URL = FileAssociations.appURL,
        workspace: NSWorkspace = .shared,
        completion: @escaping ([Error]) -> Void
    ) {
        let group = DispatchGroup()
        let lock = NSLock()
        var errors: [Error] = []

        for item in types {
            group.enter()
            workspace.setDefaultApplication(at: appURL, toOpen: item.utType) { error in
                if let error {
                    lock.lock()
                    errors.append(error)
                    lock.unlock()
                }
                group.leave()
            }
        }

        group.notify(queue: .main) {
            completion(errors)
        }
    }
}
