import SwiftUI
import AppKit

struct MarkdownPreviewView: View {
    let markdown: String
    let baseFontSize: CGFloat
    var directory: URL? = nil

    private var blocks: [MarkdownBlock] {
        MarkdownBlockParser.parse(markdown)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if blocks.isEmpty {
                    Text(L10n.tr("Empty document", "Пустой документ"))
                        .foregroundColor(.secondary)
                        .italic()
                } else {
                    ForEach(blocks) { block in
                        blockView(for: block)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    @ViewBuilder
    private func blockView(for block: MarkdownBlock) -> some View {
        switch block.kind {
        case .heading(let level, let text):
            VStack(alignment: .leading, spacing: 4) {
                inlineText(text)
                    .font(.system(size: headingSize(for: level), weight: .semibold))
                if level <= 2 {
                    Divider()
                }
            }
            .padding(.top, level == 1 ? 6 : 2)

        case .paragraph(let text):
            inlineText(text)
                .font(.system(size: baseFontSize + 1))
                .lineSpacing(4)
                .textSelection(.enabled)

        case .codeBlock(let language, let code):
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(language.isEmpty ? L10n.tr("code", "код") : language)
                        .font(.caption.monospaced())
                        .foregroundColor(.secondary)
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(code, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.tr("Copy code", "Копировать код"))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.05))

                ScrollView(.horizontal, showsIndicators: true) {
                    Text(code)
                        .font(.system(size: max(11, baseFontSize - 1), design: .monospaced))
                        .textSelection(.enabled)
                        .padding(10)
                }
            }
            .background(Color.primary.opacity(0.04))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6))

        case .task(let checked, let text):
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .accessibilityLabel(checked ? L10n.tr("Completed", "Выполнено") : L10n.tr("Pending", "Не выполнено"))
                inlineText(text).textSelection(.enabled)
            }.font(.system(size: baseFontSize + 1))

        case .table(let rows):
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(rows.indices, id: \.self) { row in
                        GridRow {
                            ForEach(rows[row].indices, id: \.self) { col in
                                inlineText(rows[row][col])
                                    .font(.system(size: baseFontSize, weight: row == 0 ? .semibold : .regular))
                                    .textSelection(.enabled)
                                    .padding(6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .background(Color.primary.opacity(row == 0 ? 0.09 : (row % 2 == 0 ? 0.04 : 0)))
                    }
                }
            }

        case .image(let alt, let path):
            MarkdownImage(alt: alt, path: path, directory: directory)
                .id(directory?.absoluteString.appending(path) ?? path)

        case .bulletItem(let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•")
                    .font(.system(size: baseFontSize + 1, weight: .bold))
                    .foregroundColor(.secondary)
                inlineText(text)
                    .font(.system(size: baseFontSize + 1))
                    .textSelection(.enabled)
            }
            .padding(.leading, 8)

        case .numberedItem(let number, let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(number).")
                    .font(.system(size: baseFontSize + 1, design: .monospaced))
                    .foregroundColor(.secondary)
                inlineText(text)
                    .font(.system(size: baseFontSize + 1))
                    .textSelection(.enabled)
            }
            .padding(.leading, 8)

        case .blockquote(let text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.accentColor.opacity(0.6))
                    .frame(width: 3)
                inlineText(text)
                    .font(.system(size: baseFontSize + 1))
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
            }
            .padding(.vertical, 2)

        case .divider:
            Divider().padding(.vertical, 4)
        }
    }

    private func inlineText(_ raw: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = try? AttributedString(markdown: raw, options: options) {
            return Text(attributed)
        }
        return Text(raw)
    }

    private func headingSize(for level: Int) -> CGFloat {
        switch level {
        case 1: return baseFontSize + 12
        case 2: return baseFontSize + 8
        case 3: return baseFontSize + 5
        case 4: return baseFontSize + 3
        default: return baseFontSize + 1
        }
    }
}

struct MarkdownBlock: Identifiable {
    enum Kind {
        case heading(level: Int, text: String)
        case paragraph(String)
        case codeBlock(language: String, code: String)
        case task(Bool, String)
        case table([[String]])
        case image(String, String)
        case bulletItem(String)
        case numberedItem(String, String)
        case blockquote(String)
        case divider
    }
    let id: Int
    let kind: Kind
}

enum MarkdownBlockParser {
    private static func cells(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.first == "|" { text.removeFirst() }
        if text.last == "|" && !text.hasSuffix("\\|") { text.removeLast() }
        var result = [""]
        for ch in text {
            let last = result.count - 1
            if ch == "|", result[last].last == "\\" {
                result[last].removeLast()
                result[last].append(ch)
            } else if ch == "|" {
                result.append("")
            } else {
                result[last].append(ch)
            }
        }
        return result.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static let imagePattern = try! NSRegularExpression(pattern: #"!\[([^\]]*)\]\(([^)]+)\)"#)

    static func parse(_ source: String) -> [MarkdownBlock] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines)
        var blocks: [MarkdownBlock] = []
        var index = 0
        var blockID = 0

        func append(_ kind: MarkdownBlock.Kind) {
            blocks.append(MarkdownBlock(id: blockID, kind: kind))
            blockID += 1
        }

        func tableHeader(at i: Int) -> [String]? {
            guard i + 1 < lines.count, lines[i].contains("|"), lines[i + 1].contains("-") else { return nil }
            let header = cells(lines[i])
            let rule = cells(lines[i + 1])
            guard rule.count == header.count, rule.allSatisfy({
                $0.range(of: #"^:?-+:?$"#, options: .regularExpression) != nil
            }) else { return nil }
            return header
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                index += 1
                continue
            }

            if trimmed.hasPrefix("```") {
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                index += 1
                var codeLines: [String] = []
                while index < lines.count && !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[index])
                    index += 1
                }
                if index < lines.count { index += 1 }
                append(.codeBlock(language: lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            if let header = tableHeader(at: index) {
                var rows = [header]
                index += 2
                while index < lines.count, lines[index].contains("|") {
                    let row = cells(lines[index])
                    rows.append(header.indices.map { $0 < row.count ? row[$0] : "" })
                    index += 1
                }
                append(.table(rows))
                continue
            }

            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                append(.divider)
                index += 1
                continue
            }

            if let heading = parseHeading(trimmed) {
                append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while index < lines.count {
                    let t = lines[index].trimmingCharacters(in: .whitespaces)
                    guard t.hasPrefix(">") else { break }
                    quoteLines.append(String(t.dropFirst()).trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                append(.blockquote(quoteLines.joined(separator: "\n")))
                continue
            }

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
                let item = String(trimmed.dropFirst(2))
                if item.hasPrefix("[ ] ") || item.lowercased().hasPrefix("[x] ") {
                    append(.task(!item.hasPrefix("[ ] "), String(item.dropFirst(4))))
                } else {
                    append(.bulletItem(item))
                }
                index += 1
                continue
            }

            if let dotIdx = trimmed.firstIndex(of: "."),
               trimmed[..<dotIdx].allSatisfy(\.isNumber),
               !trimmed[..<dotIdx].isEmpty,
               trimmed.index(after: dotIdx) < trimmed.endIndex,
               trimmed[trimmed.index(after: dotIdx)] == " " {
                let num = String(trimmed[..<dotIdx])
                let body = String(trimmed[trimmed.index(dotIdx, offsetBy: 2)...])
                append(.numberedItem(num, body))
                index += 1
                continue
            }

            var paraLines: [String] = [line]
            index += 1
            while index < lines.count {
                let nextTrimmed = lines[index].trimmingCharacters(in: .whitespaces)
                if nextTrimmed.isEmpty
                    || tableHeader(at: index) != nil
                    || nextTrimmed.hasPrefix("+ ")
                    || nextTrimmed.hasPrefix("#")
                    || nextTrimmed.hasPrefix("```")
                    || nextTrimmed.hasPrefix(">")
                    || nextTrimmed.hasPrefix("- ")
                    || nextTrimmed.hasPrefix("* ")
                    || nextTrimmed == "---" {
                    break
                }
                paraLines.append(lines[index])
                index += 1
            }
            let paragraph = paraLines.joined(separator: "\n") as NSString
            var start = 0
            func emitText(until end: Int) {
                let text = paragraph.substring(with: NSRange(location: start, length: end - start))
                    .trimmingCharacters(in: .newlines)
                if !text.isEmpty { append(.paragraph(text)) }
            }
            for match in imagePattern.matches(in: paragraph as String, range: NSRange(location: 0, length: paragraph.length)) {
                emitText(until: match.range.location)
                append(.image(paragraph.substring(with: match.range(at: 1)), paragraph.substring(with: match.range(at: 2))))
                start = NSMaxRange(match.range)
            }
            emitText(until: paragraph.length)
        }

        return blocks
    }

    private static func parseHeading(_ line: String) -> (level: Int, text: String)? {
        let hashes = line.prefix(while: { $0 == "#" })
        guard (1...6).contains(hashes.count) else { return nil }
        let rest = line.dropFirst(hashes.count)
        guard rest.first == " " else { return nil }
        return (hashes.count, String(rest.dropFirst()).trimmingCharacters(in: .whitespaces))
    }
}

private struct MarkdownImage: View {
    let alt: String
    let path: String
    let directory: URL?
    @State private var loadRemote = false
    @State private var local: NSImage?

    private var fallback: some View {
        Label(alt.isEmpty ? L10n.tr("Image unavailable", "Картинка недоступна") : alt, systemImage: "photo")
            .foregroundStyle(.secondary)
    }

    var body: some View {
        if let url = URL(string: path), ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
            if loadRemote {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit().accessibilityLabel(alt)
                    } else if phase.error != nil {
                        fallback
                    } else {
                        ProgressView()
                    }
                }
            } else {
                let host = url.host ?? ""
                Button(alt.isEmpty
                    ? L10n.tr("Load image from \(host)", "Загрузить картинку с \(host)")
                    : L10n.tr("Load image from \(host) · \(alt)", "Загрузить картинку с \(host) · \(alt)")
                ) { loadRemote = true }
            }
        } else if let local {
            Image(nsImage: local).resizable().scaledToFit().accessibilityLabel(alt)
        } else {
            fallback.task {
                guard let directory, !path.contains("://") else { return }
                let url = URL(fileURLWithPath: path.removingPercentEncoding ?? path, relativeTo: directory)
                let data = await Task.detached { () -> Data? in
                    guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
                    return try? Data(contentsOf: url, options: .mappedIfSafe)
                }.value
                local = data.flatMap { NSImage(data: $0) }
            }
        }
    }
}
