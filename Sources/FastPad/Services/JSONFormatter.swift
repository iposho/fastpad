import Foundation

enum JSONFormatter {
    enum FormatError: LocalizedError {
        case invalidEncoding
        case invalidJSON(message: String, line: Int?)

        var errorDescription: String? {
            switch self {
            case .invalidEncoding:
                return "Unable to encode text as UTF-8."
            case .invalidJSON(let message, let line):
                if let line {
                    return "Line \(line): \(message)"
                }
                return message
            }
        }
    }

    static func prettyPrint(_ text: String) throws -> String {
        let obj = try parseObject(from: text)
        let data = try JSONSerialization.data(
            withJSONObject: obj,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        guard let result = String(data: data, encoding: .utf8) else {
            throw FormatError.invalidEncoding
        }
        return result
    }

    static func minify(_ text: String) throws -> String {
        let obj = try parseObject(from: text)
        let data = try JSONSerialization.data(
            withJSONObject: obj,
            options: [.withoutEscapingSlashes]
        )
        guard let result = String(data: data, encoding: .utf8) else {
            throw FormatError.invalidEncoding
        }
        return result
    }

    static func validate(_ text: String) -> ValidationStatus {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .none }

        do {
            _ = try parseObject(from: text)
            return .valid("Valid JSON")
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
                return .invalid(message: "Tab character in indentation", line: lineNum)
            }

            if hasUnclosedQuote(in: stripYAMLComment(stripped)) {
                return .invalid(message: "Unclosed quote", line: lineNum)
            }
        }
        return .valid("YAML OK")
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
