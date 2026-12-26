import AppKit

enum SyntaxHighlighter {
    @MainActor private static var offset = 0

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

    // One pass keeps keywords inside comments and strings uncolored.
    private static func codePattern(_ keywords: String, comment: String, sql: Bool = false) -> NSRegularExpression {
        let strings = #""(?:\\.|[^"\\\n])*"|'(?:''|\\.|[^'\\\n])*'|`[^`]*`"#
        let pattern = #"(\#(comment))|(\#(strings))|(\b\d+(?:\.\d+)?\b)|(\b(?:\#(keywords))\b)"#
        return try! NSRegularExpression(pattern: pattern, options: sql ? [.caseInsensitive] : [])
    }

    private static let cComments = #"//[^\r\n]*|/\*[\s\S]*?(?:\*/|\z)"#
    private static let code: [DocumentFormat: NSRegularExpression] = [
        .shell: codePattern("if|then|else|elif|fi|for|in|do|done|while|until|case|esac|function|local|export|echo|printf|cd|exit|return|set|source|true|false", comment: #"(?<!\S)#[^\r\n]*"#),
        .swift: codePattern("import|let|var|func|class|actor|struct|enum|protocol|extension|init|private|public|internal|static|final|self|async|await|try|throw|throws|do|catch|guard|if|else|for|in|while|switch|case|default|break|return|true|false|nil|as|is", comment: cComments),
        .javascript: codePattern("import|export|from|default|const|let|var|function|class|extends|new|this|async|await|try|catch|throw|finally|if|else|for|of|in|while|switch|case|break|return|true|false|null|undefined|typeof", comment: cComments),
        .sql: codePattern("select|distinct|from|where|and|or|not|in|as|is|null|true|false|like|join|inner|outer|left|right|on|group|by|having|order|asc|desc|limit|offset|union|all|insert|into|values|update|set|delete|create|alter|drop|table|index|primary|key|count|sum|case|when|then|else|end", comment: #"--[^\r\n]*|/\*[\s\S]*?(?:\*/|\z)"#, sql: true)
    ]

    @MainActor static func highlight(textView: NSTextView, format: DocumentFormat) {
        guard let layoutManager = textView.layoutManager else { return }
        guard let source = textView.textStorage?.mutableString else { return }
        let length = source.length

        guard let container = textView.textContainer, !textView.visibleRect.isEmpty, !textView.visibleRect.isInfinite else { return }
        let origin = textView.textContainerOrigin
        let rect = textView.visibleRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: container)
        let visible = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let fullRange = NSIntersectionRange(visible, NSRange(location: 0, length: length))
        guard fullRange.length > 0 else { return }

        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: fullRange)
        layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: fullRange)

        // Регулярки работают только по копии видимого куска, позиции сдвигаем обратно.
        let text = source.substring(with: fullRange)
        let local = NSRange(location: 0, length: fullRange.length)
        offset = fullRange.location

        switch format {
        case .json:
            apply(jsonStringRegex, group: 1, color: .systemGreen, in: text, range: local, lm: layoutManager)
            apply(jsonKeyRegex, group: 0, color: .systemBlue, in: text, range: local, lm: layoutManager)
            apply(jsonNumberRegex, group: 0, color: .systemOrange, in: text, range: local, lm: layoutManager)
            apply(jsonBoolRegex, group: 0, color: .systemPurple, in: text, range: local, lm: layoutManager)

        case .yaml:
            apply(yamlKeyRegex, group: 2, color: .systemBlue, in: text, range: local, lm: layoutManager)
            apply(yamlStringRegex, group: 0, color: .systemGreen, in: text, range: local, lm: layoutManager)
            apply(yamlLiteralRegex, group: 1, color: .systemPurple, in: text, range: local, lm: layoutManager)
            apply(yamlCommentRegex, group: 0, color: .secondaryLabelColor, in: text, range: local, lm: layoutManager)

        case .log:
            apply(logTimestampRegex, group: 0, color: .secondaryLabelColor, in: text, range: local, lm: layoutManager)
            apply(logInfoRegex, group: 0, color: .systemBlue, in: text, range: local, lm: layoutManager)
            apply(logDebugRegex, group: 0, color: .tertiaryLabelColor, in: text, range: local, lm: layoutManager)
            apply(
                logWarnRegex,
                group: 0,
                color: .systemOrange,
                bg: NSColor.systemOrange.withAlphaComponent(0.14),
                in: text,
                range: local,
                lm: layoutManager
            )
            apply(
                logErrorRegex,
                group: 0,
                color: .systemRed,
                bg: NSColor.systemRed.withAlphaComponent(0.16),
                in: text,
                range: local,
                lm: layoutManager
            )

        case .markdown:
            apply(mdHeadingRegex, group: 0, color: .systemBlue, in: text, range: local, lm: layoutManager)
            apply(mdBoldRegex, group: 0, color: .systemOrange, in: text, range: local, lm: layoutManager)
            apply(mdLinkRegex, group: 0, color: .systemTeal, in: text, range: local, lm: layoutManager)
            apply(
                mdCodeInlineRegex,
                group: 0,
                color: .systemPurple,
                bg: NSColor.quaternaryLabelColor,
                in: text,
                range: local,
                lm: layoutManager
            )

        case .shell, .swift, .javascript, .sql:
            let colors: [NSColor] = [.secondaryLabelColor, .systemGreen, .systemOrange, .systemPurple]
            code[format]?.enumerateMatches(in: text, range: local) { match, _, _ in
                guard let match else { return }
                for (index, color) in colors.enumerated() where match.range(at: index + 1).location != NSNotFound {
                    let range = NSRange(location: fullRange.location + match.range.location, length: match.range.length)
                    layoutManager.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: range)
                }
            }

        case .plainText, .csv:
            break
        }
    }

    @MainActor private static func apply(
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
                lm.addTemporaryAttributes(attrs, forCharacterRange: NSRange(location: targetRange.location + offset, length: targetRange.length))
            }
        }
    }
}
