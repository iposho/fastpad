import Foundation

/// Отладочный журнал. Обезличенный: сюда нельзя писать текст документов, имена и пути файлов,
/// названия вкладок. Только события, числа, форматы, кодировки и коды ошибок.
enum Log {
    static let maxBytes = 512 * 1024
    static let fileCount = 3

    static let directory: URL = {
        if let override = ProcessInfo.processInfo.environment["FASTPAD_SESSION_DIR"] {
            return URL(fileURLWithPath: override, isDirectory: true).appendingPathComponent("logs", isDirectory: true)
        }
        return FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/FastPad", isDirectory: true)
    }()

    static var current: URL { directory.appendingPathComponent("fastpad.log") }

    private static let queue = DispatchQueue(label: "com.fastpad.log", qos: .utility)

    static func info(_ message: String) { write("INFO ", message) }
    static func warn(_ message: String) { write("WARN ", message) }
    static func error(_ message: String) { write("ERROR", message) }

    /// Описание ошибки от системы содержит имена файлов, поэтому пишем только домен и код.
    static func code(_ error: Error) -> String {
        let error = error as NSError
        return "\(error.domain):\(error.code)"
    }

    /// Дожидается записи всего, что уже в очереди.
    static func flush() { queue.sync {} }

    private static func write(_ level: String, _ message: String) {
        let date = Date()
        queue.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let line = Data("\(date.ISO8601Format()) \(level) \(message)\n".utf8)
            let size = (try? fm.attributesOfItem(atPath: current.path))?[.size] as? Int ?? 0
            if size + line.count > maxBytes { rotate() }
            if let handle = try? FileHandle(forWritingTo: current) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: line)
            } else {
                try? line.write(to: current)
            }
        }
    }

    /// fastpad.log → fastpad.1.log → fastpad.2.log, самый старый удаляется.
    private static func rotate() {
        let fm = FileManager.default
        func url(_ index: Int) -> URL {
            index == 0 ? current : directory.appendingPathComponent("fastpad.\(index).log")
        }
        try? fm.removeItem(at: url(fileCount - 1))
        for index in stride(from: fileCount - 2, through: 0, by: -1) {
            try? fm.moveItem(at: url(index), to: url(index + 1))
        }
    }
}
