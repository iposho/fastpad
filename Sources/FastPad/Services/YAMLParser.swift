import Foundation

/// Syntax-only parser. Consume nodes without constructing objects or expanding aliases.
struct YAMLParser {
    private struct Failure: Error {
        let message: String
        let line: Int
    }

    private let lines: [Substring]
    private var index = 0
    private var anchors = Set<String>()

    static func validate(_ source: String) -> ValidationStatus {
        guard source.contains(where: { !$0.isWhitespace }) else { return .none }
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var parser = YAMLParser(lines: normalized.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline))
        do {
            try parser.stream()
            return .valid(L10n.tr("YAML OK", "YAML в порядке"))
        } catch let failure as Failure {
            return .invalid(message: failure.message, line: failure.line)
        } catch {
            return .invalid(message: L10n.tr("Invalid YAML", "Некорректный YAML"), line: nil)
        }
    }

    private func error(_ message: String) -> Failure {
        Failure(message: message, line: max(1, index))
    }

    private var indent: Int { lines[index].prefix { $0 == " " }.count }
    private var content: Substring { lines[index].dropFirst(indent) }

    private mutating func skip() {
        while index < lines.count && (content.isEmpty || content.first == "#") { index += 1 }
    }

    private func marker(_ token: String) -> Bool {
        guard index < lines.count, lines[index].hasPrefix(token) else { return false }
        let rest = lines[index].dropFirst(3)
        return rest.isEmpty || rest.first?.isWhitespace == true
    }

    private mutating func stream() throws {
        skip()
        while index < lines.count {
            anchors.removeAll()
            if marker("---") {
                var rest = lines[index].dropFirst(3)
                index += 1
                rest.trimSpaces()
                if !rest.isEmpty && rest.first != "#" {
                    try node(&rest, parent: -1, depth: 0)
                } else {
                    skip()
                    try block(depth: 0)
                }
            } else {
                try block(depth: 0)
            }
            skip()
            if marker("...") {
                var rest = lines[index].dropFirst(3)
                index += 1
                try finish(&rest)
                skip()
            }
            if index < lines.count && !marker("---") {
                throw Failure(
                    message: L10n.tr("Unexpected content or indentation", "Неожиданное содержимое или отступ"),
                    line: index + 1
                )
            }
        }
    }

    private func sequence(_ text: Substring) -> Bool {
        text == "-" || (text.first == "-" && text.dropFirst().first?.isWhitespace == true)
    }

    // A colon inside a quoted key, URL or flow collection is not a block separator.
    private func separator(_ text: Substring) -> Substring.Index? {
        guard text.first != "[", text.first != "{" else { return nil }
        var quote: Character?
        var escaped = false
        for i in text.indices {
            let ch = text[i]
            if escaped { escaped = false; continue }
            if quote != nil {
                if ch == quote { quote = nil }
                else if ch == "\\" && quote == "\"" { escaped = true }
            } else if i == text.startIndex && (ch == "'" || ch == "\"") {
                quote = ch
            } else if ch == "#" && (i == text.startIndex || text[text.index(before: i)].isWhitespace) {
                return nil
            } else if ch == ":" && (text.index(after: i) == text.endIndex || text[text.index(after: i)].isWhitespace) {
                return i
            }
        }
        return nil
    }

    private mutating func block(depth: Int, compact: Substring? = nil, column: Int? = nil) throws {
        guard depth < 100 else {
            throw error(L10n.tr("Nesting limit exceeded", "Превышен предел вложенности"))
        }
        guard index < lines.count, !marker("---"), !marker("...") else { return }
        let level = column ?? indent
        var initial = compact
        var kind: Bool?
        var keys = Set<String>()
        while index < lines.count, (initial != nil || indent == level), !marker("---"), !marker("...") {
            var text = initial ?? content
            initial = nil
            index += 1
            guard text.first != "\t" else {
                throw error(L10n.tr("Tab in indentation", "Табуляция в отступе"))
            }
            let list = sequence(text)
            if let kind, kind != list {
                throw error(L10n.tr("Mixed sequence and mapping", "Смешаны список и словарь"))
            }
            if list {
                text.removeFirst()
                text.trimSpaces()
                if sequence(text) || separator(text) != nil {
                    // Compact nested collections, e.g. "- name: demo".
                    let column = lines[index - 1].count - text.count
                    index -= 1
                    try block(depth: depth + 1, compact: text, column: column)
                    skip()
                    kind = list
                    continue
                }
            } else if let colon = separator(text) {
                let key = text[..<colon].trimmingCharacters(in: .whitespaces)
                guard keys.insert(key).inserted else {
                    throw error(L10n.tr("Duplicate key", "Повторяющийся ключ"))
                }
                text = text[text.index(after: colon)...]
            } else if kind != nil {
                throw error(L10n.tr("Expected a mapping key followed by ':'", "Ожидался ключ словаря с ':'"))
            } else {
                try node(&text, parent: level, depth: depth)
                skip()
                return
            }
            kind = list
            try node(&text, parent: level, depth: depth, allowList: !list)
            skip()
        }
    }

    private mutating func node(_ text: inout Substring, parent: Int, depth: Int, allowList: Bool = false) throws {
        text.trimSpaces()
        try properties(&text)
        if text.isEmpty || text.first == "#" {
            skip()
            if index < lines.count && (indent > parent || (allowList && indent == parent && sequence(content))) {
                try block(depth: depth + 1)
            }
        } else if text.first == "|" || text.first == ">" {
            text.removeFirst()
            let flags = text.prefix { !$0.isWhitespace }
            guard flags.range(of: #"^([1-9][+-]?|[+-][1-9]?)?$"#, options: .regularExpression) != nil || flags.isEmpty else {
                throw error(L10n.tr("Invalid block scalar header", "Неверный заголовок блочной строки"))
            }
            text.removeFirst(flags.count)
            try finish(&text)
            while index < lines.count && (content.isEmpty || indent > parent) && !marker("---") && !marker("...") {
                index += 1
            }
        } else {
            guard !sequence(text) else {
                throw error(L10n.tr("Unexpected sequence", "Неожиданный список"))
            }
            try value(&text, depth: depth, flow: false)
            try finish(&text)
        }
    }

    private func finish(_ text: inout Substring) throws {
        text.trimSpaces()
        guard text.isEmpty || text.first == "#" else {
            throw error(L10n.tr("Unexpected text after value", "Лишний текст после значения"))
        }
    }

    private mutating func properties(_ text: inout Substring) throws {
        while text.first == "&" || text.first == "!" {
            let anchor = text.removeFirst() == "&"
            let name = text.prefix { !$0.isWhitespace && !"[]{},".contains($0) }
            if anchor {
                guard !name.isEmpty else {
                    throw error(L10n.tr("Expected anchor name", "Ожидалось имя якоря"))
                }
                anchors.insert(String(name))
            }
            text.removeFirst(name.count)
            text.trimSpaces()
        }
    }

    private mutating func continueFlow(_ text: inout Substring, openedAt: Int) throws {
        text.trimSpaces()
        while text.isEmpty || text.first == "#" {
            guard index < lines.count, !marker("---"), !marker("...") else {
                throw Failure(message: L10n.tr("Unclosed collection", "Не закрыта коллекция"), line: openedAt)
            }
            text = content
            index += 1
            text.trimSpaces()
        }
    }

    private mutating func value(_ text: inout Substring, depth: Int, flow: Bool) throws {
        guard depth < 100 else {
            throw error(L10n.tr("Nesting limit exceeded", "Превышен предел вложенности"))
        }
        try properties(&text)
        guard let first = text.first else {
            throw error(L10n.tr("Expected value", "Ожидалось значение"))
        }
        if first == "[" || first == "{" {
            let openedAt = index
            let end: Character = text.removeFirst() == "[" ? "]" : "}"
            try continueFlow(&text, openedAt: openedAt)
            while text.first != end {
                try value(&text, depth: depth + 1, flow: true)
                try continueFlow(&text, openedAt: openedAt)
                if text.first == ":" {
                    text.removeFirst()
                    try continueFlow(&text, openedAt: openedAt)
                    if text.first != "," && text.first != end {
                        try value(&text, depth: depth + 1, flow: true)
                        try continueFlow(&text, openedAt: openedAt)
                    }
                }
                if text.first == end { break }
                guard text.first == "," else {
                    throw error(L10n.tr("Expected comma or closing bracket", "Ожидалась запятая или закрывающая скобка"))
                }
                text.removeFirst()
                try continueFlow(&text, openedAt: openedAt)
            }
            text.removeFirst()
        } else if first == "'" || first == "\"" {
            try quoted(&text)
        } else {
            guard !",]}@".contains(first), first != "\u{60}" else {
                throw error(L10n.tr("Unexpected token", "Неожиданный символ"))
            }
            let start = text.startIndex
            var space = true
            while let ch = text.first {
                if flow && "[]{},".contains(ch) { break }
                if ch == "#" && space { break }
                if ch == ":" {
                    let next = text.dropFirst().first
                    if next == nil || next!.isWhitespace || (flow && "[]{}, ".contains(next!)) { break }
                }
                space = ch.isWhitespace
                text.removeFirst()
            }
            guard text.startIndex != start else {
                throw error(L10n.tr("Expected value", "Ожидалось значение"))
            }
            if first == "*" {
                let name = text.base[start..<text.startIndex].dropFirst().trimmingCharacters(in: .whitespaces)
                guard anchors.contains(name) else {
                    throw error(L10n.tr("Unknown alias", "Неизвестная ссылка"))
                }
            }
        }
    }

    private mutating func quoted(_ text: inout Substring) throws {
        let openedAt = index
        let quote = text.removeFirst()
        while true {
            if text.isEmpty {
                guard index < lines.count, !marker("---"), !marker("...") else {
                    throw Failure(message: L10n.tr("Unclosed quote", "Не закрыта кавычка"), line: openedAt)
                }
                text = lines[index]
                index += 1
                continue
            }
            let ch = text.removeFirst()
            if ch == quote {
                if quote == "'" && text.first == "'" { text.removeFirst() }
                else { return }
            } else if quote == "\"" && ch == "\\" && !text.isEmpty {
                let escape = text.removeFirst()
                if let digits = ["x": 2, "u": 4, "U": 8][String(escape)] {
                    guard text.prefix(digits).count == digits, text.prefix(digits).allSatisfy(\.isHexDigit) else {
                        throw error(L10n.tr("Invalid hexadecimal escape", "Неверная шестнадцатеричная последовательность"))
                    }
                    text.removeFirst(digits)
                } else if !"0abtnvfre \"/\\N_LP".contains(escape) {
                    throw error(L10n.tr("Invalid escape", "Неверная escape-последовательность"))
                }
            }
        }
    }
}

private extension Substring {
    mutating func trimSpaces() {
        while first?.isWhitespace == true { removeFirst() }
    }
}
