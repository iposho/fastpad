import Foundation

enum QuickOpenItem: Identifiable {
    case tab(TabDocument, snippet: String?)
    case recent(URL)

    var id: String {
        switch self {
        case .tab(let tab, _): return "tab-\(tab.id.uuidString)"
        case .recent(let url): return "recent-\(url.path)"
        }
    }

    @MainActor
    var title: String {
        switch self {
        case .tab(let tab, _): return tab.title
        case .recent(let url): return url.lastPathComponent
        }
    }

    @MainActor
    var subtitle: String? {
        switch self {
        case .tab(let tab, let snippet):
            if let snippet { return snippet }
            return tab.fileURL?.deletingLastPathComponent().path
        case .recent(let url):
            return url.deletingLastPathComponent().path
        }
    }
}

struct TabSearchMatch: Identifiable {
    let id = UUID()
    let tabID: UUID
    let line: Int
    let range: NSRange
    let preview: String
}

struct TabSearchGroup: Identifiable {
    let tab: TabDocument
    let matches: [TabSearchMatch]
    var id: UUID { tab.id }
}

enum TabSearch {
    /// Фильтрует открытые вкладки по названию и тексту; для пустого запроса добавляет недавние файлы.
    @MainActor
    static func quickOpen(tabs: [TabDocument], recentFiles: [URL], query: String) -> [QuickOpenItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var items: [QuickOpenItem] = []

        if needle.isEmpty {
            items.append(contentsOf: tabs.map { .tab($0, snippet: nil) })
            let openURLs = Set(tabs.compactMap { $0.fileURL?.standardizedFileURL })
            for url in recentFiles where !openURLs.contains(url.standardizedFileURL) {
                items.append(.recent(url))
            }
            return items
        }

        let lower = needle.lowercased()
        for tab in tabs {
            tab.syncContentFromEditor?()
            if tab.title.lowercased().contains(lower) {
                items.append(.tab(tab, snippet: nil))
            } else if let range = tab.content.range(of: needle, options: [.caseInsensitive]) {
                items.append(.tab(tab, snippet: snippet(in: tab.content, around: range)))
            }
        }

        let openURLs = Set(tabs.compactMap { $0.fileURL?.standardizedFileURL })
        for url in recentFiles where !openURLs.contains(url.standardizedFileURL) {
            if url.lastPathComponent.lowercased().contains(lower) || url.path.lowercased().contains(lower) {
                items.append(.recent(url))
            }
        }
        return items
    }

    /// Поиск подстроки по всем открытым вкладкам с ограничением на число совпадений на вкладку.
    @MainActor
    static func searchAll(tabs: [TabDocument], query: String, limitPerTab: Int = 50) -> [TabSearchGroup] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }

        var groups: [TabSearchGroup] = []
        for tab in tabs {
            tab.syncContentFromEditor?()
            let ns = tab.content as NSString
            var searchRange = NSRange(location: 0, length: ns.length)
            var matches: [TabSearchMatch] = []
            var lineNumber = 1
            var lastOffset = 0

            while searchRange.length > 0, matches.count < limitPerTab {
                let found = ns.range(of: needle, options: [.caseInsensitive], range: searchRange)
                guard found.location != NSNotFound else { break }

                if found.location > lastOffset {
                    let slice = ns.substring(with: NSRange(location: lastOffset, length: found.location - lastOffset))
                    lineNumber += slice.utf8.reduce(0) { $0 + ($1 == 0x0A ? 1 : 0) }
                    lastOffset = found.location
                }

                let lineRange = ns.lineRange(for: found)
                let lineText = ns.substring(with: lineRange)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let preview = lineText.count > 120 ? String(lineText.prefix(120)) + "…" : lineText

                matches.append(TabSearchMatch(tabID: tab.id, line: lineNumber, range: found, preview: preview))

                let nextLoc = found.location + max(1, found.length)
                guard nextLoc < ns.length else { break }
                searchRange = NSRange(location: nextLoc, length: ns.length - nextLoc)
            }

            if !matches.isEmpty {
                groups.append(TabSearchGroup(tab: tab, matches: matches))
            }
        }
        return groups
    }

    private static func snippet(in text: String, around range: Range<String.Index>) -> String {
        let lineStart = text[..<range.lowerBound].lastIndex(of: "\n").map { text.index(after: $0) } ?? text.startIndex
        let lineEnd = text[range.upperBound...].firstIndex(of: "\n") ?? text.endIndex
        let line = text[lineStart..<lineEnd].trimmingCharacters(in: .whitespacesAndNewlines)
        return line.count > 100 ? String(line.prefix(100)) + "…" : line
    }
}
