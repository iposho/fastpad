import AppKit

enum SyntaxHighlighter {
    private static let maxHighlightCharacters = 250_000

    private static let jsonKeyRegex    = try! NSRegularExpression(pattern: #""([^"\\]|\\.)*"\s*(?=:)"#)
    private static let jsonStringRegex = try! NSRegularExpression(pattern: #":\s*("([^"\\]|\\.)*")"#)
    private static let jsonNumberRegex = try! NSRegularExpression(pattern: #"(?<=[:,\[\s])-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?"#)
    private static let jsonBoolRegex   = try! NSRegularExpression(pattern: #"\b(true|false|null)\b"#)

    private static let yamlCommentRegex = try! NSRegularExpression(pattern: #"(?m)#.*$"#)
    private static let yamlKeyRegex     = try! NSRegularExpression(pattern: #"(?m)^(\s*-?\s*)([A-Za-z0-9_.\-/]+)(?=\s*:)"#)
    private static let yamlStringRegex  = try! NSRegularExpression(pattern: #"("([^"\\]|\\.)*"|'[^']*')"#)
    private static let yamlLiteralRegex = try! NSRegularExpression(pattern: #"(?<=:\s)(true|false|null|~|-?\d+(?:\.\d+)?)(?=\s|$)"#)

    private static let logTimestampRegex = try! NSRegularExpression(pattern: #"\b\d{4}-\d{2}-\d{2}[T\s]\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})?\b"#)
    private static let logErrorRegex     = try! NSRegularExpression(pattern: #"\b(ERROR|FATAL|CRITICAL|CRIT|EXCEPTION)\b"#)
    private static let logWarnRegex      = try! NSRegularExpression(pattern: #"\b(WARN|WARNING)\b"#)
    private static let logInfoRegex      = try! NSRegularExpression(pattern: #"\b(INFO|NOTICE)\b"#)
    private static let logDebugRegex     = try! NSRegularExpression(pattern: #"\b(DEBUG|TRACE)\b"#)

    private static let mdHeadingRegex    = try! NSRegularExpression(pattern: #"(?m)^#{1,6}\s+.*$"#)
    private static let mdCodeInlineRegex = try! NSRegularExpression(pattern: #"`[^`\n]+`"#)
    private static let mdBoldRegex       = try! NSRegularExpression(pattern: #"(\*\*|__)(?=\S)(.+?[*_]*)(?<=\S)\1"#)
    private static let mdLinkRegex       = try! NSRegularExpression(pattern: #"\[([^\]]+)\]\(([^)]+)\)"#)

    static func highlight(textView: NSTextView, format: DocumentFormat) {
        guard let layoutManager = textView.layoutManager else { return }
        let text = textView.string
        let fullRange = NSRange(location: 0, length: (text as NSString).length)

        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: fullRange)
        layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: fullRange)

        guard fullRange.length > 0, fullRange.length <= maxHighlightCharacters else { return }

        switch format {
        case .json:
            apply(jsonStringRegex, group: 1, color: .systemGreen, in: text, range: fullRange, lm: layoutManager)
            apply(jsonKeyRegex, group: 0, color: .systemBlue, in: text, range: fullRange, lm: layoutManager)
            apply(jsonNumberRegex, group: 0, color: .systemOrange, in: text, range: fullRange, lm: layoutManager)
            apply(jsonBoolRegex, group: 0, color: .systemPurple, in: text, range: fullRange, lm: layoutManager)

        case .yaml:
            apply(yamlKeyRegex, group: 2, color: .systemBlue, in: text, range: fullRange, lm: layoutManager)
            apply(yamlStringRegex, group: 0, color: .systemGreen, in: text, range: fullRange, lm: layoutManager)
            apply(yamlLiteralRegex, group: 1, color: .systemPurple, in: text, range: fullRange, lm: layoutManager)
            apply(yamlCommentRegex, group: 0, color: .secondaryLabelColor, in: text, range: fullRange, lm: layoutManager)

        case .log:
            apply(logTimestampRegex, group: 0, color: .secondaryLabelColor, in: text, range: fullRange, lm: layoutManager)
            apply(logInfoRegex, group: 0, color: .systemBlue, in: text, range: fullRange, lm: layoutManager)
            apply(logDebugRegex, group: 0, color: .tertiaryLabelColor, in: text, range: fullRange, lm: layoutManager)
            apply(
                logWarnRegex,
                group: 0,
                color: .systemOrange,
                bg: NSColor.systemOrange.withAlphaComponent(0.14),
                in: text,
                range: fullRange,
                lm: layoutManager
            )
            apply(
                logErrorRegex,
                group: 0,
                color: .systemRed,
                bg: NSColor.systemRed.withAlphaComponent(0.16),
                in: text,
                range: fullRange,
                lm: layoutManager
            )

        case .markdown:
            apply(mdHeadingRegex, group: 0, color: .systemBlue, in: text, range: fullRange, lm: layoutManager)
            apply(mdBoldRegex, group: 0, color: .systemOrange, in: text, range: fullRange, lm: layoutManager)
            apply(mdLinkRegex, group: 0, color: .systemTeal, in: text, range: fullRange, lm: layoutManager)
            apply(
                mdCodeInlineRegex,
                group: 0,
                color: .systemPurple,
                bg: NSColor.quaternaryLabelColor,
                in: text,
                range: fullRange,
                lm: layoutManager
            )

        case .plainText, .csv:
            break
        }
    }

    private static func apply(
        _ regex: NSRegularExpression,
        group: Int,
        color: NSColor,
        bg: NSColor? = nil,
        in text: String,
        range: NSRange,
        lm: NSLayoutManager
    ) {
        var attrs: [NSAttributedString.Key: Any] = [.foregroundColor: color]
        if let bg { attrs[.backgroundColor] = bg }

        regex.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
            guard let match, group < match.numberOfRanges else { return }
            let targetRange = match.range(at: group)
            if targetRange.location != NSNotFound && targetRange.length > 0 {
                lm.addTemporaryAttributes(attrs, forCharacterRange: targetRange)
            }
        }
    }
}
