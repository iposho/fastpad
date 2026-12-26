import Foundation

enum JSONFormatter {
    enum FormatError: LocalizedError {
        case invalidEncoding
        case invalidJSON(message: String, line: Int?)

        var errorDescription: String? {
            switch self {
            case .invalidEncoding:
                return L10n.tr("Unable to encode text as UTF-8.", "Не удалось закодировать текст в UTF-8.")
            case .invalidJSON(let message, let line):
                if let line {
                    return L10n.tr("Line \(line): \(message)", "Строка \(line): \(message)")
                }
                return message
            }
        }
    }

    static func prettyPrint(_ text: String) throws -> String {
        _ = try parseObject(from: text)
        return reformat(text, pretty: true)
    }

    static func minify(_ text: String) throws -> String {
        _ = try parseObject(from: text)
        return reformat(text, pretty: false)
    }

    /// Меняет только пробелы между токенами: порядок ключей, числа и строки остаются как были.
    /// Текст должен быть уже проверенным JSON.
    private static func reformat(_ text: String, pretty: Bool) -> String {
        let input = Array(text.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(input.count)
        var depth = 0
        var inString = false
        var escaped = false
        var justOpened = false

        func newline() {
            guard pretty else { return }
            out.append(0x0A)
            out.append(contentsOf: repeatElement(0x20, count: depth * 2))
        }

        for byte in input {
            if inString {
                out.append(byte)
                if escaped { escaped = false }
                else if byte == UInt8(ascii: "\\") { escaped = true }
                else if byte == UInt8(ascii: "\"") { inString = false }
                continue
            }
            switch byte {
            case 0x20, 0x09, 0x0A, 0x0D:
                continue
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                depth -= 1
                if !justOpened { newline() }
                justOpened = false
                out.append(byte)
                continue
            default:
                break
            }
            if justOpened { newline(); justOpened = false }
            switch byte {
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                out.append(byte)
                depth += 1
                justOpened = true
            case UInt8(ascii: ","):
                out.append(byte)
                newline()
            case UInt8(ascii: ":"):
                out.append(byte)
                if pretty { out.append(0x20) }
            default:
                if byte == UInt8(ascii: "\"") { inString = true }
                out.append(byte)
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    static func validate(_ text: String) -> ValidationStatus {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .none }

        do {
            _ = try parseObject(from: text)
            return .valid(L10n.tr("Valid JSON", "JSON корректен"))
        } catch let error as FormatError {
            if case .invalidJSON(let message, let line) = error {
                return .invalid(message: message, line: line)
            }
            return .invalid(message: error.localizedDescription, line: nil)
        } catch {
            return .invalid(message: error.localizedDescription, line: nil)
        }
    }

    private static func parseObject(from text: String) throws -> Any {
        guard let data = text.data(using: .utf8) else {
            throw FormatError.invalidEncoding
        }
        do {
            return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch let nsError as NSError {
            let debugDesc = (nsError.userInfo["NSDebugDescription"] as? String)
                ?? nsError.localizedDescription
            let line = extractLineNumber(from: nsError, in: text, debugDescription: debugDesc)
            let cleanMessage = cleanErrorDescription(debugDesc)
            throw FormatError.invalidJSON(message: cleanMessage, line: line)
        }
    }

    private static func extractLineNumber(
        from error: NSError,
        in text: String,
        debugDescription: String
    ) -> Int? {
        if let byteIndex = error.userInfo["NSJSONSerializationErrorIndex"] as? Int {
            let utf8 = Array(text.utf8)
            let clamped = min(max(0, byteIndex), utf8.count)
            var line = 1
            for i in 0..<clamped where utf8[i] == 0x0A {
                line += 1
            }
            return line
        }

        let pattern = #"line\s+(\d+)"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
           let match = regex.firstMatch(
            in: debugDescription,
            range: NSRange(debugDescription.startIndex..., in: debugDescription)
           ),
           let range = Range(match.range(at: 1), in: debugDescription),
           let parsed = Int(debugDescription[range]) {
            return parsed
        }
        return nil
    }

    private static func cleanErrorDescription(_ desc: String) -> String {
        desc.replacingOccurrences(of: " around character ", with: " at char ")
            .replacingOccurrences(of: ".", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum FormatValidator {
    static func validate(_ text: String, format: DocumentFormat) -> ValidationStatus {
        switch format {
        case .json:
            return JSONFormatter.validate(text)
        case .yaml:
            return validateYAML(text)
        default:
            return .none
        }
    }

    private static func validateYAML(_ text: String) -> ValidationStatus {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .none }

        let lines = text.components(separatedBy: .newlines)
        for (idx, line) in lines.enumerated() {
            let lineNum = idx + 1
            let stripped = line.trimmingCharacters(in: .whitespaces)
            if stripped.isEmpty || stripped.hasPrefix("#") || stripped == "---" || stripped == "..." {
                continue
            }

            let leadingSpaces = line.prefix(while: { $0 == " " || $0 == "\t" })
            if leadingSpaces.contains("\t") {
                return .invalid(message: L10n.tr("Tab character in indentation", "Табуляция в отступе"), line: lineNum)
            }

            if hasUnclosedQuote(in: stripYAMLComment(stripped)) {
                return .invalid(message: L10n.tr("Unclosed quote", "Не закрыта кавычка"), line: lineNum)
            }
        }
        return .valid(L10n.tr("YAML OK", "YAML в порядке"))
    }

    private static func stripYAMLComment(_ line: String) -> String {
        var inSingle = false
        var inDouble = false
        var escaped = false
        var result = ""
        for ch in line {
            if escaped {
                result.append(ch)
                escaped = false
                continue
            }
            if ch == "\\" && inDouble {
                escaped = true
                result.append(ch)
                continue
            }
            if ch == "'" && !inDouble { inSingle.toggle() }
            if ch == "\"" && !inSingle { inDouble.toggle() }
            if ch == "#" && !inSingle && !inDouble { break }
            result.append(ch)
        }
        return result
    }

    private static func hasUnclosedQuote(in line: String) -> Bool {
        var inSingle = false
        var inDouble = false
        var escaped = false
        for ch in line {
            if escaped {
                escaped = false
                continue
            }
            if ch == "\\" && inDouble {
                escaped = true
                continue
            }
            if ch == "'" && !inDouble { inSingle.toggle() }
            if ch == "\"" && !inSingle { inDouble.toggle() }
        }
        return inSingle || inDouble
    }
}
